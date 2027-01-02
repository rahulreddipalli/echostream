"""Offline receiver critical path, separated from work after FEC completion."""
import argparse
from collections import Counter,defaultdict
from math import ceil
from pathlib import Path

from fold_replay import runs, save_csv
from group_opportunity import observed
from receive_report import MS,HEADER,RECEIPT
from trace_report import read_trace


def load(path):
    groups,done,next_read = defaultdict(list),{},{}
    pending = None
    ordinal = 0
    with path.open("rb") as fp:
        data = fp.read(HEADER.size)
        if len(data)!=HEADER.size:
            raise ValueError("missing header")
        magic,count,omitted,size = HEADER.unpack(data)
        if magic!=b"EXR1" or size!=RECEIPT.size or path.stat().st_size!=HEADER.size+count*size:
            raise ValueError("invalid EXR1 file")
        for chunk in iter(lambda:fp.read(8192*size),b""):
            for read,kernel,f,seq,n,wait,process in RECEIPT.iter_unpack(chunk):
                if not n:
                    done[f] = (len(groups[f]),read) if f not in done else None
                    pending = f
                    continue
                if pending is not None:
                    if wait != 0xffffffff:
                        next_read[pending] = (f,read-wait)
                    pending = None
                groups[f].append((read,kernel,seq,wait,process,ordinal))
                ordinal+=1
    return groups,done,next_read,omitted


def metric(records,done,expected):
    if not done or not 1<=done[0]<=len(records) or len(records)!=expected:
        return "incomplete",{}
    n,t=done
    seq,ordinal=records[0][2],records[0][5]
    latest = previous = 0
    strict = True
    for j,(r,k,s,w,p,o) in enumerate(records):
        if o!=ordinal+j or s!=(seq+j)%65536:
            return "sequence",{}
        if (w==0xffffffff or p==0xffffffff or r-w<previous or
                (j<n and r+p>t) or (j>=n and r-w<t)):
            return "read_order",{}
        if not 0<k<=r:
            return "stamp",{}
        if j<n:
            if k<latest:
                strict=False
            latest=max(latest,k)
        previous=r
    r,k,_,w,p,_=records[n-1]
    start=r-w
    return "ok",dict(critical=t-latest,ordered=t-k,queued=max(0,start-latest),
                     read=r-max(start,latest),processing=p,finish=t-r-p,
                     after_read=t-r,tail=records[-1][0]-t if len(records)>n else 0,
                     strict=strict,pre=n)


def summarize(groups,done,following,omitted,batches,period):
    c=Counter(frames=len(batches),valid=0,strict=0,stamp=0,incomplete=0,
              sequence=0,read_order=0,omitted=omitted,overlap=0,overlap_ms=0,comparable=0)
    times=defaultdict(list)
    for f,b in batches.items():
        if omitted:
            break
        status,v=metric(groups.get(f,()),done.get(f),b["packets"])
        if status!="ok":
            c[status]+=1
            continue
        c["valid"]+=1
        strict=v.pop("strict")
        c["strict"]+=strict
        c["tail_packets"]+=b["packets"]-v.pop("pre")
        for k,delta in v.items():
            times[k].append(delta)
            c[k+"_ms"]+=delta>=MS
        critical=v["critical"]
        c["critical_tenth"]+=critical>=period/10
        c["critical_early"]+=critical>=MS-50000
        c["critical_late"]+=critical>=MS+50000
        c["queued_any"]+=v["queued"]>0
        if strict:
            times["strict_critical"].append(critical)
        if f not in following:
            continue
        nxt,started=following[f]
        t=done[f][1]
        if started<t or nxt not in (f,f+1):
            continue
        key="same" if f==nxt else "later"
        c[key]+=1
        c[key+"_slow"]+=started-t>=MS
        times[key].append(started-t)
        if f+1 in groups and groups[f+1]:
            r,k,s,_,_,o=groups[f+1][0]
            last=groups[f][-1]
            if 0<k<=r and s==(last[2]+1)%65536 and o==last[5]+1:
                c["comparable"]+=1
                c["overlap"]+=k<started
                c["overlap_ms"]+=started-max(k,t)>=MS
    for key,values in times.items():
        values.sort()
        for p in (50,95,99):
            c[key+"_p"+str(p)]=round(values[ceil(len(values)*p/100)-1]/MS,6)
    return dict(c)


def replay(roots):
    for cohort,root in roots.items():
        for trial,link,folder,config in runs(cohort,root):
            host,=[p for p in folder.glob("host-benchmark-*.csv") if not p.name.endswith("-source.csv")]
            meta,rows=read_trace(host)
            _,batches=observed(rows)
            path,=folder.glob("*-rx.bin")
            fps=float(meta["framerate"])
            row=summarize(*load(path),batches,1e9/fps)
            yield dict(cohort=cohort,trial=trial,link=link,fps=fps,
                       build=config["build"] if config else cohort,host_loss=meta["loss"],**row)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    for k in ("m410","m49","m49e","output"):
        parser.add_argument(k,type=Path)
    args=parser.parse_args()
    data=list(replay({k:getattr(args,k) for k in ("m410","m49","m49e")}))
    keys=dict.fromkeys(k for row in data for k in row)
    save_csv(args.output,[keys | r for r in data])
