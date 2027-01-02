# Fold 5 · Uncapped Cyberpunk control matrix

**2 January 2027 · 16 of 16 complete.** Removing the game limiter did not get this session to 120 encoded FPS. Game throughput averaged 203.35 FPS in the eight high-rate runs. In the measured core Windows capture retrieved 117.43 pictures per second and the encoder produced 114.55 bitstreams per second. Prioritise a capture and early-rejection experiment with verified foreground focus. Keep M2 and Adaptive fixed 1.1 as the reference.

[All trials](fold5-uncapped.csv) · [All 15 long intervals, including scene edges](fold5-uncapped-gaps.csv) · [Earlier capped supply evidence](m3-wgc-supply.md) · [Replay](../host/engine/tests/uncapped_matrix.py)

## What ran

* Windows host, RTX 5090, Galaxy Z Fold 5, Cyberpunk 2077 2.51 built-in benchmark. Host and ARM64 client from `4e2fa90`. The installed native engine ran under a local helper compiled from the desktop application's LocalHostBackend after Windows denied window activation. This exercises the normal managed engine and paired controller without the Start host button. The measured APK was the release build. The earlier test-only artifact was rejected by Android and never used.
* Adaptive, fixed 1.1 display periods, ULL on, M2 legacy selection, fullscreen SurfaceView. 2560 × 1440 HEVC SDR, 50 Mbps configured, negotiated encoder target 38,988 kbps, 20% FEC. Full-scene encoded video estimates ranged from 33.11 to 35.94 Mbps. Both displays verified at 120 Hz. WGC reported the requested two-buffer configuration's minimum update interval of 83,333 ticks at 60 and 41,666 at 120, in 100 ns units. Readback alone does not measure effective capture frequency.
* Game at native 2560 × 1440 borderless, no dynamic resolution, upscaling, ray tracing, path tracing, frame generation or VSync. Both profiles have the game's **Custom** label. Ultra here denotes the saved raster profile with Ultra volumetric fog, clouds and screen-space reflections, High crowds, textures, shadows and level of detail. The lighter variant changes fog, clouds, reflections and crowds to Medium. The game's summary omits these four settings, so preserve the input profiles and separate them by run name. Do not group them by the summary profile hash alone.
* Both input files had MaximumFPS_OnOff false. All 16 game summaries and aligned sidecars returned fpsClamp −1. The comparison tool previously accepted zero alone. [Analysis correction](benchmark-receive-trace.md#separate-gameplay-workloads-before-comparing-variants) at `d6692f6` accepts −1 only on a matched summary. A frozen capped control still failed the strict screen. No runtime change between trials.
* Eight Wi-Fi runs first, then eight direct 1 Gbps Ethernet runs. ADB stayed on the wire throughout. Wi-Fi remained connected on the PC and phone. The Fold's Ethernet tether supplied the direct link. The video destination changed through the paired host address. Both endpoints used Wi-Fi for the wireless stream. This is a dual-active comparison. Background and control traffic were not isolated. Android's general network hint sometimes disagreed with the launch socket on the wired path.
* The video socket observer attributed every recorded read and byte to a single interface matching the launch transport, with no truncation or changes. Wi-Fi carried 3,145,826,816 recorded video socket bytes and Ethernet 3,155,419,520. Adapter counter deltas independently confirmed the traffic direction. The observer does not establish audio or control routing. No Android thermal status above zero was sampled. Battery temperature reached 25.8 °C. These are sampled readings, not a sustained thermal test.
* Each block covered four cells and reversed their order for the second pass. Wi-Fi started lighter 120, Ultra 60, Ultra 120, lighter 60. Ethernet started lighter 60, Ultra 120, Ultra 60, lighter 120. The first Wi-Fi run was the setup pilot with identical measurement settings. Its stalls are retained. Each of the 16 results covered the entire estimated game scene, the host returned idle and the process exited. Game settings were restored between runs and verified against the original backup.

## Results

Arithmetic means of the two trials per cell. Gaps are summed. Game and fresh FPS span the scene. WGC, encoded rate, cadence, jitter and gaps use the core from 1 s inclusive to 63 s exclusive. Fresh FPS counts presentations with matched handoffs, a proxy for distinct video updates. It cannot prove unique game content.

|Link|Profile|Stream|Game FPS|WGC Hz|Encoded FPS|Fresh FPS|On cadence|Jitter ms|≥50 ms|
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
|Wi-Fi|Lighter|60|220.93|93.22|59.28|59.13|95.70%|2.15|1|
|Wi-Fi|Ultra|60|195.37|92.56|59.07|58.93|94.74%|2.43|0|
|Ethernet|Lighter|60|223.06|93.19|59.41|59.24|97.86%|1.63|1|
|Ethernet|Ultra|60|195.31|92.38|59.00|58.86|96.98%|2.18|1|
|Wi-Fi|Lighter|120|215.81|117.18|114.27|112.83|94.43%|2.58|4|
|Wi-Fi|Ultra|120|188.04|117.45|114.42|113.31|94.53%|1.97|0|
|Ethernet|Lighter|120|219.87|117.73|114.83|114.43|95.50%|1.75|0|
|Ethernet|Ultra|120|189.70|117.38|114.68|114.32|95.41%|1.81|0|

Cadence counts compositor intervals that round to two refreshes at 60 FPS or one at 120. Jitter is the population standard deviation of compositor intervals. A slow source can score well on many individual intervals. Keep absolute rate and incident counts alongside cadence.

Full-scene latency in ms. Each entry averages four trial statistics across the two graphics profiles. Percentiles are computed within trials. The first three timings are phone-local. The final two columns require clock alignment. None measure input-to-photon response.

|Link|Stream|First packet → present P50|P95|Surface submit → present P50|Capture callback → present P50|Clock half-bound P95|
|---|---:|---:|---:|---:|---:|---:|
|Wi-Fi|60|23.39|28.35|15.68|38.91|3.68|
|Ethernet|60|21.33|26.20|16.10|34.03|1.04|
|Wi-Fi|120|21.01|26.05|16.50|31.42|3.76|
|Ethernet|120|19.03|23.54|15.08|26.39|1.00|

Ethernet's first-packet P95 was 2.16 ms lower at 60 and 2.51 ms lower at 120. At 120 the fresh-rate difference was 1.31 FPS. At 60 the two link means were within 0.02 FPS. Block order, scene variation and two repeats per cell limit attribution.

## Where updates went

**Host supply.** In the 120 FPS core spans there were 58,237 capture sequence increments and 56,808 encoded ID increments. The 1,429 difference is accompanied by 1,379 early-rejection events and 55 pending replacements. The counts do not reconcile exactly, with a residual of −5. Keep per-run residuals. Missing trace events and repeated output without a new capture complicate attribution. Roughly 47% of the target deficit was present by acquisition, using the mean of the endpoint estimates. The rest appeared between retrieval and bitstream output. A rejected capture is not automatically a recoverable presentation. Lower-rate streaming intentionally consumes a subset of retrievals.

**Earlier controls.** The ten earlier capped 120 FPS runs averaged 115.34 WGC and 115.33 encoded with just one early rejection. Today's M2 runs used a different build, source regime, observer and focus conditions. This is evidence against a game cap being a sufficient explanation. It does not estimate the causal effect of removing it or isolate encoder capacity.

**Delivery.** Seven core gaps ≥50 ms occurred across the 16 runs, five wireless and two wired. Eight more were outside the core. Three Wi-Fi gaps clustered at 40.33–40.62 s in the first lighter 120 trial. Matching adjacent host send-loop ends were 9.08, 8.32 and 7.97 ms apart. Kernel receipts were 111.77, 153.02 and 70.66 ms apart. No originals were missing in the inspected windows. Only this cluster met the [earlier delivery screen](fold5-offline-replay.md#same-frame-delivery-check). The cases share one session and cannot identify a radio, driver or router cause.

The two wired gaps had host send spacing of 49.63 and 101.99 ms. Their game frame logs include 72.91 and 104.73 ms frames within half a second. The game clock is approximated by accumulating rounded game intervals from the estimated scene start. Proximity does not prove an exact frame match. One further Wi-Fi gap already showed 51.31 ms at host send, and another grew from 29.04 ms at send to 57.92 ms at kernel receipt.

## Limits and next experiment

All 1,278 sampled WGC windows reported background focus. Windows denied activation, including the pilot retry. No scored foreground sample is available. Run the next paired control with verified foreground and unchanged settings before making a gameplay claim. The fixed 120 Hz virtual display, capture and presentation paths constrain sampling even when game throughput exceeds 200 FPS. GPU saturation and input response were not measured. These built-in runs do not close the B1–B4 acceptance gate or add rows to the historical capped M4.10 matrix.

Presentation coverage was 99.889–99.986% with no recorded compositor polling holes. Two wired lighter 60 runs triggered the existing coverage warning. Ten host and 159 Android trace events were omitted in total. The separate frame and packet loss counters reported zero across these scenes. Keep the WGC source timestamp warning and prefer local clocks for small differences.

Next compare M2 and M3.1 with rejection isolated from pickup. Fix foreground, host and client rates, pacing and transport within pairs. Require an improvement in useful presented frames without worse compressed bursts, latency tails or stutter. Reproduce the wireless cluster independently. No buffering, phase control, rejection bypass or quality policy was promoted.

## Reproduction

The private checkpoint retains 16 folders named as in the CSV, original scene summaries, game frame intervals, host and client timing traces, packet receipts, compositor snapshots, logs, build artifacts and graphics inputs. Do not publish those folders. From the repository root run the following against a private copy.

```powershell
python host/engine/tests/uncapped_matrix.py $archive $output
python -m unittest discover -s host/engine/tests
```

The offline script replays raw measurements and checks linked configuration, display, ingress and cleanup. The operator separately verified input graphics files, host adapter deltas, temperatures and restoration. The two custom profiles share the game's reported graphics hash. Preserve the run manifest for those settings. The gap CSV retains both edge and core events. Empty timing fields mean unavailable. The main CSV carries per-run percentile warnings and timing residuals.
