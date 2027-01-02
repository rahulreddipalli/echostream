# M6.1–2 · Fold 5 delivery and observer checks

**2 January 2027 · Keep M3.1 with Adaptive fixed 1.1 as the experimental reference.** This study compares measurement and delivery, with capture and presentation held constant. It cannot rank Adaptive against Balanced, C or Auto. Keep standard capture as the gameplay default. No new hold, buffer, bitrate, FEC or pacing policy has earned deployment. [Decision register](performance-decisions.md)

[16-run matrix](fold5-m612.csv) · [Core holds of at least three slots](fold5-m612-holds.csv) · [Full-scene gaps ≥50 ms](fold5-m612-gaps.csv) · [Three wired repeats](fold5-m612-repeat.csv) · [Repeat holds](fold5-m612-repeat-holds.csv) · [128 controlled probes](fold5-m612-probes.csv)

## What changed between links

Medians of eight run-level measurements per link except sums and extremes as labelled. Every run used the same requested settings, confirmed a single ingress path and automatic game closure, and observed background focus. Alternate light and Ultra within each block. The full comparison uses a single Fold 5, day and router environment. The wired control uses a direct tether with Wi-Fi connected. Android's active network indication continued to say Wi-Fi. Socket evidence and byte counters confirmed actual Ethernet delivery.

| Measure | Ethernet | Wi-Fi |
|---|---:|---:|
| Core one-slot cadence | 97.63% | 96.61% |
| Core interval SD | 1.33 ms | 1.70 ms |
| Minimum rolling-second presentations across trials | 95 | 89 |
| Matched fresh FPS, full scene | 116.69 | 115.38 |
| Core holds ≥3 / ≥6 slots, summed | 40 / 3 | 92 / 5 |
| Core gaps ≥50 / ≥100 ms, summed | 0 / 0 | 3 / 1 |
| Worst core gap | 49.99 ms | 116.64 ms |
| First read to presentation P50 / P95 | 20.13 / 25.78 ms | 21.08 / 26.83 ms |
| Callback to presentation P50 / P95 | 26.10 / 31.46 ms | 29.65 / 36.34 ms |
| Clock half-bound P95 | 0.98 ms | 3.66 ms |
| Submission to presentation P95 | 22.41 ms | 22.35 ms |
| Encoded payload | 34.33 Mbps | 34.31 Mbps |
| Required packet span P99 | 1.34 ms | 5.61 ms |
| Latest required kernel stamp to completion P99 | 0.73 ms | 0.50 ms |

**Severe gaps cluster.** Run 02 alone had three core gaps. At 13.36 s the 116.64 ms display gap included a matched pair with 8.12 ms between send returns and 105.86 ms between latest required kernel receipts. The next two pairs had 7.01 / 61.07 and 9.68 / 72.38 ms respectively. All originals were accounted for in the incident checks. Six other ≥50 ms intervals occurred at the ending transition around 64.1 s. Retain all nine. Excluding 02 for sensitivity leaves zero core ≥50 ms gaps on either link, Wi-Fi cadence 96.60%, jitter 1.68 ms and P99 packet span 5.28 ms. No causal radio or freeze-rate claim.

**Upstream holds matter too.** Run 09 on Ethernet had two six-refresh holds just below 50 ms. Encoded spacing was already 43.85 and 50.41 ms. Each lacked a corresponding fresh capture callback. Cyberpunk also reported slow frames near this part of the scene. Keep them in the score and leave the exact origin unresolved.

**Longer delivery tails without recorded loss.** Of 58,231 Wi-Fi and 58,306 wired core IDs, strict receipt validation accepted 58,182 and 58,249 respectively before the timestamp inversion sensitivity filter. Zero recorded missing video packets or missing frames in the run reports. The half-period screen below found 1,326 Wi-Fi and 1,301 wired elongations, including 418 and 13 led by growth within a frame. Restricting to pairs without mapped reversals kept 1,326 and 1,161. At a full period of additional spacing the counts were **176 vs 43**, including 54 vs 0 led by growth within the frame. Excluding run 02 leaves 142 in seven Wi-Fi trials. Much of the exposure already existed by first receipt.

The trailing-reference screen separately found at least one period of excess on 680/54,905 Wi-Fi and 49/54,472 wired frames. Adding 1 ms of margin left 473 and 39. Longest streaks were 33 and 2. First crossings and display misses are distinct. Of 1,955 Wi-Fi and 1,423 Ethernet long presentation intervals, 472 and 275 spanned at least one half-period delivery event. Host callback or encode was already late in 751 and 668 first-crossing classifications. Avoid assigning all jitter to networking or masking it with an additional frame of permanent client wait.

## Instrument cost and limitations

* The eight timed sessions validated **74,467/74,467** host frame envelopes including warm-up. In their core, 58,296 timed frames had no second pacing check and no requested sleep. Every validated main core frame fit one request, without batch fallback. At this demand the inherited threshold offers no intra-frame spacing. Do not generalise this to larger frames or higher bitrates. The read-only Windows active and supported timestamp queries returned status 23 on Wi-Fi and 50 on Ethernet. No validated transmit time was available. The unknown interval includes Windows after submission, NIC, path, phone driver and receipt stamping.
* All 80 in-stream lock samples showed the EchoStream type-4 lock. All before and after samples were clear. No new scanner requests in the wireless windows. One in wired run 11 before the first in-stream lock sample. Logs are incomplete evidence about actual radio operation. USB power was reported, battery temperature ranged from 23.8 to 28.0 °C across start and end samples, maximum sampled thermal status was 0. No energy comparison. An attempt to read the phone's WLAN sysfs byte counter was denied in trial 01. Use PC interface counters, phone Ethernet counters and actual video ingress across all trials.
* Raw timestamp auditing recorded 1,118,812 Wi-Fi and 1,123,908 Ethernet adjacent pairs. No raw decrease or tie. Mapped decreases numbered 5 and 2,396, all inside the modeled uncertainty. The audits were partial with 24 and 36 invalid samples. Keep raw ordering. Main host event loss was zero. Android lost 138 and 129 trace events respectively. Minimum presentation matching coverage was 99.927% and 99.929%. Clock precision misses the measurement goal on Wi-Fi and some wired trials.
* For H on minus off, median paired changes on Wi-Fi / Ethernet were +0.20 / +0.08 points cadence, −0.03 / −0.02 ms jitter, +0.08 / −1.53 ms first-read P95. For R they were −0.06 / −0.39 points, −0.05 / +0.13 ms, −1.90 / +2.03 ms. Time blocks and outliers prevent assigning these differences to instrumentation. Keep both switches off for gameplay.
* The first five wired runs had P99 relative variation of 6.22–6.61 ms, then 2.07–2.41 ms in runs 10–12. R was already off in 09. An **additional** off/on/off check on Ultra with H off gave 2.32 / 2.25 / 2.17 ms and jitter 1.29 / 1.30 / 1.28 ms. The earlier shift did not follow the switch. Run 19 lost six host events with no missing capture identities. These checks cannot establish equivalence. Keep the repeats separate and retest across days.

## Run card

### Intervention decision

Keep the inherited sender until a matched on-device change improves tails without postponing the last needed packet. M6.3 should first compare the unmodified sender with a small, bounded split on large enough frames, at fixed bitrate and FEC. Measure actual timer cost, first and last useful arrival, spacing after service resumes and time back to fresh pictures. Include explicit no-change arms when delivery is clean or supply is already late. A split cannot cure an outage before the first packet. Separate receiver socket overflow from path loss before adding parity. Recheck demand at the 60 FPS anchor and other frame sizes, cold and warm devices and interactive sessions. No transport-name rule or per-device threshold.

**Demand falsifier.** Run `python host/engine/tests/link_conditions.py`. Four synthetic six-second seeds, 1,408-byte datagrams, inherited grouping. At 50 Mbps of video payload before parity, distinct within-frame due times occurred on 566/1,440 frames at 59.94 FPS, 564/1,440 at 60, 31/2,160 at 90 and 23/2,880 at 120. At 15 Mbps none occurred. At 100 Mbps all 60 FPS frames and 1,118 of 2,880 at 120 FPS had multiple targets. Multiple batches can still share one due time. This measures possible checks, not sleep accuracy. Select trials using measured packet demand. The 50 Mbps configured live stream encoded roughly 34 Mbps of video and cannot stand in for this 50 Mbps synthetic payload.

**Question.** At equal M3.1 supply and selected quality, which large spacing changes appear before sending, across delivery or after the last required packet? Does the existing sender actually wait within frames? A gap already present in the host timing weakens the delivery explanation. A normal last-packet interval followed by a delayed completion points back to the receiver. A measurement change that alters decisions, mode, quality or cleanup invalidates its comparison. No active pacing or recovery change is under test.

**Conditions.** Windows build 26300, RTX 5090 driver 621.47, Galaxy Z Fold 5 SM-F946B Android 16. Cyberpunk built-in scene, uncapped with VSync, frame generation and dynamic resolution off. Alternate lighter and Ultra raster profiles from [M3.2c](fold5-m32c.md). Fullscreen SurfaceView, 2560 × 1440 HEVC SDR, 120 FPS video, 120 Hz virtual and phone displays, ULL and vendor hint on, Adaptive fixed 1.1. Custom benchmark, source-aware capture D with no override. A foreground request is separate from observed focus. The selected 50,000 kbps budget yields a 38,988 kbps encoder target with 20% FEC and other allowances. Actual bitstream Mbps is reported per run. Keep both display modes and user quality fixed. This is a high-rate diagnostic, outside the 60 FPS promotion anchor.

**Controls.** Same instrumented build throughout. Host batch timing H and phone timestamp audit R are separate switches. All runs retain base traces, existing clock requests, ingress tracing and wired ADB. Wi-Fi R off, Ethernet R on, Ethernet R off, Wi-Fi R on, four trials per block. H follows off/on/on/off in odd blocks and the reverse in even blocks. This yields four contrasts per observer per link holding the other switch and profile constant. One observation per joint cell. Blocks are ordered, time and temperature can confound them. Avoid equivalence or release claims. The clock probes, dashboard, phone dumps, ADB and disk spooling remain potential perturbations even in H/R-off runs.

**Analysis.** Compare run-level percentiles, worst rolling seconds and tails. Core uses both endpoints in [1,63) seconds. Keep ≥50 and ≥100 ms counts and report rounded slot counts independently. Latencies cover the estimated scene and end at matched compositor presentation. Capture callback time is cross-clock. First packet means first app read. No physical scanout, player-input, audio-quality or unique-render claims. Record interface counters with the in-app video transport and the launch socket. Interface totals include traffic other than video and have different boundaries. RF occupancy and independent background flows are unknown.

### How to read the diagnostics

1. [Matrix audit](../host/engine/tests/delivery_matrix.py) checks trial order, exact profile input, capture decisions, route, quality, receiver and cleanup. The [batch reader](m6-send-timing.md) checks the entire host session. Blank timing fields mean disabled or unavailable. Core measurements use the range between first and last matched core IDs.
2. [Boundary analysis](../host/engine/tests/delivery_localize.py) finds the first local interval ≥1.5 video periods on identical adjacent encoded IDs from callback through decoder output. A missing earlier stage yields unknown. A long presentation can span several ID pairs, none, or an unmatched endpoint. The first crossing can recover. This association cannot establish the cause of a presentation miss. Per-stage peaks within an ID range can belong to different pairs.
3. The exploratory persistence check added after the first two blocks requires normal send-end spacing, at least half a period of extra last-receipt spacing and both late last receipt and late completion. Compare with a full-period threshold and with no mapped reversals. Break the extra spacing into first-receipt change and change in the required packet span. A larger span contribution is `spread_led`. Both include unsampled network-stack effects. Preserve negative changes.
4. `age` compares current send-end to last required receipt against the minimum relative delay over the prior second. Use ≥16 prior pairs spanning ≥500 ms, reset on missing IDs or gaps above 250 ms. Count a period of excess and repeat with 1 ms more margin for a modeled 1,000 ppm drift over a second. This cancels fixed offset. Timestamp error and long queues absorbed by the reference remain. See [research limits](performance-research.md).
5. Separate [timestamp evidence](m6-stamp-integrity.md) from packet loss. `critical_ms` runs from the latest kernel stamp needed for completion to the completion marker. Strict sequence, valid timestamp, original count and read-order checks exclude incomplete receiver records. Keep excluded counts visible. The evidence cannot time a physical radio transmission.

### Build and validation

The rig began at `3b18250` with the sender observer changes in `776da86`. Same privately retained Android APK (SHA-256 prefix `650a5d77ab715c5b`) throughout M6. Diagnostic host `4057c74e1f1b10e1`. The original normal engine `7650c2358b1c40e9` is the rollback target. Both ON and OFF builds linked. No change to the live decoder, capture algorithm, rate control, ports, pairing or user profile.

**Rollback verified.** After the [separate frozen comparison](fold5-m410-bridge.md), the streamed APK restore over Wi-Fi failed. A verified wired copy installed successfully. Both installed hashes matched the pre-test binaries. Confirmed game exit, original game settings, no forced min/max refresh, tether off and a fresh wireless library sync. The private `m612-2027-01-02` checkpoint verified 1,024 files by SHA-256. Raw data and binaries stay off Git.

The engine suite passed 265 tests, host 11, desktop Flutter 10, Android preference and stamp checks 15. Client Flutter passed 154 and skipped four. The existing two failures in `controller_navigation_test.dart` persisted at 412 × 900 and 900 × 700. Neither a driver-level transmission timestamp nor a second phone was tested. The inactive observer build and probe receiver are separate artifacts.

## Reproduction

Build the normal Windows target with `-DECHO_BENCHMARK_SEND_TIMING=ON` only for the lab. Use [D F](fold5-capture-factorial.md) and [the per-session marker](m6-send-timing.md). Use the Android benchmark extras `echo.benchmarkIngress=true` and `echo.benchmarkStampAudit` per block. Run the matching lab trial and retain private raw host, Android, game, route, window, settings, counter, lock, battery, thermal and scanner evidence. The committed CSVs omit device addresses, game settings and absolute timestamps. Full replay needs the private archive.

```powershell
python host/engine/tests/delivery_matrix.py $archive docs/fold5-m612.csv
python host/engine/tests/delivery_matrix.py $archive docs/fold5-m612-repeat.csv --followup
& host/engine/tests/tx_capabilities.ps1 -Name Ethernet,WiFi
python -m unittest discover -s host/engine/tests
```

### Independent controlled packet path

**Results.** Two seeds × eight scenarios × two schedules × two real paths gave 64 probes. All 32 schedule hashes matched across paths, 222,528 planned packets and 40 deliberate erasures per link. All 730 planned adjacent order inversions per link were observed, with no reversed raw receive stamps. In the initial sweep an additional 327 packets were missing on Ethernet and 328 on Wi-Fi, confined to drain cases. The first sweep had no overflow counter. Do not retroactively assign those losses.

| Four observations per link, median maximum relative delay | Virtual | Wired receipt | Wireless receipt |
|---|---:|---:|---:|
| Clean offered service | 0.08 ms | 1.61 ms | 27.86 ms |
| Service stop | 80.78 ms | 81.81 ms | 102.26 ms |
| Capacity step | 43.91 ms | 43.61 ms | 44.09 ms |
| Competing traffic | 35.64 ms | 35.71 ms | 36.68 ms |

Wireless delivery also varied in the clean probe. The worst Wi-Fi request timing error was 16.09 ms and the modeled stop produced a median 7.49 ms P99 request error. The PC could not reproduce that release burst precisely. These are sensitivity checks on the harness. They cannot rank live pacing policies.

**Second pass.** Added [socket overflow accounting](https://man7.org/linux/man-pages/man7/socket.7.html) and repeated clean, stop, step and competition with `--drain`, with and without `--large`, for 64 further trials. All hashes matched their original plans. The default probe socket reported 229,376 bytes. It recorded 422 additional missing packets on wired (403 / 12 / 7 in stop / step / competition) and 74 on wireless (3 / 46 / 25). On each individual repeat those counts equaled the last reported socket overflow count. Both clean controls were clear. The larger probe socket reported 2,097,152 bytes and no additional missing packets on either link. Timing, handset scheduling and run order could still differ. This is an observation about the standalone receiver. [Live video](../client/android_engine/app/src/main/jni/moonlight-core/moonlight-common-c/src/VideoStream.c) requests 2,048 packets of socket capacity with a platform fallback. Its actual effective buffer and overflow count remain to be instrumented separately. Do not increase gameplay buffering from this result. The temporary executable was removed.

[Schedule generator](../host/engine/tests/link_conditions.py), [host runner](../host/engine/tests/fold_link.py), [Android receiver](../host/engine/tests/fold_receipt.c). Use a separate test interval with no game running. Build the receiver with Android NDK 28.2 Clang targeting aarch64-linux-android29. Copy it to the unused path `/data/local/tmp/echostream-fold-receipt` on an authorized device, set mode 700 and remove it after testing. Set ANDROID_SERIAL to that device. Run separately on each private path.

```powershell
python host/engine/tests/fold_link.py "$archive/01-light-D-F-wifi" $output $localIPv4 $phoneIPv4 --adb $adb
```

Replay a 1.8 s M3.1 excerpt from 10 s into trial 01. Use measured supply gaps, original data and parity counts and dummy payloads. Each seed shares original packet ordinals and service epochs between grouped and small timed batches. The simulator serializes packets and applies seeded variation, one or nine erasures, reorder, an 85 ms service stop or 24 Mbps step, or virtual competition (80 Mbps for 120 ms in a shared 96 Mbps FIFO). The competing bytes stay virtual. Only the scheduled test packets go to the Fold. The receiver binds a single local IP, accepts only the bound host socket and never replies. It records raw receive and read clocks separately. These are actual UDP deliveries of modeled departures. They exclude media decoding, native repair and the gameplay Wi-Fi lock.

Check schedule hashes across links, requested versus observed gaps, timer error, and additional missing IDs separately from injected erasures. For each source batch compare the final packet against the minimum relative delay in the first 250 ms, before the scheduled service changes. Report the modeled, host-request and phone-kernel peak separately. Missing arrivals invalidate that batch. The model and measured source contain different timing error. Do not promote a schedule based on these probes.
