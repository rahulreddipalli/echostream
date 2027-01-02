# M3 to M6 · How much short frame spacing survives delivery?

**2 January 2027 · Offline, Fold 5 Cyberpunk.** Keep the host timing guard. A short bitstream-ready interval usually reaches the sender and often reaches the phone. The archive cannot tell us whether removing the guard will help or harm gameplay. The [factor screen](m3-simulation.md) also found a supply-dependent risk. Measure short intervals alongside long gaps in future host experiments.

## Evidence

The predeclared screen required at least 80% of short intervals to remain short at first submission. The [43 trials](m6-host-compression.csv) clear it on both links. Counts are consecutive host IDs. Each downstream column counts the **same** short-ready pairs meeting that threshold again at that stage, without conditioning on any intervening stage. The kernel and completion columns use only RX joins. The two trims are overlapping views.

| Window | Valid host pairs | Short ready | First submission | Final return | RX joins | First kernel | Last kernel | Completed |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Ethernet, full | 126,834 | 2,345 | 2,214 | 2,200 | 2,340 | 2,025 | 2,011 | 1,992 |
| Wi-Fi, full | 75,130 | 1,368 | 1,318 | 1,304 | 1,364 | 1,110 | 1,083 | 1,087 |
| Both, full | 201,964 | 3,713 | 3,532 | 3,504 | 3,704 | 3,135 | 3,094 | 3,079 |
| Both, trimmed | 180,010 | 1,877 | 1,842 | 1,824 | 1,870 | 1,568 | 1,524 | 1,501 |

* Across full trials, 95.1% remained short at submission. Median trial percentage was 95.3%. Excluding the two trials with host trace loss gave 3,329/3,498. Six possible pairs inside the full valid ID ranges and two inside trimmed ranges were excluded. Four first-kernel and five last-kernel gaps were inverted, all wireless. None counted as short.
* A preceding long ready interval occurred in 1,199/3,675 observable full cases and 355/1,873 trimmed cases. The median of trial median changes in encoded bytes was −332 and −125 respectively. Compare sizes locally because shorter output spacing can coincide with reduced demand. Startup and teardown contribute disproportionately.
* Measured arrival spacing includes transport, hardware and scheduling effects. RX uses the first and last valid kernel timestamps **before** frame completion and the app's completion marker. No client timestamp is subtracted from a host timestamp. Short spacing can be useful catch-up. It does not identify loss, user-visible stutter or an optimal buffer.

## Hypothetical residual service

Match each short pair to a normal pair within 120 IDs in the same trial. Require equal batch and fallback counts and at most 10% differences in both packet count and encoded bytes for each frame. Exclude overlapping or reused control frames. Greedy matching yielded 2,464 full and 1,781 trimmed pairs. Cases can cluster. The matching yield changes with trimming and trials are heterogeneous, so do not infer treatment effects or compare links as randomized arms.

| Assumed service / measured mean packets per second | Short cases with unfinished work | Controls with unfinished work | Mean excess work, ms | Trimmed mean excess, ms |
|---|---:|---:|---:|---:|
| 1.2× | 1,817 | 383 | 3.236 | 3.934 |
| 2× | 202 | 3 | 0.123 | 0.074 |
| 4× | 48 | 3 | 0.017 | 0.003 |

The model feeds recorded batch requests including parity into an initially empty, lossless, infinite serial FIFO. Work means remaining time just before the first batch request of the second frame. Means weight each matched pair equally. Equal packet cost comes from total observed packets divided by the full ready span plus one nominal period, also for the trim. Carry history through the trim and reset at discontinuities. Missing history can understate demand. Actual link capacity, queue occupancy, service outages, packet sizes and NIC departure times are unknown.

The difference shrinks rapidly with spare service. A global delay to eliminate short intervals would charge even high-capacity paths.

## Do short-ready pairs predict an explicit discard?

**No evidence in this sample.** Use the same controls and require decoder output and exactly one later or simultaneous submission or discard for all four identities. Do not require a matched display to count a discard. The screen required an excess of at least one percentage point on each link after trimming. Neither side had any explicit discard in the scorable matched sets. This remained true when examining scorable cases and controls independently. The client windows do contain 92 explicit discards overall. These were not concentrated in this set of host timing events.

| Window | Matched | Known dispositions on both sides | Long incoming display interval, short : control | Same preceding ready class, eligible | Long intervals in same class, short : control |
|---|---:|---:|---:|---:|---:|
| Full Ethernet | 1,522 | 960 | 7 : 1 | 777 | 1 : 0 |
| Full Wi-Fi | 942 | 629 | 10 : 3 | 541 | 4 : 1 |
| Trimmed Ethernet | 1,073 | 879 | 6 : 1 | 715 | 0 : 0 |
| Trimmed Wi-Fi | 708 | 587 | 10 : 3 | 507 | 4 : 1 |

Count a long incoming interval if the observed compositor interval ending at **either** identity exceeded 1.5 video periods. All four identities had usable incoming intervals for every jointly known pair here. Use a single tracked layer, exclude polling holes and require the existing presentation join. An interval ending at the **earlier** frame can precede any consequence of the shorter spacing. On both links, six trimmed cases had a preceding long ready gap and a long incoming display interval. Only one of 236 trimmed cases with a long prior ready gap had a control also following a long gap. The same-class sensitivity therefore largely excludes recovery. No causal effect or general safety claim follows.

All 43 client traces reported some lost telemetry. Host start/end and the actual client benchmark window also differ. Unknown outcomes never count as successful. [Per-trial groups](m6-compression-outcomes.csv) retain missing observations, link, policy, loss and independent counts. The [next replay](m6-queue-observer.md) uses the client's own backlog evidence.

## Reproduction

Run `python host/engine/tests/host_compression.py <private-M4.10-root> output.csv` and `python -m unittest discover -s host/engine/tests`. Short means below 0.75 stream periods, long above 1.5, normal 0.90–1.10 inclusive. Trim removes five seconds at each end of valid host readiness. The [analyzer](../host/engine/tests/host_compression.py) uses stages 4, 7, 6 and batch requests at 8. It rejects malformed host batches, missing adjacency and reversed ordering. This does not test live guard removal, measured latency or other devices.

Run `python host/engine/tests/compression_outcomes.py <private-M4.10-root> outcomes.csv` for the client joins. Sum counts over preceding classes within one trim. Each side's unilateral discard count includes decisions with unscorable counterparts.
