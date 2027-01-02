from itertools import combinations
from random import Random
import unittest

from recovery_slots import reassign, window, eligibility, screen, MS


class RecoverySlotsTest(unittest.TestCase):
    def test_guard_and_order(self):
        ids = [1,2,3,5]
        client = {i:{5:i*10,6:i*10+1} for i in range(1,6)}
        v = {i:{28:i*10,23:i*10+15,22:i*10+30} for i in client}
        ready = {i:i*10 for i in client}
        self.assertEqual(reassign(ids,ready,*eligibility(ids,client,v,20,.25)),[1,3,4,5])
        self.assertEqual(reassign(ids,ready,*eligibility(ids,client,v,24,.25)),ids)
        out = screen([0,40,50,60,70],dict(zip(ids,[40,50,60,70])),[],0,
                     {i:{"ready":t} for i,t in ready.items()},client,v,20,10,.25)
        self.assertEqual((out["changed"],out["average_periods"]), (2,1))
        del v[3][23]
        self.assertEqual(reassign(ids,ready,*eligibility(ids,client,v,20,0)),ids)

    def test_censoring(self):
        times = [i*MS for i in (0,80,110,159,209,220)]
        shown = dict(enumerate(times))
        self.assertEqual(window(times,shown,[],0), [1,2,3])
        self.assertEqual(window(times,shown,[(115*MS,120*MS)],0), [1,2])
        self.assertEqual(window(times,shown,[],0,30*MS), [1,2])
        del shown[2]
        self.assertEqual(window(times,shown,[],0), [1])

    def test_monotone_requirement(self):
        with self.assertRaises(ValueError):
            reassign([1,3], {1:1,2:4,3:3}, {}, {})
        with self.assertRaises(ValueError):
            reassign([1,2,3], {1:1,3:3}, {}, {})

    def test_exhaustive_small_assignments(self):
        rand = Random(531)
        for _ in range(500):
            ready = dict(enumerate(sorted(rand.choices(range(1,11),k=9))))
            ids = [0]+sorted(rand.sample(range(1,8),rand.randint(1,6)))+[8]
            cutoff = {i:rand.randrange(10) for i in ids if rand.random()<.8}
            decision = {i:rand.randrange(10) for i in ready if rand.random()<.9}
            actual = reassign(ids,ready,decision,cutoff)
            def score(seq):
                return sum(ready[i] for i in seq)
            def valid(seq):
                return all(a == b or (a < b and ready[a] < ready[b] and
                                       decision.get(b,11) <= cutoff.get(a,-1))
                           for a,b in zip(ids,seq))
            assignments = ([0,*x,8] for x in combinations(range(1,8),len(ids)-2))
            self.assertTrue(valid(actual))
            self.assertEqual(score(actual),max(score(x) for x in assignments if valid(x)))
