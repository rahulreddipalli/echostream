import unittest

from delivery_pairs import control_distance, host_batches, measures, select_pair
from delivery_replay import SECOND as S, MS


def batch(start=0):
    return dict(start=start, end=start + MS, encoded=100, count=2, fallback=0, span=1, call=.15)


def received(t):
    return dict(done=t, first=t-2*MS, last=t-MS, spread=1, backlog=.25)


class DeliveryPairTest(unittest.TestCase):
    def test_invalid_host_traces_are_filtered(self):
        valid = [(4, 1, 100), (7, 2, 0), (8, 3, 20), (10, 4, 1), (8, 5, 13),
                 (10, 6, 1), (6, 7, 33), (11, 7, 4)]

        def batches(events):
            return host_batches([dict(frame=1, stage=k, value=v, time_ns=t) for k, t, v in events])

        self.assertEqual(batches(valid)[1]["count"], 2)
        self.assertEqual(batches(valid)[1]["ready"], 1)
        for missing in range(len(valid)):
            self.assertEqual(batches(valid[:missing]+valid[missing+1:]), {})
        self.assertEqual(batches(valid+[(12, 7, 1)]), {})
        self.assertEqual(batches(valid+[(4, 3, 5)]), {})
        self.assertEqual(batches(valid[:-2]+[(6, 7, 30), (11, 7, 4)]), {})

    def test_control_eligibility_checks_both_frames(self):
        for k in [9,10]:
            for key, value in [("count", 1), ("encoded", 89), ("fallback", 1)]:
                b = {i: batch() for i in [1, 2, 9, 10]}
                self.assertEqual(control_distance(2, 10, b), 0)
                b[k][key] = value
                self.assertIsNone(control_distance(2, 10, b))
        self.assertIsNotNone(control_distance(2, 10, {k: batch() for k in [1,2,9,10]}))

    def test_select_by_complete_reject_missing_or_reordered(self):
        packets = {i: received(t) for i, t in [(1, 2), (2, 18), (3, 168), (4, 170)]}
        self.assertEqual(select_pair(1, 4, packets), 3)
        packets[3]["done"] = 171
        self.assertIsNone(select_pair(1, 4, packets))
        del packets[3]
        self.assertIsNone(select_pair(1, 4, packets))
        self.assertIsNone(select_pair(1, None, packets))

    def test_same_pair_attribution_control_and_censoring(self):
        # One event and one eligible quiet control, separated by 16 ms intervals.
        times = [2*S, 2*S + 100*MS] + [2*S+(100+i*16)*MS for i in range(1, 76)]
        shown = dict(enumerate(times, 1))
        packets = {i: received(t) for i, t in shown.items()}
        batches = {i: batch(i*16*MS) for i in shown}
        clients = {1: {5: S}, 2: {5: S+107*MS}}

        def run(spans=()):
            rows = measures(times, shown, spans, 0, 16, packets, batches, clients)
            self.assertEqual(len(rows), 1)
            return rows[0]

        r = run()
        self.assertEqual(r["delivery_screen"], 1)
        self.assertEqual(r["arrival_stretch_ms"], 84)
        self.assertEqual(r["post_complete_ms"], 7)
        self.assertIsNone(r["control_output_ms"])
        self.assertGreaterEqual(r["control_start_s"], 3.1)
        self.assertEqual(run([(2*S+MS, 2*S+20*MS)])["status"], "unobserved")
        batches[2] = batch(116*MS)
        self.assertEqual(run()["delivery_screen"], 0)
        batches[2]["encoded"] = 200
        self.assertEqual(run()["status"], "no_control")
        del batches[1]
        self.assertEqual(run()["status"], "missing_host")
        del packets[2]
        self.assertEqual(run()["status"], "missing_or_reordered")
