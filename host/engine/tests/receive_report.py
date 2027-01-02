"""Offline, frame-correlated benchmark diagnostics. Times are monotonic ns unless labelled."""
import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path
import struct

from benchmark_timeline import load_host_trace
from presentation_report import summarize
from rate_manifest import format_check, rate_manifest
from audio_evidence import audio_evidence
from trace_report import ClockMapping, ClockSample, frame_events, read_trace, stats

HEADER = struct.Struct("<4sIII")
RECEIPT = struct.Struct("<QQIHHII")
MS = 1_000_000


def receipts(path, begin, end, stalls=None, packet_reads=None):
    # Only packets up to the first completed FEC unit can delay that unit.
    previous_packet = {}
    worst = {}
    first, kernel, complete = {}, {}, {}
    age, processing, waits, kernel_gaps, read_gaps = [], [], [], [], []
    previous = None
    bursts = Counter()
    reordered = missing = 0
    with path.open("rb") as stream:
        header = stream.read(HEADER.size)
        if len(header) != HEADER.size:
            raise ValueError("Missing packet trace header")
        magic, count, omitted, size = HEADER.unpack(header)
        if (magic != b"EXR1" or size != RECEIPT.size or
                path.stat().st_size != HEADER.size + count * size):
            raise ValueError("Unknown or truncated packet trace")
        for chunk in iter(lambda: stream.read(size * 16384), b""):
            for read, stamp, frame, seq, length, wait, process in RECEIPT.iter_unpack(chunk):
                if not begin <= read < end:
                    continue
                if length == 0:
                    complete.setdefault(frame, read)
                    previous_packet.pop(frame, None)
                    continue
                if packet_reads is not None:
                    packet_reads.append(read)
                if frame not in complete:
                    earlier = previous_packet.get(frame)
                    if earlier and read - earlier[0] > worst.get(frame, (0,))[0]:
                        r, k = earlier
                        gap = stamp - k if 0 < k <= stamp <= read and k <= r else None
                        worst[frame] = (read - r, gap, wait)
                    previous_packet[frame] = (read, stamp)
                waits.append(wait)
                processing.append(process)
                bursts[(read - begin) // (10 * MS)] += length
                if frame not in first:
                    first[frame] = read
                    if stamp:
                        kernel[frame] = stamp
                if 0 < stamp <= read:
                    age.append(read - stamp)
                else:
                    missing += 1
                if previous:
                    prev_read, prev_stamp, prev_seq = previous
                    read_gaps.append(read - prev_read)
                    if stamp and prev_stamp and stamp >= prev_stamp:
                        kernel_gaps.append(stamp - prev_stamp)
                    if (seq - prev_seq) % 65536 > 32768:
                        reordered += 1
                previous = read, stamp, seq
    if stalls is not None:
        stalls.update({f: {"max_read_gap_ms": gap / MS,
                           "kernel_gap_at_max_read_ms": kg / MS if kg is not None else None,
                           "recv_call_at_max_read_ms": wait / MS}
                       for f, (gap, kg, wait) in worst.items() if f in complete})
    return first, kernel, complete, {
        "max_in_frame_read_gap": stats([v[0] for f, v in worst.items() if f in complete]),
        "packets": len(waits), "missing_kernel": missing, "omitted_full_session": omitted,
        "backward_sequence_steps": reordered, "fec_complete": len(complete),
        "max_10ms_read_mbps": max(bursts.values(), default=0) * 8 / 10000,
        "kernel_to_read": stats(age), "recv_call": stats(waits),
        "read_to_rtp": stats(processing), "packet_read_interval": stats(read_gaps),
        "kernel_packet_interval": stats(kernel_gaps),
    }


def intervals(times):
    ordered = sorted(times)
    return [b - a for a, b in zip(ordered, ordered[1:])]


def stage(frames, index):
    return {f: row[index] for f, row in frames.items() if index in row}


def delta(a, b):
    return stats([b[f] - a[f] for f in a.keys() & b.keys() if b[f] >= a[f]])


def queue_depth(frames, start, ends):
    """Outstanding paired buffers immediately after admission, excluding unmatched tails."""
    events = []
    for row in frames.values():
        stop = min((row[e] for e in ends if e in row), default=None)
        if start in row and stop is not None and row[start] < stop:
            events.extend(((row[start], 1), (stop, -1)))
    depth, histogram = 0, Counter()
    for _, change in sorted(events):
        depth += change
        if change == 1:
            histogram[depth] += 1
    return histogram


def packet_bursts(host_rows, valid_frames):
    # Requested batch sizes are host submissions, not NIC departure timestamps.
    batches = [(int(r["time_ns"]), int(r["value"])) for r in host_rows
               if r["stage"] == "8" and int(r["frame"]) in valid_frames]
    if not batches:
        return {}
    result = {}
    for width in (1, 10, 100, 1000):
        bins = Counter()
        for ts, count in batches:
            bins[(ts - batches[0][0]) // (width * MS)] += count
        result[f"peak_packets_{width}ms"] = max(bins.values())
    return result


def gaps_by_stage(presents, shown, stages, threshold_ns=50 * MS):
    reverse = {t: f for f, t in shown.items()}
    result = []
    for a, b in zip(presents, presents[1:]):
        if b - a < threshold_ns:
            continue
        left, right = reverse.get(a), reverse.get(b)
        # present_ns has always denoted the onset (also used by benchmark_wifi).
        gap = {"present_ns": a, "end_present_ns": b, "gap_ms": (b - a) / MS,
               "before": left, "after": right}
        if left is not None and right is not None and left < right <= left + 4096:
            for name, times in stages.items():
                # Do not attribute a gap to a stage with missing intermediate events.
                values = [times.get(f) for f in range(left, right + 1)]
                if None not in values:
                    gap[name] = max(intervals(values)) / MS
        result.append(gap)
    return result


def diagnostics(host, client, host_rows, rows, mapping, shown, presents, periods, period, begin, end):
    """Align each event to its own clock. Keep negative slack and missing samples visible."""
    def mapped(events):
        return {f: t + sum(bounds) // 2 for f, t in events.items()
                if (bounds := mapping.bounds_at(t))}

    def signed(a, b):
        return stats([b[f] - a[f] for f in a.keys() & b.keys()])

    all_capture = mapped(stage(host, 1))
    accepted = {f for f, t in all_capture.items() if begin <= t < end}
    host = {f: v for f, v in host.items() if f in accepted or f in shown}
    source, arrived, pickup, capture, due, wake = (stage(host, i) for i in (18, 19, 20, 1, 21, 22))
    output, release = stage(client, 5), stage(client, 6)
    values = defaultdict(dict)
    for row in rows:
        if begin <= int(row["time_ns"]) < end:
            values[int(row["stage"])][int(row["frame"])] = int(row["value"])
    predicted = {f: t for f, t in values[22].items() if t > 0}
    deadline = {f: t for f, t in values[23].items() if t > 0}
    gaps = intervals(presents)
    refresh = periods[0] if len(periods) == 1 and periods[0] > 0 else None
    # Historical 60 fps score uses the same +/- 1/4 video period at both panel rates.
    uniform = sum(abs(g - period) < period / 4 for g in gaps)
    source_client, capture_client = mapped(source), mapped(capture)
    # WGC can supply a future display-grid timestamp. Keep the signed
    # offset separate from the causal callback-to-presentation duration.
    arrived_client = mapped(arrived)
    replaced = sum(int(r["value"]) for r in host_rows
                   if int(r["stage"]) == 19 and int(r["frame"]) in accepted)
    rejected = sum(begin <= t < end for t in mapped({
        i: int(r["time_ns"]) for i, r in enumerate(host_rows) if int(r["stage"]) == 23}).values())
    # For fractional ratios report both legal adjacent slot lengths. A long
    # sequence of only one length still fails the requested FPS check.
    ratio = period / refresh if refresh else None
    if ratio and abs(ratio - round(ratio)) < 0.004 * ratio:
        ratio = round(ratio)
    legal = {max(1, int(ratio)), max(1, math.ceil(ratio))} if ratio else set()
    slots = [round(g / refresh) for g in gaps] if refresh else []
    misses = [i for i, s in enumerate(slots) if s not in legal]
    recoveries = []
    for i in misses:
        if i and slots[i-1] not in legal:
            continue
        right = i + 1
        while right < len(slots) and slots[right] not in legal:
            right += 1
        if right < len(slots):
            recoveries.append(sum(gaps[i:right]))
    output_slack = [deadline[f] - output[f] for f in deadline.keys() & output.keys()]
    release_slack = [deadline[f] - release[f] for f in deadline.keys() & release.keys()]
    source_ids = [int(r["value"]) for r in host_rows if int(r["stage"]) == 18
                  and int(r["frame"]) in accepted]
    policy_names = {0: "legacy_or_learning", 1: "arrival", 2: "surplus", 3: "smoothing"}
    policies = Counter(policy_names.get(int(r["value"]), "unknown") for r in host_rows
                       if int(r["stage"]) == 20 and int(r["frame"]) in accepted)
    fresh = sorted(all_capture[f] for f in accepted)
    data = {
        "capture_policies": dict(policies),
        "handoff_intervals": stats(intervals(fresh)),
        "handoff_gaps_over_1_5_periods": sum(t > period * 1.5 for t in intervals(fresh)),
        "sequence_discontinuities": sum(b != a + 1 for a, b in zip(source_ids, source_ids[1:])),
        "deadline_samples": len(release_slack),
        "late_release_count": sum(s < 0 for s in release_slack),
        "prior_deadline_met_at_output": sum(s >= refresh for s in output_slack) if refresh else None,
        "prior_deadline_met_at_release": sum(s >= refresh for s in release_slack) if refresh else None,
        "legal_slots": sorted(legal),
        "legal_percent": 100 * (1 - len(misses) / len(slots)) if slots else None,
        "off_cadence_clusters": stats(recoveries),
        "source_to_queue": signed(source, arrived),
        "queue_to_pickup": signed(arrived, pickup),
        "pickup_to_handoff": signed(pickup, capture),
        "source_age_at_handoff": signed(source, capture),
        "wake_error": signed(due, wake),
        "source_to_present_estimate": signed(source_client, shown),
        "arrival_to_present_estimate": signed(arrived_client, shown),
        "arrival_to_handoff": signed(arrived, capture),
        "handoff_to_present_estimate": signed(capture_client, shown),
        "handoffs_in_scene": len(accepted),
        "source_samples_in_scene": len(accepted & source.keys()),
        "wgc_timestamp_after_arrival": sum(source[f] > arrived[f] for f in source.keys() & arrived.keys()),
        "presentations_with_handoff": len(shown.keys() & capture_client.keys()),
        "overwrites_before_accepted_pickups": replaced if source else None,
        "early_rejects": rejected if source else None,
        "deadline_slack_at_output": signed(output, deadline),
        "deadline_slack_at_release": signed(release, deadline),
        "selected_lead": signed(release, predicted),
        "platform_lead": signed(deadline, predicted),
        "extra_slot_wait": signed(values[25], predicted),
        "pacing_margin": stats(values[26].values()),
        "pacing_fallbacks": sum(bool(flags & 1) for flags in values[27].values()),
        "pacing_reanchors": sum(bool(flags & 4) for flags in values[27].values()),
        "cadence_budget_limits": sum(bool(flags & 8) for flags in values[27].values()),
        "cadence_misses": sum(bool(flags & 16) for flags in values[27].values()),
        "presentation_error": signed(predicted, shown),
        "later_slots": sum(values[24].values()),
        "uniform_percent": 100 * uniform / len(gaps) if gaps else None,
        "gaps_over_1_5_periods": sum(g > period * 1.5 for g in gaps),
        "gaps_over_2_5_periods": sum(g > period * 2.5 for g in gaps),
        "refresh_slots": dict(Counter(slots)) if refresh else None,
        "late_by_half_refresh": sum(shown[f] - predicted[f] > refresh / 2
                                    for f in shown.keys() & predicted.keys()) if refresh else None,
    }
    return data


def matched_cost(host, client, mapped, first, shown):
    """Additive mean costs, one population of presented IDs and one offset per ID."""
    fields = ("wait", "handoff", "service", "submit", "transit", "to_output", "to_release", "to_present")
    points = [stage(host, s) for s in (19, 20, 1, 4, 7)] + [first, stage(client, 5), stage(client, 6), shown]
    ids = set(mapped).intersection(*points)
    totals = [0] * len(fields)
    for fid in ids:
        # Every host event for this frame uses the clock bound at first submission.
        # Keep negative transit estimates, which are possible within uncertainty.
        offset = mapped[fid] - points[4][fid]
        times = [p[fid] + (offset if i < 5 else 0) for i, p in enumerate(points)]
        for i, (a, b) in enumerate(zip(times, times[1:])):
            totals[i] += b-a
    return {"matched_ids": len(ids), **{"mean_"+k+"_ms": t / len(ids) / MS if ids else None
                                         for k, t in zip(fields, totals)}}


def report(directory, *, replay=False, costs=False):
    snapshots, = directory.glob("*-compositor.json")
    trace, = directory.glob("*-android-[0-9]*[0-9].csv")
    meta, rows = read_trace(trace)
    if (snapshots.stem != "benchmark-" + meta["run_id"] + "-compositor" or
            not trace.stem.endswith("-" + meta["run_id"])):
        raise ValueError("Mixed benchmark sessions")
    begin, end = (int(meta[k]) for k in ("benchmark_start_ns", "benchmark_end_ns"))
    stalls = {}
    first, kernel, complete, packet = receipts(trace.with_name(trace.stem + "-rx.bin"), begin, end, stalls)
    display = summarize(trace, json.loads(snapshots.read_text(encoding="utf-8")), details=True)
    presents, shown = display.pop("presentations"), display.pop("matchedPresentations")
    _, clocks = read_trace(trace.with_name(trace.stem + "-clock.csv"))
    _, network = read_trace(trace.with_name(trace.stem + "-network.csv"))
    if meta.get("requested_workload") == "cyberpunk":
        network = [row for row in network if begin <= int(row["client_first_request_ns"])
                   <= int(row["client_last_response_ns"]) <= end]
    host_meta, host_rows, _ = load_host_trace(directory, clocks)
    host, _ = frame_events(host_rows, host_trace=True)
    client, _ = frame_events(row for row in rows if begin <= int(row["time_ns"]) < end)
    mapping = ClockMapping([ClockSample(*(int(row[k]) for k in (
        "client_start_ns", "host_receive_ns", "host_send_ns", "client_end_ns"))) for row in clocks])
    mapped, uncertainty = {}, []
    for f, sent in stage(host, 7).items():
        if f in kernel and (bounds := mapping.bounds_at(sent)):
            mapped[f] = sent + sum(bounds) // 2
            uncertainty.append((bounds[1] - bounds[0]) / 2)
    # Preserve negative estimates when the transit time is smaller than sync uncertainty.
    timings = {"send_to_kernel_estimate": stats([kernel[f] - t for f, t in mapped.items()]),
               "clock_half_bound": stats(uncertainty),
               "kernel_to_display": delta(kernel, shown),
               "first_read_to_complete": delta(first, complete),
               "complete_to_unit": delta(complete, stage(client, 2)),
               "unit_to_handoff": delta(stage(client, 2), stage(client, 3)),
               "codec_queue_call": delta(stage(client, 4), stage(client, 21)),
               "codec_queued_to_output": delta(stage(client, 21), stage(client, 5)),
               "output_to_release": delta(stage(client, 5), stage(client, 6)),
               "output_to_display": delta(stage(client, 5), shown),
               "rtt": stats([s.client_end_ns - s.client_start_ns for s in mapping.samples])}
    stages = {"wgc_arrival": stage(host, 19), "handoff": stage(host, 1),
              "encode": stage(host, 4), "send": stage(host, 7), "kernel": kernel,
              "read": first, "complete": complete, "unit": stage(client, 2),
              "output": stage(client, 5), "release": stage(client, 6)}
    reasons = Counter()
    prediction = {}
    for row in rows:
        f, event, value = (int(row[k]) for k in ("frame", "stage", "value"))
        if begin <= int(row["time_ns"]) < end:
            if event == 7:
                reasons[value] += 1
            if event == 22 and value > 0:
                prediction[f] = value
    period = 1e9 / float(meta["requested_fps"])
    gaps = intervals(presents)
    deadlines = [shown[f] - prediction[f] for f in prediction.keys() & shown.keys()]
    incidents = gaps_by_stage(presents, shown, stages, period * 1.5)
    for incident in incidents:
        if incident["after"] in stalls:
            incident["next_frame_packets"] = stalls[incident["after"]]
    result = {"meta": meta, "host": host_meta, "packet": packet, "timing": timings,
            "rate_manifest": rate_manifest(host_meta, meta),
            "format_check": format_check(host_meta, meta),
            "audio_evidence": audio_evidence(host_meta, meta),
            "diagnostics": diagnostics(host,
                                       client, host_rows, rows, mapping, shown, presents,
                                       display["display_refresh_periods_ns"], period, begin, end),
            "batch_requests": packet_bursts(host_rows, client.keys()),
            "codec_outstanding": queue_depth(client, 4, (5,)),
            "renderer_outstanding": queue_depth(client, 5, (6, 7)),
            "display": display, "discard_reasons": reasons,
            "adaptive_matches": len(deadlines),
            "adaptive_over_half_period_late": sum(d > period / 2 for d in deadlines),
            "network": {k: sum(int(row[k]) for row in network) for k in
                        ("sent_packets", "missing_packets", "recovered_data_packets",
                         "sent_frames", "missing_frames")},
            "interval_error": stats([abs(x - period) for x in gaps]),
            "gaps_above_ms": {str(t): sum(x >= t * MS for x in gaps) for t in (25, 33, 50, 100)},
            "excess_ms_over_1_5_period": sum(x - period for x in gaps if x > 1.5 * period) / MS,
            "cadence_incidents": incidents,
            "incidents": gaps_by_stage(presents, shown, stages)}
    if costs:
        result["costs"] = matched_cost(host, client, mapped, first, shown)
    if replay:
        from delivery_replay import analyze
        result["replay"] = analyze(result, presents, shown, stages, display["unobservedSpans"],
                                   clocks, rows, begin, end, period)
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="One run with companion and matching host CSVs")
    parser.add_argument("--replay", action="store_true", help="Add passive clock, deadline and gap analysis")
    args = parser.parse_args()
    print(json.dumps(report(args.directory, replay=args.replay), indent=2))
