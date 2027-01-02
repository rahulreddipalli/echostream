# Could a whole sequence move earlier without hurting cadence?

**2 January 2027 · Stop this approach at replay.** Even choosing the most favourable sequences with knowledge of the future failed the 0.5 ms screen on all nine primary fixed 1.1 trials. Moving multiple frames together helps more than an isolated move, but the cadence boundary cost remains. No timing change.

## Ceiling under a fixed schedule

The [local cost analysis](m5-local-cost.md) found that waiting beyond a free slot accounts for the extra mean post-decode delay in three high-supply wired comparisons. One isolated earlier picture could disturb both its neighbours. What if a whole run moved earlier together?

* From the [79 archives](m5-sequence-slots.csv), retain 55 Adaptive trials at a steady 120 Hz panel and 60 FPS stream. Keep eight Balanced and 16 Adaptive fractional or 1:1 runs explicitly out of scope. The spacing guard assumes an integer ratio of at least two, within 0.2%. There are no other supported multiples in this hardware set.
* Only attempt a one-refresh advance if the original projected earliest slot, deadline, readiness plus margin, submission timestamp and observed presentation allow it. Use a single matched SurfaceView. Break the chain on missing identities, unobserved spans, unmatched intermediate presentations, out-of-order submission, explicit fallback, ambiguous stages, more than a tenth of a refresh disagreement with integral spacing or a target error above half a refresh.
* Move consecutive eligible frames earlier by exactly one refresh each. The internal intervals stay intact. The left boundary becomes one slot shorter and the right one slot longer. Require positive spacing, no increase in the maximum and no increase in total absolute error from ideal spacing across the two boundaries. Enforce each constraint on **both** the intended and observed display grids. Additionally score a strict variant requiring the worst of the two boundary gaps to shrink on both grids.
* The [dynamic programme](../host/engine/tests/sequence_slots.py) chooses the most moved frames, breaking ties in favour of fewer sequences. End each run at a fixed neighbour, with at least one unmoved frame before another run. Unobserved boundaries and both ends of a trial stay fixed. Repeat with each move restricted to one frame. This is an optimistic ceiling **under these constraints**, with unchanged arrival, decode, release timing, slot eligibility, compositor error and later decisions. An earlier assignment could change future observations. The spacing test does not capture the location or perceptual cost of a short interval.

## Results

Mean opportunity per run is the number of shifted frames times the refresh period divided by all matched presentations. Numbers below are milliseconds. Each number is one run. Trials without a valid chain remain in the denominator for their scored run through the unshifted matches.

|Fixed 1.1 group|First|Second|Third|
|---|---:|---:|---:|
|M4.10 Ethernet M3.1, game cap 120|0.399|0.372|0.381|
|M4.10 Ethernet M2, game cap 120|0.258|0.205|0.186|
|M4.10 Wi-Fi M3.1, game cap 120|0.323|pending|pending|
|M4.9 Wi-Fi|0.407|0.301|0.241|
|M4.9E Ethernet|0.080|0.069|0.156|

Of 210,524 matched presentations, 209,922 passed individual timing checks and 83,273 had nominal time to move. Only 1,000 frames could move in the optimal isolated plan. Allowing sequences moved 6,953 in 996 runs of frames. **Zero** qualified under the strict test. Six trials exceeded 0.5 ms. Five were M4.10 M3.1 at game cap 60 and one was M4.9E C. This does not support selecting an operating regime after seeing the results. Preserve cadence and separate source supply from the panel-to-video ratio in future work.

Reproduce with `python host/engine/tests/sequence_slots.py M410_ROOT M49_ROOT M49E_ROOT output.csv`. The [tests](../host/engine/tests/test_sequence_slots.py) compare the recurrence to exhaustive enumeration on 10,000 small schedules and check synthetic deadline, grid, separation, fallback and missing-observation cases. No input-latency or physical presentation claim.
