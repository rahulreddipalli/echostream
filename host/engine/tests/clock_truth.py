"""Offline M5.1 falsifiers. All synthetic timestamps in ns, transit is nonnegative."""
from argparse import ArgumentParser
from collections import Counter
from dataclasses import dataclass
from math import ceil
from pathlib import Path
from random import Random

from clock_epoch import EpochClock
from delivery_replay import CausalClock, MS, SECOND
from fold_replay import save_csv
from trace_report import ClockMapping, ClockSample

SEEDS = {"explore": (11, 29), "confirm": (83, 149)}
DURATION = 36 * SECOND
CHANGE = 17 * SECOND + 417 * MS


@dataclass(frozen=True)
class Scenario:
    name: str
    ppm: int
    up_us: int = 120
    down_us: int = 220
    jitter_us: int = 80
    callback_us: int = 150
    drop: bool = False
    reorder: bool = False
    step_ns: int = 0
    signalled: bool = False
    next_ppm: int | None = None
    bad_stamp: bool = False

    def offset(self, at):
        # Client clock minus host. Piecewise continuous drift except deliberate steps.
        after = max(0, at-CHANGE)
        rate = self.ppm if self.next_ppm is None else self.next_ppm
        skew = ((at-after)*self.ppm + after*rate)//1_000_000
        return -43*SECOND + skew + (self.step_ns if at >= CHANGE else 0)

    def generation(self, at):
        return int(self.signalled and at >= CHANGE)


CASES = (
    Scenario("stable", 0), Scenario("positive_limit", 500),
    Scenario("negative_limit", -500), Scenario("slope_reversal", 479, next_ppm=-498),
    Scenario("asymmetric_up", 175, 9300, 100, 3000),
    Scenario("asymmetric_down", -215, 90, 12000, 1900),
    Scenario("loss_expiry", 240, drop=True), Scenario("late_callback", -100, reorder=True),
    Scenario("jitter", 333, 1000, 500, 18000, 12000),
    Scenario("generation_only", 125, signalled=True),
    Scenario("step_positive", 50, step_ns=30*MS, signalled=True),
    Scenario("step_negative", -20, step_ns=-30*MS, signalled=True),
    Scenario("unsignalled", 50, step_ns=30*MS),
    Scenario("small_step", 50, step_ns=MS, signalled=True),
    Scenario("delayed_epoch", 50, callback_us=850000, step_ns=30*MS, signalled=True),
    Scenario("excess_drift", 650), Scenario("outside_drift", 1400),
    Scenario("biased_stamp", 25, bad_stamp=True),
)


@dataclass(frozen=True)
class Exchange:
    available: int
    generation: int
    index: int
    sample: ClockSample


def observations(case, seed):
    rng = Random(seed)
    epoch = 100 * SECOND
    t = rng.randrange(10, 260)*MS
    index = 0
    while t < DURATION:
        up = 1000*(case.up_us+rng.randint(0, case.jitter_us))
        down = 1000*(case.down_us+rng.randint(0, case.jitter_us))
        processing = rng.randint(2, 150)*1000
        # A malformed stamp can translate both endpoints without altering RTT.
        bias = 2*MS if case.bad_stamp else 0
        if case.drop and index % 11 == 1:
            down += 300*MS
        t2, t3, t4 = t+up, t+up+processing, t+up+processing+down
        delay = case.callback_us*1000
        if case.reorder and index % 5 == 0:
            delay += 1450*MS
        sample = ClockSample(epoch+t+case.offset(t)+bias, epoch+t2, epoch+t3,
                             epoch+t4+case.offset(t4)+bias)
        if not case.drop or not (10*SECOND <= t < 18*SECOND or index % 8 == 5):
            yield Exchange(t4 + delay, case.generation(t), index, sample)
        # Exchange start after prior response and fixed delay. Artificial callback
        # reordering is an observer adversity, independent of exchange transport.
        t = t4 + SECOND + rng.randrange(0, 3)*MS
        index += 1


def p95(values):
    return round(sorted(values)[ceil(.95*len(values))-1]/MS, 6) if values else None


class Evaluation:
    def __init__(self):
        self.values = Counter()
        self.half = []
        self.errors = []
        self.streak = self.longest = 0
        self.first_after = None

    def measure(self, bound, truth, qualified, after_change):
        self.values["queries"] += 1
        if bound is None:
            self.streak = 0
            return
        lo, hi = bound
        if self.first_after is None and after_change >= 0:
            self.first_after = after_change
        width = (hi-lo)/2
        error = abs((lo+hi)/2 - truth)
        wrong = not lo <= truth <= hi
        self.values["unqualified"] += not qualified
        self.values["miss"] += wrong
        self.values["narrow"] += width <= MS
        self.values["narrow_miss"] += wrong and width <= MS
        self.errors.append(error)
        self.half.append(width)
        self.streak = self.streak+1 if wrong else 0
        self.longest = max(self.longest, self.streak)

    def summary(self, fps):
        return dict(queries=self.values["queries"], available=len(self.errors),
                    unqualified=self.values["unqualified"], outside=self.values["miss"],
                    narrow=self.values["narrow"], narrow_outside=self.values["narrow_miss"],
                    longest_outside_ms=round(1000*self.longest/fps, 3),
                    half_p95_ms=p95(self.half), error_p95_ms=p95(self.errors),
                    max_error_ms=round(max(self.errors)/MS, 6) if self.errors else None)


def evaluate(case, seed, fps=60):
    rows = sorted(observations(case, seed), key=lambda e: e.available)
    offline = ClockMapping([row.sample for row in rows if row.available < DURATION])
    causal, guarded = CausalClock(), EpochClock()
    i = 0
    scores = {name: Evaluation() for name in ("offline", "causal", "epoch")}
    qualified = set()
    for j in range(round(DURATION * fps / SECOND)):
        t = round(j*SECOND/fps)
        host = 100*SECOND+t
        truth = case.offset(t)
        client = host + truth
        generation = case.generation(t)
        # Process callbacks in event order relative to a signalled invalidation.
        while i < len(rows) and rows[i].available <= t:
            row = rows[i]
            if guarded.generation != case.generation(row.available):
                guarded.invalidate()
                qualified.clear()
            causal.add(row.sample)
            guarded.receive(row.generation, row.index, row.sample)
            if row.generation == guarded.generation and row.sample.valid():
                qualified.add(row.index)
            i += 1
        if guarded.generation != generation:
            guarded.invalidate()
            qualified.clear()
        for key, bound in (("offline", offline.bounds_at(host)),
                           ("causal", causal.estimate(host, client)),
                           ("epoch", guarded.bounds(generation, host, client))):
            scores[key].measure(bound, truth, len(qualified) >= 2, t-CHANGE)
    for name, score in scores.items():
        clock = {"causal": causal, "epoch": guarded.clock}.get(name)
        reasons = clock.reasons if clock else {}
        # CausalClock estimates the secant over the span, not instantaneous skew.
        mean_ppm = None
        if clock and clock.drift:
            start = clock.anchor[0]-100*SECOND
            stop = clock.samples[-1].host_midpoint-100*SECOND
            mean_ppm = (case.offset(stop)-case.offset(start))*1e6/(stop-start)
        yield dict(case=case.name, seed=seed, fps=fps, method=name, **score.summary(fps),
                   first_after_change_ms=(round(score.first_after/MS, 6)
                                          if case.signalled and score.first_after is not None else None),
                   drift_true_ppm=round(mean_ppm, 3) if mean_ppm is not None else None,
                   drift_covered=(int(clock.drift[0] <= mean_ppm <= clock.drift[1])
                                  if mean_ppm is not None else None),
                   drift_low_ppm=round(clock.drift[0], 3) if clock and clock.drift else None,
                   drift_high_ppm=round(clock.drift[1], 3) if clock and clock.drift else None,
                   reasons=" ".join(f"{k}={v}" for k, v in sorted(reasons.items())))


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=SEEDS)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    rows = [r for seed in SEEDS[args.stage] for case in CASES
            for fps in (60000/1001, 90, 120) for r in evaluate(case, seed, fps)]
    save_csv(args.output, rows)


if __name__ == "__main__":
    main()
