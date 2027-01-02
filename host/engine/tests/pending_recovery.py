"""Offline one-buffer thought experiment. No codec, sockets, clocks or sleeps."""
from dataclasses import dataclass
from statistics import median

from host_compression import MS


@dataclass(frozen=True)
class Trial:
    original: int
    assigned: int
    released: int
    waited: int
    reason: str


def replay(client, values, reasons, period, refresh):
    """Only consider records no later than each modeled decision time.

    Process in the recorded order of decisions. At most one withheld rendering
    buffer. Stop holding it on the very next release, regardless of reason.
    Missing future queue markers and absent timing always disable the hold.
    """
    if not (period > 0 and refresh > 0):
        raise ValueError("invalid period")
    active_until = None
    pending = None
    last_id = None
    trials = []

    def commit(t, reason, replacement=None):
        nonlocal pending
        origin, start, limit = pending
        if not start <= t <= limit:
            raise ValueError("release outside simulated budget")
        trials.append(Trial(origin, origin if replacement is None else replacement,t,t-start,reason))
        pending = None

    actions = sorted((e[k],f,k) for f,e in client.items() for k in (6,7) if k in e)
    for now,f,k in actions:
        frame = client[f]
        last = client.get(f-1,{})
        ordered = last_id is not None and last_id+1 == f
        last_id = f
        complete = frame.get(2)
        previous = last.get(2)
        valid = (ordered and previous is not None and complete is not None
                 and previous <= complete <= frame.get(5,-1) <= now)
        gap = valid and complete-previous >= 2*period
        if pending:
            origin,start,limit = pending
            if now > limit:
                commit(limit,"timeout")
            elif (valid and not gap and f == origin+1 and k == 7 and reasons.get(f) == 2):
                commit(now,"replaced",f)
            else:
                commit(now,"flush")
        if not valid or gap or (active_until is not None and f > active_until):
            active_until = None
        if gap and k == 6:
            active_until = f+4
            continue
        if k != 6 or active_until is None:
            continue
        queued = client.get(f+1,{}).get(21)
        v = values.get(f,{})
        cutoff,target = v.get(23,0),v.get(22,0)
        if (queued is None or not complete <= queued <= now or not now < cutoff < target):
            continue
        limit = min(cutoff - (refresh+3)//4, target - (11*refresh+9)//10,
                    now + int(min(period,refresh)/2))
        if limit > now:
            pending = (f,now,limit)
    if pending:
        commit(pending[2],"timeout")
    return trials


def reasons_from(rows, begin, end):
    result = {}
    for r in rows:
        if int(r["stage"]) == 7 and begin <= int(r["time_ns"]) < end:
            f = int(r["frame"])
            result[f] = int(r["value"]) if f not in result else None
    return result


def session(client, trials, presents):
    gaps = [(a,b+250*MS) for a,b in zip(presents,presents[1:]) if b-a >= 50*MS]
    def quiet(t):
        return not any(a <= t <= b for a,b in gaps)
    rendered = sorted((e[6],f) for f,e in client.items() if 6 in e)
    assigned = {t.original:t.assigned for t in trials}
    order = [assigned.get(f,f) for _,f in rendered]
    return dict(rendered=len(rendered), quiet=sum(quiet(t) for t,_ in rendered),
                held=len(trials), quiet_held=sum(quiet(client[t.original][6]) for t in trials),
                replaced=sum(t.assigned != t.original for t in trials),
                timeout=sum(t.reason=="timeout" for t in trials),
                flush=sum(t.reason=="flush" for t in trials),
                total_ms=sum(t.waited for t in trials)/MS,
                max_ms=max((t.waited for t in trials),default=0)/MS,
                median_ms=median(t.waited for t in trials)/MS if trials else None,
                unordered=sum(i>=j for i,j in zip(order,order[1:])))


def compare(ids, batches, trials, period):
    """Charge changes to first and last explicitly, never as interior savings."""
    if len(ids)<3:
        return dict(status="no_window")
    applied = {t.original:t for t in trials}
    mapped = [applied[i].assigned if i in applied else i for i in ids]
    row = dict(held=sum(i in applied for i in ids), interior=len(ids)-2,
               first_held=int(ids[0] in applied), last_changed=int(mapped[-1]!=ids[-1]),
               changed=sum(i!=j for i,j in zip(ids[1:-1],mapped[1:-1])),
               unordered=int(any(i>=j for i,j in zip(mapped,mapped[1:]))))
    if any(i not in batches for i in ids+mapped):
        return dict(row,status="missing_host")
    savings = [batches[j]["ready"]-batches[i]["ready"] for i,j in zip(ids[1:-1],mapped[1:-1])]
    return dict(row,status="scored",average_periods=sum(savings)/period/len(savings))
