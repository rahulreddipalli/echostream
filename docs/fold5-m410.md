# M4.10 · Fold 5 Cyberpunk results at the overnight pause

**Follow-up · 2 January 2027.** The [separate background comparison](fold5-m410-bridge.md) covers the remaining settings on the frozen binaries without changing this foreground checkpoint. Separate [uncapped supply tests](fold5-uncapped.md), [capture comparison](fold5-m32c.md) and [link checks](fold5-m612.md) are now available. The text below preserves the status at the pause.

**43 of 54 scored runs complete.** Ethernet is complete with 27 runs. Wi-Fi has 16 runs including its three old-build controls. All 11 outstanding runs are Wi-Fi repeats. This checkpoint covers the capped game tests. The separate uncapped and lighter graphics comparisons are still pending.

[All 43 trials](fold5-m410.csv) · [All 62 gaps of at least 50 ms](fold5-m410-gaps.csv) · [Test plan](performance-roadmap.md) · [Earlier Ethernet control](fold5-m49e.md)

## What stands out

* **At the 120 FPS game cap, M3.1 with fixed 1.1 has the strongest repeated Ethernet result among the new configurations.** Against M2 with the same lead, median fresh FPS rose from 59.50 to 59.86, cadence from 98.59% to 99.22%, and capture-to-display P50 fell from 33.16 to 29.69 ms. Output-to-display P50 rose by 0.87 ms. The host-side gain matters even when the phone queues a little longer.
* **A 60 FPS game cap changes the trade-off.** On Ethernet with fixed 1.1, M3.1 delivered 59.82 fresh FPS versus 59.36 with M2 and saved 5.67 ms at capture P50. Cadence fell by 0.88 percentage points. This cap tests limited frame supply. It is not a recommendation for normal play.
* **Hold the Adaptive decision.** At 120 game FPS with M3.1, C had 0.16 percentage points lower Ethernet cadence than fixed 1.1, with 0.58 ms less delay after decode. The first Wi-Fi pair went the other way on both metrics. Each of those Wi-Fi cells still needs two repeats.
* **Five core freezes on Wi-Fi, zero on Ethernet.** All five already had large spacing by phone kernel receipt. This is evidence about where the delay appears. It cannot isolate the radio, router, host network stack or phone driver. Keep the outliers in the results.

## How to read the matrix

Each row shows medians of individual runs. Counts of gaps are summed. Higher fresh FPS and cadence are better. Lower jitter and latency are better. Cadence, jitter and the two gap counts cover seconds 1 through just before 63. Remaining columns cover the full estimated scene. Both endpoints of a core interval must be in that window.

The game cap is separate from the **60 FPS video stream**. Both displays ran at 120 Hz. All trials used the Galaxy Z Fold 5, Cyberpunk 2077's built-in benchmark, fullscreen SurfaceView, 2560 × 1440 HEVC SDR, 50 Mbps configured, Ultra Low Latency and the Qualcomm low-latency hint on, frame generation and VSync off. These are instrumented custom benchmark runs. Live player parity remains to be checked.

### Ethernet

| Game cap | Capture | Adaptive | Runs | Game FPS | Fresh FPS | Cadence % | Jitter ms | Output P50 ms | Capture P50 / P95 ms | Gaps ≥50 / ≥100 ms |
|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 120 | M3.1 old | 1.1 | 3 | 118.88 | 59.88 | 99.35 | 0.82 | 17.18 | 29.81 / 39.39 | 0 / 0 |
| 120 | M3.1 | 1.1 | 3 | 118.09 | 59.86 | 99.22 | 0.77 | 16.65 | 29.69 / 39.36 | 0 / 0 |
| 120 | M3.1 | C | 3 | 117.88 | 59.84 | 99.06 | 0.94 | 16.07 | 30.61 / 39.30 | 0 / 0 |
| 120 | M2 | 1.1 | 3 | 118.20 | 59.50 | 98.59 | 1.25 | 15.78 | 33.16 / 42.25 | 0 / 0 |
| 120 | M2 | C | 3 | 118.29 | 59.11 | 97.52 | 1.85 | 15.37 | 31.77 / 40.75 | 0 / 0 |
| 60 | M3.1 | 1.1 | 3 | 59.98 | 59.82 | 97.36 | 1.35 | 17.20 | 30.04 / 38.91 | 0 / 0 |
| 60 | M3.1 | C | 3 | 60.00 | 59.84 | 96.80 | 1.49 | 17.67 | 28.63 / 36.13 | 0 / 0 |
| 60 | M2 | 1.1 | 3 | 59.95 | 59.36 | 98.24 | 1.33 | 15.08 | 35.71 / 41.92 | 0 / 0 |
| 60 | M2 | C | 3 | 59.99 | 59.28 | 97.50 | 1.49 | 15.38 | 33.54 / 41.14 | 0 / 0 |

### Wi-Fi

| Game cap | Capture | Adaptive | Runs | Game FPS | Fresh FPS | Cadence % | Jitter ms | Output P50 ms | Capture P50 / P95 ms | Gaps ≥50 / ≥100 ms |
|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 120 | M3.1 old | 1.1 | 3 | 118.69 | 59.89 | 96.59 | 1.64 | 16.13 | 35.18 / 45.01 | 0 / 0 |
| 120 | M3.1 | 1.1 | 1 | 117.40 | 59.76 | 97.01 | 1.55 | 16.34 | 33.47 / 42.93 | 0 / 0 |
| 120 | M3.1 | C | 1 | 117.21 | 59.85 | 98.04 | 1.35 | 17.40 | 34.43 / 43.99 | 0 / 0 |
| 120 | M2 | 1.1 | 2 | 117.16 | 58.93 | 95.34 | 2.41 | 16.21 | 36.93 / 46.42 | 1 / 0 |
| 120 | M2 | C | 1 | 117.00 | 59.17 | 95.72 | 2.18 | 16.65 | 37.03 / 46.24 | 0 / 0 |
| 60 | M3.1 | 1.1 | 2 | 59.94 | 59.75 | 95.03 | 2.01 | 16.54 | 32.95 / 40.48 | 0 / 0 |
| 60 | M3.1 | C | 2 | 59.94 | 59.60 | 95.87 | 2.89 | 16.68 | 36.75 / 44.22 | 3 / 1 |
| 60 | M2 | 1.1 | 2 | 60.00 | 59.03 | 96.61 | 2.01 | 16.72 | 41.63 / 46.55 | 0 / 0 |
| 60 | M2 | C | 2 | 59.93 | 58.59 | 95.43 | 3.65 | 16.56 | 40.14 / 46.09 | 16 / 4 |

## Incident review

**Timing correction from [raw replay](fold5-offline-replay.md).** In the original gap table, `end_s` recorded the preceding presentation. That value is now `start_s`. The corrected `end_s` records the next presentation. All original interval values, core memberships and counts reproduced. The additional paired columns compare identical adjacent frame IDs. Earlier stage maxima can come from different frame pairs.

The full scenes contain 26 wired and 36 wireless gaps of at least 50 ms. Removing the edges leaves 20, all on Wi-Fi. Six full-scene gaps reached 100 ms. Five were inside the core.

* wifi-CZ-1 contributed three core gaps. During the 166.63 ms freeze the host sent frames 16.43 ms apart. Kernel receipt was 168.10 ms apart and decoder output 175.76 ms apart.
* wifi-DZ-2 contributed 16 core gaps between 1.47 and 5.24 seconds. The four core freezes had send intervals of 15.97–17.63 ms and kernel intervals of 105.40–119.49 ms. A separate 108.29 ms transition at 64.12 s already had a 102.50 ms send interval.
* wifi-BF-2 contributed the remaining core gap. No run reported missing packets or frames in the network counters. Late delivery still matters.

## Query guide and limits

* Join the two CSVs on `trial`. The prefix identifies the link. A/B mean M3.1/M2 at game cap 120, C/D mean M3.1/M2 at 60. The second letter F means fixed 1.1 and Z means Adaptive C. The suffix gives the repetition. Old controls use letters a–c. In the trial CSV, `source` means M3.1, `legacy` means M2, `floor` means fixed 1.1 and `budget_only` means C.
* Fresh FPS counts presentations matched to a host handoff per scene second. Cadence measures the percentage of intervals spanning two refresh slots. Jitter is the standard deviation of intervals in ms. Full-scene fields include `cadence`, `jitter_ms`, `gaps50` and `freezes`. The core versions have a `core_` prefix. The ≥100 ms count is included in ≥50 ms.
* Trial latency percentiles are in ms. `arrival` starts at Windows capture callback arrival, `first_packet` at first packet receipt, `output` at decoder output and `surface` at Surface submission. Each ends at matched compositor presentation. These metrics exclude physical scanout and input latency. Capture spans two clocks. Check `clock_p95` and warnings before interpreting small differences. The gap CSV contains intervals at each stage between the frames around a gap. Blank means unavailable.
* `encoded_mbps` is measured video payload. `kbps` is the configured rate. Host and Android loss fields count dropped trace events. All runs had some trace loss. Network counters are separate. `foreground` counts positive foreground samples. The old controls (7a6b4d1) were in the background and the local M4.10 test build was in the foreground. This limits old versus new attribution.
* Route checks excluded dual-link pilots where video actually crossed Ethernet. Wireless ADB shared Wi-Fi for new runs. Old Wi-Fi controls had wired ADB. Link blocks were sequential and Wi-Fi conditions can change between days. Record the restart as a separate time block.

## Remaining order

Resume with wifi-AZ-2, then BZ-2, AF-2, BZ-3, CF-3, AF-3, DZ-3, AZ-3, DF-3, BF-3 and CZ-3. Keep the test build and graphics profile fixed through run 54. Compare uncapped and lower graphics separately. No default change or M5 decision has been made.
