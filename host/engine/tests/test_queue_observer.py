import unittest
from queue_observer import observed, recent_gap, score


class QueueObserverTest(unittest.TestCase):
    @staticmethod
    def inputs():
        client = {i:{2:t} for i,t in enumerate((0,100,300,400,500))}
        client[4].update({5:550,6:551})
        client[5] = {21:550,5:575}
        return client

    def test_only_observed_information(self):
        client = self.inputs()
        first = next(score(client,100,100))
        self.assertEqual((first["active"],first["active_fast"],first["active_very_fast"]), (1,1,0))
        client[5][21] = 551
        late = next(score(client,100,100))
        self.assertEqual((late["active"],late["fast"]), (0,1))
        client[5] = {21:540}
        missing = next(score(client,100,100))
        self.assertEqual((missing["active"],missing["active_unscored"],missing["fast"]), (1,1,0))
        client[5][5] = 560
        self.assertEqual(next(score(client,100,100))["active_very_fast"], 1)

    def test_missing_history_never_becomes_quiet(self):
        client = self.inputs()
        self.assertEqual(recent_gap(client,4,499,100),"unknown")
        client[1][2] = 101
        self.assertEqual(recent_gap(client,4,550,100),"other")
        client[1][2] = 301
        self.assertEqual(recent_gap(client,4,550,100),"unknown")
        del client[1]
        self.assertEqual(recent_gap(client,4,550,100),"unknown")

    def test_duplicate_queue_not_evidence(self):
        rows = [dict(frame=42, stage=k, time_ns=t) for k,t in
                ((2,10),(5,12),(21,14),(21,15),(21,16),(6,17))]
        self.assertEqual(observed(rows,11,17),{42:{5:12}})

    def test_discard_not_omitted(self):
        client = self.inputs()
        client[4][7] = client[4].pop(6)
        rows = list(score(client,100,100))
        self.assertEqual([r["active"] for r in rows], [0,1,0,0,0,0])
        with self.assertRaises(ValueError):
            list(score(client,100,0))
