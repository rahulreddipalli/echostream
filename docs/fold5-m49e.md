# M4.9E · Direct Ethernet control on the Galaxy Z Fold 5

### What the comparison measures

The 18 wired Cyberpunk 2077 scenes follow the exact [M4.9 Wi-Fi run order](fold5-m49.csv) with the same run labels. The player was built from the Ethernet changes in 03e675d. Pacing, codec and host scheduling were unchanged. The [test method and definitions](fold5-m49.md) apply here. This is a pre-M5 control. No clock steering was enabled.

* Fullscreen SurfaceView, 2560 × 1440 HEVC SDR, 50 Mbps configured, ULL and Qualcomm low-latency hint on. Host and client displays at 120 Hz, 120 FPS game cap, frame generation off, M3.1 benchmark capture. All scenes include preroll, the full estimated game window, the transition and automatic exit. Each run checked display timing, capture monitor, game settings and stream profile.
* Direct 1 Gbps Ethernet tether, Wi-Fi off on the Fold. Verified the PC route through eth0 and increasing wired RX bytes repeatedly in each trial. ADB telemetry shared the wire. The earlier tests used USB debugging. No control traffic was subtracted from packet timing. Payload comes from aligned video bitstream bytes.
* This compares two sessions, not simultaneous or randomly interleaved networks. Host supply, thermals, power, ADB transport and starting display phase can vary. It measures this direct link against this prior wireless route, without isolating a single radio or driver. Balanced at 60 and 120 FPS has only one sample per link. Use the single trials as checks. The 60 FPS Adaptive policies have three passes each, all other combinations two.
* Values are means of per-run statistics in ms unless labelled otherwise. Gap counts are sums. Capture starts at Windows callback arrival and crosses clocks. Output, Surface, Kernel and Complete start at decoder output, surface submission, first packet kernel arrival and receive completion respectively. Each ends at matched compositor presentation. Clock uncertainty limits small capture comparisons. None measures physical scanout or input latency.
* The cadence score checks two refresh slots per interval at 60 FPS, ordered triples totalling four slots with a rotation of 1/1/2 at 90 FPS and one slot at 120 FPS. Jitter is interval standard deviation. At 90 FPS ideal jitter on a 120 Hz screen is already about 3.93 ms. The core window runs from second 1 to just before 63.

### Delivery cadence

For consecutive frame IDs with matched first host submission, first kernel receipt, receive completion and decoder output, calculate the interval between the same two frames at each stage. For each run, take P95 of absolute error from the requested stream period. Also compute P95 of the absolute difference between the completion interval and the host submission interval. This measures how much spacing changed through host output, transport and receive processing. It needs no absolute clock alignment and cannot isolate on-air time. Missing IDs are excluded from these pairs. The full-scene gap and fresh FPS metrics retain their effects.

|FPS|Link|Pairs|Send P95|Kernel P95|Complete P95|Complete P99|Output P95|Spacing change P95|Spacing change P99|
|---|---|---|---|---|---|---|---|---|---|
|60|wifi|26925|2.60|4.63|6.46|10.53|6.92|5.92|9.57|
|60|ethernet|26924|2.56|3.13|3.40|5.10|4.15|2.16|3.61|
|90|wifi|34532|3.26|4.55|5.46|8.05|6.21|4.02|6.47|
|90|ethernet|34485|3.31|3.62|3.73|5.64|4.60|1.40|2.80|
|120|wifi|36878|3.91|5.08|5.61|10.03|6.18|3.41|5.57|
|120|ethernet|36979|3.80|3.99|3.97|9.05|4.51|1.20|2.59|

### Presentation results

|FPS|Policy|Link|Runs|Encoded FPS|Fresh FPS|Cadence %|Jitter ms|Capture P50|Capture P95|Output P50|Output P95|Gaps â‰¥50 / â‰¥100|
|---|---|---|---|---|---|---|---|---|---|---|---|---|
|60|Balanced|wifi|1|59.91|59.86|99.87|0.30|49.90|59.16|31.50|38.51|0 / 0|
|60|Balanced|ethernet|1|59.89|59.86|99.90|1.10|48.65|57.38|34.84|38.63|1 / 0|
|60|Fixed 1.1|wifi|3|59.88|59.67|95.61|2.94|35.28|45.30|16.11|21.29|11 / 1|
|60|Fixed 1.1|ethernet|3|59.89|59.88|99.28|1.25|29.39|39.06|16.40|20.87|2 / 0|
|60|C|wifi|3|59.89|59.76|98.33|2.42|35.12|44.05|17.19|22.67|6 / 1|
|60|C|ethernet|3|59.90|59.89|99.12|1.43|29.18|38.39|16.13|20.53|3 / 0|
|90|Balanced|wifi|2|89.62|89.11|97.65|4.15|44.14|51.00|27.74|33.71|3 / 0|
|90|Balanced|ethernet|2|89.52|89.21|98.52|4.17|40.06|46.09|27.26|33.24|3 / 1|
|90|Fixed 1.1|wifi|2|89.71|89.61|72.16|4.07|29.88|37.09|13.92|17.61|2 / 0|
|90|Fixed 1.1|ethernet|2|89.62|89.52|78.22|4.04|25.69|32.87|13.14|17.34|2 / 0|
|90|C|wifi|2|89.61|89.23|85.68|4.09|33.20|40.50|17.22|23.03|2 / 0|
|90|C|ethernet|2|89.57|89.30|90.89|4.05|29.38|37.67|17.41|23.32|2 / 0|
|120|Balanced|wifi|1|114.88|114.35|95.60|1.96|33.91|39.99|22.68|28.63|0 / 0|
|120|Balanced|ethernet|1|115.18|114.89|96.16|1.91|30.27|35.72|21.62|27.78|1 / 0|
|120|Fixed 1.1|wifi|2|115.11|114.14|95.47|2.12|28.16|33.04|16.87|21.59|1 / 0|
|120|Fixed 1.1|ethernet|2|115.11|114.86|95.89|1.80|23.74|28.72|15.80|20.49|0 / 0|
|120|C|wifi|2|114.80|113.75|95.07|2.04|27.86|32.79|16.65|21.34|0 / 0|
|120|C|ethernet|2|115.43|114.73|95.83|1.90|22.96|28.16|14.49|20.18|1 / 0|

### Delivery and clock measurements

|FPS|Link|Payload Mbps|Packet span P95|Assembly P95|Codec P95|Clock RTT P50|Clock half-bound P95|
|---|---|---|---|---|---|---|---|
|60|wifi|35.95|7.03|6.98|3.73|7.60|3.78|
|60|ethernet|35.96|2.55|2.56|4.06|1.36|1.02|
|90|wifi|35.04|4.78|4.71|3.60|7.28|3.61|
|90|ethernet|35.03|1.52|1.57|3.92|1.29|0.95|
|120|wifi|33.58|3.94|3.86|3.42|7.21|3.55|
|120|ethernet|33.69|1.18|1.18|3.68|1.37|1.04|

### Phone-only timing

|FPS|Policy|Link|Kernel P50|Kernel P95|Complete P50|Complete P95|Surface P50|Surface P95|
|---|---|---|---|---|---|---|---|---|
|60|Balanced|wifi|39.04|45.81|35.15|42.41|16.00|16.21|
|60|Balanced|ethernet|40.88|44.49|38.89|42.51|15.98|16.18|
|60|Fixed 1.1|wifi|24.09|29.02|19.51|25.27|16.10|21.27|
|60|Fixed 1.1|ethernet|21.81|26.91|20.02|25.18|16.39|20.85|
|60|C|wifi|25.16|29.77|20.51|26.37|17.15|22.62|
|60|C|ethernet|21.56|26.70|19.77|24.74|16.08|20.49|
|90|Balanced|wifi|33.83|39.34|30.67|36.58|15.99|16.18|
|90|Balanced|ethernet|31.52|37.44|30.40|36.27|15.96|16.15|
|90|Fixed 1.1|wifi|19.89|24.37|17.32|20.81|13.90|17.59|
|90|Fixed 1.1|ethernet|18.26|21.85|17.06|20.66|13.12|17.32|
|90|C|wifi|22.90|28.90|20.21|26.31|17.19|23.01|
|90|C|ethernet|21.73|28.15|20.58|26.76|17.37|23.28|
|120|Balanced|wifi|27.87|33.82|25.94|31.50|15.97|16.16|
|120|Balanced|ethernet|26.39|31.52|25.51|30.69|15.98|16.16|
|120|Fixed 1.1|wifi|21.66|26.73|19.71|24.88|16.85|21.57|
|120|Fixed 1.1|ethernet|19.92|24.63|18.94|23.74|15.78|20.48|
|120|C|wifi|21.54|26.65|19.53|24.57|16.62|21.30|
|120|C|ethernet|19.01|24.09|17.92|23.26|14.45|20.14|

### Sign-off

**Accept the wired control for M5. Keep Adaptive 1.1 as the default.** The Wi-Fi trials remain the real-world reference. The direct link helped every matched run on assembly P95, complete-frame interval error P95 and estimated capture latency P50 and P95. The P95 change in spacing between host submission and receive completion was about 64–65% smaller at each rate. Host submission spacing itself was similar. The difference includes host networking, FEC and phone processing. It is not a measurement of radio delay alone.

* **60 FPS.** Fixed 1.1 improved from 95.61% to 99.28% cadence and from 35.28 to 29.39 ms capture P50. Its first socket read to display P50 fell from 23.91 to 21.51 ms while complete-to-display rose from 19.51 to 20.02 ms. These medians cannot be subtracted as if they describe one frame. The main gain was upstream of completion. Codec P95 was slightly higher on Ethernet at all three rates. Wired delivery did not make decoding faster.
* **Stability.** Core jitter at 60 FPS fell from 2.66 to 0.72 ms for 1.1 and 2.11 to 0.78 ms for C. Balanced reached 0.19 ms in the single wired core window but spent 34.84 ms after decode over the full scene versus 16.40 ms for fixed. The best individual historical 60 FPS Adaptive runs remain useful references. The wired 1.1 mean still missed the 99.5% and 0.6 ms goals. C did not consistently beat 1.1.
* **90 FPS.** Wired Balanced reached 98.52% ordered cadence, C 90.89% and fixed 78.22%. C added 4.27 ms after decode compared with fixed. Fractional scheduling remains an independent issue. A phone exposing native 90 Hz would provide a separate control.
* **120 FPS.** C averaged 22.96 ms estimated capture P50 and 14.49 ms decoder output P50. Fixed averaged 23.74 and 15.80 ms. The small difference across clocks is inconclusive. The host averaged 115.25 encoded FPS, and 1,529 of 1,561 long source-matched handoff intervals were already long at capture callback arrival. Ethernet cannot make the missing input frames appear.
* **Incidents.** The 1–63 s core window had 14 gaps ≥50 ms on Wi-Fi and one wired. Across full scenes the totals were 25 and 15, including 11 and 14 at or after 64 s. The single wired freeze occurred 4.09 s into VB90-50a. The following presentation was unmatched, so the incident CSV leaves that pair blank. A separate check of consecutive IDs 1833 and 1834 showed 133.09 ms between first host submissions and 134.76 ms between receive completions. The long gap was present upstream of the cable. No wired packet or frame losses were reported.
* **Confidence.** Wired presentation coverage ranged from 99.84% to 99.98%, with 0–57 Android and 0–13 host trace events lost per run, no packet trace omissions and sampled thermal status zero. Clock P95 half-bounds ranged from 0.88 to 1.13 ms, with ten runs over 1 ms. The prior Wi-Fi range was 3.40–4.05 ms. Report differences inside uncertainty cautiously. Clock RTT includes software processing and is not a pure link ping.
* **Next.** Start passive clock validation on both paths. Check stability under variable delay before trying phase corrections. Keep 60 FPS at 120 Hz as the main comparison and separate network jitter, host stalls and 90 FPS fractional timing. Repeat Wi-Fi controls with the same build and power conditions before changing pacing defaults.

### Evidence

[Wired trials](fold5-m49e.csv) · [Wi-Fi trials](fold5-m49.csv) · [Matched frame intervals](fold5-m49e-cadence.csv) · [Phone timing](fold5-m49e-paths.csv) · [Wired incidents](fold5-m49e-incidents.csv) · [Wi-Fi incidents](fold5-m49-incidents.csv)

In the interval CSV, sd is interval standard deviation, err95/99 measures absolute deviation from the nominal stream period, and change measures the absolute host-to-completion spacing difference for those percentiles. For change, sd uses the signed difference. Late counts use a positive threshold of 1.5 periods. Core fields use the 1–63 s window. All other timing fields use full scenes.
