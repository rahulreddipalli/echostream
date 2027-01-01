# M4.4 · Why Adaptive Auto missed 112 cadence targets

This is a retrospective analysis of both [M4.3](fold5-m43.md) Auto runs on the 120 Hz Fold 5 (VAa and VAb). The stream was 1440p60 HEVC with ULL and 50 Mbps configured. The game cap and virtual display were both 120. No runtime changes.

## The timing boundary

A cadence miss means the earliest feasible refresh was later than the planned cadence slot. The scheduler marked 66 and 46 misses in the two scenes. Each selected the next refresh, 8.33 ms later. All 112 frames reached **their revised targets**. The 29 observed late presentations across both runs occurred on other frames. Improving compliance with an already revised target cannot recover that original slot.

* The recorded scheduling decision missed the safety cutoff by a median of 0.949 ms. All 112 used 0.467 ms of additional margin.
* Decoder output was already later than the original predicted latch deadline in 74 cases. One more crossed it by the time the decision was logged. The remaining 37 were between the safety cutoff and that deadline. Even for these, output release and compositor latch take time. Deleting the margin would not guarantee success.
* 97 misses held the cadence anchor. Fifteen consecutive misses moved it. There were 75 immediate three-refresh then one-refresh pairs (25 then 8.33 ms), 17 three then two, five two then one and 15 two then two. The visible cost frequently comes from both the late frame and its short recovery interval. Within the next five frames 106 cases had at least two consecutive normal two-refresh intervals. Overlapping windows count per miss.

## Where timing changed

For each miss, compare its inter-frame gap at successive stages with that of the preceding frame. The table attributes the largest positive contribution to the increase beyond the 16.67 ms stream period. Host handoff starts the accounting to avoid assigning normal callback bursts to capture when the scheduler has already smoothed them. This is a diagnostic decomposition, not proof of cause.

|Largest gap increase|All 112|First misses only|
|---|---:|---:|
|First socket read through frame completion|40|32|
|Host send to phone kernel arrival|31|30|
|Host handoff interval above one stream period|25|21|
|Codec queue return to decoder output|8|8|
|Frame completion to codec queue return|4|3|
|Host handoff through encode completion|4|3|

The two delivery stages account for 71 of 112 largest increases. The send timestamp is a host event, before physical transmission. Kernel timestamps capture packet arrival at the phone. This comparison uses interval differences, so a constant host/phone clock offset cancels. Drivers, host packet scheduling, Wi-Fi and OS batching can all contribute. Zero reported missing network packets does not rule out variable delivery time.

|Per-frame metric|Other decisions P50 / P95|Misses P50 / P95|
|---|---:|---:|
|Encoded kB|75.41 / 77.96|75.78 / 78.15|
|Kernel packet span, ms|4.01 / 6.76|4.97 / 9.74|
|First read to completion, ms|3.94 / 6.71|5.02 / 9.66|
|Last recorded kernel arrival to completion, ms|0.07 / 0.30|0.08 / 0.74|
|Codec queue return to output, ms|2.39 / 3.38|2.62 / 5.58|
|Output to logged decision, ms|0.016 / 0.025|0.017 / 0.029|

The packet span widened even though encoded sizes were similar. Most of the extra receive time was visible at kernel arrival. Investigate when packets leave the host and reach the phone before changing buffer depth or decoder scheduling. Small frame-to-frame timing shifts can combine across stages. These comparisons select on misses and do not measure the benefit of an intervention.

## Audit trail and limits

The [per-miss CSV](fold5-m44.csv) uses milliseconds except frame IDs, counts, flags, slots and decimal kB. Use the aligned scene, Android stage 27 mask 16, target from 22, deadline from 23, earliest from 25 and margin from 26. Reconstruct the original slot on the current grid from the previous anchor plus two refreshes, preserving the original anchor on the first isolated miss and using the chosen target after a reset. Check against the selected target minus one refresh in both runs. Shift the deadline by the same amount. Positive past-deadline values indicate late events. Stage 22 is logged immediately after the decision. Sub-millisecond boundaries have instrumentation uncertainty.

Gap columns measure adjacent frame IDs at each stage. Added columns subtract the preceding stage's gap. For example, complete_added equals complete_gap minus read_gap. The kernel span includes stamped packets read through completion. Slots 0–5 count refreshes since the previous presentation for the missed frame and its next five frames. Late columns measure actual minus predicted refreshes. The other-decision sample uses non-miss positive targets with complete timing data. The original traces lost some events. The comparison cannot distinguish radio delays from send batching, infer input latency, or establish slow phase drift. A host/phone phase controller remains a separate experiment.
