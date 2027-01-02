"""Matched selection and network cost screen. Never promotes a policy."""
import argparse
from collections import defaultdict
from itertools import product
from math import isfinite
from pathlib import Path
from statistics import median

from capture_delivery import SCORE,POLICIES,RATES,CONFIDENCE
from fold_replay import load_csv,save_csv

SCENES = (1,3,5,6)
PRESSURES = (1,2,3)
LINKS = ("clean","tight","variable","stop")


def compare(base,row):
    delta = {k:row[k]-base[k] for k in ("age50","age95","gap99","short","long","goodput",
                                       "wire","first50","last95","missing","ideal_missing","all_drops")}
    delta["fresh_pp"] = 100*(row["complete"]-base["complete"])/SCORE
    benefit = delta["age50"]<=-.10 or delta["fresh_pp"]>=1
    reasons = dict(fresh_loss=delta["fresh_pp"]<-.50,
                   stale_tail=delta["age95"]>.10, gap_tail=delta["gap99"]>.10,
                   more_compression=delta["short"]>.50,
                   loss=any(delta[k]>0 for k in ("missing","ideal_missing","all_drops")),
                   rate=row["emitted"]>SCORE*1.01)
    return dict(**delta,**reasons,benefit=benefit,passed=benefit and not any(reasons.values()))


def paired(rows, confidence=False):
    policies = CONFIDENCE if confidence else POLICIES
    scenes = SCENES + (10,) if confidence else SCENES
    cells = {}
    for r in rows:
        seed,hz,regime,pressure = (int(r[k]) for k in ("seed","hz","regime","pressure"))
        key = seed,hz,regime,pressure,r["policy"],r["link"]
        if key in cells or float(r["mbps"])!=RATES[hz]:
            raise ValueError("duplicate or incompatible input")
        values = {k:float(v) for k,v in r.items() if k not in ("policy","link")}
        if (not all(isfinite(v) and v>=0 for v in values.values())
                or values["complete"]+values["missing"]!=values["emitted"]
                or values["ideal_missing"]>values["missing"]
                or not values["goodput"]<=values["payload"]<=values["wire"]):
            raise ValueError("invalid accounting")
        cells[key] = values
    expected = set(product((251,673),RATES,scenes,PRESSURES,policies,LINKS))
    if cells.keys()!=expected:
        raise ValueError("unbalanced matrix")
    for seed,hz,regime,pressure,policy in product((251,673),RATES,scenes,PRESSURES,policies[1:]):
        block = seed,hz,regime,pressure
        scores = {}
        for link in LINKS:
            base = cells[(*block,"m2_0",link)]
            arm = cells[(*block,policy,link)]
            for variant,v in (("m2_0",base),(policy,arm)):
                clean = cells[(*block,variant,"clean")]
                if any(v[k]!=clean[k] for k in ("emitted","payload","wire")):
                    raise ValueError("source changed between links")
            scores[link] = compare(base,arm)
        for link,d in scores.items():
            yield dict(seed=seed,hz=hz,regime=regime,pressure=pressure,policy=policy,link=link,
                       **d,clean_pass=scores["clean"]["passed"],
                       survives=d["passed"] and scores["clean"]["passed"],
                       all_paths=all(v["passed"] for v in scores.values()))


def summary(rows):
    groups = defaultdict(list)
    for r in rows:
        for subgroup in ("all","supply"+str(r["regime"]),"pressure"+str(r["pressure"]),
                         "rate"+str(r["hz"])):
            groups[r["seed"],r["policy"],r["link"],subgroup].append(r)
    for (seed,policy,link,group),g in groups.items():
        counts = {k:sum(x[k] for x in g) for k in ("benefit","passed","clean_pass","survives","all_paths",
                                                    "fresh_loss","stale_tail","gap_tail",
                                                    "more_compression","loss","rate")}
        metrics = {k:round(median(x[k] for x in g),6)
                   for k in ("fresh_pp","age50","age95","gap99","short","long","goodput","wire",
                             "first50","last95","missing","ideal_missing","all_drops")}
        yield dict(seed=seed,policy=policy,link=link,group=group,n=len(g),**counts,**metrics)


if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--confidence", action="store_true")
    parser.add_argument("results",type=Path)
    parser.add_argument("summary",type=Path)
    args = parser.parse_args()
    save_csv(args.summary,list(summary(paired(load_csv(args.results),args.confidence))))
