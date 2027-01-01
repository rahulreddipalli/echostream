# M4.8 · Fold 5 frame rate and bitrate comparison

## Scope

The Galaxy Z Fold 5 ran 48 verified fullscreen Cyberpunk 2077 trials. Two passes covered four policies at 60, 90 and 120 FPS and 20 and 50 Mbps configured. We kept the M4.7 build and runtime defaults unchanged. No Find N6 runs are included. One additional pilot preceded the orientation lock and was excluded after rotation interrupted setup of the next run.

The game cap, Windows virtual display and phone were all set to 120 FPS or Hz. The client used a 2560 × 1440 HEVC SDR stream, SurfaceView and ULL with the Qualcomm hint. Frame generation was off. The host used the benchmark M3.1 capture path. Each trial checked the actual phone and host display periods, monitor, requested and host stream FPS, bitrate setting, policy, scene coverage and game exit. The order alternated rate combinations and varied policy order across passes. Wireless video used the same Fold with USB ADB. This is one game and one device. The 120 FPS workload has little source headroom.

The [run CSV](fold5-m48.csv) is in trial order. V indicates 120 Hz phone refresh. B, F, A and Z denote Balanced, Adaptive fixed 1.1, Adaptive Auto and variant C respectively. The following numbers are stream FPS and configured Mbps. Suffix a or b identifies the pass. The [incident CSV](fold5-m48-incidents.csv) includes all presentation intervals ≥50 ms with available inter-frame gaps by stage in milliseconds. The time column marks seconds since estimated scene start. Blank stages lack a complete frame join.

## Reading the scores

* Fresh FPS counts presented frames with matching host handoffs per aligned scene second. It cannot establish unique pixels. Compare with encode FPS to distinguish availability and client delivery.
* Cadence at 60 and 120 FPS counts observed presentation intervals rounded to two and one refresh respectively. At 90 FPS, each sliding window of three intervals must span four refreshes using a rotation of 1, 1, 2. This catches persistent 60 FPS playback that passes a simple one-or-two-slot check. The CSV includes both the stricter cadence score and the single-interval legal percentage. Compare cadence within a rate.
* Even perfect 90 FPS playback at 120 Hz has about 3.93 ms of interval standard deviation because of the 8.33 and 16.67 ms mixture. A low jitter score alone can reward missing frames.
* Capture, Output and Surface start at Windows capture callback, decoder output and Android surface submission respectively. Each ends at compositor presentation. Only Capture requires a host-to-phone clock estimate. Input and physical scanout are outside these timings.
* Table metrics average the two per-run values, including percentiles. Gap counts are totals. Full results include stalls and scene transitions. Secondary core windows span seconds 1 to 63 exclusive of the endpoint, referenced to scene start for display and first aligned encode for host. Signed timestamps and missing joins can cause small differences in rates across stages.

### 60 FPS

|Mbps|Policy|Encode FPS|Fresh FPS|Cadence %|Jitter ms|Capture P50/P95 ms|Output P50/P95 ms|Surface P50/P95 ms|Gaps ≥50 / ≥100 ms|
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
|20|Balanced|59.90|59.87|99.92|0.73|43.77/53.04|28.93/34.46|15.98/16.20|1 / 0|
|20|Fixed 1.1|59.89|59.88|98.86|1.50|33.03/42.16|16.93/21.48|16.92/21.48|2 / 0|
|20|Auto|59.90|59.86|98.06|1.65|30.63/39.73|15.61/19.99|15.59/19.98|2 / 0|
|20|C|59.87|59.86|99.30|1.45|31.93/40.97|16.91/21.21|16.88/21.17|2 / 0|
|50|Balanced|59.91|59.92|99.95|0.65|51.04/61.28|33.09/41.19|16.02/16.23|1 / 0|
|50|Fixed 1.1|59.91|59.90|97.47|1.53|35.03/44.55|16.04/21.04|16.03/21.04|1 / 0|
|50|Auto|59.87|59.87|96.14|2.13|33.94/43.08|15.32/20.28|15.31/20.28|3 / 0|
|50|C|59.87|59.78|98.27|2.34|36.77/45.87|16.77/22.77|16.74/22.75|4 / 2|

### 90 FPS

|Mbps|Policy|Encode FPS|Fresh FPS|Cadence %|Jitter ms|Capture P50/P95 ms|Output P50/P95 ms|Surface P50/P95 ms|Gaps ≥50 / ≥100 ms|
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
|20|Balanced|89.69|59.93|0.00|0.45|46.68/53.35|32.67/39.20|16.00/16.21|0 / 0|
|20|Fixed 1.1|89.67|89.52|72.72|4.10|27.98/34.82|13.34/17.45|13.32/17.44|2 / 0|
|20|Auto|89.70|89.33|88.35|4.04|30.34/37.36|16.86/21.69|16.85/21.68|2 / 0|
|20|C|89.60|89.36|91.42|4.04|31.15/38.18|17.26/22.45|17.25/22.43|2 / 0|
|50|Balanced|89.63|59.90|0.00|0.47|49.05/57.05|32.73/40.32|16.03/16.22|0 / 0|
|50|Fixed 1.1|89.60|89.49|69.45|4.10|29.67/37.69|13.91/17.70|13.90/17.70|2 / 0|
|50|Auto|89.69|89.48|86.27|4.06|32.08/39.61|16.66/21.96|16.65/21.95|2 / 0|
|50|C|89.71|89.45|87.75|4.01|33.36/40.72|17.18/23.06|17.16/23.04|1 / 0|

### 120 FPS

|Mbps|Policy|Encode FPS|Fresh FPS|Cadence %|Jitter ms|Capture P50/P95 ms|Output P50/P95 ms|Surface P50/P95 ms|Gaps ≥50 / ≥100 ms|
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
|20|Balanced|115.01|114.58|95.84|2.20|33.00/38.12|22.91/27.86|15.96/16.16|2 / 1|
|20|Fixed 1.1|115.45|115.19|96.14|1.80|26.50/31.27|17.04/21.13|17.03/21.12|0 / 0|
|20|Auto|114.51|113.82|95.11|2.09|25.82/30.58|16.36/20.40|16.36/20.39|1 / 0|
|20|C|115.62|114.82|96.10|2.13|26.29/30.20|16.67/20.43|16.66/20.42|4 / 0|
|50|Balanced|115.49|115.20|96.25|1.84|34.56/39.87|23.03/28.62|15.99/16.18|0 / 0|
|50|Fixed 1.1|115.15|114.51|95.57|1.98|28.42/32.66|17.06/21.28|17.06/21.27|2 / 0|
|50|Auto|114.36|113.43|94.69|2.10|27.50/32.35|16.31/20.93|16.30/20.92|0 / 0|
|50|C|114.35|113.47|94.70|2.14|27.87/32.29|16.54/20.99|16.53/20.98|2 / 0|

## Findings

**60 FPS.** C led the three Adaptive options in mean cadence at both bitrates. At 20 Mbps it averaged 99.30%, near fixed 1.1 in phone-side latency. At 50 Mbps C averaged 98.27%, below the [M4.7](fold5-m47.md) 99.23%. Neither setting cleared the 99.5% screening goal. Balanced gave the most regular motion, with a longer queue. At 50 Mbps C saved 16.32 ms from decoder output to display versus Balanced. Two freezes in one C run inflated jitter.

**90 FPS.** All four Balanced trials failed to deliver the requested rate. Decoder output averaged 89.69 FPS while surface submission averaged 59.96 FPS. Over 99.9% of intervals used individually legal lengths, but almost all were two refreshes. The [Balanced release check](../client/android_engine/app/src/main/java/com/limelight/binding/video/MediaCodecDecoderRenderer.java#L1143) waits for 80% of the stream period since the last release. At 90 FPS that is 8.89 ms. A 120 Hz callback comes after 8.33 ms, so the next release generally waits until 16.67 ms. The recorded rates are consistent with that mechanism. This needs a separate fix and a fractional-rate regression test.

C averaged 89.59% correctly ordered windows across the two bitrates, versus Auto 87.31% and fixed 71.09%. C cost about 3.60 ms more than fixed from decoder output to display. The 50 Mbps Auto and C run ranges overlapped. Avoid ranking them with high confidence from two passes.

**120 FPS.** The host handed off about 115 FPS, encoded 115.0 FPS and the Fold displayed about 114.4 fresh FPS, averaging across all 16 trials. Of 5,212 handoff intervals longer than 1.5 stream periods among consecutive source-matched frame IDs, 5,144 already had a callback gap above that threshold. This localises most long intervals to the input of the capture pipeline. It does not distinguish game presentation, Windows composition and capture callback scheduling. The game averaged about 119 FPS, leaving little room for misses. A separate matched higher-source-rate experiment would be needed to assess headroom.

The [Adaptive scheduler](../client/android_engine/app/src/main/java/com/limelight/binding/video/AdaptiveFramePacer.java) runs its cadence recovery branch only when the stream period exceeds the display period. At 120/120 the two periods are equal. C can still relax its queue limit, but it had no spare refresh for recovery. The observed readiness history reset frequently. Across C's four trials, 226–361 gaps per trial exceeded 1.75 stream periods (14.58 ms). C recorded a positive additional allowance on only 4.4–23.0% of decisions, versus 50.8–59.8% at 90 FPS and 93.7–98.3% at 60 FPS. A zero allowance is expected until a full window accumulates. Do not interpret small differences here as evidence for a 1:1 C advantage.

## Bitrate and frame delivery

Each row averages eight trials across policies and passes. Host budget is the reported video rate in the host trace. Payload is measured encoded bytes over the aligned scene. Packet span is the first-to-last kernel arrival before completion for frames with valid stamps. Assembly starts at the first socket read. These are time costs, without image-quality scores.

|FPS|Configured Mbps|Host budget Mbps|Payload Mbps|Packet span P95 ms|Assembly P95 ms|Decode P95 ms|
|---:|---:|---:|---:|---:|---:|---:|
|60|20|14.99|13.31|3.61|3.57|4.11|
|60|50|38.99|35.95|6.63|6.56|3.69|
|90|20|14.99|12.99|2.23|2.17|3.92|
|90|50|38.99|35.06|4.59|4.52|3.56|
|120|20|14.99|12.13|1.86|1.79|3.54|
|120|50|38.99|33.57|3.81|3.74|3.37|

Higher bitrate lengthened packet delivery at all three rates. Decode P95 did not rise in these trials. No packet loss, missing network frames or packet trace omissions were reported. The 38 gaps of at least 50 ms included 27 at or after 64 seconds near the scene transition. Three gaps reached 100 ms. In VB120-20a, a 125 ms presentation interruption coincided with 124 ms between first kernel arrivals. In VZ60-50b, two consecutive gaps of 150 and 108 ms coincided with completion gaps of 151 and 105 ms despite host send intervals under 18 ms. This identifies delayed delivery or completion without proving a specific radio or driver cause.

## Confidence and next work

Presentation coverage ranged from 99.85% to 99.99%. Clock half-bound P95 ranged from 3.00 to 3.99 ms. Per-run host trace loss was 0–7 events and Android loss 2–23. Thermal status was zero at all sampled points. Do not rank small cross-device latency differences inside clock and repeat variation. These trials did not test other phones, other games, lower refresh displays or changes in refresh during playback.

Keep fixed 1.1 as the gameplay default. Before considering a rate-aware rollout, address Balanced 90/120 scheduling and isolate 120 FPS source availability. Retain C as a benchmark candidate for spare-refresh and fractional ratios. M5 clock steering has not started.
