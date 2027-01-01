# EchoStream performance roadmap

The goal is smooth, low-latency game streaming without per-game tuning. Start with Windows and Android. Keep normal pairing, pinned read-only host access and existing decoders intact. Changes to pacing, capture policy and network behaviour require a separate review after the measurement milestones. Keep opt-in hardware controls out of this work.

See the [Fold 5 M1 and M2 measurement checkpoint](fold5-m1-m2.md) for tested profiles, anomalies and follow-up.

## Success criteria

Use callback arrival as the first causal Windows observation. On the Fold test rig the WGC SystemRelativeTime timestamp could be later than arrival. Preserve it as a separate display-grid reference.

Provisional targets for a healthy LAN and a host capable of the requested frame rate. Report game frame times alongside these targets. A slow game, a static scene or fractional refresh ratio changes what is attainable.

|Stream FPS|Median callback queue to presentation|P95|
|---|---:|---:|
|60|under 25 ms|under 35 ms|
|90|under 22 ms|under 30 ms|
|120|under 20 ms|under 28 ms|

Aim for 99.9% fresh frames in moving scenes with sufficient source FPS, 99.9% expected cadence at integer ratios, interval standard deviation under 0.5 ms there, and zero avoidable 100 ms freezes. Track P99, worst interval and clusters. Use the allowed alternating slots for fractional ratios. Aim for WGC queue residence below 2 ms, clock half-bound below 1 ms, at least 99.9% trace and presentation coverage and under 0.1% unmatched events. Publish shortfalls. Compare run-level distributions and avoid claiming gains within clock or run variation. Physical input-to-photon needs an external measurement.

## M1 · Measurement integrity (phase 1)

* Carry a WGC sequence and original SystemRelativeTime through queue arrival, pickup, timer due/wake, handoff and encode. Count pending replacements and early rejections separately. Keep old handoff latency for historical comparisons. A fresh capture may still contain identical pixels.
* Join conversion return, encoder call, bitstream, packetisation, FEC, submission and send completion by stream frame. CPU return does not establish GPU completion. Distinguish requested bitrate, negotiated video budget and actual bytes.
* Trace kernel receipt, socket reads, assembly, recovery, decode unit, codec queue, output, Adaptive decision, release and compositor presentation. Show queue depth, actual and selected slots, signed deadline slack and errors. Flag missing kernel stamps, ring overflow, unmatched IDs, coalescing, discontinuities and refresh changes. Treat gaps in observation as unknown.
* Use bounded four-timestamp clock exchanges and fresh samples only. Show error alongside cross-device estimates. SurfaceFlinger reports compositor timing. It cannot measure panel scanout. Separate submission, timestamp request, predicted presentation and observed presentation.
* Correlate incidents with scene, game frames, packet bursts, RSSI, link rate, scans, thermal state and foreground status where available. Keep identifiers and raw captures local. Compare tracing on/off and preview/fullscreen overhead before generalising.

## M2 · Reproducible experiments (phases 2–3)

Open **Stream Benchmark → Benchmark rates**. Choose stream FPS, Windows virtual display Hz, phone Hz and Mbps independently. Auto retains defaults including Cyberpunk's 60 FPS request. Resolution, HDR and codec come from streaming settings. Choose workload, renderer, pacing, lead and ULL on the benchmark page. The game cap is independent and is verified from Cyberpunk's result. Record actual modes, codec and decoder hint. Discard mismatched configurations from matched comparisons.

1. Preserve game and device settings, use the same game build, route and graphics preset, disable frame generation, verify the game can hold its cap. Start the companion before starting the test. Save the matching host traces before rotation. Require scene preroll and tail, a clean game exit and the correct monitor. Align from scene duration and result write time, an estimate. Keep invalid runs with reasons.
2. Anchor the Fold 5 with Cyberpunk 1440p60 HEVC SDR, 50 Mbps, game capped at 60, SurfaceView preview, Adaptive 1.1 and ULL on. Alternate host/phone 120/60 and 120/120. Repeat five times per condition and compare to the corresponding historical runs. Keep 1.0 separate. Use medians of runs and spread. Keep the first cold run visible.
3. Expand one variable at a time. Screen 60/60, 60/120, 90/90, 120/90, 120/120, 180/90 and 240/120 where supported. Test stream 30/60/90/120, source below/equal/above stream, 10–100 Mbps, 1080p/1440p, AVC/HEVC/AV1, SDR/HDR and ULL off/on. Flag unsupported modes. Repeat meaningful cases on the Find N6, additional vendors and the laptop.
4. Use five-minute Steady, Dynamic and Extreme synthetic runs across Latest, Balanced and Adaptive. Alternate rapid movement and Extreme order. Follow with real gameplay, fullscreen and long thermal soaks. Retain timeline, per-run reports, rejection reasons and comparison summaries. Recheck overhead and audio sync. Stop for review before M3.

## M3 · Source-aware host capture (phase 4)

[Fold 5 M3.1 checkpoint](fold5-m31.md) · Adaptive smoothing improved pooled cadence over M3 at the cost of some latency. The source override and benchmark default now select M3.1. Keep M2 for ordinary gameplay while mixed arrival patterns remain inconsistent.

[Fold 5 M3 checkpoint](fold5-m3.md) · The experimental scheduler reduced queue time and sometimes amplified source jitter. Benchmark windows use M3 by default. Keep M2 for normal gameplay until the cadence regression is resolved.

Classify unknown, source-limited, surplus, static and stalled states using original arrival intervals, queue age, overwrites, capture timeouts and encoder pressure. For capped sources experiment with arrival-driven pickup. For surplus sources test bounded freshest-frame selection near the encode deadline. Coordinate the early-frame reject threshold with capture. Limit waits and repeats, preserve static refresh and keyframe recovery, reset on scene or mode change. Compare age, unique frames, CPU load, encode intervals and presentation tails. Keep the existing path as fallback.

## M4 · Android presentation (phase 5, complete)

[M4.1 measurements on the Fold 5](fold5-m41.md) cover the fixed leads, immediate release and the Android deadline control. The sweep used 1.1 as its reference.

Measure how much of each extra display period comes from the platform deadline, intentional cadence spacing, codec queue and compositor. Compare 1.1, 1.0, 0.9, 0.75, 0.6, 0.5 periods and immediate release behind benchmark switches. Evaluate a bounded dynamic safety margin only after measuring misses. Recover from bursts without accumulating latency. Test fractional refresh and variable modes, runtime refresh switches, decoder backpressure and stale timing fallback. Treat ULL as an independent decoder setting. Require consistent tail improvements without more stutter or drops.

[M4.2 measurements on the Fold 5](fold5-m42.md) compare all four presets against fixed Adaptive 1.1 with ULL on. Auto and Smoothest were implemented and evaluated. Keep fixed 1.1 as the gameplay Adaptive default because Auto's lower 120 Hz surface latency came with less even cadence. Balanced was steadier than Smoothest at 120 Hz.

[M4.3 fullscreen trials on the Fold 5](fold5-m43.md) evaluate Adaptive Auto's revised cadence recovery against fixed 1.1 and Balanced with a 120 FPS game cap and 60 FPS video. Test fractional rates, runtime mode switches and a second device before changing the default. Host phase locking remains a separate experiment.

### M4.4 and M4.5 · Diagnose before tuning

[M4.4 frame-by-frame analysis](fold5-m44.md) reconstructs the 112 Auto cadence misses on the 120 Hz Fold 5. Separate preferred-slot availability, scheduler decisions and actual display errors. Track packet delivery spread and readiness against the original deadline, including the frames that recover immediately.

[M4.5 host matrix](fold5-m45.md) keeps the phone at 120 Hz and video at 60 FPS. It tests game cap and host display independently where possible. These results apply to this workload and the benchmark capture path. The 120 FPS cap on a 120 Hz host supplied steadier encode timing than a 60 FPS cap and used substantially less GPU than uncapped. Keep the gameplay defaults unchanged pending review.

### M4.6 · Offline replay completed

[M4.6 replay and packet delivery](fold5-m46.md) covers 21 archived Adaptive traces and four Balanced delivery controls. Staying on the new phase after an isolated miss cut long–short pairs. Allowing up to ⅛ or ¼ refresh of adaptive budget improved scheduled cadence against fixed 1.1 on all 16 Fold 120 Hz inputs. Neither met the cadence goal. The older Find N6 trace had poor model agreement. Keep fixed 1.1 as the gameplay default.

The largest timing changes appeared between host submission and phone kernel receipt. The prior frame's spread proved weak as an advance warning. Seek actual transmit timing and compare packet trains across sizes and network conditions before attributing the variation to Wi-Fi. Capture the exact scheduler input timestamp, unconstrained target, timeline resets and codec feedback before relying on small replay differences.

### M4.7 · Benchmark variants measured

[Fold 5 fullscreen measurements](fold5-m47.md) cover 24 Cyberpunk runs. Benchmark-only A keeps the new phase, B adds up to ⅛ refresh of dynamic allowance and C up to ¼. C reached 99.23% even presentation at 120 Hz versus 98.48% for fixed 1.1 and 99.73% for Balanced. C spent 0.59 ms longer after decode than fixed and 18.21 ms less than Balanced. At 60 Hz all six policies exceeded 99.9% even presentation. Keep fixed 1.1 in gameplay. C remains experimental.

### M4.8 · Fold 5 matrix complete

[48 fullscreen Cyberpunk trials](fold5-m48.md) tested C, fixed 1.1, Auto and Balanced at 20 and 50 Mbps with 60, 90 and 120 FPS streams on a 120 Hz Fold 5. Keep fixed 1.1 as the gameplay default. C led Adaptive cadence at 60 and 90 FPS, with a latency cost at 90 FPS. C did not consistently improve 120 FPS. This checkpoint covers one phone and one game.

### M4.9 · M4 complete

[18 scored Fold 5 Cyberpunk runs](fold5-m49.md) close Android presentation work for this milestone. Balanced now schedules fractional rates against accumulated due times. At 90 FPS on 120 Hz it improved from about 60 to 89.11 fresh FPS with 97.65% ordered cadence, just below 98%. C retains its readiness history through isolated 1:1 misses. Its positive allowance rose from 4–8% to 65–80% of decisions at 120 FPS and 50 Mbps.

**Keep fixed 1.1 as the Adaptive gameplay default.** C improved cadence at 60 and 90 FPS but added 3.30 ms median decoder-output-to-display time at 90 FPS and showed no repeatable advantage at 120 FPS. Keep C benchmark-only. Retain the existing manual choices. These results cover one phone at one display rate and bitrate. Require wider validation before changing defaults.

M4 is closed with remaining performance targets tracked across milestones. Retain the Fold 1440p60/120 Hz screening goals of ≥99.5% even cadence, ≤0.6 ms jitter, ≤17 ms median decoder-output-to-display, ≤35/45 ms median/P95 callback-to-display and ≥59.8 fresh FPS. Track ≥98% ordered cadence at 90/120 and ≥99% at 120/120 with sufficient source frames. Do not mask drops or tail stutter with averages.

**Next is M5 clock quality.** Start with passive measurements at 60 FPS on 120 Hz using fixed 1.1 and Balanced as references. Validate uncertainty, drift and reset behavior before testing steering. Keep fractional cadence and 1:1 supply limits as separate controls. Carry the ~115 FPS capture limitation into host capture follow-up and packet delivery stalls into M6. No phase steering has been enabled.

### Architecture and validation across rates

Optimise the whole pipeline for the freshest frame that can reliably meet its presentation deadline within the selected preset's latency budget. Express time in both milliseconds and fractions of the **observed** video and display periods. Treat game production rate, Windows capture cadence, encoded stream rate and phone refresh as independent inputs. Track actual bytes per frame and available delivery time alongside the configured bitrate. Preserve user-selected quality settings. Keep hardware and title-specific measurements out of general policy constants.

* Sweep low, medium and high bitrates within each device's supported range, including large frames, changes in scene complexity, link contention and CPU/GPU load. Compare at constant FPS and at similar bits per frame. Record configured, negotiated and measured rates separately. Do not infer link headroom from configured Mbps alone.
* Include 30, 60, 90 and 120 FPS streams, 59.94/119.88 Hz variants and supported 60/90/120/144 Hz displays. Test 1:1, integer multiples, fractional ratios, slower displays and mid-stream refresh changes. For fractional ratios check both slot distribution and order over time. For slower displays measure intentional skips separately from missed feasible deadlines.
* Exercise source-limited, surplus, static and changing sources. Measure capture freshness, encoder and network interval tails, decoded readiness, queue depth, actual presentation, sustained thermal behaviour and battery cost. Report per-stage costs alongside the full chain. Compare across sessions and devices before adopting defaults.

### Frame pacing presets

Use the selected preset to set the latency and smoothness priorities. Adjust how it runs using the device's observed refresh rate, stream cadence, presentation timing reliability and decoder behavior. Fall back to a compatible policy with the same priority when timing is unreliable. Keep resolution, stream FPS and bitrate under the user's control.

* **Lowest Latency** prioritizes the newest frame and the earliest feasible refresh.
* **Balanced** keeps the inherited display-timed queue as a stable option and a benchmark reference.
* **Adaptive** uses measured timing to balance latency and even presentation, and releases extra wait after bursts.
* **Smoothest** can use more bounded buffering to absorb jitter. Validate how much it improves cadence over Balanced and what that costs in latency.

Keep device-aware tuning automatic by default. Put supported manual pacing overrides under **Advanced**, with an **Auto** value that follows the selected preset. Show the effective policy and any fallback in diagnostics and benchmark exports. Validate the presets at matched stream settings on the Fold 5 and Find N6 before choosing defaults.

## M5 · Clock quality and optional phase locking (phases 6–7)

First design continuous low-overhead clock tracking with offset bounds, drift, RTT outlier rejection, reconnect and suspend resets. Validate against injected drift and asymmetry. Clock mapping alone never steers capture.

### Wired control before M5 · complete

[18 Ethernet runs matched to M4.9 Wi-Fi](fold5-m49e.md) reduced P95 frame spacing changes from first host submission to receive completion by 64–65% at each rate. Fixed 1.1 at 60 FPS reached 99.28% cadence and 29.39 ms capture-to-display P50. Completed-frame-to-display P50 remained around 20 ms. Keep 1.1 and use both links for passive clock validation. The 90/120 fractional cadence and 120 FPS host supply limits persist. M5 has not started.

Optimise for variable Wi-Fi and use direct Ethernet as the control. Base timing decisions on observed delivery and deadline reliability. Keep the fast path on stable links. Separate persistent phase error and clock drift from transient delivery spikes. Measure recovery after a burst before adding extra queue time.

For replication, repeat the [M4.9 matrix](fold5-m49.md) on the Fold 5 over direct Ethernet before enabling steering. Preserve all 18 trials in the original order, including the extra 60 FPS pair. Match the game cap, 120 Hz displays, fullscreen 1440p HEVC SDR, 50 Mbps, frame generation off, ULL on and M3.1 capture. Verify the paired host address, interface byte counters and actual rates. Keep ADB traffic light and defer trace exports until after each scene. Record USB versus TCP debugging, power state and thermals as possible confounders.

Compare run distributions against all Wi-Fi trials. Keep best individual runs as references only. Report host supply, packet span, first packet to display, complete frame to display, decoder output to display, surface submission to display, cadence, gaps and clock uncertainty. Use the same-clock phone measurements to separate network delivery from downstream costs. A historical comparison cannot isolate network effects fully. Repeat matched Wi-Fi controls if the difference drives a policy change.

### Fullscreen refresh selection · reference for M5

Test whether a phone running at the stream FPS (1:1) can keep its even cadence while approaching the latency of an exact higher multiple (2:1 or 4:1). Fullscreen does not guarantee a physical mode switch. Log requested and observed refresh, compositor intervals and mode changes. Keep game FPS, host Hz, stream FPS and phone Hz separate.

In [M4.7](fold5-m47.md), Fold 5 fullscreen Adaptive 1.1 at 1440p60 HEVC, 50 Mbps, ULL on and a 120 Hz host gave these two-run means. The benchmark used M3.1 capture. Retest the gameplay capture path before changing defaults.

|Phone Hz|Even intervals|Jitter ms|Decoder output to display P50 ms|Capture to display P50 / P95 ms|
|---:|---:|---:|---:|---:|
|60|99.97%|0.57|35.16|52.04 / 63.39|
|120|98.48%|1.26|16.28|34.09 / 43.36|

* Start with steering off. Alternate matched 60/60 and 60/120 trials (stream FPS / phone Hz), then repeat with steering on only after simulation passes. Compare fixed 1.1 and Balanced separately. Vary bitrate and source headroom. Measure source age, deadline misses, fresh FPS, cadence, jitter, P50/P95/P99 latency, long gaps, power and heat. A later capture of an older frame can mislead a latency comparison.
* Treat preset preferences as hypotheses. For Adaptive and Lowest Latency test integer multiples first. For Balanced and Smoothest test 1:1 first. Compare 30/60 and 30/120, native 90/90 on Find N6, and 120/120 with sufficient source supply. On Fold 5 compare Auto, a 90 Hz request, 96 and 120 Hz for 90 FPS. Neither 96 nor 120 divides evenly by 90. Score interval order and worst holds. Preserve manual overrides and never silently change video FPS.
* Proposed first gate for the clock tracker is a P95 offset half-bound below 1 ms with validated coverage under injected drift and asymmetric delay. Reject uncertain samples and verify fallback on sleep, reconnect and mode changes. Report time spent eligible for steering.
* For Fold 1440p60 aim for ≥99.5% even cadence and ≥59.8 fresh FPS with median output-to-display latency within 1 ms of the matched unsteered 120 Hz Adaptive baseline. Require repeatable results without worse tail latency, stutter or stale frames. Keep ≥99.9% cadence as the longer-term goal. The same latency at 60 Hz is a stretch goal because compositor delay may persist.
* If 1:1 meets both goals, prefer it where measured power or smoothness improves. If only 2:1 succeeds, retain that option for latency-sensitive presets. If neither benefits or timing is unreliable, keep the unsteered policy. Record upstream delivery stalls separately for M6.

### Phase-locking research and experiment

Research references for a later experiment include Nightjar fa7dd971e314117f919f97c419dad04dee2efe16 (protocol/core/src/phase_lock.rs and MediaCodecVsyncPacer.java) and Rubylight 0b1d086d7706dfe2c945cc5fa46335be6c244f94 (rust/core/media-policy/src/phase_sync.rs and rust/host/stream/src/stream/client_refresh.rs). Recheck those revisions before implementation.

* Measure pre-pacer readiness relative to the earliest feasible Android deadline. Estimate circular P10 and spread over 500 ms with at least ten observations. Send at most every 250 ms, reset after one second stale. Prototype a negotiated 16-byte v1 feedback message (candidate 0x5530, check collisions) on encrypted stream control only. Preserve compatibility when unsupported.
* Begin with one fixed-rate client and a surplus source. Simulate a 1.5 ms margin, 50% gain, 0.25 ms maximum correction per step, 1% trim ceiling and three-second timeout. Evaluate discrete 2× capture opportunities separately from irregular sources. Test 63/64 interval thresholds with 30/120-frame hysteresis. Disable steering when capped, uncertain, stale or unstable. Reset on client, display and rate changes. Compare against M3/M4 separately and combined.

## M6 · Network resilience (phase 8)

Separate Wi-Fi scans, contention, host batching and client scheduling using kernel/read timestamps and burst distributions. Test packet pacing, FEC and adaptive bitrate independently under controlled jitter, loss and competing traffic. Track recovery deadline, image quality, audio, battery and heat. Preserve user controls and stable wired operation.

## M7 · Codec and quality (phase 9)

Measure conversion, GPU queueing, encoder buffering and decoder output by codec, resolution, bitrate, HDR and vendor. Verify actual low-latency support, colour and quality. Keep known-good fallback paths and test reconnect, rotation and fold transitions. Avoid decoder rewrites.

## M8 · Interaction and audio (phase 10)

Trace controller/touch sampling through host injection and the next visible response. Validate with a high-speed camera or photodiode. Measure audio delay, underruns, drift and A/V offset over long sessions, including Bluetooth. Publish physical latency separately.

## M9 · Defaults and release (phase 11)

Select conservative profiles using observed capabilities and confidence. Expose latency, smoothness and quality choices, a diagnostic overlay and manual overrides. Invalidate stale profiles and fall back on regression. Require tests, hardware matrix, long runs, exportable comparisons and rollback before changing defaults.

## Parallel lifecycle work (phase 12)

Track a launch session independently of a window. Use Steam AppID and available process membership, creation times, ancestry, install roots and window evidence. Allow interactive launchers, hold a safe transition frame through splash/anti-cheat exits and retarget only verified windows. Protect the desktop. Close the verified game gracefully and recheck membership before escalation. Handle reconnects, PID reuse, launcher persistence and ambiguous matches. Add equivalent non-Steam providers. Exercise Elden Ring, Hitman, Cyberpunk and direct-launch games, including monitor-off, virtual display cleanup, pairing and port coexistence. Require real hardware evidence for wake and mode restoration.
