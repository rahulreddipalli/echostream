import tempfile
from pathlib import Path
import unittest

from delivery_audit import anchor, audit, originals, peak, recovery, timing
from receive_report import HEADER, MS, RECEIPT


def packets(total=7, count=3):
    hosts, reads, traces = {}, {}, {}
    for i in range(total):
        t = i*16*MS
        hosts[i] = dict(start=t, end=t+1000, packets=count, fec=1,
                        requests=[(t, count-1), (t+1000, 1)])
        reads[i] = [(t+k, (i*count+k-7) % 65536, 1240) for k in range(count)]
        traces[i] = dict(last=t+MS)
    return hosts, reads, traces


class OriginalTest(unittest.TestCase):
    def test_tail_and_duplicates_are_included(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'rx.bin'
            records = [(10, 9, 3, 0, 1250), (12, 0, 3, 0, 0),
                       (13, 12, 3, 1, 1250), (14, 13, 3, 1, 1250), (20, 19, 4, 2, 1250)]
            raw = HEADER.pack(b"EXR1", len(records), 1, RECEIPT.size)
            raw += b"".join(RECEIPT.pack(*r, 0, 0) for r in records)
            path.write_bytes(raw)
            found, omitted = originals(path, {3})
            self.assertEqual(omitted, 1)
            self.assertEqual(dict(found), {3: [(10, 0, 1250), (13, 1, 1250), (14, 1, 1250)]})
            path.write_bytes(raw[:-1])
            with self.assertRaises(ValueError):
                originals(path, {3})

    def test_anchors_accept_wrapping_contiguous_sets_only(self):
        rec = [(0, i, 1) for i in (1, 65535, 0, 0)]
        self.assertEqual(anchor(rec, 3), 65535)
        self.assertIsNone(anchor(rec, 4))
        self.assertIsNone(anchor(rec[:-2], 2))

    def test_duplicate_does_not_mask_missing_and_reorder(self):
        hosts, found, _ = packets()
        found[2].pop(1)
        found[2].append(found[2][1])
        found[3].reverse()
        found[4].clear()
        row = audit(2, 3, found, hosts, 0)
        self.assertEqual(row, dict(status='accounted', expected=15, pair_missing=1, missing=4,
                                   duplicate=1, within_frame_reordered=2, empty_frames=1,
                                   observed_bytes=11*1240))

    def test_unusable_windows_stay_unscored(self):
        hosts, found, _ = packets()
        self.assertEqual(audit(2, 3, found, hosts, 1), dict(status='trace_omitted'))
        self.assertEqual(audit(2, 3, found, hosts, 0)['missing'], 0)
        found[6].pop()
        self.assertEqual(audit(2, 3, found, hosts, 0), dict(status='no_anchor'))
        del hosts[1]
        self.assertEqual(audit(2, 3, found, hosts, 0), dict(status='missing_host'))

    def test_conflicting_host_and_receipt_data(self):
        hosts, found, _ = packets()
        found[3][1] = (0, 32768, 1)
        self.assertEqual(audit(2, 3, found, hosts, 0), dict(status='sequence_conflict'))
        hosts[2]['packets'] += 1
        self.assertEqual(audit(2, 3, found, hosts, 0), dict(status='anchor_conflict'))
        hosts[2]['end'] += 500*MS
        self.assertEqual(audit(2, 3, found, hosts, 0), dict(status='host_overlap'))

    def test_request_window_and_recovery(self):
        self.assertEqual(peak([(1, 3), (2, 5), (3, 1), (4, 4)], 2), 8)
        hosts, _, traces = packets()
        self.assertEqual(timing(2, 3, 60, traces, hosts)['compressed'], 0)
        for i in range(2, 6):
            traces[i]['last'] = (77+i)*MS
        r = timing(2, 3, 60, traces, hosts)
        self.assertEqual((r['compressed'], r['residual_ms'], r['burst_250us']), (1, 1, 3))
        traces[3]['last'] -= 10*MS
        self.assertNotIn('compressed', timing(2, 3, 60, traces, hosts))
        del traces[3]
        self.assertNotIn('compressed', timing(2, 3, 60, traces, hosts))

    def test_substitution_check_requires_output_before_release(self):
        client = {i: {5: i*MS, 6: i*MS + 1} for i in range(4)}
        shown = {1: 4*MS, 2: 5*MS, 3: 6*MS}
        client[0][6] = MS+1
        row = recovery(0, client, shown)
        self.assertEqual((row['newer_by_release'], row['comparable_releases']), (1, 3))
        self.assertEqual((row['newer_by_present'], row['comparable_shown']), (2, 2))
        self.assertEqual(row['output_next3_ms'], 3)
        del client[1][6]
        self.assertNotIn('newer_by_present', recovery(0, client, shown))
        del client[1][5]
        self.assertNotIn('newer_by_release', recovery(0, client, shown))
