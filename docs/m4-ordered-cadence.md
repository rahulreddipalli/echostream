# Cadence order, schedule displacement and upstream supply

**2 January 2027 · Report local cadence and fixed-origin agreement side by side.** Four Balanced 90 FPS trials with excellent local rhythm exceeded the predeclared five-point discrepancy on both links. The 120 FPS result is more consequential for optimisation. The host was already producing about 115 frames per second. Steering the phone cannot supply the missing frames.

## Same 79 trials, three different questions

|Video FPS|Trials|Historical core cadence|Fixed-origin order|Order after calibration|Final slot error|Host supply FPS|
|---:|---:|---:|---:|---:|---:|---:|
|60|57|98.04%|98.03%|98.03%|+7|59.96|
|90|12|87.52%|59.38%|59.31%|+19.5|89.79|
|120|10|95.72%|95.71%|95.71%|+291.5|115.33|

Each column is a median of trial statistics for identification of mechanisms. The cohorts mix policies and links. Keep the [individual comparisons](m4-ordered-cadence.csv) for policy analysis. These measurements all use the same Fold 5, nominal 120 Hz display and capped Cyberpunk workload.

1. **Local rhythm.** The original 60 and 120 scores count two-slot and one-slot intervals respectively. At 90 the historical score counts sliding triples with a double interval and two singles in any order. This catches disruptions to short repeated patterns.
2. **Order relative to video identity.** Starting at the first matched video ID, predict each ID's slot using the selected stream rate and the panel grid. Count adjacent observed update pairs with known IDs whose slot difference agrees with that prediction. An ID gap still spans its actual ID difference. Report unseen IDs separately. At 90 FPS a stable rotation can score well on the first metric while remaining a slot out of phase with the original sequence. This discrepancy alone says little about perceived stutter. It does not justify ranking Balanced below another policy.
3. **Accumulated schedule displacement.** Count whole slots from the anchor and subtract the expected slot for that video ID. This catches accumulated shortfalls that can coexist with many correctly spaced intervals. A persistent offset is **not** a growing queue or a measurement of latency. Compare the time taken to produce the same span of video IDs at the host.

### Why the 90 FPS columns differ

In the four Balanced cases, the historical range was 97.41–99.01%. Fixed-origin order was 54.17–64.91%. Both earlier and longer calibration windows agreed on these four. Estimating panel rate retrospectively from all recorded intervals instead of using the reported refresh period gave 46.79–64.60%. Period rounding, occasional phase resets and a video supply that drifts relative to a nominal grid matter. A low fixed-origin score cannot by itself distinguish them.

For each fixed-grid trial, the [scorer](../host/engine/tests/ordered_cadence.py) uses the 1–63 second core and a ratio of display frequency to requested video rate. At nanosecond precision it accepts a simpler rational only within the reported period's half-nanosecond rounding interval. From the first twelve matched IDs choose a single phase minimizing absolute slot displacement against `floor(n × ratio + phase)`. Break ties by the widest equivalent phase interval, then the earliest interval. Hold this phase through the scene. Repeat from six and 24 anchors as sensitivity checks only. `held_out` excludes calibration intervals. The trial does not become a new independent experiment.

The scorer rejects changing modes, ambiguous layers, reversed IDs, holes in the core or intervals inconsistent with the grid by more than 0.1 refresh. Among the 79 cores there were 246 unidentified updates and no such grid rejection. Unmatched updates contribute to the slot history, never to the pair denominator. Repeat slots cover all slots between distinct compositor updates, including intentional repeats. For a slower display the nominal capacity gives a minimum number of omitted video identities. Excess omission bounds vary how many unidentified updates fill apparent ID holes. This synthetic slower-panel case still requires phone tests.

## Where the 120 FPS discrepancy starts

The [supply comparison](m3-supply-drift.csv) uses exactly the first and last identified presentations in each core. [Host stage 4](../host/engine/tests/supply_drift.py) records bitstream readiness. For each clock separately, take the elapsed duration between the two matching IDs minus the duration implied by the requested FPS. Compare these two displacement measurements in panel periods. No absolute Android and Windows timestamp subtraction. Reject absent or duplicated endpoints.

* Across all ten 120 FPS trials, encoded supply was 115.02–115.75 FPS. At least 99.8% of the positive endpoint displacement in each was present at bitstream readiness. The median display duration excess was 289.91 refresh periods and the median host excess was 289.68. These elapsed durations differ slightly from integer slot counts because the actual panel grid ran slightly faster than the reported mode.
* The remaining endpoint difference ranged from −0.504 to +0.536 refresh periods. A hypothetical relative clock rate error of 100 ppm over 62 seconds contributes about 0.74 periods. Small residuals cannot support a directional timing claim. Temporary interruptions still matter. The largest **intermediate** absolute change in post-encode delay relative to the first matched update reached 8.27 periods at 120 FPS and 40.77 periods at 60 FPS. A recovered endpoint hides those disruptions.
* The [M4.9](fold5-m49.csv) and [M4.9E](fold5-m49e.csv) full-scene game rates are roughly 119 FPS. A game present, a Windows capture callback, a frame accepted by the encoder and an encoded video ID are different observations. These numbers alone cannot isolate the shortfall to any one stage or prove encoder saturation. Check capture replacement and early rejection against exact IDs before touching a client budget.

## Reproduce

Keep the intermediate file in local scratch. The exported tables contain only trial-level observations.

```text
python host/engine/tests/order_observations.py M410_ROOT M49_ROOT M49E_ROOT scratch/order.json
python host/engine/tests/ordered_cadence.py scratch/order.json ordered.csv
python host/engine/tests/supply_drift.py scratch/order.json M410_ROOT M49_ROOT M49E_ROOT supply.csv
```

The [tests](../host/engine/tests/test_ordered_cadence.py) cover ideal rotations, sustained phase displacement, fractional clocks, unidentified updates, expected omissions on a slower panel, rejected timing and identical-ID endpoint accounting. Retain the old cadence results unchanged and include both scores in the next hardware run card.
