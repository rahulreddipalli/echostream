# M8 · Audio delivery evidence

**Local observer only.** The Android embedded benchmark opts in with the boolean launch extra `echo.benchmarkAudio` when tracing. Omit it to disable. No new thresholds, packet duration selection, retries, buffer choices or audio rendering policy. The normal player and previous two-argument renderer constructor do not collect these counters. No sample content or route identity is retained.

## Playback path

* SdpGenerator.c requests 5 ms packets normally. For the non-HQ branch a slow decoder or a client accepting arbitrary duration below 5,000 kbps can select 10 ms. AudioStream.c configures 48 samples per millisecond per channel. JNI BridgeAudioRendererCallbacks accepts arbitrary durations and runs through the audio decode queue. Only positive Opus decode results reach the Java renderer. The JNI array is sized for a complete block. Java cannot distinguish concealment or an unexpectedly short decode from its length.
* AndroidAudioRenderer tries small and large buffers in low-latency and then standard mode. Audio effects and native sample-rate mismatch can skip low latency. The requested flag on the winning attempt does not establish the actual AudioTrack mode.
* LiGetPendingAudioDuration scales pending queue items by packet duration. At 40 ms or more the existing renderer skips the current callback. Below 40 it calls blocking AudioTrack.write. Native queue length excludes AudioTrack, system mixer and device output. It cannot bound absolute response or measure A/V alignment.
* The new observer reuses the branch input and write return. It collects scalar counters with one decoder writer, without per-callback allocations, clock reads or new platform calls on that path. Setup reads supported track properties. Cleanup samples underruns after pause and before flush, after native receive/decode join. Session export reads completed counters after connection stop. Unsupported probes or a decreasing counter leave the relevant delta absent.

## Reading a trace

The raw benchmark report has camelCase keys and Android CSV has allowlisted snake_case fields. Both Python reports expose an `audio_evidence` object for the entire connection, including warm-up and teardown. Historical absence is unavailable. No setup, incomplete cleanup, invalid counters and no callbacks are distinct from a clean observation. Complete denotes observed accounting only. No completeness guarantee for the network, Opus decoding, physical output or benchmark scene.

* Requested and observed buffer sizes use PCM frames. Divide by sample rate for duration. The observed buffer size is a configuration, not current occupancy. Keep platform performance mode and requested low latency separate.
* Count skips, distinct skip bursts, longest and trailing skip sequences, plus zero/partial writes and negative errors. A non-skipped callback ends a skip burst even if the write failed. Divide accepted interleaved shorts by channels. Unwritten PCM time represents offered buffer content minus accepted frames. It excludes upstream loss and is not an audible gap estimate.
* Compare channel count and packet duration to a validated [host negotiation snapshot](m7-rate-envelope.md) when present. A mismatch stays visible alongside the observed counters. Include absolute end underruns and the delta since the post-play snapshot separately when supported.

## Validation still needed

Unit tests cover conversion, fallback visibility, absent probes, interrupted and invalid observations, burst segmentation and incomplete writes. The Python reader enumerates all 512 nine-callback skip patterns. Wired and Wi-Fi archive replays both exposed historical audio evidence as unavailable.

For hardware, alternate observer off/on with identical selected quality, audio effects, pacing and playback path. Test 5/10 ms packet modes, stereo/surround, the device speaker, wired and Bluetooth routes, including transitions, reconnect, impaired Wi-Fi and matched Ethernet. Measure instrumentation overhead, startup/stop and sustained stability. Correlate an external synchronized sound and visible action against audio capture and optical evidence. The counters cannot identify which video incident coincided with an audio problem. Do not change the audio buffer from this evidence alone.
