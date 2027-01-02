# M3 · Separating capture pickup and encoder rejection

**Decision.** Keep M2 as the gameplay control. Test short output intervals before treating recovered throughput as a win. The strongest new lead is the interaction of the encoder guard with recovery after a late capture. A late pickup followed by a closely spaced one can restore fresh FPS while feeding the network an extra burst. This experiment does not establish whether those bursts worsen real Wi-Fi or presentation.

## Method

The [offline C++ model](../host/engine/tests/capture_replay.cpp) uses the production capture_schedule header through learning, arrival, surplus, smoothing and resets. It models the one-slot WGC pending picture and the separate replaceable encoder handoff. Each workload is identical across all eight selection and rejection combinations. Assertions verify accounting, ordering, exact matching supply, static resets, surplus learning, a replacement tie, encoder contention and rejection.

* M2 approximates grouped polls with a restart after a blocked arrival. M3.1 uses that model during learning and the production scheduler's decisions thereafter.
* Immediate takes every available picture. Bounded allows up to a quarter period of credit and requires at least three quarters of a period between pickups.
* Suffix 0 keeps early rejection. Suffix 1 bypasses it. For M3.1, bypass applies only after learning, as in the current code. The M2 control is m2_0. Immediate without rejection is a deliberately unsafe upper bound.
* The clock proxy is pickup, as discussed in the [timestamp audit](m3-capture-authority.md). Causal event simulation uses the newest eligible image at each pickup and encoder pop. A modeled callback is the start of the age measurement. No estimation of physical input or display latency.

Each split has 720 paired scenarios. Two seeds × nine stream rates (23.976, 30, 59.94, 60, 90, 119.88, 120, 144 and 240) × ten supply patterns × four pressure profiles. Pressure covers light relative costs, recurring wake and copy delays, periodic encoder saturation, and absolute millisecond costs. The last profile and fixed 144 and 60000/1001 FPS producers were added before holdout to avoid purely scale-invariant tests. Score 768 target periods after 64 warmup periods. Whole-session replacement and rejection counts additionally include warmup and drain.

The [scorer](../host/engine/tests/capture_replay_score.py) requires at least 0.10 periods better median output age or one percentage point more fresh frames per target opportunity. Allow at most a 0.5 point fresh loss, 0.10 periods worse age P95 or interval P99, 0.5 points more intervals over 1.5 periods, 10% more copies and output up to 101% of the requested rate. Copy count is a work proxy. It does not measure energy.

## Held-out results

[All summary rows](m3-simulation.csv) preserve both splits and each supply and pressure subset. Counts are paired synthetic cases. The regular traces and relative cost profiles repeat structure across rates and seeds. They are not independent statistical evidence.

|Selection|Guard|Primary passes / 720|More long gaps|Worse age P95|Excess copies|Passes with more short intervals|
|---|---|---:|---:|---:|---:|---:|
|M2|Bypass|77|0|0|0|77|
|M3.1|On|34|162|38|0|12|
|M3.1|Scheduled bypass|142|90|38|0|142|
|Immediate|On|24|274|0|432|8|
|Immediate|Bypass|66|36|12|432|66|
|Bounded|On|44|273|132|0|26|
|Bounded|Bypass|153|95|132|0|65|

The discovery prediction held. Variable supply increased the long-gap proportion beyond tolerance in 72/72 held-out M3.1 scheduled-bypass cases and 69/72 bounded-bypass cases. Bypassing rejection alone on M2 passed every primary safety margin but provided a worthwhile improvement in only 77 cases, 57 under recurring wake and copy delays and 20 with absolute costs.

**Post-hoc check.** Count intervals below 0.75 periods. A rise over 0.5 percentage points occurred in every primary pass for M2 and M3.1 with bypass. All 210 original aggregate rows were unchanged when the columns were added. This observation needs a new holdout. Compression is not itself a visible hitch. The receiver may absorb it, or a bottleneck may accumulate a queue. Follow the bytes through that queue before proposing an actuator.

**Limits.** There are no retransmissions, static repeat frames, reference dependencies, shared GPU contention, audio, decoding or display model here. The static scenario tests restart after an empty mailbox. All counted outputs are unique callback identities, not proof of distinct game renders. WGC callbacks lost prior to the lock remain outside the model.

## Reproduce

From host/engine/tests with assertions enabled, run the binary without arguments for checks or pass the seeds for the full sweep.

```sh
g++ -std=c++20 -O2 -Wall -Wextra -Werror -pedantic capture_replay.cpp -o capture-replay
./capture-replay 7 31 > screen.csv
./capture-replay 113 193 > holdout.csv
python capture_replay_score.py summary.csv screen.csv holdout.csv
```
