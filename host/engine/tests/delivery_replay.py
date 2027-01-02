"""Passive replay. All timestamps are ns. This module never controls the player."""
from bisect import bisect_left
from collections import Counter

from trace_report import ClockMapping, ClockSample, DRIFT_PPM_LIMIT, MAX_SYNC_AGE, stats

MS = 1_000_000
SECOND = 1000 * MS


class CausalClock:
    """Use completed exchanges only. Start a new epoch after incompatible bounds."""

    def __init__(self):
        self.samples = []
        self.reasons = Counter()
        self.anchor = None
        self.drift = None

    def reset(self, reason):
        self.reasons[reason] += 1
        self.samples.clear()
        self.anchor = self.drift = None

    def add(self, sample):
        if not sample.valid():
            self.reasons["invalid_exchange"] += 1
            return
        if self.samples:
            prior = self.samples[-1]
            if sample == prior:
                self.reasons["duplicate"] += 1
                return
            if (sample.client_start_ns < prior.client_end_ns or
                    sample.host_receive_ns < prior.host_send_ns):
                self.reset("discontinuity")
            elif sample.host_midpoint - prior.host_midpoint > MAX_SYNC_AGE:
                self.reset("expired")
        now = sample.host_midpoint
        self.samples = [s for s in self.samples if now - s.host_midpoint <= MAX_SYNC_AGE]
        if self.samples:
            bounds = ClockMapping(self.samples + [sample]).bounds_at(now)
            if bounds is None:
                self.reset("incompatible")
            elif self.anchor is None:
                self.anchor = now, bounds
            elif now - self.anchor[0] >= 10 * SECOND:
                start, (lo, hi) = self.anchor
                self.drift = ((bounds[0] - hi) * 1e6 / (now - start),
                              (bounds[1] - lo) * 1e6 / (now - start))
        self.samples.append(sample)

    def estimate(self, host_ns, client_ns):
        # Both endpoints must already have passed the exchange. A future
        # sample may improve the offline estimate but cannot help a live choice.
        usable = [s for s in self.samples if 0 <= client_ns - s.client_end_ns <= MAX_SYNC_AGE
                  and 0 <= host_ns - s.host_send_ns <= MAX_SYNC_AGE]
        return ClockMapping(usable).bounds_at(host_ns)


def clock_replay(clocks, sends, kernel, period=None):
    if len({r["session"] for r in clocks}) != 1:
        return {"status": "missing_or_mixed_session"}
    samples = [ClockSample(*(int(r[k]) for k in (
        "client_start_ns", "host_receive_ns", "host_send_ns", "client_end_ns"))) for r in clocks]
    if any(b.client_end_ns < a.client_end_ns for a, b in zip(samples, samples[1:])):
        return {"status": "client_time_discontinuity"}
    causal, offline = CausalClock(), ClockMapping(samples)
    i = 0
    live, reference, disagreement = [], [], []
    joined = sorted((t, sends[f]) for f, t in kernel.items() if f in sends)
    for received, sent in joined:
        while i < len(samples) and samples[i].client_end_ns <= received:
            causal.add(samples[i])
            i += 1
        past = causal.estimate(sent, received)
        both = offline.bounds_at(sent)
        if past:
            live.append((past[1] - past[0]) / 2)
        if both:
            reference.append((both[1] - both[0]) / 2)
        if past and both:
            disagreement.append(abs(sum(past) - sum(both)) / 2)
    return {"status": "ok" if joined else "no_matches", "joined": len(joined),
            "kernel_frames": len(kernel), "exchanges_seen": i, "drift_limit_ppm": DRIFT_PPM_LIMIT,
            "causal_1ms": sum(v <= MS for v in live),
            "offline_1ms": sum(v <= MS for v in reference),
            "causal_tenth_period": (sum(v <= period/10 for v in live) if period else None),
            "causal_half_bound": stats(live), "offline_half_bound": stats(reference),
            "midpoint_difference": stats(disagreement), "last_epoch_drift_ppm": causal.drift,
            "reasons": dict(causal.reasons)}


def deadline_replay(rows, shown, release, refresh, begin, end):
    """Use decision-ready time (28), not the time of the eventual release.

    The previous slot is a model probe, not necessarily an available slot.
    The chosen target incorporates the policy under test.
    """
    if not refresh:
        return {"status": "no_stable_grid"}
    decisions = {}
    for r in rows:
        if int(r["stage"]) in (22, 23, 28) and begin <= int(r["time_ns"]) < end:
            decisions.setdefault(int(r["frame"]), {}).setdefault(int(r["stage"]), int(r["value"]))
    ready, submitted, errors = [], [], []
    for frame, events in decisions.items():
        target, deadline, when = (events.get(k, 0) for k in (22, 23, 28))
        if not (0 < deadline < target and when > 0 and begin <= when < end):
            continue
        ready.append(deadline - when)
        if frame in release:
            submitted.append(deadline - release[frame])
        if frame in shown:
            errors.append(shown[frame] - target)
    return {"status": "model_only" if ready else "missing_decisions",
            "decisions": len(decisions), "ready_slack": stats(ready),
            "release_slack": stats(submitted), "actual_minus_target": stats(errors),
            "previous_cutoff_met": sum(s >= refresh for s in ready),
            "later_than_target": sum(e > refresh / 2 for e in errors)}


def paired_spacing(left, right, send, kernel):
    """Keep the same adjacent frame IDs at both stages. Never bridge missing IDs."""
    if left is None or right is None or not 0 < right - left <= 4096:
        return {"status": "unknown_endpoints"}
    pairs = []
    for frame in range(left, right):
        if not all(frame in t and frame+1 in t for t in (send, kernel)):
            return {"status": "missing_id"}
        tx, rx = (t[frame+1] - t[frame] for t in (send, kernel))
        if tx < 0 or rx < 0:
            return {"status": "reordered"}
        pairs.append((rx, tx, frame))
    rx, tx, frame = max(pairs, key=lambda p: p[0])
    return {"status": "matched", "frame": frame, "send_ms": tx / MS, "kernel_ms": rx / MS,
            "spacing_change_ms": (rx - tx) / MS}


def recovery(end_ns, presents, frame_at, handoffs, refresh, slots, spans, stop_ns):
    """Time to ten consecutive on-grid intervals with observed new handoff IDs."""
    if not slots:
        return None
    streak = 0
    for i in range(bisect_left(presents, end_ns), len(presents) - 1):
        a, b = presents[i], presents[i+1]
        if b >= stop_ns or any(a < hi and lo < b for lo, hi in spans):
            return None
        left, right = frame_at.get(a), frame_at.get(b)
        if left not in handoffs or right not in handoffs:
            return None
        if right > left and handoffs[right] > handoffs[left] and round((b - a) / refresh) == slots:
            streak += 1
            if streak == 10:
                return (b - end_ns) / MS
        else:
            streak = 0
    return None


def gap_replay(gaps, presents, shown, stages, spans, begin, end, period, refresh):
    # Historical 1–63 s core is specific to the Cyberpunk workload.
    frame_at = {t: f for f, t in shown.items()}
    ratio = period / refresh if refresh else 0
    slots = round(ratio) if abs(round(ratio) - ratio) <= ratio * .004 else 0
    events = []
    for gap in gaps:
        a, b = gap["present_ns"], gap["end_present_ns"]
        core = begin + SECOND <= a and b < begin + 63 * SECOND
        uncertain = any(a < hi and lo < b for lo, hi in spans)
        pair = paired_spacing(gap["before"], gap["after"], stages["send"], stages["kernel"])
        events.append({"start_ns": a, "end_ns": b, "core": core, "unobserved": uncertain,
                       "spacing": pair})
    groups = []
    for event in events:
        if not groups or event["start_ns"] - groups[-1][-1]["end_ns"] >= SECOND:
            groups.append([])
        groups[-1].append(event)
    clusters = []
    for group in groups:
        last = group[-1]["end_ns"]
        recovered = recovery(last, presents, frame_at, stages["handoff"], refresh, slots, spans, end)
        clusters.append({"start_s": (group[0]["start_ns"] - begin) / SECOND,
                         "end_s": (last - begin) / SECOND, "count": len(group),
                         "core_count": sum(e["core"] for e in group),
                         "recovery_ms": recovered})
    return {"events": events, "clusters": clusters, "integer_slots": slots or None}


def analyze(result, presents, shown, stages, spans, clocks, rows, begin, end, period):
    rates = result["display"]["display_refresh_periods_ns"]
    refresh = rates[0] if len(rates) == 1 and rates[0] > 0 else None
    return {"clock": clock_replay(clocks, stages["send"], stages["kernel"], period),
            "deadline": deadline_replay(rows, shown, stages["release"], refresh, begin, end),
            "gaps": gap_replay(result["incidents"], presents, shown, stages, spans,
                               begin, end, period, refresh)}
