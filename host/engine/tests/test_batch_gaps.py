import unittest
from batch_gaps import location


def fixture(split=4,extra=100):
    batches, groups = {}, {}
    for i in range(4):
        batches[i] = dict(start=i*100,end=i*100+30,packets=4,requests=[(i*100,2),(i*100+5,2)],
                          counts=[2,2],fallback=0)
        groups[i] = []
        for j in range(4):
            k = i*100+j*2+1000+(extra if (i-1)*4+j>=split else 0)
            groups[i].append((k+1,(65529+i*4+j)%65536,k,j==3))
    return (groups,{1:1010,2:1210},0),batches


class GapTest(unittest.TestCase):
    def test_between_frames_including_late_tail(self):
        data,batches = fixture()
        out = location(2,data,batches,40)
        self.assertEqual((out["location"],out["large"]),("between_frames",1))
        self.assertEqual((out["left_after"],out["right_after"],out["late"]),(1,0,2))
        self.assertAlmostEqual(out["excess_ms"],99/1e6)
        self.assertEqual(location(2,*fixture(extra=0),40)["large"],0)

    def test_boundaries_and_inside_bursts(self):
        for split,label in ((1,"inside_batch"),(2,"between_batches"),(5,"inside_batch"),(6,"between_batches")):
            out=location(2,*fixture(split),40)
            self.assertEqual((out["location"],out[label]),(label,1))

    def test_no_guessing(self):
        data,batches = fixture()
        groups,complete,_ = data
        self.assertEqual(location(2,(groups,complete,1),batches,40)["status"],"trace_omitted")
        batches[1]["fallback"] = 1
        self.assertEqual(location(2,data,batches,40)["status"],"ambiguous_batch")
        batches[1]["fallback"] = 0
        groups[2].reverse()
        self.assertEqual(location(2,data,batches,40)["status"],"unordered_or_missing")
        groups[2].reverse()
        groups[0].pop()
        self.assertEqual(location(2,data,batches,40)["status"],"missing_or_extra")

    def test_tiny_kernel_inversions_are_never_silently_sorted(self):
        data,batches = fixture()
        rec = data[0][1]
        read,seq,stamp,late = rec[1]
        rec[1] = read,seq,stamp-3,late
        score = location(2,data,batches,40)
        self.assertEqual(score["status"],"reversed")
        self.assertEqual((score["inversion_ns"],score["reversed_count"]), (1,1))
        self.assertEqual(score["threshold_margin_ns"],19)
