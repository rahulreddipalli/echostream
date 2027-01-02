import unittest

from group_opportunity import minimum_threshold, observed, ordered_counts, possible_check, summarize


class GroupOpportunityTest(unittest.TestCase):
    def test_threshold_bound_all_possible_block_sizes(self):
        for size in range(1,65537):
            cap = min(64,65536//size)
            self.assertLessEqual(minimum_threshold(cap),100000//size)
        for n in range(1,64):
            self.assertLessEqual(minimum_threshold(n),minimum_threshold(n+1))

    def test_different_fec_boundaries(self):
        for size in (768,1024,1200,1400,1472,2048,9000):
            cap = min(64,65536//size)
            for blocks in ((1,),(155,),(30,30,40),(79,80,79,75),(255,255,255,255)):
                counts = [min(cap, b-start) for b in blocks for start in range(0,b,cap)]
                actual = sum(counts[:-1]) >= 100000//size
                if actual:
                    self.assertTrue(possible_check(counts))
                    self.assertTrue(possible_check(counts,cap))
                if possible_check(counts,cap):
                    self.assertTrue(possible_check(counts))

    def test_final_batch_crossing_is_not_another_wait(self):
        self.assertFalse(possible_check([46,46]))
        self.assertTrue(possible_check([46,46,1]))
        self.assertTrue(possible_check([2,2,1]))
        self.assertFalse(possible_check([2,2,1],46))
        for counts in ([],[0],[65],[-1]):
            with self.assertRaises(ValueError):
                possible_check(counts)
        with self.assertRaises(ValueError):
            possible_check([47],46)

    def test_duplicate_timestamps_retain_publication_order(self):
        rows = [(5,10,0),(7,11,0),(8,12,46),(10,12,1),(8,12,4),
                (9,12,4),(10,12,1),(6,13,50),(11,14,5)]
        self.assertEqual(ordered_counts(rows),[46,4])
        self.assertIsNone(ordered_counts(rows[:4]+rows[5:]))
        self.assertIsNone(ordered_counts(rows+[(12,15,1)]))
        events = [dict(frame=f,stage=k,time_ns=t,value=v) for f in (1,2)
                  for k,t,v in [(4,5,1000)]+rows if not (k==10 and f==2)]
        stats = summarize(*observed(events),60)
        self.assertEqual((stats["valid"],stats["rejected"],stats["double"]), (1,1,1))
        self.assertEqual(stats["parity"],5)
        self.assertEqual(stats["fallback"],1)
        self.assertAlmostEqual(stats["measured_mbps"],.48)
