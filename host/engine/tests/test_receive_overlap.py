import unittest
from receive_overlap import MS, stages, chain, candidates, controls, score


def sample():
    # Frame 1 completed at 10ms. Its next read starts at 13ms. First receipt
    # of frame 2 has a kernel stamp at 12ms, then the app reads it at 16ms.
    groups = {1:[(9*MS,8*MS,65534,MS,10,0),(14*MS,11*MS,65535,MS,10,1)],
              2:[(16*MS,12*MS,0,MS,10,2),(18*MS,17*MS,1,MS,10,3)]}
    done={1:(1,10*MS),2:(2,19*MS)}
    following={1:(1,13*MS)}
    batches={1:dict(packets=2,start=10,end=100),2:dict(packets=2,start=200,end=300)}
    return groups,done,following,0,batches


class OverlapTest(unittest.TestCase):
    def test_join_and_nonoverlap(self):
        args=sample()
        cases,normal,unverified,valid=candidates(*args)
        self.assertEqual((cases,normal,unverified),({2},set(),set()))
        groups,done,following,_,batches=args
        out=score(2,groups,done,following,batches,valid,{}, {2:25*MS},[],MS,30*MS)
        self.assertEqual((out["overlap"],out["last_to_complete"],out["first_to_show"]),(1,2,13))
        self.assertEqual(out["latest_by_resume"],0)
        following[1]=(1,11*MS)
        self.assertEqual(candidates(*args)[1],{2})
        following[1]=(1,13*MS)
        del done[2]
        self.assertEqual(candidates(*args)[2],{2})

    def test_stage_order(self):
        rows=[dict(frame=2,stage=s,time_ns=t) for t,s in enumerate((2,3,4,21),10)]
        events=stages(rows)[2]
        self.assertEqual(chain(events,9,14)["chain"],"ordered")
        self.assertEqual(chain(events,9,12)["chain"],"reversed")
        self.assertEqual(chain(stages(rows+rows[:1])[2],9,14)["chain"],"missing")
        self.assertEqual(list(controls({5,6},set(),{})),[(5,None),(6,None)])

    def test_polling_hole_censors_visible_timing(self):
        args=sample()
        _,_,_,valid=candidates(*args)
        out=score(2,*args[:3],args[-1],valid,{}, {2:25*MS},[(15*MS,17*MS)],MS,30*MS)
        self.assertNotIn("first_to_show",out)
        with self.assertRaises(ValueError):
            candidates(*args[:3],1,args[-1])
