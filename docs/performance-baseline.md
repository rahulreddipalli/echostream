# EchoStream performance baseline

Baseline source revision `d761a7ba7f5537137c90792e262ec34c1ebd0508` on `main`. Start with the Book5 Pro 360 and the OPPO Find N6. Windows reports an Intel Arc 140V GPU with driver 32.0.101.8626 on the Book5. An existing log shows a 1280×720 game-window stream using Intel Quick Sync HEVC. This is a configuration observation. Record the actual encoder and capture backend for each benchmark run.

## Pipeline and correlation

The host capture backend supplies images to the conversion and encoding loops in `video.cpp`. Those loops assign frame numbers and queue the encoded packets. The broadcast thread in `stream.cpp` packetizes the output, with that frame number in the video packet header. On Android, Moonlight Common C carries the frame number into the decode unit. The JNI bridge passes it into the Artemis decoder. MediaCodec output instead identifies the frame by presentation timestamp. The embedded renderer correlates that timestamp with the decode-unit frame number using a bounded table.

The embedded Android player uses a Flutter SurfaceTexture. A MediaCodec output becoming available, releasing a buffer to the surface, compositor presentation and physical scanout are separate measurements. The existing millisecond transport and decoder timestamps retain their original meanings.

## Host trace v1

Detailed host tracing is opt-in. Start the Windows desktop host with `ECHOSTREAM_TRACE_DIR` set to an existing writable local directory, then start and end a stream. The app launches its engine with the inherited environment. The trace writes a CSV per session during teardown. Stop and relaunch the desktop host without the variable to disable capture. No audio, video payload, input or network identifiers are written.

The CSV has a schema version, a host-local launch ID, a dropped-event count and the negotiated width, height, frame rate, bitrate setting and video format. Bitrate in the header is the encoder configuration in kilobits per second. It is not a measurement of wire throughput. Format codes are 0 for H.264, 1 for HEVC and 2 for AV1. Rows contain a signed 64-bit timestamp in host monotonic nanoseconds, an unsigned 32-bit stream frame number, a stage and an optional numeric value. The frame number is scoped to the session and wraps at 32 bits. Preserve raw values through wraparound and interpret order in the context of the session. Windows uses the steady clock provided by the host toolchain. Its epoch cannot be compared with Android's monotonic clock.

| Stage | Timestamp meaning | Value |
| --- | --- | --- |
| 1 | Accepted capture output reached the encoder's conversion path | — |
| 2 | The conversion call returned successfully on the CPU | — |
| 3 | The encoder wrapper was entered | — |
| 4 | The encoded bitstream was available and about to enter the packet queue | Encoded bytes |
| 5 | The broadcast thread began processing the queued frame | — |
| 6 | The frame's packet send loop finished on the host | — |
| 7 | The host was about to submit the frame's first packet batch | — |

The first two stages only apply when the encoder receives and converts a new capture. Stage 2 does not establish GPU completion. Stage 6 does not establish delivery at the client. Diagnostic rows can be missing due to unsupported stages or a trace-buffer drop. The trace holds up to 32,768 fixed-size records. Producers drop telemetry on contention or when the buffer fills. The disabled path allocates no trace buffer and reads no diagnostic clock. A background writer exports the sealed buffer after the media threads stop. The host logs a skipped export if a previous export is still writing. Shutting down the host immediately after a stream can interrupt its export.

## First hardware run

1. Start with a short 1080p60 session on the Book5 and the Find N6. Record posture, network type, codec, encoder, capture backend and display mode. Leave current playback policies in place.
2. End the stream and check whether frame numbers link encoder output to packetization. Inspect whether freshly converted and repeated encoder inputs have the expected stages.
3. After client events are available, match their locally scoped session to the exact host run. Verify frame numbering and MediaCodec correlation before comparing timings. Cross-device elapsed times require a clock mapping with an uncertainty estimate.

## Android trace and clock exchange

Start the diagnostic APK with the trace extra, then start a stream through the app UI. The optional second extra requests 1920 × 1080 at 60 FPS for this activity instance. Relaunch without extras to use the saved preferences.

```text
adb shell am start -S -W -f 0x10008000 -n com.echostream.client/.EchoActivity --ez echo.performanceTrace true --ez echo.trace1080p60 true
```

End the stream to export `android-*.csv` and `android-*-clock.csv` under `/sdcard/Android/data/com.echostream.client/files/performance`. Each session retains up to 32,768 frame events and 512 clock exchanges. The frame trace header includes dropped writes and unmatched MediaCodec timestamps. The clock file identifies the host session and counts failed exchanges. Copy traces you wish to keep and delete the originals with ADB when finished.

| Stage | Android monotonic timestamp meaning | Value |
| --- | --- | --- |
| 1 | Native RTP queue observed the first packet of the frame's initial FEC block | — |
| 2 | The depacketizer assembled a decode unit | — |
| 3 | The native decoder bridge began submitting the unit to Java | — |
| 4 | Java was about to submit the compressed picture to MediaCodec | MediaCodec PTS in microseconds |
| 5 | MediaCodec returned an output buffer to the renderer | MediaCodec PTS in microseconds |
| 6 | The renderer submitted an output buffer to the surface | Requested render time in nanoseconds, or zero for untimed release |
| 7 | The renderer discarded an output buffer | — |
| 8 | MediaCodec reported rendering a buffer to its output surface | MediaCodec PTS in microseconds |

Stage 1 is a userspace packet observation after socket receive and protocol processing. It is available on reconstructed frames, including FEC-recovered frames. The decoder input-to-output interval includes output polling delay. Stage 8 uses the callback's timestamp. It measures MediaCodec surface feedback independently of Flutter composition, display presentation and physical scanout.

The pinned Android client samples a read-only HTTPS endpoint on a background worker once per second. The host answers only for the authenticated client's active traced stream. Android timestamps request-header submission and response-header receipt after TLS setup. The host timestamps the handler entry and response preparation. The report intersects nearby clock offset intervals widened for up to 500 ppm relative drift, ignores long exchanges and omits cross-device estimates if causal bounds are stale or inconsistent. The midpoint estimate carries half the remaining interval as clock uncertainty. This uncertainty excludes pipeline observation delays. Estimates near that uncertainty cannot resolve one-way wire latency. A drift interval is reported when the trace spans at least ten seconds.

```text
python host/engine/tests/trace_report.py host.csv android.csv android-clock.csv
```

The report verifies the host launch ID before joining unsigned 32-bit wire frame numbers. Decoder output is correlated through a bounded PTS table scoped to each embedded stream. The report can still calculate local timings when clock samples are unavailable. A percentile is omitted when the sample count cannot resolve the requested tail. Live aggregation, automated benchmark execution, replay, stability UI and instrumentation overhead measurements remain separate work.

## Book5 Pro 360 hardware run, 30 December 2026

Portal streamed over the Book5's 802.11ac connection to the folded Find N6. Quick Sync encoded HEVC at 1920 × 1080, with a 60 FPS target and a configured bitrate of 3,428 kbps. The initial run captured a 1920 × 1080 window. The final run used a 1280 × 720 game window scaled to 1080p and ran with Portal in the background. These are short game-window observations. They do not establish steady 60 FPS, full-load gameplay behaviour or physical refresh cadence.

| Final run measurement | Samples | P50 | P99 |
| --- | ---: | ---: | ---: |
| Host encoder call to bitstream ready | 1,179 | 7.53 ms | 12.75 ms |
| First host send submission to first client packet observation | 1,167 | 2.63 ms | 10.02 ms |
| First client packet to complete decode unit | 1,167 | 0.15 ms | 1.91 ms |
| MediaCodec input submission to output available | 1,167 | 2.43 ms | 7.56 ms |
| Decoder output available to surface release | 1,156 | 2.25 ms | 2.65 ms |
| First client packet to MediaCodec render feedback | 1,145 | 4.93 ms | 10.08 ms |
| Host capture handoff to MediaCodec render feedback | 1,115 | 15.58 ms | 23.93 ms |

Thirty valid clock exchanges yielded a median clock uncertainty of ±2.43 ms per cross-device sample, with a maximum of ±2.92 ms. The clock sampler reuses a dedicated paired HTTPS connection. In the earlier run without connection reuse, median clock uncertainty was ±27.05 ms. The final trace matched 1,167 frame IDs. It recorded zero host diagnostic drops, 17 Android diagnostic drops and zero unmatched decoder timestamps.

The host unittest suite, native trace-buffer test, clock-correlation tests and signed Android build passed. The Flutter suite had 134 passes, four skips and two failures in the controller-navigation shortcut tests. No instrumentation overhead comparison, compositor presentation measurement or physical input-to-photon measurement was performed.

## In-app synthetic workload

The runs documented in this baseline used the original 24-second benchmark. The current duration presets, version 2 workload, and reporting format are covered in [Stream Benchmark](benchmark-overhaul.md).

With an updated Windows host and Android client, select the paired PC and open **Settings → Info & diagnostics → Stream Benchmark**. The benchmark uses the current global stream settings, including the active foldable resolution profile and metered bitrate when applicable. It has an initial two-second warm-up and measures for about 24 seconds. The existing player shows the scene while it is measured. The normal managed window capture and encoder paths handle the stream.

The Windows workload renders a fixed shader with scrolling textures and changing fine detail. The blocks in the upper-left encode the source frame number modulo 65,536. The application is silent and requires neither a Steam launch nor an external video. It is packaged next to the host engine. The client discovers it through the paired app list and omits it from the game library. The host closes the workload when the session pauses or ends.

The report derives average encoded video bitrate from the change in host bitstream bytes between clock samples inside the measurement window. The encoder target reflects the host's adjustment for audio, FEC, and packet overhead. The measured video payload excludes those other bytes and cannot establish aggregate Wi-Fi traffic. Surface feedback timings measure MediaCodec's output surface. The shader is a repeatable stress workload and its encode complexity differs from actual games.

The benchmark network rows use the sender's packet and frame boundaries from two authenticated clock samples. **Pre-FEC packet loss** counts the fraction of original video UDP packets, data and parity, that never arrived. **Host-to-client frame loss** counts the fraction of frames submitted to the host socket that the client RTP queue never completed. **Lost data packets recovered by FEC** counts reconstructed data packets whose originals never arrived, divided by all missing data packets. Reordered packets can arrive inside the receiver's observation window. Duplicates count once. With zero missing data packets the recovery percentage has no denominator. Unsupported hosts, sender errors, or ambiguous sequence coverage can make the network metrics unavailable.

The benchmark also exports an `android-*-network.csv` sidecar. Each row covers the frame IDs between two consecutive valid host polls and includes the host sample timestamps, client request/response bounds, and raw loss and recovery counts. Join these windows to the Android frame trace by frame ID. Host sample timestamps bound the observation and differ from individual packet send timestamps.

On 30 December 2026 the Book5 Pro 360 and Find N6 completed this workflow over the current Wi-Fi link. The app showed 23.25 Mbps of average encoded video against a 24.59 Mbps encoder target, and 116.22 surface feedback events per second. In the raw host trace, seconds 5 through 25 each carried 23.41–23.63 Mbps of encoded video. P95 first-packet-to-surface feedback was 6.35 ms, and the in-app P99 feedback gap was 16.88 ms. The installed test APK displayed the synthetic video and then the report.

### Benchmark presentation timing

The Android benchmark can send decoder output to either a Flutter texture or a native SurfaceView. The SurfaceView is attached through a hybrid-composition platform view so the video has its own compositor layer. Regular Android playback uses a persistent SurfaceView on Android 14 and newer, with Flutter animating the player bounds and drawing the controls. Older versions use the texture path. A real FEZ run on the Find N6 used the same native layer and host session through fullscreen, minimise, and re-expand at a 1080p120, 32 Mbps client request.

An ADB capture can poll the SurfaceFlinger layer's recent presentation records while the benchmark runs. Start the capture before selecting **Start test**, then pull the corresponding Android frame CSV after the report appears.

```text
python host/engine/tests/presentation_report.py capture --serial PHONE --renderer surface_view --output compositor.json
python host/engine/tests/presentation_report.py report android.csv compositor.json
```

For a combined report, keep the PC companion running while the phone is connected over ADB. It notices a benchmark starting, captures compositor records, joins the Android and Windows traces, and publishes the graphs and presentation metrics to the matching report. The Windows host automatically keeps up to eight recent benchmark traces in its data directory. Normal gameplay still uses opt-in detailed host tracing. The companion reads that directory by default on the host PC.

```text
python host/engine/tests/presentation_report.py watch --serial PHONE --output-dir benchmark-captures
```

Use SurfaceView for frame-matched presentation results. The companion uses compositor capture on Android builds that lack public per-frame display presentation timestamps. Client and host graphs share the time since benchmark warm-up. Host positions use the diagnostic clock mapping and the report includes its uncertainty. Graph summaries use the underlying samples, including when the plotted series is reduced to retain extrema.

The report joins a SurfaceView presentation only when the compositor's desired timestamp exactly matches a unique timestamp submitted to MediaCodec. Some records from a single layer share the same present-fence timestamp. Treat the latest buffer scheduled for that update as the visible image and count the others as coalesced records. The report separately measures first-packet, assembled-frame, and surface-submission intervals to compositor presentation. A Flutter texture run can report the composed layer's cadence. Its layer timestamps do not identify the individual video texture sampled by Flutter.

The report shows observed presented FPS when enough compositor updates match traced video frames. Received FPS, decoder output FPS, surface submission FPS, and surface feedback FPS use the same observation window. Host encoder and sender FPS require corresponding host samples. The never-shown percentage divides the estimated count by the number of complete received frames inside the guarded presentation window. The Android benchmark labels this metric as requiring compositor capture.

Repeat estimates require high frame-match coverage, a stable refresh period, and observed intervals that are consistent with that period. A presentation gap spanning more than one refresh counts those additional slots as prior-image holds. If the ADB snapshots leave gaps, the report gives a range accounting for refresh slots that might have gone unobserved. Frames assembled within the covered window without a matching presentation are reported separately, with a guard interval at teardown. If the device chooses a lower compositor cadence than the stream, some frames will be omitted as part of that rate conversion. Panel scanout and physical pixel response remain outside this software measurement.

### Latest versus Balanced on SurfaceView

The benchmark selector offers Latest, Balanced, and Adaptive. Latest releases the newest available decoder output. Balanced uses the existing two-buffer Choreographer queue. Adaptive reads Android's predicted presentation time and deadline on API 33 and newer. Older versions use Choreographer's refresh timing to estimate those values. Each decoded frame gets the earliest feasible unoccupied refresh slot and a timestamp just before that refresh. For bursts, Adaptive bounds the delay from decoder output to the intended refresh to approximately three display periods. The earliest feasible refresh remains eligible if Android reports a longer lead time. Frames that cannot fit within the bound are discarded. The benchmark selector applies to that session. Live streams can use the same Adaptive scheduler through **Streaming performance → Video frame pacing**, including per-game overrides. The selection takes effect when the decoder is created for a new stream.

The CSV header records the mode and counts Balanced submissions, Adaptive submissions, and Adaptive submissions assigned beyond their earliest feasible slot. These counters cover the full session, including warm-up. The session report calculates presentation metrics over the measured window.

On 30 December 2026 the Book5 Pro 360 and Find N6 ran Latest, Balanced, Balanced, and Latest over Wi-Fi using the same 1080p120 HEVC workload, SurfaceView output, and 32 Mbps client request. The table uses only spans for which SurfaceFlinger reported a 120 Hz cadence. Each span covered 23.55–23.82 seconds after warm-up. The Android display stayed on Auto-select. Two captures reported a brief 90 Hz period outside the compared spans.

| Run | Received FPS | Submitted FPS | Presented FPS | Estimated repeated refreshes | First packet to present P95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Latest 1 | 117.2 | 101.2 | 87.5 | 772–776 | 22.93 ms |
| Balanced 1 | 119.4 | 117.5 | 116.5 | 54–84 | 32.72 ms |
| Balanced 2 | 119.8 | 118.1 | 117.7 | 30–56 | 32.68 ms |
| Latest 2 | 119.9 | 117.0 | 101.2 | 443–446 | 23.07 ms |

SurfaceFlinger records with a shared presentation timestamp accounted for 328 and 370 coalesced records in Latest and 0 and 2 in Balanced. The second Latest run received at least as many frames as either Balanced run and submitted a similar number, yet showed about 15 fewer frames per second. Each Balanced run traded about 10 ms of additional P95 frame age for fewer repeats. This comparison covers one host, phone, workload and Wi-Fi setup.

The first Latest run also had a 323 ms gap between the first-packet observations for frames 1416 and 1481. Those observations only exist for reconstructed frames, so the old trace cannot separate packet loss from other causes of missing or late frames. The second Latest run had four such gaps over 25 ms, compared with five in the second Balanced run. Use the second pair when interpreting the pacing difference and keep the first Latest result as a record of a disrupted run.

The follow-up ran Balanced then Latest at the same configured settings after both endpoints gained packet and frame counters. Balanced lost 6 of 61,439 packets and 1 of 2,762 frames in the sender-aligned network windows. Latest lost 12 of 62,185 packets and 2 of 2,795 frames. Neither run recovered any of those missing data packets. The 120 Hz compositor windows showed 115.8 FPS with 1.6–2.9% of received frames never shown for Balanced and 102.7 FPS with 13.6–13.9% never shown for Latest. Their first-packet-to-presentation P95s were 32.95 ms and 23.08 ms. Network windows span a slightly different interval from the compositor comparison. Latest still missed presentations in all 22 network windows in which the counters saw no packet loss.

### First Adaptive comparison on SurfaceView

The first Adaptive scheduler predicted display slots from Choreographer and enabled a one-refresh reserve for 1.5 seconds after two short decoder-ready gaps within half a second. The same Book5 Pro 360 and Find N6 ran the 1080p120 HEVC workload over Wi-Fi at the 32 Mbps client setting. The host encoded 23.36–23.59 Mbps across the four runs. The table uses 23.61–23.99 seconds of 120 Hz compositor observations per run. The sender-aligned network windows measured zero pre-FEC packet loss and zero host-to-client frame loss in all four runs.

| Run | Received FPS | Presented FPS | Estimated repeats per minute | First packet to present P95 | P99 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Latest | 118.7 | 105.6 | 856–868 | 22.81 ms | 23.79 ms |
| Balanced | 119.9 | 117.9 | 25–130 | 31.11 ms | 31.80 ms |
| Adaptive 1 | 119.9 | 111.5 | 474–514 | 24.08 ms | 30.94 ms |
| Adaptive 2 | 119.9 | 112.6 | 388–445 | 22.43 ms | 23.36 ms |

Adaptive cut P95 by 7.03–8.68 ms relative to Balanced and presented 5.3–6.4 fewer frames per second. The reserve was active for 73% and 57% of submitted frames, respectively. The first Adaptive run submitted 113.3 FPS from 120.0 FPS of decoder output. The second submitted 117.7 FPS and the compositor recorded 101 coalesced buffer records across its observation window. Both frame selection and compositor coalescing contributed to Adaptive's remaining gaps. The Windows host exited with an access violation after the Balanced run had completed. Both Adaptive results were captured after restarting it with the same configuration.

### Deadline-based Adaptive retest

The original trace contained a 16.29 ms gap between consecutive decoder outputs followed by a 2.85 ms gap. The renderer discarded the frame at the end of the short gap. All packets arrived in the corresponding measured network windows. Completed frames can still reach the renderer in bursts and compete for a display slot.

The first deadline-based implementation reserved distinct slots but allowed its scheduled delay to accumulate after a burst. Its clean run discarded only four frames and presented 117.4 FPS, with first-packet-to-present P95 of 35.19 ms. Bounding decode-output-to-target time brought the latency down. The table uses 23.74–23.87 seconds of 120 Hz observations per run at the same 1080p120 HEVC, SurfaceView, 32 Mbps client request. Effective encoded video was 23.40–23.59 Mbps. All listed runs had zero packet and frame loss in the measured sender-aligned network windows.

| Run | Renderer discards | Presented FPS | Estimated repeats per minute | First packet to present P50 | P95 | P99 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Balanced control | 9 | 118.1 | 38–116 | 28.01 ms | 33.90 ms | 34.78 ms |
| Deadline and time cap, run 1 | 19 | 117.9 | 76–131 | 19.78 ms | 24.17 ms | 25.28 ms |
| Deadline and time cap, run 2 | 14 | 118.0 | 61–124 | 18.97 ms | 31.22 ms | 32.21 ms |
| Adaptive with compositor timestamp margin, run 1 | 23 | 116.9 | 141–191 | 20.04 ms | 24.59 ms | 25.45 ms |
| Adaptive with compositor timestamp margin, run 2 | 15 | 117.8 | 75–138 | 19.59 ms | 24.91 ms | 27.44 ms |

The second capped run had stretches when the compositor presented already-ready buffers one refresh later than their assigned slot. About 17% of matched compositor records were at least one refresh late in that run. The first capped run had fewer than 1%. The second run's median stayed low while the extra refresh raised its P95 and P99.

The installed revision keeps the time cap and places the desired buffer timestamp up to 4 ms before the assigned refresh, within the same display period. Both follow-up runs kept first-packet-to-present P95 about 9 ms below the Balanced control. The first follow-up received 119.0 FPS and the second received 119.7 FPS, compared with 119.8 FPS in Balanced. The revised Adaptive runs still had a 16.65 ms P99 presentation interval, compared with 8.33 ms in Balanced. The result comes from one device and two runs with the final timestamp margin.

### Experimental decoder mode comparison

**Ultra Low Latency** in benchmark setup defaults to Off for the control. It applies to that benchmark session. The report and trace record the selected state. The optional `qti_low_latency_hint` field records whether the successful MediaCodec configuration included the Qualcomm low-latency enable key. It describes the configuration submitted to MediaCodec. The selected setting and the codec's output timing are measured separately.

The Find N6 and Book5 Pro 360 ran Off, On, On, and Off with Adaptive, SurfaceView, 1080p120 HEVC, and a 32 Mbps client setting over Wi-Fi. Each observation used 23.86–24.00 seconds of 120 Hz compositor timing. Effective encoded video was 23.05–23.60 Mbps. The HEVC decoder name stayed `c2.qti.hevc.decoder.low_latency`. The Qualcomm hint was present in both On configurations and absent in both Off configurations.

| Run | Decoder input to output P50 | P95 | P99 | First packet to actual presentation P95 | Presented FPS |
| --- | ---: | ---: | ---: | ---: | ---: |
| Off 1 | 4.37 ms | 6.44 ms | 12.89 ms | 29.39 ms | 109.5 |
| On 1 | 1.72 ms | 2.41 ms | 3.75 ms | 24.65 ms | 116.4 |
| On 2 | 1.70 ms | 2.77 ms | 4.67 ms | 24.64 ms | 110.2 |
| Off 2 | 4.41 ms | 7.31 ms | 14.05 ms | 32.17 ms | 112.1 |

Sender-aligned network windows saw 6, 14, 6, and 5 missing packets, respectively, with one, two, zero, and zero incomplete frames. Both On trials had lower decoder and presentation latency than either control. Presented FPS varied across runs. The decode stage measures MediaCodec input submission to output availability. The presentation stage ends at the compositor's reported presentation event.

### Wi-Fi comparison at the 32 Mbps client setting

Two runs on the new Wi-Fi reused the Adaptive, Ultra Low Latency On, SurfaceView, 1080p120 HEVC configuration. The home measurements used the unfolded Find N6. The new measurements used its cover screen, which briefly reported 90 Hz in one of the two runs. Each result covers about 24 seconds.

| Metric | Home Wi-Fi | New Wi-Fi |
| --- | ---: | ---: |
| Missing packets in sender-aligned windows | 20 of 122,004 | 0 of 120,572 |
| Median clock-probe RTT per run | 5.66–6.25 ms | 8.70–9.38 ms |
| Frame arrival gap P95 | 10.83–10.88 ms | 12.74–14.99 ms |
| First packet to actual presentation P95 | 24.64–24.65 ms | 24.55–24.64 ms |
| Average encoded payload | 23.56–23.60 Mbps | 22.94–23.53 Mbps |
| Presented FPS | 110.2–116.4 | 109.5–114.5 |

The new Wi-Fi delivered every packet in the measured windows. It showed higher typical probe RTT and less even arrivals in these runs. The first new run also had a one-second host-send sample of 74 FPS, so the frame-arrival and presentation results include differences upstream of the receiver. First-packet-to-presentation starts after the first packet arrives. This comparison measures the configured stream tier and does not estimate link capacity.

### Comparing rendering backends

In the paired renderer runs on the Find N6, the 120 fps HEVC source requested 32 Mbps and each renderer received approximately 23.6 Mbps of encoded video. SurfaceFlinger reported a 90 Hz period in both runs. SurfaceView matched 2,083 of 2,088 compositor updates, with P50/P95 of 22.13/26.62 ms from first packet to present and 17.63/22.19 ms from surface submission to present. Its 23.78-second observation contained an estimated 36–37 repeated refreshes. Flutter texture and SurfaceView both showed 6.05 ms P95 from first packet to MediaCodec surface feedback in the paired runs.

For the deeper Flutter diagnostic, the Android benchmark records the producer timestamp when Flutter actually samples its video texture (stage 10). The optional Perfetto report matches that timestamp to a decoder release, then matches the window buffer's compositor timestamp to a graphics queue operation on the Flutter rendering thread. The analysis accepts only one unambiguous texture sample in each matched queue interval. Capture Android graphics `gfx` atrace slices with Perfetto while running the normal compositor collector.

```text
python host/engine/tests/flutter_presentation_report.py android.csv compositor.json graphics.perfetto-trace
```

The Flutter follow-up matched 967 presentations over 11.48 seconds, with P50/P95 of 36.64/49.33 ms from first packet to compositor presentation. The Perfetto ring retained roughly half of that benchmark's window. This follow-up and the preceding SurfaceView measurement are separate runs, and only the follow-up used Perfetto graphics tracing. The difference is observed on this device under those conditions. A full-run repeat rate for Flutter is unavailable from the retained trace.
