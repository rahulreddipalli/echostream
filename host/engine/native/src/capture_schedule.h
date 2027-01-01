#pragma once

#include <algorithm>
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
    enum class mode : unsigned { learning, arrival, surplus };

    // Roll out only in benchmarks until irregular WGC sources meet the
    // cadence gate. Allow a local host override for controlled gameplay A/B.
    static bool enabled(bool window, bool benchmark, const char *override_value) {
      if (!window) return false;
      if (!override_value || !*override_value) return benchmark;
      return std::string_view(override_value) == "source";
    }

    explicit capture_schedule(duration interval): period(interval) {}

    mode policy() const { return state; }
    time next() const { return due; }

    void reset() {
      state = mode::learning;
      first_id = last_id = 0;
      due = {};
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
    }

  private:
    duration period;
    mode state = mode::learning;
    std::uint32_t first_id {}, last_id {};
    time first_arrival {}, last_arrival {}, last_pickup {}, tick {}, due {};
  };
}
