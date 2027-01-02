#pragma once

#include "capture_schedule.h"

namespace echostream_host {
  // Local benchmark policy. The arrival clock is pending-slot publication,
  // never the compositor timestamp. Observe even while using legacy pickup.
  class capture_confidence {
  public:
    using time = capture_schedule::time;
    using duration = capture_schedule::duration;
    explicit capture_confidence(duration period): interval(period) {}

    bool trusted() const { return active && !cooldown; }
    bool pressured() const { return cooldown != 0; }
    time next(time due) const {
      return (std::max)(due, last_pickup + interval * 7 / 8);
    }

    // Charge work on the capture worker, never a blocking wait for a new
    // frame. A long copy or a late timed wake consumes the pickup credit.
    void account(duration work, duration overshoot) {
      if (cooldown) --cooldown;
      if (work > interval / 2 || overshoot > interval / 2) cooldown = 3 * history.size();
    }

    void reset() {
      cursor = count = good = previous = cooldown = 0;
      active = false;
    }

    void observe(std::uint32_t id, time arrival, time pickup) {
      if (!id || interval <= duration::zero() || arrival > pickup || pickup - arrival > 3 * interval) {
        reset();
        return;
      }
      const auto delta = arrival - last;
      if (previous && (id <= previous || delta <= duration::zero() || delta > 3 * interval ||
                       pickup <= last_pickup || pickup - last_pickup > 3 * interval)) reset();
      if (previous) {
        auto &slot = history[cursor];
        if (count == history.size()) good -= slot.regular;
        else ++count;
        slot = {last, previous, id - previous == 1 && std::chrono::abs(delta - interval) <= interval / 4};
        good += slot.regular;
        cursor = (cursor + 1) % history.size();
        if (count == history.size()) {
          const auto &first = history[cursor];
          const auto drift = std::chrono::abs(arrival - first.start - interval * 24);
          active = good >= (active ? 16u : 20u) && drift <= interval * (active ? 4 : 2)
            && id - first.id <= (active ? 27u : 25u);
        }
      }
      previous = id;
      last = arrival;
      last_pickup = pickup;
    }

  private:
    struct entry { time start; std::uint32_t id; bool regular; };
    std::array<entry, 24> history {};
    duration interval;
    time last {}, last_pickup {};
    std::uint32_t cursor {}, count {}, good {}, previous {}, cooldown {};
    bool active {};
  };
}
