#pragma once

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <vector>

#include "../../echostream_host.h"
#include "../common.h"

namespace echostream_host {
  // One bounded spool per encoder loop, including rejected pickups. Do not
  // publish raw QPC / WGC values as events on the normal host timeline.
  class capture_probe {
    using clock = std::chrono::steady_clock;
    using time = clock::time_point;
    struct decision {
      platf::capture_sample_t sample;
      time dequeued, input, deadline, used;
      std::int64_t tolerance_ns, frame;
      bool bypass, foreground;
    };
    static constexpr std::size_t limit = 32768;
    window_target target;
    std::vector<decision> rows;
    bool overflow {};

    static auto ns(time t) {
      return std::chrono::duration_cast<std::chrono::nanoseconds>(t.time_since_epoch()).count();
    }
  public:
    explicit capture_probe(const window_target &window): target(window) {
      if (target.experiment.arm) {
        try {
          rows.reserve(limit);
        } catch (const std::bad_alloc &) {
          target.experiment = {};
        }
      }
    }

    capture_experiment policy() const { return target.experiment; }

    void record(const platf::capture_sample_t &sample, time input, time deadline,
                std::chrono::nanoseconds tolerance, std::int64_t frame, bool bypass, time used) {
      if (rows.size() == limit) {
        overflow = true;
        return;
      }
      const auto now = clock::now();
      const auto window = reinterpret_cast<HWND>(target.handle);
      DWORD pid {};
      const bool focused = GetForegroundWindow() == window &&
        GetWindowThreadProcessId(window, &pid) && pid == target.process;
      rows.push_back({sample, now, input, deadline, used, tolerance.count(), frame, bypass, focused});
    }

    ~capture_probe() {
      if (rows.empty()) return;
      try {
        const auto dir = std::getenv("ECHOSTREAM_CAPTURE_LAB");
        if (!dir || !*dir) return;
        auto path = std::filesystem::path(dir) / ("decisions-" + std::to_string(ns(rows.front().dequeued)) + ".csv");
        std::ofstream out(path);
        out << "arm,background,overflow,seq,replaced,schedule,wgc_100ns,qpc,qpc_hz,sampled,source,callback,available,pickup,dequeue,input,deadline,tolerance,used,frame,bypass,foreground,confidence\n";
        for (const auto &r : rows) {
          const auto &s = r.sample;
          out << target.experiment.arm << ',' << target.experiment.background << ',' << overflow << ','
              << s.sequence << ',' << s.replaced << ',' << s.schedule << ',' << s.wgc_100ns << ','
              << s.qpc << ',' << s.qpc_hz << ',' << ns(s.sampled) << ',' << ns(s.source) << ','
              << ns(s.callback) << ',' << ns(s.arrived) << ',' << ns(s.consumed) << ',' << ns(r.dequeued) << ','
              << ns(r.input) << ',' << ns(r.deadline) << ',' << r.tolerance_ns << ',' << ns(r.used) << ','
              << r.frame << ',' << r.bypass << ',' << r.foreground << ',' << s.confidence << '\n';
        }
      } catch (const std::exception &) {
        // Missing traces invalidate a trial, never interrupt session cleanup.
      }
    }
  };
}
