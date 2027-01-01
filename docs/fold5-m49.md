# M4.9 · Fold 5 pacing closeout

**Keep Adaptive fixed 1.1 as the gameplay default.** C stays benchmark-only. Balanced now sustains fractional stream rates. M4 closes with a usable reference and documented limitations. M5 can start clock measurement separately from steering.

## Changes

* [BalancedFramePacer](../client/android_engine/app/src/main/java/com/limelight/binding/video/BalancedFramePacer.java) carries the next due time across successful releases and chooses the nearest refresh. The previous 80% interval gate required 8.89 ms for 90 FPS, longer than a 120 Hz refresh. The new gate permits a repeating rotation of 1, 1, 2 slots. Empty callbacks consume no frame. A missed release reanchors without accumulating catch-up work. The existing output queue, ULL release choice and decoder are unchanged.
* [AdaptiveFramePacer](../client/android_engine/app/src/main/java/com/limelight/binding/video/AdaptiveFramePacer.java) separates phase recovery from C’s jitter history at matching stream and display periods (within 0.2%). A readiness gap over 1.75 periods still reanchors phase and receives zero extra allowance. History survives an isolated miss but expires at three periods since the last valid sample. The estimator still needs one stream second’s worth of valid intervals, uses half the P90 positive excess and caps the allowance at ¼ refresh. Display resets and other ratios retain their previous behavior. [Offline replay](../host/engine/tests/cadence_replay.py) models the same rule.
* No changes to the default, capture scheduling, codec settings, transport, pairing or clock steering.

## Method

18 scored fullscreen Cyberpunk 2077 scenes on the Galaxy Z Fold 5 only. Same [M4.8](fold5-m48.md) setup at 2560 × 1440 HEVC SDR, 50 Mbps configured, ULL on, host virtual display and phone both 120 Hz, game capped at 120 FPS with frame generation off. The 60, 90 and 120 FPS values below are stream requests. An initial 1080p pilot was excluded for resolution mismatch.

Fixed 1.1 and C ran twice at each rate in opposite orders. After delivery interruptions affected both 60 FPS policies, a third pair was added and all three pairs retained. Balanced ran twice at 90 FPS and once each at 60 and 120 FPS as regression checks. [Trial rows](fold5-m49.csv) are in execution order (F = 1.1, Z = C, B = Balanced). [Incident timeline](fold5-m49-incidents.csv) includes the scene transition.

Values are means of per-run statistics except summed gap counts. Fresh FPS counts distinct presented frames. Cadence counts exact two-slot intervals at 60 and one-slot intervals at 120. At 90 it counts sliding triples containing two single slots and one double in any rotation. Jitter is the standard deviation of presentation intervals. Even ideal 90-on-120 timing has about 3.93 ms jitter. Use the ordered cadence score to assess that ratio. Capture starts at Windows capture callback arrival. Output starts at decoder output and surface starts at submission. Each ends at observed presentation. Only capture crosses clocks. None measures input-to-photon latency.

### 60 FPS

|Mbps|Policy|Encode FPS|Fresh FPS|Cadence %|Jitter ms|Capture P50/P95 ms|Output P50/P95 ms|Surface P50/P95 ms|Gaps ≥50 / ≥100 ms|
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
|50|Balanced|59.91|59.86|99.87|0.30|49.90/59.16|31.50/38.51|16.00/16.21|0 / 0|
|50|Fixed 1.1|59.88|59.67|95.61|2.94|35.28/45.30|16.11/21.29|16.10/21.27|11 / 1|
|50|C|59.89|59.76|98.33|2.42|35.12/44.05|17.19/22.67|17.15/22.62|6 / 1|

### 90 FPS

|Mbps|Policy|Encode FPS|Fresh FPS|Cadence %|Jitter ms|Capture P50/P95 ms|Output P50/P95 ms|Surface P50/P95 ms|Gaps ≥50 / ≥100 ms|
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
|50|Balanced|89.62|89.11|97.65|4.15|44.14/51.00|27.74/33.71|15.99/16.18|3 / 0|
|50|Fixed 1.1|89.71|89.61|72.16|4.07|29.88/37.09|13.92/17.61|13.90/17.59|2 / 0|
|50|C|89.61|89.23|85.68|4.09|33.20/40.50|17.22/23.03|17.19/23.01|2 / 0|

### 120 FPS

|Mbps|Policy|Encode FPS|Fresh FPS|Cadence %|Jitter ms|Capture P50/P95 ms|Output P50/P95 ms|Surface P50/P95 ms|Gaps ≥50 / ≥100 ms|
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
|50|Balanced|114.88|114.35|95.60|1.96|33.91/39.99|22.68/28.63|15.97/16.16|0 / 0|
|50|Fixed 1.1|115.11|114.14|95.47|2.12|28.16/33.04|16.87/21.59|16.85/21.57|1 / 0|
|50|C|114.80|113.75|95.07|2.04|27.86/32.79|16.65/21.34|16.62/21.30|0 / 0|

## Default decision and limits

**60 FPS.** C improved cadence in all three pairs. The mean gain was 2.72 percentage points at the cost of 1.08 ms median output-to-display time. C missed the 99.5% cadence and 0.6 ms jitter goals. Balanced reached both but spent 31.50 ms after decode. Both Adaptive policies had delivery interruptions, so the gap counts alone cannot establish scheduler superiority.

**90 FPS.** Balanced averaged 89.64 decoded and 89.24 submitted FPS. Fresh FPS rose from about 60 in M4.8 to 89.11. Correct cadence reached 97.98% and 97.32%, narrowly below the 98% goal. The individual intervals were legal 99.75% of the time, which overstates how consistently they followed the 1, 1, 2 pattern. C beat fixed cadence by 13.52 points, but the 3.30 ms median phone-side penalty exceeds the 1 ms replacement budget. Its output P95 also rose by 5.42 ms.

**120 FPS.** C saw 317 and 326 readiness gaps over 1.75 periods. Positive allowance was active on 80.5% and 65.0% of decisions versus 8.0% and 4.4% at 50 Mbps in M4.8. This is an activity measure, not a count of resets or extra frames queued. The estimator now survives isolated misses, but C still trailed fixed by 0.40 cadence points and 0.39 fresh FPS on average. C also received slightly fewer encoded frames. Neither policy had a consistent latency advantage. The host averaged 114.94 encoded FPS across five runs. Of 1,647 consecutive source-matched handoff gaps over 1.5 periods, 1,630 were already long at capture callback arrival. This cannot distinguish game presentation, composition or Windows capture scheduling. The 99% cadence target with full source supply remains untested here.

## Delivery and measurement checks

* Of 25 gaps ≥50 ms, 11 occurred at or after 64 s near the scene transition. Both freezes ≥100 ms were visible upstream. In VZ60-50a at 36.34 s the 216.64 ms presentation gap followed a 212.08 ms receive completion gap. Frame 3137 spanned 190.70 ms at kernel arrival with a 98.96 ms inter-packet gap. In VF60-50c at 19.28 s the 108.30 ms presentation gap coincided with 109.36 ms between encode events. Neither proves a pacing failure. The two mid-scene Balanced 90 FPS gaps in pass b also had receive completion gaps above 60 ms.
* Two missing packets, zero missing network frames and no packet trace omissions. Measured payload averaged 35.95, 35.04 and 33.58 Mbps respectively. Game averages ranged from 118.67 to 119.11 FPS. Sampled thermal status remained zero.
* Presentation coverage was 99.86–99.99%. Android trace loss was 2–29 events and host loss 0–2 per run. Clock half-bound P95 was 3.40–4.05 ms. Avoid ranking small differences across clocks. Prefer the phone-only output and surface paths for the default decision.
* This is a targeted test on one phone, game, bitrate and display mode. The Balanced 60 and 120 FPS checks are single runs. Other physical refresh rates and switching during gameplay were not tested. The Android video tests exercise integer and fractional schedules, pauses, refresh changes and history expiry. Replay is a model of the scheduling rule, not independent hardware evidence.

M5 should start with clock observability on a 60 FPS stream with a 120 Hz host and phone, leaving steering disabled. Use Balanced and 1.1 as separate references. Keep source-limited 120 FPS and fractional 90 FPS as controls.
