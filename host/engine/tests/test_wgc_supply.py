from unittest import TestCase

from wgc_supply import account,sampled_rate


class SupplyTest(TestCase):
    def test_steady(self):
        self.assertEqual(sampled_rate([10]*100,100),100)
        self.assertEqual(sampled_rate([5]*100,100),100)
        self.assertEqual(sampled_rate([20]*100,100),50)
        self.assertEqual(sampled_rate([5,15]*50,100),75)
        with self.assertRaises(ValueError):
            sampled_rate([0,10],100)

    def test_missing_grid_step(self):
        frames = {i:{"18":(t+5,i),"19":(t,0),"20":(t+3,0),"4":(t+30,0)}
                  for i,t in enumerate((0,20_000_000,40_000_000))}
        r = account(frames,[],0,2,100,100)
        self.assertEqual(r["double_long"],2)
        self.assertEqual(r["supply_fraction"],1)
        self.assertEqual(r["post_gap"],0)
        del frames[1]
        self.assertEqual(account(frames,[],0,2,100,100)["complete"],0)
        self.assertEqual(account(frames,[],0,3,100,100)["status"],"missing_endpoints")

    def test_excess_retrieval(self):
        frames = {i:{"18":(t,seq),"19":(t,rep),"20":(t,0),"4":(t,0)}
                  for i,(t,seq,rep) in enumerate(((0,1,0),(20_000_000,3,1),(40_000_000,5,0)))}
        r = account(frames,[1,4,6],0,2,100,100)
        self.assertEqual(r["rejects"],1)
        self.assertEqual(r["replacements"],1)
        self.assertEqual(r["supply_fraction"],0)
        self.assertEqual(r["unexplained"],0)
        self.assertEqual(r["double"],0)
