"""Offline upper bound for earlier runs of contiguous display targets."""
from argparse import ArgumentParser
import json
from math import isfinite
from pathlib import Path

from fold_replay import runs,save_csv
from presentation_report import summarize
from slot_replay import MS,SECOND,guarded_spacing,parsed,phase_margin
from trace_report import read_trace


def admissible(left,right,ratio,strict):
    """Only the two boundary intervals change. Interior spacings stay intact."""
    return all(guarded_spacing(a,b,ratio) and (not strict or a > b+1)
               for a,b in zip(left,right,strict=True))


def best(intervals,eligible,ratio,*,strict=False,isolated=False):
    """Maximize moves, then minimize shifted runs. Keep a fixed frame between runs.

    intervals[i] connects frames i and i+1, or is None across a hole.
    Each interval gives the slot counts on the target and presentation grids.
    The first and last frames are fixed boundary conditions.
    """
    if (ratio < 2 or int(ratio) != ratio or len(intervals)+1 != len(eligible)
            or any(v is not None and (len(v)!=2 or min(v)<1) for v in intervals)):
        raise ValueError("invalid integer cadence grid")
    # dp[n] plans the first n frames. If the nth was moved, the next must stay fixed.
    dp = [(0,0)]
    for i,allowed in enumerate(eligible):
        optimum = dp[-1]
        if allowed and 0 < i < len(intervals) and intervals[i] is not None:
            right = intervals[i]
            for j in range(i,0,-1):
                left = intervals[j-1]
                if not eligible[j] or left is None:
                    break
                if admissible(left,right,ratio,strict):
                    count,neg_runs = dp[j-1]
                    optimum = max(optimum,(count+i-j+1,neg_runs-1))
                if isolated:
                    break
        dp.append(optimum)
    count,neg_runs = dp[-1]
    return count,-neg_runs


def earlier(e,meta,period):
    """Use both recorded earliest slot and reconstructed safety lead."""
    margin = phase_margin(e,meta,period)
    if 25 not in e or margin is None or margin < 0:
        return False
    slack = e[25]-(e[22]-e[23])-margin-e[28]
    return (-period/100 <= slack <= period*1.01 and e[25] > 0
            and e[25] <= e[22]-period+period//10
            and max(e[6],e[28]+margin) <= e[23]-period)


def grid(meta,rows,display,period):
    start,end = int(meta["benchmark_start_ns"]),int(meta["benchmark_end_ns"])
    frames,ambiguous = parsed(rows,start,end)
    shown = display["matchedPresentations"]
    positions = {t:i for i,t in enumerate(display["presentations"])}
    spans = display["unobservedSpans"]
    intervals,eligible = [],[]
    valid_count = 0
    last = None
    for f,t in sorted(shown.items(),key=lambda item:item[1]):
        e = frames.get(f,{})
        valid = (f not in ambiguous and t in positions and 7 not in e and not e.get(27,0)&1
                 and all(k in e for k in (5,6,22,23,28)) and 0 < e[23] < e[22]
                 and start <= e[5] <= e[28] <= e[6] <= t < end and abs(t-e[22]) <= period/2)
        valid_count += valid
        edge = None
        if valid and last:
            g,u,p = last
            if (g+1==f and positions[u]+1==positions[t] and p[6] <= e[28]
                    and not any(u < hi and t > lo for lo,hi in spans)):
                delta = (e[22]-p[22], t-u)
                steps = tuple(round(d/period) for d in delta)
                if min(steps)>=1 and all(abs(d-s*period)<=period/10 for d,s in zip(delta,steps)):
                    edge = steps
        if eligible:
            intervals.append(edge)
        eligible.append(valid and t-period >= e[6] and earlier(e,meta,period))
        last = (f,t,e) if valid else None
    return intervals,eligible,valid_count


def screen(meta,rows,display):
    periods = display["display_refresh_periods_ns"]
    if meta["pacing"]!="adaptive":
        return dict(status="other_pacing")
    if (meta["renderer"]!="surface_view" or len(periods)!=1 or periods[0]<=0
            or display["presentation_layer_count"]!=1):
        return dict(status="unsupported_display")
    period = periods[0]
    fps = float(meta["requested_fps"])
    if not isfinite(fps) or fps<=0:
        raise ValueError("invalid video fps")
    ratio = SECOND/(fps*period)
    multiple = round(ratio)
    if multiple<2 or abs(ratio-multiple)>.002*multiple:
        return dict(status="other_ratio")
    if not display["matchedPresentations"]:
        return dict(status="no_matches")
    edges,eligible,valid = grid(meta,rows,display,period)
    result = dict(status="ok",period_ns=period,multiple=multiple,shown=len(eligible),
                  valid=valid,holes=edges.count(None),ready=sum(eligible))
    for name,options in (("isolated",dict(isolated=True)),("sequence",{}),
                         ("strict",dict(strict=True))):
        count,n = best(edges,eligible,multiple,**options)
        result[name] = count
        result[name+"_runs"] = n
        result[name+"_ms"] = round(count*period/MS/len(eligible),7)
    return result


def analyze(path):
    trace, = path.glob("*-android-[0-9]*[0-9].csv")
    meta,rows = read_trace(trace)
    snapshot, = path.glob("*-compositor.json")
    if (not trace.stem.endswith("-"+meta["run_id"]) or
            snapshot.stem != "benchmark-"+meta["run_id"]+"-compositor"):
        raise ValueError("mixed trials")
    display = summarize(trace,json.loads(snapshot.read_text(encoding="utf-8")),details=True)
    return dict(fps=meta["requested_fps"],pacing=meta["pacing"],
                policy=meta.get("adaptive_lead_policy"),**screen(meta,rows,display))


def main():
    parser = ArgumentParser(description=__doc__)
    for key in ("m410","m49","m49e","output"):
        parser.add_argument(key,type=Path)
    args = parser.parse_args()
    data = []
    for cohort in ("m410","m49","m49e"):
        for trial,link,path,_ in runs(cohort,getattr(args,cohort)):
            data.append(dict(cohort=cohort,trial=trial,link=link,**analyze(path)))
    fields = dict.fromkeys(k for r in data for k in r)
    save_csv(args.output,[fields|r for r in data])


if __name__ == "__main__":
    main()
