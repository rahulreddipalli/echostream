# M3.1 · Adaptive host smoothing on the Fold 5

**Keep ordinary gameplay on M2.** M3.1 improves the worst 120 Hz run and pooled cadence relative to M3 but trades away some latency. The 120 Hz pooled score is still below M2. The benchmark default and the local ECHOSTREAM_CAPTURE_SCHEDULE=source override now use M3.1. The legacy override selects M2. No Android pacing changes or phase locking were introduced.

## Method

Repeated the [M3 protocol](fold5-m3.md) with five 60 Hz phone trials and five 120 Hz phone trials in H V V H H V V H H V order. Each used a 120 Hz Windows virtual display, Cyberpunk 2077 at a 60 FPS cap without frame generation, 1440p60 HEVC SDR, 50 Mbps configured, Adaptive 1.1, ULL on and SurfaceView preview. Verified active modes, coverage, game settings and game exit. All ten trials are included. The [run table](fold5-m31.csv) contains M3 and M3.1. The [previous table](fold5-m3.csv) contains M2. Cohorts are historical, so source and network conditions vary.

Latency goes from the Windows capture callback queue to matched Android compositor presentation. Input, game rendering and physical scanout are excluded. Fresh shown FPS counts presentations with matching capture handoffs and does not establish unique pixels. Jitter is the standard deviation of presentation intervals. Values are medians across five runs, except pooled slot counts, worst runs and totals. Expected cadence means one refresh per video frame at 60 Hz and two at 120 Hz. A strict 25 ms threshold can miss three-slot intervals on a 120 Hz display.

|Measure|60 M2|60 M3|60 M3.1|120 M2|120 M3|120 M3.1|
|---|---:|---:|---:|---:|---:|---:|
|Queue P50, ms|8.85|1.40|9.08|8.62|0.008|0.53|
|Queue P95, ms|10.16|2.36|10.12|9.99|0.013|9.03|
|Latency P50, ms|56.12|50.84|54.19|38.20|31.83|34.64|
|Latency P95, ms|67.38|58.91|64.93|46.12|39.19|42.91|
|Fresh shown FPS|59.80|59.86|59.87|59.05|59.92|59.84|
|Presented FPS|59.84|59.92|59.92|59.12|60.00|59.91|
|Host handoff jitter, ms|0.40|2.03|0.74|0.47|1.21|1.05|
|Presentation jitter, ms|0.97|0.76|0.66|2.16|1.84|1.88|
|Pooled expected cadence|99.67%|99.61%|99.82%|95.41%|87.82%|94.09%|
|Worst run even cadence|99.06%|98.90%|99.69%|92.79%|68.05%|88.14%|
|Gaps ≥25 ms, total|63|74|35|84|82|103|
|Gaps ≥50 ms, total|1|1|0|22|0|24|
|Gaps ≥100 ms, total|0|0|0|2|0|4|
|Replaced pictures, total|25|0|0|53|0|5|

Minimum presentation coverage was 99.85% in the new series. There were 26 lost Android trace events and zero host trace losses. Median P95 clock half-bounds were 3.71 and 3.83 ms. Small cross-machine latency changes are uncertain. Queue timings use one clock.

## What changed

For arrival-driven capture, project the last 24 consecutive callback times onto the current stream slot. Trim two samples at each end. Enter smoothing when at least four adjacent phase changes exceed 20% of a period and the trimmed spread reaches 25%. Stay active at lower thresholds to avoid repeated switching. Ignore spreads above 75% and clear history on sequence gaps, stalls and surplus capture. Aim near the later phase and limit the correction to 10% of a period per picture. Remove the added margin by one sixteenth of a period per picture when arrivals settle. The existing rate budget and minimum pickup spacing still apply. Stage 20 value 3 identifies a pickup scheduled using smoothing.

* H1–H3 used smoothing for almost every pickup. Median queue times were 9.08–9.33 ms. H4 and H5 used it for fewer than 6% of pickups and both measured about 0.009 ms median queue time.
* V1 had 6.14 ms callback jitter and 1.05 ms handoff jitter, with 96.88% even cadence. V2 mixed arrival and smoothing, briefly entered surplus, replaced five pictures and scored 88.14%. V3 and V4 had a median queue below 0.01 ms and over 96% even cadence.
* V5 contributed all four freezes. Host sends across the affected frames were 16.14–17.01 ms apart. First kernel packet gaps reached 98.25–159.73 ms. Three freezes began inside a recorded Wi-Fi scan window, one outside. Coincidence does not establish cause. Feedback windows reported no missing packets or frames.
* The native tests exercise stable input, alternating half-period offsets, margin release, producer bursts, stall resets and surplus transitions at 30, 60, 90 and 120 FPS. Only 60 FPS was tested here on hardware.

Before expanding the rollout, investigate transitions on the mixed V2 trace and repeat matched irregular-source trials. Check whether the same cadence can be achieved with less waiting. M4 remains pending.
