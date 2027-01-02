import unittest

from rate_envelope import SECOND, audit, counts_in_windows, demand, frame_model, scene_rate


class EnvelopeTest(unittest.TestCase):
    def test_scene_bounds(self):
        class Clock:
            def bounds_at(self, t):
                return None if t == 90 else (-1,1)

        frames = {t:dict(ready=t, encoded=100, packets=3) for t in (5,10,12,20,90)}
        rates = scene_rate(frames,Clock(),10,20,1392)
        self.assertEqual(rates["scene_unknown"],1)
        self.assertEqual(rates["scene_min"],80000)
        self.assertEqual(rates["scene_mbps"],160000)
        self.assertEqual(rates["scene_max"],320000)
        self.assertEqual(rates["scene_plain"],6*1408*800)

    def test_block_rounding(self):
        self.assertEqual(frame_model(1368), (1,2,0))
        self.assertEqual(frame_model(1369), (2,2,1375))
        self.assertEqual(frame_model(1376*10-8), (10,2,0))
        self.assertEqual(frame_model(1376*10-7), (11,3,1375))
        self.assertEqual(frame_model(1001,1024,0), (2,0,1007))
        self.assertEqual(frame_model(1160,1184,30,0), (1,1,0))
        with self.assertRaises(ValueError):
            frame_model(1376*213-8)
        with self.assertRaises(ValueError):
            frame_model(40,123)

    def test_edges(self):
        req=[(10,3),(11,1),(20,5),(40,1),(44,1)]
        self.assertEqual(counts_in_windows(req,10),[0,4,5])
        self.assertEqual(counts_in_windows(req,10,5),[0,5])
        with self.assertRaises(ValueError):
            counts_in_windows(req,100)

    def test_threshold_is_strict(self):
        stats=demand([(0,1000),(2*SECOND,1)],11264,1392)
        self.assertEqual(stats["plain1000_above"],0)
        self.assertEqual(stats["enc1000_above"],1)
        self.assertEqual(stats["plain1000_max"],11.264)
        self.assertEqual(stats["enc1000_max"],11.52)
        self.assertEqual(stats["n100"],20)
        self.assertEqual(stats["shift_n100"],19)

    @staticmethod
    def example(last=3, encoded=1368):
        for index, fid in enumerate((1,2,last)):
            for stage,value in ((4,encoded),(5,0),(7,0),(8,3),(10,1),(6,3),(11,2)):
                yield dict(stage=stage,value=value,frame=fid,time_ns=1+index*SECOND)

    def test_missing_and_mismatch(self):
        meta=dict(framerate=1,bitrate_kbps=38988,loss=0)
        good=audit(meta,self.example())
        self.assertEqual(good["complete"],1)
        self.assertEqual(good["matched"],3)
        self.assertEqual(good["padding"],0)
        self.assertEqual(good["minimum"],3)
        self.assertEqual(audit(meta,self.example(4))["complete"],0)
        bad=audit(meta,self.example(encoded=1369))
        self.assertEqual(bad["data_diff"],3)
        self.assertEqual(bad["complete"],0)
        self.assertEqual(audit(dict(meta,loss=2),self.example())["complete"],0)
