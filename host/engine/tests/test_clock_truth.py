import unittest

from clock_epoch import EpochClock
from clock_truth import CASES, CHANGE, Scenario, evaluate, observations
from delivery_replay import MS, SECOND
from trace_report import ClockSample


def sample(i):
    t = i*SECOND
    return ClockSample(t-MS, t, t+10, t+MS)


class EpochTest(unittest.TestCase):
    def test_invalidation_closes_old_generation_both_ways(self):
        clock = EpochClock()
        for i in (0, 1):
            clock.receive(0, i, sample(i))
        self.assertIsNotNone(clock.bounds(0, 2*SECOND, 2*SECOND))
        generation = clock.invalidate()
        self.assertIsNone(clock.bounds(0, 2*SECOND, 2*SECOND))
        clock.receive(0, 10, sample(2))
        clock.receive(2, 11, sample(3))
        clock.receive(generation, 0, sample(3))
        self.assertIsNone(clock.bounds(generation, 4*SECOND, 4*SECOND))
        clock.receive(generation, 1, sample(4))
        self.assertIsNotNone(clock.bounds(generation, 5*SECOND, 5*SECOND))
        self.assertIsNone(clock.bounds(0, 5*SECOND, 5*SECOND))
        self.assertEqual(clock.clock.reasons["wrong_generation"], 2)

    def test_reordered_callbacks_cannot_replace_fresh_evidence(self):
        clock = EpochClock()
        for i in (2, 3, 3, 1):
            clock.receive(0, i, sample(i))
        self.assertEqual(clock.clock.samples, [sample(2), sample(3)])
        self.assertEqual(clock.clock.reasons["stale_callback"], 2)
        self.assertIsNone(clock.bounds(0, 10*SECOND, 10*SECOND))

    def test_bounded_storage_requalifies_on_overflow(self):
        clock = EpochClock()
        for i in range(clock.MAX_PENDING_SAMPLES+1):
            clock.receive(0, i, ClockSample(i*100, i*100+10, i*100+20, i*100+30))
        self.assertEqual(len(clock.clock.samples), 1)
        self.assertEqual(clock.clock.reasons["sample_limit"], 1)
        self.assertIsNone(clock.bounds(0, SECOND, SECOND))


class TruthTest(unittest.TestCase):
    def test_dispatch_generation_retained_on_late_delivery(self):
        delayed = Scenario('delayed', 10, callback_us=900000, signalled=True)
        rows = list(observations(delayed, 11))
        self.assertTrue(any(r.available > CHANGE and not r.generation for r in rows))
        self.assertEqual(rows, list(observations(delayed, 11)))

    def test_in_envelope_truth_and_average_drift(self):
        for case in CASES:
            if abs(case.ppm) > 500 or case.bad_stamp or (case.step_ns and not case.signalled):
                continue
            with self.subTest(case=case.name):
                offline, causal, epoch = evaluate(case, 11, 12)
                self.assertEqual(epoch["outside"], 0)
                self.assertEqual(epoch["unqualified"], 0)
                self.assertGreater(epoch["available"], 0)
                self.assertEqual(epoch["drift_covered"], 1)
                if case.signalled:
                    self.assertLess(epoch["first_after_change_ms"], 3000)
                    if case.step_ns:
                        self.assertGreater(causal["narrow_outside"], 0)
                if case.name == "late_callback":
                    self.assertGreater(epoch["available"], causal["available"])
                if case.name.startswith("asymmetric"):
                    self.assertGreater(epoch["error_p95_ms"], 3)
                if case.next_ppm is not None:
                    self.assertGreater(epoch["drift_low_ppm"], case.next_ppm)

    def test_unobservable_faults_and_abstention_are_visible(self):
        for name in ("unsignalled", "biased_stamp", "outside_drift"):
            case = next(c for c in CASES if c.name == name)
            _, _, epoch = evaluate(case, 29, 20)
            if name == "outside_drift":
                self.assertEqual(epoch["available"], 0)
                self.assertIsNone(epoch["error_p95_ms"])
            else:
                self.assertGreater(epoch["narrow_outside"], 0)
                self.assertGreater(epoch["longest_outside_ms"], 0)

    def test_future_information_not_available_at_startup(self):
        offline, causal, guarded = evaluate(Scenario("steady", 0), 29, 60)
        self.assertGreater(offline["available"], causal["available"])
        self.assertEqual(guarded["available"], causal["available"])
        self.assertEqual(guarded["half_p95_ms"], causal["half_p95_ms"])
