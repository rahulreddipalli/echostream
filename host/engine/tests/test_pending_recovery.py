import unittest
from pending_recovery import replay, session, compare, reasons_from


class PendingTest(unittest.TestCase):
    @staticmethod
    def trace():
        client = {1:{2:10,5:11,6:12},2:{2:210,5:211,6:212},
                  3:{2:220,21:222,5:240,6:242},4:{2:230,21:231,5:250,7:251}}
        values = {i:{22:330,23:300} for i in client}
        return client,values

    def test_first_protected_next_budget_discard_used(self):
        client,values = self.trace()
        trials = replay(client,values,{4:2},100,40)
        self.assertEqual(len(trials),1)
        self.assertEqual((trials[0].original,trials[0].assigned,trials[0].waited),(3,4,9))
        self.assertEqual(session(client,trials,[])["unordered"],0)
        result = compare([2,3,5],{i:{"ready":i*100} for i in range(6)},trials,100)
        self.assertEqual((result["average_periods"],result["first_held"]), (1,0))

    def test_never_borrow_queued_or_future_timing(self):
        client,values = self.trace()
        client[4][21] = 243
        self.assertEqual(replay(client,values,{4:2},100,40),[])
        client[4][21] = 241
        values[3][23] = 252
        self.assertEqual(replay(client,values,{4:2},100,40),[])
        values[3][23] = 275
        values[3][22] = 286
        self.assertEqual(replay(client,values,{4:2},100,40),[])

    def test_timeout_and_reasons(self):
        client,values = self.trace()
        no = replay(client,values,{4:1},100,40)[0]
        self.assertEqual((no.reason,no.assigned),("flush",3))
        client[4][7] = 263
        late = replay(client,values,{4:2},100,40)[0]
        self.assertEqual((late.reason,late.released),("timeout",262))
        del client[4][7]
        self.assertEqual(replay(client,values,{},100,40)[0],late)
        row = dict(time_ns=251,frame=4,stage=7,value=2)
        self.assertEqual(reasons_from([row,row],0,300),{4:None})

    def test_gaps_reset_and_unobserved_input_disables_hold(self):
        client,values = self.trace()
        client[2][2] = 209
        self.assertEqual(replay(client,values,{4:2},100,40),[])
        del client[1][2]
        self.assertEqual(replay(client,values,{4:2},100,40),[])
        with self.assertRaises(ValueError):
            replay(client,values,{},0,40)
