from math import inf,nan
import unittest

from fold_replay import DOCS, load_csv
from m410_sensitivity import blocks, matrix, sets, summarize
from paired_sensitivity import completion, describe


class PairedTest(unittest.TestCase):
    def test_sign_unit(self):
        d = describe([(1,2),(3,5),(4,8)])
        self.assertEqual(d["signflip"], .25)
        self.assertEqual((d["boot_low"],d["boot_high"]), (1,4))
        self.assertEqual((d["drop_low"],d["drop_high"]), (1.5,3))
        self.assertEqual(describe([(1,1)]*3)["signflip"], 1)

    def test_pairing_can_change_direction(self):
        d = describe([(1,2),(2,3),(5,0)])
        self.assertEqual(d["paired"], 1)
        self.assertEqual(d["independent"], 0)
        self.assertLess(d["rematch_low"], 0)
        self.assertGreater(d["rematch_high"], 0)

    def test_unsupported_sizes_and_values(self):
        for pairs in ([], [(2,3)]*7, [(nan,1)], [(inf,0)], [(1e308,-1e308)]):
            with self.assertRaises(ValueError):
                describe(pairs)
        d = describe([(1,2)])
        for name in ("signflip","drop_low","boot_high","rematch_low"):
            self.assertIsNone(d[name])

    def test_censoring(self):
        self.assertEqual(completion([(99,91),(90,None),(None,94)],0,100), (-8,10))
        self.assertEqual(completion([(1,0),(2,3),(None,None)],0,100), (-1,1))
        self.assertEqual(completion([(1,0),(None,None),(None,None)],0,100), (-100,100))
        self.assertEqual(completion([(1,0),(2,3),(2,3)],0,100), (1,1))
        with self.assertRaises(ValueError):
            completion([(nan,10)],0,100)

    def test_missing_both(self):
        _,ids = next(sets())
        rows = list(blocks({},ids))
        self.assertEqual(len(rows),3)
        self.assertIsNone(rows[0]["delta_core_cadence"])
        self.assertIsNone(rows[0]["payload_within_5pct"])
        self.assertIsNone(summarize({},ids,"core_cadence"))

    def test_clock_sensitivity(self):
        cells = dict(a=dict(arrival_p50=30,clock_p95=1), b=dict(arrival_p50=32,clock_p95=3))
        results = summarize(cells,[("a","b"),("c","b")],"arrival_p50")
        self.assertEqual((results["stress_low"],results["stress_high"]), (-2,6))
        self.assertEqual((results["miss_a"],results["miss_b"]), (1,0))

    def test_full_schedule(self):
        configs = list(sets())
        self.assertEqual(len(configs),16)
        for axis in ("policy","capture"):
            names = [v for c,ids in configs if c["axis"] == axis for pair in ids for v in pair]
            self.assertEqual(len(set(names)),48)
            self.assertEqual(len(names),48)

    def test_reject_invalid_plan(self):
        r = next(r for r in load_csv(DOCS/"fold5-m410.csv") if r["trial"] == "wired-AF-1")
        self.assertIn("wired-AF-1",matrix([r]))
        for rows in ([r,r],[r|dict(capture="legacy")],[r|dict(fps="90")],
                     [r|dict(core_cadence="101")],[r|dict(foreground="nan")]):
            with self.assertRaises(ValueError):
                matrix(rows)
