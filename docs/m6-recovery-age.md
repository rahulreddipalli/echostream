# M6 · The first picture after delivery resumes can already be stale

**2 January 2027 · Offline diagnostic.** After catch-up began, the first picture reached the compositor with little extra phone-side delay. It carried about four and a half stream periods of additional age relative to encode output. Recovering a sequence of fresher pictures took materially longer than presenting that first update. Keep the first slot. Dropping the delayed output or adding a hold has no demonstrated benefit here.

## What was measured

The [original receipt audit](fold5-offline-replay.md#same-frame-delivery-check) selected core interruptions of at least 50 ms with substantial kernel spacing but shorter sender spacing. This follow-up takes the subset where the next three kernel intervals total at most 1.5 stream periods while sender intervals span at least 2.5. Pair with the existing same-trial controls, which are outside the interruption neighborhoods and have similar encoded sizes and matching batch and fallback counts on both frames. No new selection on the phone outcome. The [52 rows](m6-recovery-age.csv) are **26 pairs analyzed twice**. These are all Wi-Fi events. No matched compressed Ethernet incidents were available for this comparison.

* Time zero is completion of the delayed frame on the phone. The first presentation is the first observed compositor update after the interruption. Controls use the corresponding frame's update. In every case that update showed the delayed frame itself, including cases where other decoded frames were discarded soon afterwards.
* Relative age is the median of phone presentation elapsed time minus host bitstream-ready elapsed time, pairing each frame to the same preceding reference IDs on both machines. This cancels a constant offset. It assumes no clock step. This is an **encode-output** age proxy and cannot measure the game's original image time, physical display or input response.
* The primary reference is the latest complete second containing ≥20 increasing matched IDs, with a second of observed quiet on either side before the event. Exclude polling holes and ≥50 ms interruptions throughout that span. Sensitivity takes the immediately preceding second, still excluding polling holes but allowing prior interruptions. All 16 M4.10 incidents came from one early burst in DZ-2, leaving zero eligible quiet references. Immediate references there may already be stale. Ten M4.9 incidents had quiet references across four trials at 60, 90 and 120 FPS.
* Recovery requires three consecutive updates with adjacent increasing IDs, each at most one stream period older than reference. Streak start is the first such update, confirmation the third. A new interruption, polling hole or missing presentation identity ends observation. Report paired medians for jointly known outcomes. Divide by each run's requested period before pooling normalized values. Never add separate medians.

## Elapsed time and relative age

| Cohort and reference | Matched | Completion to first update, case / control | Paired excess to first | Paired excess age at first | Paired excess to streak start | Paired excess to confirmation |
|---|---:|---:|---:|---:|---:|---:|
| M4.9 quiet | 10/10 | 26.34 / 20.80 ms | 2.45 ms | 4.51 periods | 28.08 ms | 23.92 ms |
| M4.9 immediate | 10/10 | 26.34 / 20.80 ms | 2.45 ms | 4.28 periods | 27.77 ms | 20.23 ms |
| M4.10 quiet | 0/16 for age | 21.41 / 20.57 ms | 0.76 ms | unavailable | unavailable | unavailable |
| M4.10 immediate | 16/16 for age, 15/16 for streak | 21.41 / 20.57 ms | 0.76 ms | 4.36 periods | 25.97 ms | 22.60 ms |

The predeclared one-period excess failed for first update (0.17 periods M4.9, 0.05 M4.10) but held for recovery confirmation (1.61 periods M4.9 quiet, 1.36 M4.10 immediate). One M4.10 recovery was censored by another interruption. Perturbing each elapsed host interval by ±500 ppm, using optimistic case with pessimistic control and the reverse, gives a median confirmation excess of 1.40–2.02 periods for M4.9 quiet and 1.36 for M4.10 immediate. These are sensitivity limits under a rate assumption, not confidence intervals. Clock steps, unobserved frames and device changes remain possible.

## Would replacing just the first image work?

Use the [pacer's](../client/android_engine/app/src/main/java/com/limelight/binding/video/AdaptiveFramePacer.java) recorded stage 23 deadline for that selected slot. Require the original submission by the deadline, then check the next adjacent output at stage 5 and decision readiness at stage 28. The stricter bound subtracts one quarter of a display period (2.08 ms). The candidate must also precede the actual next presented ID if that update remains unchanged.

| Adaptive first slots | Next ready by deadline | With margin | With margin and original next update preserved | Matched controls by deadline |
|---|---:|---:|---:|---:|
| M4.10 | 11/16 | 7/16 | 1/16 | 0/16 |
| M4.9 | 6/8 | 4/8 | 0/8 | 0/8 |

Both stages gave the same counts. Two M4.9 Balanced events lack this Adaptive prediction. Guarded availability failed the ≥50% screen on M4.10. Most replacements would consume the next observed update. The median actual-minus-target interval was approximately zero for M4.10 and +8.33 ms for M4.9 cases. A target and platform deadline do not establish a latch. Holding a codec buffer can also change subsequent output times. No retrospective check can justify waiting for a future dequeue.

## Decision and reproduction

Protect time to first update, then evaluate the **sequence** of stale outputs. An upper bound can consider rearranging later decoded pictures without missing an observed slot. If even an offline oracle cannot improve freshness under those constraints, prioritize earlier delivery and queue pressure instead. Do not infer a benefit from discarding dependencies or forcing more lead.

Run `python host/engine/tests/recovery_age.py <M4.10> <M4.9> results.csv` with the private archives and `python -m unittest discover -s host/engine/tests`. The [analyzer](../host/engine/tests/recovery_age.py) verifies previous case and control timing and catch-up membership. Times are milliseconds unless suffixed otherwise. Blank fields are unavailable. Repeated clustered cases, capped workload, trace loss and a single Fold limit transfer. Independent Wi-Fi repetitions, Ethernet negative controls, other devices and real uncapped play remain required.
