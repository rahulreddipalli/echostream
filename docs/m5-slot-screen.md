# M5.2 · Can one earlier refresh usefully reduce delay?

**2 January 2027 · Passive archive replay.** Keep the current targets. About 46% of scored decisions beat the previous modeled deadline. With existing lead and both neighbours held fixed, no observed single-frame move also shortened the worse adjacent gap on both grids. This tests isolated changes. It leaves open the possibility of a coordinated earlier sequence, a change in readiness or a different lead.

## What the test can observe

The [79-trial export](fold5-slot-screen.csv) covers M4.10, M4.9 and M4.9E. All compositor snapshots reported 8,333,333 ns. There are 71 Adaptive runs and eight Balanced controls with no Adaptive decisions. These are Fold 5 diagnostic runs. The trial mix varies by rate, link and policy. Counts below describe available evidence, with no inference of independent frame samples or preference ranking.

The [renderer](../client/android_engine/app/src/main/java/com/limelight/binding/video/MediaCodecDecoderRenderer.java) reads the local monotonic clock immediately before target selection. [Trace](../client/android_engine/app/src/main/java/com/limelight/binding/video/EchoPerformanceTrace.java) stage 28 stores this value. Stage 6 stamps the rendering release call at entry. Stage 5 is decoder dequeue and stage 7 records non-rendering releases. [AdaptiveFramePacer](../client/android_engine/app/src/main/java/com/limelight/binding/video/AdaptiveFramePacer.java) supplies the chosen target, projected deadline, earliest target, optional safety margin and flags at stages 22, 23, 25, 26 and 27. These are mostly projections from the preferred timeline. They do not enumerate all [platform timelines](https://developer.android.com/reference/android/view/Choreographer.FrameTimeline). Fixed mode does not mark every conservative fallback. A matched SurfaceFlinger handoff is neither latch time nor optical response.

The [screen](../host/engine/tests/slot_replay.py) tests the following conditions.

1. Keep unique, ordered, submitted decisions on one observed SurfaceView layer with one refresh period. Retain reported fallback, discard, missing and ambiguous counts. Require a previous modeled cutoff one refresh before stage 23. Check readiness and actual submission separately. Phase is deadline minus ready time modulo one refresh. Circular concentration ranges from zero for cancellation to one for a tight cluster.
2. Require a stage 25 assignment at or before the earlier target and ready time before the earlier cutoff including the policy margin. For fixed floor, reconstruct the excess over platform lead from the selected lead and observed period. Use the recorded margin for device policies. Reject unknown or inconsistent leads. Tolerate 0.1 period for grid matching, 0.01 for earliest-slot arithmetic and 0.5 for matching presentation to a target.
3. Require adjacent frame IDs with consecutive matched handoffs, no missing snapshot span across them, and no prior reservation or previous observed update occupying the proposed slot. The neighbours and baseline outcomes are retrospective evidence. They are unavailable at decision time. The two-interval test permits a change only if neither the sum of absolute spacing errors nor the maximum gap increases, on both the target and observed grids.
4. The initial test permits swapping two spacings. A subsequent strict sensitivity check also requires the maximum gap to **decrease** on both grids. For the 0.5, 1 and 2 ms sensitivity columns, move only the middle ready and release times earlier under the same margin. These are hypothetical opportunities conditional on unchanged neighbours. They cannot predict a shifted pipeline or be added across overlapping windows.

## Results

| Stream FPS | Decisions | Beat prior cutoff at ready | Prior cutoff at submission and stage 25 permits | Two-interval screen | Strict | Strict if 1 ms earlier |
|---|---:|---:|---:|---:|---:|---:|
| 60 | 210,694 | 101,827 | 83,287 | 1,000 | 0 | 209 |
| 90 | 46,072 | 17,256 | 12,831 | 5,478 | 0 | 22 |
| 120 | 59,154 | 26,953 | 21,127 | 0 | 0 | 29 |

The predeclared 1% screen was exceeded in aggregate only at the fractional ratio. All 5,478 candidates there came from experimental C. A 2,1 sequence can turn into 1,2 while leaving the local score unchanged and disturbing the longer ordered cadence. At 60 FPS, most inspected interior cases already followed the cadence. At 120 FPS, 55,528 scored decisions had the prior target slot reserved. Moving individual frames earlier would compete for an occupied refresh. A stricter test of longer phase runs must account for fractional order, reset and lag.

Of 315,920 decisions, 315,342 were scored. There were 347 explicit budget discards, 50 marked fallbacks, 169 absent releases and 12 other unavailable timelines. Of the scored subset, 2,984 lacked a usable neighbourhood. The source reports dropped trace events in 78 of 79 runs. Missing evidence stays unknown, and the conditional counts must not be treated as absolute limits on possible gains. Among 315,132 matched scored handoffs, 689 were over half a refresh later than target. Only two scored submissions exceeded their projected deadline. A deadline pass does not guarantee the intended handoff.

Median trial P95 time from stage 28 to release entry was 0.023 ms. This excludes work inside the release call and the wait until presentation. Trial-wide phase concentration ranged from 0.008 to 0.286 with a median of 0.090. A broad distribution can include short stable periods or multiple fractional modes. Before testing any steering, measure short-window persistence and out-of-sample prediction, plus actual host choices. Keep the [clock limitations](m5-clock-truth.md) separate from local deadline confidence.

## Reproduce

Run `python host/engine/tests/slot_replay.py --m410 M410_ARCHIVE --m49 M49_ARCHIVE --m49e M49E_ARCHIVE OUTPUT.csv` and `python -m unittest discover -s host/engine/tests`. Counts retain all sessions. The older [first screen](fold5-clock-replay.csv) includes unfiltered decisions and remains unchanged in definition. No host, phone or timing changes were made for this analysis.
