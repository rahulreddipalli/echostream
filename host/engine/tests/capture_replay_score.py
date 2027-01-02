"""Paired host screen, one synthetic case per combination. No live recommendations."""
import argparse
import csv
from collections import defaultdict
from pathlib import Path
from statistics import median

SLOTS = 768
CONTROL = "m2_0"
SEEDS = {7, 31, 113, 193}


def compare(base, row):
    def gap_rate(r):
        return 100 * int(r["gaps"]) / (int(r["fresh"]) - 1)
    fresh = 100 * (int(row["fresh"]) - int(base["fresh"])) / SLOTS
    copies = int(row["copies"]) / int(base["copies"])
    age = float(row["age50"]) - float(base["age50"])
    tail = float(row["age95"]) - float(base["age95"])
    spacing = float(row["interval99"]) - float(base["interval99"])
    gaps = gap_rate(row) - gap_rate(base)
    # Exploratory only, added after freezing the primary safety screen.
    short = 100 * (int(row["compressed"])/(int(row["fresh"])-1) -
                   int(base["compressed"])/(int(base["fresh"])-1))
    lower = float(row["interval01"]) - float(base["interval01"])
    guards = dict(fresh_loss=fresh < -.5, tail_loss=tail > .1, interval_loss=spacing > .1,
                  gap_loss=gaps > .5, copy_excess=copies > 1.1,
                  rate_excess=int(row["fresh"]) > 1.01*SLOTS)
    effect = age <= -.10 or fresh >= 1
    return dict(age=age, fresh=fresh, age95=tail, interval99=spacing, gaps=gaps, copies=copies,
                effect=effect, passed=effect and not any(guards.values()), short=short, lower=lower,
                compression_loss=short > .5, **guards)


def paired(paths, confidence=False):
    groups = defaultdict(dict)
    for path in paths:
        with path.open(encoding="utf-8-sig", newline="") as src:
            for row in csv.DictReader(src):
                seed = int(row["seed"])
                if seed not in SEEDS:
                    raise ValueError("unknown seed")
                key = (seed, row["millihz"], row["supply"], row["pressure"])
                method = row["picker"] + "_" + row["bypass"]
                if method in groups[key]:
                    raise ValueError("duplicate")
                groups[key][method] = row
    for (seed, rate, supply, pressure), methods in groups.items():
        policies = ("m2","m31","bounded","immediate") + (("confidence","recovery") if confidence else ())
        if set(methods) != {f"{m}_{b}" for b in (0,1) for m in policies}:
            raise ValueError("incomplete controls")
        if len({row["produced"] for row in methods.values()}) != 1:
            raise ValueError("mismatched supply")
        for method, row in methods.items():
            if method != CONTROL:
                yield dict(seed=seed, rate=rate, supply=supply, pressure=pressure, method=method,
                           fold="screen" if seed in (7,31) else "holdout", **compare(methods[CONTROL], row))


def summarize(rows):
    groups = defaultdict(list)
    for row in rows:
        for subset in ("all", row["supply"], "pressure_" + row["pressure"]):
            groups[row["fold"], row["method"], subset].append(row)
    for (fold, method, subset), sample in sorted(groups.items()):
        counts = {k: sum(r[k] for r in sample) for k in
                  ("passed","effect","fresh_loss","tail_loss","interval_loss","gap_loss","copy_excess","rate_excess")}
        differences = {k: round(median(r[k] for r in sample), 5) for k in
                       ("age","fresh","age95","interval99","gaps","copies")}
        yield dict(fold=fold, method=method, subset=subset, cases=len(sample), **counts, **differences,
                   compressed=round(median(r["short"] for r in sample), 5),
                   interval01=round(median(r["lower"] for r in sample), 5),
                   more_compressed=sum(r["compression_loss"] for r in sample),
                   passed_with_compression_loss=sum(r["passed"] and r["compression_loss"] for r in sample))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--confidence", action="store_true")
    parser.add_argument("csv", type=Path)
    parser.add_argument("paths", type=Path, nargs="+")
    args = parser.parse_args()
    result = list(summarize(paired(args.paths,args.confidence)))
    with args.csv.open("w", encoding="utf-8", newline="") as out:
        writer = csv.DictWriter(out, fieldnames=result[0].keys(), lineterminator="\n")
        writer.writeheader()
        writer.writerows(result)
    for r in result:
        if r["subset"] == "all":
            print(r["fold"], r["method"], r["passed"], "/", r["cases"], "effect", r["effect"],
                  "tail", r["tail_loss"], "gaps", r["gap_loss"], "work", r["copy_excess"])
