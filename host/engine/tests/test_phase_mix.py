import unittest

from decision_cost import account,analyze,compare,split
from phase_mix import points
from phase_standardize import partition,quantiles,standardize,profile


class PhaseMixTest(unittest.TestCase):
    def setUp(self):
        self.meta = dict(renderer="surface_view",benchmark_start_ns="1",benchmark_end_ns="500")
        self.display = dict(display_refresh_periods_ns=[10],presentation_layer_count=1,
                            matchedPresentations={1:86},presentations=[5,25,45,65,86],
                            unobservedSpans=[])
        self.events = {5:58,6:60,22:85,23:77,25:75,28:59}
        self.rows = [dict(frame=1,stage=k,time_ns=v if k<=6 else 59,value=v)
                     for k,v in self.events.items()]

    def test_prior_only(self):
        point, = points(self.meta,self.rows,self.display)
        self.assertEqual(point["phase"],.3)
        self.assertEqual(point["prior_age_ms"],.000013)
        self.assertEqual(point["grid_error_ms"],.000001)
        self.assertEqual(point["latency_ms"],.000028)
        self.rows = [r for r in self.rows if r["stage"]<=6]
        self.assertEqual(list(points(self.meta,self.rows,self.display)),[point])

    def test_exclusions(self):
        for history,spans,status in (([65,86],[],"no_prior"),([5,65,86],[(5,65)],"unobserved"),
                                     ([45,65,86],[(65,86)],"unobserved")):
            self.display.update(presentations=history,unobservedSpans=spans)
            point, = points(self.meta,self.rows,self.display)
            self.assertEqual(point["status"],status)
        self.display.update(unobservedSpans=[],display_refresh_periods_ns=[2])
        point, = points(self.meta,self.rows,self.display)
        self.assertEqual(point["status"],"old_prior")
        self.rows.append(self.rows[0])
        point, = points(self.meta,self.rows,self.display)
        self.assertEqual(point["status"],"invalid_chain")
        self.display.update(display_refresh_periods_ns=[10,11])
        with self.assertRaises(ValueError):
            list(points(self.meta,self.rows,self.display))

    def test_exact_reweighting(self):
        a = [(.1,1)]*3+[(.7,2)]
        b = [(.1,1)]+[(.7,2)]*3
        mass,qa,qb = standardize(a,b,2)
        self.assertEqual(mass,.5)
        self.assertEqual(qa,qb)
        self.assertEqual(qa,[1,2])
        self.assertEqual(standardize(a,[(.9,1)],10),(0,None,None))
        self.assertEqual(partition([(.99,2),(.01,1)],2,.5),[[2,1],[]])

    def test_invalid(self):
        with self.assertRaises(ValueError):
            quantiles([(1,0)])
        with self.assertRaises(ValueError):
            partition([(1.,1)],8)
        with self.assertRaises(ValueError):
            profile([dict(status="old_prior")],{})

    def test_account_identity(self):
        costs = account(self.events,86,10)
        self.assertEqual([costs[k] for k in ("ready","first","extension","error","total")],
                         [1,16,10,1,28])
        self.assertEqual(account(self.events,84,10)["error"],-1)
        for changes in ({27:1},{25:62},{28:61},{7:1},{25:95}):
            self.assertIsNone(account(self.events|changes,86,10))

    def test_support_and_sign(self):
        p = analyze(self.meta,self.rows,self.display)
        self.assertEqual(p["coverage"],1)
        self.assertEqual(p["extended_pct"],100)
        self.assertEqual(p["total"],.000028)
        for ext,exp in ((2,1),(1,0),(-2,0)):
            q = p|dict(total=p["total"]+3,extension=p["extension"]+ext)
            self.assertEqual(compare(p,q)["explains_half"],exp)
        self.assertIsNone(compare(p,p|dict(coverage=.94))["explains_half"])

    def test_reservation(self):
        self.assertEqual(split(self.events,{22:75,6:58},10),(10,0,0))
        self.assertEqual(split(self.events,{22:65,6:58},10),(0,10,0))
        self.assertEqual(split(self.events|{25:65},{22:65,6:58},10),(10,10,0))
        self.assertEqual(split(self.events|{25:85},None,10),(0,0,0))
        for prior in (None,{6:58},{22:75,6:60},{22:75,6:58,7:1},
                      {22:75,6:58,27:1},{22:72,6:58},{22:85,6:50}):
            self.assertEqual(split(self.events,prior,10),(0,0,10))
