from pathlib import Path
import tempfile
import unittest

from benchmark_compare import PROFILE, compare, observed_host
from presentation_report import archive_host


class ComparisonTests(unittest.TestCase):
    def test_rotated_sessions_and_monitor_selection(self):
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            trial, host = root / "trial", root / "host"
            trial.mkdir()
            host.mkdir()
            (trial / "phone-clock.csv").write_text("# test,clock=ns\nsession\n9\n")
            old = b"Benchmark WGC output=old hz=120 same_monitor=true\n"
            (root / "engine.log").write_bytes(old + b"other log\nBenchmark WGC output=new hz=90 same_monitor=true\n")
            stream = host / "host-benchmark-1.csv"
            stream.write_text("# test,session=1\ntime_ns\n1\n")
            archive_host(trial, host, len(old))
            self.assertFalse((trial / stream.name).exists())
            stream.write_text("# test,session=9,source_session=8\ntime_ns\n1\n")
            source = host / "host-benchmark-0-source.csv"
            source.write_text("# test,session=8\ntime_ns\n1\n")
            archive_host(trial, host, len(old))
            self.assertTrue((trial / source.name).exists())
            self.assertEqual(observed_host(trial), 90)
            self.assertNotIn("other log", (trial / "wgc.txt").read_text())
            (trial / "wgc.txt").write_text("Benchmark WGC output=test hz=90 same_monitor=false")
            self.assertIsNone(observed_host(trial))

    def test_direct_lead_and_floor_are_separate_profiles(self):
        base = dict.fromkeys(PROFILE, "same")
        base.update(cohort="baseline", issues="", lead="5", lead_policy="floor", latency=30)
        current = dict(base, cohort="current", lead_policy="direct", latency=20)
        result, = [r for r in compare([base, current]) if r["cohort"] == "current"]
        self.assertIsNone(result["delta"])

    def test_same_profile_only_and_missing_baseline(self):
        base = dict.fromkeys(PROFILE, "same")
        base.update(cohort="baseline", issues="", latency=30, age=None)
        current = dict(base, cohort="current", age=5, latency=40)
        rows = list(compare([base, current, dict(current, latency=36),
                             dict(current, phone_hz=120, latency=22),
                             dict(current, latency=100, issues="bad display")]))
        actual = [r for r in rows if r["cohort"] == "current" and r["metric"] == "latency"]
        self.assertEqual([(r["n"], r["delta"]) for r in actual], [(2, 8), (1, None)])
        self.assertTrue(all(r["delta"] is None for r in rows if r["metric"] == "age"))
