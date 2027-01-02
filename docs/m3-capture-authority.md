# M3 · Which clock controls host selection?

**Keep M2 as the ordinary gameplay fallback.** The earlier M3.1 comparison changed two things together. It changed when Windows picked up a pending picture and bypassed a second early-picture rejection at the encoder for scheduled pickups. The archives cannot tell us exactly how much each change contributed. One proposed shortcut, substituting the WGC timestamp for the encoder gate's clock, fails the offline check.

## What actually runs

1. The pinned session negotiation resolves the host override and capture request in nvhttp.cpp. RTSP passes the decision to display_base.cpp. The experimental scheduler requires a window and a positive encoder rate. Its period uses the slower of the adjusted stream rate and encoder cap.
2. The WGC callback replaces the pending frame under the frame lock. It records sequence and arrival **after** acquiring the lock. Consumption is measured under that lock before texture access. The callback-to-pickup metric excludes earlier game, compositor, callback scheduling and lock delays.
3. M2 times the next poll from the frame timestamp and falls back to a blocking snapshot. The [scheduler](../host/engine/native/src/capture_schedule.h) initially follows that path. Its learning window and hysteresis distinguish arrival from surplus. The smoothing branch uses consecutive observations. A timeout resets learning.
4. In the async encoder path in [video.cpp](../host/engine/native/src/video.cpp), a nonzero sample schedule bypasses rejection below the expected timestamp minus a quarter period. The encoder still reanchors outside its tolerance. Stage 23 gives only the rejected sequence and event time. Accepted frames carry detailed pickup evidence. A sequence skip can include lost metadata or a rejected pickup. Stage 19 counts pending replacements since the previous consumption and cannot recover every original callback.

## Time units

The [Windows helper](../host/engine/native/src/platform/windows/misc.cpp) computes a duration labelled nanoseconds by multiplying a counter difference by its frequency and dividing by 1,000,000,000. For QPC ticks the conversion must instead multiply the difference by 1,000,000,000 and divide by frequency. At an illustrative 10 MHz, 100,000 ticks is 10 ms. The legacy expression gives 1,000 ns. This example does not measure the frequency of an archived session.

There is a second issue. WGC SystemRelativeTime counts 100 ns units. The WGC snapshot paths pass those units alongside a raw QPC counter. Even a corrected QPC-only helper cannot subtract the two directly when frequencies differ. The separate stage 18 measurement in [display_wgc.cpp](../host/engine/native/src/platform/windows/display_wgc.cpp) does scale the readings to compatible units. That timestamp followed the recorded arrival on 199,981 of 201,574 complete accepted samples. It is unsuitable as a causal readiness clock. A direct timestamp correction would alter actual scheduling, including the inherited path, and needs a controlled test.

## Archive check

[All 43 sessions](m3-capture-authority.csv) include startup and shutdown. The screen retained 439 incomplete frame records, 1,530 sequence or frame discontinuities, 58,193 recorded replacements and 1,429 stage 23 rejects. Counts overlap and must not be summed as frame loss. Two sessions have known host telemetry loss. The previous bitstream was still pending at pickup on 461 of 199,846 comparable pairs. This measures overlap, not GPU occupancy.

The table holds the new build, fixed Adaptive 1.1 and 60 FPS stream constant. It excludes the two host-loss trials only from these medians. It summarizes **full-session** medians by run, unlike the previous core-window cadence scores. Single-run Wi-Fi cells provide no replication.

|Game cap|Path|Capture|Runs|Arrival to pickup P50, ms|Pickup to dequeue P95, ms|Actual rejects|Gate disagreements, %|
|---:|---|---|---:|---:|---:|---:|---:|
|60|Wired|M2|3|10.441|0.261|47|4.35|
|60|Wired|M3.1|2|4.910|0.389|13.5|15.59|
|60|Wi-Fi|M2|2|11.744|0.219|76.5|4.66|
|60|Wi-Fi|M3.1|2|1.083|0.370|8|7.64|
|120|Wired|M2|2|5.653|0.529|49.5|16.85|
|120|Wired|M3.1|3|1.030|0.490|10|21.36|
|120|Wi-Fi|M2|2|6.087|0.537|91.5|16.93|
|120|Wi-Fi|M3.1|1|0.816|0.461|14|22.52|

Gate disagreement is the fraction of accepted identities where two simulated encoder guards disagree using stage 18 versus pickup time. The [screen](../host/engine/tests/capture_authority.py) uses the requested period, resets on missing observations and reanchors after a simulated late acceptance. It cannot reinstate rejected frames or model feedback from different choices. Even dequeue versus pickup disagrees by 0.32–1.07% across these medians, exceeding the predeclared 0.1% tolerance. These are sensitivity tests. They cannot predict recovered FPS, earlier physical presentation or an optimal production policy.

As a separate check, the **absolute difference in simulated acceptance rates**, which can cancel opposite decisions, exceeded 0.1 percentage points on 41/41 zero-host-loss sessions for source versus pickup and 35/41 for dequeue versus pickup. Median absolute differences were 16.12 and 0.32 percentage points respectively. The observation that clocks disagree is robust to the choice of test. The relative value of the policies is still open.

## Decision

First account for the actual frame timestamp entering the encoder, expected time, tolerance, schedule and outcome on **all** decisions. Verify exact branch reconstruction before simulating a bypass change. Independently replay producer arrivals through the unchanged C++ scheduler under sparse, variable, fractional and stalled supply. Compare scheduling and rejection independently. Preserve translated WGC time as metadata and keep delivery and presentation checks separate. Require uncapped interactive and pressured runs, independent controls and resource measurements before deployment.

Reproduce with `python host/engine/tests/capture_authority.py <M4.10-archive> <output.csv>`. The script checks the published FPS and host-loss count. Fractional strings are parsed as rational values. Four focused tests cover unit scaling, signed timestamps, encoder boundaries, skipped identities and schedule bypass.
