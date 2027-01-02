# Benchmark receive diagnostics

## Repeatable comparisons

Start the companion below before pressing Start test. Use a fresh directory outside
the checkout. With archive mode each session gets a separate folder, the matching
rotating host files and the benchmark WGC log lines. Stop the watcher with Ctrl+C
between series or add --once for a single run. Start the watcher from an idle host.
The phone must already be paired over the network. USB ADB collects measurements.

```powershell
python host/engine/tests/presentation_report.py watch --archive --serial PHONE --output-dir trials
# After both series, pass one directory per completed run
python host/engine/tests/benchmark_compare.py trials/101 trials/102 --baseline prior/91 prior/92 --output review
```

The comparison reads raw traces afresh. It writes runs.csv with per-run measures
and quality flags, errors.csv for unreadable inputs and comparison.csv with
run-level medians, ranges and current minus baseline deltas. A nonzero exit
signals rejected inputs. Empty measurements stay empty. Inspect warnings before
interpreting results. Grouping uses stream profile, actual WGC monitor mode at
startup, SurfaceFlinger period, game cap and decoder. Keep device, game build,
graphics, HDR, workload duration and network conditions matched separately.
Recheck active display modes throughout long runs. Missing Windows logs or
multiple phone periods preclude a fixed-rate comparison. Never mix a rendering
preview with fullscreen or use an old report as a source-timestamp baseline.

The historical *Capture to presentation* endpoint starts at host stage 1.
The new stage 19 *callback queue to presentation* endpoint includes the time a
picture spent pending pickup. Host stage 18 is the original WGC SystemRelativeTime
in 100 ns units mapped to the steady clock with a QPC sample. It may reference
a future display slot. The offline offset is queue arrival minus stage 18.
Do not add this signed offset to the causal queue duration. Stage 19 carries
the pending overwrite count and 18 carries a capture sequence. Stage 20 records
pickup. The stage 20 value identifies the capture scheduler. Zero is legacy or
learning, one is arrival-driven, two is surplus and three is M3.1 smoothing. The offline diagnostics count
these policies for accepted frames in the scene. See the [M3.1 checkpoint](fold5-m31.md)
for the local override and rollout status. Stages 21 and 22 record the requested and observed capture wake.
Stage 23 records early rejection under frame zero and is never joined as a
transmitted frame. Android uses a separate numbering scheme.

Uniform cadence uses a quarter stream-period tolerance. Legal cadence accepts
the adjacent integer refresh counts for fractional ratios. Read it with
presented FPS, slot histograms, jitter and clusters. Prior deadline eligibility
only checks if release preceded the selected platform deadline by one display
period. It does not establish that the compositor would have latched the buffer.
The half-bound reflects clock alignment uncertainty, not the game export delay.
Handoff counts include only clock-mappable samples in the estimated scene.
A missing handoff may reflect trace loss. Compare matched counts and loss before
attributing a stall. Network totals use fully enclosed feedback windows.

## Manual collection

Run the [SurfaceView companion](performance-baseline.md) for one benchmark per
output folder. Before the host rotates its CSVs, copy the matching host and
source files from `%LOCALAPPDATA%\EchoStream Host\benchmark-traces` into that
folder. The clock CSV identifies the session. The host CSV includes the source
session. File numbers are session IDs modulo eight.

```powershell
python host/engine/tests/presentation_report.py watch --serial PHONE --output-dir trial --once
# After copying the corresponding host CSVs
python host/engine/tests/receive_report.py trial > trial/diagnostics.json
```

The companion pulls a benchmark-only `android-<run>-rx.bin` sidecar. Android
collects it on the receive thread and exports it after connection shutdown.
It contains timing and packet metadata only. The little-endian header
`<4sIII` contains EXR1, record count, omitted records and record size.
Records use `<QQIHHII` in receive order.

| Field | Meaning |
|---|---|
| readNs | Monotonic time after receive and ancillary timestamp parsing |
| kernelNs | Kernel software receive timestamp in estimated monotonic time, zero when unavailable |
| frame | Stream frame ID |
| sequence | Original 16-bit RTP sequence, wraps at 65536 |
| bytes | RTP length after optional decryption, zero marks a completed frame |
| waitNs | Time spent in the receive call including any blocking wait and timestamp handling |
| processingNs | Time from read to the RTP observer, before reordering |

Zero-length records use readNs for completion of all FEC blocks immediately
before depacketization. Packet records cover recognized video RTP headers that
reach the queue. Use the network CSV for sender-aligned loss and recovery.
Late parity packets can follow completion. A backward sequence step alone
does not establish loss.

The receive path requests SO_TIMESTAMPNS for Android benchmarks with normal
socket timeouts. If unsupported, the regular receive path remains available.
The kernel uses wall time. A local clock pair translates the timestamp to the
Android monotonic clock. Pairs taking at least 50 microseconds and ages outside
0 to 10 seconds are discarded. A wall-clock adjustment can distort these
estimates. The kernel timestamp is downstream of driver and radio processing.
The sender trace measures OS submissions. Neither end measures airtime.

The packet recorder grows by 512 KiB chunks to 64 MiB per session. Check
omitted_full_session before interpreting long or high-rate runs. A nonzero
count indicates a partial trace. The client CSV and network counters continue
independently. The new packet trace can affect memory use and receive cost.
Use a matched instrumentation-off control before attributing small changes.

## Android frame stages

Stage 21 records return from MediaCodec input queueing. Adaptive stages 22,
23 and 24 carry the predicted slot, projected deadline and later-slot flag at
the decision time. A zero prediction indicates missing display timing.
Stage 7 uses reason 1 for a superseded output, 2 for an Adaptive budget
discard, 3 for Balanced queue overflow and 0 for other paths. Queue depth
histograms count overlapping matched admissions and releases. These are
application observations, not hardware queue counters.

## Reading the report

Use the interval between consecutive visible frames to find interruptions.
Each incident includes the maximum gap at each stage over the intervening
frame IDs. A stage is omitted when an intermediate ID is missing. Raw
compositor time is available even for intervals with no matched frame IDs.
Check coverage and ADB timeouts before interpreting long presentation gaps.
Latency percentiles cover matched frames only. Check drop counts alongside
them. Clock half-bounds describe uncertainty in cross-machine estimates.
The source submission stream has its own IDs. Capture handoff to presentation
excludes earlier rendering and capture delay, display scanout and pixel response.

## Optional Android Wi-Fi scan correlation

While the phone is still awake, run
`python host/engine/tests/benchmark_wifi.py --serial PHONE trial/diagnostics.json`.
Multiple reports from one continuous awake session can be supplied. The tool
extracts completed single-scan windows from Android's recent scanner history
and compares them to the onset of presentation gaps of at least 100 ms. Only
relative times and counts are exported. Support depends on Android's diagnostic
format. History is finite, and an absent record does not rule out a scan.
The clock bound covers the measurement query only. Suspend, reboot or a wall
clock adjustment invalidates retrospective alignment. Confirm the offset at
both ends of future tests. Scan overlap is an association, not a causal test.

## Cyberpunk 2077

Choose **Cyberpunk 2077** in the benchmark workload menu on a paired Windows
host that publishes the installed Steam game. EchoStream launches the installed
game executable with its one-pass benchmark arguments and streams the game
window at the selected video rate. In the local M4.10 source, gameplay mode
inherits the title settings. Custom Cyberpunk rate overrides fall back to 60 FPS
when omitted. Confirm requested and accepted rates for the build under test.
The host checks for a new game result at exit. Use **End
test** to close the benchmark early. An Adaptive run can override its
presentation lead in the benchmark setup. It offers device-aware Auto and
fixed leads, including the 1.1 gameplay control. Values below 1.0 can deliberately target a slot inside the
platform deadline on a stable timeline. The separate 0.5 deadline
control keeps the Android floor. Immediate release timestamps the buffer
at decoder readiness and makes no slot prediction.

Trace metadata stores `adaptive_lead_hundredths` (75 means 0.75) and
`adaptive_lead_policy` (device, floor, direct or immediate). The legacy tenths
field is included for exactly representable leads. Saved reports use
camel case. The comparison CSV retains tenths in `lead` (7.5 means 0.75)
and separates `lead_policy`. Older reports imply floor. In the receive
report, `platform_lead` measures predicted presentation minus latch
deadline. Compare with `selected_lead` from release to predicted
presentation and observed surface submission to presentation. An
immediate run has no denominator for deadline or slot miss rates.

Client stage 25 stores the earliest feasible presentation slot before
a cadence hold. Stage 26 records nonzero pacing margins. Stage 27 marks
a conservative fallback (bit 0), a hold (bit 1), and a cadence reset
(bit 2), a cadence target beyond the latency budget (bit 3) and
a missed cadence target (bit 4). The last two counters describe scheduling
decisions in Adaptive Auto. Measure actual misses separately using observed
presentation times. Fixed leads also report the earliest slot. Compare decoder
output to compositor presentation when evaluating Balanced alongside
timestamped modes. Surface submission to presentation excludes any
time already spent in the decoded frame queue.

Android benchmarks default to fullscreen. Tap the video to reveal End test.
Turn Fullscreen off before starting to see the dashboard and live graphs.
Compare like display modes. Older traces without the fullscreen field use
the dashboard preview.

M4.7 Android stage 28 stores the actual monotonic scheduler input time in
the value column. Stage 29 records nonzero additional queue allowance in
nanoseconds. A zero allowance emits no stage 29. The Adaptive benchmark
policies are stay (A), small_budget (B) and budget_only (C). Compare each
separately from device (Auto) and floor (fixed). Older traces use stage 22
log time as an input approximation in replay.

The workload uses saved game graphics settings. The primary performance
workloads use **uncapped gameplay**. Keep the original settings as a live
reference. A capped workload is a separate diagnostic control and never a
prerequisite for playing. Stream FPS, display Hz, source supply and any game
limiter are separate variables. Follow the [run cards](performance-acceptance.md)
for uncapped high pressure, surplus, CPU limits and actual interaction.

The local companion saves the full video trace and, when it finds a
corresponding Cyberpunk summary, estimates the scene window from the summary
file's write time and the reported run duration. File export delay is
unmeasured. The game JSON records clock alignment uncertainty and how much
capture surrounds the estimated window. Keep runs with missing or truncated
scene coverage out of pacing comparisons.

### Separate gameplay workloads before comparing variants

For the uncapped Cyberpunk experiment the local comparison tool accepts
`--uncapped-screen`. It requires a disabled game clamp, VSync off and all
48 tracked graphics fields. A zero is accepted as before. The PC build tested
on 2 January reported `fpsClamp=-1` with `MaximumFPS_OnOff=false`. Accept this
value only with a matching game summary. Other negative values stay unknown.
Existing frame-generation exclusions still apply. Neither value rules out an
external limiter. Preserve excluded
attempts in the output. An uncapped run is never certified as GPU-limited or
in surplus by this option. Verify actual utilization, service times and game
presentation on the measured route.

```text
python host/engine/tests/benchmark_compare.py CANDIDATE_FOLDER --baseline REFERENCE_FOLDER --uncapped-screen --output SCRATCH_FOLDER
```

Without that option, capped controls remain available for historical analysis.
Both modes separate the game clamp, reported graphics profile and capture
interval evidence. A mismatch produces separate groups. During scene alignment,
the companion writes a versioned allowlist of graphics fields to the existing
game sidecar. Hardware names, unrelated system details and live settings files
are outside the profile. The phone report still receives just the existing
game timing values.

For older captures an archived `game-summary.json` can supply the same fields
if duration, average FPS, clamp and frame generation type agree with the
aligned scene. Conflicts, duplicate sidecars and invalid settings block matched
comparisons. Missing reports and partial profiles remain explicit. The profile
ID is a digest of the available settings, including resolution, preset,
upscaling, dynamic resolution, VSync and ray tracing. Inactive fields can split
equivalent workloads conservatively. A matching ID **cannot prove identical
graphics**, particularly with a Custom preset. Verify the full run card and
keep B1 and B2 in separate comparisons.
