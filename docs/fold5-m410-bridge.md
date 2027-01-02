# M4.10 · Frozen-build Wi-Fi background comparison

**2 January 2027.** This is a separate time and focus block. The [original 43 runs](fold5-m410.md) remain unchanged. Windows kept Gigabyte Control Center in front during the resumed AZ-2 launch. A standard activation request did not change that. All 80 WGC samples showed background. This attempted foreground trial was excluded, with raw evidence retained. It reached 97.87% core cadence, 1.36 ms jitter and 29.37 ms first-read P95. Restarted the remaining sequence from AZ-2 with an explicit background check, excluding the disturbed pilot.

Use the [11 new rows](fold5-m410-bridge.csv) and [their long gaps](fold5-m410-bridge-gaps.csv) independently. They cover every remaining configuration. They do not fill the missing foreground observations. Keep **43/54** for the original protocol, including its six older controls. The noncontemporaneous reference build had its own focus and ADB differences. Do not pool capture and lead scores across these groups.

## Decision

Keep **M3.1 and fixed Adaptive 1.1** as the joint research reference. Preserve **Adaptive C** as a smoothness alternative to investigate when measured host supply and the refresh ratio allow it. The results do not establish a general advantage. In particular, a shorter configured lead did not guarantee less measured time from first packet read or decoder output to presentation. Changing an entire preset from a single background workload is unsupported.

Paired differences below are C minus fixed 1.1. Positive cadence means more intervals at the two-slot target. Positive jitter or latency is worse. These are individual directional screens.

| Capture | Game cap | Repetition | Cadence pp | Interval SD ms | First-read P95 ms | Decoder-output P50 ms |
|---|---:|---:|---:|---:|---:|---:|
| M3.1 | 120 | 2 | +0.89 | −0.10 | +0.65 | +0.45 |
| M3.1 | 120 | 3 | +1.83 | −0.37 | +1.06 | +0.60 |
| M3.1 | 60 | 3 | +1.81 | −0.45 | +1.19 | +1.15 |
| Standard | 120 | 3 | +0.84 | −0.19 | +0.28 | +0.68 |
| Standard | 60 | 3 | −0.71 | +0.19 | +1.03 | −0.29 |

There is no matching standard fixed repetition 2 in this block. At cap 120, M3.1 met or exceeded 59.79 fresh FPS on each of its four runs. Standard ranged from 58.52 to 58.98. Retain callback-to-presentation estimates as secondary. Clock uncertainty is too large for small cross-clock differences to decide the lead.

Two 58.3 ms holds illustrate the importance of matched stage measurements. DZ-3 at 58.28 s had 16.72 ms between sends and 52.71 ms between first kernel arrivals. BF-3 at 51.43 s had 55.06 ms between sends and 56.58 ms between first kernel arrivals. Both had zero recorded missing packets. Neither finding proves a particular network device or a capture algorithm caused the hold.

## Reproduction and release limits

Verified original SHA-256 prefixes `607575d3fc275504` (engine) and `44e7369a25e6ead7` (Fold APK), old saved graphics inputs, 1440p60 HEVC SDR, 120 Hz displays, 50 Mbps configured, ULL and vendor hint on. VSync and frame generation off. Fullscreen SurfaceView. Custom mode. ADB shared Wi-Fi, Ethernet tether disabled. Use original [cell names and order](fold5-m410.md). The frozen app predates per-socket ingress tracing. Require host Wi-Fi byte increase and low phone Ethernet receive traffic. Inspect focus, frame rate and full scene coverage for each trial. The private archive contains full companion captures, game logs, temperatures and profile evidence. Regenerate with `python host/engine/tests/m410_bridge.py <bridge-folder> docs/fold5-m410-bridge.csv`.

[The current profile test](../client/android_engine/app/src/test/java/com/limelight/preferences/EchoGameplayParityTest.java) runs against the newer checkout. It tests the ordinary and gameplay-benchmark preference paths, title overrides, global inheritance, lab-only fallback, a second title and restoration. The frozen hardware study cannot prove end-to-end parity on this checkout. Foreground control, live interaction, all four presets, trace cost, fold and route changes, and physical latency remain release gates. Reopen the exact foreground sequence only when focus can be held. Preserve the separate background result regardless.
