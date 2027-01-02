# Does a fresh capture survive the link?

**Decision on 2 January.** Keep the existing gameplay path. Additional pictures from the experimental pickup and bypass combination can be real at capture and still arrive closely spaced or incur extra packet loss. Do not infer improved play from an increase in encoded FPS. Require paired uncapped gameplay, actual receiver timing, presentation and resource cost before considering a change.

## Paired synthetic experiment

Reuse the [scheduler harness](m3-simulation.md) with the [grouped sender and FIFO](m6-fifo.md). Each split has 48 cases per arm per link. Cross equal, surplus, changing and bursty supply with ordinary, wake/copy pressure and encoder pressure. Pair 30, 59.94, 90 and 120 FPS with 12, 30, 55 and 90 Mbps of nominal video demand respectively. These rate pairs cannot isolate a bitrate effect. M2 with the guard enabled is the reference. Compare bypass alone, M3.1 selection alone and both. The latter bypasses only after learning. No adaptive network action.

The input to the packet model is encoder output time. Size follows callback time bins so skipping one frame does not shift every subsequent picture's complexity. Use 1,408-byte shards, about 20% parity rounded up with two minimum per block and up to four blocks. The generator includes periodic larger frames. Clean service is 1 Gbps. Tight service offers 1.12× nominal including parity with two nominal frames of queue. Variable offers 1.65× falling to 0.53× for six periods every 127 with three frames of queue. Stop holds all packets for 48 ms every 127 periods, otherwise offers 2× with unlimited queue. All arms see identical service by time. These are stressors, not calibrated radio models.

Warm 64 periods, then score 768 by emitted time and allow drain. Count unique complete systematic pictures per target opportunity. Missing systematic packets and optimistic parity-threshold failures are separate. Packet drops include warmup. Goodput counts complete payload only. First and last are delays from output. Age spans callback to last systematic and gaps are between completions, in stream periods. Survivor timing can flatter arms with higher losses. Short means below 0.75 periods and long means above 1.5. The [summary](m3-m6-coupled.csv) gives medians of paired differences and counts of flags by split. No decoder, actual repair, audio contention, thermal behaviour or visible smoothness is modeled.

Require 0.10 periods lower median age or 1 percentage point higher complete yield. Reject over 0.5 points lower yield, 0.10 periods worse age P95 or gap P99, 0.5 points more short gaps, any additional losses on any of the three measures, or output above 101% of target. This is a screening rule. A short gap alone does not establish a visible hitch.

|M3.1 with bypass, held-out seed 673|Primary benefit / 48|More short gaps|More losses|Pass|
|---|---:|---:|---:|---:|
|Clean|24|28|0|0|
|Tight|21|30|36|0|
|Variable|24|29|39|0|
|Stop|24|28|0|0|

Ignoring the short-gap guard restores 20 clean passes but zero tight or variable passes for that arm on 673. All 21 tight primary wins and 23 of 24 variable wins incur extra losses. With selection alone the four clean passes in each split are equal supply with wake/copy pressure. None pass tight or variable. No alternative clears all four paths in any case across seeds 251 and 673. Repetition across rates can reflect scaled versions of the same stimulus. More emitted pictures also create more total traffic. These results cannot separate that load increase from compressed timing.

## Reproduce offline

From host/engine/tests using a scratch directory for generated files, example for PowerShell 7.4+:

```powershell
g++ -std=c++20 -O2 -Wall -Wextra -Werror -pedantic capture_replay.cpp -o "$scratch/replay.exe"
foreach ($seed in 251,673) { & "$scratch/replay.exe" --delivery $seed > "$scratch/$seed.csv" }
python capture_delivery.py "$scratch/251.csv" "$scratch/673.csv" "$scratch/results.csv"
python capture_delivery_score.py "$scratch/results.csv" "$scratch/summary.csv"
python -m unittest test_capture_delivery
```
