# What survives re-pairing the Fold tests?

**2 January 2027 · Keep fixed 1.1 as the gameplay reference.** At the higher game cap on Ethernet, C consistently reduces local delay with M3.1. That same combination delivers slightly fewer fresh frames in the median, has higher jitter, and has no clear capture-to-presentation advantage. The largest repeatable improvement worth testing in normal play is still at **capture** with surplus supply. Both paths have trade-offs. Neither passes the joint screen in the [work log](performance-unattended-plan.md).

## Comparisons

The [original matrix](fold5-m410.md) compares medians across runs. This audit asks how results change when matching by repeat number within each link, game cap and fixed factor. The order of the repeats does not guarantee close sampling in time, matched thermals or random assignment. Keep the original numbers for historical comparisons.

The table shows medians of paired differences, alternative minus control. All are 60 FPS streams with 120 Hz host and phone, 1440p HEVC SDR at 50 Mbps configured, ULL on, Cyberpunk built-in test. Cadence is the share of two-slot intervals in the 62-second core, in percentage points. Jitter covers the same core. Other endpoints use the full scene. The last three columns are differences in P50 ms ending at a matched compositor presentation. Packet and output use phone time. Capture starts at the recorded Windows callback and crosses clocks. None measures input-to-photon delay.

|Link|Game cap|Alternative vs control|Pairs|Fresh FPS|Cadence pp|Jitter ms|Packet|Output|Capture|
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|
|Ethernet|120|C vs 1.1, M3.1|3|−0.04|−0.13|+0.11|−0.50|−0.60|+0.09|
|Ethernet|120|C vs 1.1, M2|3|−0.20|−0.87|+0.32|+0.08|+0.07|−0.67|
|Ethernet|60|C vs 1.1, M3.1|3|+0.04|+0.41|−0.22|+0.81|+0.80|−1.71|
|Ethernet|60|C vs 1.1, M2|3|+0.04|+0.06|−0.01|+0.16|+0.20|−1.39|
|Wi-Fi|120|C vs 1.1, M3.1|1|+0.10|+1.02|−0.19|+2.00|+1.06|+0.96|
|Wi-Fi|120|C vs 1.1, M2|1|+0.08|−0.05|−0.01|+0.24|+0.32|+0.02|
|Wi-Fi|60|C vs 1.1, M3.1|2|−0.16|+0.84|+0.88|+1.87|+0.14|+3.80|
|Wi-Fi|60|C vs 1.1, M2|2|−0.44|−1.17|+1.65|+0.04|−0.16|−1.49|
|Ethernet|120|M3.1 vs M2, 1.1|3|+0.38|+0.87|−0.53|+1.01|+1.14|−2.65|
|Ethernet|120|M3.1 vs M2, C|3|+0.75|+1.60|−0.91|+0.43|+0.69|−0.96|
|Ethernet|60|M3.1 vs M2, 1.1|3|+0.46|−0.07|−0.11|+0.90|+1.33|−5.67|
|Ethernet|60|M3.1 vs M2, C|3|+0.55|+0.01|−0.31|+2.06|+2.43|−4.92|
|Wi-Fi|120|M3.1 vs M2, 1.1|1|+0.67|+1.24|−0.65|−0.11|+0.02|−3.54|
|Wi-Fi|120|M3.1 vs M2, C|1|+0.69|+2.31|−0.83|+1.65|+0.75|−2.60|
|Wi-Fi|60|M3.1 vs M2, 1.1|2|+0.73|−1.58|+0.01|−0.04|−0.18|−8.68|
|Wi-Fi|60|M3.1 vs M2, C|2|+1.01|+0.43|−0.76|+1.79|+0.12|−3.38|

## What changes the decision

* With M3.1 at cap 120 on Ethernet, all three C trials reduced packet P50 and P95 and output P50 and P95 relative to their corresponding controls. The paired packet P95 difference was −0.63 ms. Surface submission P50 also fell by 0.62 ms. The local P50 direction survives every permutation of the three pairings. The cadence median ranges from −0.40 to +0.11 pp under permutation. Game supply averaged slightly lower in each C run. The capture P50 difference ranges from −2.23 to +2.41 ms when shifting both arms adversely by their own P95 clock half-bound. Treat this as sensitivity only. The P95 half-bound does not enclose all clock errors.
* At cap 60 on Ethernet, pairing reverses the sign of C's cadence change on both capture paths relative to comparing independent medians. Removing a single pair can reverse it again. Do not pool supply regimes.
* With fixed 1.1 at cap 120 on Ethernet, M3.1 improved freshness and reduced capture P50 and P95 in all three repeats. Clock stress still leaves at least 0.49 ms of median P50 and 0.22 ms of median P95 benefit. One cadence comparison was negative, but all leave-one-out and rematched medians were positive. Local packet and output delay rose in all three. Investigate whether a different arrival phase accounts for those extra milliseconds before touching the release budget. Compare the [selection and rejection mechanisms](m3-capture-authority.md) separately.
* Every wireless C cadence comparison can still change sign after the 11 missing trials. The two observed fixed 1.1 wireless capture pairs at cap 60 both have lower cadence under M3.1. Even the best possible third paired outcome leaves that median at most −0.87 pp. Test supply changes explicitly. Preserve the five wireless core freezes in two of six C runs versus zero in seven fixed runs (372 vs 434 core seconds). They were already delayed at receipt. These observations neither attribute freezes to C nor establish equal exposure to bursty delivery.

## Reproduction and limits

Run `python host/engine/tests/m410_sensitivity.py blocks.csv sensitivity.csv`. [Planned contrasts](m410-blocks.csv) include each planned arm and status, trace losses, clock quality, payload comparison, incident counts and paired deltas. [Sensitivity by endpoint](m410-sensitivity.csv) contains the paired median, independent difference over the same complete pairs, range, signs, leave-one-out and all permutations of the alternative arm. Missing runs stay missing. Completion bounds let each unobserved cadence range from 0 to 100%. They are identification limits, not forecasts.

* The 37 new trials provide 36 complete contrasts out of 48. Each trial can appear on both axes. Count trials once for exposure. Six older background controls remain separate. All complete contrasts have positive foreground samples and measured video payload within ±5% (ratio 0.972–1.031). All trials have some trace loss. Two new trials have host trace loss. Match quality and actual foreground time still need verification. The M3.1 surplus indicator is near 100% at cap 120 and zero at cap 60. An inactive branch in M2 is not evidence of inadequate supply.
* For two or three complete blocks, enumerate all ordered block-bootstrap samples with replacement and report inverse-CDF 2.5% and 97.5% quantiles of the median. Also enumerate all signs for the absolute sum, two-sided, under hypothetical within-pair exchangeability. With three blocks the smallest possible value is 0.25. No randomization or coverage claim is justified here. For one pair withhold these statistics. Leave-one-out and permutation inspect dependence on individual runs and pairing assumptions, without creating additional observations.
* Only the [acceptance protocol](performance-acceptance.md) can establish transfer. Retain original M4.10 repeats with frozen binaries for continuity. For a new build, predeclare benefit and harm margins and run randomized independent days on uncapped pressured and surplus routes, CPU limits and transitions, both phones, verified Ethernet and variable Wi-Fi. Add clean observer controls, actual gameplay settings, display and resource evidence and a sustained test. No live eligibility rule follows from a particular cap or GPU.
