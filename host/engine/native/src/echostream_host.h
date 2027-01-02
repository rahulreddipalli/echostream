#pragma once

#include "capture_experiment.h"

#include <cstdint>
#include <atomic>
#include <chrono>
#include <memory>
#include <mutex>

namespace echostream_host {
  struct window_target {
    std::uintptr_t handle = 0;
    std::uint32_t process = 0;
    std::shared_ptr<std::atomic_int64_t> last_frame;
    capture_experiment experiment {};
  };

  inline std::int64_t capture_time() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
      std::chrono::steady_clock::now().time_since_epoch()).count();
  }

  // This profile belongs to the desktop controller, even when streaming is available.
  inline bool managed = false;
  inline bool streaming_available = false;
  inline std::mutex catalog_mutex;
}
