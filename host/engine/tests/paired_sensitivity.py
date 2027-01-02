"""Small-block screening only. Enumerate rather than resample frames."""
from itertools import permutations, product
from math import ceil, fsum, isfinite
from statistics import median


def interval(values):
    """Central empirical 95% interval with inverse-CDF quantiles."""
    data = sorted(values)
    return data[ceil(0.025*len(data))-1], data[ceil(0.975*len(data))-1]


def describe(pairs):
    """A pair is (control, alternative). No inference across different regimes."""
    if not 1 <= len(pairs) <= 6 or any(not isfinite(v) for pair in pairs for v in pair):
        raise ValueError("need 1–6 complete, finite blocks")
    left, right = zip(*pairs, strict=True)
    deltas = [b-a for a,b in pairs]
    if not all(isfinite(d) for d in deltas):
        raise ValueError("unrepresentable difference")
    n = len(pairs)
    result = dict(n=n, positive=sum(v > 0 for v in deltas),
                  negative=sum(v < 0 for v in deltas),
                  paired=median(deltas), independent=median(right)-median(left),
                  low=min(deltas), high=max(deltas),
                  drop_low=None, drop_high=None, rematch_low=None, rematch_high=None,
                  boot_low=None, boot_high=None, signflip=None)
    if n > 1:
        leave = [median(deltas[:i]+deltas[i+1:]) for i in range(n)]
        rematch = [median(b-a for a,b in zip(left,order)) for order in permutations(right)]
        boot = interval(median(sample) for sample in product(deltas,repeat=n))
        observed = abs(fsum(deltas))
        extreme = sum(abs(fsum(x*s for x,s in zip(deltas,signs))) >= observed
                      for signs in product((-1,1),repeat=n))
        result.update(drop_low=min(leave), drop_high=max(leave),
                      rematch_low=min(rematch), rematch_high=max(rematch),
                      boot_low=boot[0], boot_high=boot[1], signflip=extreme/(2**n))
    return result


def completion(slots, bottom, top):
    """Sharp range of the final paired median if unobserved values vary freely."""
    if not slots or not isfinite(bottom) or not isfinite(top) or bottom > top:
        raise ValueError("invalid bounds")
    lo, hi = [], []
    for a,b in slots:
        if any(v is not None and not bottom <= v <= top for v in (a,b)):
            raise ValueError("metric outside its range")
        lo.append((bottom if b is None else b)-(top if a is None else a))
        hi.append((top if b is None else b)-(bottom if a is None else a))
    return median(lo),median(hi)
