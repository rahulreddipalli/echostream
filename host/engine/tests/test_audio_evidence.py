import unittest
from itertools import product, groupby

from audio_evidence import audio_evidence
from test_rate_manifest import fixture


def header(**data):
    values = dict(evidence="complete", channels=2, sample_hz=48000, frames_per_packet=240,
                  requested_frames=480, requested_low_latency="true", callbacks=6,
                  skipped=2, skip_bursts=1, longest_skip=2, trailing_skips=0, write_errors=1,
                  partial_writes=1, written_frames=520, pending_peak_ms=50)
    values.update(data)
    return {"audio_"+k:str(v) for k,v in values.items()}


class AudioEvidenceTest(unittest.TestCase):
    def test_pcm_units_and_optional(self):
        result = audio_evidence(fixture(),header(buffer_frames=768,performance_mode=0))
        self.assertEqual(result["host_config_check"],"match")
        self.assertAlmostEqual(result["unwritten_pcm_ms"],920/48)
        self.assertEqual(result["longest_skipped_pcm_ms"],10)
        self.assertEqual(result["requested_buffer_ms"],10)
        self.assertEqual(result["track_buffer_ms"],16)
        self.assertTrue(result["requested_low_latency"])
        self.assertEqual(result["performance_mode"],0)
        self.assertNotIn("underruns_delta",result)

    def test_config_mismatch_does_not_hide_glitches(self):
        result = audio_evidence(fixture(audio_ms=10),header(underruns_end=5,underruns_delta=2))
        self.assertEqual(result["host_config_check"],"mismatch")
        self.assertEqual(result["underruns_delta"],2)
        self.assertEqual(result["errors"],1)

    def test_reject_bad_writes_and_incomplete(self):
        self.assertEqual(audio_evidence({},{}),{"status":"unavailable"})
        for state in ("incomplete","no_callbacks","no_setup","invalid"):
            self.assertEqual(audio_evidence({},header(evidence=state)),{"status":state})
        for data in (dict(callbacks=2),dict(written_frames=479),dict(written_frames=720),
                     dict(pending_peak_ms=39),dict(trailing_skips=1),dict(underruns_delta=2),
                     dict(underruns_delta=4,underruns_end=3),dict(skip_bursts=3)):
            self.assertEqual(audio_evidence({},header(**data))["status"],"invalid",data)

    def test_all_binary_sequences(self):
        for mask in product([False,True],repeat=9):
            bursts = [len(list(items)) for skip,items in groupby(mask) if skip]
            data = header(callbacks=9,skipped=sum(mask),skip_bursts=len(bursts),
                          longest_skip=max(bursts,default=0),trailing_skips=bursts[-1] if mask[-1] else 0,
                          partial_writes=0,write_errors=0,written_frames=240*(9-sum(mask)),
                          pending_peak_ms=40 if any(mask) else 35)
            self.assertEqual(audio_evidence({},data)["status"],"complete",mask)
