"""Screen prior receiver silence against later visible gaps without timing actuation."""
import argparse
from bisect import bisect_right
from collections import Counter
import json
from pathlib import Path

from benchmark_timeline import load_host_trace
from delivery_replay import paired_spacing, SECOND
from fold_replay import runs, save_csv
from presentation_report import summarize
from receive_report import receipts, stage, MS
from trace_report import frame_events, read_trace

# Freeze thresholds before testing the previous M4.9 and M4.9E sessions.
SIGNALS = ("first_packet", "first_or_within", "prior_read_silence", "prior_complete_silence")


def silent(times, at, period, begin):
    """A timestamped event can inform this observation only once it happened."""
    i = bisect_right(times, at)
    if not i or at - begin < period:
        return None
    return at - times[i-1] >= period


def evidence(pair, within, threshold):
    # Missing coverage does not mean a small gap. A known large one is sufficient.
    first = None if pair["status"] != "matched" else pair["kernel_ms"] >= threshold
    if first or (within is not None and within >= threshold):
        return first, True
    return first, False if first is False and within is not None else None


def evaluate(presents, shown, spans, begin, end, period, sends, kernel, stalls, reads, completes):
    """Count once per observed interval. Core and 50 ms outcome match the historical series."""
    if period <= 0:
        raise ValueError("Video period must be positive")
    reads, completes = sorted(reads), sorted(completes)
    frame_at = {t: f for f, t in shown.items()}
    counts = {k: Counter() for k in SIGNALS}
    for a, b in zip(presents, presents[1:]):
        if not begin + SECOND <= a < b < min(begin + 63 * SECOND, end):
            continue
        if any(a < hi and lo < b for lo, hi in spans):
            for c in counts.values():
                c["unobserved"] += 1
            continue
        left, right = frame_at.get(a), frame_at.get(b)
        pair = paired_spacing(left, right, sends, kernel)
        within = stalls.get(right, {}).get("kernel_gap_at_max_read_ms")
        first, combined = evidence(pair, within, 50)
        signals = {"first_packet": first, "first_or_within": combined,
                   "prior_read_silence": silent(reads, a, period, begin),
                   "prior_complete_silence": silent(completes, a, period, begin)}
        for name, value in signals.items():
            outcome = "gap" if b - a >= 50 * MS else "other"
            state = "unknown" if value is None else "positive" if value else "negative"
            counts[name][outcome + "_" + state] += 1
    keys = [f"{label}_{state}" for label in ("gap", "other")
            for state in ("positive", "negative", "unknown")] + ["unobserved"]
    return [dict(signal=name, **{k: counter[k] for k in keys}) for name, counter in counts.items()]


def screen(directory):
    trace, = directory.glob("*-android-[0-9]*[0-9].csv")
    snapshots, = directory.glob("*-compositor.json")
    meta, _ = read_trace(trace)
    if meta.get("requested_workload") != "cyberpunk" or snapshots.stem != "benchmark-" + meta["run_id"] + "-compositor":
        raise ValueError("Expected a matched Cyberpunk scene")
    begin, end = (int(meta[k]) for k in ("benchmark_start_ns", "benchmark_end_ns"))
    _, clocks = read_trace(trace.with_name(trace.stem + "-clock.csv"))
    host_meta, events, _ = load_host_trace(directory, clocks)
    if not host_meta:
        raise ValueError("Missing or ambiguous host trace")
    host, _ = frame_events(events, host_trace=True)
    stalls, reads = {}, []
    _, kernel, complete, packets = receipts(trace.with_name(trace.stem + "-rx.bin"),
                                            begin, end, stalls, reads)
    display = summarize(trace, json.loads(snapshots.read_text(encoding="utf-8")), details=True)
    rows = evaluate(display["presentations"], display["matchedPresentations"], display["unobservedSpans"],
                    begin, end, SECOND / float(meta["requested_fps"]), stage(host, 7),
                    kernel, stalls, reads, complete.values())
    return [dict(fps=meta["requested_fps"], omitted=packets["omitted_full_session"], **r) for r in rows]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cohort", choices=("m410", "m49", "m49e"))
    parser.add_argument("root", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    records = []
    for name, link, path, _ in runs(args.cohort, args.root):
        for row in screen(path):
            records.append(dict(cohort=args.cohort, trial=name, link=link, **row))
    save_csv(args.output, records)


if __name__ == "__main__":
    main()
