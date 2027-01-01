# M4.2 · Device-aware frame pacing on the Fold 5

## Implementation

* **Lowest Latency** uses the newest decoded output and submits it immediately. **Balanced** uses the inherited display-timed queue. Fixed Adaptive 1.1 remains available for matched comparisons.
* **Adaptive Auto** derives cadence from the active refresh and requested stream rate. After 32 stable Android timeline callbacks it uses the reported latch deadline plus a bounded margin. A pair of late MediaCodec render timestamps raises the margin by 0.25 ms. Two seconds of clean feedback lower it by 0.25 ms. This feedback measures codec rendering to the surface. The benchmark independently measures when Android's compositor showed the frame.
* **Smoothest** reserves one extra refresh on a stable timeline and has a larger bounded queue budget. Both scheduled modes reset on timing changes, re-anchor after stalls, and track occupied refreshes while buffers are pending. Late frames that exceed the budget are discarded. If the timeline goes stale, timed releases fall back until timing is stable again.
* Resolution, requested FPS and bitrate are independent of the preset. ULL remains an independent decoder option. The Advanced Adaptive lead control offers Auto and the existing fixed values.

## Method

The [per-run CSV](fold5-m42.csv) is in capture order. H and V denote a 60 Hz and 120 Hz phone respectively. Each condition ran twice, with the mode order changed between passes. The first Balanced attempt ended before the benchmark result after a transport interruption and was repeated. It has no aligned scene and does not enter the table.

All runs used Cyberpunk 2077's built-in benchmark, a 120 Hz Windows virtual display, M3.1 capture, a game cap of 60 FPS with frame generation off, 1440p60 HEVC SDR, 50 Mbps configured, SurfaceView and ULL with the Qualcomm hint confirmed. The runner checked complete scene coverage, host capture monitor and active refresh rates, and that the game closed.

Each table row averages the two runs' percentile and rate statistics. Gap counts are totals. Even cadence uses intervals within 25% of 16.67 ms. Fresh FPS counts shown frames that join to a host handoff. Capture latency estimates the span from Windows capture callback to Android compositor presentation. The device-only decoder-output span includes any wait before surface submission. Surface latency omits that wait. These traces do not measure physical scanout or input-to-photon latency.

### 60 Hz phone

|Preset|Capture P50/P95 ms|Decoded to shown P50/P95 ms|Surface P50/P95 ms|Fresh FPS|Even %|Jitter ms|≥50 / ≥100 ms|Late %|Fallbacks|
|---|---:|---:|---:|---:|---:|---:|---:|---:|
|Balanced|66.0/73.6|52.5/59.3|32.6/32.9|59.74|99.74|1.40|2 / 0|—|0|
|Adaptive 1.1|48.7/58.1|34.7/44.6|34.7/44.6|59.81|99.77|0.80|0 / 0|0.00|0|
|Lowest Latency|40.3/52.3|24.9/34.8|22.8/32.5|53.44|88.05|5.60|3 / 0|—|0|
|Adaptive Auto|50.4/57.8|35.5/42.8|35.5/42.7|59.69|99.60|1.22|1 / 0|0.00|0|
|Smoothest|67.7/75.1|53.0/59.6|53.0/59.6|59.73|99.67|1.03|0 / 0|0.00|0|

### 120 Hz phone

|Preset|Capture P50/P95 ms|Decoded to shown P50/P95 ms|Surface P50/P95 ms|Fresh FPS|Even %|Jitter ms|≥50 / ≥100 ms|Late %|Fallbacks|
|---|---:|---:|---:|---:|---:|---:|---:|---:|
|Balanced|49.1/59.6|35.4/44.6|16.0/24.3|59.83|99.56|0.74|0 / 0|—|0|
|Adaptive 1.1|32.3/41.8|17.7/24.0|17.7/24.0|59.89|95.27|2.03|1 / 0|6.56|0|
|Lowest Latency|30.0/40.3|15.3/22.4|13.1/20.4|59.55|68.02|5.01|2 / 0|—|0|
|Adaptive Auto|30.4/40.0|15.6/22.7|15.6/22.7|59.89|92.71|2.57|2 / 0|5.76|17|
|Smoothest|41.2/50.2|25.4/32.2|25.4/32.2|59.84|93.94|2.14|0 / 0|5.85|0|
## What the sweep established

* **Keep fixed 1.1 as the gameplay Adaptive default.** Auto is available in the benchmark and under Advanced. At 120 Hz, Auto saved about 2.1 ms of median decoder-output-to-presentation time versus 1.1 and reduced even intervals from 95.27% to 92.71%. At 60 Hz it did not establish a repeatable latency advantage.
* **Balanced is the smoothness reference.** At 120 Hz it reached 99.56% even intervals. It spent about 19 ms before surface submission, which explains why its shorter surface-only measurement did not translate into lower presentation latency.
* **Smoothest's extra slot did not improve cadence over Balanced.** At 120 Hz it measured 93.94% even intervals and about 7.7 ms more median decoder-to-screen delay than fixed 1.1. It can buffer more, but this experiment did not validate it as the best choice for motion.
* **Lowest Latency trades away cadence.** At 60 Hz it showed about 53 fresh FPS. At 120 Hz it preserved most fresh frames and only 68.02% of intervals were even.
* The 120 Hz Auto runs recorded 71 and 90 re-anchors, alongside lower cadence scores. That makes re-anchor frequency a concrete target for a follow-up experiment. No full-frame presentation gain was established. The sweep covers one phone and two trials per condition. Use matched same-clock measurements for small latency differences.

The per-run file retains capture-smoothing share, clock uncertainty, trace loss, coverage and deadline metrics. Decoder readiness, surface submission and compositor timestamps are distinct. Timing fallback and fractional cadence have unit coverage. The Fold 5 runs here use fixed 60 Hz and 120 Hz display modes.

All 18 Android pacing tests passed. The full Android suite also reported five failures in layout inflation, application startup and profile navigation. The host and engine suites passed. The desktop Flutter suite passed, and the phone Flutter suite reported the two existing controller-navigation failures.
