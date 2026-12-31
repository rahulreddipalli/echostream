#include <windows.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <wrl/client.h>

#include <chrono>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <cwchar>
#include <cstdint>
#include <memory>
#include <thread>
#include "../../benchmark_workload.h"
#include "../../performance_spool.h"

using Microsoft::WRL::ComPtr;

namespace {
  constexpr char shader[] = R"(
    cbuffer Scene : register(b0) {
      uint frame; float width; float height; float time;
      uint cycle; uint phase; uint mode; float phaseTime;
    };
    float4 vertex(uint id : SV_VertexID) : SV_Position {
      float2 p = float2((id << 1) & 2, id & 2);
      return float4(p * float2(2, -2) + float2(-1, 1), 0, 1);
    }
    uint mixBits(uint value) {
      value ^= value >> 16;
      value *= 0x7feb352d;
      value ^= value >> 15;
      value *= 0x846ca68b;
      return value ^ (value >> 16);
    }
    float hash(uint2 cell, uint seed) {
      return float(mixBits(cell.x + 41621u * cell.y + seed * 5393u) & 65535u) / 65535.0;
    }
    float4 pixel(float4 p : SV_Position) : SV_Target {
      float2 uv = p.xy / float2(width, height);
      float2 q = (uv - .5) * float2(width / height, 1);
      uint scenario = mode == 1 ? 1u : mode == 2 ? 6u : phase;
      if (scenario == 8u) scenario = (uint(phaseTime / 4.0) * 5u + cycle) % 8u;

      float t = scenario == 0u ? 0.0 : time;
      if (scenario == 7u && fmod(phaseTime, 5.0) < 3.5) t -= fmod(phaseTime, 5.0);
      if (scenario == 3u) {
        float sn, cs;
        sincos(sin(t * 1.4) * .75, sn, cs);
        q = float2(q.x * cs - q.y * sn, q.x * sn + q.y * cs);
        q += float2(sin(t * 3.0), cos(t * 2.0)) * .52;
        q /= 0.9 + .3 * uv.y;
      }
      uint scene = scenario == 5u ? uint(phaseTime / 3.0) + cycle : 0u;
      float2 motion = float2(.083, -.051) * t;
      if (scenario == 5u && (scene & 1u)) motion *= -1;
      float2 grid = (q + motion) * 24.0;
      float stripe = .5 + .5 * sin(grid.x * 4.2 + sin(grid.y * 2.3) * 1.8);
      float wave = .5 + .5 * sin((q.y * 24 + q.x * 7) - t * 2.4);
      float tile = step(.55, frac(grid.x)) * step(.52, frac(grid.y));
      float2 fine = (q + motion * .6) * float2(560, 380);
      float detail = hash(uint2(floor(fine) + 65536.0), 1u + scene);
      float3 color = float3(.07 + .37 * stripe, .12 + .39 * wave, .29 + .26 * tile);
      color = lerp(color, detail.xxx, .22 + .15 * step(.45, frac(q.x * 4)));
      if (scenario == 0u) {
        float2 dot = q - .12 * float2(sin(time), cos(time));
        color += .25 * step(dot.x * dot.x + dot.y * dot.y, .00028);
      } else if (scenario == 2u || scenario == 6u) {
        float2 cells = (uv + motion * .11) * 44;
        uint2 cell = uint2(floor(cells) + 65536.0);
        float h = hash(cell, 2u);
        float2 center = .5 + .32 * sin(h * 36 + t * (.8 + 3 * h) + float2(0, 1.6));
        float2 d = frac(cells) - center;
        color = lerp(color, float3(.78, .27 + .7 * h, .9), step(d.x*d.x + d.y*d.y, .055));
        if (scenario == 6u) {
          float burst = .45 + .35 * step(3.5, fmod(phaseTime, 5.0));
          float micro = hash(uint2(floor(fine + float2(60, -28) * t) + 65536.0), 6u);
          color = lerp(color, float3(micro, stripe, wave), burst);
        }
      } else if (scenario == 4u) {
        color *= lerp(.18, 1.0, smoothstep(.25, .8, uv.x));
        color += .6 * step(.96, stripe);
      } else if (scenario == 5u && (scene & 1u)) {
        color = 1.0 - color.gbr;
      }

      // Three rows encode a full 32-bit source index, cycle, and phase plus mode.
      uint2 xy = uint2(p.xy);
      uint block = uint(clamp(width / 160, 2.0, 16.0));
      if (xy.x >= block && xy.x < 33u * block && xy.y >= block && xy.y < 4u * block) {
        uint row = xy.y / block - 1u;
        uint code = row == 0u ? frame : row == 1u ? cycle : (phase | (mode << 8u) | (2u << 16u));
        color = (code >> (xy.x / block - 1u)) & 1u ? 1.0 : 0.0;
      }
      return float4(saturate(color), 1);
    }
  )";

  class source_trace {
  public:
    explicit source_trace(const wchar_t *name) {
      if (name && *name) {
        try {
          path = name;
          auto body = path;
          body += ".events";
          spool = std::make_unique<stream::performance_spool>(std::move(body));
        } catch (...) {
          spool.reset();
        }
      }
    }

    ~source_trace() {
      if (!spool) return;
      try {
        spool->finish();
        auto temporary = path;
        temporary += ".tmp";
        std::ofstream file {temporary};
        const auto session = std::getenv("ECHOSTREAM_BENCHMARK_SESSION");
        file << "# clock=host_steady_ns,session=" << (session ? session : "")
             << ",loss=" << spool->lost() << '\n' << "time_ns,frame,stage,value\n";
        if (!spool->copy_to(file)) return;
        file.close();
        if (file) std::filesystem::rename(temporary, path);
      } catch (...) {
        // Workload lifetime must not depend on diagnostics export.
      }
    }

    void push(std::uint32_t frame, stream::performance::stage stage, std::uint32_t value = 0) noexcept {
      if (!spool) return;
      using namespace stream::performance;
      spool->push({nanoseconds(clock::now()), frame, stage, value});
    }
  private:
    std::filesystem::path path;
    std::unique_ptr<stream::performance_spool> spool;
  };

  struct monitor_choice {
    int width;
    int height;
    POINT origin {};
    bool matched = false;
  };

  double stream_value(const wchar_t *name, double fallback, double minimum, double maximum) {
    const auto value = _wgetenv(name);
    if (!value || !*value) return fallback;
    wchar_t *end = nullptr;
    const auto number = std::wcstod(value, &end);
    return *end == L'\0' && number >= minimum && number <= maximum ? number : fallback;
  }

  BOOL CALLBACK find_monitor(HMONITOR monitor, HDC, LPRECT bounds, LPARAM data) {
    auto &choice = *reinterpret_cast<monitor_choice *>(data);
    if (bounds->right - bounds->left != choice.width || bounds->bottom - bounds->top != choice.height) return TRUE;
    MONITORINFO info {sizeof(info)};
    if (!GetMonitorInfoW(monitor, &info)) return TRUE;
    if (!choice.matched || (info.dwFlags & MONITORINFOF_PRIMARY)) {
      choice.origin = {bounds->left, bounds->top};
      choice.matched = true;
    }
    return TRUE;
  }

  // The benchmark has one window. Notifications and rendering run on its message thread.
  DWORD display_state = UINT32_MAX;

  struct display_request {
    explicit display_request(HWND window):
        notification {RegisterPowerSettingNotification(window, &GUID_SESSION_DISPLAY_STATUS, DEVICE_NOTIFY_WINDOW_HANDLE)},
        previous {SetThreadExecutionState(ES_CONTINUOUS | ES_DISPLAY_REQUIRED)} {}

    ~display_request() {
      if (notification) UnregisterPowerSettingNotification(notification);
      if (previous) SetThreadExecutionState(ES_CONTINUOUS | previous);
    }

    HPOWERNOTIFY notification;
    EXECUTION_STATE previous;
  };

  LRESULT CALLBACK window_proc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
    if (message == WM_POWERBROADCAST && wparam == PBT_POWERSETTINGCHANGE) {
      const auto setting = reinterpret_cast<const POWERBROADCAST_SETTING *>(lparam);
      if (setting->PowerSetting == GUID_SESSION_DISPLAY_STATUS && setting->DataLength == sizeof(DWORD)) {
        std::memcpy(&display_state, setting->Data, sizeof(display_state));
      }
      return TRUE;
    }
    if (message == WM_KEYDOWN && wparam == VK_ESCAPE) DestroyWindow(window);
    if (message == WM_DESTROY) PostQuitMessage(0);
    return DefWindowProcW(window, message, wparam, lparam);
  }

  ComPtr<ID3DBlob> compile(const char *entry, const char *target) {
    ComPtr<ID3DBlob> code, errors;
    if (FAILED(D3DCompile(shader, sizeof(shader) - 1, "benchmark_scene", nullptr, nullptr,
                          entry, target, D3DCOMPILE_OPTIMIZATION_LEVEL3, 0, &code, &errors))) {
      if (errors) OutputDebugStringA(static_cast<const char *>(errors->GetBufferPointer()));
      return {};
    }
    return code;
  }
}

int WINAPI WinMain(HINSTANCE instance, HINSTANCE, LPSTR, int) {
  SetProcessDPIAware();
  const auto width = static_cast<UINT>(stream_value(L"ECHOSTREAM_CLIENT_RENDER_WIDTH", 1920, 16, 8192));
  const auto height = static_cast<UINT>(stream_value(L"ECHOSTREAM_CLIENT_RENDER_HEIGHT", 1080, 16, 8192));
  const auto fps = stream_value(L"ECHOSTREAM_CLIENT_FPS", 60, 1, 1000);
  const auto duration = stream_value(L"ECHOSTREAM_BENCHMARK_DURATION", 300, 10, 3600);
  const auto name = _wgetenv(L"ECHOSTREAM_BENCHMARK_WORKLOAD");
  const auto workload = name && std::wcscmp(name, L"steady") == 0 ? benchmark_workload::mode::steady :
                        name && std::wcscmp(name, L"extreme") == 0 ? benchmark_workload::mode::extreme :
                        benchmark_workload::mode::dynamic;
  monitor_choice monitor {static_cast<int>(width), static_cast<int>(height)};
  EnumDisplayMonitors(nullptr, nullptr, find_monitor, reinterpret_cast<LPARAM>(&monitor));
  WNDCLASSW window_class {};
  window_class.hInstance = instance;
  window_class.lpfnWndProc = window_proc;
  window_class.lpszClassName = L"EchoStreamBenchmarkScene";
  if (!RegisterClassW(&window_class)) return 1;
  HWND window = CreateWindowExW(0, window_class.lpszClassName, L"EchoStream Benchmark",
                                WS_POPUP, monitor.origin.x, monitor.origin.y,
                                width, height, nullptr, nullptr, instance, nullptr);
  if (!window) return 2;
  display_request keep_display_active {window};

  DXGI_SWAP_CHAIN_DESC swap {};
  swap.BufferDesc.Width = width;
  swap.BufferDesc.Height = height;
  swap.BufferDesc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
  swap.SampleDesc.Count = 1;
  swap.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
  swap.BufferCount = 2;
  swap.OutputWindow = window;
  swap.Windowed = TRUE;
  swap.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
  ComPtr<ID3D11Device> device;
  ComPtr<ID3D11DeviceContext> context;
  ComPtr<IDXGISwapChain> chain;
  if (FAILED(D3D11CreateDeviceAndSwapChain(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, 0,
      nullptr, 0, D3D11_SDK_VERSION, &swap, &chain, &device, nullptr, &context))) return 3;

  const auto vertex = compile("vertex", "vs_5_0");
  const auto pixel = compile("pixel", "ps_5_0");
  if (!vertex || !pixel) return 4;
  ComPtr<ID3D11VertexShader> vs;
  ComPtr<ID3D11PixelShader> ps;
  ComPtr<ID3D11Texture2D> back_buffer;
  ComPtr<ID3D11RenderTargetView> target;
  ComPtr<ID3D11Buffer> constants;
  D3D11_BUFFER_DESC buffer {32, D3D11_USAGE_DEFAULT, D3D11_BIND_CONSTANT_BUFFER};
  if (FAILED(device->CreateVertexShader(vertex->GetBufferPointer(), vertex->GetBufferSize(), nullptr, &vs)) ||
      FAILED(device->CreatePixelShader(pixel->GetBufferPointer(), pixel->GetBufferSize(), nullptr, &ps)) ||
      FAILED(chain->GetBuffer(0, IID_PPV_ARGS(&back_buffer))) ||
      FAILED(device->CreateRenderTargetView(back_buffer.Get(), nullptr, &target)) ||
      FAILED(device->CreateBuffer(&buffer, nullptr, &constants))) return 5;

  D3D11_VIEWPORT viewport {0, 0, static_cast<float>(width), static_cast<float>(height), 0, 1};
  context->RSSetViewports(1, &viewport);
  context->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
  context->VSSetShader(vs.Get(), nullptr, 0);
  context->PSSetShader(ps.Get(), nullptr, 0);
  context->PSSetConstantBuffers(0, 1, constants.GetAddressOf());
  ShowWindow(window, SW_SHOW);

  struct scene_constants {
    std::uint32_t frame;
    float width, height, time;
    std::uint32_t cycle, phase, mode;
    float phase_time;
  } scene {0, viewport.Width, viewport.Height, 0, 0, 0, static_cast<std::uint32_t>(workload), 0};
  using Clock = std::chrono::steady_clock;
  const auto interval = std::chrono::duration_cast<Clock::duration>(std::chrono::duration<double>(1 / fps));
  std::unique_ptr<void, decltype(&CloseHandle)> timer {
    CreateWaitableTimerExW(nullptr, nullptr, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS),
    CloseHandle
  };
  source_trace telemetry {_wgetenv(L"ECHOSTREAM_BENCHMARK_SOURCE")};
  auto previous_phase = UINT32_MAX;
  const auto origin = Clock::now();
  auto next_frame = origin;
  DWORD prior_display = UINT32_MAX;
  unsigned wake_attempts = 0;
  auto next_wake = origin;
  for (;;) {
    MSG message {};
    while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
      if (message.message == WM_QUIT) return 0;
      TranslateMessage(&message);
      DispatchMessageW(&message);
    }
    const auto remaining = next_frame - Clock::now();
    if (remaining > Clock::duration::zero()) {
      using Tick = std::chrono::duration<LONGLONG, std::ratio<1, 10000000>>;
      LARGE_INTEGER due {};
      due.QuadPart = -std::chrono::ceil<Tick>(remaining).count();
      if (timer && SetWaitableTimer(timer.get(), &due, 0, nullptr, nullptr, FALSE)) {
        WaitForSingleObject(timer.get(), INFINITE);
      } else {
        std::this_thread::sleep_until(next_frame);
      }
    }
    const auto elapsed = std::chrono::duration<double>(Clock::now() - origin).count();
    if (prior_display != display_state) {
      telemetry.push(scene.frame, stream::performance::stage::source_display_state, display_state);
      prior_display = display_state;
    }
    // Windows can throttle even a virtual output while the session display is off.
    // A display request prevents idle timeout but may not wake an already sleeping display.
    // Bound retries in case the session cannot be woken.
    if (display_state == PowerMonitorOff && wake_attempts < 3 && Clock::now() >= next_wake) {
      SendMessageW(window, WM_SYSCOMMAND, SC_MONITORPOWER, -1);
      SetThreadExecutionState(ES_DISPLAY_REQUIRED);
      ++wake_attempts;
      next_wake = Clock::now() + std::chrono::milliseconds(750);
    }
    const auto current = benchmark_workload::at(elapsed, duration, workload);
    scene.time = static_cast<float>(elapsed);
    scene.cycle = current.cycle;
    scene.phase = current.phase;
    scene.phase_time = static_cast<float>(current.seconds_in_phase);
    const auto phase_code = current.cycle * 16 + current.phase;
    if (phase_code != previous_phase) {
      telemetry.push(scene.frame, stream::performance::stage::source_phase, phase_code);
      previous_phase = phase_code;
    }
    const auto draw_start = Clock::now();
    context->OMSetRenderTargets(1, target.GetAddressOf(), nullptr);
    context->UpdateSubresource(constants.Get(), 0, nullptr, &scene, 0, 0);
    context->Draw(3, 0);
    telemetry.push(scene.frame, stream::performance::stage::source_cpu_draw_ns,
      static_cast<std::uint32_t>(std::chrono::duration_cast<std::chrono::nanoseconds>(Clock::now() - draw_start).count()));
    // The benchmark timer sets the source cadence. Avoid also syncing it to the display's vblank.
    const auto present_start = Clock::now();
    const auto result = chain->Present(0, 0);
    const auto present_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(Clock::now() - present_start).count();
    telemetry.push(scene.frame, stream::performance::stage::source_present_ns,
      static_cast<std::uint32_t>((std::min<std::int64_t>)(present_ns, UINT32_MAX)));
    if (result == S_OK) telemetry.push(scene.frame, stream::performance::stage::source_present_submitted);
    if (FAILED(result)) return 6;
    if (result == DXGI_STATUS_OCCLUDED) Sleep(15);
    ++scene.frame;
    next_frame += interval;
    const auto now = Clock::now();
    if (next_frame + interval < now) next_frame = now;
  }
}
