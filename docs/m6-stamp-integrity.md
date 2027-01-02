# M6.2 · Distinguish kernel timestamp order from packet order

**2 January 2027 · Fold 5 offline replay.** A negative interval between mapped kernel timestamps does not by itself show packet reordering. The archived wireless trials contain two very different timestamp patterns, even within the same build label. Retain original order. Do not clamp, smooth, sort, or change a live scheduling decision using this finding.

## Archived observations

The [reader](../host/engine/tests/stamp_integrity.py) scans complete EXR1 files, including packets after frame completion. Skip zero-length completion markers. Compare only adjacent packet reads with consecutive sequence numbers modulo 65,536, nondecreasing read time and valid kernel stamps at or before each read. Never bridge an invalid packet. This is a comparison of adjacent observations, not a reconstructed set of unique network deliveries.

Across [79 trials](m6-stamp-integrity.csv) there were 22,567,452 packets, zero omitted records, 1,229 invalid stamps, no read-time reversals and two forward sequence discontinuities. There were no adjacent sequence repeats or backward sequence steps. Of 22,564,913 comparable pairs, 1,006,684 were tied and 989,093 went backwards in mapped kernel time. Just 55 reversals crossed a frame boundary. The largest was 24,715 ns.

| Archive and link | Comparable pairs | Reversals | At most 10 µs | Ties |
|---|---:|---:|---:|---:|
| M4.10 new Wi-Fi | 3,718,292 | 981,067 | 980,760 | 1,005,116 |
| M4.10 old Wi-Fi | 876,579 | 6 | 6 | 0 |
| M4.10 new Ethernet | 6,881,357 | 4,196 | 3,599 | 783 |
| M4.10 old Ethernet | 868,636 | 578 | 511 | 139 |
| M4.9 Wi-Fi | 5,102,930 | 42 | 38 | 0 |
| M4.9E Ethernet | 5,117,119 | 3,204 | 2,800 | 646 |

The pooled ≤10 µs fraction is 987,714/989,093 (99.86%). The predeclared 95% screen passes in aggregate but fails in four of the six groups. The result is dominated by 12 wireless sessions. In the same new-build group, CZ-2 had zero ties and zero reversals over 290,124 comparable pairs. M4.9 Wi-Fi had 15, 14 and 13 reversals across the 60, 90 and 120 FPS groups, respectively. Ethernet M4.9E had 1,364, 984 and 856. The archive cannot isolate a build, link, firmware or refresh-rate cause. All observations are from one phone.

## Why the measurement can reverse

The [Android receive path](../client/android_engine/app/src/main/jni/moonlight-core/moonlight-common-c/src/VideoStream.c) reads a realtime kernel stamp. It samples realtime between two local monotonic reads and subtracts the packet's wall-clock age from their midpoint. The bracket must be shorter than 50 µs and the measured age between zero inclusive and ten seconds exclusive. Two packets with the same unconverted timestamp can therefore receive slightly different estimates in either order. A short bracket alone cannot rule out a clock step during the packet's residence. EXR1 retains neither the original stamp nor the bracket, so this explanation is a hypothesis.

Preserve the strict exclusions from the [request-boundary check](m6-pacing-opportunity.md) and keep its sensitivity result separate. The scale of measured inversions is small compared with tens of milliseconds of interruption. It still matters for packet-scale gap and serialization analysis.

## Optional observer

The new benchmark intent extra `echo.benchmarkStampAudit` defaults to false. It is independent of the ingress-index option. It reuses existing timestamps without extra clock calls. Normal gameplay never enables the observer. No original receipt fields or mapped times change. An observer run incurs extra work before the recorded read end, so measure overhead with the option off and on before comparing read times.

The [native audit](../client/android_engine/app/src/main/jni/moonlight-core/moonlight-common-c/src/EchoStampAudit.h) uses constant space on the video receive thread, before decryption, sequence checks or FEC. The previous sample is local to the current benchmark session. Missing, truncated or invalid observations break continuity. A reversed wall clock, reversed monotonic anchor, ≥1 second gap or excessive offset change starts a new segment. For the last check use both half-bracket widths rounded upward plus elapsed time at an assumed 1,000 ppm relative rate. This is a sensitivity model, not a measured clock guarantee.

Only aggregate counts and duration maxima pass to [Android](../client/android_engine/app/src/main/java/com/echostream/client/EchoStampReport.java) after receiver join. No wall time, address or packet identifiers are exported by this observer. The session report and trace header distinguish missing evidence, no pairs, partial observations and observed pairs. Counts include raw ties, raw decreases, mapped decreases, ties mapped backwards, and mapped decreases larger than the modeled uncertainty. Maxima are bracket width and mapped reversal in nanoseconds. Invalid samples and resets remain visible. The pre-validation denominator can differ from the receipt file.

## Verification

Run `python host/engine/tests/stamp_integrity.py <M4.10> <M4.9> <M4.9E> output.csv` and `python -m unittest discover -s host/engine/tests`. The portable [native test](../client/android_engine/app/src/test/native/echo_stamp_test.c) sweeps 20,000 synthetic observations of one unchanged packet timestamp. Alternating sampling asymmetry caused over 9,000 mapped reversals without any raw reversal. The test also checks invalid ages, clock steps, long gaps, missing observations and arithmetic boundaries. Native objects compiled for four Android ABIs, and arm64 linked in isolated output. No device, traffic or gameplay test was run. Require a live paired check for timestamp availability, raw ties, session isolation, truncation, silent gaps, changing device conditions and observer cost before considering any timing change.
