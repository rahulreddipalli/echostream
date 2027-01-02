# M6 · Does processing one frame delay the next?

**2 January 2027 · Fold 5 offline.** Investigate the receiver and decoder handoff during catch-up. Wireless frames whose packets arrived while the receiver was still busy showed both more discards and more delay among the frames that reached presentation. Most of the additional presentation time came after frame assembly. The measurements do not show how much a different threading model could recover.

## Preserve the denominator

From the [packet replay](m6-receive-path.md), select a case when the next frame's first mapped kernel timestamp precedes the start of the first observed socket read after the previous completion marker by ≥1 ms, counting only time after that marker. This read was for a trailing packet from the previous frame. A normal control requires the new frame's first stamp at or after that read start. Do not call the overlap CPU time. It can include scheduling, depacketization, synchronous input queueing and logging.

Require complete consecutive original packet sequences, including tail packets, valid kernel stamps, both host envelopes, no reversed read order, and no overlapping host send loops. For each verified case select a local control within 120 IDs from the same session. Require equal batch and fallback counts and ≤10% difference in packets and encoded bytes for **both** frames. Do not reuse controls or allow their frames to overlap cases. Preserve all verified cases in the [pair file](m6-overlap-pairs.csv). Host and client intervals stay on their own clocks.

| [Session groups](m6-overlap-sessions.csv) | Raw | Verified | Matched | Both in benchmark | Both matched to display |
|---|---:|---:|---:|---:|---:|
| M4.10 Wi-Fi | 271 | 269 | 234 | 135 | 80 |
| M4.9 Wi-Fi | 222 | 222 | 207 | 146 | 91 |
| M4.10 Ethernet | 1,102 | 1,100 | 448 | 4 | 4 |
| M4.9E Ethernet | 59 | 58 | 43 | 0 | 0 |

**1,102 full-session M4.10 Ethernet overlaps do not represent 1,102 gameplay events.** Only four matched pairs had both newer frames inside the phone's measurement window. Keep both windows. Benchmark eligibility uses the newer frame's first kernel receipt through frame completion. Presentation comparisons additionally require matching compositor identities and no intervening coverage hole. Counts of visible and explicitly discarded frames need not sum to all cases.

## Paired wireless results

All values are median case-minus-control differences in milliseconds, paired before taking the median. Full-session estimates include warm-up and shutdown. Display comparisons are limited to jointly visible pairs.

| Interval | M4.10 Wi-Fi | M4.9 Wi-Fi |
|---|---:|---:|
| Full, last required-path kernel receipt to completion | +1.196 | +0.841 |
| Benchmark, same measurement | +1.088 | +0.692 |
| Benchmark, prior queueInputBuffer call interval | +0.163 | +0.242 |
| Benchmark, first kernel receipt to completion | +1.095 | +0.394 |
| Visible, first kernel receipt to presentation | +5.675 | +5.270 |
| Visible, completion to presentation | +4.937 | +4.626 |

The one-millisecond completion threshold replicated directionally but only M4.10 crossed it. The 0.1-period display threshold cleared both cohorts at +0.341 and +0.399 periods. Earlier M4.9 visible effects were +6.656 ms (43 pairs at 60 FPS), +3.675 ms (25 at 90) and +4.236 ms (23 at 120). This supports a controlled experiment. It does **not** predict a five-millisecond saving.

* The last pre-completion kernel stamp of the newer frame was already present at the prior read restart on 102/135 M4.10 and 96/146 M4.9 in-window wireless cases. Stage 7 recorded a non-rendering release for 53/135 versus 1/135 controls and 55/146 versus 1/146 controls. A discard can be the correct choice under pressure. Visible timing excludes these decisions.
* Cases also had much tighter inter-frame arrival spacing than controls, by 13.36 and 7.70 ms respectively. Matching packet sizes does not remove burst history, previous slot reservations or decoder occupancy. Queueing work, early availability of the next frame, and later display pressure can share a cause.
* Two runs contributed 85/135 M4.10 wireless cases. The [kernel audit](m6-stamp-integrity.md) also matters. Only eight M4.10 in-window wireless cases had nondecreasing pre-completion timestamps, versus 146 in M4.9. The primary estimator uses the latest mapped stamp in the required-path set. Keep sensitivity to this choice, hardware variation and trial clustering explicit.

## Which thread was responsible?

The [FEC marker](../client/android_engine/app/src/main/jni/moonlight-core/moonlight-common-c/src/RtpVideoQueue.c) precedes depacketization. The [depacketizer](../client/android_engine/app/src/main/jni/moonlight-core/moonlight-common-c/src/VideoDepacketizer.c) records readiness before choosing direct submission or the existing decode-unit queue. The [JNI callback](../client/android_engine/app/src/main/jni/moonlight-core/callbacks.c) records handoff before copying. The [renderer](../client/android_engine/app/src/main/java/com/limelight/binding/video/MediaCodecDecoderRenderer.java) records stages 4 and 21 around queueInputBuffer. The capability is initially inferred from the AVC decoder, even when a different format is selected.

In 1,643/1,649 verified cases the previous marker, stages 2, 3, 4, 21 and next read start were in that order. Six cases lacked an unambiguous stage. This is compatible with direct submission. A concurrent consumer can also finish before the next read. The archived reports lack authoritative branch counts.

To resolve this in future runs, the local benchmark trace now counts attempts at the two actual depacketizer branches. Only the trace-enabled benchmark allocation accumulates counts. The host connection and decoder callbacks are unchanged. After receiver join, report `observedSubmitPath` (direct, queued, mixed or unavailable), `directSubmitAttempts` and `queuedSubmitAttempts`. These are attempts, not successful decodes or delivered pictures. A queue overflow still counts as an attempted queue submission. No device run has verified this instrumentation.

## Next decision

Model the existing direct and queued paths under identical arrivals, submit service and finite decoder capacity. Include both steady delivery and recovery, slower devices, bursty Wi-Fi, capped work, resets, unsolicited queue growth and starvation. Preserve compressed dependencies. Check whether an earlier read changes decoder admission or merely moves residence into another queue. Protect the first useful presentation and reject an improvement confined to packet counters.

Run `python host/engine/tests/receive_overlap.py <M4.10> <M4.9> <M4.9E> <scratch-directory>` and `python -m unittest discover -s host/engine/tests`. The [reader](../host/engine/tests/receive_overlap.py) records trial-relative event ordinals and durations without raw sequence, frame or clock identifiers. Native receive and depacketizer objects compiled for four Android ABIs, arm64 linked in scratch and focused Java tests passed. Neither a physical benefit nor a threading change is signed off.
