# M3.2c · Confidence-based capture under variable supply

**2 January 2027 · Keep M3.1 as the leading live candidate and M2 as the gameplay default.** M3.2c protected against simulated variable supply mostly by falling back. It did not deliver a repeatable latency or consistency advantage over M3.1 on the phone. Windows kept the game in the background throughout. [All 24 runs](fold5-m32c.csv) and [every gap of at least 50 ms](fold5-m32c-gaps.csv) are retained.

## Latency and frame consistency first

Four runs per row, two lighter and two Ultra. Each latency is the mean of the four run percentiles, in ms. Available means publication to the host's capture mailbox. First read is the phone's first observed packet read. Both end at estimated compositor presentation, before physical scanout. Neither measures input response. Jitter is interval standard deviation. Cadence is the fraction of adjacent presentations that round to one 120 Hz refresh. Worst second is the smallest rolling one-second presentation count across four runs. It includes unmatched presentations. Fresh FPS requires a handoff match and cannot prove unique game content.

|Link|Arm|Available P50 / P95 / P99|First read P95 / P99|Jitter ms|Cadence|Worst second|Core gaps ≥50 ms|Fresh FPS|
|---|---|---:|---:|---:|---:|---:|---:|---:|
|Wi-Fi|M2|31.33 / 37.90 / 39.64|26.05 / 27.21|1.97|94.66%|100|0|113.52|
|Wi-Fi|M3.1|29.47 / 34.46 / 37.06|26.42 / 27.62|1.66|96.48%|97|0|115.45|
|Wi-Fi|M3.2c|29.89 / 35.29 / 46.40|26.42 / 28.00|2.41|96.44%|61|20|114.61|
|Ethernet|M2|26.32 / 32.57 / 34.14|23.61 / 24.85|1.81|95.22%|101|0|114.24|
|Ethernet|M3.1|25.51 / 30.27 / 32.84|24.53 / 25.85|1.24|97.85%|109|0|117.17|
|Ethernet|M3.2c|25.75 / 30.67 / 32.48|24.80 / 26.22|1.30|97.58%|97|0|116.84|

The fixed core is scene seconds [1,63). Latencies and fresh FPS use the full aligned scene. All three arms had core P99 intervals close to 16.66 ms on both paths. Looking farther into the distribution matters. Wi-Fi core P99.9 averaged 23.0 / 20.8 / 37.5 ms for A/D/E. Ethernet was 16.67 ms for each. Counts of intervals rounding to at least three refreshes were 35 / 36 / 70 on Wi-Fi and 14 / 9 / 7 on Ethernet. The wired E arm had fewer long holds than D but a worse worst second and more missed slots, 710 versus 636. M2 still had the lowest first-read P95 on both paths. No universal winner.

### One wireless cluster changes the apparent size of the difference

All 20 long core gaps occurred in **trial 02**, Ultra E on Wi-Fi, from 15.56 to 36.49 seconds. Two reached 100 ms, the longest 125.0 ms. In 16, the last-kernel-packet interval was at least 60% of the visible gap and 1.5 periods while the corresponding host send-end interval stayed below 1.5 periods. This localises a delivery symptom between host submission and phone kernel receipt. It does not identify the exact network component or establish a scheduling cause. The Ultra E repeat had zero such gaps. Reported missing packet and frame counters were zero across all runs.

* Retain the primary comparison. Removing the entire first Ultra Wi-Fi triplet (02/04/06) as a sensitivity check gives jitter of 1.96 / 1.58 / 1.65 ms and cadence of 94.71 / 96.68 / 96.60% for A/D/E. First-read P95 for D/E becomes 26.51 / 26.35 ms. The apparent jitter penalty shrinks. A second sensitivity check also removing the lighter second-pass triplet (08/10/12) because trial 10 lacked one primary trace identity reverses the tiny remaining D/E jitter difference, 1.63 / 1.60 ms. Neither restricted view is a new baseline.
* Outside the core, D had three additional gaps at 64.11–64.12 s, one Wi-Fi and two wired. All three already spanned at least 51 ms at encoder output. Keep these in the full-scene totals. The same endpoint appeared in the previous study. Whether actual interactive play reproduces it remains unknown.
* Cross-clock P95 half-bounds were 3.46–3.95 ms on Wi-Fi and 0.87–1.07 ms on Ethernet. Sub-millisecond differences in cross-device timing are inconclusive. Local cadence, jitter, first-read and release timings do not require subtracting machine clocks.

### Where the wait moved

For each frame with all required events, use the clock offset at first send for every host timestamp. This makes the mean components additive on the same IDs. The 24 runs had 177,763 eligible presentations. Each row below averages run means equally. Transit includes the host send path up to the first phone read. Preserve signed estimates. Release is the client decoder release event, distinct from the independently observed Surface submission.

|Link|Arm|Available → pickup|Pickup → send|Send → read|Read → decoder output|Release → presentation|
|---|---|---:|---:|---:|---:|---:|
|Wi-Fi|A|2.96|3.63|3.66|4.93|16.15|
|Wi-Fi|D|0.47|3.79|3.70|4.95|16.62|
|Wi-Fi|E|0.86|3.75|3.88|4.84|16.67|
|Ethernet|A|2.78|3.66|0.79|3.95|15.25|
|Ethernet|D|0.57|3.79|0.80|3.91|16.30|
|Ethernet|E|0.85|3.76|0.80|3.99|16.24|

Output to release averaged under 0.01 ms in all six cells. The earlier M3.2b replay on the same-ID definition showed D reducing host availability wait from 2.76 to 0.42 ms while release-to-presentation rose from 15.15 to 16.01 ms. The pattern persisted here. The evidence does not establish whether a different release deadline would hit an earlier refresh. Avoid adding a second buffer or blindly reducing a fixed lead.

### Candidate behaviour

E scheduled 95.01% of Wi-Fi and 96.04% of Ethernet core pickups on average. Pressure cooldown covered just 216 decisions. D scheduled 99.88% and 100%. E reduced tightly spaced bitstream outputs (below half a period) from D's 23 to 2 on Wi-Fi and 15 to 3 on Ethernet, but phone last-packet counts were 783 versus 994 on Wi-Fi and 40 versus 36 wired for D versus E. Host smoothing alone did not protect the wireless path.

E rejected 91 core pickups and recorded 167 overwritten pending pictures versus zero and 12 for D. Of E's 160 scheduled overwrite events with a preceding core decision, 156 followed a pickup already waiting over one quarter period, 151 occurred less than a period after the prior pickup and 63 replacement publications fell between 3/4 and 7/8 period. No observed predecessor timestamp survives replacement. These are opportunities for investigation, not guaranteed recoveries.

## What changed

M3.2b found lower host wait but a longer interval after decoder release. The [previous selection replay](m3-simulation.md) also warned of long gaps under variable production. Test whether a local, period-relative confidence check can protect consistency without giving up M3.1's latency advantage. Keep the [existing acceptance margins](performance-acceptance.md), including tail and compression checks. Treat repeated late slots and severe gaps as player-facing costs even when mean FPS improves.

**A** is M2. **D** is the existing M3.1 scheduled bypass. **E** is [M3.2c](../host/engine/native/src/capture_confidence.h). Use the same local [M3.2 lab setup](fold5-capture-factorial.md) with an `E F` request and a negotiated source scheduler. Gameplay, other workloads, conflicting overrides and invalid requests retain their current policy. No client build change, new server control, clock correction, bitrate adjustment or transport-specific mode. Roll back by removing the lab request before the next bind and restarting without the lab environment.

1. Use the slower of the adjusted stream rate and encoder limit. Keep observing M3.1 while using M2 pickup and rejection. Start with a full window of 24 intervals. A regular interval has consecutive IDs and is within one quarter period of nominal.
2. Enter after at least 20 regular intervals, at most two periods of aggregate drift and one skipped ID. Remain eligible down to 16 regular intervals, four periods of drift and three skips. Implausible times, restarts, a delay over three periods, missing samples or a timeout reset history. Sustained surplus outside this narrow range also falls back. The algorithm does not assume that faster rendering means stable capture.
3. When trusted, respect the existing due time and prohibit pickup earlier than 7/8 period after the last pickup. This limits catch-up inside the existing stream budget. Only a scheduled pickup gets the existing guard bypass. No extra encoder or decoder buffer. A copy-path delay or timed wake overshoot over half a period suspends eligibility for 72 observations unless reset. A blocking wait for new content is excluded. This is a capture pressure signal. There is no direct encoder backlog or network controller here.
4. The local decision CSV adds `confidence`. Zero denotes a control, 1 learning or insufficient stability, 2 scheduled and 3 pressure cooldown. Each tag reflects the decision before the current observation updates the next one. Require matching arm, route, focus, schedule and timestamps. Reject inconsistent counts or a duplicate or incomplete 24-run matrix.

## Iteration and falsifiers

The native replay uses the same confidence implementation. It is a two-mailbox simulation with pickup as a proxy for the encoder timestamp. Discovery seeds 7/31 and validation seeds 113/193 cover nine rates from 23.976 to 240 FPS, four cost profiles and eleven supply patterns, 792 matched scenarios per split. The first ten patterns retain the older controls. The eleventh adds callback jitter around periodic slots with occasional missed slots. The original seeds were used in earlier research, so only this algorithm and the new cases were unseen in that comparison.

* On the original 720 discovery scenarios, gating alone eliminated the 72 variable-supply long-gap regressions, but 30 cases still exceeded the short-interval margin. A 48-observation pressure cooldown left 27. Three history windows reduced recurring wake/copy risk. With the added jitter pattern and that cooldown, the original pickup floor, 3/4 and 7/8 period yielded 60, 11 and 4 compression regressions respectively. Corresponding P99 spacing breaches were 37, 26 and 16. Freeze 7/8 before the hardware matrix.
* On the [792 validation scenarios](m32c-host-sim.csv), D versus E gave 92 versus 1 long-gap regressions, 37 versus 8 P99 interval regressions, 38 versus 0 age-tail regressions and 328 versus 4 compression regressions. The variable-supply subset improved from 72/72 long-gap breaches to zero. **E achieved zero worthwhile gains in that subset** because it mostly used the baseline. Across all scenarios 176 D and 33 E cases cleared the original benefit and safety screen, which reports compression separately.
* Rising mailbox replacements prompted an offline-only alternative. Allow recovery at 3/4 period when the preceding picture had already waited over 1/4 period. It produced the same aggregate failure counts and 33 original-screen passes on the validation seeds. The new alternative was developed after inspecting live results and the first validation scores. This is exploratory evidence only. No mid-matrix binary change.
* [Coupled simulation](m32c-network-sim.csv) with seeds 251/673 separately covers 30, 59.94, 90 and 120 FPS, respectively 12, 30, 55 and 90 Mbps, five producer regimes, three pressure profiles, three arms and four modeled paths. Each rate is paired with one bitrate. These are synthetic demand and queue traces. On seed 673 E caused more loss than A in 8/60 tight and 8/60 variable-path cases compared with D's 48 and 51. Neither beat A while clearing the joint criteria on any of those 60 cases on any path. Safer fallback alone does not establish superiority.

## Test record and limits

* Release engine built from the M3.2c changes on `c15683e`, installed and checked against its build hash. Unchanged Fold 5 client verified against the prior APK. Same uncapped Cyberpunk 2.51 profiles as M3.2b. VSync and frame generation off, native 1440p, virtual display and Fold at 120 Hz, 120 FPS HEVC SDR, 50 Mbps configured, fullscreen SurfaceView, Adaptive fixed 1.1, ULL enabled. No gameplay or network defaults changed.
* Trials 01–12 used Wi-Fi first. Lighter A, Ultra E, lighter D, Ultra A, lighter E, Ultra D, then reverse. Trials 13–24 used Ethernet with opposite pass order. This balances within-link order only. Time and link effects are confounded. Run times and routing were observed without injected impairments. ADB remained wired across both blocks. The video socket confirmed a single interface per run, 4,685,380,480 bytes on Wi-Fi and 4,704,037,888 wired. The generic network hint is insufficient for attribution. Audio and control routing are unverified.
* All 174,514 core decisions and 1,921 periodic WGC samples reported background. The earlier attended focus requirement remains open. The 24 runs do not establish input response, audio or visual-quality parity, sustained thermal stability, foreground gameplay, different devices or broader rate and bitrate behaviour.
* All 24 capture balances reconciled. Trace logging lost 29 host and 267 Android events. One missing primary capture identity in trial 10 was flagged against the independent probe. Exclude missing events from component metrics. Compositor coverage 99.91–99.99%. GPU utilisation averaged 71.3–85.7% by run, encoder service P95 averaged 4.49–4.84 ms by arm and link, sampled NVENC P95 around 7%. Complete core bitstream measurements were 33.38–34.41 Mbps before FEC and audio. Across 168 phone samples the highest battery temperature was 27.0 °C and thermal status remained zero.
* Cyberpunk exited after every trial. Verified original settings, phone refresh overrides removed, regular host restarted without the experiment and paired app back on Wi-Fi. The temporary wired tether was disabled. The local 721-file archive was rehashed. No raw traces, credentials or installed binaries are in the report.

### Reproduction

Use C++20 with assertions enabled. Run these commands from a scratch directory with `tests` pointing to the absolute `host/engine/tests` path. The offline score files deliberately include negative results. The network replay uses the same fixed packet demand across arms for a given launch time and does not model actual RF behaviour.

```sh
g++ -std=c++20 -O3 "$tests/capture_schedule_test.cpp" -o schedule && ./schedule
g++ -std=c++20 -O3 "$tests/capture_replay.cpp" -o sim
./sim --confidence 7 31 > discovery.csv
./sim --confidence 113 193 > validation.csv
python "$tests/capture_replay_score.py" --confidence m32c-host-sim.csv discovery.csv validation.csv
./sim --confidence-delivery 251 > delivery-a.csv
./sim --confidence-delivery 673 > delivery-b.csv
python "$tests/capture_delivery.py" --confidence delivery-a.csv delivery-b.csv network.csv
python "$tests/capture_delivery_score.py" --confidence network.csv m32c-network-sim.csv
python "$tests/capture_factorial.py" --confidence "$archive" fold5-m32c.csv
```

Native assertions passed. From the repo, `python -m unittest discover -s host/engine/tests` passed 254, and from `host`, `python -m unittest discover -s tests` passed 11. `flutter test --no-pub --reporter expanded` passed 10 desktop tests. Client results were 154 passed, four skipped and the two pre-existing controller navigation failures at 412×900 and 900×700.
