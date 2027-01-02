"""Offline M3 to M6 coupling. Never changes capture, pacing or user quality."""
import argparse
import csv
from itertools import groupby
from math import ceil
from pathlib import Path
from random import Random
from statistics import median

from delivery_model import Frame, Path as Link, transmit, MS
from fold_replay import save_csv

SIZE = 1408
WARM, SCORE = 64, 768
RATES = {30000:12,59940:30,90000:55,120000:90}
POLICIES = ("m2_0","m2_1","m31_0","m31_1")
CONFIDENCE = ("m2_0","m31_1","confidence_1")


def links(period,mbps):
    # Nominal bits per frame. Include parity in the queue size and service target.
    packets = ceil(1.2*mbps*period/(8000*SIZE))
    base = mbps*1.2
    service = [(0,ceil(1.65*base))]
    stops = [(0,ceil(2*base))]
    for i in range(91,WARM+SCORE,127):
        service.extend([(i*period,ceil(.53*base)),((i+6)*period,ceil(1.65*base))])
        stops.extend([(i*period,0),(i*period+48*MS,ceil(2*base))])
    return (Link("clean",((0,1000),),transit=MS),
            Link("tight",((0,ceil(1.12*base)),),2*packets,2*MS),
            Link("variable",tuple(service),3*packets,2*MS),
            Link("stop",tuple(stops),None,2*MS))


def demand(seed,stream,mbps):
    rng = Random(seed)
    # Indexed by source time, never by accepted-frame position.
    return [max(1,round(mbps*125000*1000/(SIZE*stream)*rng.uniform(.6,1.3)*
                        (2.5 if i%73==0 else 1))) for i in range(WARM+SCORE)]


def picture(ready,count):
    if not 1<=count<=4*212:
        raise ValueError("unsupported frame size")
    width = ceil(count/ceil(count/212))
    data = [min(count-i,width) for i in range(0,count,width)]
    return Frame(ready,tuple((n,max(2,(n+4)//5)) for n in data))


def percentile(xs,pct):
    return sorted(xs)[(len(xs)*pct-1)//100]


def measure(source,frames,result,p):
    if not frames or len(source)!=len(frames) or len(result.done)!=len(frames) or p<=0:
        raise ValueError("invalid inputs")
    lo = next(i for i,f in enumerate(frames) if f.ready>=WARM*p)
    idx = range(lo,len(frames))
    ok = [i for i in idx if result.done[i] is not None]
    if len(ok)<2:
        raise ValueError("insufficient complete frames")
    age = [(result.done[i]-source[i])/p for i in ok]
    first = [(result.first[i]-frames[i].ready)/p for i in ok]
    last = [(result.done[i]-frames[i].ready)/p for i in ok]
    gaps = [(result.done[j]-result.done[i])/p for i,j in zip(ok,ok[1:])]
    data = [sum(n for n,k in f.blocks) for f in frames]
    wire = [sum(n+k for n,k in f.blocks) for f in frames]
    scale = SIZE*8000/(SCORE*p)
    return dict(emitted=len(idx),complete=len(ok),missing=len(idx)-len(ok),
                ideal_missing=sum(result.ideal[i] is None for i in idx),
                peak=result.peak,all_drops=result.drops,
                payload=scale*sum(data[i] for i in idx),wire=scale*sum(wire[i] for i in idx),
                goodput=scale*sum(data[i] for i in ok),
                first50=median(first),last95=percentile(last,95),age50=median(age),
                age95=percentile(age,95),gap99=percentile(gaps,99),worst=max(gaps),
                short=100*sum(x<.75 for x in gaps)/len(gaps),
                long=100*sum(x>1.5 for x in gaps)/len(gaps),
                drain=max(0,(result.done[ok[-1]]-(WARM+SCORE)*p)/p))


def redistribute(frames):
    """Noncausal timing control for whole-train drop counts only."""
    if len(frames)<2:
        raise ValueError("too few outputs")
    start = frames[0].ready
    span = frames[-1].ready-start
    if span<len(frames)-1:
        raise ValueError("invalid span")
    return [Frame(start+i*span//(len(frames)-1),f.blocks) for i,f in enumerate(frames)]


def exposure(frames):
    """Verify the control preserves load, endpoints and packet-size order."""
    sizes = [sum(n+k for n,k in f.blocks) for f in frames]
    return dict(count=len(frames),packets=sum(sizes),start=frames[0].ready,end=frames[-1].ready,
                weighted=sum(i*n for i,n in enumerate(sizes,1)))


def run(path, timing_control=False, policies=POLICIES):
    seen = set()
    with path.open(encoding="utf-8-sig",newline="") as f:
        reader = csv.reader(f)
        if next(reader)!=("seed,hz1000,regime,pressure,picker,bypass,period,source_id,arrival,output"
                          .split(",")):
            raise ValueError("wrong schema")
        for key,group in groupby(reader,lambda v:tuple(v[:6])):
            if key in seen:
                raise ValueError("split block")
            seen.add(key)
            seed,hz,regime,pressure = map(int,key[:4])
            policy = "_".join(key[4:])
            if policy not in policies:
                raise ValueError("unknown policy")
            p = 10**12//hz
            mbps = RATES[hz]
            sizes = demand(seed,hz,mbps)
            frames,source = [],[]
            previous = 0
            for row in group:
                period,identity,arrival,output = map(int,row[6:])
                if (period!=p or identity<=previous or not 0<=arrival<=output<(WARM+SCORE)*p
                        or frames and (output<=frames[-1].ready or arrival<=source[-1])):
                    raise ValueError("invalid output order")
                source.append(arrival)
                frames.append(picture(output,sizes[arrival//p]))
                previous = identity
            train = exposure(frames)
            if timing_control:
                frames = redistribute(frames)
                if exposure(frames)!=train:
                    raise ValueError("timing control changed exposure")
            for link in links(p,mbps):
                if timing_control and link.name not in ("tight","variable"):
                    continue
                receipt = transmit(frames,SIZE,link)
                if timing_control:
                    stats = dict(all_drops=receipt.drops)
                else:
                    stats = measure(source,frames,receipt,p)
                yield dict(seed=seed,hz=hz,mbps=mbps,regime=regime,pressure=pressure,
                           policy=policy,link=link.name,**train,**stats)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--confidence", action="store_true")
    parser.add_argument("--timing-control",action="store_true",
                        help="noncausal equally spaced train, whole-train drops only")
    for name in ("screen","holdout","output"):
        parser.add_argument(name,type=Path)
    args = parser.parse_args()
    rows = []
    for path in (args.screen,args.holdout):
        rows.extend(run(path,args.timing_control,CONFIDENCE if args.confidence else POLICIES))
        print(len(rows),flush=True)
    save_csv(args.output,rows)


if __name__=="__main__":
    main()
