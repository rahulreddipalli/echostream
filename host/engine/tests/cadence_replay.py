"""Offline scheduled-slot replay. Only the recorded grid phase and timing inputs
are reused. Alternative targets are never fed back into observed decoder timing.
"""
import math
import statistics
from collections import deque
from dataclasses import dataclass

MS = 1_000_000


@dataclass(frozen=True)
class Frame:
    number: int
    output: int
    ready: int
    grid: int
    platform: int
    margin: int | None = None
    fallback: bool = False


@dataclass(frozen=True)
class Policy:
    name: str
    fixed: bool = False
    recover: bool = True
    margin_scale: float = 1
    budget: float = 3
    predict: bool = False
    vary_margin: bool = False
    budget_cap: float = 0
    phase: float = 0


POLICIES = (
    Policy("fixed", fixed=True),
    Policy("auto"),
    Policy("stay", recover=False),
    Policy("half_margin", margin_scale=.5),
    Policy("extra_budget", budget=3.25),
    Policy("dynamic", recover=False, vary_margin=True, budget_cap=.25),
    Policy("margin_only", recover=False, vary_margin=True),
    Policy("budget_only", recover=False, budget_cap=.25),
    Policy("small_budget", recover=False, budget_cap=.125),
    Policy("predict", predict=True),
    Policy("phase25", phase=.25),
    Policy("phase50", phase=.50),
    Policy("phase75", phase=.75),
)


def percentile(values, fraction):
    return sorted(values)[math.ceil(len(values) * fraction) - 1] if values else None


def schedule(frames, refresh, fps, policy):
    """Yield (target or None, cadence miss, budget limitation) in decode order."""
    if fps <= 0 or refresh <= 0:
        raise ValueError("Need positive FPS and refresh period")
    stream = round(1e9 / fps)
    ratio = 1e9 / (refresh * fps)
    multiple = round(ratio)
    if multiple < 2 or abs(ratio - multiple) > multiple * .002:
        multiple = 1
    spacing = multiple if multiple > 1 else max(1, stream / refresh)
    last = anchor = early = previous = None
    fraction = 0
    # One stream second of usable samples. C skips isolated missing inputs at 1:1.
    keep_isolated = policy.name == "budget_only" and abs(stream - refresh) <= refresh // 500
    last_sample = None
    errors = deque(maxlen=max(1, round(fps)))
    for f in frames:
        ready = f.ready
        grid = f.grid + round(policy.phase * refresh)
        usable = True
        if previous is not None:
            gap = ready - previous
            if gap < 0:
                raise ValueError("Decision timestamps out of order")
            if not policy.fixed and gap > stream * 7 / 4:
                anchor = early = None
                fraction = 0
                if last is not None and last <= ready:
                    last = None
                usable = False
                if not keep_isolated or last_sample is None or ready - last_sample >= 3 * stream:
                    errors.clear()
            elif gap == 0 and policy.budget_cap:
                errors.clear()
            else:
                last_sample = ready
                errors.append(max(0, gap - stream))
        previous = ready
        initial = min(refresh // 4, max(0, refresh * 11 // 10 - f.platform))
        # Auto feedback isn't recorded in fixed runs. Approximate steady state.
        margin = f.margin if f.margin is not None else initial // 2
        margin = round(margin * policy.margin_scale)
        budget_slots = policy.budget
        if usable and (policy.vary_margin or policy.budget_cap) and len(errors) == errors.maxlen:
            # Re-evaluate once per frame using only arrivals already observed.
            tail = percentile(errors, .90)
            if policy.vary_margin:
                margin = min(initial, max(initial // 2, tail // 4))
            if policy.budget_cap:
                budget_slots += min(policy.budget_cap, tail / (2 * refresh))
        lead = max(refresh * 11 // 10, f.platform) if policy.fixed else f.platform + margin
        if f.fallback and not policy.fixed:
            lead = max(refresh * 12 // 10, f.platform)
            anchor = early = None
            fraction = 0
        first = grid + math.ceil((ready + lead - grid) / refresh) * refresh
        budget = max(first, ready + round(budget_slots * refresh) - MS)
        ceiling = grid + ((budget - grid) // refresh) * refresh
        target = first
        missed = limited = False
        if last is not None:
            occupied = grid + ((last - grid + refresh // 2) // refresh) * refresh
            target = max(first, occupied + refresh)
            if target > ceiling:
                yield None, False, True
                continue
            if policy.fixed and multiple > 1:
                ideal = occupied + multiple * refresh
                target = max(target, min(ideal, ceiling))
                missed, limited = first > ideal, ideal > ceiling
            elif not policy.fixed and not f.fallback and stream > refresh:
                fraction += spacing
                steps = math.floor(fraction + 1e-6)
                fraction = max(0, fraction - steps)
                base = occupied if anchor is None else (
                    grid + ((anchor - grid + refresh // 2) // refresh) * refresh)
                ideal = base + steps * refresh
                if target > ideal:
                    missed = True
                    early = None
                    isolated = multiple >= 2 and target == ideal + refresh and base == occupied
                    anchor = ideal if policy.recover and isolated else target
                elif ideal > ceiling:
                    limited = True
                    early = None
                    anchor = target = ceiling
                else:
                    # Forecast next readiness from the most recent completed
                    # intervals. Spend at most one slot within the same budget.
                    risk = (policy.predict and multiple >= 2 and len(errors) == errors.maxlen
                            and ready + stream + percentile(errors, .95) + lead
                            > ideal + steps * refresh)
                    if risk and ideal + refresh <= ceiling:
                        ideal += refresh
                        early = None
                    elif (multiple >= 2 and target <= ideal - refresh and
                          ideal - refresh - ready >= margin + refresh):
                        if early is None:
                            early = ready
                        if ready - early >= 1e9:
                            ideal -= refresh
                            early = None
                    else:
                        early = None
                    anchor = target = ideal
        last = target
        yield target, missed, limited


def score(frames, refresh, fps, policy, recorded=None, warmup=()):
    results = list(schedule([*warmup, *frames], refresh, fps, policy))[len(warmup):]
    assigned = [(f, t) for f, (t, _, _) in zip(frames, results) if t is not None]
    if len(assigned) < 2:
        raise ValueError("Insufficient scheduled frames")
    times = [t for f, t in assigned]
    gaps = [b - a for a, b in zip(times, times[1:])]
    waits = [(t - f.output) / MS for f, t in assigned]
    slots = [round(g / refresh) for g in gaps]
    ratio = 1e9 / (refresh * fps)
    if abs(ratio - round(ratio)) <= .002 * ratio:
        ratio = round(ratio)
    legal = {max(1, math.floor(ratio)), max(1, math.ceil(ratio))}
    bad = [s not in legal for s in slots]
    differences = [abs(t - recorded[f.number]) for f, t in assigned
                   if recorded and f.number in recorded]
    if recorded is not None:
        extra_discard = sum(t is None and f.number in recorded
                            for f, (t, _, _) in zip(frames, results))
    else:
        extra_discard = None
    return dict(policy=policy.name, decisions=len(frames), discards=len(frames)-len(assigned),
                misses=sum(m for _, m, _ in results), limits=sum(b for _, _, b in results),
                legal_pct=100 * (1 - sum(bad) / len(bad)),
                clusters=sum(v and (i == 0 or not bad[i-1]) for i, v in enumerate(bad)),
                long_short=sum(a > max(legal) and b < min(legal)
                               for a, b in zip(slots, slots[1:])),
                assigned_fps=(len(times)-1)*1e9/(times[-1]-times[0]),
                jitter_ms=statistics.pstdev(gaps) / MS, worst_ms=max(gaps) / MS,
                wait_p50=percentile(waits, .5), wait_p95=percentile(waits, .95),
                thin_slack=sum(t - f.ready - f.platform < .05 * refresh for f, t in assigned),
                release_drops=extra_discard, compared=len(differences), slot_errors=sum(d >= refresh / 2 for d in differences))
