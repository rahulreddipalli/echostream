"""Offline, fixed-slot recovery reassignment upper bound with perfect lookahead."""
from bisect import bisect_right

from host_compression import MS


def window(presents, shown, holes, onset, horizon=250*MS):
    """Stop before any unknown presentation or interruption. Never bridge an ID reversal."""
    by_time = {t:f for f,t in shown.items()}
    if len(shown) != len(by_time) or horizon < 0:
        raise ValueError("invalid presentation history")
    pos = bisect_right(presents,onset)
    if not pos or presents[pos-1] != onset:
        raise ValueError("onset is not a presentation")
    ids = []
    last = onset
    for t in presents[pos:]:
        f = by_time.get(t)
        if (t <= last or f is None or (ids and (f <= ids[-1] or t-last >= 50*MS
                or t-presents[pos] > horizon)) or any(last < b and a < t for a,b in holes)):
            break
        ids.append(f)
        last = t
    return ids


def reassign(ids, ready, decision, cutoff):
    """Late-to-early greedy optimum for monotone host times. Original always feasible.

    Moving a later slot to a higher ID weakly expands the earlier slot's choices.
    Its own age saving cannot decrease. Anchors are never replaced.
    """
    if (not ids or any(a >= b for a,b in zip(ids,ids[1:]))
            or any(i not in ready for i in ids)):
        raise ValueError("missing or reversed baseline")
    options = sorted(i for i in ready if ids[0] <= i <= ids[-1])
    if any(ready[a] > ready[b] for a,b in zip(options,options[1:])):
        raise ValueError("non-monotone host supply")
    result = list(ids)
    for pos in range(len(ids)-2,0,-1):
        current = ids[pos]
        if current not in cutoff:
            continue
        index = bisect_right(options, result[pos+1]-1)-1
        while options[index] > current:
            candidate = options[index]
            if (candidate in decision and decision[candidate] <= cutoff[current]
                    and ready[candidate] > ready[current]):
                result[pos] = candidate
                break
            index -= 1
    return result


def eligibility(ids, client, values, refresh, guard):
    if refresh <= 0 or not 0 <= guard < 1:
        raise ValueError("invalid display guard")
    cutoff = {}
    decision = {}
    for f,v in values.items():
        if not ids[0] <= f <= ids[-1]:
            continue
        output = client.get(f,{}).get(5)
        if output is None:
            continue
        if v.get(28,0) >= output:
            decision[f] = v[28]
        submitted = client[f].get(6)
        if submitted and output <= submitted <= v.get(23,0) < v.get(22,0):
            cutoff[f] = v[23] - guard*refresh
    return decision,cutoff


def screen(presents, shown, holes, onset, batches, client, values, refresh, period, guard):
    ids = window(presents,shown,holes,onset)
    row = dict(guard=guard, interior=max(0,len(ids)-2))
    if not refresh or len(ids)<3:
        return dict(row,status="no_grid_or_window")
    decision,cutoff = eligibility(ids,client,values,refresh,guard)
    row["timed"] = sum(i in cutoff for i in ids[1:-1])
    if not row["timed"]:
        return dict(row,status="no_timely_slot")
    ready = {i:b["ready"] for i,b in batches.items() if ids[0] <= i <= ids[-1]}
    try:
        shifted = reassign(ids,ready,decision,cutoff)
    except ValueError:
        return dict(row,status="invalid_host")
    saving = [ready[b]-ready[a] for a,b in zip(ids,shifted)]
    return dict(row,status="scored",changed=sum(x>0 for x in saving),
                average_periods=sum(saving)/period/row["interior"],
                peak_periods=max(saving)/period)
