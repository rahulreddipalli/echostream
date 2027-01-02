"""Screen recorded release timestamps without requiring presentation matches."""
import argparse
from collections import Counter,defaultdict
from pathlib import Path

from fold_replay import DOCS,load_csv,runs,save_csv
from trace_report import read_trace

KEYS = ("releases","discards","ambiguous","gaps","unstamped","adjacent",
        "repeat","backward","near","across_discard","target_pairs","target_reuse",
        "target_near","fallback","collision_fallback","after_gap_reuse")


def screen(rows,begin,end,period):
    if not 0 < begin < end or period<=0:
        raise ValueError("invalid timing")
    counts = {region:Counter() for region in ("scene","outside")}
    targets = defaultdict(dict)
    duplicate = set()
    operations = []
    for row in rows:
        k = int(row["stage"])
        if k not in (6,7,22,27):
            continue
        f,t,v = int(row["frame"]),int(row["time_ns"]),int(row["value"])
        if k in targets[f]:
            duplicate.add(f)
        targets[f][k] = v
        if k in (6,7):
            operations.append((t,f,k,v))
    prev = None
    last_f = None
    complete = True
    for t,f,k,v in sorted(operations):
        d = counts["scene" if begin <= t < end else "outside"]
        e = targets[f]
        if f in duplicate or (6 in e and 7 in e):
            d["ambiguous"] += 1
            prev = last_f = None
            continue
        if last_f is not None and last_f+1 != f:
            complete = False
        last_f = f
        if k==7:
            d["discards"] += 1
            continue
        d["releases"] += 1
        fallback = bool(e.get(27,0)&1)
        d["fallback"] += fallback
        target = e.get(22,0)
        if v<=0:
            d["unstamped"] += 1
            prev = None
            continue
        if prev:
            when,frame,stamp,prior = prev
            if not complete or t<=when:
                d["gaps"] += 1
                d["after_gap_reuse"] += v<=stamp
            else:
                d["adjacent"] += 1
                d["across_discard"] += f!=frame+1
                d["repeat"] += v==stamp
                d["backward"] += v<stamp
                d["near"] += 0<v-stamp<period/2
                d["collision_fallback"] += fallback and v-stamp<period/2
                if target>0 and prior>0:
                    d["target_pairs"] += 1
                    d["target_reuse"] += target<=prior
                    d["target_near"] += 0<target-prior<period/2
        prev = (t,f,v,target)
        complete = True
    return {region:{k:d[k] for k in KEYS} for region,d in counts.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("m410","m49","m49e","output"):
        parser.add_argument(name,type=Path)
    args = parser.parse_args()
    evidence = {(r["cohort"],r["trial"]):r for r in load_csv(DOCS/"fold5-slot-screen.csv")}
    results = []
    for cohort in ("m410","m49","m49e"):
        for trial,link,path,_ in runs(cohort,getattr(args,cohort)):
            info = evidence[cohort,trial]
            if info["pacing"]!="adaptive":
                continue
            trace, = path.glob("*-android-[0-9]*[0-9].csv")
            meta,rows = read_trace(trace)
            if (meta["pacing"]!=info["pacing"] or meta["adaptive_lead_policy"]!=info["policy"]
                    or meta["requested_fps"]!=info["fps"] or not trace.stem.endswith("-"+meta["run_id"])):
                raise ValueError("mixed traces")
            result = screen(rows,int(meta["benchmark_start_ns"]),int(meta["benchmark_end_ns"]),
                            int(info["refresh_ns"]))
            for region,values in result.items():
                results.append(dict(cohort=cohort,trial=trial,link=link,policy=info["policy"],
                                    fps=info["fps"],region=region,**values))
    save_csv(args.output,results)


if __name__=="__main__":
    main()
