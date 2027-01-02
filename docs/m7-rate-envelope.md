# M7 · What does the bitrate slider buy?

**Keep quality, rate control and protection unchanged.** The 50 Mbps setting covered a 38.988 Mbps host video target in all 79 archived Fold runs. The 30–32 Mbps estimates from the [sender audit](m6-pacing-opportunity.md) include warm-up. Matched Cyberpunk scenes delivered **33.55–35.95 Mbps of encoded video** across the six group medians. With parity, padding and packet headers, video alone corresponded to **42.66–45.87 Mbps of UDP payload** depending on group and encryption assumption. These figures establish neither quality nor available bandwidth.

## Configuration path

1. EchoEmbeddedStream selects metered or ordinary bitrate and offers packet size 1392. NvConnection and Connection.c can reduce this on remote paths. SdpGenerator.c offers legacy attributes at 80% subject to remote deductions and a 100 Mbps limit. The Sunshine extension separately advertises the full requested value.
2. rtsp.cpp uses configuredBitrateKbps with fallback to the legacy value. A configured host cap precedes a possible warp multiplier. At up to 80% FEC the host multiplies by approximately (1 − FEC/100), then subtracts audio (up to 20% of the remainder) and 500 kbps overhead (up to 10% of the next remainder). The observed target is consistent with 50,000 × 0.8 − 512 − 500 = 38,988 kbps. No need to posit two separate 20% deductions. Historical headers lack the actual negotiated attribute provenance, cap, warp and audio branch.
3. Native nvenc_base.cpp uses this target for averageBitRate, with single-frame VBV when supported, subject to configured allowance. Filler, QP limits, motion, scene cuts and source delivery can affect utilization. Header target does not demonstrate the actual encoder mode, utilization or quality.
4. stream.cpp applies any IDR replacements, adds 8 bytes, splits into data shards and rounds parity **up per block as a fraction of data**, with a negotiated minimum. A 20% budget reservation and 20 parity packets per 100 data packets use different denominators. At low rate or high FPS, padding and minimum parity can dominate. Do not reclaim the difference as spare bitrate.

## Archive replay

[All sessions](m7-rate-envelope.csv) · [Replay](../host/engine/tests/rate_envelope.py) accepts M4.10, M4.9 and M4.9E archive roots followed by the output CSV. Each line keeps stage losses, frame holes, rejection counts, modeled overhead, scene bounds and comparison to the published scene rate. All 79 host traces have distinct SHA-256 hashes, including the similarly named historical controls. Counts are session rows, not independent trials.

Of 447,474 observed frame IDs, 447,466 passed sender ordering and count checks. Every valid frame matched the single-block model of 1,376 usable bytes per data shard plus a short frame header once per frame, and max(2, ceil(data × 0.2)) parity shards. Minimum protection added a packet on 16,394 frames. The model implies 306,691,436 padding bytes across all valid rows. This agreement validates counts only. It cannot distinguish small IDR size changes within a shard or reveal encryption.

The table uses 67 sessions without host trace loss, rejected IDs, internal holes, model mismatches or fallback. Each rate is a median in decimal Mbps. Scene selection uses the prior offline clock midpoint at stage 4. Plain and encrypted columns apply 1,408 and 1,440 bytes per submitted packet to those same IDs. Excludes UDP/IP, link and tunnel overhead, retries, audio and control. Parity/data covers the entire host trace.

|Link|FPS|Rows|Session encoded|Scene encoded|Scene plain|Scene encrypted|Parity/data|100 ms screen, original / shifted|
|---|---:|---:|---:|---:|---:|---:|---:|---:|
|Ethernet|60|31|32.19|35.92|44.82|45.84|20.94%|16 / 17|
|Wi-Fi|60|21|32.17|35.95|44.85|45.87|20.94%|8 / 8|
|Ethernet|90|2|31.23|35.09|44.15|45.16|21.44%|2 / 0|
|Wi-Fi|90|6|31.25|35.06|44.10|45.11|21.44%|6 / 3|
|Ethernet|120|3|30.25|33.72|42.88|43.86|22.29%|0 / 0|
|Wi-Fi|120|4|30.06|33.55|42.66|43.63|22.30%|0 / 0|

All 67 reproduce published scene bitrate within 0.001 Mbps. Every eligible stage-4 timestamp had clock mapping support in these sessions. Counting all possible versus definite scene IDs changes totals by at most 0.0112 Mbps under those clock assumptions. Five of the other 12 rows deviate by 0.0048–0.0129 Mbps after excluding incomplete sender records. These bounds omit unrecorded frames and cannot certify clock accuracy.

## Burst sensitivity

Count full nonoverlapping whole-session windows from first batch request and again shifted by half a window. The last column counts sessions where **more than 1%** of 100 ms windows exceeded 50 Mbps under the smaller plain model. At the original phase this reaches a majority on Ethernet 60 and both 90 groups. The 90 result depends on bin alignment. Even Ethernet 60 differs across cohorts (14/24 M4.10 versus 2/7 M4.9E). No clean original-phase one-second window exceeded 50 Mbps even under the encrypted model. Application submissions can cross nominal demand briefly without proving congestion, actual wire bursts or a cause of wireless stalls.

Next collect numeric host-side negotiation evidence in benchmark traces. Compare uncapped motion and HUD scenes at multiple selected rates and packet sizes, with matched sources and actual decoder/encoder configuration. Verify ordering, visual quality and delivered audio alongside transport demand before considering any new allocation.

## Session negotiation evidence · local benchmark build

After this archive was collected, the local host began retaining numeric snapshots of successful nonzero benchmark budget negotiation. The host copies the record into the detached export after session thread joins. No per-frame samples or new public endpoint. No addresses, profile IDs or key material. Disable by omitting the optional rate.write call and reverting the setup assignments. No rate control or packet changes.

The existing host trace v1 gains optional rate_version=1 fields. All keys below use the rate_ prefix. Existing bitrate_kbps remains the final host target.

|Fields|Meaning|
|---|---|
|extension, legacy, cap, capped, warp, budget|Extension input (0 uses legacy), legacy maximum, configured cap, after cap, applied multiplier, post-warp rate. Rates in decimal kbps. A zero cap does not limit the rate.|
|fec, after_fec, after_audio|FEC percentage at setup and remaining kbps at each deduction. The over-80 branch bypasses the reservation. It does not disable parity.|
|channels, hq, audio_ms|Negotiated audio channel count, quality flag and packet duration. Does not measure audio bytes.|
|packet, min_parity, prefix|Client packet setting, parity floor and initialized video encryption prefix bytes. Model each video UDP payload with packet + 16 + prefix, usable data per shard with packet − 16. Effective FEC can differ per frame.|
|raw_fps, launch_mhz, encoding_mhz, limited|Raw SDP maxFPS token before normalization, launch and encoding rates in millihertz, host limit flag. Neither requested rate certifies actual frame delivery.|
|range, chroma, csc, slices, refs, intra|Parsed dynamic range flag, chroma, color mode, slices, reference count and intra-refresh option. These are configuration values before hardware fallback.|

[Reader](../host/engine/tests/rate_manifest.py) adds two objects to trace_report and receive_report. The rate_manifest status can be unavailable (old/no record), invalid (incomplete, conflicting, unsupported or inconsistent fields) or consistent. The independent calculation replicates single-precision FEC arithmetic, truncation, cap, warp and low-rate floors. A full-rate extension must agree with the Android configured value when present. The legacy value may already have been reduced or capped. Missing Android evidence is explicitly unavailable for that check.

format_check compares host video family and dimensions to the Android decoder setup token and client request. Host depth is checked only with a validated snapshot. All **79** archived clock/session joins agree on dimensions and HEVC family with decoder token 256. Every historical host rate snapshot and depth check is unavailable. Agreement here cannot establish actual bitstream color, negotiated HDR usability, decoder output, display mode or visual fidelity. Check fallback, missing features and session swaps against independent source and decoded evidence before evaluating a policy.

### Verification

From host/engine/tests compile benchmark_rate_test.cpp as C++20 and pipe its output into Python test_rate_manifest.py --vectors. All 2,304 synthetic headers passed (nine rates × all 256 FEC values). The native harness uses the actual writer with independent fixtures, not the RTSP server. Run Python unittest discovery for legacy, fractional, cap, warp, low-budget, malformed, duplicate, unknown and mismatched format cases. Windows C++23 syntax checks passed for rtsp.cpp and stream.cpp including the latter with and without the send observer. Full link, deployment, matching live negotiation and overhead checks remain open.
