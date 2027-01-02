from dataclasses import replace
from random import Random
import unittest

from phase_replay import (HORIZON, SECOND, Observation, Predictor, densest, distance,
                          observations, replay)

MS = SECOND//1000


def stream(fps, hz, seconds=3, phase=.4, jitter=0, seed=31):
    """Perfect or jittered source clock against an independent display grid."""
    period = round(SECOND/hz)
    rng = Random(seed)
    for i in range(round(seconds*fps)):
        at = round(i*SECOND/fps) + SECOND
        ready = at - round(rng.uniform(0, jitter)*period)
        deadline = (ready//period+2)*period + round(phase*period)
        yield Observation(at, i, ready, deadline, period)


class PhaseTest(unittest.TestCase):
    def test_wrap_and_best_arc(self):
        self.assertAlmostEqual(distance(.99, .01), .02)
        centre, n = densest([.90, .95, 0, .06, .39, .58])
        self.assertEqual(n, 4)
        self.assertAlmostEqual(centre, .98)
        self.assertEqual(densest([]), (None, 0))
        self.assertEqual(densest([0, .25, .5, .75])[1], 2)
        self.assertEqual(densest([.9]*40)[1], 40)

    def test_oracle_matches_exhaustive_starting_points(self):
        rng = Random(11)
        for n in range(1, 51):
            values = [rng.random() for _ in range(n)]
            count = max(sum((v-start) % 1 <= .25 for v in values) for start in values)
            self.assertEqual(densest(values)[1], count)

    def test_stable_fractional_and_integer_profiles(self):
        for fps, hz in [(60, 120), (120, 120), (90, 120), (60, 90), (60000/1001, 119.88)]:
            with self.subTest(fps=fps, hz=hz):
                result = replay(stream(fps, hz), SECOND, 4*SECOND, fps)
                self.assertEqual(result["accuracy_pct"], 100)
                self.assertEqual(result["good_windows"], 8)
                self.assertEqual(result["oracle_good"], 12)
                self.assertEqual(result["selected_hits"], result["selected_mode_hits"])

    def test_future_outcomes_do_not_change_first_forecast(self):
        events = list(stream(60, 120, seconds=1.25))
        before = replay(events, SECOND, 2*SECOND+HORIZON, 60)
        for i in range(60, 75):
            e = events[i]
            events[i] = replace(e, deadline=e.deadline+e.period//2)
        after = replay(events, SECOND, 2*SECOND+HORIZON, 60)
        self.assertEqual(after["selected"], 15)
        self.assertEqual(after["selected_hits"], 0)
        self.assertEqual(after["selected_mode_hits"], 0)
        self.assertEqual(after["oracle_hits"], len(events))
        self.assertEqual(before["max_r"], after["max_r"])
        self.assertEqual(before["selected_hits"], 15)

    def test_reset_invalidates_horizon_and_purges_history(self):
        for reason in ("mode", "sequence", "fallback", "gap"):
            events = list(stream(60, 120, seconds=1.25))
            e = events[62]
            if reason == "mode":
                events[62] = replace(e, period=e.period*2)
            elif reason == "sequence":
                events[62] = replace(e, frame=999)
            elif reason == "fallback":
                events[62] = replace(e, fault=reason)
            else:
                del events[62:65]
            r = replay(events, SECOND, 2*SECOND+HORIZON, 60)
            self.assertEqual(r["selected"], 2)
            self.assertEqual(r["good_windows"], 0)
            self.assertIn(reason, r["resets"])
            self.assertGreater(r["aborted"], 0)

    def test_expiry_and_prefix_guards(self):
        p = Predictor(60)
        events = list(stream(60, 120, seconds=1))
        for e in events:
            p.add(e)
        with self.assertRaises(ValueError):
            p.forecast(events[-1].at)
        self.assertIsNotNone(p.forecast(2*SECOND))
        self.assertIsNone(p.forecast(3*SECOND))
        self.assertEqual(len(p.samples), 0)
        for rate in (0, float("nan"), -1, float("inf")):
            with self.assertRaises(ValueError):
                Predictor(rate)

    def test_low_concentration_abstains_and_empty_is_not_a_hit(self):
        r = replay(stream(60, 120, jitter=1), SECOND, 4*SECOND, 60)
        self.assertGreater(r["trained"], 0)
        self.assertEqual(r["active"], 0)
        self.assertIsNone(r["accuracy_pct"])
        empty = replay([], 0, SECOND, 60)
        self.assertIsNone(empty["coverage_pct"])
        self.assertEqual(empty["oracle_hits"], 0)

    def test_group_by_atomic_stamp_and_reject_invalid_events(self):
        def rows(t, f, pairs):
            return [dict(time_ns=t, frame=f, stage=k, value=v) for k, v in pairs]

        good = [(22, 60), (23, 50), (28, 15)]
        source = (rows(20, 1, good) + rows(30, 2, good+[(27, 1)]) +
                  rows(40, 3, good+[(23, 50)]) + rows(50, 4, good[:2]))
        samples = list(observations(source, 10, 55, 10))
        self.assertEqual([e.fault for e in samples], ["", "fallback", "invalid", "invalid"])
        with self.assertRaises(ValueError):
            list(observations(reversed(source), 10, 55, 10))
