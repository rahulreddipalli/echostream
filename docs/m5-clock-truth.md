# M5.1 · Passive clock checks

**2 January 2027 · Offline validation.** Keep playback independent of clock synchronisation. A correctly signalled lifecycle change prevented stale results in the replay. A small reported uncertainty alone did not establish accuracy. Leave active steering disabled.

## What the sampler observes

[Android](../client/android_engine/app/src/main/java/com/echostream/client/EchoEmbeddedStream.java) schedules a traced session's sampler with a one-second delay after completion. [NvHTTP](../client/android_engine/app/src/main/java/com/limelight/nvstream/http/NvHTTP.java) uses the pinned HTTPS connection and records request-header start and response-header end. The [host](../host/engine/native/src/nvhttp.cpp) stamps the trace-clock handler. These are application events. Body parsing, queuing and publication may add time before a consumer can use the sample. Archive qualification at response-header end is optimistic about availability.

The [four timestamps](https://www.rfc-editor.org/rfc/rfc5905#section-8) constrain client minus host offset to an interval when transit is nonnegative. Expand bounds by 500 ppm for elapsed time, intersect eligible exchanges, reject invalid or >250 ms exchanges, require two samples within five seconds and restart on conflicts. Midpoint accuracy depends on asymmetry. The reported drift interval estimates average change between two separated observations. It cannot forecast instantaneous skew after a rate reversal.

The [generation-aware diagnostic](../host/engine/tests/clock_epoch.py) tags each request at dispatch. Only the lifecycle owner can invalidate a generation. Old callbacks, prior requests arriving late and queries against the wrong generation cannot revive earlier evidence. A 16-sample limit forces requalification if dispatch unexpectedly floods. This is a Python reference for an observer. It changes neither endpoint, pairing, timing nor session state. A future observer must independently verify which lifecycle events invalidate the two clocks, record actual sample availability, and track missing observations and resets. It must never block video.

## Truth and failure cases

[All 648 rows](m5-clock-truth.csv) cover 18 scenarios at 60000/1001, 90 and 120 queries/s for 36 seconds, with exploration seeds 11 and 29 and confirmation seeds 83 and 149. Each query rate samples the same generated exchanges. These are correlated checks of arithmetic and state, not independent measurements of hardware. The [simulation](../host/engine/tests/clock_truth.py) includes positive and negative boundary drift, a slope reversal, asymmetric transit, jitter, lost and delayed exchanges, expiry, late callback order, and signalled and unsignalled steps. The offline comparator can use observations from either side of a query. Both causal methods must wait until callback delivery. The generation-aware variant additionally receives the explicit lifecycle event when one is specified.

In the 14 cases inside the stated envelope, the generation-aware variant covered truth for every returned interval. Exploration returned 253,098 of 272,104 queries and confirmation returned 253,697 of 272,104. After signalled changes, no estimate appeared before two new valid exchanges. Requalification took at most 1.77 s with ordinary publication and 2.62 s including an artificial 850 ms callback delay. The observed average drift was within every reported final interval for these cases.

| Confirmation test | Finding |
|---|---|
| Signalled ±30 ms step | The causal comparator without a reset gave 371 false narrow intervals per direction. The generation-aware variant gave zero. |
| Same positive step without a signal | Both causal variants returned 371 false narrow intervals. The longest streak lasted about 751 ms. |
| Delayed callback across the change | The unguarded comparator returned 830 false intervals including 556 narrow ones. Rejecting old callbacks and invalidating the generation prevented them. |
| Reverse-path asymmetry | Worst per-run P95 absolute midpoint error reached 6.64 ms despite full containment whenever estimated. |
| 650 ppm beyond the model | 8,568 of 12,898 returned intervals excluded truth. All of these had half-width ≤1 ms. |
| 1,400 ppm beyond the model | The causal estimator abstained throughout. This provides no usable coverage. |
| Both client stamps biased by 2 ms | All 18,848 returned intervals missed truth despite half-width ≤1 ms. A consistent bias is not identified by RTT filtering. |

Narrow means half-width ≤1 ms, an analysis threshold. Longest streak multiplies the consecutive false count by the query period. An available estimate before a generation has seen two valid callbacks counts as unqualified even if it happens to contain truth. Blanks represent absent estimates or inapplicable measures. The synthetic estimator uses generated true time only to schedule events and score results. No oracle supplies an offset to either causal method.

## Decision

Retain explicit lifecycle invalidation and per-request generation tagging for a future passive implementation. The tests meet the predeclared three-second recovery target for these specific signalled changes. They also falsify a general claim that low measured half-width guarantees reliable timing. Any delay near those uncertainties remains unresolved. Test stamp origin, suspend, callback availability, both links, observer overhead and blind steps on device before relying on cross-machine estimates. Continue local slot analysis independently.

Reproduce with `python host/engine/tests/clock_truth.py explore explore.csv` and repeat with `confirm confirm.csv`. Prepend the stage column when combining. Run `python -m unittest discover -s host/engine/tests`. The [Fold archive](fold5-offline-replay.md#passive-timing) has no ground-truth clock.
