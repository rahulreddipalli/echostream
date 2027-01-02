"""Offline phase-mixture sensitivity with overlap weighting."""
import argparse
from collections import Counter, defaultdict
from math import fsum, isfinite
from pathlib import Path

from fold_replay import DOCS, load_csv, save_csv
from m410_sensitivity import matrix, sets, tidy


def quantiles(weighted):
    data = sorted(weighted)
    if not data or any(not isfinite(x) or not isfinite(w) or w <= 0 for x,w in data):
        raise ValueError("invalid empirical distribution")
    total = fsum(w for x,w in data)
    result = []
    acc = 0.
    thresholds = (.5,.95)
    for value,weight in data:
        acc += weight
        while len(result) < 2 and acc/total >= thresholds[len(result)] - 1e-12:
            result.append(value)
    return result


def partition(points,bins,offset=0):
    if not points or bins < 1 or not 0 <= offset < 1:
        raise ValueError("invalid phase sample")
    groups = [[] for _ in range(bins)]
    for phase,latency in points:
        if not 0 <= phase < 1 or not isfinite(latency) or latency < 0:
            raise ValueError("invalid timing")
        groups[int(phase*bins+offset)%bins].append(latency)
    return groups


def standardize(left,right,bins,offset=0):
    a,b = partition(left,bins,offset),partition(right,bins,offset)
    mass = [min(len(x)/len(left),len(y)/len(right)) for x,y in zip(a,b)]
    common = fsum(mass)
    if common == 0:
        return 0,None,None

    def values(groups):
        return quantiles((x,m/len(group)) for group,m in zip(groups,mass)
                         if m > 0 for x in group)
    return common,values(a),values(b)


def profile(rows,original):
    reasons = ("ok","old_prior","unobserved","invalid_chain","no_prior")
    counts = Counter(r["status"] for r in rows)
    if not counts["ok"] or counts.keys()-set(reasons):
        raise ValueError("empty phase coverage or invalid reason")
    good = [r for r in rows if r["status"] == "ok"]
    data = [(float(r["phase"]),float(r["latency_ms"])) for r in good]
    grid = quantiles((float(r["grid_error_ms"]),1) for r in good)
    p50,p95 = quantiles((x,1) for _,x in data)
    stats = {r:counts[r] for r in reasons}
    stats.update(coverage=len(data)/len(rows),grid95=grid[1],p50=p50,p95=p95,
                 change50=p50-original["output_p50"],change95=p95-original["output_p95"])
    return data,stats


def compare(a,b,bins,offset):
    left,la = a
    right,lb = b
    overlap,qa,qb = standardize(left,right,bins,offset)
    raw50 = lb["p50"]-la["p50"]
    d50 = qb[0]-qa[0] if overlap else None
    supported = overlap >= .80 and min(la["coverage"],lb["coverage"]) >= .95
    return dict(bins=bins,offset=offset,overlap=overlap,
                raw50=raw50,raw95=lb["p95"]-la["p95"],common50=d50,
                common95=qb[1]-qa[1] if overlap else None,
                supported=int(supported),
                halved=int(raw50 != 0 and abs(d50) <= .5*abs(raw50)) if supported else None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("samples",type=Path)
    parser.add_argument("coverage",type=Path)
    parser.add_argument("comparisons",type=Path)
    args = parser.parse_args()
    trials = matrix(load_csv(DOCS/"fold5-m410.csv"))
    groups = defaultdict(list)
    for r in load_csv(args.samples):
        groups[r["trial"]].append(r)
    if set(groups) != set(trials):
        parser.error("phase samples and trial matrix disagree")
    profiles = {k:profile(rows,trials[k]) for k,rows in groups.items()}
    save_csv(args.coverage,[tidy(dict(trial=k,**stats)) for k,(_,stats) in profiles.items()])
    results = []
    for config,ids in sets():
        for x,y in ids:
            if x not in profiles or y not in profiles:
                continue
            for bins in (8,16,32):
                for offset in (0,.5):
                    result = compare(profiles[x],profiles[y],bins,offset)
                    results.append(tidy(dict(**config,control=x,alternative=y,**result)))
    save_csv(args.comparisons,results)


if __name__ == "__main__":
    main()
