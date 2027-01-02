// Offline Windows microcheck. Use the native engine's release include paths
// and defines, outside of any running trial. Never passes a window to capture.
#include <windows.h>
#include "../native/src/platform/windows/capture_probe.h"
#include <iostream>

int main() {
  using namespace echostream_host;
  using timer = std::chrono::steady_clock;
  // Keep the CSV writer off. This isolates the synchronous per-decision path.
  if (std::getenv("ECHOSTREAM_CAPTURE_LAB")) return 2;
  const auto hwnd = GetForegroundWindow();
  DWORD pid {};
  if (!hwnd || !GetWindowThreadProcessId(hwnd, &pid)) return 3;
  constexpr int count = 12000;
  std::cout << "round,enabled,ns_per_decision\n";
  for (int round = 0; round < 22; ++round) {
    for (int pass = 0; pass < 2; ++pass) {
      bool enabled = (round + pass) % 2;
      window_target target {reinterpret_cast<std::uintptr_t>(hwnd), pid, {}};
      if (enabled) target.experiment.arm = 'A';
      capture_probe probe(target);
      if (enabled != !!probe.policy().arm) return 4;
      platf::capture_sample_t sample {};
      const auto start = timer::now();
      for (int i = 1; i <= count; ++i) {
        sample.sequence = i;
        std::atomic_signal_fence(std::memory_order_seq_cst);
        if (probe.policy().arm) {
          sample.callback = timer::now();
          probe.record(sample, start, start, std::chrono::nanoseconds(1), i, false, start);
        }
      }
      const auto elapsed = std::chrono::duration_cast<std::chrono::nanoseconds>(timer::now() - start);
      if (GetForegroundWindow() != hwnd) return 5;
      std::cout << round << ',' << enabled << ',' << elapsed.count() / double(count) << '\n';
    }
  }
}
