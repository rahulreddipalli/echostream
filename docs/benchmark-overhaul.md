# Stream Benchmark

See the [performance roadmap](performance-roadmap.md) and [collection and comparison guide](benchmark-receive-trace.md).
Use the toolbar's **Benchmark rates** button for independent stream FPS, virtual display Hz,
phone Hz and video Mbps overrides. These requests last for this benchmark page. Auto uses
saved streaming preferences and the existing refresh policy. Cyberpunk defaults to a
60 FPS stream and uses its own saved game cap. Its scene window replaces the synthetic
warm-up and duration when the PC companion finds the game summary.

Open **Settings → Info & diagnostics → Stream Benchmark** on the paired Android client. Select **1 min**, **3 min**, **5 min** (default), or **Other** for a whole number of minutes from 1 to 60. The five-second warm-up starts on the first decoder surface feedback and is excluded from measured statistics. The setup inherits stream resolution, FPS, codec selection and bitrate. Pacing, experimental Ultra Low Latency, workload, renderer and live graphs are options for the test session. Ending an active run finalises its available data as an interrupted report.

## Workload

Version 2 runs on the Windows host as a fullscreen D3D11 triangle using procedural shader inputs. Dynamic repeats a 300-second cycle with eight 30-second phases and one 60-second mixed phase. Runs under 300 seconds scale the phase lengths proportionally down to their configured duration. Steady uses scrolling moderate-detail patterns, and Extreme uses dense cells, texture changes and periodic stress bursts. Motion follows elapsed host simulation time. Visible barcode rows encode an unsigned 32-bit source frame ID, cycle, and scenario metadata. The source trace records actual phase transitions and DXGI Present submissions. Its draw timing is CPU submission cost. GPU completion or physical scanout needs separate instrumentation.

Echostream's standard capture, Quick Sync/NVENC or other selected hardware encoder, packet transmission, FEC and client decoder handle the video. The workload and duration parameters are optional launch metadata understood by an updated Echostream host. A Sunshine-compatible host can still stream ordinary games. Hosts without the synthetic scene cannot run this particular workload. An older Echostream workload may accept the benchmark launch without using the requested scenario. Workload version and phase boundaries are verified by the matched host and source traces.

## Measurements

- Host and client use steady monotonic nanosecond clocks. Client-local assembly and decoder timing are directly observed. Encoder and socket events describe call boundaries. They cannot establish physical GPU completion or wire transmission time.
- Per-frame host-to-client transit and capture-to-presentation are estimated using bounded clock exchanges and carry clock uncertainty. First-packet-to-presentation begins on the client. Stage percentile values are independent distributions and should be interpreted individually.
- Host telemetry includes encoded size, packet count, FEC overhead, attempted batch size, fallbacks, socket call duration and reported send errors. Native client network counters distinguish missing packets, successful FEC and unreconstructed frames in validated sender-aligned windows. A sequence gap does not identify a physical wireless cause.
- Android reports display mode context and public ARR capability on API 36 and newer. Reported refresh is a platform mode value. Compositor presentation and physical pixel response are separate measurements. Wi-Fi metadata is best effort and excludes network identifiers.
- Decoder output and surface feedback are local measurements. Surface feedback supports suspected freeze counts when compositor evidence is missing. The ADB companion publishes recent compositor update cadence while a test runs, labelled separately from matched video FPS. The final companion report matches actual compositor timestamps to decoder submissions and gives coverage.
- A confirmed compositor interruption starts at the larger of 2.5 expected stream intervals and 24 ms. Intervals of at least 50, 100, 250 and 500 ms are noticeable, short freeze, severe freeze and major interruption respectively. Adjacent abnormal intervals merge. Unobserved collector spans are excluded. Attribution looks for the first substantially abnormal upstream cadence and leaves the cause unknown where evidence is weak.
- The native report uses bounded 0.25 ms histograms for local percentiles and exact maxima. Companion statistics use the observed samples before extrema-preserving reduction. Extreme percentiles require enough samples. Timeline time filters retain shared selection and show the whole-run statistics explicitly.

## Collection, storage and exports

The Android and Windows event producers use nonblocking bounded buffers. Diagnostics workers spool chunks during the run. Android retains a recent in-memory window for live summaries and publishes a CSV bundle after stopping. Host and source traces use bounded producer queues and background export. The client supports up to one hour of scheduled measurement. Its RTP counters retain up to 134,217,728 packets and 524,288 frame observations. Export limits and contention are surfaced as trace drops or unavailable coverage. Host traces rotate over eight slots. Android retains up to eight trace bundles within a 512 MiB budget, with the newest run kept available. Saved reports are separate from raw trace retention.

The app can save a structured report, retain a baseline, compare metrics and overlay matching timeline series, or open the system share sheet for summary and raw client files. The reports distinguish configuration differences from measured differences. Collected host CSVs remain on the host.

Run the companion while the phone is connected to ADB. The watcher supports the legacy active-run marker and the new marker with requested duration. It uses the run lifetime and a bounded grace period, de-duplicates SurfaceFlinger windows, and publishes the report for the matching Android run ID.

```text
python host/engine/tests/presentation_report.py watch --serial PHONE --output-dir benchmark-captures
```

## Remaining validation and limitations

Native app termination can bypass finalisation. Already-spooled events can remain on disk, but a process crash does not currently produce a complete report in the app. Render feedback is not frame-matched compositor presentation. Very long companion reports still require desktop-side post-processing of the frame correlations. Full-session HDR, RTX hardware, 15- and 60-minute physical runs, direct GPU timing, and a controlled tracing/graphs-overhead A/B remain unvalidated. The test framework exercises hour-sized event counts with synthetic data. The report does not infer local versus wireless packet drops, full MLO link context, or physical display scanout from missing data.

## Book5 Pro 360 validation

The Find N6 negotiated 1920×1080 at 60 FPS using Intel Quick Sync HEVC with a 50 Mbps client setting and the Dynamic workload. A 161.40-second interrupted run with Adaptive and Ultra Low Latency Off recovered 68,617 Android trace events across multiple spool chunks, with 27 trace events dropped. The report joined six actual workload phases and 9,356 presented frames to incoming packets. Over 157 sender-aligned measurement windows it counted zero missing packets and zero unrecovered frames.

This partial run measured 59.89 source present submissions per second, 33.13 Mbps average encoded payload, and a 41.80 Mbps one-second payload peak. Encoded frame sizes varied from 2,766 to 718,017 bytes. Source CPU draw submission measured 0.08 ms at P95. Run interruption occurred during dashboard scrolling on the previous layout, so the interruption counts from this session do not describe steady-state network stability. An earlier run with the experimental decoder preset hit a native MediaCodec input buffer crash whose signature is also present in logs from before the overhaul.

The updated dashboard keeps the preview and progress above the scrollable stats. In the follow-up run, scrolling preserved the same SurfaceFlinger video layer and the full 300-second measurement completed on the Book5 and unfolded Find N6. The Android decoder trace for run `501850843580484` recorded 2560×1440 at 60 FPS. The run used HEVC, a 50 Mbps client setting, Adaptive, Ultra Low Latency Off, the Dynamic workload, SurfaceView, and live graphs. It covered all nine workload phases.

| Completed run metric | Observed value |
| --- | ---: |
| Source present submissions per second | 59.95 |
| Received frames per second | 59.16 |
| Matched compositor presentations per second | 57.18 |
| Average encoded payload bitrate | 31.46 Mbps |
| Peak one-second encoded payload bitrate | 40.24 Mbps |
| Decoder input to output P95 | 9.95 ms |
| First client packet to compositor presentation P95 | 43.70 ms |
| Compositor presentation interval P99 | 44.79 ms |
| Missing packets before FEC across 293 validated windows | 7 |
| Unreconstructed frames in those windows | 0 |
| Android trace events captured / dropped | 125,302 / 28 |

The compositor trace matched 17,142 presentations to packet timestamps. It included 24 freeze incidents, with a longest observed gap of 3.53 seconds. Those gaps do not establish a network or decoder cause. The preview scales the decoded image to fit its on-screen bounds. Host encoding and decoder input use the negotiated stream dimensions. Compositor and display timing are specific to this preview layout, and a matched fullscreen comparison remains pending.

### Follow-up on the 0:42 stall

The run counted seven missing packets out of 1,047,316 across the validated sender-aligned windows. FEC recovered all seven. In the three windows spanning the stall at 0:42, the native RTP counters recorded all 13,072 original packets and all 183 frames complete. The downstream trace skips frames 2672–2791. RTP marks frames complete before handing them to the depacketizer, and the dashboard's first-packet series records timestamps for frames that produced a decode unit. The gap therefore locates missing downstream observations and cannot establish a two-second UDP receive outage.

The next measurement should correlate socket receipt, RTP completion, depacketizer output and decode-unit handoff for the same frame IDs. Repeat on a stable link to isolate stalls before tuning pacing. Compare rapid camera movement and extreme complexity in alternating order to check whether the arrival tail follows the workload. Use matched fullscreen runs for presentation comparisons separately from preview results.
