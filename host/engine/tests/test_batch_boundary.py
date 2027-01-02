import unittest
from batch_boundary import summarize,MS


def example(extra=MS, size=49):
    host=100_000
    b=dict(counts=[46,size-46] if size>46 else [size],packets=size,
           requests=[(20,46),(20+host,size-46)] if size>46 else [(20,size)],fallback=0,fec=5)
    group=[]
    for i in range(size):
        k=10000+i*500+(host+extra-500 if i>=46 else 0)
        group.append((k+300,(65514+i)%65536,k,i>=46))
    return group,b


def one(group,b,omitted=0):
    return next(summarize({1:group},{1:40000},omitted,{1:b}))


class BoundaryTest(unittest.TestCase):
    def test_wrap_threshold_and_post_completion_tail(self):
        row=one(*example())
        self.assertEqual((row["edge_n"],row["edge_high"],row["edge_tail"]), (1,1,1))
        self.assertEqual((row["edge_lower"],row["edge_upper"]), (0,1))
        self.assertEqual((row["joint_edge"],row["joint_near"],row["joint_mid"]),(1,0,0))
        self.assertEqual(row["edge_extra_p50_ms"],1)
        self.assertEqual(one(*example(MS-1))["edge_high"],0)

    def test_inversion_away_from_tested_pair_and_at_pair(self):
        group,b=example()
        r,s,k,t=group[8]
        group[8]=(r,s,k-700,t)
        row=one(group,b)
        self.assertEqual((row["strict"],row["edge_high"],row["joint"]),(0,1,1))
        r,s,k,t=group[46]
        group[46]=(r,s,group[45][2]-1,t)
        row=one(group,b)
        self.assertEqual((row["edge_back"],row["edge_read_high"]),(1,1))
        self.assertNotIn("joint",row)

    def test_single_request_and_incomplete_sequence(self):
        group,b=example(size=31)
        row=one(group,b)
        self.assertEqual((row["kind"],row["mid_n"]),("single",1))
        self.assertNotIn("edge_high",row)
        self.assertEqual(one(group[:-1],b)["incomplete"],1)
        self.assertEqual(one(group,b,1)["omitted"],1)
        group[2]=group[1]
        self.assertEqual(one(group,b)["sequence"],1)

    def test_ignore_invalid_stamps_and_unmatched_batch_evidence(self):
        group,b=example()
        r,s,k,t=group[0]
        group[0]=(r,s,0,t)
        self.assertEqual(one(group,b)["invalid_stamp"],1)
        b["fallback"]=1
        self.assertEqual(one(group,b)["ambiguous"],1)
