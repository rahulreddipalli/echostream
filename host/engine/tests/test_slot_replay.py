import unittest

from slot_replay import circular, guarded_spacing, slot_screen

P = 10_000_000


def scene(gaps=(3, 1), early=True, shift_ns=0):
    meta = dict(requested_fps="50", benchmark_start_ns=P, benchmark_end_ns=30*P,
                renderer="surface_view", adaptive_lead_policy="floor", adaptive_lead_hundredths="110")
    targets = {1: (10-gaps[0])*P, 2: 10*P, 3: (10+gaps[1])*P}
    rows = []
    for f, t in targets.items():
        earliest = t-P if early and f == 2 else t
        ready = earliest-11*P//10-P//3 if not (f == 2 and shift_ns) else t-21*P//10+shift_ns
        for stage, value in [(5, 1), (22, t), (23, t-P), (25, earliest), (28, ready), (6, t-P//2)]:
            stamp = ready + {5: -10, 6: 1500}.get(stage, 50)
            rows.append(dict(time_ns=stamp, frame=f, stage=stage, value=value))
    display = dict(display_refresh_periods_ns=[P], presentation_layer_count=1,
                   presentations=list(targets.values()), matchedPresentations=targets,
                   unobservedSpans=[])
    return meta, rows, display


class SlotReplayTest(unittest.TestCase):
    def test_circular_wrap_and_uninformative_phase(self):
        phase, strength = circular([P-1, 1], P)
        self.assertAlmostEqual(phase, 0)
        self.assertAlmostEqual(strength, 1)
        self.assertIsNone(circular([0, P//2], P)[0])
        self.assertEqual(circular([], P), (None, None))

    def test_fractional_and_integer_guard(self):
        self.assertTrue(guarded_spacing(2, 1, 4/3))
        self.assertTrue(guarded_spacing(3, 1, 1.999))
        self.assertFalse(guarded_spacing(2, 2, 2))
        self.assertFalse(guarded_spacing(1, 1, 1))
        self.assertFalse(guarded_spacing(3, 1, .75))

    def test_reservation_vs_cadence_and_ready(self):
        for gaps, key in [((3, 1), "eligible"), ((2, 2), "cadence_cost"), ((1, 2), "reserved")]:
            stats = slot_screen(*scene(gaps))
            self.assertEqual(stats[key], 1)
            self.assertEqual(stats["prior_ready"], 1)
            self.assertEqual(stats["neighbours_unknown"], 2)

    def test_cutoff_is_not_earliest_safe_slot(self):
        stats = slot_screen(*scene(early=False, shift_ns=600000))
        self.assertEqual(stats["prior_ready"], 1)
        self.assertEqual(stats["prior_allowed"], 0)
        self.assertEqual(stats["eligible"], 0)
        self.assertEqual(stats["shift500us"], 0)
        self.assertEqual(stats["shift1ms"], 1)

    def test_fractional_swap_is_not_strict_improvement(self):
        meta, rows, display = scene((2, 1))
        meta["requested_fps"] = "75"  # 100 Hz / 75 FPS
        result = slot_screen(meta, rows, display)
        self.assertEqual((result["eligible"], result["strict"]), (1, 0))
        self.assertEqual(slot_screen(*scene())["strict"], 1)

    def test_unstable_or_ambiguous_traces_abstain(self):
        meta, rows, display = scene()
        display["display_refresh_periods_ns"].append(P//2)
        self.assertEqual(slot_screen(meta, rows, display)["status"], "unstable_grid")
        display["display_refresh_periods_ns"].pop()
        rows.append(dict(rows[7]))
        result = slot_screen(meta, rows, display)
        self.assertEqual(result["ambiguous"], 1)
        self.assertEqual(result["eligible"], 0)

    def test_unseen_overlap_and_late_slot(self):
        meta, rows, display = scene()
        display["unobservedSpans"] = [(9*P, 10*P)]
        self.assertEqual(slot_screen(meta, rows, display)["eligible"], 0)
        display["unobservedSpans"] = []
        display["matchedPresentations"][1] = display["presentations"][0] = 9*P
        result = slot_screen(meta, rows, display)
        self.assertEqual((result["previous_shown_late"], result["late"]), (1, 1))

    def test_fallback_and_budget_discard_are_separate(self):
        meta, rows, display = scene()
        rows = [r for r in rows if r["frame"] != 1 or r["stage"] != 6]
        rows += [dict(frame=1, stage=7, value=2, time_ns=6*P),
                 dict(frame=2, stage=27, value=1, time_ns=8*P)]
        result = slot_screen(meta, rows, display)
        self.assertEqual((result["budget_discard"], result["fallback"], result["scored"]), (1, 1, 1))

    def test_unknown_policy_or_earliest_not_inferred(self):
        meta, rows, display = scene()
        for lead in ("?", "-1", "121", "0"):
            meta["adaptive_lead_hundredths"] = lead
            self.assertEqual(slot_screen(meta, rows, display)["unknown_lead"], 1)
        meta["adaptive_lead_policy"] = "legacy"
        stats = slot_screen(meta, rows, display)
        self.assertEqual((stats["unknown_lead"], stats["eligible"]), (1, 0))
        meta["adaptive_lead_policy"] = "device"
        rows.append(dict(frame=2, stage=26, value=P, time_ns=7*P))
        self.assertEqual(slot_screen(meta, rows, display)["lead_mismatch"], 1)
