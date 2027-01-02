"""Upper bound on within-frame pacing opportunities from observed packet batches."""
import argparse
from collections import Counter, defaultdict
from pathlib import Path

from delivery_pairs import analyze_run
from fold_replay import DOCS, load_csv, runs, save_csv
from host_compression import SECOND, clean_batches
from trace_report import read_trace


def minimum_threshold(max_batch):
    """Largest observed batch constrains block size even across FEC blocks."""
    if not 1 <= max_batch <= 64:
        raise ValueError("invalid batch size")
    largest_block = 65536 // max_batch
    return 100000 // largest_block


def possible_check(counts, max_batch=None):
    """First batch checks the anchor. A further check needs enough *prior* packets."""
    if not counts or any(n < 1 for n in counts):
        raise ValueError("missing packets")
    observed = max(counts)
    bound = observed if max_batch is None else max_batch
    if observed > bound:
        raise ValueError("invalid batch bound")
    return sum(counts[:-1]) >= minimum_threshold(bound)


def ordered_counts(events):
    """Check sender publication order. Equal timestamps do not sort packet counts."""
    if len(events) < 6 or [r[0] for r in events[:2]] != [5,7] or [r[0] for r in events[-2:]] != [6,11]:
        return None
    if any(t <= 0 for _,t,_ in events) or any(a[1] > b[1] for a,b in zip(events,events[1:])):
        return None
    counts = []
    i = 2
    while i < len(events)-2:
        k,_,n = events[i]
        if k != 8 or not 1 <= n <= 64:
            return None
        counts.append(n)
        i += 1
        if events[i][0] == 9:
            if events[i][2] != n:
                return None
            i += 1
        if events[i][0] != 10:
            return None
        i += 1
    return counts if sum(counts) == events[-2][2] else None


def observed(rows):
    sender = defaultdict(list)
    seen = set()
    host = []
    for row in rows:
        stage, f = int(row["stage"]), int(row["frame"])
        if 4 <= stage <= 12:
            seen.add(f)
            host.append(row)
        if 5 <= stage <= 12:
            sender[f].append((stage,int(row["time_ns"]),int(row["value"])))
    batches = clean_batches(host)
    verified = {}
    for f,b in batches.items():
        counts = ordered_counts(sender[f])
        if counts and b["ready"] <= sender[f][0][1]:
            verified[f] = dict(b,counts=counts)
    return seen,verified


def summarize(seen, verified, fps):
    if not verified or fps <= 0:
        raise ValueError("no observable demand")
    capacity = max(max(b["counts"]) for b in verified.values())
    anchor = min(b["ready"] for b in verified.values())
    duration = max(b["ready"] for b in verified.values()) - anchor + SECOND/fps
    counters = Counter(single=0,double=0,multi=0,possible=0,possible_fixed=0)
    for b in verified.values():
        counts = b["counts"]
        counters["single" if len(counts) == 1 else "double" if len(counts) == 2 else "multi"] += 1
        counters["possible"] += possible_check(counts)
        counters["possible_fixed"] += possible_check(counts,capacity)
        counters.update(packets=b["packets"],parity=b["fec"],fallback=b["fallback"],
                        requests=len(counts),encoded_bytes=b["encoded"])
    return dict(observed=len(seen),valid=len(verified),rejected=len(seen)-len(verified),
                largest_batch=capacity,min_packets_ms=minimum_threshold(capacity),
                measured_mbps=round(8000*counters["encoded_bytes"]/duration,5),**counters)


def incidents(folder, eligible, verified, capacity):
    result = []
    def inspect(path,fps,packets,batches,selected,client,shown):
        for row,f,g in selected:
            start = round(row["start_s"],6)
            if start not in eligible:
                continue
            frozen = eligible[start]
            if (not row["delivery_screen"] or g is None
                    or round(row["control_start_s"],6) != float(frozen["control_start_s"])
                    or round(row["complete_ms"],6) != float(frozen["complete_ms"])):
                raise ValueError("incident mismatch")
            for role,i in (("case",f),("control",g)):
                for relative in (-1,0,1,2,3):
                    b = verified.get(i+relative)
                    counts = b["counts"] if b else []
                    result.append(dict(start_s=start,role=role,relative=relative,valid=int(bool(b)),
                        packets=sum(counts) if counts else None,requests=len(counts) if counts else None,
                        possible=int(possible_check(counts)) if counts else None,
                        possible_fixed=int(possible_check(counts,capacity)) if counts else None))
    analyze_run(folder,inspect)
    if len(result) != 10*len(eligible):
        raise ValueError("incomplete incident selection")
    return result


def replay(roots):
    old = load_csv(DOCS/"fold5-delivery-pairs.csv")
    sessions,events = [],[]
    for cohort,root in roots.items():
        for trial,link,folder,_ in runs(cohort,root):
            trace, = [f for f in folder.glob("host-benchmark-*.csv") if not f.name.endswith("-source.csv")]
            meta,rows = read_trace(trace)
            fps = float(meta["framerate"])
            seen,verified = observed(rows)
            stats = summarize(seen,verified,fps)
            labels = dict(cohort=cohort,trial=trial,link=link,fps=fps)
            sessions.append(dict(**labels,host_loss=meta["loss"],host_kbps=meta["bitrate_kbps"],**stats))
            eligible = {float(r["start_s"]):r for r in old if r["cohort"]==cohort and r["trial"]==trial
                        and r["core"]==r["delivery_screen"]=="1" and r["status"]=="matched"}
            if eligible:
                events.extend(dict(**labels,**r) for r in incidents(folder,eligible,verified,stats["largest_batch"]))
    return sessions,events


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("m410","m49","m49e","outdir"):
        parser.add_argument(name,type=Path)
    args = parser.parse_args()
    sessions,events = replay({k:getattr(args,k) for k in ("m410","m49","m49e")})
    save_csv(args.outdir/"group-opportunity.csv",sessions)
    save_csv(args.outdir/"group-incidents.csv",events)
