import unittest
from collections import Counter

from capture_factorial import ORDER, CONFIDENCE_ORDER, NS, consistency, validate
from receive_report import matched_cost


def sample(**changes):
    row = dict(arm="A", background=0, overflow=0, seq=1, wgc_100ns=10,
               qpc=12, qpc_hz=10_000_000, sampled=1400, source=1200,
               callback=800, available=900, pickup=1000, dequeue=1500,
               schedule=0, bypass=0, frame=1, deadline=5_000_000,
               input=5_000_000, tolerance=2_083_333, used=5_000_000)
    return row | changes


class CaptureFactorialTest(unittest.TestCase):
    def test_worst_second_can_straddle_two_windows(self):
        # Remove eight neighbouring 10-ms presentations crossing a second.
        samples = [(NS+i*10_000_000, None) for i in range(6200) if not 96 <= i < 104]
        data = consistency(samples, 10_000_000)
        self.assertEqual(data["core_worst_second"], 92)
        self.assertEqual(data["core_missed_slots"], 8)
        self.assertEqual(data["core_worst_ms"], 90)
        self.assertEqual(data["core_holds3"], 1)

    def test_confidence_matrix(self):
        self.assertEqual(len(CONFIDENCE_ORDER), 24)
        for start in (0, 12):
            block = CONFIDENCE_ORDER[start:start+12]
            self.assertEqual(set(block[:6]), {f"{p}-{a}-F" for p in ("light", "ultra") for a in "ADE"})
            self.assertEqual(block[:6], block[6:][::-1])

    def test_confidence_requires_matching_telemetry(self):
        validate(sample(arm="E", confidence=2, schedule=1, bypass=1), "E", False)
        for mode in (1, 3):
            validate(sample(arm="E", confidence=mode), "E", False)
        for changes in (dict(confidence=0), dict(confidence=2), dict(confidence=1, schedule=2),
                        dict(confidence=3, bypass=1), dict(confidence=2, schedule=1)):
            with self.assertRaises(ValueError):
                validate(sample(arm="E", **changes), "E", False)
        with self.assertRaises(ValueError):
            validate(sample(confidence=1), "A", False)

    def test_same_frame_means_exclude_partial_ids_and_keep_signed_transit(self):
        host = {1: {19: 100, 20: 120, 1: 130, 4: 140, 7: 150}, 2: {19: 99}}
        client = {1: {5: 208, 6: 215}, 2: {5: 250, 6: 290}}
        data = matched_cost(host, client, {1: 200, 2: 210}, {1: 198, 2: 220}, {1: 230, 2: 300})
        self.assertEqual(data.pop("matched_ids"), 1)
        self.assertEqual(data["mean_transit_ms"], -2e-6)
        self.assertAlmostEqual(sum(data.values()), 80e-6)
        self.assertIsNone(matched_cost(host, client, {}, {}, {})["mean_wait_ms"])

    def test_plan(self):
        self.assertEqual(len(ORDER), 20)
        self.assertEqual(set(ORDER[:4]), {f"{p}-A-{f}" for p in ("ultra", "light") for f in "FB"})
        self.assertEqual(Counter(ORDER[4:]), {f"{p}-{a}-F": 2 for p in ("ultra", "light") for a in "ABCD"})
        self.assertEqual(ORDER[4:12], ORDER[12:][::-1])

    def test_rejected_and_snapped_timestamp_boundaries(self):
        validate(sample(input=2_916_667), "A", False)
        validate(sample(input=2_916_666, frame=0, used=0), "A", False)
        validate(sample(input=7_083_333, used=7_083_333), "A", False)
        for invalid in (dict(input=2_916_666), dict(input=7_083_333),
                        dict(input=2_916_667, frame=0, used=0)):
            with self.assertRaises(ValueError):
                validate(sample(**invalid), "A", False)

    def test_source_learning_and_independent_guards(self):
        validate(sample(arm="D"), "D", False)
        validate(sample(arm="C", schedule=2), "C", False)
        validate(sample(arm="D", schedule=3, bypass=1), "D", False)
        validate(sample(arm="B", bypass=1, input=1, used=1), "B", False)
        for arm, schedule, bypass in (("A", 1, 0), ("B", 0, 0), ("C", 1, 1), ("D", 0, 1)):
            with self.assertRaises(ValueError):
                validate(sample(arm=arm, schedule=schedule, bypass=bypass), arm, False)

    def test_clock_and_trial_provenance(self):
        validate(sample(qpc_hz=20_000_000, qpc=25, source=1200), "A", False)
        for invalid in (dict(qpc_hz=0), dict(source=1300), dict(overflow=1), dict(seq=0),
                        dict(background=1), dict(arm="B"), dict(available=1050)):
            with self.assertRaises(ValueError):
                validate(sample(**invalid), "A", False)
