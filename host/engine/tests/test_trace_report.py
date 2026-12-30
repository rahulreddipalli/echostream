import unittest

from trace_report import ClockMapping, ClockSample, cross_metric, frame_events, stats


SECOND = 1_000_000_000
MS = 1_000_000


def exchange(host_time, offset, outbound=2 * MS, inbound=8 * MS):
    return ClockSample(host_time + offset - outbound, host_time, host_time + MS,
                       host_time + MS + offset + inbound)


class TraceReportTest(unittest.TestCase):
    def test_asymmetry_keeps_causal_bounds(self):
        base = 6_000_000_000_000_000_000
        offset = 20 * SECOND
        samples = [exchange(base + i * SECOND, offset) for i in range(3)]
        mapping = ClockMapping(samples)
        low, high = mapping.bounds_at(base + SECOND)
        self.assertLess(low, offset)
        self.assertGreater(high, offset)
        self.assertEqual(samples[1].bounds(), (offset - 2 * MS, offset + 8 * MS))

    def test_slow_outlier_cannot_widen_bounds(self):
        samples = [exchange(i * SECOND, SECOND) for i in range(3)]
        target = SECOND
        expected = ClockMapping(samples).bounds_at(target)
        samples.append(exchange(target, SECOND, 100 * MS, 120 * MS))
        self.assertEqual(ClockMapping(samples).bounds_at(target), expected)

    def test_drift_and_discontinuity(self):
        samples = [exchange(i * SECOND, SECOND + i * 80_000) for i in range(15)]
        mapping = ClockMapping(samples)
        bounds = mapping.drift_ppm()
        self.assertLess(bounds["lower"], 80)
        self.assertGreater(bounds["upper"], 80)
        self.assertIsNone(mapping.bounds_at(30 * SECOND))
        samples.append(exchange(14 * SECOND, 3 * SECOND))
        self.assertIsNone(ClockMapping(samples).bounds_at(14 * SECOND))

    def test_frame_ids_reordering_wrap_missing_and_duplicates(self):
        frames, duplicates = frame_events([
            {"frame": "0", "stage": "8", "time_ns": "700"},
            {"frame": "4294967295", "stage": "1", "time_ns": "400"},
            {"frame": "0", "stage": "8", "time_ns": "500"},
        ])
        self.assertEqual(duplicates, 1)
        self.assertEqual(frames, {0: {8: 500}, 4294967295: {1: 400}})
        metric = cross_metric({0: {7: 420}, 1: {7: 440}}, frames, ClockMapping([]), 7, 8)
        self.assertEqual(metric["missing_clock_mapping"], 1)

    def test_percentile_sample_thresholds(self):
        self.assertIsNone(stats(list(range(99)))["p99_ms"])
        self.assertAlmostEqual(stats(list(range(100)))["p99_ms"], 98 / MS)
        self.assertIsNone(stats(list(range(999)))["p99.9_ms"])
        self.assertAlmostEqual(stats(list(range(1000)))["p99.9_ms"], 998 / MS)


if __name__ == "__main__":
    unittest.main()
