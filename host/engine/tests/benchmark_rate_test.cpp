// Produce trace headers for the independent Python reader. No streaming dependencies.
#include "../native/src/benchmark_rate.h"

#include <algorithm>
#include <array>
#include <cassert>
#include <iostream>
#include <sstream>

int main() {
  stream::benchmark_rate_t r;
  std::ostringstream absent;
  r.write(absent);
  assert(absent.str().empty());
  r.captured = true;
  r.channels = 2;
  r.high_quality = 1;
  r.audio_ms = 5;
  r.packet = 1392;
  r.min_parity = 2;
  r.raw_fps = 59940;
  r.launch_mhz = r.encoding_mhz = 59940;
  r.slices = 1;
  r.csc = 2;
  r.limited = 1;
  for (int kbps : {375, 1000, 1275, 4999, 15000, 50000, 99999, 150000, 300001}) {
    for (int pct = 0; pct <= 255; ++pct) {
      r.fec = pct;
      r.prefix = pct % 2 ? 32 : 0;
      r.extension = r.capped = r.budget = kbps;
      r.legacy = std::min(100000, kbps*4/5);
      auto adjusted = r.budget;
      if (pct <= 80) adjusted /= 100.f / (100 - pct);
      r.after_fec = adjusted;
      adjusted -= std::min<std::int64_t>(512, adjusted / 5);
      r.after_audio = adjusted;
      adjusted -= std::min<std::int64_t>(500, adjusted / 10);
      std::cout << "# echostream_host_trace_v1,clock=host_steady_ns,session=1,framerate=60,video_format=1,bitrate_kbps="
                << adjusted;
      r.write(std::cout);
      std::cout << '\n';
    }
  }
}
