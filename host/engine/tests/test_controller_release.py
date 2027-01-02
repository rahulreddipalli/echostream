import unittest

from controller_release import Press, case, grid, paced, pulse_lengths, releases, visible_fraction, wait


class ReleaseTest(unittest.TestCase):
    def test_initial_down_does_not_age_by_itself(self):
        held = [Press(0)]*4
        self.assertEqual(releases(held,500,False), [525,550,575,600])
        self.assertEqual(releases(held,500,True), [500]*4)
        self.assertEqual(releases(held,0,True), [25,26,26,26])

    def test_normal_taps_repeats_and_session_isolation(self):
        for duration in (0,5,24,25,26,500):
            for p in (Press(0,duration,forced=False),Press(0,duration,repeat=True),
                      Press(0,duration,session=9),Press(-1,duration),Press(1001,duration)):
                self.assertEqual(wait(p,1000,True), max(0,25-duration))
        with self.assertRaises(ValueError):
            wait(Press(0,-1),1000,True)

    def test_mixed_force_does_not_reorder_or_invent_ups(self):
        held = [Press(500),Press(0),Press(200,70,True),Press(499)]
        # The first sleep already aged the final press by 25 ms.
        self.assertEqual(releases(held,500,True),[525,525,525,525])
        self.assertEqual(releases([],200,True),[])
        self.assertEqual(paced([0,0,500,500]),[0,1,500,501])
        with self.assertRaises(ValueError):
            paced([40,39])

    def test_low_rate_and_compressed_counterexamples(self):
        r = case(1,25,0,30)
        self.assertEqual(r["new_wait"],1)
        self.assertEqual(r["peak_lost_fraction"],.22)
        r = case(1,100,100,120)
        self.assertEqual(r["shortest_received"],0)
        self.assertEqual(r["baseline_shortest_received"],25)
        self.assertEqual(r["peak_lost_fraction"],1.0)
        self.assertEqual(pulse_lengths([0,0],[25,26],12),[13,14])

    def test_analytic_matches_phase_sweep(self):
        for hz in (30,60,90,120,144):
            for length in (0,1,5,14,25,35,500):
                hits = sum(phase*1000 < length*hz*10000 for phase in range(10000))
                self.assertAlmostEqual(visible_fraction(length,hz), hits / 10000)

    def test_screen(self):
        rows = grid()
        self.assertEqual(len(rows),768)
        self.assertTrue(all(r["saved_ms"] >= 0 and r["shortest_local"] >= 25 for r in rows))
        self.assertTrue(all(r["saved_ms"] >= 20*r["keys"] for r in rows if r["age_ms"] >= 100))
        self.assertEqual(sum(r["keys_at_risk"] > 0 for r in rows),302)
