"""Build the bounded, run-relative timeline published to the Android benchmark."""
import math
from bisect import bisect_left
import statistics
from collections import defaultdict
from benchmark_incidents import detect_incidents

from trace_report import MAX_SYNC_AGE, ClockMapping, ClockSample, frame_events, read_trace

NS_PER_SECOND = 1_000_000_000


def summarize_values(values):
    values = sorted(values)
    n = len(values)
    result = {"count": n, "avg": statistics.mean(values), "min": values[0], "max": values[-1],
              "stddev": statistics.pstdev(values)}
    for p, label, minimum in ((.50, "p50", 2), (.95, "p95", 20), (.99, "p99", 100),
                              (.999, "p999", 1000), (.9999, "p9999", 10000)):
        result[label] = values[math.ceil(n * p) - 1] if n >= minimum else None
    return result


def find_source_trace(directory, meta, first, last):
    # Managed launch can create a second session ID when the client attaches.
    # Prefer the explicit source owner. Older reports may be matched only when
    # exactly one source trace covers the clock window of the active stream.
    owner = meta.get("source_session", "")
    if owner.isdecimal() and int(owner):
        candidates = [directory / f"host-benchmark-{int(owner) % 8}-source.csv"]
    else:
        candidates = list(directory.glob("host-benchmark-*-source.csv"))
    matches = []
    for path in candidates:
        if not path.is_file():
            continue
        source_meta, rows = read_trace(path)
        if owner.isdecimal() and int(owner) and source_meta.get("session") != owner:
            continue
        times = (int(row["time_ns"]) for row in rows)
        lower = next(times, None)
        if lower is None or not first - 30 * MAX_SYNC_AGE <= lower <= first + MAX_SYNC_AGE:
            continue
        upper = max(times, default=lower)
        if last - MAX_SYNC_AGE <= upper <= last + MAX_SYNC_AGE:
            matches.append(rows)
    return matches[0] if len(matches) == 1 else []


def load_host_trace(host_directory, clock_rows):
    sessions = {row["session"] for row in clock_rows}
    if not host_directory or len(sessions) != 1:
        return {}, [], []
    session = next(iter(sessions))
    if not session.isdecimal():
        return {}, [], []
    first = min(int(row["host_send_ns"]) for row in clock_rows)
    last = max(int(row["host_send_ns"]) for row in clock_rows)
    matches = []
    paths = set(host_directory.glob(f"host-*-{session}.csv")) | set(host_directory.glob("host-benchmark-[0-7].csv"))
    for path in paths:
        meta, rows = read_trace(path)
        if not rows or meta.get("session") != session or meta.get("clock") != "host_steady_ns":
            continue
        low, high = None, None
        for row in rows:
            t = int(row["time_ns"])
            low = t if low is None else min(low, t)
            high = t if high is None else max(high, t)
        # The first clock exchange can happen before video starts and the
        # last can straddle teardown. Require substantial overlap nonetheless.
        if (low is not None and first - MAX_SYNC_AGE <= low <= min(first + MAX_SYNC_AGE, last)
                and max(last - MAX_SYNC_AGE, first) <= high <= last + MAX_SYNC_AGE):
            matches.append((meta, rows, find_source_trace(host_directory, meta, first, last)))
    return matches[0] if len(matches) == 1 else ({}, [], [])


def build_timeline(android, clocks, network_rows, host_directory, display):
    meta, android_rows = read_trace(android)
    _, clock_rows = read_trace(clocks)
    begin, end = (int(meta[k]) for k in ("benchmark_start_ns", "benchmark_end_ns"))
    duration = (end - begin) / NS_PER_SECOND
    client, _ = frame_events(android_rows)
    host_meta, host_rows, source_rows = load_host_trace(host_directory, clock_rows)
    host, _ = frame_events(host_rows, host_trace=True)
    sync = ClockMapping([ClockSample(*(int(row[k]) for k in (
        "client_start_ns", "host_receive_ns", "host_send_ns", "client_end_ns"
    ))) for row in clock_rows])
    groups = defaultdict(list)
    schedule = []
    phase_metrics = {"Presented frames", "Actual presentation intervals", "Frame arrival gaps",
                     "Decoder input to output", "First packet to actual presentation",
                     "Capture to presentation (estimated)", "Encoded video bitrate"}

    def add(group, label, unit, samples):
        points = sorted((t, v) for t, v in samples if begin <= t <= end and math.isfinite(v))
        if not points:
            return
        # Bound the serialized trace while retaining the extremes of busy bins.
        values = summarize_values(v for _, v in points)
        phase_values = {}
        if label in phase_metrics and schedule:
            times = [t for t, _ in points]
            for index, phase in enumerate(schedule):
                first = bisect_left(times, begin + round(phase["start"] * NS_PER_SECOND))
                last = bisect_left(times, begin + round(phase["end"] * NS_PER_SECOND))
                if last > first:
                    phase_values[str(index)] = summarize_values(v for _, v in points[first:last])
        if len(points) > 1800:
            span = math.ceil(len(points) / 900)
            points = sorted(point for i in range(0, len(points), span)
                            for point in (min(points[i:i + span], key=lambda p: p[1]),
                                          max(points[i:i + span], key=lambda p: p[1])))
        groups[group].append({"label": label, "unit": unit, "stats": values, "phaseStats": phase_values,
                              "points": [[round((t - begin) / NS_PER_SECOND, 4), round(v, 4)]
                                         for t, v in points]})

    def rates(group, label, unit, samples):
        bins = defaultdict(float)
        for t, value in samples:
            if t is not None and begin <= t < end:
                bins[(t - begin) // NS_PER_SECOND] += value
        if bins:
            add(group, label, unit, (
                (begin + i * NS_PER_SECOND, bins[i])
                for i in range(int(duration))
            ))

    def times(frames, stage):
        return sorted(events[stage] for events in frames.values() if stage in events)

    def intervals(group, label, timestamps):
        add(group, label, "ms", ((b, (b - a) / 1e6) for a, b in zip(timestamps, timestamps[1:])))

    def latency(group, label, frames, start, finish, map_time=lambda t: t):
        pairs = ((map_time(e[finish]), (e[finish] - e[start]) / 1e6)
                 for e in frames.values() if start in e and finish in e and e[finish] >= e[start])
        add(group, label, "ms", ((t, value) for t, value in pairs if t is not None))

    def host_time(t):
        bounds = sync.bounds_at(t)
        return t + (bounds[0] + bounds[1]) // 2 if bounds is not None else None

    source = defaultdict(list)
    for row in source_rows:
        t = host_time(int(row["time_ns"]))
        if t is not None:
            source[int(row["stage"])].append((t, int(row["value"])))
    source_frames = sorted(t for t, _ in source[13])
    rates("Host", "Source present submissions", "fps", ((t, 1) for t in source_frames))
    add("Host", "Source CPU draw submission", "ms", ((t, value / 1e6) for t, value in source[15]))
    add("Host", "Source Present duration", "ms", ((t, value / 1e6) for t, value in source[16]))
    # Only show transitions observed during the measurement. Older traces have no power events.
    rates("Host", "Display switched off", "events/s", ((t, 1) for t, value in source[17] if value == 0))
    rates("Host", "Display switched on", "events/s", ((t, 1) for t, value in source[17] if value == 1))
    phase_names = ["Static fine detail", "Steady motion", "Independent object motion",
                   "Rapid camera movement", "Variable contrast and detail", "Abrupt scene transitions",
                   "Extreme complexity", "Idle and activity transitions", "Mixed gameplay simulation"]
    boundaries = sorted(source[14])
    for (start, phase), (finish, _) in zip(boundaries, boundaries[1:] + [(end, 0)]):
        lower, upper = max(begin, start), min(end, finish)
        if lower < upper:
            name = phase_names[phase % 16] if host_meta.get("workload") == "dynamic" else host_meta.get("workload", "Unknown").title()
            schedule.append({"start": (lower - begin) / 1e9, "end": (upper - begin) / 1e9,
                             "cycle": phase // 16 + 1, "label": name, "index": len(schedule)})

    for label, stage in (("Capture handoffs", 1), ("Encoded frames", 4), ("Frames sent", 6)):
        rates("Host", label, "fps", ((host_time(t), 1) for t in times(host, stage)))
    if host_rows and host_meta.get("loss") == "0":
        rates("Host", "Encodes without a fresh capture", "fps",
              ((host_time(events[4]), 1) for events in host.values() if 4 in events and 1 not in events))
    rates("Host", "Encoded video bitrate", "Mbps",
          ((host_time(int(row["time_ns"])), int(row["value"]) * 8 / 1e6)
           for row in host_rows if row["stage"] == "4"))
    intervals("Host", "Frame send intervals", sorted(
        t for t in (host_time(t) for t in times(host, 7)) if t is not None))
    for label, first, last in (
        ("WGC callback queue to handoff", 19, 1),
        ("WGC queue to pickup", 19, 20),
        ("Pickup to capture handoff", 20, 1),
        ("Capture timer lateness", 21, 22),
        ("Capture handoff to conversion return", 1, 2),
        ("Capture handoff to encoder", 1, 3),
        ("Encoder call to bitstream", 3, 4),
        ("Bitstream to packetization", 4, 5),
        ("Packetization to first send", 5, 7),
        ("First to last send", 7, 6),
    ):
        latency("Host", label, host, first, last, host_time)
    add("Host", "WGC timestamp minus queue arrival", "ms", (
        (t, (e[18] - e[19]) / 1e6) for e in host.values()
        if 18 in e and 19 in e and (t := host_time(e[19])) is not None
    ))

    for label, stage in (("Capture handoff intervals", 1), ("Encoder output intervals", 4),
                         ("First packet submission intervals", 7), ("Final send-loop intervals", 6)):
        intervals("Cadence", label, sorted(t for t in (host_time(ts) for ts in times(host, stage)) if t is not None))
    intervals("Cadence", "Source submission intervals", source_frames)
    for label, stage in (("First packet arrival intervals", 1), ("Complete frame intervals", 2),
                         ("Decoder output intervals", 5), ("Surface submission intervals", 6)):
        intervals("Cadence", label, times(client, stage))
    transmission = defaultdict(list)
    if "workload_version" in host_meta:
        for row in host_rows:
            stage = int(row["stage"])
            if stage in (4, 6, 8, 9, 10, 11, 12):
                t = host_time(int(row["time_ns"]))
                if t is not None:
                    transmission[stage].append((t, int(row["value"])))
    for label, stage, unit, scale in (
        ("Encoded frame size", 4, "bytes", 1), ("UDP packets per frame", 6, "packets", 1),
        ("Packet batch size requested", 8, "packets", 1), ("Per-packet send fallback size", 9, "packets", 1),
        ("OS send call duration", 10, "ms", 1e-6), ("FEC packets per frame", 11, "packets", 1),
        ("Send errors", 12, "errors", 1),
    ):
        add("Transmission", label, unit, ((t, value * scale) for t, value in transmission[stage]))
    if "configured_bitrate_kbps" in meta:
        value = int(meta["configured_bitrate_kbps"]) / 1000
        add("Transmission", "Configured bitrate", "Mbps", [(begin, value), (end, value)])
    if "bitrate_kbps" in host_meta:
        value = int(host_meta["bitrate_kbps"]) / 1000
        add("Transmission", "Host encoder target", "Mbps", [(begin, value), (end, value)])
    add("Connection", "Reported display refresh", "Hz",
        ((int(row["time_ns"]), int(row["value"]) / 1000) for row in android_rows if row["stage"] == "20"))

    intervals("Network", "Frame arrival gaps", times(client, 2))
    latency("Network", "First packet to complete frame", client, 1, 2)
    add("Network", "Clock-probe round trip", "ms", (
        (sample.client_end_ns, (sample.client_end_ns - sample.client_start_ns -
                               (sample.host_send_ns - sample.host_receive_ns)) / 1e6)
        for sample in sync.samples
    ))
    estimated_transfer = []
    clock_uncertainty = []
    for frame, events in host.items():
        arrival = client.get(frame, {}).get(1)
        bounds = sync.bounds_at(events[7]) if 7 in events else None
        if arrival is not None and bounds is not None:
            sent = events[7] + (bounds[0] + bounds[1]) // 2
            if sent <= arrival:
                estimated_transfer.append((arrival, (arrival - sent) / 1e6))
                clock_uncertainty.append((arrival, (bounds[1] - bounds[0]) / 2e6))
    add("Network", "Host send to first packet (estimated)", "ms", estimated_transfer)
    add("Network", "Host clock alignment uncertainty", "ms", clock_uncertainty)
    for label, unit, numerator, denominator in (
        ("Pre-FEC packet loss", "%", "missing_packets", "sent_packets"),
        ("Unrecovered frame loss", "%", "missing_frames", "sent_frames"),
        ("Lost data packets recovered", "%", "recovered_data_packets", "missing_data_packets"),
        ("Missing UDP packets per sample", "packets", "missing_packets", None),
        ("Unrecovered frames per sample", "frames", "missing_frames", None),
        ("Recovered data packets per sample", "packets", "recovered_data_packets", None),
    ):
        add("Network", label, unit, (
            (int(row["client_last_response_ns"]), int(row[numerator]) *
             (100 / int(row[denominator]) if denominator else 1))
            for row in network_rows if denominator is None or int(row[denominator]) > 0
        ))

    for label, stage in (("Received frames", 2), ("Decoded frames", 5),
                         ("Surface submissions", 6), ("Renderer discards", 7), ("Surface feedback", 8)):
        rates("Client", label, "fps", ((t, 1) for t in times(client, stage)))
    for label, first, last in (
        ("Complete frame to JNI handoff", 2, 3),
        ("JNI handoff to decoder input", 3, 4),
        ("Decoder input to output", 4, 5),
        ("Decoder output to surface submission", 5, 6),
        ("Surface submission to feedback", 6, 8),
        ("First packet to surface feedback", 1, 8),
    ):
        latency("Client", label, client, first, last)
    intervals("Client", "Surface feedback intervals", times(client, 8))

    for code, label in ((22, "Selected presentation lead"), (23, "Deadline slack at submission")):
        add("Client", label, "ms", (
            (client[f][6], (int(row["value"]) - client[f][6]) / 1e6)
            for row in android_rows if int(row["stage"]) == code and int(row["value"]) > 0
            and 6 in client.get(f := int(row["frame"]), {})
        ))
    presentations = display.get("presentations", [])
    matches = display.get("matchedPresentations", {})
    if matches:
        rates("Display", "Presented frames", "fps", ((t, 1) for t in sorted(matches.values())))
        intervals("Display", "Actual presentation intervals", presentations)
        for label, stage in (("First packet to actual presentation", 1),
                             ("Complete frame to presentation", 2),
                             ("Surface submission to presentation", 6)):
            add("Display", label, "ms", (
                (t, (t - client[frame][stage]) / 1e6)
                for frame, t in matches.items() if stage in client[frame] and t >= client[frame][stage]
            ))
        if display["estimated_repeated_refreshes"] is not None:
            period = display["display_refresh_periods_ns"][0]
            rates("Display", "Estimated repeated refreshes", "refreshes/s",
                  ((b, max(0, round((b - a) / period) - 1)) for a, b in zip(presentations, presentations[1:])))

    stages = {
        "Source generation stall": source_frames,
        "Capture stall": sorted(t for t in (host_time(ts) for ts in times(host, 1)) if t is not None),
        "Encoder stall": sorted(t for t in (host_time(ts) for ts in times(host, 4)) if t is not None),
        "Host transmission interruption": sorted(t for t in (host_time(ts) for ts in times(host, 7)) if t is not None),
        "Network delivery interruption": times(client, 1),
        "Frame assembly interruption": times(client, 2),
        "Decoder stall": times(client, 5),
        "Renderer or surface submission interruption": times(client, 6),
    }
    excluded = display.get("unobservedSpans", [])
    fps = float(meta.get("requested_fps", 60))
    incidents = detect_incidents(presentations, begin, fps, stages, schedule, excluded,
                                 {t: frame for frame, t in matches.items()}) if matches else []
    if matches and host:
        estimates = ((t, (t - mapped) / 1e6) for frame, t in matches.items()
                     if 1 in host.get(frame, {}) and (mapped := host_time(host[frame][1])) is not None
                     and t >= mapped)
        add("Display", "Capture to presentation (estimated)", "ms", estimates)
        add("Display", "Callback queue to presentation (estimated)", "ms", (
            (t, (t - mapped) / 1e6) for frame, t in matches.items()
            if 19 in host.get(frame, {}) and (mapped := host_time(host[frame][19])) is not None
        ))
        add("Display", "WGC timestamp to presentation (estimated)", "ms", (
            (t, (t - mapped) / 1e6) for frame, t in matches.items()
            if 18 in host.get(frame, {}) and (mapped := host_time(host[frame][18])) is not None
        ))
    return {"schema": 2, "duration": duration, "targetFps": fps, "groups": dict(groups),
            "incidents": incidents[:300], "incidentCount": len(incidents),
            "freezeCount": sum(event["durationMs"] >= 100 for event in incidents),
            "interruptionMs": sum(event["durationMs"] for event in incidents),
            "worstFreezeMs": max((event["durationMs"] for event in incidents if event["durationMs"] >= 100), default=0),
            "phases": schedule, "onsetUncertain": bool(excluded),
            "hostClockAligned": bool(groups.get("Host")), "presentationMatched": bool(matches),
            "workloadConfig": {key: int(host_meta[name]) for key, name in (
                ("workloadVersion", "workload_version"), ("workloadSeed", "workload_seed"))
                if name in host_meta}}
