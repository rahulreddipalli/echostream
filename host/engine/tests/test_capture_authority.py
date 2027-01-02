import unittest
from capture_authority import NS, WGC, legacy_ns, qpc_ns, wgc_age_ns, variation_step, screen


def frame(seq, pickup, source=None, mode=1, replaced=0):
    return {"18": (pickup if source is None else source, seq),
            "19": (pickup - 1, replaced), "20": (pickup, mode),
            "1": (pickup + 1, 0), "4": (pickup + 6, 0)}


class CaptureAuthorityTest(unittest.TestCase):
    def test_counter_scale_and_signed_offsets(self):
        for frequency in (1_000_000, 3_579_545, WGC, 24_000_000, 1_000_000_000):
            with self.subTest(frequency=frequency):
                for seconds in (1, 86400, 2000000):
                    now = seconds * frequency
                    self.assertEqual(qpc_ns(now, frequency), seconds * NS)
                    self.assertEqual(qpc_ns(-now, frequency), -seconds * NS)
                    for offset in (-100_000, 0, 100_000):
                        self.assertEqual(wgc_age_ns(now, seconds * WGC - offset, frequency), offset * 100)
        self.assertEqual(legacy_ns(100_000, WGC), 1000)
        self.assertEqual(qpc_ns(100_000, WGC), 10_000_000)
        with self.assertRaises(ValueError):
            qpc_ns(1, 0)

    def test_guard_boundary_and_bypass_reanchor(self):
        self.assertEqual(variation_step(1000, 974, 100, False), (False, 1000))
        self.assertEqual(variation_step(1000, 974, 100, True), (True, 1074))
        self.assertEqual(variation_step(1000, 975, 100, False), (True, 1100))
        self.assertEqual(variation_step(1000, 1025, 100, False), (True, 1125))
        self.assertEqual(variation_step(1000, 1024, 100, False), (True, 1100))

    def test_timestamp_authority_and_bypass_are_independent(self):
        samples = {1: frame(1, 100), 2: frame(2, 169, source=200)}
        data = screen(samples, 100)
        self.assertEqual(data["pickup_guard_rejects"], 1)
        self.assertEqual(data["pickup_bypass_rejects"], 0)
        self.assertEqual(data["source_guard_rejects"], 0)
        self.assertEqual(data["source_vs_pickup_guard"], 1)
        samples[2] = frame(2, 169, mode=0)
        self.assertEqual(screen(samples, 100)["pickup_bypass_rejects"], 1)

    def test_reset_unknown_picks_but_keep_replacement_sequences(self):
        data = screen({1: frame(1, 100), 2: frame(3, 160), 3: frame(5, 220, replaced=1),
                       4: {}, 5: frame(7, 275)}, 100)
        self.assertEqual(data["discontinuities"], 1)
        self.assertEqual(data["incomplete"], 1)
        self.assertEqual(data["replaced"], 1)
        self.assertEqual(data["pickup_guard_rejects"], 1)
        with self.assertRaises(ValueError):
            screen({1: {}}, 100)
