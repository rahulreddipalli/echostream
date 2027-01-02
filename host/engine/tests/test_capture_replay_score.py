import csv
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from capture_replay_score import compare, paired


class ScreenTests(unittest.TestCase):
    def setUp(self):
        self.base = dict(fresh=740, copies=750, age50=.5, age95=.8, interval99=1.5,
                         gaps=2, compressed=2, interval01=.9)

    def test_primary_screen_and_exploratory_compression_remain_separate(self):
        self.assertFalse(compare(self.base, self.base)["passed"])
        row = dict(self.base, fresh=748, compressed=8)
        result = compare(self.base, row)
        self.assertTrue(result["passed"])
        self.assertTrue(result["compression_loss"])
        self.assertFalse(compare(self.base, dict(row, copies=826))["passed"])
        self.assertFalse(compare(self.base, dict(row, age95=.91))["passed"])
        self.assertFalse(compare(self.base, dict(row, fresh=777))["passed"])
        self.assertFalse(compare(self.base, dict(row, interval99=1.61))["passed"])
        self.assertFalse(compare(self.base, dict(row, gaps=6))["passed"])

    def test_excess_copy_cost_or_fresh_loss_disqualifies_faster_age(self):
        row = dict(self.base, age50=.3)
        self.assertTrue(compare(self.base, row)["passed"])
        self.assertFalse(compare(self.base, dict(row, fresh=736))["passed"])
        self.assertFalse(compare(self.base, dict(row, copies=830))["passed"])

    def test_refuse_incomplete_or_duplicate_cells(self):
        row = dict(self.base, seed=7, millihz=59940, supply="equal", pressure=2,
                   picker="m2", bypass=0, produced=832)
        with TemporaryDirectory() as folder:
            path = Path(folder) / "cases.csv"
            with path.open("w", newline="") as out:
                writer = csv.DictWriter(out, fieldnames=row)
                writer.writeheader()
                writer.writerow(row)
            with self.assertRaisesRegex(ValueError, "incomplete"):
                list(paired([path]))
            with self.assertRaisesRegex(ValueError, "duplicate"):
                list(paired([path, path]))
