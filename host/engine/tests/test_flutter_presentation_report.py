import unittest

from flutter_presentation_report import correlate


class FlutterPresentationReportTest(unittest.TestCase):
    def test_matches_only_the_buffer_sampled_before_the_containing_queue(self):
        def event(frame, stage, time, value=0):
            return {"frame": str(frame), "stage": str(stage), "time_ns": str(time), "value": str(value)}

        rows = [
            event(1, 1, 60), event(1, 6, 105, 104), event(0, 10, 150, 104),
            event(2, 1, 220), event(2, 6, 235, 234), event(0, 10, 250, 234),
            event(3, 6, 239, 238), event(0, 10, 260, 238),
        ]
        queues = [(90, 100), (175, 185), (280, 290)]
        result = correlate(rows, [(179, 200), (279, 300), (285, 301)], queues, 0, 500)
        self.assertEqual(result["observed_compositor_updates"], 3)
        self.assertEqual(result["compositor_updates_matched_to_queue"], 2)
        self.assertEqual(result["matched_presentations"], 1)
        self.assertAlmostEqual(result["first_packet_to_present"]["min_ms"], 140 / 1_000_000)
