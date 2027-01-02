import unittest

from send_timing_report import MS, frame_metrics, summarize
from trace_report import frame_events


META = {"clock":"host_steady_ns","send_timing":"1","loss":"0"}


def sample():
    # First two batches are together. 92 packets at 70/ms precede a new check.
    due = 100+92*MS//70
    return [(5,10,0),(7,140,0),(8,150,46),(10,220,74),(24,100,70),(25,120,0),
            (8,240,46),(9,245,46),(10,270,34),(8,due+60,13),(10,due+80,26),
            (26,due,92),(25,300,92),(6,due+100,105),(11,due+101,18)]


def rows(f=1, events=None):
    return [dict(frame=f,stage=k,time_ns=t,value=v) for k,t,v in
            (sample() if events is None else events)]


class SendTimingTest(unittest.TestCase):
    def test_valid_group_and_fallback(self):
        out = summarize(META,rows())
        self.assertEqual(out["status"],"ok")
        m = out["totals"]
        self.assertEqual((m["checks"],m["batches"],m["fallback_batches"]), (2,3,1))
        self.assertEqual(m["planned_wait_ns"],92*MS//70-200)
        self.assertEqual((m["late_on_check_ns"],m["post_check_ns"]), (20,90))
        self.assertEqual(out["peak_post_check_ns"],60)
        self.assertEqual(m["recorded_call_ns"],134)

    def test_early_return_distinct_from_existing_debt(self):
        e = sample()
        e[4] = (24,170,70)
        e[11] = (26,170+92*MS//70,92)
        m = frame_metrics(e)
        self.assertEqual((m["sleep_requests"],m["early_request_ns"]), (2,30))
        self.assertEqual(m["late_on_check_ns"],0)

    def test_missing_duplicate_and_partial(self):
        e = sample()
        for i in range(len(e)):
            with self.subTest(i=i):
                if e[i][0] != 9:
                    with self.assertRaises(ValueError):
                        frame_metrics(e[:i]+e[i+1:])
                with self.assertRaises(ValueError):
                    frame_metrics(e[:i]+e[i:i+1]+e[i:])
        for i in range(len(e)):
            with self.assertRaises(ValueError):
                frame_metrics(e[:i])
        self.assertEqual(summarize(META, rows()+rows(2,e[:-1]))["status"],"partial")

    def test_wrong_due_offset_or_count(self):
        for i in (4,5,7,11,12,13):
            e = sample()
            k,t,v = e[i]
            e[i] = k,t,v+1
            with self.assertRaises(ValueError):
                frame_metrics(e)
        e = sample()
        e[11] = (26,e[11][1]-1,92)
        with self.assertRaises(ValueError):
            frame_metrics(e)

    def test_missing_headers_and_reordered_frames(self):
        self.assertEqual(summarize({},rows())["status"],"unavailable")
        self.assertEqual(summarize({"send_timing":"1"},rows())["status"],"invalid_header")
        self.assertEqual(summarize(META,[])["status"],"no_valid_frames")
        self.assertEqual(summarize(META,[{"stage":"8"}])["status"],"malformed_row")
        self.assertEqual(summarize(dict(META,loss="1"),rows())["status"],"partial")
        self.assertEqual(summarize(META,rows()+rows(3))["discontinuities"],1)
        self.assertEqual(summarize(META,rows(0xffffffff)+rows(0))["status"],"ok")
        self.assertEqual(summarize(META,rows(events=sample()+[(12,3000000,1)]))["rejected"],
                         {"send_error":1})

    def test_do_not_confuse_client_timing(self):
        r = rows(events=[(24,50,100),(25,40,0),(26,70,50)])
        self.assertEqual(frame_events(r,host_trace=True),({},0))
        self.assertEqual(frame_events(r)[0][1],{24:50,25:40,26:70})

    def test_saturation_and_single_batch(self):
        e = sample()[:6] + [(6,250,46), (11,260,4)]
        good = summarize(META,rows(events=e))
        self.assertEqual(good["status"],"ok")
        self.assertEqual(good["totals"]["fallback_batches"],0)
        e[3] = (10,220,0xffffffff)
        out = summarize(META,rows(events=e))
        self.assertEqual(out["status"],"partial")
        self.assertEqual(out["totals"]["saturated_calls"],1)
