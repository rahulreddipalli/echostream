from fractions import Fraction
import unittest

from ordered_cadence import SECOND,analyze,fixed_grid,grid_ratio
from supply_drift import report


P = 8_333_333


class FixedOriginTest(unittest.TestCase):
    def test_rotations(self):
        for phase in range(3):
            data = [(P*((i*4+phase)//3),i) for i in range(300)]
            r = fixed_grid(data,P,90)
            self.assertEqual(r["phase"],phase)
            self.assertEqual(r["ordered"],100)
            self.assertEqual(r["zero_error"],100)
            self.assertEqual(r["end_error"],0)

    def test_phase_never_refits(self):
        s = [(P*((i*4+int(i>=30))//3),i) for i in range(300)]
        r = fixed_grid(s,P,90)
        self.assertEqual(r["phase"],0)
        self.assertLess(r["ordered"],45)
        self.assertEqual(r["longer"],0)
        self.assertEqual(r["max_error"],1)

    def test_exact_rate(self):
        self.assertEqual(grid_ratio(P,90),Fraction(4,3))
        self.assertEqual(grid_ratio(P,"60000/1001"),Fraction(1001,500))
        self.assertEqual(grid_ratio(P,"59.94"),Fraction(2000,999))
        with self.assertRaises(ValueError):
            grid_ratio(P,0)

    def test_missing_and_unknown(self):
        s = [(2*P*i,i if i!=17 else None) for i in range(50) if i!=20]
        r = fixed_grid(s,P,60)
        self.assertEqual(r["ordered"],100)
        self.assertEqual(r["unmatched"],1)
        self.assertEqual(r["unseen_ids"],2)
        self.assertEqual(r["excess_min"],1)
        self.assertEqual(r["phase_changes"],0)

    def test_slow_panel(self):
        s = [(2*P*i,2*i) for i in range(50)]
        r = fixed_grid(s,2*P,120)
        self.assertEqual(r["ordered"],100)
        self.assertEqual(r["expected_omissions"],49)
        self.assertEqual(r["excess_max"],0)

    def test_fail_closed(self):
        self.assertEqual(analyze(dict(periods=[P,2*P],layers=1))["status"],"variable_or_multiple")
        s = [(i*2*P,i) for i in range(30)]
        self.assertEqual(fixed_grid(s+[(61*P,0)],P,60)["status"],"nonmonotone_ids")
        self.assertEqual(fixed_grid(s+[(61*P+P//2,30)],P,60)["status"],"off_grid")

    def test_constant_delay(self):
        data = dict(layers=1,periods=[P],holes=[],fps=120,
                    samples=[(SECOND+i*2*P,i) for i in range(50)])
        rows = [dict(stage=4,time_ns=9*SECOND+i*2*P,frame=i) for i in range(50)]
        r = report(data,rows)
        self.assertAlmostEqual(r["host_displacement"],49,4)
        self.assertEqual(r["residual"],0)
        self.assertEqual(report(data,rows+rows[:1])["status"],"missing_endpoints")
