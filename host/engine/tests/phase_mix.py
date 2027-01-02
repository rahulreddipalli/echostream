"""Offline decoder-output phase relative to the last observed prior presentation."""
import argparse
from bisect import bisect_right
from collections import Counter
import json
from pathlib import Path

from fold_replay import runs, save_csv
from presentation_report import summarize
from slot_replay import MS, parsed
from trace_report import read_trace


def points(meta,rows,display):
    periods = display["display_refresh_periods_ns"]
    if (len(periods) != 1 or periods[0] <= 0 or display["presentation_layer_count"] != 1
            or meta["renderer"] != "surface_view"):
        raise ValueError("need one stable SurfaceView")
    period = periods[0]
    begin, end = int(meta["benchmark_start_ns"]), int(meta["benchmark_end_ns"])
    events, ambiguous = parsed(rows, begin, end)
    spans = display["unobservedSpans"]
    history = display["presentations"]
    if not history or any(x >= y for x,y in zip(history,history[1:])):
        raise ValueError("invalid presentation history")
    shown = display["matchedPresentations"]
    if not shown:
        raise ValueError("missing matches")
    for f,t in shown.items():
        row = dict(phase=None, latency_ms=None, prior_age_ms=None, grid_error_ms=None)
        e = events.get(f,{})
        if f in ambiguous or 7 in e or not (begin <= e.get(5,0) <= e.get(6,0) <= t < end):
            yield dict(status="invalid_chain",**row)
            continue
        ready = e[5]
        row["latency_ms"] = (t-ready)/MS
        i = bisect_right(history,ready)
        if not i or history[i-1] >= t:
            yield dict(status="no_prior",**row)
            continue
        prior = history[i-1]
        elapsed = ready-prior
        row["prior_age_ms"] = elapsed/MS
        if any(a < t and b > prior for a,b in spans):
            yield dict(status="unobserved",**row)
            continue
        if elapsed > 6*period:
            yield dict(status="old_prior",**row)
            continue
        row["phase"] = (elapsed % period)/period
        # Outcome-only check. Do not use future observations to choose the phase.
        row["grid_error_ms"] = abs((t-prior)-round((t-prior)/period)*period)/MS
        yield dict(status="ok",**row)


def extract(root):
    for name,link,folder,cfg in runs("m410",root):
        if cfg["build"] != "new":
            continue
        trace, = folder.glob("*-android-[0-9]*[0-9].csv")
        meta,rows = read_trace(trace)
        snapshot, = folder.glob("*-compositor.json")
        if (not trace.stem.endswith("-"+meta["run_id"])
                or snapshot.stem != "benchmark-"+meta["run_id"]+"-compositor"
                or meta["adaptive_lead_policy"] != cfg["policy"]):
            raise ValueError(f"mixed trials {name}")
        display = summarize(trace,json.loads(snapshot.read_text(encoding="utf-8")),details=True)
        for point in points(meta,rows,display):
            yield dict(trial=name,**point)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root",type=Path)
    parser.add_argument("output",type=Path)
    args = parser.parse_args()
    rows = list(extract(args.root))
    print(Counter(r["status"] for r in rows))
    save_csv(args.output,rows)


if __name__ == "__main__":
    main()
