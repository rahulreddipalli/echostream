"""Packet -> ordered submit -> finite-credit serial codec simulation. All times ns."""
from collections import deque
from dataclasses import dataclass
from math import ceil
from statistics import median

from delivery_model import Server, sends


@dataclass(frozen=True)
class Cost:
    packet: int
    depacketize: int
    submit: int
    decode: int
    credits: int
    pause: tuple = (0,0)

    def __post_init__(self):
        if (min(self.packet,self.depacketize,self.submit,self.decode,self.pause[0])<0
                or self.credits<1 or self.pause[1]<self.pause[0]):
            raise ValueError("invalid resource envelope")


@dataclass(frozen=True)
class Arm:
    name: str
    depth: int
    enqueue: int = 0
    wake: int = 0

    def __post_init__(self):
        if min(self.depth,self.enqueue,self.wake)<0 or not self.depth and (self.enqueue or self.wake):
            raise ValueError("invalid queue")


DIRECT = Arm("direct",0)
ARMS = (Arm("ideal",15),Arm("split",15,20000,100000),Arm("contended",15,80000,800000))


@dataclass(frozen=True)
class Unit:
    ready: int
    arrivals: tuple
    required: int

    def __post_init__(self):
        if (not 1<=self.required<=len(self.arrivals) or self.ready<0 or self.arrivals[0]<self.ready
                or any(a>b for a,b in zip(self.arrivals,self.arrivals[1:]))):
            raise ValueError("invalid arrivals")


def transport(frames, size, link):
    """No repair or erasure. All parity consumes service, including intermediate blocks."""
    server=Server(link,size)
    packets=[[] for _ in frames]
    for i,block,due,count,_ in sends(frames,size):
        for _ in range(count):
            arrival=server.offer(due)
            if arrival is None:
                raise ValueError("loss cannot be hidden by the receiver model")
            packets[i].append(arrival)
    return [Unit(f.ready,tuple(data),len(data)-f.blocks[-1][1]) for f,data in zip(frames,packets)]


def serviced(start,cost,pause):
    """Serial decoder service freezes over a fixed half-open interval."""
    left,right=pause
    if start>=right or start+cost<=left:
        return start+cost
    return start+cost+right-max(start,left)


@dataclass(frozen=True)
class Result:
    complete: list
    admission: list
    output: list
    queue_peak: int
    socket_peak: int
    unserved: int


def simulate(units,costs,arm):
    if len(units)!=len(costs) or not units:
        raise ValueError("missing costs or units")
    if any(a.arrivals[-1]>b.arrivals[0] for a,b in zip(units,units[1:])):
        raise ValueError("interleaved frames not supported")
    rx=worker=decoder=peak=socket_peak=0
    pending=deque()
    complete,admission,output=[],[],[]
    for u,c in zip(units,costs):
        for j,arrival in enumerate(u.arrivals,1):
            socket_peak=max(socket_peak,rx-arrival)
            rx=max(rx,arrival)+c.packet
            if j!=u.required:
                continue
            ready=rx
            rx+=c.depacketize
            if arm.depth:
                rx+=arm.enqueue
                # A waiting consumer owns a unit from pickup until submit returns.
                while pending and pending[0]<=rx:
                    pending.popleft()
                if len(pending)>=arm.depth:
                    return Result(complete,admission,output,peak,socket_peak,len(units)-len(output))
                pickup=worker if worker>rx else rx+arm.wake
                if pickup>rx:
                    pending.append(pickup)
                peak=max(peak,len(pending))
            else:
                pickup=rx
            # One input credit is retained until decoder completion. The caller
            # cannot start submitting the next unit before this call returns.
            credit=output[-c.credits] if len(output)>=c.credits else 0
            worker=max(pickup,credit)+c.submit
            decoder=serviced(max(worker,decoder),c.decode,c.pause)
            if not arm.depth:
                rx=worker
            complete.append(ready)
            admission.append(worker)
            output.append(decoder)
    return Result(complete,admission,output,peak,socket_peak,0)


def projection(t,display,phase):
    """Earliest feasible refresh only. No latch, contention, or presentation model."""
    return ceil((t+1.1*display-phase)/display)


def compare(units,base,trial,period,display,phase,resume):
    if base.unserved or len(base.output)!=len(units) or min(period,display)<=0:
        raise ValueError("unscorable baseline")
    row=dict(peak=trial.queue_peak,unserved=trial.unserved,served=len(trial.output),
             base_socket=base.socket_peak/period,trial_socket=trial.socket_peak/period)
    if trial.unserved:
        return dict(row,status="overflow")
    if len(trial.output)!=len(units):
        raise ValueError("unscorable trial")
    first=next((i for i,u in enumerate(units) if u.arrivals[u.required-1]>=resume),len(units))
    if first+4>len(units):
        raise ValueError("censored recovery")
    indices=range(first,first+4)
    for stage in ("complete","admission","output"):
        b,a=getattr(base,stage),getattr(trial,stage)
        row[stage+"_gain"]=median((b[i]-a[i])/period for i in indices)
        row[stage+"_base"]=median((b[i]-units[i].ready)/period for i in indices)
        row[stage+"_trial"]=median((a[i]-units[i].ready)/period for i in indices)
    costs=sorted((t-b)/period for b,t in zip(base.output,trial.output))
    row["p95_cost"]=costs[ceil(len(costs)*.95)-1]
    row["max_cost"]=costs[-1]
    row["first_cost"]=(trial.output[first]-base.output[first])/period
    row["first_slots"]=projection(trial.output[first],display,phase)-projection(base.output[first],display,phase)
    row["drain_cost"]=(trial.output[-1]-base.output[-1])/period
    return dict(row,status="ok")
