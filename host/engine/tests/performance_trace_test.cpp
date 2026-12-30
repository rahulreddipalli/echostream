#include "../native/src/performance_trace.h"

#include <cassert>
#include <limits>
#include <thread>

int main() {
  using namespace stream::performance;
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
}
