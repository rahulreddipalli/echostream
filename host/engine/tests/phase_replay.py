"""Causal local readiness forecast. No hardware I/O or phase steering."""
from argparse import ArgumentParser
from collections import Counter, deque
from dataclasses import dataclass
from math import atan2, ceil, cos, hypot, isfinite, sin, tau
from pathlib import Path

from delivery_replay import SECOND
from fold_replay import DOCS, load_csv, runs, save_csv
from trace_report import read_trace

HORIZON = SECOND // 4
MIN_R = .70
TOLERANCE = .125


@dataclass(frozen=True)
class Observation:
    at: int  # local availability of the trace record
    frame: int
    ready: int
    deadline: int
    period: int
    fault: str = ""


def observations(rows, begin, end, period):
    """A decision writes stages 22–29 at one timestamp. Ignore later outcomes."""
    stamp = None
    values = {}

    def finish():
        at, f = stamp
        target, deadline, ready = (values.get(k, 0) for k in (22, 23, 28))
        fault = ""
        if values.get(27, 0) & 1:
            fault = "fallback"
        elif (-1 in values or not (0 < deadline < target and begin <= ready <= at)):
            fault = "invalid"
        return Observation(at, f, ready, deadline, period, fault)

    for row in rows:
        if int(row["stage"]) not in (22, 23, 27, 28):
            continue
        at = int(row["time_ns"])
        if not begin <= at < end:
            continue
        key = at, int(row["frame"])
        if stamp is not None and key != stamp:
            if at < stamp[0]:
                raise ValueError("decision clock reversed")
            yield finish()
            values.clear()
        stamp = key
        stage = int(row["stage"])
        if stage in values:
            values[-1] = 1
        values[stage] = int(row["value"])
    if stamp is not None:
        yield finish()


def distance(a, b):
    return abs((a-b+.5) % 1-.5)


def densest(phases):
    """Midpoint and population of a most populated closed quarter-circle arc."""
    if not phases:
        return None, 0
    values = sorted(v % 1 for v in phases)
    n = len(values)
    values += [v+1 for v in values]
    right = count = 0
    centre = None
    for left in range(n):
        while right < left+n and values[right]-values[left] <= 2*TOLERANCE:
            right += 1
        if right-left > count:
            count = right-left
            centre = (values[left]+values[right-1])/2 % 1
    return centre, count


class Predictor:
    """One-second rolling history, no learning from the prediction horizon."""
    def __init__(self, fps):
        if not isfinite(fps) or not 0 < fps <= 1000:
            raise ValueError("unsupported frame rate")
        self.fps = fps
        self.samples = deque()
        self.max_gap = 1.75*SECOND/fps
        self.resets = Counter()
        self.epoch = 0
        self.last = None

    def reset(self, reason):
        self.epoch += 1
        self.resets[reason] += 1
        self.samples.clear()
        self.last = None

    def expire(self, now):
        if self.last and now-self.last.at > self.max_gap:
            self.reset("gap")
        while self.samples and self.samples[0][0] < now-SECOND:
            self.samples.popleft()

    def add(self, obs):
        if obs.fault or obs.period <= 0 or obs.ready > obs.at:
            self.reset(obs.fault or "invalid")
            return None
        self.expire(obs.at)
        prior = self.last
        if prior and obs.at < prior.at:
            raise ValueError("observation clock reversed")
        if prior and obs.period != prior.period:
            self.reset("mode")
        elif prior and (obs.frame != prior.frame+1 or obs.ready <= prior.ready
                        or obs.ready-prior.ready > self.max_gap):
            self.reset("sequence")
        if len(self.samples) >= 2*ceil(self.fps)+2:
            self.reset("capacity")
        # Deadline phase moves backwards by display Hz / stream FPS each ID.
        # Adding the expected advance removes rational cadence without rounding.
        ratio = SECOND/(self.fps*obs.period)
        phase = ((obs.deadline-obs.ready) % obs.period/obs.period
                 + obs.frame*(ratio % 1)) % 1
        self.samples.append((obs.at, phase))
        self.last = obs
        return phase

    def forecast(self, now):
        if self.last and self.last.at >= now:
            raise ValueError("training includes prediction horizon")
        self.expire(now)
        if len(self.samples) < ceil(.8*self.fps):
            return None
        x = sum(cos(tau*v) for _, v in self.samples)
        y = sum(sin(tau*v) for _, v in self.samples)
        mode, _ = densest([phase for _, phase in self.samples])
        return (self.epoch, atan2(y, x)/tau, self.samples[-1][1],
                hypot(x, y)/len(self.samples), mode)


def replay(events, begin, end, fps):
    if end <= begin:
        raise ValueError("empty session")
    predictor = Predictor(fps)
    counts = Counter()
    concentrations = []
    items = iter(events)
    obs = next(items, None)
    stop = begin
    while stop < end:
        start, stop = stop, min(stop+HORIZON, end)
        prediction = predictor.forecast(start) if start >= begin+SECOND else None
        active = prediction is not None and prediction[3] >= MIN_R
        if prediction is not None:
            counts["trained"] += 1
            concentrations.append(prediction[3])
        if active:
            counts["active"] += 1
            counts["active_ns"] += stop-start
        phases = []
        hits = size = 0
        while obs is not None and obs.at < stop:
            if obs.at < start:
                raise ValueError("out-of-window observation")
            counts["decisions"] += 1
            phase = predictor.add(obs)
            counts["valid"] += phase is not None
            if phase is not None:
                phases.append(phase)
            if prediction is not None and phase is not None:
                if prediction[0] != predictor.epoch:
                    counts["aborted"] += 1
                else:
                    mean_hit = distance(prediction[1], phase) <= TOLERANCE
                    last_hit = distance(prediction[2], phase) <= TOLERANCE
                    mode_hit = distance(prediction[4], phase) <= TOLERANCE
                    counts["mode_hits"] += mode_hit
                    counts["available"] += 1
                    counts["mean_hits"] += mean_hit
                    counts["last_hits"] += last_hit
                    if active:
                        size += 1
                        hits += mean_hit
                        counts["selected_last_hits"] += last_hit
                        counts["selected_mode_hits"] += mode_hit
            obs = next(items, None)
        # Future observations are consulted for the oracle only AFTER scoring.
        # Even reset windows may count here, an optimistic constant-angle bound.
        _, best = densest(phases)
        counts["oracle_hits"] += best
        counts["windows"] += 1
        if len(phases) >= ceil(.8*fps*(stop-start)/SECOND):
            counts["observed_windows"] += 1
            if best >= .8*len(phases):
                counts["oracle_good"] += 1
                counts["oracle_ns"] += stop-start
        if active:
            counts["selected"] += size
            counts["selected_hits"] += hits
            if size >= ceil(.8*fps*(stop-start)/SECOND) and hits >= .8*size:
                counts["good_windows"] += 1
    if obs is not None:
        raise ValueError("observation beyond session")
    keys = ("decisions", "valid", "trained", "active", "available", "mean_hits",
            "last_hits", "selected", "selected_hits", "selected_last_hits",
            "good_windows", "aborted", "mode_hits", "selected_mode_hits", "windows",
            "observed_windows", "oracle_hits", "oracle_good")
    return dict(**{k: counts[k] for k in keys},
                active_pct=100*counts["active_ns"]/(end-begin),
                oracle_good_pct=100*counts["oracle_ns"]/(end-begin),
                coverage_pct=(100*counts["selected"]/counts["decisions"] if counts["decisions"] else None),
                accuracy_pct=(100*counts["selected_hits"]/counts["selected"] if counts["selected"] else None),
                max_r=max(concentrations, default=None),
                resets=" ".join(f"{k}={v}" for k, v in sorted(predictor.resets.items())))


def analyze(path, ref):
    trace, = path.glob("*-android-[0-9]*[0-9].csv")
    meta, rows = read_trace(trace)
    if (not trace.stem.endswith("-"+meta["run_id"]) or meta["pacing"] != ref["pacing"]
            or meta["requested_fps"] != ref["fps"]):
        raise ValueError("trial mismatch")
    if ref["status"] != "scored":
        return dict(status=ref["status"])
    begin, end = (int(meta[k]) for k in ("benchmark_start_ns", "benchmark_end_ns"))
    data = replay(observations(rows, begin, end, int(ref["refresh_ns"])),
                  begin, end, float(ref["fps"]))
    if data["decisions"] != int(ref["decisions"]):
        raise ValueError("decision count changed")
    return dict(status="scored", **data)


def main():
    parser = ArgumentParser(description=__doc__)
    cohorts = ("m410", "m49", "m49e")
    for key in cohorts:
        parser.add_argument("--"+key, type=Path, required=True)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    refs = {(r["cohort"], r["trial"]): r for r in load_csv(DOCS/"fold5-slot-screen.csv")}
    results = []
    for cohort in cohorts:
        for name, link, path, _ in runs(cohort, getattr(args, cohort)):
            ref = refs.pop((cohort, name))
            results.append(dict(cohort=cohort, trial=name, link=link, fps=ref["fps"],
                                policy=ref["policy"], **analyze(path, ref)))
    if refs:
        raise ValueError("incomplete replay")
    fields = dict.fromkeys(k for r in results for k in r)
    save_csv(args.output, [fields | {k: round(v, 6) if isinstance(v, float) else v
                                     for k, v in r.items()} for r in results])


if __name__ == "__main__":
    main()
