# Are benchmark clock requests preceding the wireless stalls?

**Decision · No replicated signal.** Keep passive timing available. Avoid attributing lossless interruptions to the clock sampler. The 79 Fold archives cannot exclude smaller effects or other instrumentation costs. No runtime changes.

## Measurement

* `EchoEmbeddedStream.connectionStarted` schedules the clock exchange one second after the previous task finishes. `NvHTTP.getEchoTraceClock` uses a pooled pinned HTTPS connection. OkHttp header start and response header end use Android monotonic time. These markers exclude connection setup and body parsing. Failed exchanges have no timestamp. All 79 sessions recorded failures over the whole connection (71 with one, eight with two). Within the measured scene, the longest span without a successful start, including boundary spans, was 1.341 seconds. Failure counts alone cannot locate these failures.
* `EchoPerformanceTrace` constructs network windows from successive clock replies. Those CSV intervals are **not** another set of requests. The 500 ms local dashboard and spool task has no comparable start marker here.
* Compare the last packet read in acquisition order for one frame, including parity, with the first of its direct successor. Require matching sender counts for both, ordered host records, valid mapped kernel stamps for every packet, ordered endpoints inside the scene and last-to-first batch request spacing within 1.5 video periods. Zero EXR1 omissions. Subtract **durations** across those boundaries, never absolute cross-device times. Flag excess ≥25 ms and group successive flags less than one second apart, retaining the first. This screens delivery directly, independently of visible stutter. Count agreement cannot prove payload identity. Host request timing includes neither confirmed NIC departure nor RF timing.
* Count clusters with a successful header start in the 50 ms leading up to and including the last good arrival. Compare to 1,999 independent within-session circular rotations of cluster times against recorded starts, preserving spacing. Report the one-sided rank with a plus-one correction. Recheck using socket read time. The predeclared screen required at least five clusters, twice expected exposure and rank ≤0.01 in **each** wireless cohort. Historical phase rotation is a diagnostic placebo. Time dependence and repeated trials on one device preclude a causal test.

## Results

|Cohort|Runs|Scene starts|Eligible kernel pairs|Clusters|Exposed / expected|Rank|Read exposed / clusters|
|---|---:|---:|---:|---:|---:|---:|---:|
|M4.9 Wi-Fi|18|1,143|96,090|14|1 / 0.70|0.514|1 / 12|
|M4.10 new Wi-Fi|13|826|48,730|4|0 / 0.19|1|0 / 4|
|M4.9E Ethernet|18|1,153|96,192|0|0 / 0|—|0 / 0|
|M4.10 new Ethernet|24|1,536|90,291|0|0 / 0|—|0 / 0|
|M4.10 legacy Wi-Fi|3|190|11,470|0|0 / 0|—|0 / 0|
|M4.10 legacy Ethernet|3|192|11,425|0|0 / 0|—|0 / 0|

One M4.9 wireless cluster had an exchange still open at the prior arrival. A slow response could share the same underlying disruption. No other cluster had one open. The M4.10 wireless group is below the minimum for replication even before estimating effect size. A negative association screen cannot certify negligible overhead.

Reproduce the [per-trial evidence](m6-probe-exposure.csv) with `python host/engine/tests/probe_exposure.py M410_ROOT M49_ROOT M49E_ROOT output.csv`. Legacy M4.10 controls have different receipt file hashes from their similarly named M4.9/E counterparts and stay separate. Source paths and absolute timestamps remain private. For hardware acceptance use randomized minimal versus full observation with equivalent independent presentation measurements, then isolate spool, dashboard, clock and per-packet costs only if needed.
