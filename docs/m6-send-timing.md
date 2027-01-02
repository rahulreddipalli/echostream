# M6.2 · Observe the sender's decision before a scheduled wait

**2 January 2027 · Local, disabled, unvalidated on hardware.** Existing host traces record requests and returns. A late request could reflect time spent preparing the next group, a scheduled wait, delayed resumption, or additional work before the request. The [opt-in observer](../host/engine/native/src/stream.cpp) separates those intervals without changing the pacing calculation. A request still does not prove a packet crossed the network.

## Scope and rollback

The [native option](../host/engine/native/cmake/targets/common.cmake) `ECHO_BENCHMARK_SEND_TIMING` defaults to OFF. To collect new evidence later use a separate diagnostic engine configuration with `-DECHO_BENCHMARK_SEND_TIMING=ON`. It only adds events when both a benchmark and an existing host trace are active. The stream protocol, app settings, encryption, bitrate, batch limits, FEC, target times and sleep calls are unchanged. Rebuild without the option to remove the code. No build was installed or deployed.

The writer marks eligible CSVs with `send_timing=1` and retains [all previous stage numbers](../host/engine/native/src/performance_trace.h). Read each frame's sender events in CSV publication order. Sorting these rows by time is incorrect. After the existing stage 10 for each checked batch the observer publishes two earlier samples already available to the sender. They can influence later work and can be dropped independently.

| Stage | Timestamp | Value |
|---|---|---|
| 24 | Initial due time, including any debt carried into this frame | Integer packets in one millisecond of nominal service |
| 25 | Existing clock read immediately before the possible sleep | Cumulative packets submitted earlier in this frame |
| 26 | Subsequent due time used in the same pacing branch | Same cumulative packet offset as the following 25 |

Check the first batch, then only batches preceded by a group reaching the packet threshold. Unchecked batches retain their existing stages. Initial checks emit 24 and 25. Subsequent checks emit 26 and 25. Due time equals the anchor plus the integer floor of offset times 1,000,000 ns divided by the threshold. Group accounting spans FEC blocks. This is the sender's pacing arithmetic, never a link capacity estimate.

## Analysis

In a diagnostic build with the local `ECHOSTREAM_CAPTURE_LAB` directory set, enable timing for one benchmark by writing a single ASCII line `on` in `send-timing.txt` before starting. Missing or malformed markers leave it off. The engine samples the marker once during session allocation. This enables off/on comparison within one compiled binary. Without a lab directory the opt-in build still traces all benchmarks. The default build compiles out this observer. No timing code changes the due time or initiates a sleep.

Run `python host/engine/tests/send_timing_report.py <host-trace.csv>`. The [reader](../host/engine/tests/send_timing_report.py) needs no phone or host clock synchronization. It keeps bounded state per frame, verifies publication order, counts, fallback size, check offsets, target arithmetic, timestamp order, packet and parity totals and failed sends. A missing optional fallback marker cannot be identified from missing records alone. Treat nonzero trace loss as partial even if all observed envelopes validate. Analyze rejected and incomplete observations separately. An absent gate yields unavailable, never zero delay.

* Planned wait is the positive part of due minus check. Existing lateness is the opposite positive part. Neither measures sleep accuracy.
* Compare stage 8 to the later of due and check. Keep positive residual and early request separately. Positive residual includes any timer overshoot, preemption, first submission bookkeeping and tracing overhead before stage 8. There is no after-wake timestamp. A positive residual alone cannot diagnose the timer.
* Stage 10 is the existing duration sample including the request marker and fallback work. Retain saturated values as partial. Stage 6 is after the send loop. Additional logging can affect the next batch and this final marker. Never sum overlapping ranges as end-to-end delay.

## Cost and validation limits

The [host spool](../host/engine/native/src/performance_spool.h) has a 32,768-event producer buffer and a six-million-event disk limit. Existing 79 Fold traces provide a sizing estimate. Count all original event rows over the elapsed time between first and last stage 5. Adding twice the count of stage 5 estimates the one-check-per-frame case. Adding twice the count of stage 8 estimates checking every batch. Missing rows and finite-window edges make these approximations. The numbers are medians of per-session calculations.

| Archive, stream FPS | Trials | Existing rows/s | Extra rows | Approximate minutes to ceiling if every batch checked |
|---|---:|---:|---:|---:|
| M4.10, 60 | 43 | 980 | 11.94–22.50% | 83.2 |
| M4.9 / M4.9E, 60 | 7 / 7 | 993 / 993 | 11.96–22.34% / 11.96–22.33% | 82.3 / 82.3 |
| M4.9 / M4.9E, 90 | 6 / 6 | 1,330 / 1,329 | 13.34–13.37% | 66.3 / 66.4 |
| M4.9 / M4.9E, 120 | 5 / 5 | 1,701 / 1,700 | 13.35% | 51.9 / 51.9 |

Even the base 120 FPS event rate can exceed the ceiling over an hour. Keep diagnostic sessions short, report incomplete coverage and compare the observer on and off. Do not use extrapolated row counts as CPU or latency estimates. Reassess spool design before long or high-bitrate measurements.

Isolated UCRT64 C++23 syntax checks of the actual sender passed with the flag absent and enabled. The native C++20 trace buffer test passed. The Python engine suite checks missing and duplicate markers, mixed groups, fallback, early returns, wrong arithmetic, saturated or failed observations where supported, and client stage isolation. An archived trace correctly returned unavailable. The complete host was not linked or launched. Required follow-up includes live event order, precision, producer loss, wall time, CPU, memory, disk, queue pressure, interleaved stream handling and on/off comparisons on real Wi-Fi and Ethernet. Do not enable this for normal play.
