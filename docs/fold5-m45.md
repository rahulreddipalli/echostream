# M4.5 · Cyberpunk host rate matrix on the Fold 5

## Method

Twelve valid fullscreen Cyberpunk 2077 scenes on the same M4.3 build. Every trial used a 120 Hz phone, SurfaceView, Adaptive fixed 1.1, ULL with the Qualcomm hint, 2560 × 1440 HEVC SDR at 60 FPS and 50 Mbps configured. The host reported 38,988 kbps for video. Encoded Mbps in the [per-run CSV](fold5-m45.csv) measures stage 4 payload over the aligned scene. VSync and frame generation were off. The same game settings were used except for the frame limiter. Capture used the benchmark M3.1 policy. No pacing or capture tuning took place.

Order was ABCD, BDAC, DCBA. Each letter denotes one game cap / virtual display combination. The CSV suffix a, b or c identifies the pass. The game summary reports −1 for uncapped. A setup attempt with a 60 Hz phone failed the refresh check and was repeated. Only the twelve verified 120 Hz trials are included. Checks covered the actual phone period, WGC monitor and refresh, host and phone requests, codec, pacing, lead, frame generation, ULL, scene coverage and game exit.

## Full scene

Values are arithmetic means across three runs, including means of run percentiles. Gaps are totals. Frame times come from Cyberpunk. GPU and NVENC are device-wide NVIDIA utilisation samples polled every 500 ms during the estimated scene. Fresh FPS counts compositor presentations joined to host handoffs. Even cadence means within 25% of the 16.67 ms video period. Jitter is interval standard deviation. All trials, including stalls, remain in the aggregates.

|Game FPS cap / host Hz|Game FPS|Game P99 ms|GPU %|NVENC %|Encoded FPS|Fresh FPS|Even %|Jitter ms|Gaps ≥50 / ≥100 ms|
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|A · 60 / 60|60.00|19.96|31.00|3.93|58.65|58.65|96.06|2.29|1/0|
|B · 60 / 120|59.99|20.28|31.85|3.99|59.78|59.78|94.94|2.05|1/0|
|C · 120 / 120|119.12|12.78|57.86|3.97|59.90|59.82|97.96|2.21|6/2|
|D · Uncapped / 120|196.91|10.33|90.55|3.99|59.90|59.88|98.50|1.59|3/0|

## Timing in milliseconds

|Game FPS cap / host Hz|Callback → handoff P50/P95|Handoff → display P50/P95|Callback → display P50/P95|Surface → display P50/P95|WGC stamp → display P50/P95|
|---|---:|---:|---:|---:|---:|
|A · 60 / 60|0.09/0.13|30.25/34.22|30.35/34.32|15.84/20.75|15.73/19.61|
|B · 60 / 120|4.02/10.78|30.15/35.17|35.11/43.34|16.11/21.15|29.24/39.20|
|C · 120 / 120|1.53/10.25|30.99/34.86|33.87/43.55|15.65/20.74|27.77/37.66|
|D · Uncapped / 120|1.44/9.97|31.46/35.73|33.96/43.54|16.27/21.14|28.51/38.32|

Callback starts at Windows Graphics Capture (WGC) queue arrival. Handoff marks acceptance for the video pipeline. Surface starts at Android submission. Each ends at compositor presentation unless indicated. Percentiles of different spans do not add. Original WGC timestamps sometimes lie **after** the callback. The signed WGC columns describe a display timing reference and cannot establish true rendered frame age. No adjacent matched presentations shared a source timestamp, which cannot establish unique pixels. Physical input-to-photon latency remains unmeasured.

## Cadence and delivery

|Game FPS cap / host Hz|Core encode FPS|Encode jitter ms|Encode gaps >25 ms (sum)|First kernel jitter ms|Assembly P95 ms|Core display jitter ms|Core display worst ms (max)|
|---|---:|---:|---:|---:|---:|---:|---:|
|A · 60 / 60|58.77|2.36|228|3.12|6.65|2.21|41.66|
|B · 60 / 120|59.87|2.44|89|3.07|6.49|1.94|41.66|
|C · 120 / 120|59.98|1.14|10|2.81|6.66|1.85|149.98|
|D · Uncapped / 120|60.00|1.16|1|2.34|6.59|1.00|41.66|

The secondary core windows run from second 1 inclusive to 63 exclusive relative to first aligned encode for host metrics and estimated scene start for phone display metrics. Full-scene kernel jitter uses first-packet receipt intervals. Assembly starts at the first socket read and ends at frame completion. The core windows avoid the recurring transition near 64.1 seconds without filtering internal stalls.

## Interpretation

* **60 / 60.** Lowest callback-to-display median, but 56.61, 59.42 and 59.92 fresh FPS across passes. All 243 handoff gaps over 25 ms among consecutive source-matched pairs were already present in callback timing. No regular 60 FPS stream can be assumed from the game's 60 FPS average. The timestamp pattern is consistent with presentation and capture alignment varying between runs. This does not identify a specific Windows component.
* **60 / 120.** Fresh FPS ranged from 59.60 to 59.89. M3.1 used smoothing for 65–90% of sampled decisions. Higher host Hz improved the worst case and reduced long encode gaps while adding queue time. Average even cadence fell slightly. The display and scheduler response changed together.
* **120 / 120.** Compared with 60 / 120, core encode jitter fell from 2.44 to 1.14 ms and long encode intervals fell from 89 to 10. Presentation was more often evenly spaced. The delivery stall below increased full-scene jitter. Median callback latency differences versus 60 / 120 are smaller than clock uncertainty.

* **120 / 120 versus uncapped.** Both supplied surplus frames throughout. Uncapped produced the highest average even cadence and more consistent core presentation here, at considerably higher GPU utilisation. NVENC stayed close to 4% in both. The capture latency difference is too small to resolve. The 120 cap is the more economical reference for this PC. Neither is a universal game setting.
* **Tail events.** In CFb, three displayed intervals of 116.6, 150.0 and 91.7 ms clustered around second 60. Host send gaps stayed under 18 ms across the affected frames. The first and third had first-packet kernel gaps of 117.4 and 102.4 ms. For frame 4550 in the middle event, the kernel packet span reached 143.7 ms with a 136.6 ms gap inside the frame. This localises the delay upstream of application processing without identifying the radio, NIC or host sender as the cause. The other two C runs had core display jitter of 1.24 and 0.99 ms. In DFb, 71 consecutive presentations were late relative to their predictions. A sustained phase offset can maintain regular intervals, so count clusters separately from individual prediction errors.

## Limits and next decision

Phone presentation coverage was 99.84–99.99%. Trace loss ranged from 3–8 Android events and 0–3 host events per run. No packet trace omissions or missing network packets or frames were reported. Clock half-bound P95 was 3.57–4.07 ms. The three passes on one GPU, phone, game, bitrate and stream rate do not establish optimal settings across hardware, or whether small measured changes would be perceptible.

For the next offline work, separate source availability from delivery spread. Compare callback timing and encode opportunities before shifting the display phase. Compare first and last packet timing before changing the Android margin. Replay observed late bursts and fractional refresh patterns using the selected preset's latency objective. Keep automatic game caps and host refresh changes out of the application until the [cross-rate validation](performance-roadmap.md) can support them.
