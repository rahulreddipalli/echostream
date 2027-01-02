"""Nominal schedule displacement vs host bitstream supply for identical endpoint IDs."""
import argparse
from fractions import Fraction
import json
from math import ceil
from pathlib import Path

from fold_replay import runs,save_csv
from ordered_cadence import SECOND
from trace_report import read_trace


def report(data,rows):
    if data["layers"]!=1 or len(data["periods"])!=1 or data["holes"]:
        return dict(status="unsupported")
    period = data["periods"][0]
    if period<=0:
        raise ValueError("bad period")
    samples = [(t,f) for t,f in data["samples"] if SECOND<=t<63*SECOND and f is not None]
    if len(samples)<2 or any(f>=g or t>=u for (t,f),(u,g) in zip(samples,samples[1:])):
        return dict(status="bad_ids")
    ready = {}
    for r in rows:
        if int(r["stage"])==4:
            f = int(r["frame"])
            ready[f] = None if f in ready else int(r["time_ns"])
    t0,f0 = samples[0]
    t1,f1 = samples[-1]
    h0,h1 = ready.get(f0),ready.get(f1)
    if not h0 or not h1 or h1<=h0:
        return dict(status="missing_endpoints")
    increments = f1-f0
    nominal = float(SECOND*increments/Fraction(str(data["fps"])))
    elapsed,host = t1-t0,h1-h0
    variations = sorted(abs((t-t0)-(ready[f]-h0))/period for t,f in samples if ready.get(f))
    return dict(status="ok",matched=len(samples),usable=len(variations),increments=increments,
                host_fps=SECOND*increments/host,ids_per_s=SECOND*increments/elapsed,
                nominal_ms=nominal/1e6,elapsed_ms=elapsed/1e6,
                display_displacement=(elapsed-nominal)/period,
                host_displacement=(host-nominal)/period,
                residual=(elapsed-host)/period,
                drift100ppm=elapsed*.0001/period,
                absolute_residual_p95=variations[ceil(.95*len(variations))-1],
                absolute_residual_max=variations[-1])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for k in ("samples","m410","m49","m49e","output"):
        parser.add_argument(k,type=Path)
    args = parser.parse_args()
    lookup = {(r["cohort"],r["trial"]):r for r in json.loads(args.samples.read_text(encoding="utf-8"))}
    output = []
    for cohort in ("m410","m49","m49e"):
        for trial,link,path,_ in runs(cohort,getattr(args,cohort)):
            data = lookup.pop((cohort,trial))
            trace, = (p for p in path.glob("host-benchmark-*.csv") if not p.name.endswith("-source.csv"))
            meta,rows = read_trace(trace)
            if float(meta["framerate"])!=float(data["fps"]) or link!=data["link"]:
                raise ValueError("mixed conditions")
            stats = report(data,rows)
            output.append(dict(cohort=cohort,trial=trial,link=link,fps=data["fps"],host_loss=meta["loss"],
                               **{k:round(v,6) if isinstance(v,float) else v for k,v in stats.items()}))
    if lookup:
        parser.error("extra sessions")
    fields = dict.fromkeys(k for r in output for k in r)
    save_csv(args.output,[fields|r for r in output])


if __name__=="__main__":
    main()
