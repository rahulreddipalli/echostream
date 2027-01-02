"""Seeded, paired M6 experiments. Offline only. See delivery_model.py for units."""
import argparse
from math import ceil
from dataclasses import replace
from statistics import median
from pathlib import Path as File
from random import Random

from delivery_model import ARMS, MS, SECOND, Path, metrics, transmit, workload
from fold_replay import save_csv

PROFILES = ((60000/1001, 15, 1024), (60, 50, 1400), (90, 50, 1200),
            (120, 100, 1400))
SEEDS = {"explore": (7, 31), "confirm": (101, 137)}


def scenarios(seed, rate, size):
    # Hold phase independent of sender policy. Effective service excludes transit.
    rng = Random(seed+1000)
    start = 2*SECOND + rng.randrange(0, 250*MS)
    duration = rng.choice((55, 85, 120, 165))*MS
    normal = rate * 2
    end = start+duration
    # Fixed queue depth in bytes across all profiles, rounded up to packets.
    small = ceil(96*1024/size)
    yield Path("fast", ((0, 940),)), None, None
    yield Path("serial", ((0, normal),)), None, None
    yield Path("finite", ((0, normal),), small), None, None
    yield Path("saturated", ((0, rate),), small), None, None
    yield Path("step", ((0, normal), (start, rate//2), (end, normal)), small), None, end
    yield Path("blackout", ((0, normal), (start, 0), (end, normal))), None, end
    yield Path("host", ((0, normal),)), (start, duration), end
    yield Path("impaired", ((0, normal),)), None, end


def impairment(frames, end, period):
    # Same packet ordinals receive the same perturbation across sender arms.
    # Delay one packet, erase one, then erase a burst. No service capacity refund.
    base = sum(d+p for f in frames if f.ready < end-2*period for d, p in f.blocks)
    return {base: 3*period, base+1: None, **{base+k: None for k in range(14, 20)}}


def recovery(frames, done, period, end):
    """Start of first four successive post-event frames on time, in source order."""
    streak = 0
    if end is None:
        return None
    for i, (f, t) in enumerate(zip(frames, done)):
        if f.ready < end:
            continue
        if t is None or t > f.ready + period:
            streak = 0
            continue
        if streak and t <= done[i-1]:
            streak = 0
        streak += 1
        if streak == 4:
            return (done[i-3]-end)/MS
    return None


def compare(row, ref):
    if any(row[k] != ref[k] for k in ("frames", "packets", "data")):
        raise ValueError("unpaired workload")
    for k in ("on_time_pct", "p50_ms", "p95_ms", "gaps50", "missing", "recovery_ms"):
        row["delta_"+k] = None if None in (row[k], ref[k]) else row[k]-ref[k]
    return row


def paired(ref, times):
    if len(times) != len(ref):
        raise ValueError("mismatched frame identities")
    delta = sorted((b-a)/MS for a, b in zip(ref, times) if a is not None and b is not None)
    return dict(common=len(delta), common_median_ms=median(delta) if delta else None,
                common_p95_ms=delta[ceil(.95*len(delta))-1] if delta else None)


def sweep(seed, fps, rate, size, arms=ARMS):
    period = round(SECOND/fps)
    for link, stall, end in scenarios(seed, rate, size):
        frames = workload(seed, fps, rate, size, 6, stall)
        faults = impairment(frames, end, period) if link.name == "impaired" else None
        refs = {}
        for policy in arms:
            result = transmit(frames, size, link, policy, faults)
            for basis, times in (("data", result.done), ("ideal", result.ideal)):
                ref_times = refs.get(basis, (times, None))[0]
                row = dict(seed=seed, fps=round(fps, 6), mbps=rate, packet_bytes=size,
                           path=link.name, policy=policy.name, basis=basis,
                           **metrics(frames, replace(result, done=times), period),
                           recovery_ms=recovery(frames, times, period, end),
                           **paired(ref_times, times))
                refs.setdefault(basis, (times, row))
                yield compare(row, refs[basis][1])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=SEEDS)
    parser.add_argument("output", type=File)
    args = parser.parse_args()
    rows = [{k: round(v, 6) if isinstance(v, float) else v for k, v in row.items()}
            for seed in SEEDS[args.stage] for profile in PROFILES
            for row in sweep(seed, *profile)]
    save_csv(args.output, rows)


if __name__ == "__main__":
    main()
