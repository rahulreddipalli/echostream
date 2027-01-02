import tempfile
from pathlib import Path
import unittest

from stamp_integrity import HEADER, RECEIPT, inspect


class StampIntegrityTest(unittest.TestCase):
    def test_inversions_invalid_records_and_sequence_wrap(self):
        records = [(20000,19000,1,65535,100),(20001,0,1,0,0),(20002,18500,1,0,100),
                   (20003,0,1,1,100),(20004,17000,2,2,100),(20005,6000,2,3,100),
                   (20006,5000,2,5,100),(20007,4000,2,4,100),(20008,4000,2,4,100),
                   (20009,4000,2,5,100),(20008,3500,2,6,100)]
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/"rx"
            header = HEADER.pack(b"EXR1",len(records),2,RECEIPT.size)
            path.write_bytes(header+b"".join(RECEIPT.pack(*r,0,0) for r in records))
            r = inspect(path)
            self.assertEqual((r["packets"],r["markers"],r["omitted"]), (10,1,2))
            self.assertEqual((r["invalid"],r["valid_pairs"],r["inversions"]), (1,3,2))
            self.assertEqual((r["le_1us"],r["le_10us"],r["max_ns"]), (1,1,11000))
            self.assertEqual((r["read_back"],r["other_inversions"],r["tied"]), (1,3,1))
            self.assertEqual((r["repeat_seq"],r["forward_skip"],r["reordered_or_ambiguous"]),(1,1,1))
            for malformed in (header,b""):
                path.write_bytes(malformed)
                with self.assertRaises(ValueError):
                    inspect(path)
