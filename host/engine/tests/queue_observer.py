"""Passive recovery-screen replay. Reads client timestamps only. Never polls a codec."""
import argparse
from collections import Counter
import json
from pathlib import Path

from compression_outcomes import disposition
from fold_replay import runs, save_csv
from host_compression import SECOND
from trace_report import read_trace


def observed(rows, begin, end):
    """Duplicates cannot prove the identity of a successor."""
    events = {}
    for row in rows:
        stage, t = int(row["stage"]), int(row["time_ns"])
        if stage not in (2, 4, 5, 6, 7, 21) or not begin <= t < end:
            continue
        f = int(row["frame"])
        frame = events.setdefault(f, {})
        frame[stage] = t if stage not in frame else None
    return {f:{k:t for k,t in e.items() if t is not None} for f,e in events.items()}


def recent_gap(client, f, now, period):
    times = [client.get(i, {}).get(2) for i in range(f-4, f+1)]
    if None in times or times[-1] > now:
        return "unknown"
    intervals = [b-a for a,b in zip(times,times[1:])]
    if min(intervals) < 0:
        return "unknown"
    return "recovery" if max(intervals) >= 2*period else "other"


def score(client, period, display):
    if period <= 0 or display <= 0:
        raise ValueError("invalid timing")
    groups = {(h,d):Counter() for h in ("recovery","other","unknown") for d in ("render","discard")}
    for f,ev in client.items():
        dec = disposition(ev)
        if dec is None:
            continue
        now = ev[5]
        nxt = client.get(f+1, {})
        c = groups[recent_gap(client,f,now,period), "discard" if dec else "render"]
        c["decisions"] += 1
        queued = nxt.get(21)
        if queued is None:
            c["queue_missing"] += 1
        active = queued is not None and queued <= now
        c["active"] += active
        if 5 not in nxt or nxt[5] < now:
            c["unscored"] += 1
            c["active_unscored"] += active
            continue
        dt = nxt[5]-now
        c["fast"] += 4*dt <= display
        c["active_fast"] += active and 4*dt <= display
        c["very_fast"] += 10*dt <= display
        c["active_very_fast"] += active and 10*dt <= display
    keys = ("decisions","queue_missing","active","unscored","active_unscored",
            "fast","active_fast","very_fast","active_very_fast")
    for (history,decision), counts in groups.items():
        yield dict(history=history, decision=decision, **{k:counts[k] for k in keys})


def replay(cohort, root):
    for trial, link, folder, config in runs(cohort, root):
        trace, = folder.glob("*-android-[0-9]*[0-9].csv")
        snapshot, = folder.glob("*-compositor.json")
        meta, rows = read_trace(trace)
        rid = meta["run_id"]
        if (not trace.stem.endswith("-"+rid) or snapshot.stem != "benchmark-"+rid+"-compositor"
                or meta["requested_workload"] != "cyberpunk"):
            raise ValueError("inconsistent archive")
        begin, end = (int(meta[k]) for k in ("benchmark_start_ns","benchmark_end_ns"))
        sample = json.loads(snapshot.read_text(encoding="utf-8"))
        periods = {s["period_ns"] for s in sample["samples"]
                   if any(begin <= r[1] <= end for r in s["frames"])}
        if len(periods) != 1 or min(periods) <= 0:
            raise ValueError(f"{trial}: incompatible display periods")
        display, = periods
        client = observed(rows, begin, end)
        for row in score(client, SECOND/float(meta["requested_fps"]), display):
            yield dict(cohort=cohort, trial=trial, link=link, fps=meta["requested_fps"],
                       display_ns=display, pacing=meta["pacing"], client_loss=meta["dropped"], **row)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("m410", "m49", "m49e", "output"):
        parser.add_argument(name,type=Path)
    args = parser.parse_args()
    save_csv(args.output, [r for name in ("m410","m49","m49e") for r in replay(name,getattr(args,name))])
