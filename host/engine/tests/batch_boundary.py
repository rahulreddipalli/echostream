"""Offline packet boundary screen using ordered originals, including late parity."""
import argparse
from collections import Counter,defaultdict
from math import ceil
from pathlib import Path

from batch_gaps import receipts
from fold_replay import runs,save_csv
from group_opportunity import observed
from receive_report import MS
from trace_report import read_trace


def category(b):
    if len(b["counts"])==1:
        return "single"
    if len(b["counts"])==2 and b["counts"][0]==46:
        return "split"
    return "other"


def reject(f,b,group,complete,omitted):
    if omitted:
        return "omitted"
    if b["fallback"] or [n for _,n in b["requests"]]!=b["counts"]:
        return "ambiguous"
    if len(group)!=b["packets"] or not complete or len(group)<2:
        return "incomplete"
    first=group[0][1]
    for offset,(r,s,k,tail) in enumerate(group):
        if s!=(first+offset)%65536:
            return "sequence"
        if not 0<k<=r:
            return "invalid_stamp"
        if (offset and r<group[offset-1][0]) or (r<complete if tail else r>complete):
            return "read_order"
    return None


def interval(c,series,label,left,right,host,strict):
    kernel=right[2]-left[2]
    read=right[0]-left[0]
    c[label+"_read_high"]+=read-host>=MS
    c[label+"_tail"]+=right[3]
    c[label+"_ties"]+=kernel==0
    if kernel<0:
        c[label+"_back"]+=1
        return None
    extra=kernel-host
    c[label+"_n"]+=1
    c[label+"_high"]+=extra>=MS
    c[label+"_lower"]+=extra>=MS+50000
    c[label+"_upper"]+=extra>=MS-50000
    c[label+"_strict"]+=strict
    c[label+"_strict_high"]+=strict and extra>=MS
    series[label+"_kernel"].append(kernel)
    series[label+"_extra"].append(extra)
    return extra


def analyze(group,b,c,series):
    strict=all(group[j-1][2]<=group[j][2] for j in range(1,len(group)))
    c["valid"]+=1
    c["strict"]+=strict
    c["packets"]+=len(group)
    c["parity"]+=b["fec"]
    host=b["requests"][-1][0]-b["requests"][0][0]
    series["requests"].append(host)
    series["span_read"].append(group[-1][0]-group[0][0])
    interval(c,series,"span",group[0],group[-1],host,strict)
    if category(b)=="single":
        i=len(group)//2
        interval(c,series,"mid",group[i-1],group[i],0,strict)
    elif category(b)=="split":
        edge=interval(c,series,"edge",group[45],group[46],host,strict)
        near=interval(c,series,"near",group[44],group[45],0,strict)
        mid=interval(c,series,"mid",group[22],group[23],0,strict)
        if None not in (edge,near,mid):
            c["joint"]+=1
            c["joint_edge"]+=edge>=MS
            c["joint_near"]+=near>=MS
            c["joint_mid"]+=mid>=MS


def summarize(groups,complete,omitted,batches):
    for kind in ("single","split","other"):
        c=Counter()
        series=defaultdict(list)
        for f,b in batches.items():
            if category(b)!=kind:
                continue
            c["frames"]+=1
            group=groups.get(f,())
            why=reject(f,b,group,complete.get(f),omitted)
            if why:
                c[why]+=1
            else:
                analyze(group,b,c,series)
        if not c["frames"]:
            continue
        for key in ("valid","strict","omitted","ambiguous","incomplete","sequence","invalid_stamp","read_order"):
            c.setdefault(key,0)
        for k,values in series.items():
            values.sort()
            for p in (50,95):
                c[k+"_p"+str(p)+"_ms"]=round(values[ceil(p*len(values)/100)-1]/MS,6)
        yield dict(kind=kind,**c)


def replay(roots):
    for cohort,root in roots.items():
        for trial,link,folder,config in runs(cohort,root):
            trace, = [f for f in folder.glob("host-benchmark-*.csv") if not f.name.endswith("-source.csv")]
            meta,rows=read_trace(trace)
            _,batches=observed(rows)
            rx, = folder.glob("*-rx.bin")
            android, = folder.glob("*-android-[0-9]*[0-9].csv")
            if rx.stem != android.stem+"-rx":
                raise ValueError("archive mismatch")
            data=receipts(rx,batches)
            for row in summarize(*data,batches):
                yield dict(cohort=cohort,trial=trial,link=link,fps=meta["framerate"],
                           build=config["build"] if config else cohort,host_loss=meta["loss"],**row)


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    for k in ("m410","m49","m49e","output"):
        parser.add_argument(k,type=Path)
    args=parser.parse_args()
    rows=list(replay({k:getattr(args,k) for k in ("m410","m49","m49e")}))
    keys=dict.fromkeys(k for row in rows for k in row)
    save_csv(args.output,[keys | row for row in rows])
