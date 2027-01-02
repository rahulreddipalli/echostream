"""Compact disclosure of all factor arms. Refresh duplicates excluded from pooling."""
import csv
import sys
from statistics import median

from fold_replay import save_csv
from pathlib import Path


def summarize(rows):
    unique=[r for r in rows if (float(r["fps"]),float(r["hz"]))!=(90,120)]
    for group in ["all"]+sorted(set(r["profile"] for r in rows)):
        for arm in ("ideal","split","contended"):
            selected=[r for r in unique if (group=="all" or r["profile"]==group) and r["policy"]==arm]
            for path in ("hold","clean","contention"):
                names=dict(hold=("hold65","hold127"),clean=("fast","serial"),contention=("contention",))
                subset=[r for r in selected if r["path"] in names[path]]
                ok=[r for r in subset if r["status"]=="ok"]
                result=dict(group=group,arm=arm,path=path,n=len(subset),overflow=len(subset)-len(ok),
                            unserved=sum(int(r["unserved"]) for r in subset))
                for field in ("complete_gain","admission_gain","output_gain","first_cost","drain_cost"):
                    result[field]=round(median(float(r[field]) for r in ok),6)
                result["max_gain"]=max(float(r["output_gain"]) for r in ok)
                result["worst_p95"]=max(float(r["p95_cost"]) for r in ok)
                result["later"]=sum(float(r["first_slots"])>0 for r in ok)
                result["earlier"]=sum(float(r["first_slots"])<0 for r in ok)
                yield result


if __name__=="__main__":
    with open(sys.argv[1],newline="") as file:
        rows=list(csv.DictReader(file))
    save_csv(Path(sys.argv[2]),list(summarize(rows)))
