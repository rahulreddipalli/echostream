# M6 · Follow the packet that completes the frame

**2 January 2027 · Offline, 79 Fold sessions.** Leave sender batching and receive scheduling unchanged. Crossing the host's 46-packet batch boundary rarely coincided with a millisecond of excess arrival spacing. Some much larger observed read spans include work after frame completion. Investigate whether that later work ever delays the *next* useful frame.

## Is there an obvious queue at the second batch?

The [sender audit](m6-pacing-opportunity.md) found one or two requests per archived frame. Check the kernel interval between offsets 45 and 46, zero based, minus the interval between the corresponding batch requests. This is a difference of elapsed times. It cannot identify actual departure or queue residence. Compare offsets 44→45 and 22→23 inside the first request. Include packets after completion to avoid systematically losing larger offsets.

Of 447,466 verified host envelopes, one lacked full receipt evidence and 1,219 had an invalid mapped timestamp. Require consecutive original sequences within each frame, including wrap, correct counts, no fallback and ordered reads. For each primary interval reject a reversed kernel interval at that position. Also report the strict subset where the entire frame's mapped timestamps are nondecreasing. Keep the [timestamp limitations](m6-stamp-integrity.md) in view.

| Two-request frames | Wi-Fi | Ethernet |
|---|---:|---:|
| Complete sequences with valid stamps | 95,528 | 140,945 |
| Reversed boundary intervals excluded | 12,927 | 31 |
| Excess ≥1 ms at boundary | 171/82,601 (0.21%) | 11/140,914 (0.008%) |
| Count with threshold at 1.05 / 0.95 ms | 146 / 195 | 8 / 25 |
| Strict subset ≥1 ms | 70/46,008 | 11/135,446 |
| Read-end sensitivity ≥1 ms | 207/95,528 | 91/140,945 |
| All three positions usable | 62,016 | 140,707 |
| Boundary / preceding / middle ≥1 ms on that subset | 115 / 121 / 231 | 11 / 0 / 0 |

The wireless rate exceeded twice the Ethernet rate but missed the predeclared 10% absolute minimum by a wide margin. Exclusions were concentrated in new M4.10 wireless sessions. Among one-request frames the middle interval instead crossed 1 ms on 1,307/99,912 Wi-Fi and 75/107,970 Ethernet observations. These workloads differ by packet demand, frame rate, run, and link. This result does not isolate the effect of a batch size choice.

The [per-trial table](m6-batch-boundary.csv) separates one and two request frames. Each split row includes stage 8 spacing, first-to-last kernel spread in sequence order, read spread, and counts of packets observed after completion at each position. Even at the second request, 1,239 Wi-Fi and 1,649 Ethernet observations already followed a completion marker. A late packet need not be on the critical path. Blank interval counts mean no collected observations for that field. Use valid minus n for reversed intervals when no back count is present.

## How long after the required packets arrive?

The [receiver](../client/android_engine/app/src/main/jni/moonlight-core/moonlight-common-c/src/RtpVideoQueue.c) writes the EXR1 zero-length marker after staging the last FEC block, **before** submitting the frame to the depacketizer. For each complete original sequence, take the maximum mapped kernel time of packets read before that marker. Subtract it from marker time. Repeat using the last original in read order and using only nondecreasing pre-completion sequences. Reject ambiguous or missing evidence. This visualizes elapsed time after the last observed required-path receipt. It does not establish which packet was mathematically necessary for repair.

Split that interval into time until the last read begins if already queued, the remaining time through return, processing up to receipt logging, then work to the completion marker. Include tracing and thread scheduling in these durations. Report the post-marker tail separately. [Per-trial P95s](m6-receive-path.csv) below are summarized by their median in milliseconds. Columns overlap and are not additive.

| Archive, link, FPS | Last kernel to completion | Strict | Before last read starts | Completion to final original read |
|---|---:|---:|---:|---:|
| M4.10 new Wi-Fi 60 | 0.561 | 0.508 | 0.534 | 2.929 |
| M4.10 new Ethernet 60 | 0.885 | 0.866 | 0.861 | 2.984 |
| M4.10 old Wi-Fi 60 | 0.267 | 0.267 | 0.206 | 2.309 |
| M4.10 old Ethernet 60 | 0.892 | 0.863 | 0.869 | 3.110 |
| M4.9 Wi-Fi 60 / 90 / 120 | 0.302 / 0.166 / 0.154 | 0.302 / 0.166 / 0.154 | 0.244 / 0.078 / 0.067 | 2.821 / 1.680 / 1.372 |
| M4.9E Ethernet 60 / 90 / 120 | 0.749 / 0.487 / 0.398 | 0.735 / 0.483 / 0.397 | 0.717 / 0.465 / 0.373 | 2.941 / 1.823 / 1.373 |

No cohort median P95 met either 1 ms or one tenth of a video period. The 1 ms count was 8,665/446,246 (7,972–9,434 at ±50 µs). The interval until read start alone reached 1 ms on 8,287 frames. Only nine frames had 1 ms after the final pre-completion read returned. Ethernet can deliver a group quickly enough to build a receive backlog. These observations do not establish that slower delivery would improve latency.

## Possible spillover

In all 446,246 scored observations the next recorded packet still belonged to the completed frame. On 320,977, its read began at least 1 ms after the completion marker. In 2,983/446,109 comparable cases the next frame's first mapped packet timestamp preceded that read start. In 1,654 cases at least 1 ms overlapped. Most of the latter came from new M4.10 Ethernet runs (1,099). A timestamp is not proof that the packet was ready for app delivery. Determine whether depacketization, direct decoder submission, socket work or instrumentation coincides with the overlap and whether the next presentation actually suffers before considering a new queue or thread.

## Reproduce

Run `python host/engine/tests/batch_boundary.py` and `python host/engine/tests/receive_path.py` with the three private archive directories in order M4.10, M4.9, M4.9E and a distinct output CSV path for each. Run `python -m unittest discover -s host/engine/tests`. The tests cover wrap, equal and reversed stamps, incomplete frames, fallback, boundary arithmetic, read order, work after completion and overlap with a newer frame. No device was contacted.
