# M8 · Controller release timing

**Keep the current behavior.** Forced button release can request unnecessary sleep on the UI thread. A test-only alternative removed the wait for old presses, but shortened the interval during which a polling game could see an input. It failed the no-missed-input requirement. No runtime edits, automated input or controller traffic.

## Scope and direct checks

* EchoActivity.dispatchKeyEvent routes through EchoEmbeddedStream. The session starts in preview. Connected gameplay enables button forwarding. Moving between input modes, pausing, switching controller mouse mode and teardown can trigger releaseInput. It cancels pending shortcuts, synthesizes ups from the held map, resets axes and suppresses subsequent physical ups. ControllerHandler.beginEchoControllerInputRelease changes controller mouse handling. It does not bypass the button duration check.
* ControllerHandler.handleButtonUp can return early for absent devices and remapped keys. For eligible keys it sleeps for the remainder of 25 ms using the difference between eventTime and downTime. The inherited guard makes otherwise instant buttons visible. A real up with 60 ms duration incurs no such wait. With an original, non-repeated down whose timestamps coincide, KeyEvent.changeAction preserves both timestamps. A synthetic up therefore still requests 25 ms **even after a 500 ms hold**. Four such keys can request 100 ms serially. This is a potential main-thread block at transitions. There is no evidence this caused streaming gaps.
* The [API 33 Robolectric checks](../client/android_engine/app/src/test/java/com/echostream/client/EchoHeldReleaseTest.java) confirm timestamp preservation for initial and repeated downs, a canceled pending shortcut and a separate quick-tap case. EchoControllerShortcut retains the original up timestamp after stretching an early 5 ms Start tap into a 45 ms dispatch pulse. The duration check would still request another 20 ms if reached. This is separate from synthetic release. Do not rewrite event timestamps in place because quick-menu and bumper logic use them too.
* The benchmark settings choice uses profiles and the fullscreen presentation surface. StreamBenchmarkPage does not activate the embedded gameplay input mode as the game launch flow does. A fullscreen Cyberpunk run cannot certify button handling.

## Falsification grid

Run [controller_release.py](../host/engine/tests/controller_release.py) with a scratch CSV destination. Test 1, 2, 4 or 8 simultaneous initial downs on a single controller, cancellation ages 0/5/24/25/26/40/100/500 ms, FIFO holds of 0/12/35/100 ms beginning at initial dispatch, and game polling at 30/59.94/60/90/120/144 Hz. Poll frequency is independent of video FPS and panel refresh. The candidate credits elapsed whole milliseconds after dispatch, minus one tick for quantization, against the original wait on forced initial buttons only. Repeats, natural ups and missing or wrong-session dispatch times retain their original behavior. No new scheduled work survives teardown.

Both client InputStream.c and host input.cpp stop merging when button masks change. The model preserves every edge, uses ideal 1 ms spacing at the sender and delivers delayed messages in order immediately on recovery. Actual sender timing uses truncated monotonic milliseconds plus a relative sleep only when required. OS scheduling, native queue draining, real transit, host injection and game event processing are unmeasured. A state-polling game with a random uniform phase sees a down of duration D ms with probability min(1, D × polls per second / 1000). Compare identical down instants in both arms. This is a phase fraction per key, not an estimated real-world miss rate. Games processing every edge need separate evaluation.

|Hold from initial dispatch|30 Hz|59.94 Hz|60 Hz|90 Hz|120 Hz|144 Hz|
|---|---:|---:|---:|---:|---:|---:|
|None|19|0|0|0|0|0|
|12 ms|23|19|19|0|0|0|
|35 ms|22|22|22|22|22|22|
|100 ms|15|15|15|15|15|15|

Each cell counts cases with any reduction in visible poll phases out of 32 key-count/age pairs. The candidate never increased requested sleep, retained ≥25 ms local pulses and saved 25 ms per initial held key at ages ≥100 ms. Yet **302 of 768** scenarios lost some poll opportunities. At 100 ms of hold and cancellation a single press and its accelerated release can reach the host together. The baseline leaves 25 ms of visible state after recovery. No observed loss at 500 ms in this bounded model establishes a safe threshold under longer stalls.

## Follow-up

Measure forced versus natural wait exposure separately with aggregate counts only, including transitions, multiple controllers, repeated buttons, shortcut cancellation, loss of focus and reconnects. Never record actual keys. Verify sender and host edge conservation and the time states are visible to a polling application. Evaluate whether preserving the existing release times while moving waits away from the UI is worthwhile. Require ordering across new downs, axis updates, focus, controller reassignment and session shutdown. Never rely on a delayed cleanup callback after disconnect. Retain the physical input-to-photon gate.
