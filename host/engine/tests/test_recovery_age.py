import unittest
from recovery_age import SECOND, MS, reference, age_bounds, recover, replacement, timing_values


class RecoveryAgeTest(unittest.TestCase):
    def test_offset_invariance_and_rate_sensitivity(self):
        h = {i:{"ready":10**15+i*SECOND} for i in range(3)}
        shown = {i:10**17+i*SECOND for i in h}
        shown[2] += 3*MS
        lo,mid,hi = age_bounds(2,[0,1],shown,h)
        self.assertEqual((lo,mid,hi),(2.25*MS,3*MS,3.75*MS))
        self.assertEqual(age_bounds(2,[0,1],{i:t-10**16 for i,t in shown.items()},h)[1], 3*MS)
        with self.assertRaises(ValueError):
            age_bounds(0,[2],shown,h)

    def test_reference_requires_observed_margins(self):
        presents = [i*20*MS for i in range(300)]
        ids = {t:i for i,t in enumerate(presents)}
        batches = {f:{} for f in ids.values()}
        self.assertEqual(reference(presents,ids,batches,[],2*SECOND,0),[])
        self.assertEqual(len(reference(presents,ids,batches,[],2*SECOND,0,False)),50)
        self.assertEqual(len(reference(presents,ids,batches,[],3*SECOND,0)),50)
        hole = [(4*SECOND,5*SECOND)]
        self.assertEqual(reference(presents,ids,batches,hole,6*SECOND,0),
                         list(range(100,150)))
        self.assertEqual(reference(presents,ids,batches,[(0,SECOND)],3*SECOND,0),[])

    def test_only_confirm_after_three_adjacent_ids(self):
        step = 20*MS
        shown = {i:i*step for i in range(201)}
        # A 60 ms interruption. First delivered picture is two periods stale.
        shown.update({201:4*SECOND+60*MS, 204:4*SECOND+80*MS,
                      205:4*SECOND+100*MS,206:4*SECOND+120*MS})
        batches = {i:{"ready":i*step} for i in shown}
        def trace(holes):
            return recover(201,4*SECOND+40*MS,4*SECOND,step,list(shown.values()),
                           shown,holes,batches,{},0,True)
        result = trace([])
        self.assertEqual((result["first_ms"],result["age_ms"]), (20,40))
        self.assertEqual((result["streak_start_ms"],result["normal_ms"]), (40,80))
        self.assertEqual(trace([(shown[204],shown[205])])["status"],"unobserved")
        shown[206] += 30*MS
        self.assertEqual(trace([])["status"],"new_gap")
        self.assertNotIn("normal_ms",trace([]))

    def test_order_cost_and_missing_timing(self):
        values = {2:{22:80,23:65}, 3:{28:60}}
        client = {2:{6:55},3:{5:59}}
        r = replacement(2,80,3,20,client,values)
        self.assertEqual((r["ready_guard"],r["ordered_guard"]), (1,0))
        self.assertEqual(replacement(2,80,4,20,client,values)["ordered_guard"], 1)
        values[3][28] += 1
        self.assertEqual(replacement(2,80,4,20,client,values)["ready_guard"], 0)
        self.assertEqual(replacement(2,80,4,20,client,{})["timing"], "unavailable")
        client[2][6] = 66
        self.assertEqual(replacement(2,80,4,20,client,values)["timing"], "late")
        row = dict(frame=1, time_ns=10, stage=28, value=45)
        self.assertEqual(timing_values([row,row],10,11),{1:{28:0}})
