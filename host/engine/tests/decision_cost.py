"""Additive accounting of observed Adaptive output delay, not a counterfactual."""
import argparse
from collections import Counter
import json
from pathlib import Path

from fold_replay import runs,save_csv
from m410_sensitivity import sets,tidy
from presentation_report import summarize
from slot_replay import MS,parsed
from trace_report import read_trace

TERMS = ("ready","first","extension","error")
METRICS = (*TERMS,"total","extended_pct","extra_slot_pct","early_pct","late_pct",
           "all_total","submit","assigned_lead","release_to_show",
           "reserved","free_hold","unknown","unclassified_pct")


def split(e,prior,period):
    """Project the prior submitted slot. Do not presume a hole is an empty queue."""
    extension = e[22]-e[25]
    if not extension:
        return 0,0,0
    if (not prior or 7 in prior or prior.get(27,0)&1 or not 0 < prior.get(6,0) <= e[28]
            or not 0 < prior.get(22,0) < e[22]):
        return 0,0,extension
    distance = e[22]-prior[22]
    steps = round(distance/period)
    if steps < 1 or abs(distance-steps*period) > .1*period:
        return 0,0,extension
    free = min(extension,(steps-1)*period)
    return extension-free,free,0


def account(e,t,period):
    if (7 in e or e.get(27,0)&1 or not all(k in e for k in (5,6,22,23,25,28))
            or not 0 < e[5] <= e[28] <= e[6] <= t
            or not e[28] < e[25] <= e[22] or not 0 < e[23] < e[22]):
        return None
    ext = e[22]-e[25]
    if abs(ext-round(ext/period)*period) > .01*period:
        return None
    return dict(ready=e[28]-e[5],first=e[25]-e[28],extension=ext,error=t-e[22],
                submit=e[6]-e[28],assigned_lead=e[22]-e[23],release_to_show=t-e[6],
                total=t-e[5])


def analyze(meta,rows,display):
    periods = display["display_refresh_periods_ns"]
    if (len(periods)!=1 or periods[0]<=0 or display["presentation_layer_count"]!=1
            or meta["renderer"]!="surface_view"):
        raise ValueError("no stable display")
    period = periods[0]
    start,end = int(meta["benchmark_start_ns"]),int(meta["benchmark_end_ns"])
    frames,ambiguous = parsed(rows,start,end)
    shown = display["matchedPresentations"]
    counts = Counter()
    sums = Counter()
    for f,t in shown.items():
        e = frames.get(f,{})
        if f in ambiguous or not start <= e.get(5,0) <= t < end:
            continue
        counts["outputs"] += 1
        sums["all_total"] += t-e[5]
        values = account(e,t,period)
        if not values:
            continue
        counts["used"] += 1
        counts["extended"] += values["extension"] > 0
        counts["extra_slot"] += round(values["extension"]/period)
        counts["early"] += values["error"] < -period/2
        counts["late"] += values["error"] > period/2
        prior = frames.get(f-1) if f-1 not in ambiguous else None
        reserved,free,unknown = split(e,prior,period)
        sums.update(reserved=reserved,free_hold=free,unknown=unknown)
        sums.update(values)
    n = counts["used"]
    if n == 0 or sums["total"] != sum(sums[k] for k in TERMS):
        raise ValueError("unaccounted cost")
    if sums["extension"] != sums["reserved"]+sums["free_hold"]+sums["unknown"]:
        raise ValueError("extension accounting")
    return dict(shown=len(shown),outputs=counts["outputs"],used=n,coverage=n/len(shown),
                unclassified_pct=100*sums["unknown"]/max(1,sums["extension"]),
                **{k:v/MS/(counts["outputs"] if k=="all_total" else n) for k,v in sums.items()},
                **{k+"_pct":100*counts[k]/n for k in ("extended","extra_slot","early","late")})


def compare(a,b):
    d = {k:b[k]-a[k] for k in METRICS}
    supported = min(a["coverage"],b["coverage"]) >= .95
    same = d["extension"]*d["total"] > 0
    known = supported and max(a["unclassified_pct"],b["unclassified_pct"]) < 5
    free = d["free_hold"]*d["total"] > 0 and abs(d["free_hold"])>=abs(d["total"])/2
    return dict(**d,supported=int(supported),free_half=int(free) if known else None,
                explains_half=int(same and abs(d["extension"])>=abs(d["total"])/2)
                if supported else None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("root","profiles","pairs"):
        parser.add_argument(arg,type=Path)
    args = parser.parse_args()
    data = {}
    for name,link,path,cfg in runs("m410",args.root):
        if cfg["build"] != "new":
            continue
        trace, = path.glob("*-android-[0-9]*[0-9].csv")
        meta, rows = read_trace(trace)
        snap, = path.glob("*-compositor.json")
        if (not trace.stem.endswith("-"+meta["run_id"])
                or snap.stem != "benchmark-"+meta["run_id"]+"-compositor"
                or meta["adaptive_lead_policy"] != cfg["policy"]):
            raise ValueError(f"mixed profiles {name}")
        display = summarize(trace,json.loads(snap.read_text(encoding="utf-8")),details=True)
        data[name] = analyze(meta,rows,display)
    save_csv(args.profiles,[tidy(dict(trial=k,**r)) for k,r in data.items()])
    save_csv(args.pairs,[tidy(dict(**config,control=x,alternative=y,**compare(data[x],data[y])))
                         for config,ids in sets() for x,y in ids if x in data and y in data])


if __name__ == "__main__":
    main()
