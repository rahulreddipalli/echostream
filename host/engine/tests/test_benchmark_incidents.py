import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from benchmark_incidents import MS, detect_incidents
from benchmark_timeline import find_source_trace, summarize_values


class BenchmarkIncidentTest(unittest.TestCase):
    def test_attributes_gap_after_healthy_host(self):
        host = [i * 8 * MS for i in range(50)]
        arrival = [t for t in host if not 120 * MS < t < 264 * MS]
        incidents = detect_incidents(arrival, 0, 120, {"Host": host, "Network": arrival},
                                     [{"start": 0, "end": 1, "label": "Motion"}])
        self.assertEqual(len(incidents), 1)
        self.assertEqual(incidents[0]["durationMs"], 144)
        self.assertEqual(incidents[0]["cause"], "Network")
        self.assertEqual(incidents[0]["phase"], "Motion")
        self.assertEqual(incidents[0]["confidence"], "medium")

    def test_collector_holes_do_not_become_freezes(self):
        self.assertEqual(detect_incidents([0, 16 * MS, 250 * MS], 0, 60, {},
                                          unobserved=[(16 * MS, 250 * MS)]), [])

    def test_consecutive_abnormal_intervals_merge_but_cause_remains_unknown(self):
        incident, = detect_incidents([0, 75 * MS, 152 * MS, 160 * MS], 0, 120, {"Host": []})
        self.assertEqual(incident["durationMs"], 152)
        self.assertEqual(incident["cause"], "Unknown")
        self.assertIsNone(incident["evidenceMs"]["Host"])

    def test_tail_percentiles_require_enough_samples(self):
        metrics = summarize_values(range(20))
        self.assertEqual(metrics["p95"], 18)
        self.assertIsNone(metrics["p99"])
        self.assertIsNone(metrics["p9999"])
        self.assertIsNotNone(summarize_values(range(10000))["p9999"])

    def test_workload_owner_can_differ_from_stream_session(self):
        with TemporaryDirectory() as directory:
            host = Path(directory)
            (host / "host-benchmark-3-source.csv").write_text(
                "# clock=host_steady_ns,session=11\ntime_ns,frame,stage,value\n"
                "1000000000,0,14,0\n1800000000,40,13,0\n"
            )
            rows = find_source_trace(host, {"session": "12", "source_session": "11"},
                                     1100000000, 1700000000)
            self.assertEqual(len(rows), 2)
            self.assertEqual(find_source_trace(host, {"source_session": "19"},
                                               1100000000, 1700000000), [])
