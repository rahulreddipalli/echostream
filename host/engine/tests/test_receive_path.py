import unittest
from receive_path import MS,metric,summarize


SAMPLE = [(100,90,65535,20,1,0),(120,102,0,8,3,1),(175,108,1,16,2,2)]


class ReceivePathTest(unittest.TestCase):
    def test_split_critical_path_before_late_packet(self):
        status,v=metric(SAMPLE,(2,140),3)
        self.assertEqual(status,"ok")
        self.assertEqual((v["critical"],v["ordered"],v["queued"],v["read"]),(38,38,10,8))
        self.assertEqual((v["processing"],v["finish"],v["tail"]),(3,17,35))
        self.assertEqual(v["queued"]+v["read"]+v["processing"]+v["finish"],v["critical"])

    def test_maximum_precompletion_only(self):
        records=[SAMPLE[0],(120,80,0,8,3,1),SAMPLE[2]]
        status,v=metric(records,(2,140),3)
        self.assertEqual(status,"ok")
        self.assertFalse(v["strict"])
        self.assertEqual((v["critical"],v["ordered"]),(50,60))

    def test_overlap_and_tail_are_independent(self):
        groups={1:SAMPLE,2:[(190,150,2,12,1,3)]}
        row=summarize(groups,{1:(2,140)},{1:(1,159)},0,{1:dict(packets=3)},16*MS)
        self.assertEqual((row["valid"],row["same"],row["comparable"],row["overlap"]), (1,1,1,1))
        self.assertEqual(row["overlap_ms"],0)
        self.assertEqual(row["tail_packets"],1)
        groups[2][0]=(190,150,4,12,1,3)
        row=summarize(groups,{1:(2,140)},{1:(1,159)},0,{1:dict(packets=3)},16*MS)
        self.assertEqual(row["comparable"],0)

    def test_invalid_and_ambiguous_windows(self):
        self.assertEqual(metric(SAMPLE,None,3)[0],"incomplete")
        self.assertEqual(metric(SAMPLE,(2,140),4)[0],"incomplete")
        self.assertEqual(metric(SAMPLE,(2,122),3)[0],"read_order")
        self.assertEqual(metric(SAMPLE,(2,160),3)[0],"read_order")
        self.assertEqual(metric(SAMPLE[::2],(1,110),2)[0],"sequence")
        self.assertEqual(metric([(50,0,10,5,1,2)],(1,70),1)[0],"stamp")
