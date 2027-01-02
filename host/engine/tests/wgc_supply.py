"""Trace WGC acquisition to encode for the same core video IDs. No clock alignment."""
import argparse
import csv
import json
from math import fsum,isfinite
from pathlib import Path
import re

from capture_authority import read
from fold_replay import DOCS,load_csv,runs,save_csv

SECOND = 1_000_000_000


def sampled_rate(durations_ms,hz):
    """Expected distinct sampled pictures per second with uniform relative phase."""
    if not durations_ms or not isfinite(hz) or hz<=0 or any(
            not isfinite(x) or x<=0 for x in durations_ms):
        raise ValueError("invalid game intervals")
    per_frame = (min(1,x*hz/1000) for x in durations_ms)
    return 1000*fsum(per_frame)/fsum(durations_ms)


def account(frames,rejected,a,b,video_fps,hz):
    if a>=b or video_fps<=0 or hz<=0:
        raise ValueError("invalid endpoints")
    start,end = frames.get(a,{}),frames.get(b,{})
    if not all(k in e for e in (start,end) for k in ("18","19","20","4")):
        return dict(status="missing_endpoints")
    low,high = start["18"][1],end["18"][1]
    elapsed = {k:(end[k][0]-start[k][0])/SECOND for k in ("18","19","20","4")}
    if high<=low or min(elapsed.values())<=0:
        raise ValueError("nonmonotone host")
    retrieved = high-low
    emitted = b-a
    delta = retrieved-emitted
    skipped = sum(low<s<=high for s in rejected)
    replaced = complete = adjacent = double = longer = arrival_long = double_long = off_grid = 0
    for f in range(a+1,b+1):
        e = frames.get(f,{})
        prior = frames.get(f-1,{})
        if "19" in e:
            replaced += e["19"][1]
        if any(k not in v for v in (e,prior) for k in ("18","19")):
            continue
        complete += 1
        if e["18"][1]!=prior["18"][1]+1:
            continue
        adjacent += 1
        steps = (e["18"][0]-prior["18"][0])*hz/SECOND
        gap = (e["19"][0]-prior["19"][0])*hz/SECOND
        arrival_long += gap>=1.5
        if abs(steps-round(steps))>.1 or steps<=0:
            off_grid += 1
            continue
        double += round(steps)==2
        longer += round(steps)>2
        double_long += round(steps)==2 and gap>=1.5
    deficit = elapsed["4"]*video_fps-emitted
    return dict(status="ok",emitted=emitted,retrieved=retrieved,post_gap=delta,
                rejects=skipped,replacements=replaced,unexplained=delta-skipped-replaced,
                nominal_deficit=deficit,supply_fraction=(deficit-delta)/deficit
                if deficit>1 and 0<=delta<=deficit else None,
                wgc_hz=retrieved/elapsed["19"],source_hz=retrieved/elapsed["18"],
                pickup_hz=emitted/elapsed["20"],encode_hz=emitted/elapsed["4"],
                complete=complete,adjacent=adjacent,double=double,longer=longer,off_grid=off_grid,
                arrival_long=arrival_long,double_long=double_long)


def run(folder,cfg,samples):
    trace, = (p for p in folder.glob("host-benchmark-*.csv") if not p.name.endswith("-source.csv"))
    meta,frames,rejected = read(trace)
    fps,hz = float(meta["framerate"]),float(cfg["hz"])
    if fps!=float(cfg["fps"]) or int(cfg["game_cap"])!=120:
        raise ValueError("unexpected workload")
    ids = [f for t,f in samples if SECOND<=t<63*SECOND and f is not None]
    if any(a>=b for a,b in zip(ids,ids[1:])):
        raise ValueError("nonmonotone video ids")
    with (folder/"game-frames.csv").open(encoding="utf-8-sig") as src:
        intervals = [float(row["Frame time (ms)"]) for row in csv.DictReader(src,skipinitialspace=True)]
    logs = [dict(re.findall(r"(\w+)=(\w+)",s)) for s in
            (folder/"wgc.txt").read_text(encoding="utf-8-sig").splitlines() if "Benchmark WGC ms=" in s]
    totals = {k:sum(int(r[k]) for r in logs) for k in ("ms","callbacks","retrieved","timeouts")}
    return dict(video_fps=fps,hz=hz,cap=cfg["game_cap"],game_fps=cfg["game_fps"],
                phase_model=sampled_rate(intervals,hz),host_loss=meta["loss"],
                log_windows=len(logs),log_foreground=sum(r["foreground"]=="true" for r in logs),
                log_callbacks=totals["callbacks"],log_retrieved=totals["retrieved"],
                log_timeouts=totals["timeouts"],
                **account(frames,rejected,ids[0],ids[-1],fps,hz))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for k in ("samples","m49","m49e","output"):
        parser.add_argument(k,type=Path)
    parser.add_argument("--controls",nargs=2,type=Path,metavar=("M410_ROOT","CSV"))
    args = parser.parse_args()
    lookup = {(r["cohort"],r["trial"]):r for r in json.loads(args.samples.read_text(encoding="utf-8"))}
    out = []
    for cohort in ("m49","m49e"):
        for cfg in load_csv(DOCS/("fold5-"+cohort+".csv")):
            name = cfg["run"]
            trial = lookup[cohort,name]
            data = run(getattr(args,cohort)/name,cfg,trial["samples"])
            out.append(dict(cohort=cohort,trial=name,link=trial["link"],
                            **{k:round(v,7) if isinstance(v,float) else v for k,v in data.items()}))
    fields = dict.fromkeys(k for r in out for k in r)
    save_csv(args.output,[fields|r for r in out])
    if args.controls:
        root,destination = args.controls
        extra = []
        for trial,link,folder,cfg in runs("m410",root):
            if cfg["cap"]!="120":
                continue
            data = run(folder,cfg|dict(game_cap=cfg["cap"],hz=cfg["host_hz"]),
                       lookup["m410",trial]["samples"])
            extra.append(dict(trial=trial,link=link,build=cfg["build"],capture=cfg["capture"],
                              **{k:round(v,7) if isinstance(v,float) else v for k,v in data.items()}))
        fields = dict.fromkeys(k for r in extra for k in r)
        save_csv(destination,[fields|r for r in extra])


if __name__=="__main__":
    main()
