# M4.1 · Fixed Adaptive leads on the Fold 5

**Keep 1.1 as the default pending more evidence.** At 60 Hz, 1.0 is a promising latency and smoothness compromise. At 120 Hz, 0.9 delivered consistent cadence with a small reduction in median surface time. Neither reliably removed a whole refresh. Immediate release cut latency but lost fresh frames at 60 Hz and produced uneven motion at 120 Hz. No gameplay tuning or dynamic safety margin was applied.

## Method

The [per-run CSV](fold5-m41.csv) follows test order. H means 60 Hz on the phone and V means 120 Hz. Numbers are hundredths of a display period except 51, which denotes 0.5 with the Android deadline floor. Pass b reversed pass a. An ADB interruption affected H110a, so H110c replaces it in the table. All other trials including stalls count. Each row averages two run statistics, including the individual percentiles. Gap counts are totals, and the late fraction pools matched predictions. These are exploratory results.

All runs used [M3.1](fold5-m31.md), 120 Hz virtual display, Cyberpunk 2077 capped at 60 FPS, frame generation off, 2560 × 1440 HEVC SDR at 60 FPS, 50 Mbps configured, SurfaceView preview, Adaptive and ULL with Qualcomm's low-latency hint. Each trial verified display rates, capture monitor, full scene coverage, game result and game exit.

Capture measures estimated time from Windows capture callback queue entry to Android compositor presentation. Surface starts at decoder buffer submission on the phone and uses one clock. Neither includes physical scanout, input or game rendering. Fresh FPS counts presented frames with matched host handoffs, without checking pixel uniqueness. Even intervals fall within 25% of 16.67 ms. Jitter is the standard deviation of compositor intervals. Late means more than half a refresh behind the chosen target. Immediate release chooses no target.

### 60 Hz phone

|Lead|Capture P50/P95 ms|Surface P50/P95 ms|Fresh FPS|Even %|Jitter ms|≥50 / ≥100 ms|Late %|
|---|---:|---:|---:|---:|---:|---:|---:|
|1.2|53.5/59.9|37.9/42.8|59.78|99.73|0.89|0 / 0|0.00|
|1.1|51.4/62.0|35.2/42.7|59.11|99.34|3.14|14 / 2|0.00|
|1.0|50.5/56.1|34.6/39.7|59.87|99.86|0.61|0 / 0|0.00|
|0.9|51.2/58.4|36.2/43.3|59.92|99.92|0.46|0 / 0|0.00|
|0.75|49.5/58.5|34.9/41.4|59.88|99.87|0.59|0 / 0|0.00|
|0.6|48.1/55.1|33.2/40.7|59.75|99.69|1.02|0 / 0|0.01|
|0.5|49.4/60.3|32.5/42.9|58.93|98.77|2.67|14 / 0|0.25|
|0.5 floor|50.0/58.2|35.1/41.9|59.87|99.86|0.62|0 / 0|0.00|
|Immediate|38.2/48.0|22.6/30.2|56.23|93.37|4.12|0 / 0|—|

### 120 Hz phone

|Lead|Capture P50/P95 ms|Surface P50/P95 ms|Fresh FPS|Even %|Jitter ms|≥50 / ≥100 ms|Late %|
|---|---:|---:|---:|---:|---:|---:|---:|
|1.2|31.7/39.0|17.5/22.9|59.39|93.56|3.98|18 / 3|3.15|
|1.1|32.0/39.7|17.2/23.0|59.91|95.75|1.79|0 / 0|5.20|
|1.0|31.5/40.9|16.8/24.8|59.43|94.80|3.78|19 / 3|7.76|
|0.9|30.0/39.6|16.6/24.2|59.91|96.39|1.71|0 / 0|6.68|
|0.75|30.5/38.9|16.5/23.5|59.94|96.16|1.86|1 / 0|6.88|
|0.6|30.9/40.4|16.7/25.2|59.88|95.52|2.02|1 / 0|12.43|
|0.5|31.3/41.0|17.1/26.3|59.90|94.67|2.31|2 / 0|16.40|
|0.5 floor|31.1/38.6|16.7/23.1|59.93|96.99|1.61|1 / 0|6.43|
|Immediate|28.4/39.5|13.3/20.9|59.75|70.57|4.62|0 / 0|—|

## Interpretation

* The median Android deadline lead was 16.57 ms at 60 Hz and 8.23 ms at 120 Hz. Honouring that floor would make most sub-period requests equivalent. Direct sub-period trials bypass it only on a stable timeline. The pacer still reserves slots for cadence and limits the queue. The requested lead is a minimum for slot selection, not a promise of surface latency.
* At 60 Hz, 1.0 had the lowest timed surface P95. The 0.9 setting produced the highest average share of even intervals. Direct 0.6 cut median surface time further with more jitter. The 1.1 baseline's two freezes came from H110b. H110c alone measured 33.71 ms median surface time and 1.07 ms jitter. The apparent gains over the pooled baseline are sensitive to the run.
* At 120 Hz the paired 0.9 trials were 96.41% and 96.36% even. Median surface time improved about 0.6 ms versus 1.1, while P95 rose 1.2 ms. Direct 0.5 missed 16.40% of predicted slots versus 6.43% for the floor control, with no median surface benefit. The floor control had the best mean cadence but its runs ranged from 96.08% to 97.90%.
* Eight intervals lasted at least 100 ms across H110b, V100a and V120a. For those frame pairs the send intervals were 16.3–27.8 ms and frame completion intervals were 97.8–152.8 ms. The stalls were already present before decoder output. The feedback windows reported no missing packets or frames. Neither the cause of the delivery delays nor a ranking by freeze count can be inferred from this sweep.
* Across all 37 captures, game averages were 59.98–60.00 FPS. The M3.1 smoothing share varied from 0 to 45%. The clock half-bound P95 ranged from 3.41 to 4.17 ms, so small cross-device differences are uncertain. Prefer same-clock surface measurements for fine comparisons. Compositor coverage was 99.84–99.98%. Up to ten Android and eight host trace events were lost per run. The CSV preserves these counts, coverage warnings and the excluded run.
