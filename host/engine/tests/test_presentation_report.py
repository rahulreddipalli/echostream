from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from presentation_report import observed_repeats, phone_report_payload, read_latency, summarize, surface_layers
from benchmark_timeline import load_host_trace


class PresentationReportTest(unittest.TestCase):
    def test_host_trace_matches_clock_session_and_allows_early_probe(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / "host-benchmark-2.csv"
            path.write_text(
                "# echostream_host_trace_v1,clock=host_steady_ns,session=2\n"
                "time_ns,frame,stage,value\n2000000000,1,4,100\n"
                "12000000000,2,4,110\n", encoding="utf-8",
            )
            probes = [{"session": "2", "host_send_ns": "1000000000"},
                      {"session": "2", "host_send_ns": "11000000000"}]
            metadata, rows, _ = load_host_trace(Path(directory), probes)
            self.assertEqual(metadata["clock"], "host_steady_ns")
            self.assertEqual(len(rows), 2)
            probes[1]["session"] = "3"
            self.assertEqual(load_host_trace(Path(directory), probes), ({}, [], []))

    def test_phone_report_requires_matched_surface_view_timing(self):
        report = {
            "renderer": "surface_view",
            "observed_presented_fps": 119.0,
            "first_packet_to_present": {"p95_ms": 22.75, "count": 120},
            "received_frames_never_shown_pct": [2.0, 3.0],
        }
        self.assertEqual(phone_report_payload("42", report), {
            "schema": 1,
            "runId": "42",
            "firstPacketToPresentP95": 22.75,
            "samples": 120,
            "receivedNeverShownPct": [2.0, 3.0],
        })
        with self.assertRaises(ValueError):
            phone_report_payload("42", {**report, "observed_presented_fps": None})
        with self.assertRaises(ValueError):
            phone_report_payload("../42", report)

    def test_selects_the_direct_video_layer(self):
        dump = """
RequestedLayerState{SurfaceView[com.echostream.client/.EchoActivity]#11 parentId=2}
RequestedLayerState{SurfaceView[com.echostream.client/.EchoActivity](BLAST)#12 parentId=11}
RequestedLayerState{abc com.echostream.client/.EchoActivity#13 parentId=2}
"""
        self.assertEqual(surface_layers(dump, "surface_view"),
                         ["SurfaceView[com.echostream.client/.EchoActivity](BLAST)#12"])
        self.assertEqual(surface_layers(dump, "flutter_texture"),
                         ["SurfaceView[com.echostream.client/.EchoActivity](BLAST)#12",
                          "abc com.echostream.client/.EchoActivity#13"])

    def test_disregards_pending_fences_and_counts_fixed_cadence_slots(self):
        period, rows = read_latency("8333333\n0 0 0\n1 9223372036854775807 10\n2 20 3\n")
        self.assertEqual((period, rows), (8_333_333, [(2, 20, 3)]))
        self.assertEqual(observed_repeats([0, period, period * 3, period * 4], period), 1)
        self.assertIsNone(observed_repeats([0, period, period * 2 + period // 2], period))

    def test_fuzzy_matches_are_not_used_for_latency_or_repeat_counts(self):
        with TemporaryDirectory() as directory:
            trace = Path(directory) / "trace.csv"
            trace.write_text(
                "# schema=1,renderer=surface_view,benchmark_start_ns=1,benchmark_end_ns=999999999,"
                "requested_fps=120,dropped=0\n"
                "time_ns,frame,stage,value\n100,1,1,0\n200,1,2,0\n300,1,6,299\n"
                "400,2,1,0\n500,2,2,0\n600,2,6,599\n",
                encoding="utf-8",
            )
            result = summarize(trace, {"renderer": "surface_view", "samples": [
                {"layer": "video", "period_ns": 8_333_333, "frames": [(299, 1000, 800), (598, 8334333, 900)]},
            ]})
        self.assertEqual(result["matched_video_frames"], 1)
        self.assertEqual(result["first_packet_to_present"]["count"], 1)
        self.assertIsNone(result["observed_presented_fps"])
        self.assertIsNone(result["estimated_repeated_refreshes"])
        self.assertIsNone(result["assembled_frames_without_observed_presentation"])
        self.assertIsNone(result["received_frames_never_shown_pct"])

    def test_never_shown_rate_excludes_window_edges_and_counts_frame_ids(self):
        with TemporaryDirectory() as directory:
            trace = Path(directory) / "trace.csv"
            trace.write_text(
                "# schema=1,renderer=surface_view,benchmark_start_ns=1,benchmark_end_ns=600000000,"
                "requested_fps=120,dropped=0\n"
                "time_ns,frame,stage,value\n"
                "90000000,1,2,0\n95000000,1,6,95000000\n"
                "250000000,2,2,0\n290000000,2,6,290000000\n"
                "275000000,3,2,0\n276000000,3,2,0\n"
                "480000000,4,2,0\n490000000,4,6,490000000\n",
                encoding="utf-8",
            )
            result = summarize(trace, {"renderer": "surface_view", "samples": [
                {"layer": "video", "period_ns": 10_000_000, "frames": [
                    (95_000_000, 100_000_000, 99_000_000),
                    (290_000_000, 300_000_000, 299_000_000),
                ]},
                {"layer": "video", "period_ns": 11_111_111, "frames": [
                    (290_000_000, 300_000_000, 299_000_000),
                    (490_000_000, 500_000_000, 499_000_000),
                ]},
            ]})
        self.assertEqual(result["assembled_frames_without_observed_presentation"], [1, 1])
        self.assertEqual(result["received_frames_never_shown_pct"], [50.0, 50.0])
        self.assertIsNone(result["estimated_repeated_refreshes"])

    def test_reports_stage_rates_over_the_same_presentation_window(self):
        with TemporaryDirectory() as directory:
            trace = Path(directory) / "trace.csv"
            trace.write_text(
                "# schema=1,renderer=surface_view,benchmark_start_ns=1,benchmark_end_ns=1000000000,"
                "requested_fps=120,dropped=0\n"
                "time_ns,frame,stage,value\n"
                "100,1,2,0\n200,1,6,199\n"
                "2000,2,2,0\n3000,2,5,0\n4000,2,6,3999\n"
                "5000,3,2,0\n6000,3,5,0\n",
                encoding="utf-8",
            )
            result = summarize(trace, {"renderer": "surface_view", "samples": [
                {"layer": "video", "period_ns": 8_333_333,
                 "frames": [(199, 1000, 900), (3999, 16_667_666, 8000)]},
            ]})
        self.assertAlmostEqual(result["observed_presented_fps"], 60, places=4)
        rates = result["observed_window_stage_fps"]
        self.assertAlmostEqual(rates["received"], 120, places=4)
        self.assertAlmostEqual(rates["decoder_output"], 120, places=4)
        self.assertAlmostEqual(rates["surface_submission"], 60, places=4)
        self.assertIsNone(rates["surface_feedback"])
        self.assertEqual(result["estimated_repeated_refreshes"], [1, 1])

    def test_shared_present_fence_uses_the_last_video_buffer(self):
        with TemporaryDirectory() as directory:
            trace = Path(directory) / "trace.csv"
            trace.write_text(
                "# schema=1,renderer=surface_view,benchmark_start_ns=1,benchmark_end_ns=999999999,"
                "requested_fps=120,dropped=0\n"
                "time_ns,frame,stage,value\n100,1,1,0\n300,1,6,299\n"
                "400,2,1,0\n600,2,6,599\n",
                encoding="utf-8",
            )
            result = summarize(trace, {"renderer": "surface_view", "samples": [
                {"layer": "video", "period_ns": 8_333_333, "frames": [(299, 1000, 800), (599, 1000, 900)]},
            ]})
        self.assertEqual(result["coalesced_buffer_records"], 1)
        self.assertEqual(result["matched_video_frames"], 1)
        self.assertAlmostEqual(result["first_packet_to_present"]["min_ms"], 0.0006)
