from pathlib import Path
from datetime import datetime, timezone
import tempfile
import unittest

from benchmark_wifi import clock_offset, correlate, scan_windows
from trace_report import frame_events
from receive_report import diagnostics, HEADER, RECEIPT, MS, gaps_by_stage, queue_depth, receipts


class ReceiveReportTests(unittest.TestCase):
    def test_wgc_stages_and_clock_direction(self):
        class Offset:
            def bounds_at(self, t):
                return (99, 101)
        rows = [dict(frame=1, stage=s, time_ns=t, value=0) for s, t in
                [(18, 10), (19, 12), (20, 19), (1, 20), (21, 17), (22, 16)]]
        host, _ = frame_events(rows, host_trace=True)
        self.assertNotIn(20, frame_events(rows)[0][1])
        info = diagnostics(host, {}, rows, [], Offset(), {1: 140}, [140], [], 10, 100, 200)
        self.assertEqual(info["source_to_present_estimate"]["mean_ms"], 30 / MS)
        self.assertEqual(info["handoff_to_present_estimate"]["mean_ms"], 20 / MS)
        self.assertEqual(info["queue_to_pickup"]["mean_ms"], 7 / MS)
        self.assertEqual(info["capture_policies"], {"legacy_or_learning": 1})
        rows[2]["value"] = 1
        info = diagnostics(host, {}, rows, [], Offset(), {1: 140}, [140], [], 10, 100, 200)
        self.assertEqual(info["capture_policies"], {"arrival": 1})
        rows[2]["value"] = 3
        info = diagnostics(host, {}, rows, [], Offset(), {1: 140}, [140], [], 10, 100, 200)
        self.assertEqual(info["capture_policies"], {"smoothing": 1})
        self.assertEqual(info["wake_error"]["mean_ms"], -1 / MS)
        self.assertIsNone(info["refresh_slots"])

    def test_fractional_slots_and_refresh_switch(self):
        for fps, periods, expected in [(90, [8333333], 100), (60, [8333333], 50),
                                        (120, [8333333], 50), (90, [8333333, 16666666], None)]:
            info = diagnostics({}, {}, [], [], None, {}, [0, 8333333, 24999999],
                               periods, 1e9 / fps, 0, 30000000)
            self.assertEqual(info["legal_percent"], expected)
            self.assertEqual(info["source_to_present_estimate"], {"count": 0})

    def read(self, data, count=1):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "trace.bin"
            path.write_bytes(HEADER.pack(b"EXR1", count, 3, RECEIPT.size) + data)
            return receipts(path, 100, 200)

    def test_packet_order_window_completion_and_fallback(self):
        records = [(99, 80, 1, 6, 100, 5, 2), (100, 90, 2, 65535, 100, 5, 2),
                   (110, 0, 2, 0, 100, 2, 1), (112, 0, 2, 0, 0, 0, 0),
                   (130, 0, 3, 2, 100, 8, 2), (140, 120, 3, 1, 100, 5, 1),
                   (200, 180, 4, 3, 100, 8, 1)]
        first, kernel, complete, summary = self.read(
            b"".join(RECEIPT.pack(*row) for row in records), len(records))
        self.assertEqual(first, {2: 100, 3: 130})
        self.assertEqual(kernel, {2: 90})
        self.assertEqual(complete, {2: 112})
        self.assertEqual(summary["packets"], 4)
        self.assertEqual(summary["omitted_full_session"], 3)
        self.assertEqual(summary["missing_kernel"], 2)
        self.assertEqual(summary["backward_sequence_steps"], 1)

    def test_stall_excludes_parity_packets_after_completion(self):
        records = [(101, 95, 2, 1, 100, 1, 1), (120, 114, 2, 2, 100, 15, 1),
                   (121, 0, 2, 0, 0, 0, 0), (199, 180, 2, 3, 100, 1, 1)]
        _, _, _, summary = self.read(b"".join(RECEIPT.pack(*row) for row in records), len(records))
        self.assertEqual(summary["max_in_frame_read_gap"]["max_ms"], 19 / MS)

    def test_truncated_export_is_not_an_empty_measurement(self):
        with self.assertRaises(ValueError):
            self.read(b"")

    def test_missing_trace_stage_cannot_be_used_for_attribution(self):
        gaps = gaps_by_stage([0, 110 * MS, 220 * MS], {2: 0, 4: 110 * MS}, {
            "send": {2: 0, 3: 16 * MS, 4: 33 * MS},
            "kernel": {2: 0, 4: 110 * MS},
            "read": {2: 0, 3: 107 * MS, 4: 109 * MS}})
        self.assertEqual(gaps[0]["send"], 17)
        self.assertNotIn("kernel", gaps[0])
        self.assertEqual(gaps[0]["read"], 107)
        self.assertNotIn("send", gaps[1])

    def test_queue_depth_ignores_unpaired_tail_and_counts_discards(self):
        frames = {1: {5: 1, 6: 3}, 2: {5: 2, 7: 5}, 3: {5: 5, 6: 6}, 4: {5: 1}}
        self.assertEqual(queue_depth(frames, 5, (6, 7)), {1: 2, 2: 1})

    def test_scan_midnight_and_uncertainty(self):
        now = datetime(2027, 1, 1, 0, 0, 5, tzinfo=timezone.utc)
        history = ("time=12-31 23:59:59.000 org=IdleState dest=ScanningState "
                   "what=WifiScanner.CMD_START_SINGLE_SCAN\n"
                   "time=01-01 00:00:02.000 org=ScanningState dest=IdleState "
                   "what=CMD_SCAN_RESULTS_AVAILABLE")
        windows = scan_windows(history, now)
        self.assertEqual(windows, [(now.timestamp()-6, now.timestamp()-3)])
        sample = {"meta": {"run_id": "1", "benchmark_start_ns": 0, "benchmark_end_ns": 10**10},
                  "incidents": [{"present_ns": x * 10**9, "gap_ms": 120} for x in (4, 5, 8)]}
        result = correlate(sample, now.timestamp()-10, .03, windows)
        self.assertEqual(result["inside"], 1)
        self.assertEqual(result["boundary_uncertain"], 1)

    def test_reject_bad_uptime_mapping(self):
        with self.assertRaises(ValueError):
            clock_offset("1.00\nmLastWakeTime=10 (10 ms ago)\n2.00")
        offset, error = clock_offset("1.00\nmLastWakeTime=10 (10 ms ago)\n1.04")
        self.assertAlmostEqual(offset, 1)
        self.assertAlmostEqual(error, .021)
