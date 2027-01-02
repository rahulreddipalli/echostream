import unittest

from delivery_replay import (CausalClock, MS, SECOND, clock_replay, deadline_replay,
                             gap_replay, paired_spacing, recovery)
from receive_report import gaps_by_stage
from trace_report import ClockSample


def exchange(host, offset=0, up=MS, down=MS):
    return ClockSample(host + offset - up, host, host, host + offset + down)


class ClockReplayTest(unittest.TestCase):
    def test_half_bound_screen_respects_stream_period_and_missing_joins(self):
        rows = [dict(session="1", **vars(exchange(i*SECOND, up=MS, down=MS)))
                for i in (1, 2)]
        sends = {1: 2*SECOND, 2: 2*SECOND+200*MS}
        kernel = {1: 2*SECOND+2*MS, 2: 2*SECOND+202*MS, 3: 4*SECOND}
        out = clock_replay(rows, sends, kernel, 10*MS)
        self.assertEqual(out['joined'], 2)
        self.assertEqual(out['kernel_frames'], 3)
        self.assertEqual(out['causal_1ms'], 1)
        self.assertEqual(out['causal_tenth_period'], 1)
        self.assertEqual(clock_replay(rows, sends, kernel, 8*MS)['causal_tenth_period'], 0)
        self.assertEqual(clock_replay(rows, sends, kernel, 12*MS)['causal_tenth_period'], 2)
        self.assertIsNone(clock_replay(rows, sends, kernel)['causal_tenth_period'])

    def test_future_exchange_does_not_narrow_past_bounds(self):
        samples = [exchange(SECOND, up=4*MS), exchange(2*SECOND, up=4*MS),
                   exchange(3*SECOND, up=0, down=0)]
        rows = [dict(session="1", **vars(s)) for s in samples]
        out = clock_replay(rows, {1: 2100*MS}, {1: 2101*MS})
        self.assertEqual(out["exchanges_seen"], 2)
        self.assertGreater(out["causal_half_bound"]["max_ms"], out["offline_half_bound"]["max_ms"])
        self.assertEqual(clock_replay(rows[:1], {1: 2100*MS}, {1: 2101*MS})["causal_half_bound"]["count"], 0)
        rows[-1]["session"] = "2"
        self.assertEqual(clock_replay(rows, {}, {})["status"], "missing_or_mixed_session")

    def test_skew_asymmetry_and_expiry(self):
        clock = CausalClock()
        for i in range(1, 17):
            host = i * SECOND
            offset = -40 * SECOND + 250_000*i
            clock.add(exchange(host, offset, up=MS, down=(1+i%4)*MS))
            if i > 1:
                a, b = clock.estimate(host, host + offset + 6*MS)
                self.assertLessEqual(a, offset)
                self.assertGreaterEqual(b, offset)
        self.assertLessEqual(clock.drift[0], 250)
        self.assertGreaterEqual(clock.drift[1], 250)
        self.assertIsNone(clock.estimate(host + 7*SECOND, host + offset + 7*SECOND))
        clock.add(exchange(host + 7*SECOND, offset))
        self.assertEqual(clock.reasons["expired"], 1)
        self.assertIsNone(clock.drift)

    def test_reject_reset_and_requalify(self):
        clock = CausalClock()
        clock.add(exchange(SECOND))
        clock.add(exchange(SECOND))
        clock.add(exchange(2*SECOND, down=300*MS))
        self.assertEqual(clock.reasons, {"duplicate": 1, "invalid_exchange": 1})
        clock.add(exchange(3*SECOND))
        clock.add(exchange(4*SECOND, 80*MS))
        self.assertEqual(clock.reasons["incompatible"], 1)
        self.assertIsNone(clock.estimate(4*SECOND, 4100*MS))
        clock.add(exchange(5*SECOND, 80*MS))
        self.assertIsNotNone(clock.estimate(5*SECOND, 5100*MS))
        clock.add(exchange(SECOND))
        self.assertEqual(clock.reasons["discontinuity"], 1)


class DeliveryReplayTest(unittest.TestCase):
    def test_largest_kernel_spacing_uses_corresponding_sender_pair(self):
        for hold in (50, 100, 170):
            send = {1: 0, 2: 20*MS, 3: 36*MS}
            kernel = {1: SECOND, 2: SECOND + 20*MS, 3: SECOND + (36+hold)*MS}
            match = paired_spacing(1, 3, send, kernel)
            self.assertEqual(match["frame"], 2)
            self.assertEqual(match["spacing_change_ms"], hold)
            del kernel[2]
            self.assertEqual(paired_spacing(1, 3, send, kernel)["status"], "missing_id")
        sent_late = {1: 0, 2: 103*MS}
        self.assertEqual(paired_spacing(1, 2, sent_late, sent_late)["spacing_change_ms"], 0)
        self.assertEqual(paired_spacing(1, 2, sent_late, {1: 5, 2: 4})["status"], "reordered")
        self.assertEqual(paired_spacing(None, 2, {}, {})["status"], "unknown_endpoints")

    def test_both_core_endpoints_and_cluster_boundary(self):
        t = [x * MS for x in (950, 1010, 2010, 2070, 62980, 63050)]
        spans = [(950*MS, 1010*MS)]
        gaps = gaps_by_stage(t, {}, {})
        self.assertEqual(gaps[0]["present_ns"], t[0])
        self.assertEqual(gaps[0]["end_present_ns"], t[1])
        result = gap_replay([gaps[i] for i in (0, 2, 4)], t, {},
                            dict(send={}, kernel={}, handoff={}), spans, 0, 65*SECOND, 16*MS, 8*MS)
        self.assertEqual([e["core"] for e in result["events"]], [False, True, False])
        self.assertTrue(result["events"][0]["unobserved"])
        self.assertEqual(len(result["clusters"]), 3)

    def test_recovery_requires_ten_matched_intervals(self):
        times = [16*MS*i for i in range(11)]
        ids = {t: i for i, t in enumerate(times)}
        host = dict(enumerate(times))
        def measure(slots=2, spans=()):
            return recovery(0, times, ids, host, 8*MS, slots, spans, SECOND)
        self.assertEqual(measure(), 160)
        self.assertIsNone(measure(slots=0))
        self.assertIsNone(measure(spans=[(10, 50)]))
        del host[2]
        self.assertIsNone(measure())

    def test_deadline_uses_decision_ready_before_release(self):
        rows = [dict(frame=7, time_ns=20, stage=k, value=v)
                for k, v in [(22, 40), (23, 32), (28, 20)]]
        result = deadline_replay(rows, {7: 50}, {7: 30}, 10, 0, 80)
        self.assertEqual(result["previous_cutoff_met"], 1)
        self.assertEqual(result["later_than_target"], 1)
        self.assertEqual(result["release_slack"]["count"], 1)
        self.assertEqual(deadline_replay(rows, {}, {}, None, 0, 80)["status"], "no_stable_grid")
        self.assertEqual(deadline_replay(rows[:-1], {}, {}, 10, 0, 80)["status"], "missing_decisions")
