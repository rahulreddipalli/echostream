# EchoStream performance roadmap

The goal is smooth, low-latency game streaming without per-game tuning. Start with Windows and Android. Keep normal pairing, pinned read-only host access and existing decoders intact. Changes to pacing, capture policy and network behaviour require a separate review after the measurement milestones. Keep opt-in hardware controls out of this work.

See the [Fold 5 M1 and M2 measurement checkpoint](fold5-m1-m2.md) for tested profiles, anomalies and follow-up.

**Status** — M4.9E is complete. M4.10 is the next planned step. Keep gameplay defaults unchanged until the production comparison is reviewed. M5 steering and M6 transport changes remain proposals.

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

[Fold 5 M3 checkpoint](fold5-m3.md) · The experimental scheduler reduced queue time and sometimes amplified source jitter. M3 was the benchmark default at this checkpoint. M3.1 superseded it. Keep M2 for normal gameplay until the cadence regression is resolved.

Classify unknown, source-limited, surplus, static and stalled states using original arrival intervals, queue age, overwrites, capture timeouts and encoder pressure. For capped sources experiment with arrival-driven pickup. For surplus sources test bounded freshest-frame selection near the encode deadline. Coordinate the early-frame reject threshold with capture. Limit waits and repeats, preserve static refresh and keyframe recovery, reset on scene or mode change. Compare age, unique frames, CPU load, encode intervals and presentation tails. Keep the existing path as fallback.

## M4 · Android presentation (phase 5, presentation experiments complete)

[M4.1 measurements on the Fold 5](fold5-m41.md) cover the fixed leads, immediate release and the Android deadline control. The sweep used 1.1 as its reference.

Measure how much of each extra display period comes from the platform deadline, intentional cadence spacing, codec queue and compositor. Compare 1.1, 1.0, 0.9, 0.75, 0.6, 0.5 periods and immediate release behind benchmark switches. Evaluate a bounded dynamic safety margin only after measuring misses. Recover from bursts without accumulating latency. Test fractional refresh and variable modes, runtime refresh switches, decoder backpressure and stale timing fallback. Treat ULL as an independent decoder setting. Require consistent tail improvements without more stutter or drops.

[M4.2 measurements on the Fold 5](fold5-m42.md) compare all four presets against fixed Adaptive 1.1 with ULL on. Auto and Smoothest were implemented and evaluated. Keep fixed 1.1 as the gameplay Adaptive default because Auto's lower 120 Hz surface latency came with less even cadence. Balanced was steadier than Smoothest at 120 Hz.

[M4.3 fullscreen trials on the Fold 5](fold5-m43.md) evaluate Adaptive Auto's revised cadence recovery against fixed 1.1 and Balanced with a 120 FPS game cap and 60 FPS video. Test fractional rates, runtime mode switches and a second device before changing the default. Host phase locking remains a separate experiment.

### M4.4 and M4.5 · Diagnose before tuning

[M4.4 frame-by-frame analysis](fold5-m44.md) reconstructs the 112 Auto cadence misses on the 120 Hz Fold 5. Separate preferred-slot availability, scheduler decisions and actual display errors. Track packet delivery spread and readiness against the original deadline, including the frames that recover immediately.

[M4.5 host matrix](fold5-m45.md) keeps the phone at 120 Hz and video at 60 FPS. It tests game cap and host display independently where possible. These results apply to this workload and the benchmark capture path. The 120 FPS cap on a 120 Hz host supplied steadier encode timing than a 60 FPS cap and used substantially less GPU than uncapped. Keep the gameplay defaults unchanged pending review.

### M4.6 · Offline replay completed

[M4.6 replay and packet delivery](fold5-m46.md) covers 21 archived Adaptive traces and four Balanced delivery controls. Staying on the new phase after an isolated miss cut long–short pairs. Allowing up to ⅛ or ¼ refresh of adaptive budget improved scheduled cadence against fixed 1.1 on all 16 Fold 120 Hz inputs. Neither met the cadence goal. The older Find N6 trace had poor model agreement. Keep fixed 1.1 as the default lead when Adaptive is selected.

The largest timing changes appeared between host submission and phone kernel receipt. The prior frame's spread proved weak as an advance warning. Seek actual transmit timing and compare packet trains across sizes and network conditions before attributing the variation to Wi-Fi. Capture the exact scheduler input timestamp, unconstrained target, timeline resets and codec feedback before relying on small replay differences.

### M4.7 · Benchmark variants measured

[Fold 5 fullscreen measurements](fold5-m47.md) cover 24 Cyberpunk runs. Benchmark-only A keeps the new phase, B adds up to ⅛ refresh of dynamic allowance and C up to ¼. C reached 99.23% even presentation at 120 Hz versus 98.48% for fixed 1.1 and 99.73% for Balanced. C spent 0.59 ms longer after decode than fixed and 18.21 ms less than Balanced. At 60 Hz all six policies exceeded 99.9% even presentation. Keep fixed 1.1 in gameplay. C remains experimental.

### M4.8 · Fold 5 matrix complete

[48 fullscreen Cyberpunk trials](fold5-m48.md) tested C, fixed 1.1, Auto and Balanced at 20 and 50 Mbps with 60, 90 and 120 FPS streams on a 120 Hz Fold 5. Keep fixed 1.1 as the default lead when Adaptive is selected. C led Adaptive cadence at 60 and 90 FPS, with a latency cost at 90 FPS. C did not consistently improve 120 FPS. This checkpoint covers one phone and one game.

### M4.9 · Android pacing experiments complete

[18 scored Fold 5 Cyberpunk runs](fold5-m49.md) close Android presentation work for this milestone. Balanced now schedules fractional rates against accumulated due times. At 90 FPS on 120 Hz it improved from about 60 to 89.11 fresh FPS with 97.65% ordered cadence, just below 98%. C retains its readiness history through isolated 1:1 misses. Its positive allowance rose from 4–8% to 65–80% of decisions at 120 FPS and 50 Mbps.

**Keep fixed 1.1 as the Adaptive gameplay default.** C improved cadence at 60 and 90 FPS but added 3.30 ms median decoder-output-to-display time at 90 FPS and showed no repeatable advantage at 120 FPS. Keep C benchmark-only. Retain the existing manual choices. These results cover one phone at one display rate and bitrate. Require wider validation before changing defaults.

Carry the remaining performance targets into gameplay validation and later milestones. Retain the Fold 1440p60/120 Hz screening goals of ≥99.5% even cadence, ≤0.6 ms jitter, ≤17 ms median decoder-output-to-display, ≤35/45 ms median/P95 callback-to-display and ≥59.8 fresh FPS. Track ≥98% ordered cadence at 90/120 and ≥99% at 120/120 with sufficient source frames. Do not mask drops or tail stutter with averages.

**After M4.10, revisit clock quality in M5.** Start with passive measurements at 60 FPS on 120 Hz using fixed 1.1 and Balanced as references. Validate uncertainty, drift and reset behavior before testing steering. Keep fractional cadence and 1:1 supply limits as separate controls. Carry the ~115 FPS capture limitation into host capture follow-up and packet delivery stalls into M6. No phase steering has been enabled.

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

Target automatic device-aware tuning within each preset after validation. This goal does not change the current Adaptive lead. Put supported manual pacing overrides under **Advanced**, with an **Auto** value that follows the selected preset. Show the effective policy and any fallback in diagnostics and benchmark exports. Validate the presets at matched stream settings on the Fold 5 and Find N6 before choosing defaults.

### M4.9E · Wired control · complete

[18 Ethernet runs matched to M4.9 Wi-Fi](fold5-m49e.md) reduced P95 frame spacing changes from first host submission to receive completion by 64–65% at each rate. This includes host output and receive processing and cannot isolate radio delay. Fixed 1.1 at 60 FPS reached 99.28% cadence and 29.39 ms capture-to-display P50. Completed-frame-to-display P50 remained around 20 ms. Keep 1.1 and use both links for passive clock validation. The 90/120 fractional cadence and 120 FPS host supply limits persist. M5 has not started.

Optimise for variable Wi-Fi and use direct Ethernet as the control. Base timing decisions on observed delivery and deadline reliability. Keep the fast path on stable links. Separate persistent phase error and clock drift from transient delivery spikes. Measure recovery after a burst before adding extra queue time.

To reproduce the completed wired control, repeat the [M4.9 matrix](fold5-m49.md) on the Fold 5 over direct Ethernet before enabling steering. Preserve all 18 trials in the original order, including the extra 60 FPS pair. Match the game cap, 120 Hz displays, fullscreen 1440p HEVC SDR, 50 Mbps, frame generation off, ULL on and M3.1 capture. Verify the paired host address, interface byte counters and actual rates. Keep ADB traffic light and defer trace exports until after each scene. Record USB versus TCP debugging, power state and thermals as possible confounders.

Compare run distributions against all Wi-Fi trials. Keep best individual runs as references only. Report host supply, packet span, first packet to display, complete frame to display, decoder output to display, surface submission to display, cadence, gaps and clock uncertainty. Use the same-clock phone measurements to separate network delivery from downstream costs. A historical comparison cannot isolate network effects fully. Repeat matched Wi-Fi controls if the difference drives a policy change.

## M4.10 · Gameplay integration and production parity (planned)

M4.9E closes the presentation experiments. M4.10 brings the validated options to the player and establishes a production reference before M5. Keep the timing algorithms fixed during integration so that changes in settings, renderer choice and launch configuration can be tested independently.

### What the evidence supports

* **Inherited behaviour.** The [host import](../host/engine/native/SOURCE-NOTICES.md) and [Android import](../client/android_engine/UPSTREAM.md) already include hardware codecs, GameStream transport, packet batching and pacing, FEC, display scheduling, Wi-Fi locks and low-latency options. EchoStream integrated them into its own player. The new work includes capture policy experiments, explicit presentation slots, adaptive margins, corrected fractional scheduling, Ethernet tethering support and correlated frame traces.
* **Direct fix.** [M4.8](fold5-m48.md) measured about 60 fresh FPS for Balanced at 90 FPS on 120 Hz. The inherited 80% release threshold was 8.89 ms, longer than an 8.33 ms refresh. [M4.9](fold5-m49.md) carried fractional due times forward and delivered 89.11 fresh FPS on Wi-Fi. That verifies the fix in EchoStream. The same threshold appears in [Artemis](https://github.com/ClassicOldSong/moonlight-android/blob/c5cf27f4dc822db0e863c4691e7a70c74bea977a/app/src/main/java/com/limelight/binding/video/MediaCodecDecoderRenderer.java#L1082) and [Moonlight Android](https://github.com/moonlight-stream/moonlight-android/blob/ac389578b6f2bfca107f21e6756355f48f56d81b/app/src/main/java/com/limelight/binding/video/MediaCodecDecoderRenderer.java#L962). Stock application behaviour needs independent testing.
* **Capture trade-off.** In the [historical 60 FPS game and stream, 120 Hz phone preview cohorts](fold5-m31.md), M2 → M3 → M3.1 took callback-to-display P50 from 38.20 → 31.83 → 34.64 ms. Pooled cadence moved from 95.41 → 87.82 → 94.09%. Earlier pickup can expose source jitter. These historical runs used EchoStream's legacy scheduler as the control. No stock Apollo build was measured.
* **Queue trade-off.** At 60 FPS on 120 Hz, Adaptive 1.1 saved about 15 ms after decode versus Balanced on Wi-Fi and 18 ms on Ethernet. Balanced had more correct intervals. These 60 FPS Balanced measurements have just one run per link. [M4.2](fold5-m42.md) also found that Smoothest could lose to Balanced on cadence. Compare the presets on latency and smoothness together, including queue depth, repeated pictures and tail gaps.
* **Delivery and presentation.** In [M4.9E](fold5-m49e.md) 60 FPS fixed 1.1 moved from 95.61% to 99.28% cadence and 35.28 to 29.39 ms capture P50 on Ethernet. Completion-to-display P50 stayed near 20 ms (19.51 to 20.02). Core gaps ≥50 ms fell from 14 to one across the full matrix. The one wired freeze already had a 133 ms gap between host submissions. At 120 FPS, 1,529 of 1,561 long wired handoffs were already late at capture arrival. Track source supply independently.
* **Fractional rates.** At 90 FPS on a 120 Hz phone, C gained 13.52 cadence points over fixed on Wi-Fi and 12.67 on Ethernet, costing 3.30 and 4.27 ms after decode. At 50 Mbps in M4.8, fixed, Auto and C scored 69.45%, 86.27% and 87.75%. Auto already accounts for most of the gap. Compare matched refresh against fractional refresh before attributing gains to jitter compensation. Auto and C also differ in recovery behaviour.

### What would count as a regression?

Compare the same metric, workload, path and settings against a named build. A change can reduce queue time while increasing missed display slots. Less buffering also leaves less room to absorb late frames on Wi-Fi. A different renderer, extra tracing or a launch override could change the measured result even with identical decoder code. Test these possibilities individually. The old-build comparison measures integration cost, the M2/M3.1 comparison measures capture policy, and a stock application comparison measures the complete product difference.

### Implementation order

1. **Freeze and describe the control.** Use revision `7a6b4d1` as the pre-integration reference. Archive local build IDs, effective settings, launch logs and test protocol. The factory preset is Lowest Latency, ULL is off, and 1.1 is the default lead within Adaptive. Normal window capture uses M2, while benchmark capture defaults to M3.1. Preserve both configurations for reproduction.
2. **Resolve one session configuration.** Share global defaults, saved settings, per-game inheritance and explicit test overrides between the player and benchmark. Record requested, resolved and observed values separately. Add **Use gameplay settings**, **Custom** and **Experimental** modes. In gameplay mode use the selected title's profile and production renderer and capture defaults. Remove implicit benchmark FPS, lead, ULL and scheduler substitutions from this mode. Keep workload, time limits, instrumentation and cleanup independent. Show the resolved choices before launch and record any runtime fallback.
3. **Expose the existing algorithms.** Retain Lowest Latency, Balanced, Adaptive and Smoothest. Under Advanced offer Standard (1.1), Device-aware (Auto), experimental Dynamic jitter compensation (C) and Custom (1.0, 1.1, 1.2). Preserve existing saved values and per-title inheritance. Keep A, B, sub-period and immediate lead experiments in the lab. Audit legacy FPS-limit and packet-loss controls before deprecation. Do not silently remap saved preferences.
4. **Carry capture policy and refresh per session.** Add Auto (initially M2 for gameplay), Standard (M2) and experimental Source-aware (M3.1) for eligible window capture. Negotiate optional fields through the existing authenticated stream launch path. Validate host limits, omit unsupported requests and expose the accepted policy. Keep the pinned read-only management API unchanged. Report any local environment override and clear overrides in scored runs except deliberate controls. Keep desktop capture unchanged.
5. **Separate display requests.** Expose Auto, match, prefer 2× and supported manual rates for the host virtual display and phone, with highest supported as a phone option. Check the active resolution, fold state, available modes and actual refresh after launch. Preserve the video FPS, resolution, bitrate and user choices on fallback. Verify reconnects and display cleanup on physical hardware.
6. **Verify the effective path.** Show renderer, policy, FPS, display modes, codec, requested/accepted ULL, bitrate, transport and fallbacks in diagnostics. Distinguish codec callbacks from compositor observations. Keep heavy tracing opt-in. Validate compatible texture fallback, Ethernet without default internet, Wi-Fi lock lifecycle and metered settings. Test ULL Auto only where support is validated. Consider Adaptive for fresh installs separately after review. Preserve existing defaults during this checkpoint.

### M4.10 tests and decision rules

* **Automated and live parity first.** Test preference migration, global and per-title precedence, disabled or unsupported policies, malformed requests, older peers, launch/resume, device rotation, folding, link changes and session isolation. Run Android pacing and configuration tests, host and engine unittests, and both Flutter suites. Track the two known controller-navigation failures separately. Compare a real game launch and its gameplay-mode benchmark on each link using the actual session fields and renderer. Check the launch path with traces off and on. Use external compositor timing for the trace-off check. Exercise all four presets in live gameplay and confirm no experimental selection leaks into a new session. Reject mismatched profiles from matched comparisons and retain the rejection reason.
* **Fold 5, 30 Cyberpunk runs.** On each of Ethernet and Wi-Fi, cross M2 and M3.1 with 60 and 120 FPS game caps, three repeats each, fixed 1.1, 60 FPS stream, 120 Hz displays, 1440p HEVC SDR, 50 Mbps, ULL on, fullscreen, frame generation off. Add three old-build M2 controls per link at the 120 FPS game cap using the legacy host override. Compare against the six corresponding new-build M2 runs already in the matrix. Check Balanced at 90/120 and C at 120/120 separately for routing regressions.
* **Find N6, 18 Cyberpunk runs on one verified link.** At 90 FPS compare 90 and 120 Hz phone modes with fixed 1.1, Auto and C, three passes per cell. Use a 120 Hz host, 120 FPS game cap, M3.1 capture, 1440p HEVC SDR, 50 Mbps, fullscreen, ULL on and frame generation off. Mark the 90 Hz comparison blocked if the panel cannot sustain that mode. Prefer Ethernet for isolation. If unavailable, use Wi-Fi for the entire matrix and label it. Verify actual modes. Compare the C-minus-Auto and Auto-minus-fixed differences within each display mode. If needed add 60/90 and 60/120 controls or separate algorithm toggles before making causal claims.
* **Scoring.** Alternate policy order, balance cold starts, verify route and thermals, use identical telemetry and move exports outside the scene. Track medians and ranges of per-run scores, full scene and 1–63 s core, fresh FPS, ordered cadence, jitter, output and capture P50/P95/P99, assembly, source age, clock uncertainty and ≥50/100 ms incidents. Inspect every freeze by stage. Treat runs as replicates. Flag a repeatable >1 ms phone-side median cost, >0.5 percentage point cadence loss, >0.2 FPS fresh loss or worse tails for investigation. These are screening thresholds. Repeat ambiguous cells before promotion.
* **Release decision.** Require exact settings parity or an explicit fallback, safe lifecycle behaviour and no unexplained reproducible regression on either link. Promote a new default only after repeatable benefit across relevant source and device conditions. Retain the existing fallback for unsupported cases. Publish limitations and stop for review before M5 regardless of outcome.

### Independent software control

Run this separately from the 48 planned M4.10 trials. For a cross-product speed claim, compare pinned stock Apollo/Artemis and Sunshine/Moonlight against EchoStream gameplay and the experimental path, plus Nightjar/Rubylight. Use identical hardware, scene, source cap, capture method where possible, display rates, actual codec and bitrate, power state and network. Separate product defaults from matched configurations and label unavoidable differences such as desktop versus window capture. Measure compositor intervals, missed or repeated pictures, traffic, GPU/CPU, heat and power externally where possible. Use a common physical input-to-photon test for absolute responsiveness. Avoid ranking products by internal counters with different timing boundaries.


## M5 · Clock quality and optional phase locking (phases 6–7)

### M5.1–M5.6 · Implementation sequence

Use one latency budget across source selection, packet delivery and Android presentation. The host should avoid handing off an old picture, the sender should complete a useful frame before its deadline, and the client should schedule the earliest reliable presentation for the selected preset. Feedback must distinguish persistent phase error from bursts. Record how much time each stage spends waiting so that independent corrections cannot silently add several buffers.

1. **M5.1 — Passive clock tracking.** Build on the [existing paired HTTPS sampler](performance-baseline.md). Maintain causal offset bounds and drift estimates from four timestamps, with RTT filtering, sample age, validity, coverage and reset reasons. Compare against the offline estimator that can use future observations. Replay all 36 M4.9/E runs where samples permit and inject known offsets, drift, asymmetry, missing samples and clock steps. Report rejected intervals and false confidence. Validate live on both links with tracking enabled and disabled. At 60 FPS the historical P95 half-bound was 3.78 ms wireless and 1.02 ms wired. Report uncertainty before interpreting cross-machine differences. No capture adjustments.
2. **M5.2 — Passive deadline feedback.** Compute decoder readiness relative to a feasible display deadline on the phone before the pacer adds wait. Track the phase across the refresh boundary, its spread, missed slots and actual presentation. Compare with post-release timing. This local interval needs no absolute PC-to-phone offset. A good clock helps attribute delay and validate the result, but cannot align the two schedules by itself.
3. **M5.3 — Replay and simulation.** Vary source headroom, discrete capture opportunities, clock drift, delivery bursts, queue pressure and display changes. Compare against a neutral controller and measure age, oscillation, convergence and recovery. Validate replay against observed unsteered outcomes before trusting predicted gains.
4. **M5.4 — Opt-in host experiment.** Negotiate bounded feedback for one fixed-rate client, initially a stable 120 Hz source and 60 FPS video. Adjust selection timing within the available source opportunities. Avoid adding a frame of age or changing video FPS. Disable on stale or noisy feedback, insufficient supply, incompatible ratios, unstable refresh, unsupported peers or mode changes. Reset to the original scheduler on disconnect. Test frozen and malformed feedback and guarantee rollback.
5. **M5.5 — Display and preset policy.** Evaluate the refresh choices below with and without steering, including true variable refresh as a separate case. Use measured modes, source cadence and preset goals. Do not force a mode because the panel advertises it.
6. **M5.6 — Validation.** Alternate controlled wired and real Wi-Fi sessions. Require lower latency or fewer misses at comparable freshness, tails, quality and power. Report the fraction of time steering could safely run, its impact while active and whole-session results including fallback. Review before promotion.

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

[Nightjar's feedback estimator](https://github.com/RamazanKara/nightjar/blob/893c875d0a6346f8dfc236b92eaea0a35db22b11/protocol/core/src/phase_lock.rs) and [Android pacer](https://github.com/RamazanKara/nightjar/blob/893c875d0a6346f8dfc236b92eaea0a35db22b11/app/src/main/java/com/limelight/binding/video/MediaCodecVsyncPacer.java) use phone-local ready-to-latch slack, including a low percentile and spread over roughly half a second. [Capture latency measurement](https://github.com/RamazanKara/nightjar/blob/893c875d0a6346f8dfc236b92eaea0a35db22b11/protocol/core/src/capture_latency.rs) is a separate clock problem. [Rubylight's host controller](https://github.com/RamazanKara/Rubylight/blob/692a8e99a6614898183e458abc0b5c5cafa2a20e/rust/core/media-policy/src/phase_sync.rs) trims intervals with safeguards for stale feedback, insufficient source rate and incompatible ratios. A 120 Hz display does not guarantee a surplus of fresh capture callbacks. Treat these designs as references. The following parameters are starting hypotheses for EchoStream.

* Measure pre-pacer readiness relative to the earliest feasible Android deadline. Estimate circular P10 and spread over 500 ms with at least ten observations. Send at most every 250 ms, reset after one second stale. Prototype a negotiated 16-byte v1 feedback message (check all negotiated identifiers first, including Nightjar’s existing use of 0x5530) on encrypted stream control only. Preserve compatibility when unsupported.
* Begin with one fixed-rate client and a surplus source. Simulate a 1.5 ms margin, 50% gain, 0.25 ms maximum correction per step, 1% trim ceiling and three-second timeout. Evaluate discrete 2× capture opportunities separately from irregular sources. Test 63/64 interval thresholds with 30/120-frame hysteresis. Disable steering when source-limited, uncertain, stale or unstable. Reset on client, display and rate changes. Compare against M3/M4 separately and combined.

## M6 · Network resilience (phase 8)

Use the Ethernet control to detect extra delay on a good path and Wi-Fi to test recovery when delivery varies. A transport label alone must never select a deeper queue. Separate the selected video bitrate from how fast each frame's packets are sent.

1. **M6.1 — Repeatable link conditions.** Record a clean wired baseline. Apply deterministic delay variation, isolated and burst loss, reordering, stalls, capacity steps and competing traffic on a controlled path. Replay seeds across policies and verify on real Wi-Fi. Record route, Wi-Fi lock acquisition and release, scans where observable, power, thermals and background traffic. A low-latency lock does not prove scans never happened.
2. **M6.2 — Locate the variation.** [EchoStream](../host/engine/native/src/stream.cpp), [Apollo](https://github.com/ClassicOldSong/Apollo/blob/0cd32abaaa141d262477d039ac447b38fe99c394/src/stream.cpp#L1464) and [Sunshine](https://github.com/SunshineStream/Sunshine/blob/ae1f07048efcce70a7a5cc4d50ba274eb185f621/src/stream.cpp#L1811) already pace packet batches at roughly 800 Mbps. Instrument target and actual batch timing, frame sizes, send return, transmit timestamps where available, kernel receipt, reads, FEC and completion. Send return cannot establish wire time. The prior frame's packet spread was a weak warning in M4.6.
3. **M6.3 — Packet pacing.** Sweep bounded burst sizes and rates at fixed video quality and FEC. Adapt to measured delivery headroom and remaining frame budget. Score first and last packet timing together. Slowing a burst can also delay decode.
4. **M6.4 — Receiver feedback.** Evaluate optional arrival and queue-growth feedback before loss, with capability checks, expiry and a fixed fallback. Compare [Rubylight pacing](https://github.com/RamazanKara/Rubylight/blob/692a8e99a6614898183e458abc0b5c5cafa2a20e/rust/core/media-policy/src/adaptive_pacing.rs) and [congestion policy](https://github.com/RamazanKara/Rubylight/blob/692a8e99a6614898183e458abc0b5c5cafa2a20e/rust/core/media-policy/src/congestion.rs). Test feedback cost and stability separately from M5.
5. **M6.5 — Recovery.** Measure deadline-aware FEC, recovery time and overhead. Preserve reference dependencies and clean decoder recovery. Report frames recovered in time, late or unusable, visible damage, audio disruption and time to normal cadence.
6. **M6.6 — Optional bitrate adaptation.** Respect explicit fixed bitrate. For opt-in adaptation bound changes by user quality limits, react to sustained pressure and restore quality promptly without oscillation. Hold resolution and FPS fixed. Isolate bitrate, pacing and FEC before combining them.
7. **M6.7 — Release checks.** Repeat across devices, rates, scene complexity and network paths. Require improved Wi-Fi tails without a repeatable clean-path latency, quality or stability cost. Include long thermal and battery runs.

## M7 · Codec and quality (phase 9)

Measure conversion, GPU queueing, encoder buffering and decoder output by codec, resolution, bitrate, HDR and vendor. Verify actual low-latency support, colour and quality. Keep known-good fallback paths and test reconnect, rotation and fold transitions. Avoid decoder rewrites. Separate conversion and NVENC submission from GPU completion and bitstream availability. Compare aligned scene frames at matched actual bitrate and quality, combining objective scores with visual checks of motion, dark gradients, detail and HDR mapping. Include decoder compatibility and thermal cost.

## M8 · Interaction and audio (phase 10)

Trace controller/touch sampling through host injection and the next visible response. Validate with a high-speed camera or photodiode. Measure audio delay, underruns, drift and A/V offset over long sessions, including Bluetooth. Publish physical latency separately. Correlate response time with the displayed frame and reported pipeline segments. Verify audio recovery through network bursts, refresh changes, pauses and reconnects.

## M9 · Defaults and release (phase 11)

Select conservative profiles using observed capabilities and confidence. Expose latency, smoothness and quality choices, a diagnostic overlay and manual overrides. Invalidate stale profiles and fall back on regression. Require tests, hardware matrix, long runs, exportable comparisons and rollback before changing defaults. Review matched product comparisons separately from improvements over prior EchoStream releases. Publish eligibility, fallback frequency, known failures and the evidence for each promoted setting.

## Parallel lifecycle work (phase 12)

Track a launch session independently of a window. Use Steam AppID and available process membership, creation times, ancestry, install roots and window evidence. Allow interactive launchers, hold a safe transition frame through splash/anti-cheat exits and retarget only verified windows. Protect the desktop. Close the verified game gracefully and recheck membership before escalation. Handle reconnects, PID reuse, launcher persistence and ambiguous matches. Add equivalent non-Steam providers. Exercise Elden Ring, Hitman, Cyberpunk and direct-launch games, including monitor-off, virtual display cleanup, pairing and port coexistence. Require real hardware evidence for wake and mode restoration.
