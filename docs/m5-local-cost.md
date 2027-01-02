# Why did the faster capture path spend longer on the phone?

**2 January 2027 · Passive replay.** At the high game cap on Ethernet, the fixed 1.1 scheduler more often chose a later display slot when M3.1 supplied frames. An earlier unreserved slot appeared available in the model. The added wait accounts for the increase in **mean local delay** in each pair. Capture-to-presentation time still improved. Dropping every hold would put cadence at risk. Keep the current release behaviour.

## What changed

Each row compares matched repeats of the same Fold benchmark at 120 FPS game cap, 60 FPS video and 120 Hz panel. Positive differences mean longer waits for the alternative. See [the full contrasts](m410-sensitivity.md) for other endpoints and the original design limitations.

|Ethernet difference, ms|Repeat|Output P50|P50 at common phase|Mean from output|Mean ready to earliest|Mean added beyond earliest|Of which unreserved|
|---|---:|---:|---:|---:|---:|---:|---:|
|M3.1 minus M2, fixed 1.1|1|+1.14|+0.71|+0.77|−0.21|+0.98|+0.98|
|Same|2|+1.35|+0.79|+0.93|−0.21|+1.14|+1.14|
|Same|3|+0.75|+0.63|+0.45|+0.01|+0.45|+0.45|
|C minus fixed 1.1, M3.1|1|−1.71|−0.79|−1.09|+0.09|−1.20|−1.20|
|Same|2|−0.60|−0.35|−0.50|−0.14|−0.36|−0.38|
|Same|3|−0.47|−0.27|−0.22|−0.27|+0.02|+0.00|

* With fixed 1.1, M3.1 raised the proportion scheduled after the earliest slot by **11.80, 13.68 and 5.41 percentage points**. The change in time attributed to a previously reserved slot stayed below 0.003 ms in magnitude. Under C the corresponding capture comparison also increased time spent waiting past a free slot in all three repeats.
* Changing 1.1 to C with M3.1 produced no single consistent mechanism. Fewer extensions dominated two wired comparisons. In the third, the earliest target was closer. In the one wireless high-cap pair C added 1.78 ms of extension despite a 0.74 ms shorter wait to the earliest slot. Mean local delay rose 1.04 ms. No automatic switch by transport is warranted.
* The first lower-cap fixed Ethernet pair actually reduced mean local delay by 0.04 ms under M3.1. The two comparable wireless differences were −0.13 and +0.37 ms. Restricted source supply and irregular arrivals need their own tests.

## Two different checks

**Phase mix.** The [extractor](../host/engine/tests/phase_mix.py) locates the most recent compositor update at or before decoder dequeue, then measures elapsed time modulo the observed refresh period. It never uses the current chosen target to construct phase. Reject ambiguous or invalid output chains, missing predecessors, unobserved spans and predecessors older than six periods. Of 141,315 matched updates, 141,165 qualified. The exclusions were 47 invalid chains, 24 missing predecessors and 79 old predecessors. The worst trial P95 deviation of the preceding-to-current presentation interval from a whole number of refresh periods was 0.016 ms rounded up.

The [comparison](../host/engine/tests/phase_standardize.py) divides a refresh into 8, 16 or 32 bins and repeats with boundaries shifted half a bin. Give both arms the same mass in each bin, the smaller observed proportion, then normalize and take weighted empirical quantiles. All 216 comparisons covered at least 83.6% common mass and every run retained at least 98.9% of matched frames. The eligible raw P50 differed by at most 0.034 ms from the archived P50. The table uses 16 bins with no shift. Neither primary comparison halved the absolute P50 difference in **all** three repeats across all widths. A different distribution of phases is insufficient by this screen. Prior presentations depend on release history. Standardizing on them cannot identify causation.

**Accounting.** Separately, the [decision replay](../host/engine/tests/decision_cost.py) joins stages 5, 28, 25, 22 and the matched presentation on the same frame. Sum four durations from output to ready, ready to earliest target, earliest to chosen target and chosen to observed presentation. The final term is signed. This is an exact identity on 141,213 frames with valid submissions, timing and deadlines. Every trial has at least 99.5% coverage. The valid-subset mean differs from the broader observed output mean by less than 0.003 ms per trial. The first two columns of latency results are quantiles from the separate phase check. Do not add or subtract quantiles to apportion mean delay.

Project the preceding frame's submitted target onto the current grid only with adjacent IDs, ordered release, no reported fallback or discard, unique records and a residual within 0.1 refresh. Split the extension into time required to avoid a previously occupied slot and time held beyond the first free slot. Unknowns account for at most 1.33% of extension time in any trial. The second part cleared the predeclared half-of-mean screen in every wired high-cap fixed capture comparison. Other terms sometimes offset part of it. A modeled free slot implies neither successful latch nor a useful earlier frame.

## Reproduce

Run from the repository root using an existing scratch directory. Keep the intermediate samples private.

```text
python host/engine/tests/phase_mix.py M410_ROOT scratch/samples.csv
python host/engine/tests/phase_standardize.py scratch/samples.csv scratch/mix-profile.csv scratch/mix-summary.csv
python host/engine/tests/decision_cost.py M410_ROOT scratch/cost-profile.csv scratch/cost-pairs.csv
```

Exports include [phase coverage](m5-mix-profile.csv), [common phase contrasts](m5-mix-summary.csv), [per-trial accounting](m5-cost-profile.csv) and [paired accounting](m5-cost-pairs.csv). Each contrast is alternative minus control. Time columns use milliseconds except for phase fractions, normalized weights, percentages and counts. `extra_slot_pct` counts extended slots per 100 included frames. The 37 trials are one phone and one capped title. Decisions missing from a matched presentation and frames discarded upstream are outside these estimates.

## Decision

The [single-frame analysis](m5-slot-screen.md) already warns that moving an individual frame may make its adjacent intervals worse. Test whether a **consecutive sequence** could move earlier without conflicting with either boundary. Check the original safety lead, submission time, projected and observed grids, opportunity duration and coverage. Use an optimistic offline ceiling before proposing a causal rule. No steering or pacing changes.
