#pragma once

#include <array>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <mutex>
#include <span>

namespace stream::performance {
  enum class stage : std::uint8_t {
    capture_dequeued = 1,
    conversion_returned,
    encoder_call,
    bitstream_ready,
    packetization_start,
    send_loop_done,
    first_send_submission,
    batch_requested,
    batch_fallback,
    batch_duration_ns,
    fec_packets,
    send_error,
    source_present_submitted,
    source_phase,
    source_cpu_draw_ns,
    source_present_ns,
    source_display_state,
    wgc_source,         // 18, value = WGC picture sequence within the capture instance
    wgc_arrived,        // 19, value = pending pictures overwritten before pickup
    wgc_consumed,       // 20, value = 0 learning, 1 arrival, 2 surplus, 3 smoothing
    capture_wake_due,   // 21, absent if no timed wait
    capture_woke,       // 22
    capture_rejected,   // 23, value = rejected WGC sequence, not a transmitted frame
    pacing_anchor,      // 24, first due time, value = packets per millisecond
    pacing_check,       // 25, before possible sleep, value = packets already sent this frame
    pacing_due,         // 26, subsequent due time, value = same packet offset
  };

  using clock = std::chrono::steady_clock;
  static_assert(clock::is_steady);

  inline std::int64_t nanoseconds(clock::time_point time) noexcept {
    return std::chrono::duration_cast<std::chrono::nanoseconds>(time.time_since_epoch()).count();
  }

  struct event {
    std::int64_t time_ns;
    std::uint32_t frame;
    stage type;
    std::uint32_t value;
  };

  template<std::size_t Capacity>
  class trace_buffer {
  public:
    void push(event sample) noexcept {
      if (!accepting.load(std::memory_order_relaxed)) return;
      std::unique_lock lock {mutex, std::try_to_lock};
      if (!accepting.load(std::memory_order_relaxed)) return;
      if (!lock || length == Capacity) {
        dropped.fetch_add(1, std::memory_order_relaxed);
        return;
      }
      events[length++] = sample;
    }

    // A session seals its trace once streaming ends. The returned view stays valid
    // as long as the buffer owns it. Subsequent producers cannot change the data.
    std::span<const event> seal() {
      std::lock_guard lock {mutex};
      accepting.store(false, std::memory_order_relaxed);
      return {events.data(), length};
    }

    std::size_t drain(std::span<event> destination) {
      std::lock_guard lock {mutex};
      const auto count = std::min(destination.size(), length);
      std::copy_n(events.begin(), count, destination.begin());
      std::move(events.begin() + count, events.begin() + length, events.begin());
      length -= count;
      return count;
    }

    std::uint64_t lost() const noexcept {
      return dropped.load(std::memory_order_relaxed);
    }

  private:
    std::mutex mutex;
    std::array<event, Capacity> events;
    std::atomic<std::uint64_t> dropped {};
    std::atomic<bool> accepting {true};
    std::size_t length {};
  };

  void record_at(void *session, std::uint32_t frame, stage type, clock::time_point at, std::uint32_t value = 0) noexcept;
  void record(void *session, std::uint32_t frame, stage type, std::uint32_t value = 0) noexcept;
}
