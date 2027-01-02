# M6 · Does queued input predict a useful immediate output poll?

**2 January 2027 · Offline decision.** Do not add a poll or skip a picture based on this signal. During catch-up, a newer input is often queued before the current picture is dequeued. The next decoded output seldom follows immediately. The signal covered most short output intervals but missed the precision target on both Wi-Fi cohorts. No change to pacing, decoder ownership, quality, or wait budget.

## Question and evidence

[Host output spacing](m6-host-compression.md) alone did not explain the observed post-decode discards. Instead, compare two potential triggers for checking whether a *newer decoded picture* is already available at dequeue. Never drop encoded input. Preserve the first recovery opportunity if a newer output is unavailable. This replay never asks a decoder for an output.

* Broad trigger at stage 5 for frame f when stage 21 for f+1 has been observed by that instant. Stage 4 is recorded **before** MediaCodec input. [Stage 21 follows a successful queue call](../client/android_engine/app/src/main/java/com/limelight/binding/video/MediaCodecDecoderRenderer.java). Adjacent IDs are required. A timestamp does not guarantee the observer would have published the event across threads in time.
* Restricted trigger also requires a completion interval of at least two requested stream periods among the last four consecutive intervals ending at f. Missing, inverted or future completion history disables this trigger. Call this interval class recovery. It can arise from host, transport or phone delays. It does not diagnose a radio fault.
* Score every unique output with one observed release decision including non-rendering releases. The follow-up label is the next ID dequeued within one quarter measured refresh period. Sensitivity uses one tenth. The 79 trials report 8.333333 ms refresh periods, giving 2.083 and 0.833 ms limits. Frozen earlier trials provide rate variation, not display or device variation. Use the full benchmark window, not postselected freezes.
* Predeclared screen requires ≥80% of triggers followed by fast output, ≥50% coverage of fast recovery outputs, and ≤0.1% activation outside recovery with known history. Unobserved successors cannot earn a success. Coverage counts observed fast intervals only. A screen pass would justify an observer experiment at most.

## Results

[Per-run counts](m6-queue-observer.csv) preserve rendering, discard, unknown history, missing queue markers and missing or reversed successors separately. Counts below pool overlapping histories and are not independent samples.

| Cohort | Recovery decisions | Restricted triggers | Fast after trigger | Fast covered | Very fast after trigger | Broad triggers in other known history |
|---|---:|---:|---:|---:|---:|---:|
| M4.10 Ethernet | 242 | 7 | 6/7 | 6/6 | 0/7 | 3/102,918 |
| M4.10 Wi-Fi | 509 | 118 | 89/118 | 89/91 | 12/118 | 48/60,541 |
| M4.9 Wi-Fi | 3,206 | 238 | 148/238 | 148/160 | 28/238 | 373/94,999 |
| M4.9E Ethernet | 2,280 | 4 | 3/4 | 3/4 | 2/4 | 48/95,964 |

One M4.9 Wi-Fi restricted trigger has no scorable successor. Even excluding it yields 148/237. Rendering-only precision was 73/99 on M4.10 Wi-Fi and 120/198 on M4.9 Wi-Fi. Wireless M4.9 precision by stream rate was 32/50 at 60, 31/52 at 90 and 85/136 at 120 FPS. Adaptive had 114/187 and Balanced had 34/51. The broad trigger exceeded the quiet-window limit on M4.9 Wi-Fi. Adding the gap criterion forces quiet activations to zero by construction. No claim of predicting an interruption.

Only 11 restricted triggers occurred across both Ethernet cohorts. One wireless M4.10 trial contributed 62/118 triggers. Trace loss, differing runs, device load and burst clustering limit interpretation. Balanced already uses a different release path. Stage 5 records a **returned dequeue**, which includes scheduling delay and the previous release. It cannot establish when the codec made output available. Neither early nor late returns prove what a zero-time poll would do. The chosen thresholds are diagnostics, never wait targets.

## Next decision

Keep this signal passive. Before considering additional work on the decoder thread, determine how much of the interruption remains after delivery resumes. Measure first recovered image, discard sequence, output backlog and time until source age returns to normal separately. Compare to no-fault intervals and to slower decoders. A benefit to image age that costs the first viable update is a tradeoff to test per preset. Hardware is still required for call overhead, available output, actual presentation, power and real gameplay validation.

Run `python host/engine/tests/queue_observer.py <M4.10> <M4.9> <M4.9E> queue.csv` with the private archives and `python -m unittest discover -s host/engine/tests`. The [reader](../host/engine/tests/queue_observer.py) does not open a socket or query a device. In the CSV, active denotes the broad trigger. Filter history to recovery for the restricted trigger. The successor test requires adjacent identities and may include equal timestamps.
