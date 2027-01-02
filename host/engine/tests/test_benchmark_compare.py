from pathlib import Path
import tempfile
import unittest

from benchmark_compare import PROFILE, REQUEST_FIELDS, compare, session_evidence, observed_host, capture_interval
from presentation_report import archive_host


class ComparisonTests(unittest.TestCase):
    def test_window_capture_evidence(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/"wgc.txt"
            issues,warnings = [],[]
            prefix = "[clock] Info: Benchmark WGC interval_v=1 fps=60 pool=2 state="
            self.assertIsNone(capture_interval(path.parent,issues,warnings)["wgc_pool"])
            line = prefix+"reported requested_100ns=83333 reported_100ns=83334"
            path.write_text(line)
            result = capture_interval(path.parent,issues,warnings)
            self.assertEqual(result["wgc_pool"],2)
            self.assertEqual(result["wgc_reported_100ns"],83334)
            self.assertTrue(warnings)
            for name in ("query_failed","unavailable","read_failed","set_failed"):
                request = -1 if name in ("query_failed","unavailable") else 83333
                path.write_text(prefix+name+f" requested_100ns={request} reported_100ns=-1")
                result = capture_interval(path.parent,issues,warnings)
                self.assertEqual(result["wgc_interval_state"],name)
                self.assertIsNone(result["wgc_reported_100ns"])
            self.assertFalse(issues)
            for bad in (line+"\n"+line, line.replace("83334","-1"),line+" fps=90",
                        line.replace("interval_v=1","interval_v=2"),line+"\nBenchmark WGC output=A\nBenchmark WGC output=B"):
                path.write_text(bad)
                issues.clear()
                capture_interval(path.parent,issues,warnings)
                self.assertTrue(issues)

    def test_unknown_interval_cannot_match_reported(self):
        base = dict.fromkeys(PROFILE,"same")
        base.update(cohort="baseline",issues="",wgc_reported_100ns=None,latency=20)
        current = dict(base,cohort="current",wgc_reported_100ns=83333,latency=18)
        updated, = [r for r in compare([base,current]) if r["cohort"]=="current"]
        self.assertIsNone(updated["delta"])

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

    def test_session_options_and_route_must_match(self):
        base = dict.fromkeys(PROFILE, "same")
        base.update(cohort="baseline", issues="", latency=30)
        for field in ("capture_policy", "settings_mode", "transport", "transport_source", *REQUEST_FIELDS):
            with self.subTest(field=field):
                current = dict(base, cohort="current", latency=27, **{field: "changed"})
                result = next(r for r in compare([base, current]) if r["cohort"] == "current")
                self.assertIsNone(result["delta"])

    def test_display_transitions_stay_in_results_and_missing_history_is_unknown(self):
        issues, warnings = [], []
        old = session_evidence({}, issues, warnings)
        self.assertIsNone(old["display_or_rate_changes"])
        self.assertFalse(issues or warnings)
        evidence = session_evidence(dict(display_or_rate_changes="2", surface_rate_hint="failed",
                                         phone_rate_fallback="true"), issues, warnings)
        self.assertEqual(evidence["display_or_rate_changes"], 2)
        self.assertNotIn("display_or_rate_changes", PROFILE)
        self.assertEqual(len(warnings), 3)
        self.assertFalse(issues)
        session_evidence(dict(native_renderer="surface_view", renderer="flutter_texture"), issues, warnings)
        self.assertEqual(issues, ["native renderer mismatch"])

    def test_cleanup_failures_retained_alongside_measurements(self):
        for outcome in ("closed", "already_idle", "unconfirmed", "different_app"):
            issues, warnings = [], []
            evidence = session_evidence({"benchmark_cleanup": outcome}, issues, warnings)
            self.assertFalse(issues)
            self.assertEqual(evidence["benchmark_cleanup"], outcome)
            self.assertEqual(bool(warnings), outcome in ("unconfirmed", "different_app"))

    def test_disagreement_is_not_proof_of_a_route_switch(self):
        issues, warnings = [], []
        evidence = session_evidence(dict(network_hint="VPN", network_hint_changes="2",
                                         launch_transport="Ethernet", launch_hint_conflict_seen="true",
                                         metered_bitrate_selected="true"), issues, warnings)
        self.assertFalse(issues)
        self.assertEqual(len(warnings), 3)
        self.assertEqual(evidence["network_hint_changes"], 2)
        self.assertIsNone(evidence["launch_hint_conflict"])
        self.assertNotIn("network_hint_changes", PROFILE)
        self.assertNotIn("udp_transport", evidence)

    def test_single_ingress_requires_all_reads_and_bytes(self):
        sample = dict(video_ingress_status="single", video_ingress_transport="Ethernet",
                      video_socket_reads="5000000", video_ingress_reads="5000000",
                      video_socket_bytes="6960000000", video_ingress_bytes="6960000000",
                      video_ingress_changes="0", video_ingress_truncated="0", launch_transport="Wi-Fi")
        issues, warnings = [], []
        evidence = session_evidence(sample, issues, warnings)
        self.assertFalse(issues)
        self.assertEqual(warnings, ["video and launch interfaces differed"])
        self.assertEqual(evidence["video_ingress_bytes"], 6960000000)
        for key, value in (("video_ingress_changes", "2"), ("video_ingress_truncated", "1"),
                           ("video_ingress_reads", "4999999"), ("video_ingress_bytes", "6959999999"),
                           ("video_ingress_transport", "Unknown"), ("video_ingress_status", "partial")):
            issues = []
            session_evidence({**sample, key: value}, issues, [])
            self.assertTrue(issues, key)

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
