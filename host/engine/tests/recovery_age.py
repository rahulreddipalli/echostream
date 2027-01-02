"""Paired offline elapsed times. Absolute host-to-client offsets are never estimated."""
import argparse
from bisect import bisect_right
import json
from math import ceil
from pathlib import Path
from statistics import median

from compression_outcomes import disposition
from delivery_audit import timing
from delivery_pairs import analyze_run
from fold_replay import DOCS, load_csv, runs, save_csv
from host_compression import MS, SECOND
from presentation_report import summarize
from recovery_slots import screen, window
from trace_report import read_trace


def reference(presents, by_time, batches, holes, onset, begin, quiet=True):
    """Latest full prior second with observed margins. Immediate has no gap guard."""
    limit = onset - SECOND if quiet else onset
    earliest = begin + (2 if quiet else 1)*SECOND
    if limit < earliest:
        return []
    bad = holes + [(a,b) for a,b in zip(presents,presents[1:]) if b-a >= 50*MS]
    ends = [limit]
    if quiet:
        # Any earlier eligible interval can end no later than the last
        # blocking observation minus its one-second safety margin.
        ends += sorted({a-SECOND for a,b in bad if earliest <= a-SECOND < limit}, reverse=True)
    for stop in ends:
        start = stop - SECOND
        if quiet and any(start-SECOND < b and a < stop+SECOND for a,b in bad):
            continue
        if any(start < b and a < stop for a,b in holes):
            continue
        indices = [by_time[t] for t in presents if start <= t < stop and by_time.get(t) in batches]
        if len(indices) < 20 or any(i >= j for i,j in zip(indices,indices[1:])):
            continue
        return indices
    return []


def age_bounds(f, anchors, shown, batches, ppm=500):
    """Median difference of elapsed times with sensitivity to relative rate error."""
    if ppm < 0 or not anchors or f not in batches:
        raise ValueError("missing reference or invalid drift")
    samples = []
    for ref in anchors:
        host_dt = batches[f]["ready"] - batches[ref]["ready"]
        local_dt = shown[f] - shown[ref]
        if min(host_dt,local_dt) < 0:
            raise ValueError("reversed clock or identity")
        samples.append((local_dt-host_dt, host_dt*ppm/1_000_000))
    return tuple(median(d + sign*e for d,e in samples) for sign in (-1,0,1))


def timing_values(rows, begin, end):
    values = {}
    for r in rows:
        k,t = int(r["stage"]),int(r["time_ns"])
        if k in (22,23,28) and begin <= t < end:
            e = values.setdefault(int(r["frame"]),{})
            e[k] = int(r["value"]) if k not in e else 0
    return values


def replacement(f, first, second_id, refresh, client, values):
    """Retrospective feasibility at the observed target, not a scheduling strategy."""
    prediction = values.get(f,{})
    target, deadline = (prediction.get(k,0) for k in (22,23))
    submit = client.get(f,{}).get(6)
    if not refresh or not 0 < deadline < target or not submit or submit > first:
        return dict(timing="unavailable")
    out = dict(timing="late" if submit > deadline else "eligible",
               slack_ms=(deadline-submit)/MS, target_error_ms=(first-target)/MS)
    if submit > deadline:
        return out
    nxt = client.get(f+1,{}).get(5)
    ready = values.get(f+1,{}).get(28)
    if nxt is None or nxt < submit:
        return out
    out.update(next_ms=(nxt-submit)/MS, next_before=int(nxt <= deadline),
               next_guard=int(4*(deadline-nxt) >= refresh))
    if ready and ready >= nxt:
        out.update(ready_before=int(ready <= deadline),
                   ready_guard=int(4*(deadline-ready) >= refresh))
        if second_id is not None:
            out["ordered_guard"] = int(out["ready_guard"] and second_id > f+1)
    return out


def recover(f, done, onset, period, presents, shown, holes, batches, client, begin, quiet,
            refresh=None, values=None):
    by_time = {t:i for i,t in shown.items()}
    pos = bisect_right(presents,onset)
    if (len(by_time) != len(shown) or pos == 0 or presents[pos-1] != onset
            or pos == len(presents) or period <= 0):
        raise ValueError("ambiguous presentation boundary")
    first = presents[pos]
    selected = by_time.get(first)
    if selected is None or selected < f or done > first or any(
            onset < b and a < first for a,b in holes):
        return dict(status="unmatched_boundary")
    anchors = reference(presents,by_time,batches,holes,onset,begin,quiet)
    row = dict(reference_n=len(anchors), first_ms=(first-done)/MS,
               first_skip=selected-f, done_after_onset_ms=(done-onset)/MS,
               initial_discard=disposition(client.get(f, {})),
               displayed_delayed=int(selected == f))
    second_id = None
    if pos+1 < len(presents):
        second = presents[pos+1]
        if second-first < 50*MS and not any(first < b and a < second for a,b in holes):
            second_id = by_time.get(second)
    row.update(replacement(selected,first,second_id,refresh,client,values or {}))
    for k,key in ((5,"output"),(6,"submit")):
        ts = client.get(selected,{}).get(k)
        if ts is not None and done <= ts <= first:
            row[key+"_ms"] = (ts-done)/MS
    if not anchors:
        return dict(row,status="no_reference")
    row["reference_end_before_s"] = (onset-shown[anchors[-1]])/SECOND
    streak = [0,0,0]
    previous,prev_t = None,onset
    status = "end"
    for index,t in enumerate(presents[pos:],pos):
        if t != first and t-prev_t >= 50*MS:
            status = "new_gap"
            break
        if any(prev_t < b and a < t for a,b in holes):
            status = "unobserved"
            break
        i = by_time.get(t)
        if i is None or i not in batches or (previous is not None and i <= previous):
            status = "identity"
            break
        ages = age_bounds(i,anchors,shown,batches)
        if t == first:
            row.update(age_low_ms=ages[0]/MS, age_ms=ages[1]/MS, age_high_ms=ages[2]/MS)
        if previous is not None and i != previous+1:
            streak = [0,0,0]
        for j,label in enumerate(("early_ms","normal_ms","late_ms")):
            streak[j] = streak[j]+1 if ages[j] <= period else 0
            if streak[j] == 3:
                row.setdefault(label,(t-done)/MS)
                if j == 1:
                    row.setdefault("streak_start_ms",(presents[index-2]-done)/MS)
        previous,prev_t = i,t
        if "late_ms" in row:
            status = "recovered"
            break
    return dict(row,status=status)


def replay(cohort, root, slots=None, candidates=None):
    prior = load_csv(DOCS/"fold5-delivery-audit.csv")
    pairs = {(r["trial"],float(r["start_s"])):r for r in load_csv(DOCS/"fold5-delivery-pairs.csv")
             if r["cohort"] == cohort}
    for trial, link, folder, config in runs(cohort, root):
        eligible = [r for r in prior if r["cohort"] == cohort and r["trial"] == trial
                    and r["core"] == r["delivery_screen"] == r["receipt_compressed"] == "1"]
        if not eligible:
            continue
        trace, = folder.glob("*-android-[0-9]*[0-9].csv")
        snapshot, = folder.glob("*-compositor.json")
        meta, android = read_trace(trace)
        begin = int(meta["benchmark_start_ns"])
        values = timing_values(android,begin,int(meta["benchmark_end_ns"]))
        display = summarize(trace,json.loads(snapshot.read_text(encoding="utf-8")),details=True)
        if display["presentation_layer_count"] != 1:
            raise ValueError("ambiguous display")
        rates = display["display_refresh_periods_ns"]
        refresh = rates[0] if len(rates) == 1 and rates[0] > 0 else None
        results = []
        def inspect(path,fps,packets,batches,selected,client,shown):
            pending = None if candidates is None else candidates.get((cohort,trial))
            for row,f,g in selected:
                match = [a for a in eligible if float(a["start_s"]) == round(row["start_s"],6)]
                if not match:
                    continue
                if len(match) != 1 or g is None or not row["delivery_screen"]:
                    raise ValueError("case changed")
                frozen = pairs[trial,float(match[0]["start_s"])]
                if (float(frozen["control_start_s"]) != round(row["control_start_s"],6)
                        or float(frozen["complete_ms"]) != round(row["complete_ms"],6)
                        or not timing(f,max(3,ceil(fps/4)),fps,packets,batches).get("compressed")):
                    raise ValueError("changed control or receipt identity")
                for mode in ("quiet","immediate"):
                    output = dict(cohort=cohort,trial=trial,pacing=meta["pacing"],start_s=round(row["start_s"],6),
                                  mode=mode,fps=fps,gap_ms=row["display_gap_ms"])
                    for prefix,i,key in (("case_",f,"start_s"), ("control_",g,"control_start_s")):
                        start = begin+round(SECOND*row[key])
                        if pending is not None and mode == "quiet":
                            from pending_recovery import compare
                            ids = window(display["presentations"],shown,display["unobservedSpans"],start)
                            pending["scores"].append(dict(cohort=cohort,trial=trial,fps=fps,
                                start_s=output["start_s"],role=prefix.rstrip("_"),
                                **compare(ids,batches,pending["trials"],SECOND/fps)))
                        if slots is not None and mode == "quiet":
                            for guard in (.25,0):
                                result = screen(display["presentations"],shown,display["unobservedSpans"],
                                                start,batches,client,values,refresh,SECOND/fps,guard)
                                slots.append(dict(cohort=cohort,trial=trial,pacing=meta["pacing"],
                                                  start_s=output["start_s"],fps=fps,
                                                  role=prefix.rstrip("_"), **result))
                        fields = recover(i,packets[i]["done"],start,SECOND/fps,
                                         display["presentations"],shown,display["unobservedSpans"],
                                         batches,client,begin,mode=="quiet",refresh,values)
                        output.update({prefix+k:v for k,v in fields.items()})
                    for k in ("first_ms","normal_ms","streak_start_ms","age_ms","submit_ms","output_ms"):
                        if "case_"+k in output and "control_"+k in output:
                            output["excess_"+k] = output["case_"+k]-output["control_"+k]
                    results.append(output)
        analyze_run(folder,inspect)
        if len(results) != 2*len(eligible):
            raise ValueError("incomplete incident matches")
        yield from results


def export(path, rows):
    if not rows:
        raise ValueError("no observations")
    fields = dict.fromkeys(k for r in rows for k in r)
    save_csv(path, [fields | {k:round(v,6) if isinstance(v,float) else v
                              for k,v in r.items()} for r in rows])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for k in ("m410","m49","output"):
        parser.add_argument(k,type=Path)
    parser.add_argument("--slots",type=Path)
    args = parser.parse_args()
    slots = [] if args.slots else None
    rows = [r for k in ("m410","m49") for r in replay(k,getattr(args,k),slots)]
    export(args.output,rows)
    if args.slots:
        export(args.slots,slots)
