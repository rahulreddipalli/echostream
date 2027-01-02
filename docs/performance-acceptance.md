# Gameplay acceptance protocol

A positive result means better play under the stated conditions at the user's chosen quality. A diagnostic win authorizes the next experiment. It cannot promote a default. Use the [source audit](performance-audit.md), [evidence and controls](performance-policy.md), [collection instructions](benchmark-receive-trace.md) and [baseline definitions](performance-baseline.md). Freeze the run plan before comparing variants.

## Run card

Copy once per hypothesis, attach one row per attempt and retain the raw manifests. Use opaque session IDs. Exclude credentials, private addresses, personal inputs and unrelated desktop content.

|Record|Required contents|
|---|---|
|Question|Player symptom, research pin and limitation, mechanism, target preset and regimes, predicted sign, failure case, competing explanation, no-change control|
|Build|Baseline and candidate commits plus dirty patch identifiers, binary hashes, driver/OS/build, firmware, tool/schema versions, feature flag, reset and rollback check|
|Block|Randomization seed and order, time/day, title/version, save/route, scene, player task, graphics, frame generation, dynamic resolution, VSync, game cap, foreground, warm-up/cool-down, thermal/power start, competing load|
|Endpoint|Host CPU/GPU/encoder, virtual/physical mode and capture API, phone panel/fold, refresh transitions, decoder/vendor keys and retries, surface, display and audio route, controller|
|Network|Actual interface and routes verified by byte counters, AP/band/channel, distance, signal, competing traffic, impairment script/seed, ADB route, loss/repair counters and trace overhead|
|Four configuration snapshots|Requested global and title values → resolved inheritance, metering, overrides and policy → host accepted or explicitly unknown → observed paths, modes, quality, active intervals and fallbacks. Record resolution, video FPS, bitrate, codec/profile, HDR/colour, pacing/lead, capture, ULL, renderer, host/phone Hz, FEC and transport. Distinguish omitted, rejected, ignored and unsupported.|
|Analysis|Primary endpoint and unit, smallest worthwhile change, guardrail margins, sample plan, exclusions, clock and join criteria, power cost, stop rule, incident owners, decision and limits|

A known mismatch invalidates a **matched comparison**. Retain the attempt in the operational record with the reason and replacement ID. Unsupported modes are blocked. Unknown accepted values stay unknown. Label observed-only comparisons. Never average a fallback into the requested cohort without reporting both.

## Coverage without a full cross product

|Level|Reproducible work|What it can decide|
|---|---|---|
|A · diagnostic|Automated invariants and offline replay, synthetic steady/dynamic/extreme, barcode identity, deterministic cadence and injected faults. Capped 60/120 game, 60 video, fixed 120 Hz host and phone on wired. Change one axis.|Locate mechanisms, reject unsafe ideas, reproduce prior cells.|
|B · primary|Uncapped built-in and actual interactive routes below. Record source supply and pressure, not just selected settings.|Does the benefit survive normal play? Required for every promotion.|
|C · risk coverage|Cross the same uncapped anchors with the affected device, network, rate and quality boundaries. Keep one stable reference in every block.|Who qualifies, who falls back, and what remains blocked?|
|D · sustained|30–60 min interactive sessions plus ≥2 h soak for queue, thermal, audio or lifecycle changes. Repeat reconnect, background, fold and network transitions.|Detect battery, heat, memory, drift, instability, recovery and resource leaks.|

### Workload cards

1. **B1 pressure.** Cyberpunk 2077 uncapped ultra, repeat built-in benchmark and a saved dense-city route with turns, movement and visible actions. Record original user settings unchanged for the live reference. Verify saturation by utilization, queue and GPU times. An RTX 5090-class host is one case, not an eligibility key.
2. **B2 surplus and transition.** Same uncapped route with a separate lighter graphics profile. Independently include a high-FPS lightweight title. Traverse quiet → complex → quiet, log actual crossings above and below video demand. No product requirement to change graphics.
3. **B3 variability.** Use a second title with CPU-limited crowded simulation or traversal, plus an irregular producer with asset loads or shader compilation. Record CPU per-core limits, GPU idle/busy, frame-time percentiles, cold/warm cache and loading boundaries. Retain genuine game stalls and attribute them separately. Verify the regime or label it unexercised.
4. **B4 live.** Fixed start, repeated turn/aim/press sequences at varying phases, scripted route markers plus open play. Include launch, interaction, pause/menu, static scene, scene change and return. Report input type and player variation separately. A built-in flythrough alone cannot pass.

**Minimum screen per candidate.** Automated checks and one targeted A falsifier, then one paired B1 and B2 built-in block and one ≥5 min paired B4 route on healthy Wi-Fi. Use 1440p60 HEVC SDR at the chosen reference bitrate (50 Mbps configured for continuity), measured host and phone rates and the first affected preset when applicable. If this anchor cannot exercise the mechanism, select a supported pair that can, record the reason and retain the anchor as a fallback control where available. Add one wired pair to locate delivery changes. Stop for regression or mismatched configuration. This screens cost and direction only.

**Expanded, by mechanism.** M3 add B3, static, near-threshold source and GPU/encoder backlog. M4/5 add slower displays, 30/60, 60/60 vs 60/120, 90/90 vs 90/120 and 120/120, 59.94/119.88, supported 144 Hz and adaptive transitions. M6 add controlled impairment below. M7 sample low/high bitrates, equal bits/frame and supported AVC, HEVC, AV1, SDR/HDR paths and high-rate 4K120. M8 add audio/input routes. M9 and lifecycle repeat launch, downgrade, unsupported peers and recovery. Label failures to sustain a mode. Keep high-rate work visible even if one endpoint is blocked.

**Promotion.** Independent matched blocks of B1–B4 as relevant, including live play on both phones, a second title and affected presets. Universal work covers all four. Add a distinct decoder and GPU vendor before generalizing across vendors. Include both clean and impaired links plus D. Narrow eligibility to demonstrated classes. Each release sweep rotates a pairwise subset of the remaining dimensions and repeats the anchor and prior worst case. Do not require every rate on every phone for each code edit.

### Generalisation checks

For a policy intended to operate across configurations, describe the eligible range in observable terms before tuning. Include capability limits, quality constraints, timing confidence and the resources it consumes. Keep the proposed thresholds in [the policy matrix](performance-policy.md) provisional. Record actual values, failed requests and time outside eligibility for every attempt.

**A · Generate cases from capabilities.** Use seeded replay or simulation for valid combinations, values just inside and outside limits, missing observations and unsupported requests. Include uncommon aspect ratios, odd or misaligned dimensions, fractional clocks and combinations whose individual fields are valid but whose combined load exceeds a codec or link limit. Verify correct rejection or reported negotiation. Replay cannot establish that a device supports a mode.

|Dimension|Vary independently, then combine high-risk pairs|Check|
|---|---|---|
|Resolution and compute|Native, scaled and ultrawide where supported. Change pixel count at fixed FPS and bitrate, then FPS at fixed dimensions. Include high-rate 4K120 where feasible.|Visible vs coded dimensions, alignment, crop, colour, memory, GPU queue, encode/decode service and thermal limits.|
|Production and presentation|Source below, near and above demand in one session. Independently change host Hz, stream FPS and client Hz. Include near-integer drift, unfamiliar fractional ratios, a slower display and adaptive refresh.|Ordered slots, unique identities, age, intentional omissions, bounded phase error on stable grids, and safe reset on a verified mode change.|
|Video and wire demand|Low, medium and high supported bitrates at constant FPS, then similar bits/frame across rates. Include scene cuts and keyframes. Compare steady and bursty trains with similar average payload.|Measure actual bytes, parity, arrival and completion tails. Identify whether the bottleneck moved between compute, link and presentation.|
|Network and feedback|Clean → variable delay → stall → recovery, then persistent contention and relief. Include route handover, reordered or missing feedback and a clean control with feedback disabled.|No stale actuation, unbounded queue growth or oscillation. Score time to recover, lost opportunities, useful repairs, damage and stable-link cost.|

**B–D · Confirm transfer.** Keep at least one supported combination outside the tuning set and one previously unseen delivery trace or impairment sequence for confirmation. Choose a combination outside the usual presets where possible. For instance, run separate matched pairs at 60 FPS on 144 Hz, 120 FPS on 165 Hz and a stream above panel rate where supported. Verify actual rates. Rotate cases across releases to keep the matrix manageable. Run the same uncapped interactive task on baseline and candidate with unchanged user quality. Confirm separately on real variable Wi-Fi. Include an overlap case such as GPU saturation during a delivery stall after isolating both causes.

Freeze the candidate before testing held-out cases. Report predicted vs observed deadlines, peak queue age and bytes, activation and fallback fractions, and guardrails by regime and across the whole session. Apply the same predeclared benefit and harm margins to eligible cases. Ineligible periods must demonstrate safe fallback without material regression. If tuning resumes, reserve fresh confirmation cases. If hardware coverage is blocked, narrow the claim and keep broader deployment experimental.

### Immediate M4.10 run sheet

* Reconcile the [43 trial rows](fold5-m410.csv) and [62 incidents](fold5-m410-gaps.csv) with [the operator's order](fold5-m410.md). On the exact integration build and profile, Wi-Fi order is **AZ-2, BZ-2, AF-2, BZ-3, CF-3, AF-3, DZ-3, AZ-3, DF-3, BF-3, CZ-3**. Mark a new time block, run a separate bridge control, preserve foreground, route, ADB and thermal evidence. If unavailable, freeze 43/54 as historical and start a separately named matched series. Never splice a reconstruction in as run 44.
* A/B = M3.1/M2 at cap 120, C/D same at 60. F = fixed 1.1, Z = benchmark C. For each link 2×2×2×3 new + three old **source/floor** controls, total 54. Fullscreen SurfaceView, 1440p60 HEVC SDR, both displays 120 Hz, configured 50 Mbps, ULL and QTI key, generation and VSync off. Old `7a6b4d1` controls are not a clean integration delta. Add same-policy, same-foreground, identical-ADB controls separately when attributing a change.
* In parallel with preserving that series, prove gameplay parity. Compare a real launch and a gameplay-settings benchmark of the same title, on both links and Fold 5 and Find N6. The shared mode is **pending verification/implementation**. Test factory, saved, overridden and cleared title, metered, malformed, older peer, unsupported request, resume, teardown and next unrelated title. Confirm actual final settings and ownership at both ends. Compare production trace-off, light telemetry and full capture with external timing. A test-only FPS override disqualifies a parity run.
* Next compare M2/M3.1 at fixed 1.1 on B1/B2 then B4, tracing source pressure. First match the host mode and count encoder early rejections. If the effect depends on rejection, separate pickup timing from the scheduled-window bypass in offline replay before attributing it to scheduling. Separately compare fixed, Auto and C with capture held fixed. Run Lowest, Balanced, Adaptive and Smoothest in real uncapped play on both phones, including default ULL off and a controlled on/off spot check. Verify Balanced 90/120 and C 120/120 routing. Preserve the **separate** N6 18-run diagnostic, 90 video × observed phone 90/120 × fixed/Auto/C × three, 120 game cap and host, M3.1, wired preferred, same quality. Record unsupported 90 Hz as blocked. Expand only effects that survive matched comparisons.

### Delivery experiment

Use isolated lab shaping with recorded seeds, direction and packet traces. Start clean, then one factor at a time. Example stress inputs are 1–5 ms variation, reordered pairs, isolated 1% loss, contiguous 3–8 packet losses, 50/100/170 ms delivery holds with and without loss, capacity steps from 1.5× to 0.9× measured wire demand and back, competing upload/download, then realistic contended Wi-Fi. Verify realized impairments, including any shaper drops and offloads. Reproduce both a delayed burst and a blackout. High-rate runs need their own wire budget.

Map frame/packet IDs through packetization, host queue, submission, software or hardware transmit when supported, kernel receive, read, FEC, complete, input, output and present. Verify timestamp clocks, coalescing, retransmission visibility and coverage. Without actual transmit retain a combined unresolved segment. Check Wi-Fi scan timestamps, power state, route changes, AP retries and driver queues when available. A scan correlation needs matched scan/no-scan evidence. Sweep grouping at fixed encoded quality and FEC **before** enabling feedback. Report first and last useful packet, late-complete without loss, repair before/after deadline, wasted bytes, recovery frames, queue drainage, damage and time to stable freshness. Do not repay backlog by flooding the decoder.

## Scoring contract

1. **Fixed boundaries.** Publish cold start, full scene, core, transitions and whole session. Retain original Cyberpunk estimated window and core [1,63) s with both interval endpoints inside. Preserve original warm-ups and each report's tolerance. Version changes and rescore both arms. Never subtract one stage's P95 from another's to estimate residence. Use per-image paired times, count censored/missing samples, report signed residuals, P50/P95/P99, maxima, coverage and clock half-bounds.
2. **Freshness.** Count distinct source IDs first shown per elapsed second, verified by barcode or reliable identity where available. Report non-advancing source, capture replacement, encoder reuse, network failure, intentional skip, decoded discard and compositor repeat separately. Preserve historical handoff-matched FPS as a proxy. At every refresh score age since the last distinct displayed source, including holds. Compare with an offline best-feasible ordered matching of observed arrivals to slots under the same resource and quality constraints. One ID per first display, one image per slot, respect eligibility/dependencies. Label hindsight and unknown inputs. Report useful deliveries / feasible opportunities alongside absolute FPS. Static zero-opportunity periods are N/A. Keep them in elapsed and recovery totals.
3. **Cadence.** For fixed grids use measured display/video ratio r. Expected slots are differences of successive floor(nr + phase), with phase fixed from initial alignment per epoch. At 90/120 legal spacings 1 and 2 must occur in rotations of 1,1,2. Report ordered match, histogram, cumulative phase error and discontinuities. Preserve M4.9 sliding-triple metric separately. When r < 1 score expected omissions against display capacity. For changing refresh use observed slot timestamps. Never restart the scoring phase after every miss. Include repeats, interval distribution, jitter and observed vs predicted deadlines. Log ready by the original cutoff, intentional hold, attempted earlier slot, actual present and uncertainty. A model-only missed opportunity remains a candidate pending calibration.
4. **Incidents.** Count intervals ≥1.5t, ≥50 and ≥100 ms, worst, excess time and rate per hour. Report both individual gaps and clusters (predeclare grouping, e.g. gaps less than 1 s apart). Track recovery to ten successive feasible fresh slots, post-burst overshoot and censored recovery. Join each severe gap to surrounding frame IDs and same-clock interval changes. Keep missing joins and all edge incidents. Track IDR/RFI success, decoder errors, session failures, reconnect latency, leaked surfaces/locks and time spent in fallback.
5. **Quality and cost.** Actual payload bytes ×8/time, received payload, total wire including parity/audio, bits/frame and observed FPS. Compare spatial metrics such as SSIM and named VMAF model on aligned frames from a common reference, with failed or missing frames separately charged. Inspect motion, text, banding, range, transfer, gamut and HDR metadata on a capable panel. Sample CPU/GPU utilization, queues, encode/decode time, memory growth, clocks, thermal state, power and battery per hour. Include audio underruns, absolute delay, A/V offset and drift. Compare first vs last ten minutes and fault recovery.
6. **Physical check.** Use an input actuator with simultaneous LED or electrical trigger and calibrated photodiode, or a high-speed camera seeing trigger and display together. Fix screen location, contrast threshold, exposure, scan direction and response event. Randomize phase and use ≥100 valid actions per condition across sessions as a pilot, report misses and sampling resolution. Increase trials for tails. Separate local game control, input path and Bluetooth. Report photons independently of compositor timing. See [measurement research](performance-research.md).

### Targets and inference

|Scope|Retained target and reason|
|---|---|
|Fold 5 1440p60, observed 120 Hz, moving scene, ample supply, healthy link|≥59.8 matched fresh FPS, ≥99.5% two-slot cadence, interval SD ≤0.6 ms, decoder output median ≤17 ms, callback median/P95 ≤35/45 ms. Preserve comparability and joint pressure on latency and smoothness. M4.10 AF wired passes FPS and median latency but fails cadence and SD. Report links and presets separately.|
|Other diagnostic rates|≥98% ordered 90/120 and ≥99% 120/120 with supply. Ideal 1,1,2 at 120 Hz already has ~3.93 ms raw interval SD. Use slot error there. A ~115 handoff/s source cannot deliver 120 fresh FPS.|
|Stretch on capable healthy paths|Callback P50/P95 below 25/35 ms at 60, 22/30 at 90, 20/28 at 120. Aim for 99.9% feasible fresh and integer cadence, <0.5 ms integer SD, WGC queue <2 ms and zero avoidable ≥100 ms freezes. These are budget challenges, not release guarantees or physical response.|
|Measurement goals|≥99.9% trace and presentation coverage, <0.1% unmatched, P95 clock half-bound <1 ms. Publish shortfalls, missingness around incidents and sensitivity. Even meeting these goals cannot resolve a smaller effect by itself.|
|Production decision|Repeatable improvement in the selected objective within predeclared guardrails for every exposed class. Preserve effective quality, source opportunity, stability, tails, usability and fallback. Reject a gain dependent on an unexplained severe regression.|

**Paired analysis.** Block by device, route, scene, time, thermal state and actual settings. Randomize AB/BA within blocks, balance cold starts. Use three pairs for screening where repeating a cell, then estimate variance and set fixed confirmation size before examining new results. Start with ≥6 independent paired blocks over ≥2 days for promotion and increase for precision and rare events. These are design minima, not power claims. Unit of inference is the independent block, not the frame. Publish all pairs, direction, median differences, ranges and paired block-bootstrap 95% intervals (preserve clusters, report method/seed). Small samples need sensitivity checks such as exact paired randomization and leave-one-block-out. Use exposure and affected sessions for rare events. Zero observed is not proof of zero risk.

Predeclare one primary endpoint per comparison, guardrail non-inferiority margins and a minimum worthwhile improvement in player units before confirmation. Derive them from baseline variation, measurement resolution and preset preference. For example test a ≥1 percentage point ordered-cadence gain at 90/120 with ≤1 ms added local median, unchanged useful FPS and no worse severe incident rate. This is an example decision, not a universal threshold. Require the interval to clear the benefit margin and guardrail intervals to exclude unacceptable harm. Stress timing deltas against clock bounds and missing outcomes. If conclusions change, retain experimental status. Report all explored arms and confirm selected winners on held-out sessions. Never silently pool means of run percentiles with medians or pooled frames.

### Independent product control

Pin installed binaries, release and settings for EchoStream gameplay, Apollo/Artemis, Sunshine/Moonlight and Rubylight/Nightjar. Run **factory experience** separately from **matched configuration** and keep experimental EchoStream a separate arm. Rotate order in matched blocks. Use the same user hardware, game/version, save, graphics, actual rendering load, capture API if supported, display modes, renderer class, codec, HDR, stream rate, actual delivered payload, thermal start, audio, controller, network and interactive B routes. Verify active preset effects, including cap changes, ABR and generated frames. Record unavoidable differences. Match observed payload within a predeclared tolerance (start ±5%) and report wire cost separately. If unable to match, show quality/rate curves or mark incomparable. No hidden quality reduction.

Use common optical latency, external frame-content and gap analysis, network capture, game telemetry and blinded paired play ratings where possible. Internal counters explain only that product. Record defaults, learning and fallback time. No product ranking from different clocks, internal counters, a single title or these historical rows.

## Mandatory promotion record

Attach proof for **every** item. Missing, blocked or ambiguous evidence keeps the candidate lab-only or explicitly optional.

1. Player-facing, falsifiable hypothesis and rejection rule.
2. Primary source or implementation pin and transfer limits.
3. Actual current call path, inherited controls and observations.
4. Named baseline and rollback build.
5. Matched four-stage configuration and quality proof.
6. Controlled diagnosis and automated regression tests.
7. Representative uncapped gameplay including live interaction.
8. Affected preset objectives tested separately.
9. Repeatable benefit with uncertainty and exposure.
10. Latency, cadence, freshness, quality, resource and reliability guardrails.
11. Significant outlier and failure review including unexplained cases.
12. Compatibility, lifecycle, sustained coverage and [generalisation checks](#generalisation-checks) for the intended population.
13. Demonstrated deactivation and safe fallback including stale data.
14. Documented limitations, exclusions and unsupported hardware.
15. Exercised rollback, preserved preferences and release decision.

Record **promote for named conditions**, **retain experimental**, **revise**, or **reject** with links. A milestone can close on a documented rejection. Implementing an algorithm or passing CI alone cannot close it.
