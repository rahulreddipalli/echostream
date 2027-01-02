"""Locate stalls within original packet sequences. No cross-clock timestamp subtraction."""
import argparse
from collections import defaultdict
from pathlib import Path

from delivery_audit import anchor
from delivery_pairs import analyze_run
from fold_replay import DOCS, load_csv, runs, save_csv
from group_opportunity import observed
from receive_report import HEADER, MS, RECEIPT
from trace_report import read_trace


def receipts(path,wanted):
    groups = defaultdict(list)
    complete = {}
    with path.open("rb") as src:
        data = src.read(HEADER.size)
        if len(data) != HEADER.size:
            raise ValueError("short EXR1")
        magic,count,omitted,size = HEADER.unpack(data)
        if magic != b"EXR1" or size != RECEIPT.size or path.stat().st_size != HEADER.size+count*size:
            raise ValueError("invalid EXR1")
        for chunk in iter(lambda:src.read(size*8192),b""):
            for read,kernel,f,seq,length,_,_ in RECEIPT.iter_unpack(chunk):
                if f not in wanted:
                    continue
                if length:
                    groups[f].append((read,seq,kernel,f in complete))
                else:
                    complete.setdefault(f,read)
    return groups,complete,omitted


def location(f, data, batches, period):
    groups,complete,omitted = data
    if omitted:
        return dict(status="trace_omitted")
    if any(i not in batches for i in range(f-2,f+2)):
        return dict(status="missing_host")
    if any(batches[i]["end"]>batches[i+1]["start"] for i in range(f-2,f+1)):
        return dict(status="overlap")
    if any(i not in complete for i in (f-1,f)):
        return dict(status="incomplete")
    starts = {}
    for i in range(f-2,f+2):
        b = batches[i]
        rec = groups.get(i,())
        if len(rec)!=b["packets"]:
            return dict(status="missing_or_extra")
        first = anchor([(r,s,k) for r,s,k,_ in rec],b["packets"])
        if first is None or (i>f-2 and first != (starts[i-1]+batches[i-1]["packets"])%65536):
            return dict(status="unanchored")
        starts[i]=first
    ordered = []
    for i in (f-1,f):
        b = batches[i]
        if b["fallback"] or b["counts"] != [n for _,n in b["requests"]]:
            return dict(status="ambiguous_batch")
        send = [(j,t) for j,(t,n) in enumerate(b["requests"]) for _ in range(n)]
        if len(send)!=b["packets"]:
            return dict(status="bad_totals")
        for offset,(read,seq,kernel,tail) in enumerate(groups[i]):
            if seq!=(starts[i]+offset)%65536 or not 0<kernel<=read:
                return dict(status="unordered_or_missing")
            j,t = send[offset]
            ordered.append((i,j,t,kernel,read,tail))
    intervals = []
    peak = 0
    inversion = 0
    reversed_count = 0
    for a,b in zip(ordered,ordered[1:]):
        if b[2]<a[2] or b[4]<a[4]:
            return dict(status="reversed_request_or_read")
        peak = max(peak,a[3])
        inversion = max(inversion,peak-b[3])
        reversed_count += b[3]<a[3]
        label = "between_frames" if a[0]!=b[0] else "between_batches" if a[1]!=b[1] else "inside_batch"
        gap,host = b[3]-a[3],b[2]-a[2]
        intervals.append((gap-host,label,gap,host,b[4]-a[4],a[5],b[5],b[0]-f))
    if not intervals or period <= 0:
        raise ValueError("invalid packet window")
    excess,label,gap,host,read,left,right,relative = max(intervals,key=lambda a:a[0])
    other = max((d for d,kind,*_ in intervals if kind != label),default=None)
    large = {kind:sum(x>=2*period and location==kind for x,location,*_ in intervals)
             for kind in ("inside_batch","between_batches","between_frames")}
    return dict(status="reversed" if inversion else "ok",
                reversed_count=reversed_count, inversion_ns=inversion,
                class_margin_ns=excess-other if other is not None else None,
                threshold_margin_ns=round(excess-2*period),
                packets=len(ordered),late=sum(t[-1] for t in ordered),
                location=label,relative=relative,kernel_ms=gap/MS,host_ms=host/MS,read_ms=read/MS,
                excess_ms=excess/MS,large=int(excess>=2*period),
                left_after=int(left),right_after=int(right),**large)


def collect(roots):
    prior = load_csv(DOCS/"fold5-delivery-pairs.csv")
    out = []
    for cohort,root in roots.items():
        for trial,link,folder,_ in runs(cohort,root):
            eligible = {float(r["start_s"]):r for r in prior if r["cohort"]==cohort and r["trial"]==trial
                        and r["core"]==r["delivery_screen"]=="1" and r["status"]=="matched"}
            if not eligible:
                continue
            trace, = [f for f in folder.glob("host-benchmark-*.csv") if not f.name.endswith("-source.csv")]
            meta,rows = read_trace(trace)
            _,verified = observed(rows)
            def inspect(path,fps,packets,batches,selected,client,shown):
                wanted = {j for _,case,control in selected for i in (case,control) if i is not None
                          for j in range(i-2,i+2)}
                data = receipts(path,wanted)
                for row,f,g in selected:
                    start = round(row["start_s"],6)
                    if start not in eligible:
                        continue
                    ref = eligible[start]
                    if not row["delivery_screen"] or g is None or (
                            float(ref["control_start_s"])!=round(row["control_start_s"],6)
                            or float(ref["complete_ms"])!=round(row["complete_ms"],6)):
                        raise ValueError("unverified match")
                    for role,i in (("case",f),("control",g)):
                        out.append(dict(cohort=cohort,trial=trial,link=link,start_s=start,role=role,
                                        fps=fps,host_loss=meta["loss"],
                                        **location(i,data,verified,1e9/fps)))
            size = len(out)
            analyze_run(folder,inspect)
            if len(out)-size != 2*len(eligible):
                raise ValueError("incomplete comparison")
    return out


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for k in ("m410","m49","m49e","output"):
        parser.add_argument(k,type=Path)
    args=parser.parse_args()
    rows=collect({k:getattr(args,k) for k in ("m410","m49","m49e")})
    fields=dict.fromkeys(k for r in rows for k in r)
    save_csv(args.output,[fields | r for r in rows])
