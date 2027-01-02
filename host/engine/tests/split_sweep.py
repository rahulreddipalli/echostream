"""Reproducible factor screen. No device, codec or network access."""
import argparse
from pathlib import Path
from random import Random

from delivery_model import Frame, MS, SECOND, Path as Link, workload
from fold_replay import save_csv
from split_input import Cost, DIRECT, ARMS, compare, simulate, transport

RATES=((60000/1001,60000/1001),(60,120),(90,90),(90,120),(120,120))
PROFILES = {
    # Per packet us, depacketization us, submission us, decode us, credits
    "fast":(4,45,450,1400,4),
    "middle":(13,100,950,2750,3),
    "cpu":(32,220,1850,3000,3),
    "credit":(13,100,950,5600,1),
    "codec":(10,100,900,9200,2),
    "stall":(13,100,950,2750,2),
    "overload":(58,350,3600,7000,1),
}


def source(seed,fps,mbps,size,irregular):
    frames=workload(seed,fps,mbps,size,seconds=3)
    if not irregular:
        return frames
    rng=Random(seed+1000)
    return [Frame(f.ready+round(rng.uniform(0,.85)*SECOND/fps),f.blocks) for f in frames]


def resources(seed,n,profile,start):
    packet,dep,submit,decode,credits=PROFILES[profile]
    rng=Random(seed+2000)
    pause=(start,start+195*MS) if profile=="stall" else (0,0)
    def vary(us):
        return round(us*1000*rng.uniform(.75,1.25))
    return [Cost(vary(packet),vary(dep),vary(submit),vary(decode),credits,pause) for _ in range(n)]


def links(start):
    yield Link("fast",((0,940),)),start
    yield Link("serial",((0,240),)),start
    for ms in (65,127):
        resume=start+ms*MS
        yield Link("hold"+str(ms),((0,240),(start,0),(resume,240))),resume
    edge=start+100*MS
    yield Link("contention",((0,240),(start,36),(edge,240))),edge


def sweep(seeds):
    for seed in seeds:
        rng=Random(seed)
        start=SECOND+rng.randrange(73*MS)
        phase_fraction=rng.random()
        for fps,hz in RATES:
            period,display=SECOND/fps,SECOND/hz
            phase=round(display*phase_fraction)
            for mbps in (15,50,100):
                for irregular in (False,True):
                    frames=source(seed,fps,mbps,1400,irregular)
                    for link,resume in links(start):
                        units=transport(frames,1400,link)
                        for name in PROFILES:
                            costs=resources(seed,len(units),name,start)
                            base=simulate(units,costs,DIRECT)
                            for arm in ARMS:
                                result=simulate(units,costs,arm)
                                stats=compare(units,base,result,period,display,phase,resume)
                                yield dict(seed=seed,fps=round(fps,6),hz=round(hz,6),mbps=mbps,
                                           supply="jitter" if irregular else "steady",path=link.name,
                                           profile=name,policy=arm.name,**stats)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output",type=Path)
    parser.add_argument("seeds",type=int,nargs="+")
    args=parser.parse_args()
    records=list(sweep(args.seeds))
    fields=dict.fromkeys(k for row in records for k in row)
    save_csv(args.output,[fields|{k:round(v,7) if isinstance(v,float) else v
                                for k,v in row.items()} for row in records])
    print(len(records),"paired simulations")
