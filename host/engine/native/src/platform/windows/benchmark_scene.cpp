#include <windows.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <wrl/client.h>

#include <chrono>
#include <cmath>
#include <cstdlib>
#include <cwchar>
#include <cstdint>
#include <memory>
#include <thread>

using Microsoft::WRL::ComPtr;

namespace {
  constexpr char shader[] = R"(
    cbuffer Scene : register(b0) { uint frame; float width; float height; float time; };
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
    float4 pixel(float4 p : SV_Position) : SV_Target {
      float2 uv = p.xy / float2(width, height);
      uint2 xy = uint2(p.xy);
      float t = time;
      float2 grid = p.xy + float2(110 * t, -80 * t);
      float stripe = 0.5 + 0.5 * sin(grid.x * 0.052 + sin(grid.y * 0.04) * 1.8);
      float wave = 0.5 + 0.5 * sin(uv.y * 30 + uv.x * 9 - t * 7);
      float tile = step(0.5, frac(grid.x / 47)) * step(0.5, frac(grid.y / 39));
      uint2 grain = xy / 2;
      float detail = float(mixBits(grain.x + grain.y * 41621u + frame * 5393u) & 255u) / 255.0;
      float3 color = float3(0.07 + 0.37 * stripe, 0.12 + 0.39 * wave, 0.29 + 0.26 * tile);
      color = lerp(color, detail.xxx, 0.46);
      // Encode the low 16 frame bits as visible blocks for offline correlation.
      if (xy.x >= 24 && xy.x < 280 && xy.y >= 24 && xy.y < 48) {
        color = ((frame >> ((xy.x - 24) / 16)) & 1u) ? 1 : 0;
      }
      return float4(color, 1);
    }
  )";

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

  LRESULT CALLBACK window_proc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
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
  D3D11_BUFFER_DESC buffer {16, D3D11_USAGE_DEFAULT, D3D11_BIND_CONSTANT_BUFFER};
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
  } scene {0, viewport.Width, viewport.Height, 0};
  using Clock = std::chrono::steady_clock;
  const auto interval = std::chrono::duration_cast<Clock::duration>(std::chrono::duration<double>(1 / fps));
  std::unique_ptr<void, decltype(&CloseHandle)> timer {
    CreateWaitableTimerExW(nullptr, nullptr, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS),
    CloseHandle
  };
  auto next_frame = Clock::now();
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
    scene.time = static_cast<float>(std::fmod(scene.frame / fps, 60.0));
    context->OMSetRenderTargets(1, target.GetAddressOf(), nullptr);
    context->UpdateSubresource(constants.Get(), 0, nullptr, &scene, 0, 0);
    context->Draw(3, 0);
    const auto result = chain->Present(1, 0);
    if (FAILED(result)) return 6;
    if (result == DXGI_STATUS_OCCLUDED) Sleep(15);
    ++scene.frame;
    next_frame += interval;
    const auto now = Clock::now();
    if (next_frame + interval < now) next_frame = now;
  }
}
