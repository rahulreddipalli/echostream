# M6 · Can parallel submission get a fresher image through the codec?

**Keep existing paths unchanged.** Following [receiver overlap](m6-receive-overlap.md), test the mechanism with a synthetic ordered worker. On two fresh confirmation seeds the zero-cost queue saved zero median output age after service holds. Even when packet work is expensive, early assembly translates poorly to decoder output.

## Matched confirmation

[Full breakdown](m6-split-input.csv). Units are stream periods. Positive gains mean earlier. Within each scenario compare the same four IDs starting with the first final systematic arrival at or after service resumes, then take medians across completed scenarios. Stop at first overflow and count every remaining unit as unserved, without scoring these truncated arms. The clean column is the worst across completed clean scenarios of the P95 paired output cost over all frame IDs.

|Worker enqueue + idle wake|Hold overflows / 672|Hold output gain|First output cost|First slot later / earlier|Clean worst P95 cost|
|---|---:|---:|---:|---:|---:|
|Zero|73|0|0|0 / 0|0|
|20 + 100 µs|74|−0.0072|0.0072|5 / 0|0.0144|
|80 + 800 µs|79|−0.0528|0.0528|39 / 0|0.1056|

The middle worker in the CPU-heavy profile improved assembly by 0.141 periods, admission by 0.084 and output by just 0.026 across 96 held scenarios. The best individual CPU-heavy trial gained 0.213. The prespecified 0.1 median gain, 0.03 clean cost ceiling and no recovery regressions or overflows do not hold jointly. Under scarce input credits, assembly improved 0.052 with output **later** by 0.009. Under overload even a large individual gain may just represent a growing backlog in the serial baseline. No subgroup promotion.

## Scope and reproduction

From host/engine/tests run Python split_sweep.py with an output CSV path and seeds 239 257 for exploration or 337 431 for frozen confirmation. Pass that CSV and a summary destination to split_summary.py. Each partition has 6,300 paired rows including 90/120 projections excluded from pooling because they duplicate 90/90 decode timings. Other rate pairs are 59.94/59.94, 60/120 and 120/120. Demand varies around 15, 50 and 100 Mbps before parity. Both periodic and jittered host supply feed 3 s synthetic paths at 940 or 240 Mbps, with 65 or 127 ms holds or 100 ms of contention at 36 Mbps on the latter. Conditions share draws. Counts describe a stress grid, not population probabilities.

All packets including trailing parity consume service. Input credits return at serial decode completion. Worker and receiver can run independently, with up to 15 pending units. Direct reception can accumulate unlimited socket backlog. No packet loss, physical socket capacity, FEC recovery, thermal scheduler, actual codec parallelism or display contention is modeled. Slot estimates round output plus 1.1 refresh periods to a refresh boundary. They cannot establish visible stutter. Future hardware needs path counters and admission/decoder evidence on matching wired and wireless runs before revisiting.
