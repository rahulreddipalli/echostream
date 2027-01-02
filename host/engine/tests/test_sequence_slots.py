from itertools import product
import unittest

from sequence_slots import MS,best,admissible,earlier,screen


class SequenceTest(unittest.TestCase):
    def test_exhaustive(self):
        for edges in product([None,(1,1),(2,2),(3,3),(2,3)],repeat=4):
            for strict in (False,True):
                for allowed in product([False,True],repeat=3):
                    plans = [(0,0)]
                    for picks in product([False,True],repeat=3):
                        if any(p and not a for p,a in zip(picks,allowed)):
                            continue
                        moves = (False,*picks,False)
                        runs = 0
                        for i,(a,b) in enumerate(zip(moves,moves[1:])):
                            if (a or b) and edges[i] is None:
                                break
                            if b and not a:
                                left = edges[i]
                                runs += 1
                            if a and not b and not admissible(left,edges[i],2,strict):
                                break
                        else:
                            plans.append((sum(picks),-runs))
                    count,neg = max(plans)
                    self.assertEqual(best(edges,[False,*allowed,False],2,strict=strict),(count,-neg))

    def test_joint(self):
        edges = [(2,2),(2,2),(1,1)]
        opts = [False,True,True,False]
        self.assertEqual(best(edges,opts,2),(2,1))
        self.assertEqual(best(edges,opts,2,isolated=True),(1,1))
        self.assertEqual(best(edges,opts,2,strict=True),(0,0))

    def test_stable_trace(self):
        meta = dict(benchmark_start_ns=1,benchmark_end_ns=200*MS,
                    pacing="adaptive",renderer="surface_view",requested_fps="50",
                    adaptive_lead_policy="floor",adaptive_lead_hundredths="110")
        shown = [100*MS,120*MS,140*MS,150*MS]
        display = dict(display_refresh_periods_ns=[10*MS],presentation_layer_count=1,
                       presentations=shown,matchedPresentations=dict(enumerate(shown)),unobservedSpans=[])
        rows = []
        for f,t in enumerate(shown):
            e = {5:t-23*MS,6:t-21*MS,22:t,23:t-10*MS,25:t-10*MS,28:t-22*MS}
            self.assertTrue(earlier(e,meta,10*MS))
            for invalid in ({6:t-20*MS+1},{28:t-21*MS+1},{25:t},{25:0}):
                self.assertFalse(earlier(e|invalid,meta,10*MS))
            rows += [dict(frame=f,stage=k,value=v,time_ns=v if k in (5,6) else e[28])
                     for k,v in e.items()]
        r = screen(meta,rows,display)
        self.assertEqual((r["sequence"],r["sequence_ms"],r["strict"]),(2,5,0))
        self.assertEqual(screen(meta,rows,display|dict(unobservedSpans=[(shown[1],shown[2])]))
                         ["sequence"],0)
        self.assertEqual(screen(meta,rows+[rows[6]],display)["sequence"],0)
        self.assertEqual(screen(meta|dict(requested_fps=90),rows,display)["status"],"other_ratio")
        self.assertEqual(screen(meta|dict(pacing="balanced"),rows,display)["status"],"other_pacing")

    def test_disconnected(self):
        self.assertEqual(best([(3,3),(1,1),None,(3,3),(1,1)],[True]*6,2,strict=True),(2,2))
        self.assertEqual(best([(3,2),(1,1)],[True]*3,2,strict=True),(0,0))
        self.assertEqual(best([(4,4),(2,2)],[True]*3,3,strict=True),(1,1))
        with self.assertRaises(ValueError):
            best([(2,2)],[True]*2,1.5)
