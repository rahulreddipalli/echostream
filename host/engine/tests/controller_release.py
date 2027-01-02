"""Test-only button cancellation model. Times in ms. No input injection or actual sleeps."""
from dataclasses import dataclass
from pathlib import Path
from itertools import product
import sys

from fold_replay import save_csv

RATES = (30, 60000/1001, 60, 90, 120, 144)
AGES = (0,5,24,25,26,40,100,500)
COUNTS = (1,2,4,8)
HOLDS = (0,12,35,100)


@dataclass(frozen=True)
class Press:
    dispatched: int
    original_duration: int = 0
    repeat: bool = False
    forced: bool = True
    session: int = 1


def wait(press, now, credit, session=1):
    """Legacy duration comes from eventTime minus downTime. Keep original event fields."""
    if press.original_duration < 0:
        raise ValueError("unsupported input timestamps")
    original = max(0,25-press.original_duration)
    if (not credit or not press.forced or press.repeat or press.original_duration != 0
            or press.session != session or not 0 <= press.dispatched <= now):
        return original
    elapsed = max(0,now-press.dispatched-1)
    return max(0,original-elapsed)


def releases(presses, start, credit):
    now = start
    result = []
    for p in presses:
        now += wait(p,now,credit)
        result.append(now)
    return result


def paced(edges):
    """1 ms between distinct button states, no oversleep, one controller."""
    times = []
    for t in edges:
        if times and t < previous:
            raise ValueError("out of order")
        previous = t
        times.append(max(times[-1]+1,t) if times else t)
    return times


def pulse_lengths(downs, ups, hold):
    if hold < 0 or not downs or len(downs) != len(ups):
        raise ValueError("invalid delivery")
    # FIFO service paused at t=0, then instantaneous catch-up. No loss.
    delivered = [max(t,hold) for t in paced(downs+ups)]
    return [end-start for start,end in zip(delivered,delivered[len(downs):])]


def visible_fraction(length, hz):
    """Exact fraction of uniform poll phases hitting a half-open interval."""
    if length < 0 or hz <= 0:
        raise ValueError("invalid polling interval")
    return min(1,length*hz/1000)


def case(n,age,hold,hz):
    if n <= 0 or age < 0:
        raise ValueError("invalid cancel")
    presses = [Press(0)]*n
    old, new = (releases(presses,age,credit) for credit in (False,True))
    b,a = (pulse_lengths([0]*n,up,hold) for up in (old,new))
    # Same down times and weakly earlier ups: candidate hit phases are a subset.
    if any(x>y for x,y in zip(new,old)):
        raise AssertionError("release delayed")
    losses = [visible_fraction(x,hz)-visible_fraction(y,hz) for x,y in zip(b,a)]
    return dict(keys=n,age_ms=age,hold_ms=hold,poll_hz=round(hz,6),
                old_wait=old[-1]-age,new_wait=new[-1]-age,
                saved_ms=old[-1]-new[-1], shortest_local=min(new),
                shortest_sent=min(pulse_lengths([0]*n,new,0)),
                shortest_received=min(a), baseline_shortest_received=min(b),
                keys_at_risk=sum(v>0 for v in losses),
                lost_poll_fraction=round(sum(losses)/n,7), peak_lost_fraction=round(max(losses),7))


def grid():
    return [case(*c) for c in product(COUNTS,AGES,HOLDS,RATES)]


if __name__ == "__main__":
    rows = grid()
    save_csv(Path(sys.argv[1]),rows)
    for hold in HOLDS:
        for hz in RATES:
            group = [r for r in rows if r["hold_ms"] == hold and r["poll_hz"] == round(hz,6)]
            print(hold,round(hz,3),len(group),sum(bool(r["keys_at_risk"]) for r in group),
                  max(r["peak_lost_fraction"] for r in group))
