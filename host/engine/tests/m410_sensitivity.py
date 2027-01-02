"""Retrospective new-build factorial contrasts. No deployment decisions."""
import argparse
from itertools import product
from math import isfinite
from pathlib import Path
from statistics import median

from fold_replay import DOCS, load_csv, save_csv
from paired_sensitivity import completion, describe

# Inputs are pre-rounded, including coverage. Do not infer sub-unit precision.
METRICS = ("game_fps", "frames_over_8_5_pct", "fresh_presented_fps", "core_cadence",
           "core_jitter", "core_gaps50", "core_freezes", "arrival_p50", "arrival_p95",
           "first_packet_p50", "first_packet_p95", "output_p50", "output_p95", "surface_p50",
           "surface_p95", "encoded_mbps", "handoff_fps", "handoff_jitter", "coverage",
           "encoded_fps", "encode_core_jitter", "gaps50", "freezes", "surplus_pct")
LINKS = ("wired", "wifi")
CAPS = (120,60)
CAPTURE = ("legacy","source")
POLICY = ("floor","budget_only")
BLOCKS = (1,2,3)


def trial(link, cap, capture, policy, repeat):
    letter = {(120,"source"):"A", (120,"legacy"):"B", (60,"source"):"C", (60,"legacy"):"D"}
    return f"{link}-{letter[cap,capture]}{'F' if policy == 'floor' else 'Z'}-{repeat}"


def matrix(rows):
    values = {}
    for r in rows:
        if r["build"] == "old":
            continue
        name = r["trial"]
        if name in values or r["build"] != "new":
            raise ValueError(f"invalid attempt {name}")
        if (r["link"] not in LINKS or r["policy"] not in POLICY or r["capture"] not in CAPTURE
                or int(r["cap"]) not in CAPS or not any(
                    name == trial(r["link"], int(r["cap"]), r["capture"], r["policy"], k)
                    for k in BLOCKS)):
            raise ValueError(f"wrong cell {name}")
        fields = (*METRICS,"fps","host_hz","phone_hz","kbps","host_loss","android_loss",
                  "clock_p95","foreground","missing_packets","missing_frames")
        d = {k:float(r[k]) for k in fields}
        if (not all(isfinite(v) and v >= 0 for v in d.values()) or d["coverage"] > 1
                or d["core_cadence"] > 100 or not d["encoded_mbps"]
                or (d["fps"],d["host_hz"],d["phone_hz"],d["kbps"]) != (60,120,120,50000)):
            raise ValueError(f"bad measurements or unmatched condition {name}")
        values[name] = d
    if not values:
        raise ValueError("empty new cohort")
    return values


def sets():
    for link,cap in product(LINKS,CAPS):
        for axis,constant in (("policy", CAPTURE),("capture",POLICY)):
            for fixed in constant:
                def name(k,value):
                    capture,policy = (fixed,value) if axis == "policy" else (value,fixed)
                    return trial(link,cap,capture,policy,k)

                a,b = POLICY if axis == "policy" else CAPTURE
                yield dict(link=link,cap=cap,axis=axis,fixed=fixed), [
                    (name(k,a),name(k,b)) for k in BLOCKS]


def blocks(cells, ids):
    for x,y in ids:
        a,b = cells.get(x),cells.get(y)
        d = dict(control=x, alternative=y, have_control=int(a is not None),
                 have_alternative=int(b is not None))
        for side,row in (("a",a),("b",b)):
            for k in ("host_loss","android_loss","clock_p95","foreground","core_gaps50",
                      "core_freezes","missing_packets","missing_frames"):
                d[side+"_"+k] = row[k] if row else None
        paired = a is not None and b is not None
        d["payload_ratio"] = b["encoded_mbps"]/a["encoded_mbps"] if paired else None
        d["payload_within_5pct"] = int(.95 <= d["payload_ratio"] <= 1.05) if paired else None
        d["clock_stress_ms"] = a["clock_p95"]+b["clock_p95"] if paired else None
        for key in METRICS:
            d["delta_"+key] = b[key]-a[key] if paired else None
        yield d


def summarize(cells, ids, key):
    slots = [(cells.get(x,{}).get(key),cells.get(y,{}).get(key)) for x,y in ids]
    paired = [(a,b) for a,b in slots if a is not None and b is not None]
    if not paired:
        return None
    result = describe(paired)
    result.update(planned=len(slots), miss_a=sum(a is None for a,b in slots),
                  miss_b=sum(b is None for a,b in slots),
                  completion_low=None, completion_high=None, stress_low=None, stress_high=None)
    if key == "core_cadence":
        result["completion_low"],result["completion_high"] = completion(slots,0,100)
    if key in ("arrival_p50","arrival_p95"):
        # Sensitivity, not a confidence interval or a hard error bound on a percentile.
        for label,sign in (("stress_low",-1),("stress_high",1)):
            result[label] = median(cells[y][key]-cells[x][key]
                                   +sign*(cells[x]["clock_p95"]+cells[y]["clock_p95"])
                                   for x,y in ids if x in cells and y in cells)
    return result


def tidy(row):
    return {k:round(v,7) if isinstance(v,float) else v for k,v in row.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pairs",type=Path)
    parser.add_argument("summary",type=Path)
    args = parser.parse_args()
    cells = matrix(load_csv(DOCS / "fold5-m410.csv"))
    rows,results = [],[]
    for config,ids in sets():
        rows.extend(tidy(config|r) for r in blocks(cells,ids))
        for metric in METRICS:
            stats = summarize(cells,ids,metric)
            if stats:
                results.append(tidy(dict(**config,metric=metric,**stats)))
    if not results:
        parser.error("no completed contrasts")
    save_csv(args.pairs,rows)
    save_csv(args.summary,results)
    print(len(cells),"trials",len(rows),"planned contrasts",len(results),"summaries")


if __name__ == "__main__":
    main()
