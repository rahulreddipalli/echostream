import unittest

from capture_delivery import MS, SIZE, WARM, demand, links, measure, picture, transmit, Link
from capture_delivery_score import compare, paired


class CaptureDeliveryTests(unittest.TestCase):
    def test_sizes_and_service(self):
        a = demand(251, 120000, 90)
        self.assertEqual(a, demand(251, 120000, 90))
        self.assertNotEqual(a, demand(673, 120000, 90))
        for n in (1, 212, 213, 424, 848):
            frame = picture(0, n)
            self.assertEqual(n, sum(d for d, _ in frame.blocks))
            self.assertTrue(all(k >= 2 and d+k <= 255 for d, k in frame.blocks))
        for n in (0, 849):
            with self.assertRaises(ValueError):
                picture(0, n)
        controls = links(10*MS, 55)
        self.assertEqual(len(controls), 4)
        self.assertIn((910*MS, 0), controls[-1].service)

    def test_exposure_and_loss(self):
        p = 10*MS
        times = [i*p for i in range(WARM-1, WARM+3)]
        frames = [picture(t, n) for t, n in zip(times, [1, 1, 12, 1])]
        def trial(path):
            return measure(times, frames, transmit(frames, SIZE, path), p)
        base = trial(links(p, 55)[0])
        self.assertEqual(base["complete"], 3)
        self.assertEqual(base["payload"], base["goodput"])
        self.assertLess(base["payload"], base["wire"])
        self.assertEqual(base["gap99"], 1 + 11*SIZE*8/p)
        lost = trial(Link("bounded", ((0, 1000),), 4))
        self.assertEqual(lost["complete"], 2)
        self.assertEqual(lost["ideal_missing"], 1)
        self.assertEqual(lost["gap99"], 2)
        self.assertLess(lost["goodput"], lost["payload"])
        self.assertTrue(compare(base, lost)["loss"])
        self.assertFalse(compare(base, base)["passed"])
        faster = dict(base, age50=base["age50"]-.1)
        self.assertTrue(compare(base, faster)["passed"])
        self.assertFalse(compare(base, dict(faster, short=.51))["passed"])

    def test_missing_blocks(self):
        with self.assertRaisesRegex(ValueError, "unbalanced"):
            list(paired([]))
