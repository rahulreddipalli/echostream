#pragma once

#include <algorithm>
#include <cstdint>

namespace benchmark_workload {
  constexpr std::uint32_t version = 2;
  constexpr std::uint32_t seed = 5393;
  constexpr double cycle_limit = 300;
  enum class mode : std::uint32_t { dynamic, steady, extreme };

  struct schedule {
    std::uint32_t cycle;
    std::uint32_t phase;
    double seconds_in_phase;
  };

  inline schedule at(double elapsed, double duration, mode workload) {
    const double cycle_seconds = std::clamp(duration, 10.0, cycle_limit);
    const auto cycle = static_cast<std::uint32_t>(elapsed / cycle_seconds);
    const double within = elapsed - cycle * cycle_seconds;
    if (workload != mode::dynamic) return {cycle, 0, within};
    const double phase_seconds = cycle_seconds / 10;
    const auto phase = std::min(8u, static_cast<std::uint32_t>(within / phase_seconds));
    return {cycle, phase, within - phase * phase_seconds};
  }
}
