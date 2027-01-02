"""Offline fixed-origin, identity-aware presentation cadence. No runtime steering."""
import argparse
from collections import Counter
from fractions import Fraction
import json
from pathlib import Path

from fold_replay import DOCS,load_csv,save_csv

SECOND = 1_000_000_000


def grid_ratio(period,fps):
    """Resolve only the half-nanosecond ambiguity of the reported period."""
    rate = Fraction(str(fps))
    if rate <= 0 or period <= 0:
        raise ValueError("invalid grid")
    exact = Fraction(SECOND,period)/rate
    nominal = exact.limit_denominator(1001)
    if nominal>0 and abs(Fraction(SECOND,1)/(nominal*rate)-period)<=Fraction(1,2):
        return nominal
    return exact


def calibrate(ratio,anchors):
    """Choose one phase from the opening identities only. No later fitting."""
    p,q = ratio.numerator,ratio.denominator
    if len(anchors)<2 or anchors[0]!=(0,0):
        raise ValueError("insufficient opening alignment")
    cuts = {0,q}
    cuts.update((-n*p)%q for n,s in anchors)
    edges = sorted(cuts)
    def cost(bounds):
        a,b = bounds
        error = sum(abs((n*p+a)//q-s) for n,s in anchors)
        return error,a-b,a
    left,right = min(zip(edges,edges[1:]),key=cost)
    return (left+right-1)//2


def fixed_grid(samples,period,rate,opening=12,observed_rate=False):
    """Samples are all visible updates with an optional exact video ID."""
    ratio = grid_ratio(period,rate)
    if len(samples) <= opening or opening<2:
        return dict(status="short")
    steps = []
    for (t,_),(u,_) in zip(samples,samples[1:]):
        n = round((u-t)/period)
        if n<1 or abs(u-t-n*period)>period/10:
            return dict(status="off_grid")
        steps.append(n)
    if observed_rate:
        # Retrospective sensitivity only. Main score uses the reported panel period.
        ratio = Fraction(SECOND*sum(steps),samples[-1][0]-samples[0][0])/Fraction(str(rate))
    p,q = ratio.numerator,ratio.denominator
    measured = 0
    anchors = []
    for i,(t,f) in enumerate(samples):
        if i:
            measured += steps[i-1]
        if f is not None:
            anchors.append((i,f,measured))
    if len(anchors)<=opening:
        return dict(status="insufficient_ids")
    if any(y[1]<=x[1] for x,y in zip(anchors,anchors[1:])):
        return dict(status="nonmonotone_ids")
    _,first,origin = anchors[0]
    calibration = [(f-first,s-origin) for _,f,s in anchors[:opening]]
    phase = calibrate(ratio,calibration)

    def slot(f):
        return ((f-first)*p+phase)//q

    errors = [s-origin-slot(f) for _,f,s in anchors]
    def measure(start):
        pairs = [(i,f,a,j,g,b) for (i,f,a),(j,g,b) in zip(anchors[start:],anchors[start+1:])
                 if j==i+1]
        if not pairs:
            return None
        return sum(b-a==slot(g)-slot(f) for i,f,a,j,g,b in pairs)*100/len(pairs)
    hist = Counter(steps)
    last = anchors[-1][1]
    inputs = last-first+1
    available = min(inputs,slot(last)+1)
    unexplained = inputs-len(anchors)
    unidentified = len(samples)-len(anchors)
    inside = anchors[-1][0]-anchors[0][0]+1-len(anchors)
    # A gap may be a presentation without an ID. Capacity is a count, not a cause.
    return dict(status="ok",num=p,den=q,phase=phase,updates=len(samples),unmatched=unidentified,
                comparable=sum(y[0]==x[0]+1 for x,y in zip(anchors,anchors[1:])),
                slots1=hist[1],slots2=hist[2],slots3=hist[3],longer=sum(n for k,n in hist.items() if k>3),
                repeat_slots=sum(steps)-len(steps),video_ids=inputs,unseen_ids=unexplained,
                expected_omissions=inputs-available,excess_min=max(0,available-len(anchors)-inside),
                excess_max=max(0,available-len(anchors)),
                ordered=measure(0),held_out=measure(opening-1),
                end_error=errors[-1],min_error=min(errors),max_error=max(errors),
                zero_error=100*errors.count(0)/len(errors),
                phase_changes=sum(a!=b for a,b in zip(errors,errors[1:])))


def analyze(data):
    periods = data["periods"]
    if len(periods)!=1 or data["layers"]!=1:
        return dict(status="variable_or_multiple")
    low,high = SECOND,63*SECOND
    if any(a<high and b>low for a,b in data["holes"]):
        return dict(status="incomplete")
    samples = [(t,f) for t,f in data["samples"] if low<=t<high]
    result = fixed_grid(samples,periods[0],data["fps"])
    if result["status"]=="ok":
        for n in (6,24):
            result[f"ordered_{n}"] = fixed_grid(samples,periods[0],data["fps"],n).get("ordered")
        observed = fixed_grid(samples,periods[0],data["fps"],observed_rate=True)
        result["observed_hz"] = observed["num"]/observed["den"]*float(Fraction(str(data["fps"])))
        result["observed_ordered"] = observed["ordered"]
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("samples",type=Path)
    parser.add_argument("output",type=Path)
    args = parser.parse_args()
    history = {(c,r["trial" if c=="m410" else "run"]):float(r["core_cadence"])
               for c in ("m410","m49","m49e") for r in load_csv(DOCS/("fold5-"+c+".csv"))}
    output = []
    for d in json.loads(args.samples.read_text(encoding="utf-8")):
        old = history.pop((d["cohort"],d["trial"]))
        result = analyze(d)
        row = {k:d[k] for k in ("cohort","trial","link","fps","pacing","policy")}
        row.update(historical=old,**result)
        output.append({k:round(v,6) if isinstance(v,float) else v for k,v in row.items()})
    if history:
        parser.error("missing trial observations")
    fields = dict.fromkeys(k for r in output for k in r)
    save_csv(args.output,[fields|r for r in output])


if __name__=="__main__":
    main()
