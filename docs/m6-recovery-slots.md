# M6 · Can a newer decoded picture take an existing recovery slot?

**2 January 2027 · Offline experiment. Keep current release timing.** There was room to display fresher images in the middle of an observed catch-up sequence. A bounded decision using only information available at release recovered some of that potential on one burst. It fell short on the earlier Wi-Fi cohort and introduced unnecessary holds on Ethernet. No application code, codec settings or deployment changed.

## Upper bound with future information

Start with the [same 26 paired Wi-Fi events](m6-recovery-age.md). Keep the first resumed update and the last observed boundary fixed. End each window at 250 ms after the first update or before the next ≥50 ms interruption, polling hole, unknown or reversed identity, or end. Compare the same number of visible updates at exactly the same times. No assumption that changing buffer ownership would actually reproduce this schedule.

Each interior update can keep its original frame or take a later decoded ID with newer host bitstream-ready time. Keep increasing IDs throughout. Require the original release to be timely against its stage 23 submission deadline, and the alternative stage 28 decision to be ready at least a quarter refresh before that deadline. This is optimistic even with the margin. It treats a predicted deadline as usable and assumes holding a buffer does not slow decoding. Balanced has no comparable prediction, so keep its two cases separate.

The [solver](../host/engine/tests/recovery_slots.py) works backward with full lookahead. On a monotone host timeline, the latest feasible choice at a later slot can only preserve or expand choices for earlier slots. A newer ID never decreases this slot's benefit. The implementation rejects reversed host supply. Unit tests compare its result with enumerating every allowed assignment for 500 small seeded instances.

Normalize each gain by the stream period. Average over **all** interior updates in the incident, then take the median across incidents. Since the display slot is fixed, the gain is a difference of two host times. It measures recency after encode, not game content or physical response.

| Adaptive cases | Interior updates | Reassigned | Incidents gaining | Median gain, periods/update | Zero-margin sensitivity |
|---|---:|---:|---:|---:|---:|
| M4.10 | 135 | 25 | 16/16 | 0.533 | 0.533 |
| M4.9 | 121 | 17 | 8/8 | 0.314 | 0.351 |
| Matched controls | 342 | 0 | 0/24 | 0 | 0 |

The [upper bound](m6-recovery-slots.csv) cleared the ≥0.25-period median and ≥50% incident screen in both cohorts, justifying a causal replay. The M4.10 events are all in one trial. The M4.9 Adaptive incident sample contains 60 and 120 FPS. Its two 90 FPS cases were Balanced.

## One pending output with no future information

The [offline candidate](../host/engine/tests/pending_recovery.py) reads original client decisions in timestamp order. All compressed input still reaches the decoder. Keep the first rendering release after a completion gap of at least two stream periods. Consider only the following four IDs. Require successful queue return of the adjacent successor by this rendering decision. Disable holding if the current and previous completion evidence or timing is missing, reversed or discontinuous.

* Permit at most one pending decoded output. Charge a single hold against the existing slot. Commit by the earliest of the predicted deadline minus a quarter refresh, predicted presentation minus 1.1 refresh periods, or the original release plus half the shorter stream/display period. Do nothing if the budget has expired.
* Swap only with the immediate successor if its observed next release decision was an Adaptive budget discard (reason 2) within the remaining time. Otherwise release the original on timeout or the next decision. A new gap retires the candidate. Later decisions keep their recorded slot choices.
* This replay observes the original decisions and assumes zero release and wake-up overhead. A real implementation might lose decoder capacity, change callback timing, delay subsequent releases, or miss a slot. An event count measures simulated exposure. It cannot show that timing is safe. No slot savings were assigned to missing evidence.

| Adaptive incidents | Held | Changed interior updates | Incidents gaining | Median gain, periods/update |
|---|---:|---:|---:|---:|
| M4.10 | 22 | 19/135 | 15/16 | 0.202 |
| M4.9 | 10 | 7/121 | 6/8 | 0.065 |
| Matched controls | 0 | 0/342 | 0/24 | 0 |

No [paired incident](m6-pending-incidents.csv) held its first update, changed its final identity or reversed order. M4.9 missed the predeclared 0.125-period median. Across the [71 complete Adaptive windows](m6-pending-sessions.csv) there were 117 modeled holds, 75 replacements, 12 timeouts and 30 early flushes. The maximum hold was 4.17 ms. Total modeled hold time was 206.58 ms, counting every exposure even when no replacement occurred. These are buffer residence costs, not estimates of added presentation latency.

| Baseline window | Holds / original submissions | Replacements | Holds outside ≥50 ms gaps and the following 250 ms |
|---|---:|---:|---:|
| M4.10 Wi-Fi | 37/61,053 | 31 | 12/60,827 |
| M4.10 Ethernet | 0/103,314 | 0 | 0/103,272 |
| M4.9 Wi-Fi | 78/75,395 | 44 | 68/75,183 |
| M4.9E Ethernet | 2/75,678 | 0 | 2/75,665 |

All cohort exposure fractions stayed below 0.1% outside these observed windows, but four individual M4.9 Wi-Fi trials exceeded that limit. Exposure is not proof of harm or a false positive. The masks use compositor gaps retrospectively, including possible sampling holes. They never control activation. Full-window counts include 90 FPS and additional non-incident releases. No observed order violations occurred. Unseen callbacks, trace loss, missing IDs, frame dependencies, audio, thermals and resource contention still need live validation.

## Decision and reproduction

Reject this hold as a general optimization. Return to the earlier delivery delay. Distinguish delayed host batches from time after socket return and before kernel observation. Preserve the user's quality settings. Keep the replay for bounded comparison with later delivery work.

Run `python host/engine/tests/pending_replay.py <M4.10> <M4.9> <M4.9E> <existing-scratch-directory>` and `python -m unittest discover -s host/engine/tests`. Outputs are pending-incidents, pending-sessions, recovery-slots and recovery-age CSVs. The original recovery-age export was reproduced byte for byte. Counts in the two guard conditions reuse the same trials.
