"""Full client window simulation and joined incident comparison."""
import argparse
import json
from pathlib import Path

from fold_replay import runs
from host_compression import SECOND
from pending_recovery import reasons_from, replay, session
from presentation_report import summarize
from queue_observer import observed
from recovery_age import timing_values, replay as paired, export
from trace_report import read_trace


def collect(roots):
    candidates, sessions, slots, ages = {}, [], [], []
    for cohort, root in roots.items():
        for trial,link,path,_ in runs(cohort,root):
            trace, = path.glob("*-android-[0-9]*[0-9].csv")
            snapshot, = path.glob("*-compositor.json")
            meta, android = read_trace(trace)
            if meta["pacing"] != "adaptive":
                continue
            rid = meta["run_id"]
            if not trace.stem.endswith("-"+rid) or snapshot.stem != "benchmark-"+rid+"-compositor":
                raise ValueError("archive mismatch")
            display = summarize(trace,json.loads(snapshot.read_text(encoding="utf-8")),details=True)
            refresh, = display["display_refresh_periods_ns"]
            if display["presentation_layer_count"] != 1 or not display["matchedPresentations"]:
                raise ValueError("unverified display")
            fps = float(meta["requested_fps"])
            begin,end = (int(meta[k]) for k in ("benchmark_start_ns","benchmark_end_ns"))
            client = observed(android,begin,end)
            trials = replay(client,timing_values(android,begin,end),reasons_from(android,begin,end),
                            SECOND/fps,refresh)
            sessions.append(dict(cohort=cohort,trial=trial,link=link,fps=fps,
                                 policy=meta["adaptive_lead_policy"],client_loss=meta["dropped"],
                                 **session(client,trials,display["presentations"])))
            candidates[cohort,trial] = dict(trials=trials,scores=[])
        if cohort != "m49e":
            ages.extend(paired(cohort,root,slots,candidates))
    return sessions,[s for c in candidates.values() for s in c["scores"]],slots,ages


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for k in ("m410","m49","m49e","outdir"):
        parser.add_argument(k,type=Path)
    args = parser.parse_args()
    results = collect({k:getattr(args,k) for k in ("m410","m49","m49e")})
    for rows,name in zip(results,("pending-sessions","pending-incidents","recovery-slots","recovery-age")):
        export(args.outdir/(name+".csv"),rows)
