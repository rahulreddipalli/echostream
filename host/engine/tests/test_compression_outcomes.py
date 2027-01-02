import unittest

from compression_outcomes import analyze, disposition, outcome, preceding
from test_host_compression import batch


class DispositionTest(unittest.TestCase):
    def test_ambiguous_incomplete_and_reversed_are_unavailable(self):
        self.assertEqual(disposition({5:40, 7:40}), 1)
        self.assertEqual(disposition({5:40, 6:42}), 0)
        for events in ({}, {6:50}, {7:20}, {5:30}, {5:3,6:4,7:5}, {5:8,7:7}):
            self.assertIsNone(disposition(events))

    def test_missing_gaps_not_treated_as_success(self):
        gaps = preceding([1, 101, 301, 451, 602], [(180,250)], 100)
        self.assertEqual(gaps, {101:0,451:0,602:1})
        client = {1:{5:1,6:5}, 2:{5:2,6:6}}
        out = outcome(2, client, {1:101,2:301}, gaps)
        self.assertEqual(out["both_gaps"], 0)
        self.assertIsNone(out["any_long"])
        self.assertEqual(outcome(2,client,{1:451,2:602},gaps)["any_long"], 1)
        client[2] = {5:3,7:5}
        with self.assertRaises(ValueError):
            outcome(2,client,{2:602},gaps)

    def test_do_not_condition_discard_on_presentation(self):
        frames = {i:batch(t) for i,t in enumerate((0, 160, 200, 300, 400))}
        client = {i:{5:1,6:5} for i in frames}
        client[1] = {5:1,7:5}
        row = next(analyze(frames, client, {}, {}, 100, 0))
        self.assertEqual(row["prior"], "long")
        self.assertEqual(row["known"], 1)
        self.assertEqual(row["case_any_discard"], 1)
        self.assertEqual(row["joint_display"], 0)
        del client[4]
        row = next(analyze(frames, client, {}, {}, 100, 0))
        self.assertEqual(row["known"], 0)
        self.assertEqual(row["case_unilateral_discard"], 1)
        self.assertEqual(row["control_known"], 0)
