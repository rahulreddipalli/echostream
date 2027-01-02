# Presentation target order across a missing display callback

**2 January 2027 · Keep the experiment disabled.** A skipped callback can make the device-aware pacer forget an already submitted display slot. The simulation reproduces repeated and decreasing timestamp requests on a stable panel. The archived Adaptive trials contain no such observation. Additional waiting, more deliberate discards, ambiguity during real mode switches and missing phone evidence rule out a runtime recommendation.

## Field evidence first

The [release audit](../host/engine/tests/target_order.py) counts consecutive stage 6 submissions, including across identifiable stage 7 discards, without requiring compositor matches. It compares the requested timestamp and, when present, the chosen stage 22 target. This matters because a duplicate requested timestamp can itself prevent a unique join. Repeated stage identities, missing frame numbers, non-increasing release times and unstamped requests do not enter the contiguous denominator. Assign each pair to the region of its second release. The near-collision screen uses less than half of the recorded scene refresh period, also as a reference outside the scene.

|71 Adaptive sessions|Release pairs|Across discards|Comparable targets|Repeated, backwards or near|Gaps in order|
|---|---:|---:|---:|---:|---:|
|Measured scenes|315,247|270|315,175|0|193|
|Outside scenes|73,452|630|73,420|0|58|

The [trial rows](m5-target-order.csv) cover fixed 1.1 and experimental C on one phone, with some dropped trace events. They have no device Auto or Smoothest workload and do not establish whether any specific callback was missed. Do not attribute existing Wi-Fi freezes to this mechanism. The 50 in-scene submitted decisions explicitly reporting fallback produced no observed collisions. Fixed mode does not mark every conservative path.

## How a reservation can disappear

The Android 13+ renderer reads the preferred timeline in a vsync callback. Its refresh period comes from a separate display-rate query every 32 callbacks. In [AdaptiveFramePacer](../client/android_engine/app/src/main/java/com/limelight/binding/video/AdaptiveFramePacer.java) a discontinuity after stable feedback resets learned timing for device-aware policies. This also clears the last assigned target while a buffer may still be pending. A burst then lets the next decision reuse the earlier slot. Smoothest can also move backwards when fallback removes the extra planned interval.

The experimental six-argument constructor keeps only the previous target when expected time advances by two periods within 0.1 period, the reported rate is unchanged, and a valid platform timeline is present. Normal budget, learning reset and explicit teardown still apply. **Every app constructor leaves this off.** Only the test harness enables it. No setting, device update or additional trace overhead is required.

## Synthetic comparison with the actual Java pacer

The [runner](../client/android_engine/app/src/test/java/com/limelight/binding/video/AdaptiveTimelineReplay.java) drives 8 video rates (30 to 144, including 59.94), 7 panel rates (60 to 165 including 96 and 119.88), 32 initial phases, ordinary supply and one delayed output immediately before callback resumption. It warms the scheduler for more than 32 callbacks. Score four refresh periods from resumption. The deadline precedes expected presentation by one period. There is no real compositor, decode queue, variable clock or render feedback. These are requested targets, never confirmed double presentations.

Single missed callback with an unchanged grid, versus no omissions, using [production defaults](m5-skip-control.csv) and the [guarded replay](m5-skip-guard.csv). There are 10,874 post-transition output attempts per policy across the two supply patterns in each arm.

|Policy|Same timestamp|Backwards|Guarded collisions|Discards after skip, default → guarded|Discards with callbacks intact|
|---|---:|---:|---:|---:|---:|
|Fixed 1.1|0|0|0|1,376 → 1,376|1,376|
|Auto|1,032|0|0|726 → 1,376|1,376|
|C|1,032|0|0|726 → 1,376|1,376|
|Smoothest|928|1,005|0|384 → 1,376|1,376|

For the 60 FPS video and 120 Hz panel, only Smoothest with the delayed output reproduced this signature (13 of 32 starting phases). Across non-fixed cases, preserving the assignment increased mean requested wait among admitted outputs from 20.28 to 24.01 ms. Uninterrupted replay averaged 25.92 ms. The admitted populations differ. The experiment trades a potential compositor conflict for deliberate holds or discards. The original request could still be the better experience if the panel replaces an older picture promptly.

## What the guard misses

The [stress sweep](m5-skip-stress.csv) covers 358,400 schedules with zero to four omitted callbacks and shifts of −12%, −5%, 0%, +5% and +12% of a refresh on resumption. Identical stimulus drives baseline, guard and full-callback controls. Each case compares all scored timestamp requests, chosen slots and flags. Summed waits are nanoseconds over admitted outputs.

* All 71,680 zero-omission cases matched. No individual case increased the collision or near-collision count. No guard case exceeded its modeled horizon or discarded more than its uninterrupted control.
* For one omission and offsets of −5%, 0 and +5%, the guard removed 8,899 exact or backwards collisions plus 3,116 near-collisions. Two to four missing callbacks and ±12% shifts remain outside the rule. Across the full matrix **45,617 exact or backwards and 22,400 near-collisions remain**. No attempt to expand the trigger.
* An unreported switch to half refresh can look identical to one missing callback. The guard can retain a slot from the wrong grid. Tests document this ambiguity and check expiration on an actual period update, invalid timing or explicit reset. Demonstrate real grid identity and measure visible repeats, dropped frames, cadence, recency and latency during mode changes on two phones before considering activation.

## Reproduce

Use the repository JDK with the two Java files linked above. Their package is `com.limelight.binding.video`. Compile to scratch. The JVM property is read only by the test runner.

```text
javac -d scratch AdaptiveFramePacer.java AdaptiveTimelineReplay.java
java -cp scratch com.limelight.binding.video.AdaptiveTimelineReplay
java -Decho.replay.preserveReservation=true -cp scratch com.limelight.binding.video.AdaptiveTimelineReplay
java -cp scratch com.limelight.binding.video.AdaptiveTimelineReplay stress
python host/engine/tests/target_order.py M410_ROOT M49_ROOT M49E_ROOT target-order.csv
```

The renderer remains on the original decision path. Revisit only if matched live Auto or Smoothest timing reveals the issue and a same-grid signal can distinguish callback starvation from a mode change.
