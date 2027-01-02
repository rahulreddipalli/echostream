# M3.2a and M3.2b · Uncapped capture on the Fold 5

**2 January 2027 · Keep M2 in gameplay.** M3.1 with its existing scheduled bypass is the strongest joint candidate here. All 20 planned runs and one extra control finished on direct Ethernet. Windows kept a different application in the foreground, so the scheduler comparison applies to a background game. The requested foreground contrast remains open. [Trial measurements](fold5-capture-factorial.csv) and [every presentation gap ≥50 ms](fold5-capture-factorial-gaps.csv) include the repeat.

## Question and controls

Can we get useful pictures to the phone more regularly by changing **when capture picks up a picture**, **which early pickups the encoder rejects**, or both? See the [prior uncapped baseline](fold5-uncapped.md) and [clock review](m3-capture-authority.md). This experiment changes neither the clock nor the production selection policy. M3.2c stays pending.

Keep native borderless 1440p Cyberpunk 2077 2.51 uncapped, with VSync, frame generation, ray tracing, upscaling and dynamic resolution off. The lighter profile changes Ultra fog, clouds, screen-space reflections and High crowds to Medium. Both report Custom. Compare each saved input to its own reference and require the game's summary, scene alignment and disabled clamp. Use a 120 Hz virtual display, 120 FPS 2560 × 1440 HEVC SDR video at 50 Mbps configured, Adaptive fixed 1.1 with ULL, full-screen SurfaceView at 120 Hz and Ethernet to the Galaxy Z Fold 5. Leave Wi-Fi connected. Verify the actual video socket separately from ADB, launch transport and adapter bytes.

|Local arm|Client capture request|Encoder treatment of a pickup earlier than deadline minus ¼ period|
|---|---|---|
|A|Standard M2|Reject as usual|
|B|Standard M2|Bypass only for a traced window picture|
|C|Source-aware M3.1|Apply the guard even when scheduled|
|D|Source-aware M3.1|Existing bypass only when scheduled. Guard during learning and reset.|

M3.2a uses A with both focus requests on each profile. M3.2b requests foreground throughout. First pass in order is lighter A, Ultra D, lighter B, Ultra C, lighter D, Ultra A, lighter C, Ultra B. Reverse for pass two. Compare B−A and D−C for the guard, C−A for guarded pickup, D−A for the existing combination. D−B also includes the learning fallback. Never pool the focus controls into the 16 scheduler trials.

Look for at least one percentage point more fresh presentations at the requested rate or a 1 ms median latency reduction, while protecting cadence (≤0.5 percentage point loss), median latency (≤1 ms increase), tails, stutter, compressed delivery, resource use and delivered quality. Report both profiles and repeats. Two repeats in a single benchmark on one wired phone can screen candidates only. The [full gate](performance-acceptance.md) still applies.

## Reproduction and bounds

* Set `ECHOSTREAM_CAPTURE_LAB` for a dedicated local host process to an existing private directory. Before each launch write exactly one ASCII line to `request.txt` with the arm, one space and F (request foreground) or B (suppress activation, A only). Remove the file on completion. The request is local and read at bind, scoped to an authenticated Cyberpunk benchmark with a matching scheduler and no host override. Malformed or absent requests, other workloads and gameplay retain their existing behaviour. No new server endpoint or Android preference. Stop the dedicated process and restart without this environment to roll back.
* [Probe](../host/engine/native/src/platform/windows/capture_probe.h) writes a bounded 32,768-decision CSV after encoding ends. Move each spool into its own run directory. Reject missing, truncated or ambiguous spools. Every row retains the WGC sequence, overwritten count, callback entry, slot availability, pickup, paired raw QPC/frequency, WGC 100 ns value, mapped time, gate input, expected time, tolerance, bypass, actual timestamp chosen and focus. Frame zero denotes rejection. The signed early margin is deadline minus tolerance minus input. The exact lower boundary is accepted and snaps, the upper boundary reanchors. The probe samples near dequeue, after the guard comparison. CPU conversion return and encode service are host-side timings. Neither establishes GPU completion.
* Use the same sidecar and normal trace instrumentation on every arm. GPU and encoder utilisation and memory are approximately one-second NVIDIA samples between the first and last WGC log times, including transition time. Host CPU is process CPU seconds per elapsed second across coarse in-session samples. These indicators cannot rule out short resource stalls. Keep instrumentation overhead separate from arm effects.
* [Replay](../host/engine/tests/capture_factorial.py) with `python host/engine/tests/capture_factorial.py ARCHIVE results.csv` using the local trial names and retained input profiles. Verify the scheduled mode, guard result, raw-to-mapped time, rejection identities, ordered sequence and paired frame IDs. Separate trace losses from drops. Host rates use the first and last matched IDs in scene seconds [1,63). Capture decisions exclude the left endpoint and include the right. Core cadence uses both compositor endpoints inside the same time interval. A short pair is below half a video period. Kernel means last observed packet before completion. Missing pairs stay missing.
* Game FPS, handoffs, fresh presentations and latency distributions cover the estimated full scene. Fresh means a compositor presentation with a matching handoff. Neither a matched handoff nor WGC sequence proves distinct image content. Latency starts at pending-slot availability or the first packet, ends at estimated compositor presentation and excludes input and physical scanout. Clock uncertainty matters on cross-machine estimates. Bitstream bytes exclude FEC and audio.

## Results

Each row averages four trials equally, two per profile. Latencies in ms are means of run percentiles. Jitter is the standard deviation of presentation intervals. Cadence is the percentage of adjacent intervals that round to one refresh.

|Arm|WGC Hz|Encoded FPS|Fresh FPS|Cadence|Jitter ms|Available → present P50 / P95|First packet → present P50 / P95|Surface submit → present P50|
|---|---:|---:|---:|---:|---:|---:|---:|---:|
|A · M2|117.15|114.27|113.95|95.04%|1.89|26.53 / 31.48|19.21 / 23.23|15.31|
|B · M2 bypass|117.30|117.20|116.72|97.46%|1.35|27.44 / 33.15|20.10 / 24.65|16.34|
|C · M3.1 guarded|117.36|114.02|113.65|94.82%|1.95|24.32 / 29.04|19.23 / 23.70|15.41|
|D · M3.1|117.26|117.23|116.79|97.54%|1.31|24.86 / 29.55|19.86 / 24.28|16.24|

|Profile|Arm|Game FPS|Fresh FPS|Cadence|Jitter ms|Available → present P50 / P95 ms|
|---|---|---:|---:|---:|---:|---:|
|Lighter|A|219.34|113.85|94.95%|1.92|26.56 / 31.93|
|Lighter|B|221.47|116.97|97.74%|1.30|27.63 / 33.39|
|Lighter|C|214.72|113.68|94.95%|1.98|23.83 / 29.00|
|Lighter|D|221.03|117.31|97.98%|1.19|24.56 / 29.59|
|Ultra|A|188.06|114.06|95.13%|1.86|26.50 / 31.03|
|Ultra|B|188.10|116.46|97.19%|1.41|27.24 / 32.91|
|Ultra|C|190.91|113.63|94.70%|1.92|24.80 / 29.09|
|Ultra|D|188.53|116.26|97.10%|1.43|25.16 / 29.51|

### Which mechanism helped?

* **D versus A.** In the four profile-by-pass pairs, fresh FPS rose by 1.19–3.63, cadence improved by 1.01–3.24 percentage points and availability-to-presentation P50 fell by 1.19–2.48 ms. P95 fell by 0.81–3.12 ms. Mean fresh gain was 2.83 FPS, or 2.36 percentage points of the requested rate. The smallest fresh gain was just below 1 pp. Initial WGC throughput varied. D averaged only 0.11 Hz more supply than A. It still left roughly 2.74 Hz of the nominal 120 unavailable at WGC.
* **C versus A.** The mean per-run P95 pending wait fell from 6.67 to 3.74 ms. With the guard on, C rejected 819 pickups versus 691 for A. Average run median rejection margins were 0.40 versus 2.82 ms. C lost fresh FPS in three pairs. D reduced P95 wait to 2.77 ms and retained 890 pictures that were early against its own evolving deadline. This is a count of decisions, not a counterfactual gain of 890 pictures.
* **B versus D.** B kept 688 early pictures and reached comparable freshness, but median availability-to-presentation was 1.84–3.26 ms higher in every pair. Bitstream intervals below 4.17 ms totalled 7 / 307 / 12 / 12 for A/B/C/D across available adjacent pairs. Corresponding short kernel intervals were 21/28,306, 290/29,018, 32/28,228 and 42/29,035. B's short intervals already occur at encoder output. Unconditional bypass fails the compressed-delivery screen. D also had more short kernel pairs than A in each comparison.
* **Where the latency went.** D reduced host waiting but first-packet P50/P95 grew by 0.65/1.05 ms and Surface submission P50 grew by 0.93 ms relative to A. First-packet P99 was 25.92 versus 24.50 ms. These are separate distributions, so subtracting medians cannot attribute per-frame delay. No clock, new scheduling or presentation optimisation follows from these data alone.

### Stalls and confidence

One core gap exceeded 50 ms. In trial 14 at 51.72 s, the compositor gap was 58.32 ms, encoder-ready 52.28 ms, last kernel packet 56.65 ms and decoder output 60.30 ms. A 79.5 ms game interval occurred within half a second. Timing implicates upstream supply, with no exact game-to-video identity. Six further gaps at 64.09–64.11 s were already 55.5–59.1 ms apart at encoder output. This includes three of the four D runs. Keep the endpoint risk visible even though it lies outside the fixed core. No gaps reached 100 ms.

Both F requests in the control block and every F request in the scheduler block remained background. All 1,682 WGC samples and 152,329 core decisions agreed. Focus requests, desktop activation and normal task switching could not establish foreground. Run order was 01, 02, 04, 03, 04 repeat, then 05–20. Run 04 lost six host events including a WGC identity. Its independent decision record survived. The repeat had zero host loss. Both are retained outside the factorial comparison.

* Across 21 captures the video socket reported 8,172,008,064 Ethernet bytes, a single interface per run and no reported missing frames or packets. The general Android network hint disagreed with the socket. ADB used Ethernet. Wi-Fi remained enabled and Windows later reconnected over Wi-Fi after tether removal. No claim of isolation or evidence about wireless gameplay follows.
* Host and Android logging dropped 19 and 275 diagnostic events respectively. All scheduler runs retained the matched capture identities. Reconcile retrieved = emitted + logged rejects + overwritten − outputs without a new pickup. The new decision residual was zero throughout. Historical `core_unexplained` can be negative because it counts only replacements on accepted frames and includes repeated output. Two A runs lack complete bitstream interval coverage. Their encoded rates use intact endpoints and byte-rate estimates are omitted. Compositor coverage was 99.92–99.99%. Clock P95 half-bounds ranged 0.88–1.17 ms. Small cross-machine differences need replication.
* Measured QPC was 10 MHz throughout. The frequency-corrected side channel placed WGC time **after** pending availability on 98.32–99.22% of pickups, with run medians 5.73–6.18 ms ahead. Gate input was typically 3.03–3.67 µs after pickup. The inherited helper's scale remains unchanged. Use actual availability for this comparison and test clock changes separately.
* Mean sampled GPU utilisation ranged 72.7–86.6% across runs. NVENC utilisation P95 averaged 7% for each arm. Conversion return P95 was 0.15–0.20 ms and encode P95 4.27–4.97 ms. Host CPU averaged 0.08–0.12 cores by run. No positive sampled Android thermal status, battery peak 26.7 °C. Rate accounting held at 38,988 kbps target after reserves and 20% FEC. Complete core bitstream measurements ranged 33.16–34.50 Mbps. No measured visual-quality or audio parity, input response, sustained thermal or device-general claim.

### Build and validation

Host release engine built from the M3.2 changes on `f3b997b`. Fold client unchanged from the prior `4e2fa90` build and checked against its APK hash. Each run returned idle. Original game settings matched byte-for-byte after testing. The normal host restarted with no experiment environment and the paired client reconnected. Raw sessions, profiles, binaries and a verified 620-file manifest are local only.

* Ninja release engine and native workload targets built. Compile and run `host/engine/tests/capture_schedule_test.cpp` with C++20 and assertions enabled. The standalone [probe cost check](../host/engine/tests/capture_probe_cost.cpp) uses the engine release includes and defines with user32 and ws2_32. After two warm-up rounds, median of 20 paired 12,000-iteration loops was about 74 ns enabled versus under 1 ns for the empty loop. This isolates the sampled callback clock and in-memory decision path. It excludes GPU polling, CSV flush, allocation, contention and full-stream effects. A live overhead A/B remains open.
* `python -m unittest discover -s host/engine/tests` passed 250. From `host`, `python -m unittest discover -s tests` passed 11. `flutter test --no-pub --reporter expanded` passed 10 host desktop tests. Client had 154 passes, 4 skips and the two prior controller-navigation failures at 412×900 and 900×700. No client code changed.
