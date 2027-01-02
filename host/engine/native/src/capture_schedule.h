#pragma once

#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <string_view>

namespace echostream_host {
  // One instance per capture loop. Measure producer throughput, including
  // overwritten pictures, rather than the already limited pickup frequency.
  class capture_schedule {
  public:
    using duration = std::chrono::nanoseconds;
    using time = std::chrono::steady_clock::time_point;
    enum class mode : unsigned { learning, arrival, surplus, smoothing };

    // A local override wins over a negotiated per-session request. Older
    // clients retain their existing benchmark and gameplay defaults.
    static bool enabled(bool window, bool benchmark, const char *override_value,
                        std::string_view request = {}) {
      if (!window) return false;
      if (override_value && *override_value) return std::string_view(override_value) == "source";
      if (request == "legacy" || request == "source") return request == "source";
      return benchmark;
    }

    explicit capture_schedule(duration interval): period(interval) {}

    mode policy() const { return smooth_target == time {} ? state : mode::smoothing; }
    time next() const { return due; }

    void reset() {
      state = mode::learning;
      first_id = last_id = 0;
      due = {};
      clear_history();
    }

    void observe(std::uint32_t id, time arrived, time pickup) {
      if (!id || period <= duration::zero() || arrived > pickup || pickup - arrived > 3 * period) {
        reset();
        return;
      }
      if (!last_id || id <= last_id || arrived <= last_arrival ||
          arrived - last_arrival > 3 * period || pickup - last_pickup > 3 * period) {
        reset();
        first_id = id;
        first_arrival = arrived;
      }
      // Consecutive producer IDs are essential: a skipped picture would
      // masquerade as a full period of delay in the projected phases.
      if (id - last_id != 1) clear_history();
      history[write_index] = arrived;
      write_index = (write_index + 1) % history.size();
      if (count < history.size()) ++count;
      last_arrival = arrived;
      last_pickup = pickup;
      last_id = id;

      // Use a window and hysteresis so a single short interval, such as an
      // 8/25 ms pair at a 60 FPS cap, cannot switch the policy on its own.
      const auto elapsed = arrived - first_arrival;
      if (elapsed >= 16 * period) {
        const auto produced = period * (id - first_id);
        if (produced > elapsed + period) {
          state = mode::surplus;
        } else if (state != mode::surplus || produced <= elapsed + period / 2) {
          state = mode::arrival;
        }
        first_id = id;
        first_arrival = arrived;
      }

      if (state == mode::learning) return;
      // Keep the stream clock independent of timer overshoot. Permit at most
      // half a period of credit, and never drain two images back to back.
      // On a surplus source, leave the newest picture in the one-slot WGC
      // mailbox until the next stream deadline.
      const auto credit = state == mode::arrival ? period / 2 : duration::zero();
      if (due == time {} || pickup > tick + period) {
        tick = pickup;
      }
      tick += period;
      due = (std::max)(pickup + period * 2 / 3, tick - credit);
      if (state == mode::arrival) {
        smooth(arrived, pickup);
      } else {
        clear_history();
      }
    }

  private:
    void clear_history() {
      count = write_index = 0;
      smooth_target = {};
    }

    void smooth(time arrived, time pickup) {
      if (count < history.size()) return;

      // Project each observation onto the current stream slot. Ignore two
      // outliers at either end. A single step in phase is not oscillation.
      auto projected = history;
      unsigned edges = 0;
      for (std::size_t i = 0; i < count; ++i) {
        const auto index = (write_index + i) % count;
        projected[i] = history[index] + period * static_cast<int>(count - 1 - i);
        if (i && std::chrono::abs(projected[i] - projected[i - 1]) > period / 5) {
          ++edges;
        }
      }
      std::sort(projected.begin(), projected.end());
      const auto early = projected[2];
      const auto late = projected[count - 3];
      const auto spread = late - early;
      const bool active = smooth_target != time {};
      // Wider spreads point to drift or stalls. Let the source drive those.
      if (spread > period * 3 / 4 || std::chrono::abs(arrived - late) > period) {
        smooth_target = {};
        return;
      }
      const bool irregular = edges >= (active ? 2u : 4u) &&
                             spread >= (active ? period / 6 : period / 4);
      if (!active && !irregular) return;

      auto target = active ? smooth_target + period : due;
      if (irregular) {
        // Wait near the later arrival phase. Bound the phase adjustment so
        // the retiming itself cannot introduce a one-frame hitch.
        const auto error = late + period + period / 100 - target;
        if (std::chrono::abs(error) > period / 40) {
          target += std::clamp(error, -period / 10, period / 10);
        }
      } else {
        target -= period / 16;
        if (target <= (std::max)(due, arrived + period)) {
          smooth_target = {};
          return;
        }
      }
      // Never postpone a pickup beyond 1.25 periods from the last one.
      smooth_target = (std::min)(target, pickup + period * 5 / 4);
      due = (std::max)(due, smooth_target);
    }

    std::array<time, 24> history {};
    std::size_t count {}, write_index {};
    time smooth_target {};
    duration period;
    mode state = mode::learning;
    std::uint32_t first_id {}, last_id {};
    time first_arrival {}, last_arrival {}, last_pickup {}, tick {}, due {};
  };
}
