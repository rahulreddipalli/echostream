import unittest

from delivery_screen import MS, SECOND, evaluate, evidence, silent


class DeliveryScreenTest(unittest.TestCase):
    def test_previous_observation_cannot_see_later_packets(self):
        self.assertTrue(silent([2, 21, 22], 20, 10, 0))
        self.assertFalse(silent([2, 20, 21], 20, 10, 0))
        self.assertIsNone(silent([21, 22], 20, 10, 0))
        self.assertIsNone(silent([2, 3], 4, 10, 0))

    def test_missing_timestamps_are_unknown(self):
        self.assertEqual(evidence({"status": "missing_id"}, 70, 50), (None, True))
        self.assertEqual(evidence({"status": "matched", "kernel_ms": 10}, None, 50), (False, None))
        self.assertEqual(evidence({"status": "matched", "kernel_ms": 50}, None, 50), (True, True))

    def test_mid_frame_stall_and_prior_silence_are_distinct(self):
        a = 2 * SECOND
        b, c = a + 90 * MS, a + 106 * MS
        rows = evaluate([a, b, c], {1: a, 2: b, 3: c}, [], 0, 64*SECOND, 16*MS,
                        {1: 0, 2: 16*MS, 3: 32*MS}, {1: 0, 2: 15*MS, 3: 32*MS},
                        {2: {"kernel_gap_at_max_read_ms": 82}, 3: {"kernel_gap_at_max_read_ms": 1}},
                        [a-1, b-20*MS, b+1], [a-1, b-1])
        scores = {row["signal"]: row for row in rows}
        self.assertEqual(scores["first_packet"]["gap_negative"], 1)
        self.assertEqual(scores["first_or_within"]["gap_positive"], 1)
        self.assertEqual(scores["prior_read_silence"]["gap_negative"], 1)
        self.assertEqual(scores["prior_read_silence"]["other_positive"], 1)
        self.assertEqual(scores["prior_complete_silence"]["other_negative"], 1)

    def test_no_classification_for_unknown_capture_span_or_edges(self):
        a = SECOND
        rows = evaluate([a-1, a, a+100*MS, 63*a], {}, [(a, a+90*MS)], 0, 65*a,
                        8*MS, {}, {}, {}, [], [])
        for row in rows:
            self.assertEqual(row["unobserved"], 1)
            self.assertFalse(any(v for k,v in row.items() if k.startswith(("gap_", "other_"))))
