# M3 · Fold 5 capture scheduling checkpoint

**Keep M2 for gameplay.** M3 reduced host queue time and improved fresh frame delivery. It passed too much Windows frame timing variation through to the 120 Hz phone in two of the five trials. No Android pacing or phase-lock changes were made.

## Protocol

Reprocessed the ten [M2 trials](fold5-m1-m2.md) and ten new Cyberpunk 2077 trials with the same offline tools. H denotes the 60 Hz phone and V the 120 Hz phone. The host virtual display ran at 120 Hz throughout. Each series used H V V H H V V H H V. All runs used a 60 FPS game cap, frame generation off, 1440p60 HEVC SDR, 50 Mbps configured, Adaptive 1.1, ULL on, and SurfaceView preview. Game summaries, Windows mode samples, WGC monitor logs, compositor periods, complete scene coverage and game exit were checked. A preliminary attempt lost the compositor report when the Android marker vanished during a read. The collector now tolerates that race. The trial was repeated and the incomplete attempt excluded.

## Results

Values are medians across five runs unless marked as pooled or totals. Timing is in milliseconds. Latency starts at the WGC callback queue and ends at matched compositor presentation. It excludes render work before callback, physical scanout and input. Fresh FPS counts presentations with an identifiable capture handoff per scene second. A new capture may show identical pixels. The observed presentation interval and scene boundaries differ slightly.

|Measure|60 Hz M2|60 Hz M3|120 Hz M2|120 Hz M3|
|---|---:|---:|---:|---:|
|Queue to pickup P50|8.854|1.395|8.621|0.008|
|Queue to pickup P95|10.155|2.359|9.990|0.013|
|Callback to presentation P50|56.12|50.84|38.20|31.83|
|Callback to presentation P95|67.38|58.91|46.12|39.19|
|Capture handoff to presentation P50|50.12|49.47|31.61|31.30|
|Capture handoff to presentation P95|56.17|57.75|37.51|38.44|
|Surface submission to presentation P50|36.16|35.40|17.01|17.31|
|Handoff FPS|59.88|59.89|59.86|59.91|
|Fresh presented FPS|59.80|59.86|59.05|59.92|
|Presented FPS|59.84|59.92|59.12|60.00|
|Handoff interval standard deviation|0.40|2.03|0.47|1.21|
|Presentation interval standard deviation|0.97|0.76|2.16|1.84|
|Even cadence, median run|99.77%|99.84%|94.73%|95.51%|
|Expected slot count, pooled|99.67%|99.61%|95.41%|87.82%|
|Gaps ≥25 ms, total|63|74|84|82|
|Gaps ≥50 ms, total|1|1|22|0|
|Gaps ≥100 ms, total|0|0|2|0|
|Pending replacements before accepted pickups, total|25|0|53|0|

[All 20 trials](fold5-m3.csv) include slot counts, trace quality and clock uncertainty. Median run cadence uses a quarter stream-period tolerance. The pooled score divides the number of intervals spanning exactly one refresh at 60 Hz or two at 120 Hz by all observed intervals. At 120 Hz, three slots can fall just below 25 ms. A strict 25 ms threshold hides much of the new short-long alternation. One-slot intervals rose from 341 to 1,155 and three-slot intervals from 467 to 1,129. V1 and V2 scored 80.79% and 68.05% even cadence. V3–V5 scored 97.32%, 97.32% and 95.51%. The median alone obscures the regression.

For consecutive host frames with decoder output in the scene, WGC callback interval standard deviation was 6.11 ms in V2 and 0.54 ms in V3. First-send jitter was 6.25 ms and 0.56 ms respectively. This suggests M3 exposed uneven source timing before the network. The new series recorded no 100 ms freezes. Two M2 freezes coincided with a Wi-Fi scan, so their absence cannot be credited to M3. The series were historical, not interleaved across builds. Median P95 clock half-bounds ranged from 3.74 to 3.97 ms. The single-clock queue reductions are more reliable than small latency differences between groups. Minimum M3 presentation coverage was 99.86%, with 37 lost Android trace events and zero host trace losses.

## Implementation and next decision

The Windows scheduler observes WGC sequence numbers including replaced pictures over at least 16 stream periods. It uses legacy pacing while learning and after timeouts, discontinuities or stalls. A capped or slower source may wake the consumer on arrival within a bounded half-period of credit. Pickups remain at least two thirds of a period apart. Sustained surplus uses a stream timer and the newest pending picture. The tighter of the display-adjusted interval and the encoder limit governs the budget. The encoder avoids a second early rejection for scheduled windows. Static refresh and keyframe handling remain intact.

All 38,430 measured M3 handoffs used arrival mode. The surplus path and stall transitions were exercised in native tests, not as separate hardware workloads. The final host build adds a rollout gate after the ten measurements, with the same scheduler enabled for benchmark windows. Normal gameplay uses legacy timing. To compare locally, set the host process environment variable **ECHOSTREAM_CAPTURE_SCHEDULE** to **source** for window capture or **legacy** for the prior policy, then restart the host. Unset it to restore defaults. Desktop capture is unaffected. The gate was unit-tested and the final engine started successfully. Live gameplay with the override has not been tested.

Before considering a gameplay rollout, test a host-only fallback that smooths irregular arrivals and preserves immediate pickup for stable sources. Use pooled slot counts, worst-run cadence and queue age as joint checks. M4 remains pending review.
