"""Associate host spacing with known phone output decisions. Offline files only."""
import argparse
import json
from pathlib import Path

from fold_replay import runs, save_csv
from host_compression import SECOND, clean_batches, match, spacing_groups
from presentation_report import summarize
from trace_report import frame_events, read_trace


def disposition(events):
    if 5 not in events or (6 in events) == (7 in events):
        return None
    if events.get(7, events.get(6)) < events[5]:
        return None
    return int(7 in events)


def preceding(presents, holes, period):
    return {b:int(b-a > 1.5*period) for a,b in zip(presents, presents[1:])
            if b > a and not any(a < stop and start < b for start,stop in holes)}


def outcome(f, client, shown, gaps):
    decisions = [disposition(client.get(i, {})) for i in (f-1, f)]
    if None in decisions:
        return None
    if any(i in shown and d for i,d in zip((f-1,f), decisions)):
        raise ValueError("discarded and presented")
    display = [gaps.get(shown.get(i)) for i in (f-1,f)]
    return dict(any_discard=max(decisions), earlier=decisions[0], later=decisions[1],
                both_gaps=int(None not in display),
                any_long=max(display) if None not in display else None)


def analyze(batches, client, shown, gaps, period, trim):
    _, valid_ids, short, normal = spacing_groups(batches, period, trim)
    def prior(f):
        if f-1 not in valid_ids:
            return "unknown"
        return "long" if batches[f-1]["ready"]-batches[f-2]["ready"] > 1.5*period else "other"
    groups = {k:[] for k in ("long", "other", "unknown")}
    for f,g in match(batches,short,normal):
        groups[prior(f)].append((outcome(f,client,shown,gaps), outcome(g,client,shown,gaps),prior(g)))
    for group, rows in groups.items():
        valid = [(a,b) for a,b,_ in rows if a and b]
        complete = [(a,b) for a,b in valid if a["both_gaps"] and b["both_gaps"]]
        same = [(a,b) for a,b,p in rows if a and b and group == p != "unknown"
                and a["both_gaps"] and b["both_gaps"]]
        row = dict(prior=group, matched=len(rows), known=len(valid), joint_display=len(complete),
                   same_prior_display=len(same))
        for j,key in enumerate(("case_", "control_")):
            row[key+"known"] = sum(pair[j] is not None for pair in rows)
            row[key+"unilateral_discard"] = sum(pair[j]["any_discard"] for pair in rows if pair[j])
            for field in ("any_discard", "earlier", "later", "both_gaps"):
                row[key+field] = sum(pair[j][field] for pair in valid)
            row[key+"long"] = sum(pair[j]["any_long"] for pair in complete)
            row[key+"same_prior_long"] = sum(pair[j]["any_long"] for pair in same)
        yield row


def replay(root):
    for trial, link, folder, config in runs("m410", root):
        host, = [f for f in folder.glob("host-benchmark-*.csv") if not f.name.endswith("-source.csv")]
        trace, = folder.glob("*-android-[0-9]*[0-9].csv")
        snapshot, = folder.glob("*-compositor.json")
        header, rows = read_trace(host)
        meta, android = read_trace(trace)
        rid = meta["run_id"]
        if (not trace.stem.endswith("-"+rid) or snapshot.stem != "benchmark-"+rid+"-compositor"
                or float(header["framerate"]) != float(meta["requested_fps"])
                or float(config["fps"]) != float(meta["requested_fps"])):
            raise ValueError("inconsistent identity or stream period")
        begin, end = (int(meta[k]) for k in ("benchmark_start_ns","benchmark_end_ns"))
        client,_ = frame_events(r for r in android if begin <= int(r["time_ns"]) < end)
        batches = clean_batches(rows)
        display = summarize(trace,json.loads(snapshot.read_text(encoding="utf-8")),details=True)
        period = SECOND / float(meta["requested_fps"])
        gaps = (preceding(display["presentations"],display["unobservedSpans"],period)
                if display["presentation_layer_count"] == 1 else {})
        for trim in (0,5):
            for row in analyze(batches,client,display["matchedPresentations"],gaps,period,trim*SECOND):
                yield dict(trial=trial,link=link,policy=config["policy"],capture=config["capture"],
                           cap=config["cap"],host_loss=header["loss"],client_loss=meta["dropped"],
                           trim=trim,layers=display["presentation_layer_count"],**row)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    parser.add_argument("output",type=Path)
    args = parser.parse_args()
    save_csv(args.output, list(replay(args.archive)))
