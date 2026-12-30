"""Build the bounded, run-relative timeline published to the Android benchmark."""
import math
import statistics
from collections import defaultdict

from trace_report import MAX_SYNC_AGE, ClockMapping, ClockSample, frame_events, read_trace

NS_PER_SECOND = 1_000_000_000


def summarize_values(values):
    values = sorted(values)
    return {
        "avg": statistics.mean(values),
        "min": values[0],
        "max": values[-1],
        "p95": values[math.ceil(len(values) * .95) - 1] if len(values) >= 20 else None,
        "p99": values[math.ceil(len(values) * .99) - 1] if len(values) >= 100 else None,
    }


def load_host_trace(host_directory, clock_rows):
    sessions = {row["session"] for row in clock_rows}
    if not host_directory or len(sessions) != 1:
        return []
    session = next(iter(sessions))
    if not session.isdecimal():
        return []
    first = min(int(row["host_send_ns"]) for row in clock_rows)
    last = max(int(row["host_send_ns"]) for row in clock_rows)
    matches = []
    paths = set(host_directory.glob(f"host-*-{session}.csv")) | set(host_directory.glob("host-benchmark-*.csv"))
    for path in paths:
        meta, rows = read_trace(path)
        if not rows or meta.get("session") != session or meta.get("clock") != "host_steady_ns":
            continue
        times = [int(row["time_ns"]) for row in rows]
        # The first clock exchange can happen before video starts and the
        # last can straddle teardown. Require substantial overlap nonetheless.
        if (first - MAX_SYNC_AGE <= min(times) <= min(first + MAX_SYNC_AGE, last)
                and max(last - MAX_SYNC_AGE, first) <= max(times) <= last + MAX_SYNC_AGE):
            matches.append(rows)
    return matches[0] if len(matches) == 1 else []


def build_timeline(android, clocks, network_rows, host_directory, display):
    meta, android_rows = read_trace(android)
    _, clock_rows = read_trace(clocks)
    begin, end = (int(meta[k]) for k in ("benchmark_start_ns", "benchmark_end_ns"))
    duration = (end - begin) / NS_PER_SECOND
    client, _ = frame_events(android_rows)
    host_rows = load_host_trace(host_directory, clock_rows)
    host, _ = frame_events(host_rows)
    sync = ClockMapping([ClockSample(*(int(row[k]) for k in (
        "client_start_ns", "host_receive_ns", "host_send_ns", "client_end_ns"
    ))) for row in clock_rows])
    groups = defaultdict(list)

    def add(group, label, unit, samples):
        points = sorted((t, v) for t, v in samples if begin <= t <= end and math.isfinite(v))
        if not points:
            return
        # Bound the serialized trace while retaining the extremes of busy bins.
        values = summarize_values(v for _, v in points)
        if len(points) > 4096:
            span = math.ceil(len(points) / 2048)
            points = sorted(point for i in range(0, len(points), span)
                            for point in (min(points[i:i + span], key=lambda p: p[1]),
                                          max(points[i:i + span], key=lambda p: p[1])))
        groups[group].append({"label": label, "unit": unit, "stats": values,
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

    for label, stage in (("Capture handoffs", 1), ("Encoded frames", 4), ("Frames sent", 6)):
        rates("Host", label, "fps", ((host_time(t), 1) for t in times(host, stage)))
    rates("Host", "Encoded video bitrate", "Mbps",
          ((host_time(int(row["time_ns"])), int(row["value"]) * 8 / 1e6)
           for row in host_rows if row["stage"] == "4"))
    intervals("Host", "Frame send intervals", sorted(
        t for t in (host_time(t) for t in times(host, 7)) if t is not None))
    for label, first, last in (
        ("Capture handoff to conversion return", 1, 2),
        ("Capture handoff to encoder", 1, 3),
        ("Encoder call to bitstream", 3, 4),
        ("Bitstream to packetization", 4, 5),
        ("Packetization to first send", 5, 7),
        ("First to last send", 7, 6),
    ):
        latency("Host", label, host, first, last, host_time)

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

    return {"duration": duration, "groups": dict(groups),
            "hostClockAligned": bool(groups.get("Host")), "presentationMatched": bool(matches)}
