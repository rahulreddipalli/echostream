import unittest
from random import Random

from probe_exposure import MS, SECOND, gaps, hits, screen


class ProbeExposureTest(unittest.TestCase):
    def test_precedence(self):
        t = SECOND
        for offset in (-51, -50, -1, 0, 1):
            self.assertEqual(hits([t], [t+offset*MS]), int(-50 <= offset <= 0))
        self.assertEqual(hits([t], [t-2, t-1]), 1)
        self.assertEqual(hits([t], []), 0)

    def test_rotations(self):
        n, active, null = screen([100*MS,1100*MS], [(90*MS,91*MS),(1090*MS,1110*MS)],
                                 0, 2*SECOND, Random(3))
        self.assertEqual((n,active), (2,1))
        self.assertEqual(set(null), {0,2})
        self.assertTrue(.07 < sum(null)/len(null) < .13)

    def test_adjacent_control(self):
        tx, rx = {}, {}
        for f in range(5):
            t, r = (100+10*f)*MS, (100+35*f)*MS
            tx[f] = dict(ready=t, start=t, end=t, packets=1, requests=[(t,1)])
            rx[f] = [1,r,r,r,r,True]
        def pick():
            return gaps(tx,rx,0,SECOND,60,1)
        self.assertEqual(pick(), (4,[100*MS]))
        rx[1][0] = 2
        self.assertEqual(pick(), (2,[170*MS]))
        rx[3][5] = False
        self.assertEqual(pick(), (0,[]))

    def test_source_gap(self):
        tx = {f:dict(ready=t, start=t, end=t, packets=1, requests=[(t,1)])
              for f,t in enumerate([MS,31*MS])}
        rx = {f:[1,r,r,r,r,True] for f,r in enumerate([MS,70*MS])}
        self.assertEqual(gaps(tx,rx,0,SECOND,60,1), (0,[]))
        self.assertEqual(gaps(tx,rx,0,SECOND,30,2), (1,[MS]))
        self.assertEqual(gaps(tx,rx,MS+1,SECOND,30,1), (0,[]))
