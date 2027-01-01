# M4.7 · Adaptive cadence experiments on the Galaxy Z Fold 5

## Policies and measurement

The Android benchmark exposes three experiments under Adaptive presentation lead. They inherit Auto's deadline margin, codec feedback, occupancy checks, fractional cadence, stale timing fallback and stall recovery. No gameplay defaults changed.

* A (stay) uses the revised phase after a missed target instead of borrowing a refresh and immediately trying to recover the old phase.
* B (small_budget) starts with A. For each decoder-ready interval subtract the nominal stream period and clip negative excess to zero. After a full stream second of samples, allow up to half the nearest-rank P90 excess, capped at ⅛ of the current display period.
* C (budget_only) uses the same formula with a ¼-period cap. Both extend the queue budget only. A later slot still has to be useful for cadence. Gaps above 1.75 stream periods clear the history, as do timeline resets.

The [24 trial rows](fold5-m47.csv) are in execution order. H and V mean 60 and 120 Hz phone refresh. The second character is B for Balanced, F for fixed 1.1, A for Auto or X/Y/Z for the new variants A/B/C. The final a/b denotes pass. Each combination ran twice in alternating display modes with a different policy order in the second pass.

All trials used Cyberpunk 2077's built-in benchmark, 120 FPS game cap, no frame generation, 120 Hz Windows virtual display and the benchmark M3.1 capture path. Android used immersive fullscreen SurfaceView, 2560 × 1440 at 60 FPS, HEVC SDR, 50 Mbps configured and ULL with the Qualcomm hint. The runner checked policy, display periods, monitor, game settings, scene boundaries and automatic game exit. No result was filtered based on performance.

Rates and percentiles are means of the two run values. Pairs and gaps are totals. Fresh FPS counts compositor presentations matched to capture handoffs. Even intervals fall within 25% of 16.67 ms. Jitter is presentation interval standard deviation. Pairs count intervals longer than the expected number of refreshes immediately followed by a shorter interval. At 60 Hz a gap cannot normally be shorter than the expected single refresh.

Capture, Output and Surface end at Android compositor presentation. They start at the Windows capture callback, decoder output and surface submission respectively. Output includes any decoded queue wait. These are pipeline measurements and exclude game input and physical scanout. Core display metrics use seconds 1 through 63 (end excluded) relative to estimated scene start. Core encode metrics use the same window relative to the first aligned encode. Full-scene tables retain stalls and scene transitions.

### 60 Hz phone

|Policy|Fresh FPS|Even %|Jitter ms|Capture P50/P95 ms|Output P50/P95 ms|Surface P50/P95 ms|Pairs|≥50 / ≥100 ms|
|---|---:|---:|---:|---:|---:|---:|---:|---:|
|Balanced|59.81|99.92|0.47|69.82/81.87|52.74/60.18|32.70/32.89|0|0 / 0|
|Adaptive 1.1|59.92|99.97|0.57|52.04/63.39|35.16/42.13|35.14/42.12|0|1 / 0|
|Auto|59.84|99.95|0.58|52.44/63.88|34.42/42.00|34.39/41.98|0|1 / 0|
|A · Stay|59.86|99.94|0.42|50.12/60.63|33.61/40.88|33.58/40.86|0|0 / 0|
|B · ⅛ refresh|59.85|99.92|0.47|49.44/62.74|33.54/42.67|33.49/42.62|0|0 / 0|
|C · ¼ refresh|59.91|99.97|0.27|49.64/61.02|32.60/40.68|32.56/40.63|0|0 / 0|

### 120 Hz phone

|Policy|Fresh FPS|Even %|Jitter ms|Capture P50/P95 ms|Output P50/P95 ms|Surface P50/P95 ms|Pairs|≥50 / ≥100 ms|
|---|---:|---:|---:|---:|---:|---:|---:|---:|
|Balanced|59.78|99.73|0.50|51.97/61.60|35.08/40.36|16.01/16.21|1|0 / 0|
|Adaptive 1.1|59.91|98.48|1.26|34.09/43.36|16.28/21.22|16.26/21.20|14|1 / 0|
|Auto|59.90|97.22|1.79|33.63/42.85|15.53/20.30|15.51/20.28|88|2 / 0|
|A · Stay|59.87|98.32|1.36|35.23/43.97|16.42/21.20|16.40/21.20|25|1 / 0|
|B · ⅛ refresh|59.85|98.75|1.58|36.53/46.09|16.47/21.68|16.43/21.62|21|2 / 1|
|C · ¼ refresh|59.89|99.23|1.09|36.41/46.35|16.87/22.09|16.83/22.05|13|1 / 0|

## Interpretation

* **120 Hz:** C was the smoothest Adaptive variant. Even intervals reached 99.04% and 99.43% across the passes versus 98.23% and 98.73% for fixed 1.1. C cut long–short pairs from Auto's 88 to 13 and recorded 16 cadence misses versus 100 for Auto. It still had 13 actual late presentations versus one for fixed. Different counters measure whether the preferred slot was available and whether the ultimately selected slot was met. Fixed does not emit the Auto miss flag.
* C's decoder-output median was 0.59 ms above fixed and 18.21 ms below Balanced. The two C runs had 33.17 and 39.65 ms capture medians. Windows callback-to-handoff medians were 1.64 and 8.16 ms. First-packet-to-display medians were 24.40 and 24.79 ms. Balanced had variable queueing too, with 30.36 and 39.80 ms output medians. Surface timing alone hides that wait.
* In the 62-second core window the 120 Hz presentation jitter means were 0.51 ms Balanced, 1.03 fixed, 1.37 Auto, 1.08 A, 1.46 B and 0.78 C. B hit its 1.04 ms cap at the median in both runs. C's median allowance was 1.76 and 1.75 ms. Those allowances are limits on extra headroom, not measured delay.
* **60 Hz:** all runs exceeded 99.9% even cadence. Fixed and C both averaged 99.97%. Core jitter averaged 0.15 ms for fixed and 0.27 ms for C. There were no two-slot recovery opportunities at this ratio. Session phase and source timing vary enough to prevent a general latency claim from these two passes.
* Eight of the nine displayed gaps ≥50 ms occurred near the scene boundary at 64.15–64.21 seconds. The other was B at 120 Hz in VYa at 28.63 seconds. There was a 73.82 ms host handoff gap, 72.58 ms host send gap, 119.37 ms kernel arrival gap and 124.97 ms presentation gap. The repeat had no ≥50 ms gap. The evidence does not attribute that stall to the Android variant. Both trials count.

## Integrity and decision

Game averages ranged from 118.86 to 119.29 FPS and encoded payload averaged 35.89–36.04 Mbps across runs. Core encode rates ranged from 59.92 to 60.02 FPS. No missing packets, missing network frames, omitted packet records or timing fallbacks were reported. Host traces lost 0–6 events and Android traces lost 2–20. Presentation coverage was 99.85–99.99%. Clock half-bound P95 was 3.43–4.05 ms. Small cross-device differences cannot establish a win.

[Offline replay](fold5-m46.md) now uses the actual stage 28 decision input when present. It matched 38,474 of 38,477 recorded release targets at 120 Hz and 38,232 of 38,461 at 60 Hz within half a refresh. These checks validate scheduling only. They do not predict compositor success or timing feedback under a different policy. Replay columns are blank for Balanced.

Keep fixed 1.1 as the gameplay default. C is a candidate for further testing. At 120 Hz it fell short of 99.5% even cadence and 0.6 ms jitter and exceeded the 35/45 ms capture targets. A single handset, scene, bitrate and two repeats cannot establish a universal policy. M4.8 has not started.
