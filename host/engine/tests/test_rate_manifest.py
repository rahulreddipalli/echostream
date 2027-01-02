import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from rate_manifest import FIELDS, format_check, rate_manifest
from trace_report import read_trace


def fixture(**changes):
    values = dict(version=1, extension=50000, legacy=40000, cap=0, capped=50000, warp=1,
                  budget=50000, after_fec=40000, after_audio=39488, fec=20, channels=2,
                  hq=1, audio_ms=5, packet=1392, min_parity=2, prefix=0, raw_fps=60,
                  launch_mhz=60000, encoding_mhz=60000, limited=1, range=0, chroma=0,
                  csc=2, slices=1, refs=0, intra=0)
    values.update(changes)
    return dict(clock="host_steady_ns", video_format="1", framerate="60", bitrate_kbps="38988",
                session="1", **{"rate_" + k:str(v) for k,v in values.items()})


class ManifestTest(unittest.TestCase):
    def test_formats(self):
        dimensions = dict(width="2560",height="1440")
        for token, family, flag in ((1,0,0),(256,1,0),(512,1,1),(4096,2,0),(8192,2,1)):
            host = dict(fixture(range=flag),video_format=str(family),**dimensions)
            client = dict(dimensions,codec=str(token))
            self.assertEqual(format_check(host,client)["depth_check"],"match")
            self.assertEqual(format_check(host,dict(client,width="1920"))["status"],"mismatch")
            self.assertEqual(format_check(host,dict(client,codec="3"))["status"],"unavailable")
            self.assertEqual(format_check(dict(host,rate_range=str(1-flag)),client)["status"],"mismatch")
            self.assertEqual(format_check(dict(host,video_format=str((family+1)%3)),client)["status"],"mismatch")
            old = dict(dimensions,video_format=str(family))
            self.assertEqual(format_check(old,client)["depth_check"],"unavailable")

    def test_known(self):
        row = rate_manifest(fixture(), {"configured_bitrate_kbps":"50000"})
        self.assertEqual(row["status"], "consistent")
        self.assertEqual(row["client_check"], "match")
        self.assertEqual(row["audio_reserve_kbps"],512)
        self.assertEqual(row["video_udp_bytes"],1408)
        self.assertEqual(row["usable_bytes"],1376)

    def test_remote_legacy(self):
        host = fixture(extension=0, legacy=39500, capped=39500, budget=39500, after_fec=31600,
                       after_audio=31408, hq=0, packet=1024, prefix=32)
        host["bitrate_kbps"] = "30908"
        row = rate_manifest(host, {"configured_bitrate_kbps":"50000"})
        self.assertEqual(row["source"],"legacy")
        self.assertEqual(row["client_check"],"unavailable")
        self.assertEqual(row["video_udp_bytes"],1072)

    def test_cap_then_warp(self):
        host = fixture(raw_fps=120, cap=25000, capped=25000, warp=2)
        host["framerate"] = "120"
        row = rate_manifest(host,{})
        self.assertEqual(row["cap_reduction_kbps"],25000)
        self.assertEqual(row["warp"],2)
        self.assertEqual(row["budget_kbps"],50000)
        host["rate_limited"] = "0"
        self.assertEqual(rate_manifest(host,{})["status"],"invalid")

    def test_fractional_without_limit(self):
        row = rate_manifest(fixture(raw_fps=59940,limited=0,encoding_mhz=59940),{})
        self.assertEqual(row["status"],"consistent")
        row = rate_manifest(fixture(raw_fps=59940,limited=0,encoding_mhz=60000),{})
        self.assertEqual(row["status"],"invalid")

    def test_low_and_bypass(self):
        for fec in (0,81,255):
            host = fixture(extension=1000,capped=1000,budget=1000,fec=fec,
                           after_fec=1000,after_audio=800,channels=8)
            host["bitrate_kbps"] = "720"
            row = rate_manifest(host,{})
            self.assertEqual(row["audio_reserve_kbps"],200)
            self.assertEqual(row["overhead_kbps"],80)

    def test_reject_corruption_and_old_trace(self):
        self.assertEqual(rate_manifest({"bitrate_kbps":"38988"},{}),{"status":"unavailable"})
        for key in FIELDS:
            host = fixture()
            del host["rate_"+key]
            self.assertEqual(rate_manifest(host,{})["status"],"invalid",key)
        for change in (dict(version=2),dict(hq=0),dict(after_fec=39999),dict(intra=3),
                       dict(packet="nan"),dict(warp=-1),dict(prefix=16),dict(extension=10**100)):
            self.assertEqual(rate_manifest(fixture(**change),{})["status"],"invalid",change)
        self.assertEqual(rate_manifest(fixture(),{"configured_bitrate_kbps":"49999"})["status"],"invalid")

    def test_duplicate(self):
        with TemporaryDirectory() as tmp:
            file = Path(tmp)/"fixture.csv"
            fields = ",".join(k+"="+v for k,v in fixture().items())
            for suffix in (",rate_warp=1",",bitrate_kbps=38988",",rate_cap"):
                file.write_text("# echostream_host_trace_v1,"+fields+suffix+"\ntime_ns,frame,stage,value\n")
                host,_ = read_trace(file)
                self.assertEqual(rate_manifest(host,{})["status"],"invalid")


if __name__ == "__main__":
    if "--vectors" in sys.argv:
        n = 0
        for line in sys.stdin:
            host = dict(s.split("=",1) for s in line.strip().split(",")[1:])
            result = rate_manifest(host, {})
            if result["status"] != "consistent":
                raise ValueError((n,result))
            n += 1
        if n != 2304:
            raise ValueError("missing test vectors")
        print(n,"C++ rate vectors accepted")
    else:
        unittest.main()
