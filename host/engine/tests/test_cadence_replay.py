import tempfile
import unittest
from pathlib import Path

from cadence_replay import Frame, MS, POLICIES, Policy, schedule, score
from replay_report import HEADER, RECEIPT, discrimination, packet_frames, packet_metrics


def samples(fps, hz, count=240):
    refresh = round(1e9 / hz)
    frames = []
    for i in range(count):
        t = round(1e9 * i / fps)
        frames.append(Frame(i, t, t, 0, refresh - 100000))
    return frames, refresh


class ReplayTests(unittest.TestCase):
    def test_rate_matrix(self):
        for fps, hz in [(30, 120), (60, 60), (60, 90), (60, 120), (90, 120),
                        (90, 144), (120, 120), (120, 144), (59.94, 119.88)]:
            with self.subTest(fps=fps, hz=hz):
                frames, period = samples(fps, hz)
                result = score(frames, period, fps, Policy("auto"))
                self.assertEqual(result["legal_pct"], 100)
                self.assertEqual(result["discards"], 0)
                self.assertAlmostEqual(result["assigned_fps"], fps, delta=.6)

    def test_fractional_sequence(self):
        frames, period = samples(60, 90)
        times = [t for t, _, _ in schedule(frames, period, 60, Policy("auto"))]
        # The average ratio alone cannot distinguish alternating from clustered slots.
        self.assertTrue(all(c-a == 3*period for a, c in zip(times, times[2:])))

    def test_overloaded_display(self):
        frames, period = samples(120, 60)
        result = score(frames, period, 120, Policy("auto"))
        self.assertGreater(result["discards"], 100)
        self.assertAlmostEqual(result["assigned_fps"], 60, places=3)

    def test_isolated_miss(self):
        frames = [Frame(i, t*MS, t*MS, 0, 9*MS, 0) for i, t in enumerate([0, 22, 40])]
        for recover, expected in [(True, [10, 40, 50]), (False, [10, 40, 60])]:
            rows = list(schedule(frames, 10*MS, 50, Policy("test", recover=recover)))
            self.assertEqual([t/MS for t, _, _ in rows], expected)
            self.assertTrue(rows[1][1])

    def test_grid_is_phase_only_and_no_future_input(self):
        frames, period = samples(60, 120)
        for policy in POLICIES:
            full = list(schedule(frames, period, 60, policy))
            shifted = [Frame(f.number, f.output, f.ready, period*37, f.platform) for f in frames[:100]]
            self.assertEqual(full[:100], list(schedule(shifted, period, 60, policy)))
            for f, (target, _, _) in zip(frames, full):
                if target is not None:
                    self.assertGreaterEqual(target, f.ready + f.platform)

    def test_budget_changes_only_when_history_supports_it(self):
        # Two possible slots straddle the original budget. A stable cadence
        # can be held through an early frame only with sufficient room.
        period = 10*MS
        times = [i*20*MS + (3*MS if i % 2 else 0) for i in range(52)]
        frames = [Frame(i, t, t, 0, 9*MS, 0) for i, t in enumerate(times)]
        frames.append(Frame(52, 1030*MS, 1030*MS, 0, 9*MS, 0))
        variants = {p.name: list(schedule(frames, period, 50, p))[-1] for p in POLICIES}
        self.assertEqual(variants["stay"][0], 1050*MS)
        self.assertEqual(variants["budget_only"][0], 1060*MS)

    def test_one_to_one_c_history_expires_after_a_stall(self):
        policy = next(p for p in POLICIES if p.name == "budget_only")
        warm = [(10*i + 2*(i % 2))*MS for i in range(101)]
        for gap, expected in [(20, 1070*MS), (30, None)]:
            # Last buffer needs half a millisecond of allowance to fit.
            tail = [(1000 + gap + dt)*MS for dt in (0, 12, 20, 20.5)]
            frames = [Frame(i, int(t), int(t), 0, 9*MS, 0)
                      for i, t in enumerate(warm + tail)]
            self.assertEqual(list(schedule(frames, 10*MS, 100, policy))[-1][0], expected)

    def test_timestamp_order(self):
        frames, period = samples(60, 120)
        with self.assertRaises(ValueError):
            list(schedule(frames[::-1], period, 60, Policy("test")))


class DeliveryTests(unittest.TestCase):
    def test_completion_boundary_and_invalid_stamps(self):
        records = [(10, 8, 1, 100), (15, 12, 1, 90), (19, 0, 1, 0), (21, 20, 1, 99),
                   (25, 0, 2, 99), (27, 0, 2, 0), (30, 29, 3, 99)]
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "rx.bin"
            data = HEADER.pack(b"EXR1", len(records), 1, RECEIPT.size)
            for t, k, f, length in records:
                data += RECEIPT.pack(t*MS, k*MS, f, 1, length, 0, 0)
            path.write_bytes(data)
            frames, quality = packet_frames(path, 0, 40*MS)
            self.assertEqual(list(frames), [1])
            self.assertEqual(frames[1]["spread"], 4)
            self.assertEqual(frames[1]["tail"], 7)
            self.assertEqual(frames[1]["backlog"], 3)
            self.assertEqual(quality, dict(completed=2, omitted=1, invalid_stamps=1,
                                           incomplete=1, post_completion=1))
            path.write_bytes(data[:-1])
            with self.assertRaises(ValueError):
                packet_frames(path, 0, 40*MS)

    def test_clock_offset_cancels(self):
        frames = {1: dict(first=10*MS, last=11*MS, spread=1, backlog=0),
                  2: dict(first=20*MS, last=25*MS, spread=5, backlog=0)}
        packet_metrics(frames, [dict(time_ns=(1000+10*i)*MS, stage=7, frame=i) for i in (1, 2)])
        self.assertEqual(frames[2]["first_change"], 0)
        self.assertEqual(frames[2]["last_change"], 4)

    def test_ties(self):
        self.assertEqual(discrimination([1], [0, 1, 2]), .5)
        self.assertEqual(discrimination([1], [0]), 1)
        self.assertIsNone(discrimination([], [0]))
