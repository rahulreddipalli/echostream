# Fold 5 offline review · 2 January 2027

## Decisions against the revised roadmap

The reference is [the 43-run checkpoint](fold5-m410.md) at 39de925. The revised rules are in 2e7e88f and 2d1b8ba. Rechecking the local 1,000-file archive found no hash mismatches. The installed Fold APK and host executable matched the saved binaries at preflight. The local working patch contains later transport diagnostics. A clean checkout or rebuild cannot establish historical binary identity. Keep the next 11 hardware repeats on the frozen setup, with a separate bridge and day block.

| Prior evidence | Decision for realistic play | Test that could change it |
|---|---|---|
| [M1 and M2](fold5-m1-m2.md) established joins, fixtures and compositor measurement | Retain the tools. Reopen source identity, coverage and measurement overhead. Every M4.10 run lost some trace events. | Validate known content identities, incomplete observations and tracing off/light/full at the same effective settings. |
| [M3](fold5-m3.md) reduced wait and exposed source jitter. [M3.1](fold5-m31.md) recovered some cadence. | M3 is superseded. M3.1 stays experimental. Fixed 1.1 with M3.1 improved Ethernet cadence by 0.63 points at cap 120 and lost 0.88 points at cap 60. | Uncapped pressure, surplus and crossings with capture and encoder early rejection varied independently. Use the M2 scheduler as the control. |
| [M4.1](fold5-m41.md) tested shorter leads. [M4.2](fold5-m42.md) introduced preset-specific decisions. [M4.3](fold5-m43.md) switched to fullscreen comparisons. | Preserve four user goals. Keep fixed 1.1 as Adaptive's reference. Earlier submission alone does not prove an earlier visible picture. | Check actual missed slots, delivery tails, local delay and queue growth at each verified display mode and preset. |
| [M4.4](fold5-m44.md) traced Auto misses and [M4.5](fold5-m45.md) varied source and host mode. | Distinguish late source, late delivery, decision and display. A game cap is a diagnostic control. | Use actual game frame times, GPU pressure, encoder queues and eligible captures. Keep quality unchanged. |
| [M4.6](fold5-m46.md) replayed policies and [M4.7](fold5-m47.md) tested A/B/C. | A/B and sub-period settings stay in the lab. Do not promote C based on a spare refresh or a fractional ratio. | Replicate gains above Auto at fixed capture and measure their cost, including recovery after bursts and inactive periods. |
| [M4.8](fold5-m48.md), [M4.9](fold5-m49.md) and [M4.9E](fold5-m49e.md) covered demand, fractional cadence and Ethernet. | Retain the live Balanced fractional correction. Keep historical triple scores separate from ordered grid accuracy. Preserve the source-limited 120 FPS result. | Compare actual 90/90 and 90/120 separately. Test unusual ratios, changing refresh, service limits, bitrate and held-out configurations. |
| [M4.10](fold5-m410.md) custom benchmark and working-tree player integration | The local code has profile resolution, gameplay mode, per-session capture, separate display requests and an experimental C entry. The revised plan calls for lab-only C pending evidence. Exposure and inheritance need reconciliation before deployment. | Verify four configuration snapshots for live and benchmark mode, including rollback and the next title. Old controls differ in focus and ADB route. |

**Next choice.** Test whether the receive gap signal also appears during smooth intervals before building a controller around it. Study variable Wi-Fi first and compare wired behaviour at matched quality. Avoid absolute host steering with uncertain clocks. Preserve all four presets and explicit user choices. No live policy change is justified here.

## Raw trace checks

The offline run rejoined 43 M4.10 scenes plus 18 M4.9 and 18 M4.9E scenes. The new report checks full and core gap and freeze counts, fresh and total FPS, decoder-output P50 and callback P50 against the M4.10 CSV. All passed at published precision. [Gap data](fold5-m410-gaps.csv) now includes both endpoints. All 62 old timestamps matched the start endpoint. The corrected core requires both presentations inside seconds 1 to just before 63.

* There were 20 core gaps ≥50 ms, all wireless. In 16, the largest first-packet spacing at the phone kernel reached 50 ms. Three more showed at least 50 ms of kernel spacing at the longest within-frame read interruption of the next presented frame. One met neither condition. These are retrospective counts conditioned on a visible gap. They give no false-positive rate.
* The five core freezes ≥100 ms came from two sessions. For the same adjacent frame IDs, submission spacing was 15.97–17.63 ms and kernel spacing was 105.40–168.10 ms. The 108.29 ms edge case instead had 102.50 ms between submissions and 102.85 ms at the kernel. Neither endpoint measures the actual time on air.
* [Clusters](fold5-m410-clusters.csv) group successive gaps separated by less than one second of quiet time in the same run. Three clusters contain core gaps. After their final interruption it took 383 ms (CZ-1), 292 ms (DZ-2) and 183 ms (BF-2) to observe ten consecutive on-grid intervals with increasing matched handoff IDs. The ten intervals themselves require about 167 ms. Missing evidence and end-of-scene censoring yield blank cells. This is a handoff proxy for recovery, not content identity.

## M6.2 · Test a possible warning against the other intervals

**Reject one-period silence as a standalone reason to add buffering.** [Per-run counts](fold5-delivery-screen.csv) use the same 1–63 s core. Count at most once per observed presentation interval. The outcome is a gap ≥50 ms, so shorter intervals include smaller stutters. Missing evidence is a separate outcome. Thresholds were fixed before applying the screen to the older M4.9 and M4.9E cohorts. These are previously studied data, not independent confirmation.

The first two signals use evidence available only **after** the gap. They measure the largest first-kernel-packet interval for matched adjacent frame IDs, then also include the kernel interval at the longest pre-completion read interruption of the next presented frame. Each uses the absolute 50 ms threshold. The other two signals use only packets or completions observed by the preceding presentation timestamp, with a silence threshold of one requested video period. The onset is known from the offline compositor trace. This does not demonstrate a live trigger.

| Archive | Gaps | First packet ≥50 ms | Including within frame | Prior read silence, hits / other alerts | Prior completion silence, hits / other alerts |
|---|---:|---:|---:|---:|---:|
| M4.10 Wi-Fi | 20 | 16 | 19 | 14 / 804 | 18 / 4469 |
| M4.10 Ethernet | 0 | 0 | 0 | 0 / 950 | 0 / 4583 |
| M4.9 Wi-Fi | 14 | 4 | 10 | 7 / 1347 | 12 / 9253 |
| M4.9E Ethernet | 1 | unknown | unknown | 1 / 1594 | 1 / 5848 |

The first-or-within test also flagged seven shorter Wi-Fi intervals in M4.10 and eight in M4.9. It lacked complete evidence in 1,162 and 178 shorter intervals respectively. For M4.10 Wi-Fi only 14 of 818 prior-read alerts preceded a ≥50 ms gap. Even with perfect onset observability, acting every time could affect hundreds of otherwise shorter intervals. The wired event was already late at source. Keep the signal for attribution. Investigate the earliest avoidable delay through batch, completion and decode recovery, with matched quiet controls and no new wait on clean paths.

Reproduce each cohort with `python host/engine/tests/delivery_screen.py COHORT ARCHIVE OUTPUT.csv`, using m410, m49 or m49e. The combined CSV concatenates those outputs with one header.

## Same-frame delivery check

[Incident pairs and controls](fold5-delivery-pairs.csv) cover all 102 intervals ≥50 ms across the three cohorts. Between the presented endpoints, select the adjacent IDs with the largest receive completion spacing. Require uninterrupted completion evidence. Compare those same two IDs through the pipeline, using differences within each local clock. A delivery flag requires last pre-completion kernel timestamps separated by ≥60% of the display gap and ≥1.5 video periods, with send-loop ends <1.5 periods apart. The send loop includes parity. Its end and the last observed receive packet need not represent the same datagram. Neither host call duration nor return time measures NIC departure.

For each event seek an unused shorter interval in the same run's 1–63 s core outside ±1 s of every gap, with adjacent displayed IDs, equal batch and fallback counts and encoded bytes within 10% on **both** frames. Give core cases priority. Medians in ms for the 20 M4.10 core cases and their controls follow.

| Inter-frame spacing | Cases | Controls |
|---|---:|---:|
| Host send-loop end | 16.36 | 16.54 |
| Android last kernel packet | 97.90 | 16.25 |
| Receive completion | 97.85 | 16.03 |
| Decoder output | 99.26 | 15.79 |

19/20 flagged, all concentrated in two Wi-Fi runs. BF-2 had 31.59 ms at send end, 48.35 at kernel, 49.46 at completion and 56.78 at output. None of the other 42 full-session edge events flagged. M4.9 reproduced the direction in 13/14 core gaps across six Wi-Fi runs. The remaining event lacked a control. M4.9E's single core gap lacked a reliable pair. No edge events flagged there or in M4.9. This is retrospective selection on completion, unsuitable for estimating prediction accuracy or causal effects. A negative spacing difference can reflect catch-up. It is not negative latency.

Reproduce with `python host/engine/tests/delivery_pairs.py COHORT ARCHIVE OUTPUT.csv` for m410, m49 and m49e. Prepend the cohort column when combining. Prioritise distinguishing queue pressure from an interruption in delivery. A few milliseconds of extra buffering cannot cover this tail.

## Original packets and catch-up

The [identity audit](fold5-delivery-audit.csv) reselects the 102 gaps above, checks their controls and follows each selected adjacent pair through another quarter second of nominal frame IDs. It includes originals observed after completion. [RtpVideoQueue.c](../client/android_engine/app/src/main/jni/moonlight-core/moonlight-common-c/src/RtpVideoQueue.c) logs the original packet before rejecting old sequence numbers. The zero-length completion marker follows successful assembly. EXR1 does not individually label parity. [stream.cpp](../host/engine/native/src/stream.cpp) assigns successive sequence numbers through all data and parity blocks. Match full, contiguous flanking frames, check counts across the 16-bit wrap and require each observed packet to fall inside its own frame's sequence range. Duplicates never fill a hole. Trace omissions, inconsistent anchors and absent host records leave the result unscored.

| Flagged core cases | Complete identity windows | Missing / expected observations | Compressed / scored | Median next three intervals, send vs kernel | Matched controls compressed |
|---|---:|---:|---:|---:|---:|
| M4.10 Wi-Fi | 19/19 | 0 / 21,758 | 16/19 | 50.12 vs 6.32 ms | 0/19 |
| M4.9 Wi-Fi | 12/13 | 2 / 14,402 | 10/13 | 49.53 vs 14.15 ms | 0/12 |

Compression requires three successive last pre-completion kernel intervals totalling ≤1.5 periods when the corresponding sender ends span ≥2.5 periods. Each sum starts at the delayed ID. One M4.9 control had identities but insufficient timing evidence. There were no duplicate or within-frame out-of-order originals in those flagged windows. Both missing originals were in VZ60-50a at 36.34 s, which still had a completion marker. The pair's 216.64 ms display gap included 190.70 ms of within-frame receive spread. The archive cannot identify exactly where those originals disappeared. M4.9E's single core gap lacked the original pair. Sixty-six of 67 edge gaps lack the required future host coverage. Windows can overlap, so the denominators count observations and do not establish independent loss probabilities.

The peak requested packet count in a sliding 250 µs window over the selected pair matched its control for all 32 flagged pairs. This is conditional on selecting similar frame sizes and batch counts. On M4.10, send-to-kernel spacing excess over the full span had a median of +1.89 ms and ranged from −191.84 to +49.79 ms. A negative value is possible when the preceding ID was already delayed. A fixed loss or competing-traffic model cannot be inferred from these timing changes alone. Keep the [queue-overflow experiment](m6-fifo.md) as a stress control. Do not deploy more parity or a fixed pacer on this evidence.

### Can the player show a newer buffer immediately?

Within the 16 compressed M4.10 windows, all 64 observations in the first four IDs reached decoder output. There were 38 rendering submissions, 38 matched handoffs and 26 explicit non-rendering releases at stage 7. The matched controls had 64 rendering submissions and handoffs. Median elapsed time across the first four dequeues was 5.60 ms versus 51.05 ms. Of the 34 submitted IDs with an observed successor inside those four IDs, zero had a newer dequeue by submission and all 34 did by presentation. Controls were 0/48 and 28/48. M4.9 compressed windows had 1/20 and 19/20 respectively.

The [renderer](../client/android_engine/app/src/main/java/com/limelight/binding/video/MediaCodecDecoderRenderer.java) time-stamps stage 5 when dequeue returns and stage 6 just before the rendering call. Adaptive ordinarily makes the decision and releases on that same thread before requesting the next output. Zero overlap can therefore arise **by construction**. It cannot resolve whether another buffer would be returned by an immediate nonblocking poll. Availability by presentation also does not prove the latch was open. Keep the current release path. A future isolated test should instrument successful zero-time polls, stage 7 discard reasons, missed first recovery slot, age, decoder starvation and resource cost. Preserve all encoded dependencies and compare against the same preset without added waiting.

Run `python host/engine/tests/delivery_audit.py --m410 M410_ARCHIVE --m49 M49_ARCHIVE --m49e M49E_ARCHIVE OUTPUT.csv`. The script fails closed on a changed incident or control match. Blank cells denote unavailable observations.

## Passive timing

The [known-truth exercise](m5-clock-truth.md) tests the limits of containment. Real traces cannot verify their own accuracy. The causal counts below assume samples become available at the recorded response-header end, which precedes parsing and publication. Compare the 1 ms and 10% of stream-period half-width screens as sensitivity analyses only. Do not turn either threshold into a release or capture decision.

| Cohort | Joined | Causal ≤1 ms | Offline ≤1 ms | Causal ≤10% of stream period |
|---|---:|---:|---:|---:|
| M4.10 Ethernet | 103,340 | 59,636 | 92,702 | 102,349 |
| M4.10 Wi-Fi | 61,163 | 0 | 0 | 0 |
| M4.9 Wi-Fi | 98,429 | 0 | 0 | 0 |
| M4.9E Ethernet | 98,499 | 62,069 | 92,981 | 67,298 |

No wireless observation in these cohorts met either causal half-width screen. This concerns uncertainty in exchange-based cross-device attribution. Local timing can still be measured. See the [M5.2 reservation and cadence check](m5-slot-screen.md).

[Per-trial replay](fold5-clock-replay.csv) compares the existing offline estimate, which can use later exchanges, with the interval available from completed exchanges only. Values are medians of trial P95 half-widths in ms. Matched counts use the first kernel timestamp and host submission for the same frame.

| Cohort | Runs | Matched / kernel frames | Causal | Offline |
|---|---:|---:|---:|---:|
| M4.10 Ethernet | 27 | 103340 / 103341 | 1.434 | 1.046 |
| M4.10 Wi-Fi | 16 | 61163 / 61163 | 4.301 | 3.683 |
| M4.9 Wi-Fi | 18 | 98429 / 98429 | 4.223 | 3.595 |
| M4.9E Ethernet | 18 | 98499 / 98501 | 1.358 | 1.003 |

No run had causal P95 half-width under 1 ms. This estimates uncertainty under the existing drift and timestamp assumptions. It does not measure actual error. The replay uses the [four timestamps](https://www.rfc-editor.org/rfc/rfc5905#section-8), two or more qualified exchanges, five-second maximum age, 250 ms maximum exchange and a 500 ppm envelope. A discontinuity, incompatible bounds or expiry requires requalification. Five runs each had one rejected exchange.

For M5.2, Android stage 28 records readiness immediately before target selection. Stage 23 is the deadline derived from the **selected** slot. Subtracting one observed refresh from it models a prior cutoff. It does not prove that slot was free or that the compositor would accept the frame. Compare with actual presentation, prior reservations and [Android frame timelines](https://developer.android.com/reference/android/view/Choreographer.FrameTimeline) before drawing a scheduling conclusion. Eight Balanced runs lacked these decisions and are explicitly unscored for this probe.

## Reproduce

Run from the repository root with the three local archive roots and an empty output directory. No device connection is needed.

```text
python host/engine/tests/fold_replay.py --m410 M410_ARCHIVE --m49 M49_ARCHIVE --m49e M49E_ARCHIVE --output OUTPUT
python -m unittest discover -s host/engine/tests
```

The direct single-run option is `python host/engine/tests/receive_report.py RUN_DIRECTORY --replay`. Keep full output local. No new player, game, or hardware experiment is represented by these tables.
