# M4.3 · Fullscreen Adaptive pacing on the Galaxy Z Fold 5

## Changes

Android starts benchmarks in immersive fullscreen using the gameplay fullscreen control and a SurfaceView. Tap to show End test or switch Fullscreen off before launch for dashboard mode. Saved reports and the trace comparison tool flag differences between fullscreen and preview.

Adaptive Auto preserves the cadence anchor through an isolated one-refresh miss when the display has spare slots. Repeated misses can move the anchor. Advancing a slot requires a second of sustained headroom at integer refresh multiples. A fractional accumulator handles other ratios. The deadline margin shrinks more cautiously after four clean seconds of codec feedback. The new trace counters distinguish a missed target from one outside the latency budget. Fixed 1.1 remains the gameplay Adaptive default.

## Method

The [per-run data](fold5-m43.csv) follows capture order. H means 60 Hz and V means 120 Hz on the phone. A, F and B identify Auto, fixed 1.1 and Balanced. Each combination ran twice in a different order across passes.

Cyberpunk 2077 ran its built-in benchmark with a 120 FPS cap, frame generation off and a 120 Hz Windows virtual display. M3.1 captured the game. Video used 2560 × 1440 at 60 FPS, HEVC SDR, 50 Mbps configured and ULL with the Qualcomm hint. Checks covered scene boundaries, the capture monitor, display periods, trace settings and game exit. M4.2 used a dashboard preview and a 60 FPS game cap. These new controls compare presets under the same conditions. They cannot isolate the effect of the code change relative to M4.2.

Tables average the two per-run values for each rate and percentile. Gaps and fallbacks are totals. Late percentages pool frames with a predicted presentation. Even intervals are within 25% of 16.67 ms. Jitter is the standard deviation of presentation intervals. Fresh FPS counts presented frames matched to a host handoff. Capture spans the Windows capture callback through Android compositor presentation. Decoded to shown includes waiting in the decoded queue. Surface starts after that wait. Neither measures input to physical display.

### 60 Hz phone

|Preset|Capture P50/P95 ms|Decoded to shown P50/P95 ms|Surface P50/P95 ms|Fresh FPS|Even %|Jitter ms|≥50 / ≥100 ms|Late %|Fallbacks|
|---|---:|---:|---:|---:|---:|---:|---:|---:|
|Balanced|68.8/80.5|51.0/58.8|32.7/32.9|59.76|99.79|0.83|0 / 0|—|0|
|Adaptive 1.1|51.1/61.7|33.8/41.7|33.8/41.6|59.90|99.96|0.33|0 / 0|0.00|0|
|Adaptive Auto|53.8/65.3|34.4/43.1|34.3/43.0|59.81|99.95|0.38|0 / 0|0.00|0|

### 120 Hz phone

|Preset|Capture P50/P95 ms|Decoded to shown P50/P95 ms|Surface P50/P95 ms|Fresh FPS|Even %|Jitter ms|≥50 / ≥100 ms|Late %|Fallbacks|
|---|---:|---:|---:|---:|---:|---:|---:|---:|
|Balanced|48.9/58.8|30.3/36.5|16.0/16.2|59.79|99.83|0.32|0 / 0|—|0|
|Adaptive 1.1|33.5/42.6|16.0/21.1|16.0/21.1|59.88|97.88|1.22|0 / 0|0.10|0|
|Adaptive Auto|34.8/43.9|15.1/20.3|15.0/20.2|59.90|96.82|1.68|1 / 0|0.38|0|

## Source and encoder

Game averages ranged from 118.94 to 119.24 FPS. The host classified all sampled capture policy decisions as surplus. Host stage 4 events within the clock-mapped scene gave 59.90–59.93 encoded FPS at about 36 Mbps of encoded payload. Every run's longest encode interval (86–100 ms rounded) began around 64.1 s at the scene boundary. The full results include that boundary. The only presentation gap above 50 ms was 83.3 ms in VAa, with an 85.9 ms encode gap already visible upstream.

As a secondary check, count encode events from 1 s inclusive to 63 s exclusive relative to the first in-scene encode event. Over those 62 seconds the runs delivered 59.97–60.02 FPS with 1.03–1.14 ms interval standard deviation. Only five intervals exceeded 25 ms across the twelve windows. The 120 FPS game cap worked well for a 60 FPS stream here. A separate matched cap sweep would be needed to measure its effect.

## Decision

* At 60 Hz both Adaptive policies saved roughly one refresh after decode relative to Balanced. Fixed 1.1 had the lowest mean jitter.
* At 120 Hz Auto saved about 0.9 ms after decode relative to 1.1. It also produced fewer even intervals in both passes. Across the pair it missed 112 cadence targets and hit 20 budget limits. These are scheduler decisions, separate from compositor observations. Investigate those events before reducing the margin further.
* Keep fixed 1.1 for responsive play and offer Balanced for the most even 120 Hz playback. Balanced waits about 14 ms before surface submission at 120 Hz, so comparing surface time alone hides much of its cost.

Presentation coverage was 99.84–99.96%. Receive counters showed zero missing packets and frames. Tracing itself dropped 7–30 Android events and 0–2 host events per run. Clock half-bound P95 was 3.52–4.19 ms. Small cross-device latency differences are inconclusive. Prefer phone-only spans for fine comparisons. Two repeats on one phone are insufficient to generalize to other devices, refresh ratios or bitrates.
