"""Local-only compositor observations for repeatable cadence checks. Relative times only."""
import argparse
import json
from pathlib import Path

from fold_replay import runs
from presentation_report import summarize
from trace_report import read_trace


def observations(path):
    trace, = path.glob("*-android-[0-9]*[0-9].csv")
    meta,_ = read_trace(trace)
    snap, = path.glob("*-compositor.json")
    if (not trace.stem.endswith("-"+meta["run_id"])
            or snap.stem != "benchmark-"+meta["run_id"]+"-compositor"):
        raise ValueError("mixed trials")
    d = summarize(trace,json.loads(snap.read_text(encoding="utf-8")),details=True)
    origin = int(meta["benchmark_start_ns"])
    matched = d["matchedPresentations"]
    lookup = {t:f for f,t in matched.items()}
    if len(lookup)!=len(matched):
        raise ValueError("ambiguous frame mapping")
    return dict(fps=meta["requested_fps"],pacing=meta["pacing"],
                policy=meta.get("adaptive_lead_policy"),periods=d["display_refresh_periods_ns"],
                layers=d["presentation_layer_count"],
                samples=[(t-origin,lookup.get(t)) for t in d["presentations"]],
                holes=[(a-origin,b-origin) for a,b in d["unobservedSpans"]])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for k in ("m410","m49","m49e","output"):
        parser.add_argument(k,type=Path)
    args = parser.parse_args()
    data = []
    for cohort in ("m410","m49","m49e"):
        for trial,link,path,_ in runs(cohort,getattr(args,cohort)):
            data.append(dict(cohort=cohort,trial=trial,link=link,**observations(path)))
    args.output.write_text(json.dumps(data,separators=(",",":")),encoding="utf-8")


if __name__=="__main__":
    main()
