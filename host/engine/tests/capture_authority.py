"""M3 full-session selection audit. No timestamps here drive the live player."""
import argparse
import csv
from pathlib import Path
from fractions import Fraction

from fold_replay import runs, save_csv

NS = 1_000_000_000
WGC = 10_000_000


def qpc_ns(counter, frequency):
    if frequency <= 0:
        raise ValueError("invalid frequency")
    return (1 if counter >= 0 else -1) * (abs(counter) * NS // frequency)


def wgc_age_ns(counter, timestamp, frequency):
    return qpc_ns(counter, frequency) - timestamp * (NS // WGC)


def legacy_ns(delta, frequency):
    # Mathematical scale of misc.cpp, ignoring sub-ns floating point error.
    return (1 if delta >= 0 else -1) * (abs(delta) * frequency // NS)


def variation_step(expected, timestamp, period, bypass):
    """Mirror the two asymmetric boundaries in video.cpp, on a supplied clock."""
    if period <= 0:
        raise ValueError("invalid interval")
    if expected is None:
        return True, timestamp + period
    diff = timestamp - expected
    threshold = period // 4
    if diff < -threshold and not bypass:
        return False, expected
    anchor = expected if -threshold <= diff < threshold else timestamp
    return True, anchor + period


def read(path):
    frames, rejected = {}, []
    with path.open(encoding="utf-8-sig", newline="") as src:
        meta = dict(piece.split("=", 1) for piece in src.readline().strip().split(",") if "=" in piece)
        if next(src).strip() != "time_ns,frame,stage,value":
            raise ValueError("unknown host schema")
        for time, frame, stage, value in csv.reader(src):
            if stage == "23":
                rejected.append(int(value))
            if stage not in ("1", "18", "19", "20", "3", "4"):
                continue
            events = frames.setdefault(int(frame), {})
            if stage in events:
                raise ValueError("duplicate stage")
            events[stage] = int(time), int(value)
    return meta, frames, rejected


def screen(frames, period):
    samples = incomplete = discontinuity = 0
    age, pending, conversion, backlog = [], [], [], []
    marks = ("pickup", "dequeue", "source")
    lanes = [clock + suffix for clock in marks for suffix in ("_guard", "_bypass")]
    decisions = {key: set() for key in lanes}
    expected = dict.fromkeys(lanes)
    previous = None
    last_ready = None
    modes = [0] * 4
    overwritten = future = 0
    for fid, events in sorted(frames.items()):
        if not all(key in events for key in ("1", "18", "19", "20")):
            incomplete += 1
            previous = None
            last_ready = None
            continue
        source, seq = events["18"]
        arrival, replaced = events["19"]
        pickup, policy = events["20"]
        dequeue = events["1"][0]
        if policy not in range(4) or not arrival <= pickup <= dequeue or replaced < 0:
            raise ValueError("invalid pickup")
        if previous is not None and (fid != previous[0] + 1 or seq != previous[1] + replaced + 1):
            discontinuity += 1
            previous = None
        if previous is None:
            expected = dict.fromkeys(lanes)
        elif last_ready is not None:
            backlog.append(max(0, last_ready - pickup))
        previous = fid, seq
        last_ready = events.get("4", (None,))[0]
        modes[policy] += 1
        future += source > arrival
        overwritten += replaced
        age.append(pickup - arrival)
        pending.append(dequeue - pickup)
        if "3" in events:
            conversion.append(events["3"][0] - dequeue)
        samples += 1
        for clock, stamp in zip(marks, (pickup, dequeue, source)):
            for suffix in ("_guard", "_bypass"):
                key = clock + suffix
                ok, expected[key] = variation_step(expected[key], stamp, period,
                                                   policy != 0 and suffix == "_bypass")
                if not ok:
                    decisions[key].add(fid)
    if not samples:
        raise ValueError("no complete accepted samples")
    result = dict(samples=samples, incomplete=incomplete, discontinuities=discontinuity,
                  replaced=overwritten, source_after_callback=future,
                  learning=modes[0], arrival=modes[1], surplus=modes[2], smoothing=modes[3],
                  prior_bitstream_pending=sum(x > 0 for x in backlog), prior_comparable=len(backlog))
    for name, values in (("arrival_pickup", age), ("pickup_dequeue", pending),
                         ("dequeue_encode", conversion), ("prior_overlap", backlog)):
        values.sort()
        for p in (50, 95, 99):
            result[f"{name}_p{p}_ms"] = round(values[(len(values)*p-1)//100]/1e6, 4) if values else None
    for lane, ids in decisions.items():
        result[lane + "_rejects"] = len(ids)
    for clock in ("source", "dequeue"):
        result[clock + "_vs_pickup_guard"] = len(decisions[clock + "_guard"] ^ decisions["pickup_guard"])
    return result


def replay(root):
    for trial, link, folder, config in runs("m410", root):
        files = [f for f in folder.glob("host-benchmark-*.csv") if not f.name.endswith("-source.csv")]
        if len(files) != 1:
            raise ValueError(f"{trial} ambiguous host trace")
        meta, frames, rejects = read(files[0])
        fps = Fraction(config["fps"])
        if (int(meta["loss"]) != int(config["host_loss"]) or
                Fraction(meta["framerate"]) != fps or fps <= 0):
            raise ValueError(f"{trial} invalid trace or rate")
        yield dict(trial=trial, link=link, build=config["build"], cap=config["cap"],
                   capture=config["capture"], lead=config["policy"], host_loss=int(meta["loss"]),
                   actual_rejects=len(rejects),
                   **screen(frames, NS // fps))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("csv", type=Path)
    args = parser.parse_args()
    rows = list(replay(args.root))
    save_csv(args.csv, rows)
    print(len(rows), "runs", sum(r["samples"] for r in rows), "samples")
