#include "../native/src/performance_trace.h"
#include "../native/src/benchmark_workload.h"

#include <cassert>
#include <limits>
#include <thread>

int main() {
  using namespace stream::performance;
  static_assert(static_cast<unsigned>(stage::capture_rejected) == 23);
  static_assert(static_cast<unsigned>(stage::pacing_anchor) == 24);
  static_assert(static_cast<unsigned>(stage::pacing_check) == 25);
  static_assert(static_cast<unsigned>(stage::pacing_due) == 26);
  using std::chrono::duration_cast;
  const auto reference = clock::time_point {duration_cast<clock::duration>(std::chrono::hours(24 * 365))};
  const auto later = reference + duration_cast<clock::duration>(std::chrono::microseconds(13));
  assert(nanoseconds(later) - nanoseconds(reference) == 13'000);

  trace_buffer<3> buffer;
  constexpr auto last_frame = std::numeric_limits<std::uint32_t>::max();
  buffer.push({nanoseconds(reference), last_frame, stage::encoder_call, 0});
  buffer.push({nanoseconds(later), last_frame, stage::bitstream_ready, 4096});
  buffer.push({nanoseconds(later), 0, stage::packetization_start, 0});
  buffer.push({nanoseconds(later), 0, stage::send_loop_done, 0});
  const auto events = buffer.seal();
  assert(events.size() == 3);
  assert(events[0].frame == last_frame);
  assert(events[1].value == 4096);
  assert(events[2].frame == 0);
  assert(buffer.lost() == 1);

  buffer.push({0, 1, stage::encoder_call, 0});
  assert(buffer.seal().size() == 3);
  assert(buffer.lost() == 1);

  trace_buffer<512> shared;
  const auto producer = [&](std::uint32_t first_frame) {
    for (std::uint32_t offset = 0; offset < 256; ++offset) {
      shared.push({offset, first_frame + offset, stage::encoder_call, 0});
    }
  };
  std::thread first {producer, 0};
  std::thread second {producer, 256};
  first.join();
  second.join();
  const auto samples = shared.seal();
  assert(!samples.empty());
  assert(samples.size() + shared.lost() == 512);

  using benchmark_workload::at;
  using benchmark_workload::mode;
  assert(at(29.9, 300, mode::dynamic).phase == 0);
  assert(at(30, 300, mode::dynamic).phase == 1);
  assert(at(240, 300, mode::dynamic).phase == 8);
  assert(at(300, 900, mode::dynamic).cycle == 1);
  assert(at(48, 60, mode::dynamic).phase == 8);
  assert(at(3599, 3600, mode::dynamic).cycle == 11);
  assert(at(150, 180, mode::extreme).phase == 0);

  trace_buffer<256> rolling;
  std::array<event, 256> chunk {};
  std::uint32_t consumed = 0;
  for (std::uint32_t i = 0; i < 432000; ++i) {
    rolling.push({static_cast<std::int64_t>(i), i, stage::capture_dequeued, 0});
    if ((i + 1) % chunk.size() != 0 && i != 431999) continue;
    const auto count = rolling.drain(chunk);
    for (std::size_t j = 0; j < count; ++j) assert(chunk[j].frame == consumed++);
  }
  assert(consumed == 432000);
  assert(rolling.lost() == 0);
}
