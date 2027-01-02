#pragma once

#include <cstdint>
#include <ostream>

namespace stream {
  // Session setup snapshots only. Never feed trace fields back into negotiation.
  struct benchmark_rate_t {
    bool captured {};
    std::int64_t extension {}, legacy {}, cap {}, capped {}, warp {1}, budget {};
    std::int64_t after_fec {}, after_audio {};
    int fec {}, channels {}, high_quality {}, audio_ms {}, packet {}, min_parity {}, prefix {};
    int raw_fps {}, launch_mhz {}, encoding_mhz {}, limited {};
    int range {}, chroma {}, csc {}, slices {}, refs {}, intra_refresh {};

    void write(std::ostream &out) const {
      if (!captured) return;
      out << ",rate_version=1,rate_extension=" << extension << ",rate_legacy=" << legacy
          << ",rate_cap=" << cap << ",rate_capped=" << capped << ",rate_warp=" << warp
          << ",rate_budget=" << budget << ",rate_after_fec=" << after_fec
          << ",rate_after_audio=" << after_audio << ",rate_fec=" << fec
          << ",rate_channels=" << channels << ",rate_hq=" << high_quality
          << ",rate_audio_ms=" << audio_ms << ",rate_packet=" << packet
          << ",rate_min_parity=" << min_parity << ",rate_prefix=" << prefix
          << ",rate_raw_fps=" << raw_fps << ",rate_launch_mhz=" << launch_mhz
          << ",rate_encoding_mhz=" << encoding_mhz << ",rate_limited=" << limited
          << ",rate_range=" << range << ",rate_chroma=" << chroma << ",rate_csc=" << csc
          << ",rate_slices=" << slices << ",rate_refs=" << refs
          << ",rate_intra=" << intra_refresh;
    }
  };
}  // namespace stream
