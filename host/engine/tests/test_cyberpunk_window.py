import json
import os
import tempfile
import unittest
from pathlib import Path

from cyberpunk_window import scene_window


class CyberpunkWindowTest(unittest.TestCase):
    def test_uses_reported_scene_duration_and_rejects_late_video_start(self):
        base = 10_000_000_000
        wall_offset = 1_700_000_000_000_000_000
        clocks = [
            {"client_start_ns": ts - 100, "host_receive_ns": ts,
             "host_send_ns": ts, "client_end_ns": ts + 100}
            for ts in (base - 1_000, base + 1_000)
        ]
        with tempfile.TemporaryDirectory() as directory:
            result = Path(directory) / "benchmark-one"
            result.mkdir()
            summary = result / "summary.json"
            summary.write_text(json.dumps({"Data": {"time": 2, "averageFps": 60,
                                                    "fpsClamp": 60, "frameGenerationType": 0,
                                                    "verticalSync": False, "renderWidth": 2560,
                                                    "gpuName": "private-device"}}))
            summary.with_name("frames.csv").touch()
            os.utime(summary, ns=(wall_offset + base, wall_offset + base))
            meta = {"benchmark_start_ns": base - 3_000_000_000, "benchmark_end_ns": base + 10_000}
            begin, end, info = scene_window(meta, clocks, Path(directory), wall_offset)
            self.assertEqual((begin, end), (base - 2_000_000_000, base))
            self.assertEqual(info["capturePrerollSeconds"], 1)
            self.assertEqual(info["gameGraphics"]["fields"], {"verticalSync": False, "renderWidth": 2560})
            self.assertNotIn("private-device", json.dumps(info))
            meta["benchmark_start_ns"] = base - 1_000_000_000
            with self.assertRaisesRegex(ValueError, "after the estimated start"):
                scene_window(meta, clocks, Path(directory), wall_offset)
