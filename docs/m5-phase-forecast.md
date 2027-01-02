# M5.2 · Short-window phase predictability

**2 January 2027 · Passive analysis. Keep phase steering off.** No Adaptive trial reached both 80% prediction accuracy within one eighth of a display refresh and 20% coverage. On Wi-Fi, the predeclared confidence test selected just 246 of 136,828 decisions. Prioritise gameplay parity, source selection and burst recovery before a live phase experiment. The results do not rule out a different predictor or shorter horizon.

## Measurement

The [per-trial results](fold5-phase-forecast.csv) use the same 79 diagnostic trials as the [slot replay](m5-slot-screen.md). The 71 Adaptive runs contain 315,920 decisions. The eight Balanced runs lack comparable decision timestamps. No run in this set tests a second phone or a different physical display period. These are observations from the capped workload. Keep link, stream rate and policy separate when interpreting them.

The [replay](../host/engine/tests/phase_replay.py) estimates readiness phase from the projected deadline minus local ready time (stages 23 and 28) modulo the observed display period. The deadline is projected from the selected slot. Subtracting whole refreshes cancels out on this grid. The result still depends on the quality of the platform forecast. It measures neither host phase nor actual latch. To remove deterministic fractional progression, add the fractional part of display Hz divided by stream FPS for each successive frame ID, wrapping after a full turn. A fixed offset from the starting ID does not affect the distance score.

Every 250 ms, use only decisions stamped before that boundary. The first second is warm-up. Require at least 80% of one nominal stream second within the trailing second and a circular resultant length of at least 0.70. Freeze the circular mean for the next 250 ms. Count a hit within ±0.125 refresh, about 1.04 ms at 120 Hz. The last observation and a later exploratory midpoint of the densest quarter-circle arc are comparison forecasts on identical samples. A uniformly random angle would have 25% expected accuracy.

Clear training and invalidate the outstanding prediction on an ID break, nonincreasing readiness, gap over 1.75 stream periods, marked fallback, invalid decision or grid change. Missing outcomes count against coverage. Keep the active time fraction, scored decision fraction, aborted forecasts, and fraction of windows with both sufficient observations and enough hits. No future compositor outcome or clock exchange enters a prediction. The archive supplies one stable measured display period per trial. A future implementation would need contemporaneous refresh and lifecycle inputs.

## Results by link and rate

Percentages pool decisions within each row. The first three prediction scores are conditional on activation. The last column is a retrospective check of windows, including inactive windows. Blank prediction scores mean the gate never opened.

| Link | FPS | Selected / decisions | Coverage | Mean hits | Last hits | Densest arc hits | Best possible good windows |
|---|---:|---:|---:|---:|---:|---:|---:|
| Wi-Fi | 60 | 134 / 84,250 | 0.16% | 47.01% | 32.09% | 51.49% | 251 / 5,667 |
| Wi-Fi | 90 | 0 / 23,044 | 0% | — | — | — | 1 / 1,030 |
| Wi-Fi | 120 | 112 / 29,534 | 0.38% | 65.18% | 48.21% | 66.07% | 41 / 1,031 |
| Ethernet | 60 | 22,374 / 126,444 | 17.69% | 63.69% | 52.18% | 63.62% | 2,814 / 8,500 |
| Ethernet | 90 | 402 / 23,028 | 1.75% | 61.69% | 45.52% | 60.20% | 43 / 1,032 |
| Ethernet | 120 | 4,854 / 29,620 | 16.39% | 70.15% | 62.57% | 69.41% | 396 / 1,032 |

The gated mean reached 18,040 hits in 27,876 predictions. It beat the last observation on the pooled subset but covered only 8.82% of all Adaptive decisions. Removing just the concentration requirement raised coverage to 69.02% with 49.22% accuracy. Of trials active at least 20% of the time, the best circular mean accuracy was 70.26%. No wireless trial was active for even 2% of the session. A narrow selection can make the conditional score look better while leaving most interruptions untouched.

**Falsifier.** After scoring each window, give a hypothetical estimator all the future phases and let it choose the best single angle independently. A good window requires ≥80% of nominal observations and ≥80% of observed phases inside one quarter-circle arc. Include the final partial interval with a prorated observation requirement. This favours the hypothetical estimator, including across resets. It achieved 293/7,728 wireless windows and 3,253/10,564 wired windows. This bounds one constant-angle success criterion at the chosen window alignment. It does not bound arbitrary per-frame prediction, controlled phase shifts, different horizons or actual latency savings.

The selected Wi-Fi forecasts produced just one good window. The wired baseline leaves room for a future stable-regime test. Establish genuine host pickup choices, clean frame identity, live parity and enough measured coverage first. Test signal persistence with uncapped variable supply, real gameplay and more devices. Keep the [clock uncertainty](m5-clock-truth.md) and the post-stall [delivery findings](fold5-offline-replay.md#original-packets-and-catch-up) distinct from local phase.

## Reproduce

Run `python host/engine/tests/phase_replay.py --m410 M410_ARCHIVE --m49 M49_ARCHIVE --m49e M49E_ARCHIVE OUTPUT.csv`. The command cross-checks against `docs/fold5-slot-screen.csv`. Run `python -m unittest discover -s host/engine/tests`. Synthetic tests include rational and fractional rates, window wrap, future phase jumps, missing IDs, display transitions, malformed traces and a brute-force check of the retrospective bound.
