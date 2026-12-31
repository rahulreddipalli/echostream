#pragma once

#include "performance_trace.h"

#include <condition_variable>
#include <filesystem>
#include <fstream>
#include <thread>
#include <utility>

namespace stream {
  // Each stream writes from a bounded producer buffer on a diagnostics thread.
  class performance_spool {
  public:
    explicit performance_spool(std::filesystem::path path):
        spool_path {std::move(path)}, worker {[this] { write_chunks(); }} {}
    ~performance_spool() {
      finish();
      std::error_code ignored;
      std::filesystem::remove(spool_path, ignored);
    }

    void push(performance::event event) noexcept { buffer.push(event); }

    void finish() {
      if (!worker.joinable()) return;
      buffer.seal();
      {
        std::lock_guard lock {wake_mutex};
        stopping = true;
      }
      ready.notify_one();
      worker.join();
    }

    std::uint64_t lost() const { return buffer.lost() + disk_drops; }
    bool copy_to(std::ostream &output) const {
      std::ifstream input {spool_path, std::ios::binary};
      if (!input) return false;
      if (input.peek() != std::char_traits<char>::eof()) output << input.rdbuf();
      return output.good();
    }

  private:
    void write_chunks() {
      constexpr std::size_t max_events = 6'000'000;
      std::ofstream output {spool_path, std::ios::binary | std::ios::trunc};
      std::size_t written = 0;
      std::array<performance::event, 8192> chunk {};
      for (;;) {
        bool done;
        {
          std::unique_lock lock {wake_mutex};
          ready.wait_for(lock, std::chrono::seconds {1}, [this] { return stopping; });
          done = stopping;
        }
        std::size_t count;
        do {
          count = buffer.drain(chunk);
          for (std::size_t i = 0; i < count; ++i) {
            if (!output || written >= max_events) {
              ++disk_drops;
              continue;
            }
            const auto &event = chunk[i];
            output << event.time_ns << ',' << event.frame << ',' << static_cast<unsigned>(event.type) << ',' << event.value << '\n';
            if (!output) ++disk_drops;
            ++written;
          }
        } while (count == chunk.size());
        if (done) break;
      }
    }

    std::filesystem::path spool_path;
    performance::trace_buffer<32768> buffer;
    std::mutex wake_mutex;
    std::condition_variable ready;
    bool stopping = false;
    std::uint64_t disk_drops = 0;
    std::thread worker;
  };

}
