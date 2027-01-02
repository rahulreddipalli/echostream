import unittest

from uncapped_matrix import NS, SETTINGS, cadence, validate


class UncappedMatrixTest(unittest.TestCase):
    def test_both_core_endpoints_and_inclusive_thresholds(self):
        sample = [(t, None) for t in (NS-60_000_000, NS, NS+50_000_000, NS+150_000_000, 63*NS)]
        row = cadence(sample, 60, 8_333_333)
        self.assertEqual((row["core_gaps50"], row["core_freezes"]), (2, 1))
        self.assertEqual(row["core_jitter"], 25)

    def test_fixed_stream_cadence(self):
        sample = [(NS+i*8_333_333, i) for i in range(4)]
        self.assertEqual(cadence(sample, 120, 8_333_333)["core_cadence"], 100)
        self.assertEqual(cadence(sample, 60, 8_333_333)["core_cadence"], 0)
        with self.assertRaises(ValueError):
            cadence(sample[::-1], 60, 8_333_333)

    def test_matched_control(self):
        meta = dict(SETTINGS, configured_rate_token="120", video_ingress_transport="Ethernet",
                    launch_transport="Ethernet", benchmark_cleanup="already_idle")
        row = dict(issues="", workload="cyberpunk", game_cap_state="disabled_reported",
                   game_vsync=False, game_profile_state="reported", stream_fps=120, host_hz=120,
                   phone_hz=120, wgc_config_fps=120, wgc_pool=2, wgc_interval_state="reported",
                   wgc_requested_100ns=41666, wgc_reported_100ns=41666)
        validate(meta, row, "wired", 120)
        for k, v in (("video_ingress_transport", "Wi-Fi"), ("video_ingress_status", "mixed"),
                     ("benchmark_cleanup", "unavailable"), ("capture_policy", "source")):
            with self.assertRaises(ValueError):
                validate(meta | {k: v}, row, "wired", 120)
        for k, v in (("game_cap_state", "positive"), ("wgc_reported_100ns", None),
                     ("game_vsync", True), ("phone_hz", 60), ("issues", "host mismatch")):
            with self.assertRaises(ValueError):
                validate(meta, row | {k: v}, "wired", 120)
