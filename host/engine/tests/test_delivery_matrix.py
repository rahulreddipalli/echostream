import unittest
from collections import Counter
from ipaddress import IPv4Address

from delivery_localize import locate, persistence, summarize
from delivery_matrix import design, scan_delta
from delivery_model import ARMS, Frame, MS, workload
from fold_link import check_peer, measure
from link_conditions import CASES, schedule


class MatrixTest(unittest.TestCase):
    def test_rollover_requires_shared_event_even_when_indices_change(self):
        start = "01-02 12:00:00.555\n"
        entry = "rec[12]: time=01-02 11:58:11.123 what=WifiScanner.CMD_START_SINGLE_SCAN\n"
        newer = entry.replace("11:58", "12:01")
        before = start+entry+start.replace("12:00", "12:02")
        self.assertIsNone(scan_delta(before+newer))
        self.assertEqual(scan_delta(before+entry.replace("[12]", "[9]")+newer), 1)

    def test_full_crossover(self):
        cells = [design(i) for i in range(1, 17)]
        self.assertEqual(len(set(cells)), 16)
        self.assertEqual(Counter((h, r) for _, _, h, r in cells),
                         {(h, r): 4 for h in (False, True) for r in (False, True)})
        with self.assertRaises(ValueError):
            design(17)

    def test_first_observed_boundary(self):
        # Deliberately unrelated epochs. Compare only local intervals.
        a = dict(callback=1, ready=2, request=3, returned=4, first=1001, last=1002)
        b = dict(callback=11, ready=12, request=13, returned=14, first=1011, last=1017)
        self.assertEqual(locate(a, b, 15), "last")
        self.assertEqual(locate(a, b | {"request": 19}, 15), "request")
        self.assertEqual(locate(a, b | {"first": 1016}, 15), "first")
        self.assertEqual(locate(a, b, 16), "unknown")
        del b["ready"]
        self.assertEqual(locate(a, b, 15), "unknown")

    def test_multi_frame_hold_once(self):
        frames = {1: {"callback": 1}, 2: {"callback": 17, "ready": 18},
                  3: {"callback": 27, "ready": 34}}
        result = summarize(frames, [(0, 1), (30, 3), (45, None)], 1, 3, 10)
        self.assertEqual(result["hold_multiple"], 1)
        self.assertEqual(result["hold_unmatched"], 1)
        self.assertEqual(result["holds"], 2)
        self.assertEqual(result["stretch_pairs"], 0)
        self.assertIsNone(result["stretch_p99_ms"])

    def test_six_slots_below_fifty_ms(self):
        events = []
        data = {1: {"callback": 2, "ready": 8}, 2: {"ready": 45000008}}
        result = summarize(data, [(10, 1), (49990010, 2)], 1, 2, 1e9/120, events)
        self.assertEqual(result["six_slots"], 1)
        self.assertEqual(events[0]["missing_callback"], 1)
        self.assertEqual(events[0]["ready_peak_ms"], 45)
        self.assertEqual(events[0]["screen"], "unmatched")

    def test_relative_variation_expires_and_cancels_offset(self):
        samples = {f: dict(returned=f*10*MS, last=(f*10+(12 if f >= 75 else 0))*MS)
                   for f in range(200)}
        expected = persistence(samples, 0, 199, 10*MS)
        self.assertEqual(expected["age_peak_streak"], 100)
        self.assertEqual(expected["age_max_ms"], 12)
        for v in samples.values():
            v["last"] += 10**16
        self.assertEqual(persistence(samples, 0, 199, 10*MS), expected)
        del samples[78]
        self.assertEqual(persistence(samples, 0, 199, 10*MS)["age_peak_streak"], 3)

    def test_partial_recovery_and_persistent_elongation(self):
        frames = {i: dict(callback=i*10, ready=i*10, request=i*10, returned=i*10,
                          first=k, last=j, read=j+1, complete=j+2, output=j+5, strict=i != 3)
                  for i, k, j in [(1, 10, 20), (2, 26, 30), (3, 40, 47)]}
        result = summarize(frames, [(10, 1), (20, 2), (40, 3)], 1, 3, 10)
        self.assertEqual(result["first_recovers"], 1)
        self.assertEqual(result["extended"], 1)
        self.assertEqual(result["extended_output"], 1)
        self.assertEqual(result["exposed_holds"], 1)
        self.assertEqual(result["strict_extended"], 0)
        self.assertEqual(result["spread_led"], 0)
        frames[3].update(first=35, last=52, complete=55)
        other = summarize(frames, [(10, 1), (20, 2), (40, 3)], 1, 3, 10)
        self.assertEqual(other["spread_led"], 1)
        self.assertEqual(other["full_spread_led"], 1)


class LinkTest(unittest.TestCase):
    def setUp(self):
        self.frames = [Frame(t*MS, ((24, 6),)) for t in range(0, 1400, 10)]

    def test_paired_seeds(self):
        for case in CASES:
            with self.subTest(case=case):
                a, b = [schedule(self.frames, 1408, case, 31, policy)
                        for policy in (ARMS[0], ARMS[-1])]
                self.assertEqual(a.digest(), schedule(self.frames, 1408, case, 31).digest())
                self.assertEqual((a.faults, a.service, a.competition), (b.faults, b.service, b.competition))
                self.assertEqual(a.count-len(a.packets), {"isolated": 1, "burst": 9}.get(case, 0))
                self.assertEqual(a.competition > 0, case == "competing")
                self.assertEqual(a.packets, tuple(sorted(a.packets)))
                if case == "stall":
                    self.assertGreaterEqual(max(y[0]-x[0] for x, y in zip(a.packets, a.packets[1:])), 85*MS)

    def test_observations_and_missing(self):
        p = schedule(self.frames, 1408, "burst", 137)
        sent = {i: t for t, i in p.packets}
        received = [(i, t, t+10) for t, i in p.packets[1:]]
        row = measure(p, sent, received)
        self.assertEqual((row["injected_drops"], row["additional_missing"]), (9, 1))
        with self.assertRaises(ValueError):
            measure(p, sent, received+received)
        with self.assertRaises(ValueError):
            measure(p, sent, [])

    def test_frozen_fault_identity_across_rates_and_sizes(self):
        for fps, rate, size in ((60000/1001, 15, 1024), (60, 100, 1408),
                                (90, 50, 1200), (120, 100, 1408)):
            with self.subTest(fps=fps):
                frames = workload(101, fps, rate, size, 1.2)
                plans = [schedule(frames, size, "burst", 101, p) for p in ARMS]
                self.assertEqual(len({p.faults for p in plans}), 1)
                self.assertEqual(len({p.count for p in plans}), 1)
                for plan in plans:
                    self.assertEqual(len(plan.packets), plan.count-9)
                    dropped = dict(plan.faults)
                    self.assertEqual([i for _, i in plan.packets],
                                     [i for i in range(plan.count) if i not in dropped])

    def test_destination_bound_to_adb_route(self):
        host, phone = map(IPv4Address, ("192.168.1.1", "192.168.1.2"))
        check_peer(host, phone, f"{host} dev wlan0 src {phone}")
        for h, p, route in [(host, phone, ""), (host, phone, f"{host} src {host}"),
                            (host, host, f"{host} src {host}"),
                            (host, IPv4Address("192.0.2.1"), f"{host} src 192.0.2.1")]:
            with self.assertRaises(ValueError):
                check_peer(h, p, route)
