# M4.6 · Offline cadence replay and packet delivery

**Decision:** retain fixed 1.1 in gameplay. The next candidates for physical evaluation are continuing at the new phase after a missed slot, then adding a small bounded allowance for early frames. No runtime policy has changed. Neither the 99.5% cadence screening goal nor the 0.6 ms jitter goal has been demonstrated.

## Evidence and model checks

[Replay scores](fold5-m46-replay.csv) cover 13 policies on 21 Adaptive inputs (80,541 frame decisions). [Delivery diagnostics](fold5-m46-delivery.csv) also cover four Balanced runs. These are archived Cyberpunk traces with 1440p60 HEVC, ULL and 50 Mbps configured. The phone and host labels follow [M4.3](fold5-m43.md) and [M4.5](fold5-m45.md). All Fold runs were fullscreen. One earlier Find N6 preview is included separately. The replay reuses decoded readiness, so it cannot test effects on upstream backpressure, radio conditions or compositor behaviour. Balanced has no matching scheduled-target stream and is a **measured** reference only.

|Reference cohort|Compared releases|Different slot or model discard|Agreement|
|---|---:|---:|---:|
|M4.3 Fold 120 Hz, Auto and fixed|15,392|14|99.91%|
|M4.5 Fold 120 Hz, fixed|45,894|56|99.88%|
|M4.3 Fold 60 Hz, Auto and fixed|15,377|259|98.32%|
|Older N6 preview, Auto|3,822|359|90.61%|

Agreement compares replay targets against the scheduler's recorded targets within half a refresh. It does not measure how often the phone displayed on time. For M4.3 VAa/VAb, Auto produced 116 simulated misses versus 112 recorded. At 60 Hz, 223 disagreements came from HAa alone. Treat 60 Hz differences as inconclusive and exclude N6 from ranking. Its older scheduler and 70 fallback decisions need a matching build and new traces. None of the cohorts is an independent game or a prospective validation set.

## Fold 5 at 120 Hz

All candidates use identical inputs within each run. The first table averages four M4.3 runs, including two originally recorded under fixed 1.1. The second uses all 12 M4.5 runs, including the delivery stall in CFb. Numbers are means of run statistics except pair and discard totals. Wait spans decoder output to **scheduled** display. Jitter is the standard deviation of scheduled intervals. An even interval spans two refreshes. A long–short pair goes above two then below two. The CSV lists each candidate, including negative results.

|M4.3 policy|Even %|Wait P50/P95 ms|Jitter ms|Long–short pairs|Discards|
|---|---:|---:|---:|---:|---:|
|Fixed 1.1|98.03|16.04 / 21.44|1.63|34|0|
|Auto|96.77|15.15 / 20.21|1.87|212|0|
|Stay on new phase|98.34|15.87 / 21.29|1.56|25|0|
|Stay + up to ⅛ refresh|98.87|16.40 / 22.16|1.44|12|0|
|Stay + up to ¼ refresh|99.08|16.75 / 22.61|1.39|8|0|

|M4.5 policy|Even %|Wait P50/P95 ms|Jitter ms|Long–short pairs|Discards|
|---|---:|---:|---:|---:|---:|
|Fixed 1.1|96.98|15.97 / 20.94|2.15|153|15|
|Auto|94.81|15.20 / 20.05|2.47|882|15|
|Stay on new phase|97.30|15.84 / 20.80|2.07|113|15|
|Stay + up to ⅛ refresh|97.76|16.24 / 21.59|1.97|79|15|
|Stay + up to ¼ refresh|98.02|16.50 / 22.10|1.92|56|15|

* Staying on the new phase improved scheduled cadence relative to fixed in 15 of 16 Fold 120 Hz runs. The small and larger allowances each improved it in 16 of 16. The small allowance cost an average 0.37 ms and 0.27 ms of additional median wait versus fixed in the two cohorts. Individual frames still move by whole slots. The differences are model estimates on one device.
* For 120 FPS game / 120 Hz host in M4.5, fixed achieved 98.17%, stay 98.46%, small 98.86% and larger 99.03%. With the 60 FPS game / 60 Hz host, even the larger allowance reached only 96.61%. No scheduling policy can recover pictures missing before encode.
* Halving Auto's safety margin left 47 M4.3 decisions with under 5% of a refresh before the latch deadline, versus zero for Auto. It did not improve mean cadence. The aggressive next-frame predictor fell to 85.30% even intervals with 1,104 budget limits. Constant quarter-cycle grid shifts did not reliably help. This does not test closed-loop phase steering.
* At 60 Hz Auto and the stay variants produced identical aggregate scheduling scores (99.90% legal). There is no spare refresh for immediate catch-up. Do not generalise a two-refresh solution to other ratios.

## Delivery findings

For the [112 measured misses](fold5-m44.md), one frame had an invalid packet timestamp and was excluded from packet comparisons. This stricter filter also excludes controls with invalid stamps. The values below are P95 milliseconds in each run. Other frames had a valid scheduling decision without the miss flag.

|Metric|VAa other / miss|VAb other / miss|
|---|---:|---:|
|First host submission through send-loop end|0.188 / 0.191|0.183 / 0.223|
|First to last kernel arrival|6.55 / 9.27|6.90 / 10.46|
|Largest within-frame kernel gap|2.24 / 5.49|2.10 / 5.00|
|Maximum kernel-to-read delay per frame|0.81 / 1.66|0.82 / 1.07|
|Last kernel timestamp to frame completion|0.29 / 0.45|0.31 / 0.80|

Both groups had median two host batch requests and about 75–76 kB of encoded data. Much of the difference was already visible in kernel timestamps. The host send loop measures API submission. Actual NIC departure, radio retries and AP queues remain unobserved. In CFb, the 136.59 ms gap inside a frame remained visible after filtering out packets following completion.

The rank AUC measures how often a randomly chosen miss has a larger feature value than a control, with ties worth half. Values near 0.5 provide little separation. These are descriptive ranks, without a trained classifier or a threshold.

|Signal|VAa|VAb|Availability|
|---|---:|---:|---|
|Previous frame kernel span|0.409|0.368|Before current completion if previous frame already complete|
|Previous maximum read backlog|0.476|0.432|Same condition|
|Encoded size|0.574|0.489|Host encode|
|First eight socket reads, elapsed time|0.635|0.569|Early in current frame|
|Change in first arrival relative to host pacing|0.664|0.654|Requires aligned host data|
|Change in final arrival relative to host pacing|0.790|0.824|Retrospective|

The first eight packets left a median 3.99 and 4.15 ms until completion for misses, but separated misses only weakly. Previous spread ranked inversely in both runs. A single threshold on previous-frame packet spread is poorly supported. The more informative last-arrival measure comes too late to prevent that delivery delay. Before network tuning, instrument host transmit timing where available and compare matched packet trains by size, burst spacing and link conditions. Keep loss, completion and scheduling misses separate.

## Reproduce

Run from the repository root with the original local capture folders. Folder names and their parent group names become CSV labels. Keep labels anonymous before sharing. Raw traces, identifiers and local settings are excluded from Git.

```powershell
$folders = @("m43/VAa", "m43/VAb", "m43/VFa", "m43/VFb")
python host/engine/tests/replay_report.py --out results @folders
python -m unittest discover -s host/engine/tests -p test_cadence_replay.py
```

For the complete matrix include m43 H and V × A, B and F × a and b, m45 A–D × F × a–c, and n6quick/VAb. Use the aligned Android CSV, companion compositor JSON, matching host and clock traces and EXR1 packet sidecar. See [trace collection](benchmark-receive-trace.md). The per-run CSVs cannot reconstruct raw events.

### Replay assumptions and columns

* Replay in decision order, warming the state on available pre-scene decisions. Android stage 5 supplies output, stage 22 log time approximates scheduler input, stages 22 minus 23 supply platform lead and stage 25 supplies only grid phase modulo the refresh period. The logged target itself is used for validation. Missing or invalid timelines cannot be scored. Multiple observed refresh periods are rejected. A stale timeline cannot be reconstructed exactly from these logs.
* Fixed uses the 1.1-period floor. Auto reuses logged margin and fallback where available. For fixed traces the Auto margin estimate is half the initial bounded margin. Future feedback cannot be reconstructed under a different policy. The model preserves queue occupancy and uses a three-period budget less 1 ms, always permitting the earliest feasible slot. Cadence recovery can restore the original anchor after one isolated miss. Stay uses the new anchor instead.
* Small and budget-only start with stay. Increase the budget by half the trailing second's P90 positive readiness interval excess (negative excess clipped to zero), capped at ⅛ and ¼ refresh respectively. Margin-only uses that P90 divided by four, bounded between half and all of the initial margin. Dynamic combines margin-only and the ¼ budget. Extra-budget adds a constant quarter period to Auto. Predict tries a one-slot hold when P95 readiness error threatens the next deadline. Phase25/50/75 shift the grid by a fixed fraction only.
* Legal cadence uses adjacent whole slots at fractional ratios. Check assigned FPS, drops, ordering and clusters alongside this score. Miss and limit columns describe model constraints. The observed miss bit exists only on builds that log it. Unit tests cover regular, fractional, slower-display and burst cases. No physical 90/120 FPS streams, new bitrates, other games or live refresh switches were tested.
* Delivery rows use scene-local EXR1 packets through the first completion marker. Count incomplete frames, post-completion packets and invalid timestamps separately. Sizes use decimal kB. Send span ends at host stage 6. First/last change subtract the adjacent frame first-send interval from the corresponding kernel interval, cancelling a constant clock offset. Times are milliseconds. AUC columns are on all-frame rows only, and require both labels. A missing value indicates insufficient evidence.
