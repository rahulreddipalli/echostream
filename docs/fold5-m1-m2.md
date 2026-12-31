# Fold 5 Cyberpunk measurement checkpoint

Tested engine and app from the work recorded in 3c844d4. No change to playback timing during the comparison. The primary historical endpoint starts at Windows capture handoff and ends at matched Android compositor presentation. It excludes WGC queue time and physical scanout.

## Protocol

Five prior and five current runs per phone mode. The new order was H V V H H V V H H V. H is a 120 Hz virtual display with a 60 Hz phone. V is 120 Hz at both ends. Each pass used the built-in Cyberpunk 2077 2.51 benchmark, borderless window, 60 FPS cap, frame generation off, 2560 × 1440 HEVC SDR, 50 Mbps configured (38,988 kbps host video budget), Adaptive 1.1, Ultra Low Latency on and the SurfaceView preview. The Qualcomm low-latency hint was recorded. The phone used Wi-Fi for video and USB ADB for diagnostics.

The initial conversion check was excluded before the series. It used a legacy counter conversion that distorted the WGC timestamp. All ten subsequent runs were retained, including freezes. The earlier series used an external display mode switch. The current host requested 120 Hz at virtual display creation. Phone refresh was also pinned temporarily for parity. WGC monitor logs, repeated Windows mode queries, compositor periods and game summaries confirmed the profiles. The game exited between trials. Each scene lasted about 64 seconds, aligned by summary write time and game duration. Export lag is unknown. Each matched window had both preroll and tail.

## Results

Medians of per-run values. Latencies and interval standard deviations are in milliseconds. Handoff FPS counts captured frames entering the stream, and fresh shown FPS counts matched presentations with a recorded handoff per scene second. These are proxies for freshness. They cannot prove that game pixels changed. Presentation FPS uses the observed compositor interval, so denominators and boundary frames differ slightly.

|Measure|H prior|H current|V prior|V current|
|---|---:|---:|---:|---:|
|Handoff FPS|59.92|59.88|59.89|59.86|
|Fresh shown FPS|59.91|59.80|59.86|59.05|
|Presented FPS|59.95|59.84|59.93|59.12|
|Intervals within ¼ video period of 16.67 ms|99.90%|99.77%|97.19%|94.73%|
|Interval standard deviation|0.54|0.97|1.43|2.16|
|Handoff to presentation P50|48.08|50.12|31.16|31.61|
|Handoff to presentation P95|57.97|56.17|39.20|37.51|
|First packet to presentation P95|50.33|50.08|31.90|29.19|
|Codec queue return to output P95|4.38|4.22|4.28|4.22|
|Surface submission to presentation P50|34.19|36.16|17.51|17.01|
|Surface submission to presentation P95|42.32|42.14|25.27|22.89|
|WGC queue to pickup P50|—|8.85|—|8.62|
|Callback queue to presentation P50|—|56.12|—|38.20|
|Callback queue to presentation P95|—|67.38|—|46.12|
|Clock uncertainty half-width P95|3.83|3.75|3.63|3.97|
|100 ms freezes across all five runs|0|0|0|2|

The new 120 Hz runs saved 19.15 ms at the surface and 18.51 ms from host handoff at the median. The surface interval uses one clock. The cross-machine estimates have several milliseconds of uncertainty. The small changes from historical latency are inconclusive. Smoothness was worse in both new groups, particularly V. This was a historical comparison. It cannot isolate instrumentation cost or prove a refresh-rate effect on host capture.

## Evidence and interpretation

* H2, V1 and V2 lost freshness upstream. V1 and V2 had 27 and 22 pending WGC pictures replaced before accepted pickups. Their handoff rates were 59.00 and 58.93 FPS. V4 and V5 had no counted replacements, presented 59.97 and 59.99 FPS and reached 97.64% and 97.66% cadence. Check queue phase and capture availability before changing the pacer.
* V2 frame 3710 had a 66.66 ms presentation interval. Host first sends were 17.01 ms apart and first kernel arrivals 17.59 ms apart. Mid-frame there was a roughly 49 ms kernel packet gap. The host submitted the frame in under 0.1 ms. Frame completion took 54.35 ms from first read. The trace cannot separate host egress, access point, radio and driver delay.
* V3 had two 108 ms freezes 4.28 and 4.47 seconds into the scene. Host send gaps were 17.41 and 16.23 ms. First kernel packet gaps were 108.12 and 106.73 ms. Both onsets were inside a recorded scan window from 2.69 to 7.74 seconds, with about 45 ms alignment half-width. This correlation warrants a controlled test. The Wi-Fi lock was observed in V4. The network feedback windows reported zero missing packets and frames across the ten runs, which still allows late delivery.
* No early rejects were recorded. There were four lost host trace events and 26 lost Android events across the new sessions. Minimum presentation coverage was 99.86%. WGC SystemRelativeTime sometimes followed queue arrival by almost a refresh. Keep its signed offset separate. Trace losses, clock width and the use of preview limit certainty.
* The available deadline margin varied across frames. In the median H run, 68.8% of timed submissions met the arithmetic cutoff for the previous refresh. This is an upper-bound opportunity estimate, not a safe earlier latch rate. Validate with actual compositor feedback before reducing the lead.

See the [per-run CSV](fold5-m1-m2.csv) for spread and trace quality. The comparison script uses nearest-rank percentiles for both cohorts.

## Rate and archive validation

Two separate one-minute Dynamic runs requested 1080p90 HEVC at 35 Mbps, with the virtual display and phone at 120 Hz. The first presented 89.84 FPS. A SurfaceFlinger sample with a 96 Hz period contained history spanning the measurement boundary, with its last presentation 102 ms after the timed window. The comparison tool conservatively rejected the mixed periods. With the phone temporarily pinned to 120 Hz, the repeat presented 89.95 FPS with 99.85% of intervals occupying one or two refresh slots, the expected lengths at 90 on 120. Only 3.11% passed the strict uniform interval rule, demonstrating why the two scores must stay separate. The companion archived both matching host and synthetic source traces. Neither trial is in the game comparison.

## Review gate

Repeat with matched tracing overhead, randomised display order and explicit scan telemetry. Separate arrival-limited capture from phone-side missed slots. Check full-screen gameplay before applying preview conclusions. No automatic lead tuning, phase locking or bitrate policy was enabled. See the [roadmap](performance-roadmap.md) and [collection guide](benchmark-receive-trace.md).
