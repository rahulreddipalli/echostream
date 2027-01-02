import unittest
from target_order import screen


def events(seq):
    data = []
    for f,t,k,v in seq:
        if k == 6:
            data.append(dict(frame=f,time_ns=t-1,stage=22,value=v+5))
        data.append(dict(frame=f,time_ns=t,stage=k,value=v))
    return data


class TargetOrderTest(unittest.TestCase):
    def test_nonmonotone(self):
        rows = events([(1,1,6,50),(2,5,6,50),(3,7,6,49),(4,8,6,53)])
        rows.append(dict(frame=2,time_ns=4,stage=27,value=1))
        scene = screen(rows[::-1],3,20,10)["scene"]
        self.assertEqual(scene["adjacent"],3)
        self.assertEqual(scene["collision_fallback"],1)
        self.assertEqual(scene["target_reuse"],2)
        for k in ("repeat","backward","near","target_near"):
            self.assertEqual(scene[k],1)

    def test_across_drop(self):
        rows = events([(1,1,6,50),(2,2,7,1),(3,3,6,50),(5,4,6,50)])
        d = screen(rows,1,10,10)["scene"]
        self.assertEqual(d["adjacent"],1)
        self.assertEqual(d["repeat"],1)
        self.assertEqual(d["across_discard"],1)
        self.assertEqual(d["after_gap_reuse"],1)
        self.assertEqual(d["gaps"],1)

    def test_unusable(self):
        rows = events([(1,1,6,50),(2,2,6,50),(3,3,6,0),(4,4,6,50)])
        d = screen(rows+[rows[3]],1,10,10)["scene"]
        self.assertEqual(d["adjacent"],0)
        self.assertEqual(d["ambiguous"],2)
        self.assertEqual(d["unstamped"],1)
        with self.assertRaises(ValueError):
            screen(rows,1,10,0)
