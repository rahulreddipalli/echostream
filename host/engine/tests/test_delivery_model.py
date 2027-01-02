import unittest

from delivery_sweep import paired, recovery, sweep
from delivery_model import (ARMS, MS, SECOND, Frame, Path, Policy, Server,
                            metrics, sends, transmit, workload)


class BatchScheduleTest(unittest.TestCase):
    def test_group_threshold_and_debt_across_frames(self):
        # 100 packets/ms, 64 packet batches. Check threshold BEFORE next batch.
        frames = [Frame(0, ((100, 28), (16, 4))), Frame(MS, ((4, 1),)),
                  Frame(4*MS, ((1, 0),))]
        self.assertEqual(list(sends(frames, 1000)), [
            (0, 0, 0, 64, 64), (0, 0, 0, 64, 36), (0, 1, 1280000, 20, 16),
            (1, 0, 1480000, 5, 4), (2, 0, 4000000, 1, 1)])
        self.assertEqual([x[2] for x in sends(frames, 1000, ARMS[2])],
                         [0, 640000, 1280000, 1480000, 4000000])

    def test_byte_cap_and_integer_due(self):
        frames = [Frame(0, ((99, 11),)), Frame(0, ((2, 0),))]
        batches = list(sends(frames, 1400))
        self.assertEqual([x[3] for x in batches], [46, 46, 18, 2])
        self.assertEqual([x[2] for x in batches], [0, 0, MS*92//71, MS*110//71])

    def test_same_shards_every_policy(self):
        frames = workload(7, 120, 75, 1024, seconds=1)
        for policy in ARMS:
            schedule = list(sends(frames, 1024, policy))
            self.assertEqual(sum(x[3] for x in schedule),
                             sum(d+p for f in frames for d, p in f.blocks))
            self.assertEqual(sum(x[4] for x in schedule),
                             sum(d for f in frames for d, _ in f.blocks))
            self.assertTrue(all(x[2] >= frames[x[0]].ready for x in schedule))

    def test_input_guards(self):
        with self.assertRaises(ValueError):
            Frame(0, ((216, 44),))
        with self.assertRaises(ValueError):
            list(sends([Frame(5, ((1, 0),)), Frame(4, ((1, 0),))], 1000))
        for size, cap in [(0, 5), (70000, 5), (1200, 0)]:
            with self.assertRaises(ValueError):
                list(sends([], size, Policy("invalid", cap)))


class PathTest(unittest.TestCase):
    def test_partial_service_survives_blackout(self):
        link = Path("hold", ((0, 8), (MS//2, 0), (4*MS, 4), (6*MS, 8)), transit=MS)
        server = Server(link, 1000)
        self.assertEqual(server.offer(0), 6*MS)
        self.assertEqual(server.offer(MS), 7500000)
        self.assertEqual(server.offer(12*MS), 14*MS)
        self.assertEqual(server.peak, 2)

    def test_capacity_boundary_and_queue_reuse(self):
        server = Server(Path("one", ((0, 8), (MS, 0), (4*MS, 16)), 1), 1000)
        self.assertEqual(server.offer(0), MS)
        self.assertIsNone(server.offer(MS-1))
        self.assertEqual(server.offer(MS), 4500000)
        self.assertEqual(server.offer(4500000), 5*MS)
        with self.assertRaises(ValueError):
            server.offer(MS)

    def test_invalid_paths(self):
        for profile in [(), ((1, 10),), ((0, 10), (MS, 0)), ((0, 10), (0, 10))]:
            with self.assertRaises(ValueError):
                Path("bad", profile)

    def test_fifo_falsifier(self):
        frames = workload(31, 59.94, 30, 1280, seconds=.5)
        # Even a hold cannot make later release of the same ordered data faster.
        for link in [Path("fast", ((0, 940),)), Path("hold", (
                (0, 40), (41*MS, 0), (125*MS, 50)))]:
            a = transmit(frames, 1280, link)
            b = transmit(frames, 1280, link, ARMS[2])
            self.assertTrue(all(x <= y for x, y in zip(a.done, b.done)))
            self.assertEqual(a.data, b.data)
            self.assertEqual(a.packets, b.packets)

    def test_tail_drop_and_parity(self):
        frame = [Frame(0, ((3, 1),))]
        for depth, missing in [(1, 1), (2, 1), (3, 0), (4, 0)]:
            result = transmit(frame, 1000, Path("small", ((0, 8),), depth))
            self.assertEqual(result.drops, 4-depth)
            self.assertEqual(metrics(frame, result, 4*MS)["missing"], missing)
        self.assertEqual(result.done, (3*MS,))
        self.assertEqual(result.first, (MS,))

    def test_loss_after_service_and_reorder(self):
        frame = [Frame(0, ((3, 1), (1, 1)))]
        link = Path("plain", ((0, 8),))
        result = transmit(frame, 1000, link, faults={0: 6*MS, 3: None})
        self.assertEqual((result.first, result.done), ((2*MS,), (7*MS,)))
        self.assertEqual((result.losses, result.reordered), (1, 4))
        broken = transmit(frame, 1000, link, faults={1: None})
        self.assertEqual(broken.done, (None,))
        report = metrics(frame, broken, 100*MS)
        self.assertEqual((report["gaps50"], report["on_time_pct"]), (1, 0))
        self.assertIsNone(report["p50_ms"])

    def test_ideal_repair_needs_enough_per_block(self):
        frame = [Frame(0, ((2, 1), (2, 1)))]
        link = Path("plain", ((0, 8),))
        # Two lost packets, same remaining total. Only one loss in each is viable.
        split = transmit(frame, 1000, link, faults={0: None, 3: None})
        same = transmit(frame, 1000, link, faults={0: None, 1: None})
        self.assertEqual(split.done, (None,))
        self.assertEqual(split.ideal, (6*MS,))
        self.assertEqual(same.ideal, (None,))
        delayed = transmit(frame, 1000, link, faults={0: 7*MS})
        self.assertEqual(delayed.done, (8*MS,))
        self.assertEqual(delayed.ideal, (5*MS,))

    def test_recovery_and_paired_latencies(self):
        frames = [Frame(i*MS, ((1, 0),)) for i in range(8)]
        done = [None, MS, 4*MS, None, 5*MS, 6*MS, 7*MS, 8*MS]
        self.assertEqual(recovery(frames, done, MS, MS), 4)
        self.assertIsNone(recovery(frames, done, MS, 5*MS))
        self.assertEqual(paired([None, 1, MS, 2], [MS, 1, 3*MS, None]),
                         dict(common=2, common_median_ms=1, common_p95_ms=2))
        with self.assertRaises(ValueError):
            paired([None], [])

    def test_crossed_experiment_is_reproducible(self):
        rows = list(sweep(7, 30, 3, 1200))
        self.assertEqual(len(rows), 8*4*2)
        self.assertEqual(rows, list(sweep(7, 30, 3, 1200)))
        for data, ideal in zip(rows[::2], rows[1::2]):
            self.assertLessEqual(ideal['missing'], data['missing'])
            self.assertGreaterEqual(ideal['on_time_pct'], data['on_time_pct'])
            if data['policy'] == 'grouped':
                self.assertEqual(data['delta_on_time_pct'], 0)
                self.assertEqual(data['common'], data['frames']-data['missing'])

    def test_skipped_host_supply_is_preserved(self):
        normal = workload(7, 60, 25, 1200, 2)
        skipped = workload(7, 60, 25, 1200, 2, (SECOND, 100*MS))
        self.assertEqual(skipped, normal[:60] + normal[66:])
        result = transmit(skipped, 1200, Path("fast", ((0, 940),)))
        report = metrics(skipped, result, round(SECOND/60))
        self.assertEqual(report["missing"], 0)
        self.assertEqual(report["gaps50"], 1)
        self.assertEqual(report["on_time_pct"], 100)


if __name__ == "__main__":
    unittest.main()
