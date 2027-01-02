#pragma once

#include <string_view>

namespace echostream_host {
  // Lab only. A and D retain the normal guard for their respective schedulers.
  struct capture_experiment {
    char arm {};
    bool background {};

    static constexpr capture_experiment select(std::string_view request, bool benchmark,
                                               std::string_view workload, std::string_view scheduler,
                                               bool overridden) {
      if (!benchmark || workload != "cyberpunk" || overridden || request.size() != 3 ||
          request[1] != ' ' || (request[2] != 'F' && request != "A B")) return {};
      const auto arm = request[0];
      if (arm < 'A' || arm > 'D' || scheduler != (arm < 'C' ? "legacy" : "source")) return {};
      return {arm, request[2] == 'B'};
    }

    constexpr bool bypass(bool scheduled, bool observed) const {
      if (observed && arm == 'B') return true;
      if (observed && arm == 'C') return false;
      return scheduled;
    }
  };
}
