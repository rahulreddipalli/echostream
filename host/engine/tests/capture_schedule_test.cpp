#include "../native/src/capture_schedule.h"
#include "../native/src/capture_experiment.h"
#include "../native/src/capture_confidence.h"
#include <cassert>

using namespace std::chrono_literals;
using schedule = echostream_host::capture_schedule;

int main() {
  for (int hz : {24, 60, 90, 120, 144, 240}) {
    const auto period = std::chrono::nanoseconds(1s) / hz;
    echostream_host::capture_confidence confidence(period);
    schedule::time now {1s};
    unsigned id = 0;
    auto step = [&](auto dt) {
      now += dt;
      confidence.observe(++id, now, now);
      confidence.account(0ns, 0ns);
    };
    for (int i = 0; i < 24; ++i) step(period);
    assert(!confidence.trusted());
    step(period);
    assert(confidence.trusted());
    assert(confidence.next(now) == now + period * 7 / 8);
    assert(confidence.next(now + period) == now + period);
    confidence.account(period, 0ns);
    assert(confidence.pressured() && !confidence.trusted());
    for (int i = 0; i < 71; ++i) step(period);
    assert(!confidence.trusted());
    step(period);
    assert(confidence.trusted());
    confidence.account(0ns, period);
    assert(!confidence.trusted());
    step(4 * period);
    assert(!confidence.pressured() && !confidence.trusted());
    for (int i = 0; i < 24; ++i) step(period);
    assert(confidence.trusted());
    for (int i = 0; i < 12; ++i) step(i % 2 ? period/2 : period*3/2);
    assert(!confidence.trusted());
    for (int i = 0; i < 24; ++i) step(period);
    assert(confidence.trusted());
    confidence.observe(id, now, now);
    assert(!confidence.trusted());
    confidence.reset();
    for (int i = 0; i < 50; ++i) { ++id; step(period); }
    assert(!confidence.trusted());
  }
  using lab = echostream_host::capture_experiment;
  for (auto request : {"A F", "A B", "B F", "C F", "D F", "E F"}) {
    auto scheduler = request[0] < 'C' ? "legacy" : "source";
    auto active = lab::select(request, true, "cyberpunk", scheduler, false);
    assert(active.arm == request[0] && active.background == (request[2] == 'B'));
    assert(!lab::select(request, false, "cyberpunk", scheduler, false).arm);
    assert(!lab::select(request, true, "dynamic", scheduler, false).arm);
    assert(!lab::select(request, true, "cyberpunk", scheduler, true).arm);
    assert(!lab::select(request, true, "cyberpunk", request[0] < 'C' ? "source" : "legacy", false).arm);
    for (bool scheduled : {true, false}) {
      assert(lab{}.bypass(scheduled, true) == scheduled);
      assert(active.bypass(scheduled, false) == scheduled);
      assert(active.bypass(scheduled, true) == (active.arm == 'B' || (active.arm != 'C' && scheduled)));
    }
  }
  for (auto bad : {"", "A", "A F ", "B B", "B 1", "C B", "D B", "E B", "F F"}) {
    assert(!lab::select(bad, true, "cyberpunk", "legacy", false).arm);
    assert(!lab::select(bad, true, "cyberpunk", "source", false).arm);
  }
  assert(schedule::enabled(true, true, nullptr));
  assert(!schedule::enabled(true, false, nullptr));
  assert(schedule::enabled(true, false, "source"));
  assert(!schedule::enabled(false, true, "source"));
  assert(!schedule::enabled(true, true, "legacy"));
  assert(!schedule::enabled(true, false, "invalid"));
  assert(schedule::enabled(true, false, nullptr, "source"));
  assert(!schedule::enabled(true, true, nullptr, "legacy"));
  assert(!schedule::enabled(true, false, nullptr, "invalid"));
  assert(schedule::enabled(true, true, nullptr, "invalid"));
  assert(!schedule::enabled(false, true, "source", "source"));
  assert(!schedule::enabled(true, false, "legacy", "source"));
  assert(schedule::enabled(true, true, "source", "legacy"));

  for (auto fps : {30, 60, 90, 120}) {
    const auto period = std::chrono::nanoseconds(1s) / fps;
    schedule s(period);
    auto now = schedule::time {} + 1s;
    unsigned id = 0;
    auto feed = [&](int frames, int arrivals, auto interval) {
      for (int i = 0; i < frames; ++i) {
        now += interval;
        id += arrivals;
        s.observe(id, now, now);
        if (s.policy() != schedule::mode::learning) {
          assert(s.next() >= now + period * 2 / 3);
          assert(s.next() <= now + period);
        }
      }
    };
    feed(1, 1, period);
    assert(s.policy() == schedule::mode::learning);
    feed(64, 1, period);
    assert(s.policy() == schedule::mode::arrival);
    assert(s.next() < now + period);
    // A capped source sampled at twice its rate alternates short and long
    // intervals. Wake on the long interval and bound the short one.
    auto arrived = now;
    for (int i = 0; i < 64; ++i) {
      arrived += i % 2 ? period - period / 2 : period + period / 2;
      const auto pickup = (std::max)(s.next(), arrived);
      assert(pickup >= now + period * 2 / 3);
      assert(pickup - arrived <= period * 2 / 3);
      if (i > 36) {
        assert(s.policy() == schedule::mode::smoothing);
        assert(std::chrono::abs(pickup - now - period) < period / 40);
      }
      now = pickup;
      s.observe(++id, arrived, pickup);
    }
    // The delay must fully drain on a stable source without a catch-up burst.
    for (int i = 0; i < 48; ++i) {
      arrived += period;
      const auto pickup = (std::max)(s.next(), arrived);
      assert(pickup >= now + period * 2 / 3);
      now = pickup;
      s.observe(++id, arrived, pickup);
    }
    assert(s.policy() == schedule::mode::arrival);
    assert(now - arrived < period / 20);
    feed(64, 2, period);
    assert(s.policy() == schedule::mode::surplus);
    // The first deadline retains the preceding phase. A surplus producer
    // keeps the slot populated and the timer governs subsequent pickups.
    now = s.next();
    id += 2;
    s.observe(id, now, now);
    assert(s.next() == now + period);
    feed(64, 1, period);
    assert(s.policy() == schedule::mode::arrival);
    feed(1, 1, period * 6);
    assert(s.policy() == schedule::mode::learning);
    feed(40, 1, period * 2);
    assert(s.policy() == schedule::mode::arrival);
    s.observe(1, now, now);
    assert(s.policy() == schedule::mode::learning);
    s.reset();
    assert(s.next() == schedule::time {});
    // A producer burst cannot run the capture loop above the negotiated rate.
    feed(40, 1, period);
    const auto start = now;
    for (int i = 0; i < 1000; ++i) {
      now = s.next();
      s.observe(++id, now, now);
    }
    assert(now - start >= 999 * period);
  }
}
