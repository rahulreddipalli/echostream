# M6 · Which packets could the current sender actually separate?

**2 January 2027 · Archived exposure check.** In 447,466 complete video frame records, **none reached a second pacing check inside the frame**. The first check, including any time owed by the preceding frame, still applies. Operating system submission, serialization and wireless aggregation can still separate packets. Changing the behavior of an existing *later* wait could not affect these frames. A new pacing point would be a different intervention and needs independent evidence.

## Sender envelope

The [sender](../host/engine/native/src/stream.cpp) limits a batch to 64 packets and 65,536 bytes of blocks. It checks the first request then checks again **before** a batch only after prior requests have reached an integer millisecond of nominal service. For an observed maximum batch of B packets, a block occupies at most floor(65,536 / B) bytes. This gives a conservative minimum group threshold of floor(100,000 / floor(65,536 / B)) packets. The count before the last request must reach this threshold for any later check to be possible. Crossing it with the last request is too late. The proof needs neither a bitrate assumption nor synchronized clocks.

The [reader](../host/engine/tests/group_opportunity.py) checks publication order, batch and call pairing, host timing, payload, parity and totals. It applies the bound separately per frame and also with the largest batch across a session, conditional on constant packet size. Both methods give the same result. Eight other frame records were incomplete or inconsistent. Ten sessions reported some host trace loss. No observed fallback in valid frames. All rows include warm-up and shutdown. Use observed identities as the denominator because entire missing frames may be invisible.

| Archive | FPS | Valid frames | One batch | Two batches | Median measured encoded Mbps |
|---|---:|---:|---:|---:|---:|
| M4.10 | 60 | 202,010 | 23,290 | 178,720 | 32.20 |
| M4.9 Wi-Fi | 60 | 33,675 | 4,440 | 29,235 | 32.12 |
| M4.9E Ethernet | 60 | 33,718 | 4,471 | 29,247 | 32.14 |
| M4.9 Wi-Fi | 90 | 42,951 | 42,859 | 92 | 31.25 |
| M4.9E Ethernet | 90 | 43,161 | 43,056 | 105 | 31.21 |
| M4.9 Wi-Fi | 120 | 45,977 | 45,977 | 0 | 30.09 |
| M4.9E Ethernet | 120 | 45,974 | 45,974 | 0 | 30.19 |

[79 trial records](m6-group-opportunity.csv) account for 22,567,014 video packets including 3,944,963 parity packets. These tests used a 50 Mbps selection. All host trace headers reported 38,988 kbps. Measured columns use stage 4 bytes over the valid ready span plus one video period. This differs from selected quality, configured encoder allowance and wire demand. The largest recorded request was 46 packets at 60 and 90 FPS and 35–36 at 120 FPS. At the higher frame rates most frames had fewer packets. Do not extrapolate to higher bitrates, different packet sizes, or other content.

In the [32 matched core incidents](m6-group-incidents.csv), 29 delayed frames used two requests and three used one. The same was true in their controls. The prior frame and next three also never reached an internal pacing check. This clears the ≥90% single-group exposure screen but identifies no causal advantage to smaller bursts.

## Where did the largest interval open?

For each delayed frame and its predecessor, the [packet comparison](../host/engine/tests/batch_gaps.py) includes receipts after app completion. Check original identities across both flanking frames, including RTP sequence wrap. Require packet counts, in-order reads, valid kernel timestamps and unambiguous batches. Assign each original to its recorded stage 8 request. For every adjacent pair subtract host request spacing from kernel arrival spacing, then select the maximum difference. A pair inside one request has zero *request* spacing. Its true departure spacing is unknown. Flag differences of at least two stream periods. Controls are the same locally matched pairs as in the [delivery audit](fold5-offline-replay.md).

**Strict result.** Twelve M4.9 Wi-Fi cases passed. One lacked complete packet evidence. Eight of twelve had a peak excess of at least two periods. Six were inside one request and two crossed a frame boundary. No such excess appeared in any of 13 controls. All 19 M4.10 cases and 19 controls failed the strict monotonic kernel timestamp check. The predeclared within-request screen reached exactly half in the small M4.9 subset. There is no strict replication.

**Sensitivity after inspecting the failures.** M4.10 exhibited small backwards kernel steps even in quiet controls. Maximum reversal within each pair ranged from 53 to 1,276 ns. Preserve original sequence order and the failed status. Using the recorded values as-is, all 19 case maxima exceeded the two-period threshold. Three were within one request and 16 crossed frame boundaries. No control exceeded the threshold. The smallest case separation from a competing location was 27.87 ms. Every case or control was more than 0.27 ms from the threshold. Even perturbing each kernel timestamp independently by 10 µs would not change these case locations or binary flags. That is a sensitivity assumption, not a measured timestamp error bound.

The median M4.10 case difference was 86.09 ms against 1.18 ms in controls. A difference of elapsed intervals cancels a constant clock offset, but not steps, rate error or changes in kernel timestamp mapping. The [full results](m6-batch-gaps.csv) retain every rejection and the raw timing classification on rows marked reversed. Do not pool failed cases into the strict estimate.

In neither cohort did the largest excess of at least two periods fall between separate requests of the same frame. Even a gap inside a request could involve later host network processing, queueing, a service interruption or timestamp behavior. This measure cannot identify a radio cause. Keep the existing timing and investigate whether demand explains ordinary delay growth *before* an interruption. Track timestamp integrity separately.

## Reproduce

Run each script with the private M4.10, M4.9 and M4.9E archive directories in order. The last argument for `python host/engine/tests/group_opportunity.py` is an existing scratch directory. For `python host/engine/tests/batch_gaps.py` it is an output CSV path. Run `python -m unittest discover -s host/engine/tests`. Tests cover the conservative threshold for every integer block size from 1 to 65,536 bytes, FEC boundaries, marker loss, timestamp ties and inversion, late packets, unsupported fallback, order, and sequence wrap. Exact debt and wait behavior require the [optional observer](m6-send-timing.md) in a separate hardware test.
