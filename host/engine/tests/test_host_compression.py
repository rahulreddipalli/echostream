import unittest

from host_compression import match, measure, residual


def batch(t, count=10):
    return dict(ready=t, start=t+1, end=t+3, packets=count, encoded=count*50,
                count=1, fallback=0, requests=[(t+2, count)])


class HostCompressionTest(unittest.TestCase):
    def test_boundaries_and_rx_inversion(self):
        frames = {i:batch(t) for i,t in enumerate([0, 151, 225, 300, 400])}
        rx = {1:dict(first=1000, last=1020, done=1021),
              2:dict(first=999, last=1095, done=1095)}
        row = measure(frames, rx, 100)
        self.assertEqual((row["short"], row["normal"], row["prior_long"]), (1, 1, 1))
        self.assertEqual((row["rx_first_short"], row["rx_first_inverted"],
                          row["rx_last_short"], row["rx_done_short"]), (0, 1, 0, 1))
        self.assertEqual(row["matched"], 1)
        self.assertEqual(measure(frames, {}, 100, 100)["rx_pairs"], 0)

    def test_missing_or_overlapping_pairs_do_not_carry_work(self):
        frames = {1:batch(0), 2:batch(60), 4:batch(64), 5:batch(65)}
        q = residual(frames, 10)
        self.assertEqual(q, {1:0, 2:40, 4:0, 5:0})
        row = measure(frames, {}, 100)
        self.assertEqual((row["valid_pairs"], row["excluded_pairs"]), (1,3))
        self.assertIsNone(row["x12_mean_ms"])

    def test_actual_requests_and_no_reused_controls(self):
        frames = {i:batch(100*i) for i in range(8)}
        frames[0].update(requests=[(2, 3), (50, 7)], end=51, count=2)
        self.assertEqual(residual(frames, 10)[1], 18)
        self.assertEqual(match(frames, {2,3}, {4,5,6}), [(2,5)])
        frames[5].update(packets=12)
        self.assertEqual(match(frames, {2,3}, {4,5,6}), [])
        frames[5].update(packets=11)
        self.assertEqual(match(frames, {2,3}, {4,5,6}), [(2,5)])

    def test_empty_windows_fail(self):
        for period, trim in ((0,0), (100,-1), (100,1)):
            with self.assertRaises(ValueError):
                measure({1:batch(0),2:batch(100)}, {}, period, trim)
        with self.assertRaises(ValueError):
            residual({}, 0)
