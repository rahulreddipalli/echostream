# M4.10 · Gameplay parity verification

**Local source checkpoint, 2 January 2027.** The archived APK and host remain frozen. This work checks the current source ahead of that pair. It does not add trials to the archived cohort or establish on-device equivalence.

## Adaptive lead isolation

The local integration had introduced an Adaptive C gameplay option and resolved a persisted `budget_only` through the same variable that selects experimental algorithms. The revised roadmap limits dynamic C to benchmarks. The [saved-value resolver](../client/android_engine/app/src/main/java/com/limelight/preferences/EchoSessionOptions.java) and [configuration reader](../client/android_engine/app/src/main/java/com/limelight/preferences/PreferenceConfiguration.java) now keep that distinction explicit.

| Path | Expected lead behaviour |
|---|---|
| Gameplay and Use gameplay settings | Global preferences with the selected title's allowed overrides. Auto, 1.0, 1.1 and 1.2 remain available. Default 1.1. |
| Stale C or unsupported saved value | Keep stored value intact. Resolve 1.1 for gameplay and surface the fallback in the settings snapshot, benchmark preview, session context and metrics. |
| Custom benchmark | Keep the existing C control alongside device-aware and fixed leads. |
| Experimental benchmark | Preserve A/B/C, immediate and sub-period experiments. |

The [Flutter channel](../client/lib/embedded_player.dart) omits test parameters in gameplay mode even after a prior experiment. [Native startup](../client/android_engine/app/src/main/java/com/echostream/client/EchoEmbeddedStream.java) independently gates overrides. The renderer, decoder and timing algorithms were left intact. No stored profile or installed application was modified.

### Checks

* Offline Gradle release Java compilation with isolated outputs and the existing Flutter module dependency. 29 tests passed across EchoSessionOptionsTest, AdaptiveFramePacerTest and FramePacingPreferenceTest, including Android API 33 Robolectric title override, inheritance, stale C and experiment reset.
* Flutter `test/embedded_player_test.dart` and `test/stream_benchmark_test.dart` passed 15 tests. Channel arguments, title preview, benchmark-only C and experimental A/B/C were covered. These are tests of the current Dart source. The Gradle compilation used a cached Flutter module and did not assemble an updated integrated APK.
* Still needed on hardware: verify renderer selection, effective lead, display acceptance, stream options, requested and delivered quality, disconnect and resume in the same title and global profile. Trace-off and trace-on controls must use matched builds. No launch, installation or lifecycle claim follows from headless tests.

## Explicit test inputs and rejected runs

The previous session constructor silently discarded unsupported rate overrides, clamped duration, changed unknown workload names to Dynamic and treated unknown modes as Experimental. A malformed test could therefore collect usable-looking results under different conditions. [EchoBenchmarkOptions](../client/android_engine/app/src/main/java/com/limelight/preferences/EchoBenchmarkOptions.java) now validates explicit benchmark controls before native session allocation and host contact. Invalid combinations return a `benchmark_options` error. The original interface omitted the mode field, so genuine omission retains its historical experimental controls. An explicitly supplied unknown or null mode is rejected.

| Setting | Accepted at the benchmark channel |
|---|---|
| FPS | Integer 24–240 |
| Host and phone request | Integer 24–480 Hz each |
| Bitrate | Integer 1–150 Mbps, converted to both session-local rate fields |
| Duration | Integer 10–3,600 seconds. The Flutter synthetic picker uses whole minutes. |
| Workload | Dynamic, steady, extreme or Cyberpunk |
| Custom Adaptive | Auto, fixed 1.0/1.1/1.2 or C |
| Experimental Adaptive | Custom choices plus A, B, immediate, 0.5, 0.6, 0.75 and 0.9 |

An absent rate requests the existing automatic behaviour. Cyberpunk in a test override mode retains its 60 FPS fallback when FPS is omitted. Gameplay mode ignores test-only parameters, including stale ones. It can inherit a fractional FPS value and distinct metered and unmetered rates. The channel rejects fractional test overrides without rounding. The table describes input validation only. Subsequent negotiation and delivery remain separate checks.

**Rejected start and report ownership.** Previously `finishBenchmark` sent a forced native stop even if startup was rejected. With no active native session, that could return a cached earlier report. The Flutter player now requires an accepted benchmark to retrieve a report after a disconnect. It ignores repeated finishes and protects ordinary gameplay from benchmark cleanup. Cancellation while waiting for the prior stop suppresses dispatch. A cancelled start with a late native ID closes that session.

**Validation.** The isolated Gradle run passed 34 tests, including five new benchmark option tests. Two focused Flutter files passed 17 tests, including interrupted, rejected, repeated and delayed starts. This verifies the mock boundary and Java option resolution. It does not validate real game shutdown or confirm which physical modes the devices accepted.

## Rate identity

Hypothesis before editing. Two identical setup labels can hide different native rates, especially if a metered route changes or fractional FPS is inherited. Preserve the preview, report the resolved client configuration and compare the raw stream rate field too. Require zero changes to inherited launch and streaming values, including the float truncation boundary, zero missed differences in controlled pairs and no false warnings between equivalent legacy reports. An absent field is unknown. This is report validation only.

**Trace of the request.** Flutter retains the setup values in `targetFps` and `bitrateMbps`. EchoEmbeddedStream resolves the title and test options, selects metered or unmetered kbps and sets both refresh inputs from the same float. StreamConfiguration returns either integer FPS or truncated milli-FPS. For example 60000/1001 gives 59940. The closest float below 60 gives 59999 even though the preview formats both that float and 60 as 60. NvHTTP uses the launch field with an inherited NVIDIA exception. NvConnection passes the stream field to MoonBridge and native SDP. The EchoStream host parses launch mode in nvhttp.cpp and separately handles encoder rate and rounding in rtsp.cpp. A host display override, session limit, integer encoder cadence or decoder limitation can still give a different outcome.

**Additive schema 2 fields.** The live and final reports now include `configuredFps` from the resolved client float and `configuredRateToken` from the actual stream configuration getter alongside `configuredBitrateKbps`. None confirms host acceptance, delivered bitrate, decoded cadence or physical refresh. The live timeline prefers configured FPS. The results page separates setup and client values. The comparison warns on different or missing client settings, including codec, device, decoder and capture override. Two legacy reports without these fields retain their existing uncertainty. No stored reports are rewritten.

**Local evidence.** 36 focused Android tests passed, including all integer rates 24 to 480, four fractional offsets per rate, near-integer and NTSC examples and both native report paths. The 19 Flutter tests across player, timeline and benchmark cover preview versus resolved values, comparisons and old reports. Engine and host suites passed 105 and 11 tests. No pacing or quality changes. Still need to verify host acceptance, mixed metering and route, actual display and decoder behaviour on hardware.

## Display evidence

Predeclared observer test. The old report can omit fallback when an unsupported explicit rate resolves to no preference, report a selected rate for a texture with no video Surface hint and miss display changes between matching endpoints. The alternative must distinguish resolution, submission and display callbacks without a single different selected float, extra hint or extra callback. Compare the prior loop on mixed sizes, rate ordering, fractional clocks, older devices, missing modes, highest and doubled requests. Require correct zero fallback and no fabricated confirmation. No policy promotion.

**Local result.** Zero selected-rate changes over 10,400 combinations of ten mode lists, thirteen FPS values, ten target rates and three binary choices. This includes two orders of 119.88 and 120 Hz. The inherited last matching mode wins in an explicit near-tie, so selection can depend on enumeration order. No preference on an older device with an unsupported 90 Hz request, 50 FPS stream and only 60 and 120 Hz modes now records fallback. On the API 34+ policy the same case requests an intermediate 90 Hz hint. Neither predicts acceptance.

**Meaning of the evidence.** The summary retains all listed modes and adds rates matching the active resolution. The legacy requestedSurfaceHz is the selected hint, including on a texture. Only a direct surface can submit a video surface hint. The Android API returning normally is recorded as submitted. Exceptions, unavailable surfaces, unsupported OS and the texture path are distinct. The last reported Android refresh and display or rate change count include startup. Identical repeated callbacks do not count. These are callback snapshots, not a continuous refresh history or optical timestamps. A display excursion during warmup need not affect a scored scene. Preserve the stage 20 series to locate it.

**Compatibility.** Additive scalar entries in the schema 1 Android CSV header accompany the schema 2 summary. The offline comparator separates request profiles, preserves observed transitions as outcomes, warns on fallbacks, and excludes inconsistent native renderer metadata. Older captures remain usable together with unknown entries. No new serial numbers or addresses. A custom benchmark can use SurfaceView before API 34 while gameplay selects texture there. Require matching renderer and fullscreen state for a gameplay comparison. Still pending real display changes, surface replacement, accepted mode checks and cleanup on hardware.

## Transport evidence

Predeclared next check. EchoSettingsBridge and EchoEmbeddedStream independently use EchoNetwork's metering decision. NvHTTP can identify the interface of the HTTPS launch socket for a session-capable host. A local Ethernet tether may coexist with a metered Wi-Fi or cellular default. The existing single transport label hides the distinction. Test whether keeping these observations separate prevents false attribution without affecting any quality or network choice. Require zero mismatched Wi-Fi statistics attached to a known wired launch, zero inferred UDP confirmations, no private identifiers and no changed requested rates. Include missing, VPN, unknown and conflicting routes. Treat callback-time network hints as snapshots.

**Result.** The client records the bitrate branch selected at startup, last network hint, launch class, changes in hints and disagreements across context samples. A custom bitrate can populate both branches with the same value. An unknown launch interface stays unknown. VPN or multiple transports do not identify an underlying physical link. The report omits radio statistics unless the hint is Wi-Fi and the launch class is Wi-Fi or unavailable. Hint changes include startup and missing samples. There is no new network monitor. The comparator retains changes and disagreement as outcomes and splits profiles by the selected branch and evidence. No changes to socket routing, power, lock acquisition or bitrate selection. All 16 capability combinations and 108 hint, launch and metering combinations passed. Release Gradle 44, Flutter 21, engine 107 and host 11 tests passed.

### Direct receive evidence proposal

The video socket already uses recvmsg for timestamped Android benchmarks. ENet's unix.c also demonstrates the separate IPv4 ancillary interface field. Hypothesis before implementation. An optional benchmark-only IPv4 or IPv6 packet-info observer can count datagrams and payload bytes per ingress history without a new receive, lookup per packet, allocation, retry or lock. Keep it off by default. Require exact totals, index transitions even through missing metadata, zero false stable labels on absent, partial, mixed or truncated records and unchanged timestamp extraction. Do not infer the underlying physical route from a VPN or unknown interface. Resolve names outside the hot path and export only transport class, counts, coverage and uncertainty. Compare with independently verified byte counters and observer-off runs on actual devices before using this for sign-off.

### M6 receive interface observer · local, disabled

**Scope and rollback.** A boolean Android activity extra `echo.benchmarkIngress` enables this only for a benchmark. Omit it for the ordinary path. There is no saved setting. Both Java and native sources must be built together. Existing gameplay, decoder, network selection, EXR1 records and the timestamp conversion are unchanged. The optional socket feature supplies receive metadata. It does not bind a socket, acquire a network, change a bitrate or modify a route.

**What it measures.** On the existing timestamped receive path the diagnostic requests IPv4 IP_PKTINFO or IPv6 IPV6_RECVPKTINFO. It inspects control messages after timestamp conversion and counts positive reads and returned payload bytes, including warmup, encrypted overhead, repair traffic and unvalidated datagrams. There is no packet logging or lookup in the receive loop. Disabled or unsupported paths do not collect counts. The allocation is session-local. The cleanup worker reads it after stopping the connection and performs at most one lookup. No interface index or name is persisted.

**Outputs.** The final report and Android CSV add videoSocketReads, videoSocketBytes, videoIngressReads, videoIngressBytes, videoIngressTruncated, videoIngressChanges, videoIngressStatus and, when available, videoIngressTransport. CSV uses snake case. Missing status indicates an older capture or observer off. Unavailable means no usable instrumentation. Empty means no positive reads. Partial indicates missing identification. Mixed takes precedence over partial when multiple indices were observed. Check both totals even then. Unresolved means full index coverage without a known class. Single requires one index across every read and byte plus a recognized class at teardown. An interface can disappear or its index can be reused. Virtual and physical routes can differ. These counts cover the video socket only and cannot verify control, audio or ADB.

**Offline evidence.** Two headless C11 tests covered control message ordering, unrelated headers, duplicates, invalid lengths, incomplete samples, transitions and 6.96 GB of simulated payload. The Windows harness uses Winsock control layout with synthetic data. It needed an explicit CMSG_DATA mapping because the Windows SDK already defines that symbol. The Android NDK 27.0.12077973 compiled the three changed C translation units at API 24 for arm64, armv7, x86 and x86-64. JNI symbol presence checked on arm64. The four-ABI check covered compilation only. Isolated release Gradle 47 tests, Flutter 21, engine 108 and host 11 passed. Two older captures still compare without invented route data.

**Follow-up link check.** The full arm64-v8a libmoonlight-core.so linked in isolated temporary output using the locally available static libraries. Other ABIs were compiled only. No APK installation or Android execution.

**Hardware gate.** Alternate observer off/on on both transports, include a dual-active default route, and exercise IPv6, mode changes, interrupted startup, network loss and reconnect. Check route against independent byte deltas. Confirm timestamps, callback costs, receive backlog, drops, tail latency, CPU and energy stay within the existing limits. The observer changes timing work inside the recorded read window. Keep its rows separate. No performance estimate or default change follows from these tests.

## Benchmark teardown

Predeclared safety check. The phone previously sent cancel for any resolved Cyberpunk target even if decoder setup failed before launch. All benchmark workloads share the benchmark UUID. The pinned host reports EchostreamCyberpunkResult only to the paired owner and may emit an empty element while running. Its cancel path checks the expected UUID, but another session can appear after the initial busy check. Never resume a pre-existing benchmark in an embedded test. Require a launch attempt, fresh pinned status, matching UUID and owner indicator before sending a Cyberpunk cancel. Expect exactly one guarded cancel for an active owned run, including an interrupted launch still waiting for its window, zero on absent or ambiguous evidence and zero changes to gameplay. Keep unconfirmed cleanup visible and preserve the trace. This test does not cover a same-owner replacement between status and cancel.

**Local implementation.** NvConnection rejects an already-running app at the second benchmark status check. An embedded launch attempt is recorded before the request because a 425 waiting response or a lost reply can follow process creation. After the stream stops, EchoBenchmarkCleanup uses the existing pinned status client and UUID-specific close. A free host with an empty UUID needs no cancel. A changed app, missing marker, failed query or malformed reply gets no blind fallback. The host API, certificate checks, regular gameplay and synthetic cleanup are unchanged.

**Adverse case.** The first Robolectric test exposed a truncated XML reply with both target fields. The parser could reach end-of-document without seeing the root end tag. Requiring the closing root explicitly fixed the unexpected mock cancellation. Tests include duplicate fields, a foreign UUID, an empty owner tag, completed and pending sessions, network exceptions and a failed cancel. The end report records benchmarkCleanup and CSV benchmark_cleanup. The Flutter results distinguish unconfirmed cleanup from a completed scene, and comparison rows retain failures.

**Limitations.** The extra status read is bounded by the existing short client timeout and runs after streaming. A failed check can leave the benchmark open. For an early startup failure with no measured window, the warning is in the local log only. The owner field identifies a client, not an individual run. An atomic same-run assertion would require host protocol work. Validate pending startup, normal completion, replacement, unavailable network, UI response and subsequent launch on a dedicated hardware session.

## Interrupted trace publication

Predeclared test. A failed write after events were spooled can delete the only copy and turn missing data into zero FPS and zero drops. Require the same complete frame counts as the normal streaming aggregate on a readable spool, no frame measurements on an unreadable one, and no published trace flag before the final rename. Keep diagnostic failures independent from benchmark result delivery and cleanup. Exercise write, read, receipt export, report and cleanup failures offline. Do not change the running decoder or networking.

**Local change.** Frame rows are replayed in order with the same bounded aggregate on a failed write. The event spool survives failed publication. If the spool cannot be read completely the report keeps session metadata and omits frame values. A recovered summary still carries the original telemetry drop count. No reconstruction of missing events. Packet export uses a temporary file before rename. Missing receipts need not prevent frame publication.

The additive final fields are frameTracePublished, receiptTraceWritten when attempted, frameSummaryStatus (aggregated, recovered or unavailable) and cleanupFailures when applicable. If publication failed the client skips companion polling and disables raw export for that result. Old reports without the flags retain the existing behaviour.

**Resource isolation.** Each stop has a separate failure list. Optional cleanup failures no longer suppress subsequent release attempts or a queued channel reply. If the native connection stop itself throws, the bridge blocks subsequent starts and requests an app restart. It cannot safely release buffers that a receive thread might still use. This exceptional path is distinct from an ordinary disconnect. No timeout is claimed for a hung driver or native join.

**Limits.** The tests use an isolated temporary directory and injected failures. A failed export may leave an events spool or frame temporary file for recovery. Repeated persistent failures need bounded retention before extended hardware soaks. Verify Android storage pressure, activity destruction during startup, rapid reconnects, controller release, display restoration and diagnostic overhead on real hardware. No change to the release decision.
