# M6.1 and M6.3 · Does smoothing a sender burst help?

**2 January 2027 · Offline mechanism check.** Keep the current sender. Per-batch timing can prevent overflow in a narrow queue with spare sustained capacity. It made no difference to the modeled blackouts, host interruptions or uncapped serial path and could make overload worse. The [matched incidents](fold5-offline-replay.md#same-frame-delivery-check) do not establish queue overflow on the Fold. Do not extrapolate the simulated percentages to Wi-Fi, gameplay or any preset.

## Design and scoring

The [work log](performance-unattended-plan.md) records the exploratory and confirmation decisions. The [sender](../host/engine/native/src/stream.cpp) caps each batch at 64 KiB and 64 packets. Before the next batch it tests whether the previous group reached a millisecond of nominal 800 Mbps service. Two batches may therefore be released together. The [model](../host/engine/tests/delivery_model.py) retains integer packet arithmetic, block boundaries and debt across frames. The four arms cross the existing batch cap with 12 packets and the existing grouping with a due-time check on every batch. No arm changes the requested bytes, parity, frame source or service within a pair. Smaller batches cost more calls. The model assumes zero call cost, exact timers, no OS buffering and fixed packet size without link overhead.

Each seed drives six seconds per profile. Synthetic variable demand includes a periodic larger frame. The four FPS, nominal data Mbps and packet-byte tuples are (60000/1001, 15, 1024), (60, 50, 1400), (90, 50, 1200) and (120, 100, 1400). These are deliberately different loads. They **cannot isolate refresh rate**. Parity adds 20% rounded up per block. A serial queue includes the packet in service, rejects at capacity and retains partial service across capacity changes. Transit defaults to zero. Real NIC, aggregation, contention, receiver cost, background audio and power remain unmeasured.

* Fast service is 940 Mbps. Serial service is twice nominal data demand. Neither drops packets. Finite uses serial service and a 96 KiB queue rounded up to packets. Saturated reduces finite service to nominal data demand before parity. Step temporarily reduces it to half nominal, rounded down.
* Blackout temporarily stops serial service. Host skips source frames for the same window with uninterrupted service. Pauses were 55 ms in both exploratory seeds, 165 and 85 ms in confirmation. Impaired delays one packet and erases seven by ordinal on the serial path. These are controlled falsifiers. They are not a reconstruction of a specific incident.
* Data requires every systematic packet. Ideal uses the earliest sufficient distinct shards in **each** block. See [receiver thresholds and block transitions](../client/android_engine/app/src/main/jni/moonlight-core/moonlight-common-c/src/RtpVideoQueue.c). Ideal ignores corruption, abandonment on newer blocks, repair time and reference dependencies. Neither basis represents displayed frames.
* On time means complete within one stream period of frame availability, including incomplete frames in the denominator. Gap counts measure successive completion events in time order, including the source-window edges. Recovery measures from event end to completion of the first of four successive post-event frames in source order within budget. First arrival uses the first systematic packet. Percentiles use complete frames only. Common-frame statistics pair IDs delivered by both arms and measure individual latency changes. Preserve both views because gaining slower frames can increase aggregate latency even with no delay to previously delivered frames.

## Findings

[All 1,024 scores](m6-fifo.csv) include every arm, scenario, basis and seed. Exploration used 7 and 31. Confirmation used 101 and 137 with the original cap and per-batch timing as the candidate. Each range below spans eight paired confirmation cases. Values are candidate minus grouped baseline.

| Path | On-time change, data (pp) | On-time change, ideal (pp) | Interpretation |
|---|---:|---:|---|
| Fast | 0 | 0 | Up to 0.099 ms more completion P95 |
| Serial | 0 | 0 | Unchanged completion |
| Finite | 0 to +21.25 | 0 to +45.14 | Gains concentrated where frequent overflow made baseline particularly poor |
| Saturated | −2.59 to +4.72 | −2.59 to +4.72 | Fixed smoothing can hurt |
| Step | 0 to +20.83 | 0 to +43.75 | Includes the same baseline overflow outside the step |
| Blackout, host, impaired | 0 | 0 | No improvement in interruptions or recovery |

On the finite link with ideal repair, the 60/50 and 120/100 profiles gained 20.00–45.14 percentage points but aggregate median completion increased 0.672–0.728 ms. The P95 of changes for common frames was zero. The 59.94/15 and 90/50 profiles gained nothing on these seeds. Smaller batches alone and in combination added up to four and two ≥50 ms gaps respectively under saturation. All arms fail at least one generalisation guard. The screen required ≥1 point gained on constrained paths, ≤0.5 ms median cost, no additional missing frames or ≥50 ms interruptions and ≤0.5 ms P95 cost under abundant service. Retain the negative results.

Next separate actual measured frame demand from the chosen queue size. Test whether realistic packet groups could overflow without detectable loss, and whether evidence of spare service and queue pressure arrives early enough to make a bounded decision. Do not derive capacity from configured video bitrate. Recheck with accurate timers, counters, real Wi-Fi and Ethernet before considering any live change.

## Reproduce

Run `python host/engine/tests/delivery_sweep.py explore explore.csv` and repeat with `confirm confirm.csv`. Prepend the stage column when combining. Run `python -m unittest discover -s host/engine/tests` for the arithmetic, loss, partial-service, block and experiment tests. No hardware or game is needed.
