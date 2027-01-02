# What actually runs in EchoStream

**Decision at 2 January 2027** — keep the shipped choices. Establish live parity and measure late delivery before another lead sweep or active phase control. The clearest completed intervention is the Balanced fractional fix. The strongest unresolved risk is missing a useful picture for many refreshes despite apparently successful transport.

## Evidence boundary

A fresh clone of [rahulreddipalli/echostream](https://github.com/rahulreddipalli/echostream/tree/39de9257b481760334c898d034a7ed7874cfbdff) returned `engine-performance` at `39de9257b481760334c898d034a7ed7874cfbdff` (02:02 UTC), 0 behind and 22 ahead of `main` (`d761a7b`). The initial workspace had no checkout or benchmark archive. The selected branch was clean including ignored files before testing. The historical checkpoint is still the newest available performance revision. `74234c5` changed pacing, `03e675d` added Ethernet support, `7a6b4d1` recorded wired controls, `291efdf` planned integration and the tip recorded interim results. The roadmap was still calling M4.10 planned.

The [interim report](fold5-m410.md) identifies a local integration build. Its binaries, patch, raw traces and the operator's working tree are unavailable here. “New” and “old” identify reported cohorts. Neither the exact changes nor their commit state elsewhere can be recovered from those labels. `git diff --name-only 7a6b4d1..39de925` returns only the roadmap and three M4.10 report files. Do not attribute the new trials to this checkout. Preserve that build and capture its diff, hashes and effective configuration before resuming on the rig.

In this audit **live** means reachable on the embedded gameplay path. It says nothing about field validation. **Lab** means benchmark or controlled override. **Observed** means reported or recomputed on the named workload. Policy extensions in the [roadmap](performance-roadmap.md) are proposals.

## Follow one session

Paths and line ranges below refer to the revision above. Host paths start at [native/src](../host/engine/native/src), Java paths at [java/com](../client/android_engine/app/src/main/java/com), C receive paths at [moonlight-common-c/src](../client/android_engine/app/src/main/jni/moonlight-core/moonlight-common-c/src).

### Launch and quality

1. [Flutter gameplay](../client/lib/main.dart) around 4677 waits for a platform view when supported. [EmbeddedPlayer](../client/lib/embedded_player.dart) sends game, host, profile and dimensions. [Stream Benchmark](../client/lib/stream_benchmark.dart) calls a separate method with rate, presentation, workload and view options. It can use preview, fullscreen or a Flutter texture. A common channel does not establish equivalent requests.
2. [EchoEmbeddedStream.java](../client/android_engine/app/src/main/java/com/echostream/client/EchoEmbeddedStream.java) 278–340 and 599–794 checks sizes and view registration, creates a Session, waits for the surface and resolves the target asynchronously via EchoHostBridge. Gameplay advertises live SurfaceView on API 34+ and otherwise uses texture. Benchmark SurfaceView can run below that gate. An invalid requested view can fail launch. No guaranteed automatic retry. A trace test option can even substitute 1080p60. Run clean intents for overhead tests.
3. `limelight/preferences/EchoGameProfile.editor` overlays only allowed keys from the saved title on global values. `EchoSettingsPages` includes pacing, codec, bitrate, metered bitrate and ULL among title performance keys. **Adaptive lead is advanced but absent from that title list.** Retired keys can remain stored without taking effect. The benchmark request lacks gameplay's profile. `PreferenceConfiguration` reads legacy preferences too. Factory pacing is latency, ULL false and the Adaptive lead string defaults to 11. Existing installs need migration tests.
4. Benchmark mode enables tracing, substitutes a benchmark app, sets Cyberpunk FPS to 60 before explicit overrides, can replace both bitrates, selects its own pacing (fallback latest), ULL and lead/variant, and enables native network counters. A missing fixed benchmark lead can choose device policy. It records a benchmark marker and uses separate warm-up and scene logic. The [benchmark guide](benchmark-overhaul.md) describes useful controls. “Auto” there cannot certify parity.
5. The embedded builder sets launch and video rates from prefs, dimensions from the request, bitrate from metering, packet size 1392, audio, colour preferences and virtual-display intent subject to resume. AVC remains offered, HEVC is capability/preference gated and AV1 Main8 can join for Auto or forced AV1. **This offer does not advertise HEVC Main10 or AV1 Main10 HDR.** `limelight/nvstream/NvConnection.java` 293 computes negotiated HDR from the 10-bit mask. A preference label or upstream HDR capability cannot certify HDR on this path. Verify negotiated format, decoded colour aspects, surface and display. Treat unsupported exact requests as such.
6. `nvhttp.cpp` parses benchmark workload, duration and display request, `process.cpp` owns the special benchmark app, `rtsp.cpp` transfers the session flag to the monitor config. `NvHTTP.java` 1047–1050 sends benchmark display Hz only with a nonempty benchmark workload. `process.cpp` 313–333 starts from launch FPS (fallback 60000 mHz), converts to millihertz and overrides it for a managed virtual benchmark display. The double-refresh option here applies only outside managed virtual display. Thus a 60 FPS game stream may request a different host grid from the 120 Hz benchmark even if both phones run at 120 Hz. Verify active mode. `rtsp.cpp` around 1057 and 1113–1136 can cap configured rate, account for FEC (factor 1 − FEC%/100 at ≤80%) and deduct audio allowance. Log the host target as well as video payload and wire load. A “50 Mbps” run showing ~36 Mbps encoded is plausible without any runtime ABR. Changing parity can change video quality even with the same slider.
7. `EchoEmbeddedStream.updateRefreshRateRequest` matches active dimensions, can prefer near-double for Adaptive, respects a phone override and sets window and Surface fixed-source requests. Display listener updates and cleanup exist. The OS chooses the result. Verify mode and observed cadence per epoch, including external displays and folds. A request for 120 Hz does not prove 120 distinct images or constant 8.33 ms periods.

### Source to socket

The [host import](../host/engine/native/SOURCE-NOTICES.md) is Apollo v0.4.6 `0cd32ab` derived from Sunshine. Managed launches, monitoring, benchmark traces and source policy are EchoStream work. The following paths coexist.

* `platform/windows/display_wgc.cpp` 216–338 retrieves a frame in the callback, replacing the pending picture under synchronization. When tracking window arrivals it records sequence, replacement and steady-clock arrival. Consumption attaches metadata and separately maps SystemRelativeTime. Callback arrival is a causal observation after upstream work. It can miss earlier production, and the grid timestamp has even followed arrival. Neither uniquely identifies a game Present.
* `platform/windows/display_base.cpp` 198–362, 740 and [capture_schedule.h](../host/engine/native/src/capture_schedule.h) gate the alternative on a window handle and benchmark flag unless `ECHOSTREAM_CAPTURE_SCHEDULE` overrides (nonempty `source` enables, other nonempty values disable). Normal window **M2** retains adjusted frame groups, zero-time polls then blocking restart (200 ms snapshot timeout). Desktop stays outside the experiment. No committed per-session M3.1 selector. The override affects the process, so isolate it.
* **M3.1 lab** uses the slower of the capture interval and encode-rate period T. Learning uses the group path. After ≥16T the ID span relative to elapsed time enters surplus above one excess period and leaves at ≤½. This counts overwritten callback pictures. Surplus retains the latest until due. Arrival allows ½T credit with ≥⅔T spacing. Its optional smoothing projects 24 consecutive arrivals, trims two per side, uses phase edges and spread hysteresis, dead band T/40, correction ≤T/10 and smoothing target ≤1.25T from pickup. Skips clear smoothing history. Invalid order, age or long gaps and timeouts reset learning. Inspect mode *before* observe when joining traces.
* This is already independent of a game cap. But averages can straddle two regimes, systematic skips defeat smoothing and a catch-up burst can look like surplus. The reset for age >3T is **not a stale-image veto**. The loop still forwards a successful snapshot. There is no GPU completion, encoder availability or receiver deadline in `observe`. Static, timeout, changing load and sustained saturation need separate labels.
* `video.h` defines an image event. In `video.cpp` the parallel path raises a shared image per consumer, pops with `max_frametime` and converts if present (1300, 2033–2067). Encoding can proceed without a new conversion, including IDR/timeout cases. In the parallel loop, the early timestamp rejection threshold is ¼ encode period. A window with a nonzero schedule tag bypasses that rejection (`video.cpp` 2041–2046), learning does not. The M2/M3.1 comparison therefore includes **both pickup and encoder admission**. Count frame-zero rejections by sequence and check the synchronous callback around 2298 separately. A mailbox replacement, encoder reuse and a duplicate scene are distinct. Check both sides of each handoff for age under pressure.
* Windows `display_vram.cpp` takes keyed synchronization and submits GPU conversion draws. `display_base.cpp` attempts process and DXGI thread priorities and calls SetMaximumFrameLatency(1) on the capture device. This does not set the game’s queue depth. CPU return does not bound GPU completion. `video.cpp` delegates to the device and AVCodec or native NVENC. `nvenc/nvenc_base.cpp` 214–252 requests ultra-low-latency tuning, P interval 1, optional async events and, where supported, approximately one frame's VBV plus configured increase. The native path calls `nvEncEncodePicture` then waits for the async event when available before `nvEncLockBitstream` (524–539). Enabling async does not remove this wait. This is inherited encoder policy, separate from Android ULL. Validate actual submit, GPU fences where available, completion, bitstream bytes and packet queue time separately for each vendor.
* `stream.cpp` 666–734 and 1485–1726 constructs data/parity blocks, rounds parity up with a minimum when enabled and can disable FEC on excessive block count. The sender batches up to min(64, floor(64 KiB/block size)), paces groups from nominal 80% of 1 Gbit/s, carries time across frames and falls back to individual sends. Windows `platform/windows/misc.cpp` 1427–1527 uses `UDP_SEND_MSG_SIZE` and `WSASendMsg` for segmentation. The frame/batch markers cover application submission. The fixed grouping has no measurement of this Wi-Fi route's available capacity. Inspect the fallback and queue tails before changing the rate.

### Socket to presentation

The [Android import](../client/android_engine/UPSTREAM.md) pins Artemis `c5cf27f` and its Moonlight C fork `c999436`. EchoStream uses the embedded start path, not every upstream Game activity decision.

* `VideoStream.c` feeds `RtpVideoQueue.c`. Benchmark-only `receiveStamped` needs SO_TIMESTAMPNS and the non-select path. It maps wall timestamps through a local monotonic pair, rejecting pair duration ≥50 µs or age outside [0,10 s). Otherwise stamps can be missing. Wall steps can still bias results. The RTP queue checks sequence ranges, assembles and reconstructs FEC blocks and only submits completed frames to `VideoDepacketizer.c`. The latter processes frame boundaries and codec units, chooses reference invalidation or IDR recovery on damage and either submits directly or uses a queue initialized to 15 units (overflow enters recovery). `MediaCodecDecoderRenderer.getCapabilities` advertises direct submission conditionally. Check the active branch and blocking input wait before adding another queue. An expired display opportunity does not invalidate a reference's decode value.
* [Renderer](../client/android_engine/app/src/main/java/com/limelight/binding/video/MediaCodecDecoderRenderer.java) and `MediaCodecHelper.setDecoderLowLatencyOptions` try standard and vendor keys with retries. ULL off does **not** mean all low-latency hints off. The first try sets the standard low-latency key, and support plus ULL choice affects whether vendor options follow (helper 548–562). The traced Qualcomm flag tests the format sent on a successful configuration attempt (around 690). It does not prove a hardware effect or describe all vendors. Measure enqueue → dequeue, recovery and power. Direct submission, low-latency codec mode and presentation policy are independent.
* **Lowest Latency, live default.** With neither managed Balanced nor an Adaptive pacer, the fast drain can discard older decoded output and submit the last via `releaseWithPolicy` with a near-now timestamp. Other branches use dequeue timeouts and age checks. The helper can retry immediate release. Inspect elapsed drain and actual Surface queueing even here.
* **Balanced, live correction.** The embedded path explicitly calls `enableBalancedOutputQueue`, excluding the fast drain. Queue limit two with oldest release on pressure. Choreographer polls when [BalancedFramePacer](../client/android_engine/app/src/main/java/com/limelight/binding/video/BalancedFramePacer.java) is due, rounds by half a refresh, carries the stream interval forward and reanchors on late service or timing changes. Upstream threshold 0.8/90 s exceeds one 120 Hz refresh. The observed fix is specific to this path.
* **Adaptive, live.** API 33+ `AdaptiveVsyncCallback` reads the preferred timeline's expected present and deadline. The older `doFrame` path uses an offset-adjusted callback plus two periods for expected presentation and half a period for deadline, marked untrusted. Period is sampled every 32 callbacks. [AdaptiveFramePacer](../client/android_engine/app/src/main/java/com/limelight/binding/video/AdaptiveFramePacer.java) fixed mode projects first feasible and unoccupied slots with lead and optional deadline floor. It limits later slots using max(earliest, ready + 3 periods − 1 ms), can discard and timestamps before target by min(half period, 4 ms). Stale timing can return immediate. Auto uses stable callbacks (32), platform lead plus bounded feedback margin and cadence logic. A/B/C enter through benchmark variant routing, C is `budget_only`. B and C track positive ready-interval excess over about a stream second, sort a preallocated copy, take half P90 and cap at ⅛ or ¼ refresh. C can retain history through an isolated near-1:1 gap. This estimates a mixture of source, network and decoder delays. Retain saved fixed and Auto options. Verify fallback separately on older APIs.
* **Smoothest, live but thin validation.** Embedded startup sets `deviceSmoothest`, constructing the device pacer even though older smooth release code remains below the adaptive branch. With reliable timing it starts a slot later and carries fractional spacing within budget. Measure actual waits and drops. A smooth label is no guarantee.
* Feedback, trace and teardown are separate. Codec PTS maps are session scoped. Surface feedback starts first-frame handling. `stop` detaches pending view callbacks, clears rate requests, stops the connection on a cleanup executor, handles Cyberpunk quit and finalizes reports and benchmark flags. Startup requests a non-reference-counted Wi-Fi lock (low latency on Android Q+, high performance earlier), starts AndroidAudioRenderer and, when tracing, schedules a one-second clock poll plus benchmark-only spooling. Cleanup releases the lock. Surface loss, late callbacks, stale reports, Wi-Fi locks, audio, inputs and rapid resume require overlap tests. [Host experience](host-experience.md) distinguishes pinned Android discovery/resume from Windows external playback and browser demo. Keep the companion read-only and verify game ownership independently of the foreground window.

## What the measurements support

I parsed every committed Fold CSV, checked row widths and grouped M4.10 by link, build, cap, capture and policy. Row counts below include reused controls and per-event rows. Do not sum them as independent runs. Historical conclusions use each report's definition. The [baseline](performance-baseline.md), [collection contract](benchmark-receive-trace.md) and [comparison tools](../host/engine/tests/) explain the joins.

|Report and accompanying CSV rows|Useful result and remaining limitation|
|---|---|
|[M1/M2](fold5-m1-m2.md) 20|Preview timing and refresh controls work. Mixed display history, instrumentation and scene boundaries matter.|
|[M3](fold5-m3.md) 20, [M3.1](fold5-m31.md) 20|38,430 M3 handoffs were arrival mode. M2 → M3 → M3.1 preview callback P50 38.20 → 31.83 → 34.64 ms, pooled cadence 95.41 → 87.82 → 94.09%. Smoothing recovered part of the loss.|
|[M4.1](fold5-m41.md) 37, [M4.2](fold5-m42.md) 20|Lead rankings change by display. Device-aware Auto and Smoothest need real output verification.|
|[M4.3](fold5-m43.md) 12, [M4.4](fold5-m44.md) 112 misses|Fullscreen and isolated miss recovery changed the experiment. 74 outputs already past the original predicted deadline, one more at decision, 37 inside the safety margin. Removing the margin cannot recover all 112.|
|[M4.5](fold5-m45.md) 12|**Uncapped evidence exists.** Three D runs averaged 196.91 game FPS, 90.55% sampled GPU, 59.88 handoff-matched FPS, 98.50% even. C at 120 cap averaged 57.86% GPU and 97.96% even. Device-wide 500 ms samples cannot resolve GPU queue bursts. All three D rows show 98% GPU P95 and 100% surplus. No observed limited/surplus transition, matched M2 or live crossover here.|
|[M4.6](fold5-m46.md) 273 replay, 33 delivery|Replaying the same ready events favoured some bounded allowances on Fold. Poor agreement on the older N6 input and fixed downstream feedback restrict inference.|
|[M4.7](fold5-m47.md) 24, [M4.8](fold5-m48.md) 48 + 38 incidents|C improved some 60/90 cases. 120 inconsistent. Auto explained much of the 90 gain. At 90/120 Balanced delivered around 60.|
|[M4.9](fold5-m49.md) 18 + 25 incidents|At 50 Mbps the two Balanced rows averaged 59.90 in M4.8 vs 89.11 fresh FPS in M4.9, 97.65% ordered cadence at 90/120. C vs fixed gained 13.52 points at +3.30 ms output median. Source handoffs around 115 constrain 120.|
|[M4.9E](fold5-m49e.md) 18 + 15 incidents + 36 cadence + 36 paths|Wired P95 spacing changes fell 64–65%, completion-to-display stayed near 20 ms at 60. One wired freeze already had a long host gap. Different cohorts cannot isolate the radio.|
|[M4.10](fold5-m410.md) [43 trials](fold5-m410.csv) + [62 gaps](fold5-m410-gaps.csv)|Interim custom build, capped Fold 5 only. 27 wired, 16 wireless. Separate uncapped, lighter, Find N6 and gameplay acceptance remain open.|

### Recomputed M4.10 comparisons

New build, Ethernet, fixed 1.1, three trials each, 60 FPS HEVC SDR 1440p, both displays 120 Hz, ULL requested. Medians of run statistics. Only cadence and jitter in this table are core [1,63) s. P50 units are ms.

|Cap|Capture|Callback P50|Output P50|Matched FPS|Cadence %|Jitter ms|
|---:|---|---:|---:|---:|---:|---:|
|120|M2|33.16|15.78|59.50|98.59|1.25|
|120|M3.1|29.69|16.65|59.86|99.22|0.77|
|60|M2|35.71|15.08|59.36|98.24|1.33|
|60|M3.1|30.04|17.20|59.82|97.36|1.35|

AF spent 99.56–100% in surplus, CF 0% in surplus and 36.03–81.62% smoothing. CF cadence ranges 95.82–98.22%. The cap comparison also changes which controller branch executes. Stratify by supply and test transitions without the cap.

At 120 the change saves 3.47 ms across clocks but adds 0.87 ms locally and misses both cadence and jitter screens. At 60 it saves 5.67 ms but costs 0.88 points and 2.12 ms locally. C at 120 with M3.1 is 99.06%, 16.07 ms post-decode and 30.61 ms overall. A faster last stage can accompany a slower loop. No default decision.

* Per-run P95 clock half-bounds span 0.96–1.24 ms wired and 3.56–3.96 wireless. Presentation coverage spans 99.83–99.99% overall. Every run lost trace events. Encoded payload spans 34.98–36.13 Mbps. Zero missing network packets and frames reported. Treat sub-ms cross-clock rankings as unresolved.
* Joining on trial gives 26 wired and 36 wireless full-scene gaps ≥50 ms, six ≥100. Both endpoints in core leaves 20 and five respectively, all wireless. Four freezes belong to **one** DZ-2 burst and one to CZ-1. These are two affected runs out of 16, not five independent trials of a wireless effect. The 166.63 ms CZ-1 gap pairs a 16.43 ms submission interval with 168.10 ms kernel and 175.76 ms decoder intervals. Those are spacings, not per-frame transit times. Preserve the 108.29 ms edge incident whose submission interval was already 102.50 ms.
* Old controls were M3.1, background, with different wireless ADB routing. Old plan said M2, 30 Fold plus 18 N6. Actual Fold design is 48 new + six old. Link blocks, changes of day, foreground and tracing confound attribution. Current Wi-Fi new cells have only one or two runs. Missing raw trials preclude independent compositor rejoining.

### Instrumentation and regression coverage

`trace_report.py` uses unsigned frame IDs and launch checks. Its clock bounds intersect drift-expanded intervals within ±5 s, requiring ≥2 samples, rejecting exchanges >250 ms and assuming 500 ppm. **Offline uses future samples.** A live controller must be evaluated causally. `receive_report.py`, `presentation_report.py`, `benchmark_compare.py`, `benchmark_incidents.py` and `cadence_replay.py` separate packet sidecars (EXR1, including omissions), presentation matching, grouping, incident reconstruction and counterfactual scheduling. `presentation_report.py` 135–178 keeps the latest desired timestamp per observed present, rejects ambiguous stage-6 timestamp keys and joins only eligible SurfaceView submissions. Its ≥95% match test for completeness is weaker than the research coverage goal. Use an independent texture method. Adaptive stage 25 records earliest predicted slot, 27 decision flags, 28 scheduler input and 29 additional allowance where available. Inspect actual presentation independently. Check timestamp availability, export rotation, scene alignment, PTS collisions and missing joins. A previous-deadline test is a feasibility proxy. A submitted frame, callback, compositor present, new handoff, distinct game image and photon are six different observations.

[CI](../.github/workflows/check.yml) runs host Python, trace correlation, native trace buffer, Flutter client and embedded source checks, packages source/APK and builds Windows client and web. It does not demonstrate a Windows engine build, Android pacing JUnit execution, physical lifecycle, sustained performance or the host desktop Flutter suite. Add the existing capture scheduler executable and pacing/configuration tests explicitly. Keep prior reported controller-navigation failures separate until reproduced.

Local review checks on Linux passed 11 host tests, 43 engine Python tests, all five embedded source checks, C++20 trace buffer and capture scheduler tests, and 27 standalone JUnit 4.13.2 tests in AdaptiveFramePacerTest, BalancedFramePacerTest and BenchmarkAggregateTest. The Java 21 compiler module supplied the missing javac launcher. No Flutter SDK, Windows GPU host or attached test phones here. No new hardware score, Android runtime validation or competitor result is implied.

## Recheck the interim arithmetic

Run this from the repository root against the original files. It verifies trial uniqueness and full/core gap counts against the incident list, prints cell medians and enumerates missing repeats without assuming their run order. Keep the historical CSV rounding when comparing boundaries.

```python
import csv
from collections import Counter, defaultdict
from statistics import median

def rows(name):
    with open("docs/fold5-m410" + name + ".csv", encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))

trials, gaps = rows(""), rows("-gaps")
ids = {row["trial"] for row in trials}
assert len(ids) == len(trials)
assert all(g["trial"] in ids for g in gaps)
groups = defaultdict(list)
for r in trials:
    groups[tuple(r[k] for k in ("link", "build", "cap", "capture", "policy"))].append(r)
    events = [g for g in gaps if g["trial"] == r["trial"]]
    for prefix in ("", "core_"):
        selected = [g for g in events if not prefix or g["core"] == "1"]
        assert int(r[prefix + "gaps50"]) == len(selected)
        assert int(r[prefix + "freezes"]) == sum(float(g["gap_ms"]) >= 100 for g in selected)
for cell, runs in sorted(groups.items()):
    fields = ("arrival_p50", "output_p50", "fresh_presented_fps", "core_cadence", "core_jitter")
    print(cell, len(runs), [round(median(float(r[k]) for r in runs), 2) for k in fields])
print(Counter(g["trial"] for g in gaps if g["core"] == "1" and float(g["gap_ms"]) >= 100))
expected = {f"{link}-{a}{b}-{n}" for link in ("wired", "wifi")
            for a in "ABCD" for b in "FZ" for n in (1, 2, 3)}
print("Outstanding new-build cells", sorted(expected - ids))
```
