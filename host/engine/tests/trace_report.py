"""Report correlated measurements from a single EchoStream host/Android session."""
import argparse
import bisect
import csv
from dataclasses import dataclass
import json
import math
from pathlib import Path
import statistics

from rate_manifest import format_check, rate_manifest
from audio_evidence import audio_evidence

NS_PER_MS = 1_000_000
MAX_SYNC_AGE = 5_000_000_000
MAX_EXCHANGE = 250_000_000
# Conservative short-run bound for the difference between the monotonic clocks.
DRIFT_PPM_LIMIT = 500


@dataclass(frozen=True)
class ClockSample:
    client_start_ns: int
    host_receive_ns: int
    host_send_ns: int
    client_end_ns: int

    @property
    def host_midpoint(self):
        return (self.host_receive_ns + self.host_send_ns) // 2

    def bounds(self):
        return (self.client_start_ns - self.host_receive_ns,
                self.client_end_ns - self.host_send_ns)

    def valid(self):
        low, high = self.bounds()
        return (0 <= self.host_send_ns - self.host_receive_ns
                and 0 <= self.client_end_ns - self.client_start_ns <= MAX_EXCHANGE
                and low <= high)


class ClockMapping:
    def __init__(self, samples):
        self.samples = sorted((s for s in samples if s.valid()), key=lambda s: s.host_midpoint)
        self.times = [s.host_midpoint for s in self.samples]

    def bounds_at(self, host_time):
        start = bisect.bisect_left(self.times, host_time - MAX_SYNC_AGE)
        end = bisect.bisect_right(self.times, host_time + MAX_SYNC_AGE)
        if end - start < 2:
            return None
        bounds = []
        for sample in self.samples[start:end]:
            distance = max(abs(host_time - sample.host_receive_ns),
                           abs(host_time - sample.host_send_ns))
            allowance = (distance * DRIFT_PPM_LIMIT + 999_999) // 1_000_000
            low, high = sample.bounds()
            bounds.append((low - allowance, high + allowance))
        lower = max(bound[0] for bound in bounds)
        upper = min(bound[1] for bound in bounds)
        # Inconsistent causal bounds can indicate suspend or a clock discontinuity.
        return (lower, upper) if lower <= upper else None

    def drift_ppm(self):
        if len(self.samples) < 4 or self.times[-1] - self.times[0] < 10_000_000_000:
            return None
        first = self.bounds_at(self.times[0])
        last = self.bounds_at(self.times[-1])
        if first is None or last is None:
            return None
        span = self.times[-1] - self.times[0]
        return {"lower": (last[0] - first[1]) * 1_000_000 / span,
                "upper": (last[1] - first[0]) * 1_000_000 / span}


class TraceRows:
    """Reopen large traces when iterated instead of retaining millions of CSV dictionaries."""
    def __init__(self, path):
        self.path = path

    def __iter__(self):
        with self.path.open(newline="", encoding="utf-8") as stream:
            next(stream)
            yield from csv.DictReader(stream)


def read_trace(path):
    with path.open(newline="", encoding="utf-8") as stream:
        metadata = {}
        rate_error = False
        audio_error = False
        for segment in stream.readline().strip().removeprefix("# ").split(","):
            name, sep, value = segment.partition("=")
            if name.startswith("audio_"):
                audio_error |= not sep or name in metadata
            if name.startswith("rate_") or name in ("bitrate_kbps", "configured_bitrate_kbps",
                                                   "framerate", "clock", "session", "video_format",
                                                   "width", "height", "codec"):
                rate_error |= not sep or name in metadata
            if sep:
                metadata[name] = value
        if rate_error:
            metadata["_rate_header_error"] = "1"
        if audio_error:
            metadata["_audio_header_error"] = "1"
        return metadata, TraceRows(path) if path.stat().st_size >= (16 << 20) else list(csv.DictReader(stream))


def frame_events(rows, *, host_trace=False):
    frames = {}
    duplicates = 0
    for row in rows:
        stage, time = int(row["stage"]), int(row["time_ns"])
        # Host rejection/packet timing and client texture acquisition have
        # identities distinct from a frame's single timing sample per stage.
        if stage == 10 or (stage == 20 and not host_trace) or (host_trace and stage in (23, 24, 25, 26)):
            continue
        events = frames.setdefault(int(row["frame"]), {})
        if stage in events:
            duplicates += 1
            # Render feedback can repeat. The first feedback is the latency endpoint.
            time = min(time, events[stage])
        events[stage] = time
    return frames, duplicates


def stats(values):
    count = len(values)
    if not count:
        return {"count": 0}
    values = sorted(values)
    result = {"count": count, "min_ms": values[0] / NS_PER_MS,
              "max_ms": values[-1] / NS_PER_MS,
              "mean_ms": statistics.mean(values) / NS_PER_MS,
              "stddev_ms": statistics.pstdev(values) / NS_PER_MS}
    for percentile in (50, 90, 95, 99, 99.9, 99.99):
        enough = count >= math.ceil(100 / round(100 - percentile, 2))
        result[f"p{percentile}_ms"] = (values[math.ceil(count * percentile / 100) - 1]
                                       / NS_PER_MS if enough else None)
    return result


def local_metric(frames, start, end):
    return stats([events[end] - events[start] for events in frames.values()
                  if start in events and end in events and events[end] >= events[start]])


def feedback_intervals(frames):
    times = sorted(events[8] for events in frames.values() if 8 in events)
    return stats([later - earlier for earlier, later in zip(times, times[1:])])


def cross_metric(host, client, mapping, start, end):
    estimates, uncertainty = [], []
    missing_sync = inconsistent = 0
    for frame, host_events in host.items():
        client_events = client.get(frame, {})
        if start not in host_events or end not in client_events:
            continue
        host_time = host_events[start]
        bounds = mapping.bounds_at(host_time)
        if bounds is None:
            missing_sync += 1
            continue
        low, high = bounds
        midpoint = (low + high) // 2
        estimate = client_events[end] - host_time - midpoint
        radius = max(high - midpoint, midpoint - low)
        if estimate + radius < 0:
            inconsistent += 1
            continue
        estimates.append(estimate)
        uncertainty.append(radius)
    return {"estimate": stats(estimates), "clock_uncertainty": stats(uncertainty),
            "missing_clock_mapping": missing_sync, "inconsistent_pairs": inconsistent}


def report(host_path, client_path, clock_path):
    host_meta, host_rows = read_trace(host_path)
    client_meta, client_rows = read_trace(client_path)
    clock_meta, clock_rows = read_trace(clock_path)
    if host_meta.get("clock") != "host_steady_ns" or client_meta.get("clock") != "android_monotonic_ns":
        raise ValueError("Unexpected trace clock domain")
    if clock_meta.get("schema") != "1" or client_meta.get("schema") != "1":
        raise ValueError("Unsupported trace version")
    session = host_meta["session"]
    sessions = {row["session"] for row in clock_rows}
    if sessions and sessions != {session}:
        raise ValueError("Clock samples do not identify this single host session")
    sync = ClockMapping([
        ClockSample(*(int(row[field]) for field in
                      ("client_start_ns", "host_receive_ns", "host_send_ns", "client_end_ns")))
        for row in clock_rows
    ])
    if sync.times and host_rows:
        host_times = [int(row["time_ns"]) for row in host_rows]
        if sync.times[-1] < min(host_times) - MAX_SYNC_AGE or sync.times[0] > max(host_times) + MAX_SYNC_AGE:
            raise ValueError("Clock samples fall outside this host trace's monotonic time range")
    host, host_dupes = frame_events(host_rows, host_trace=True)
    client, client_dupes = frame_events(client_rows)
    return {
        "host": host_meta, "android": client_meta, "clock": clock_meta,
        "rate_manifest": rate_manifest(host_meta, client_meta),
        "format_check": format_check(host_meta, client_meta),
        "audio_evidence": audio_evidence(host_meta, client_meta),
        "clock_valid_samples": len(sync.samples), "clock_offset_drift_interval_ppm": sync.drift_ppm(),
        "host_frames": len(host), "android_frames": len(client),
        "same_frame_identities": len(host.keys() & client.keys()) if sync.samples else None,
        "host_duplicate_stages": host_dupes, "android_duplicate_stages": client_dupes,
        "surface_release_without_render": sum(7 in events for events in client.values()),
        "render_feedback_frames": sum(8 in events for events in client.values()),
        "host_capture_handoff_to_encoder": local_metric(host, 1, 3),
        "host_encoder_call_to_bitstream": local_metric(host, 3, 4),
        "host_bitstream_to_first_send": local_metric(host, 4, 7),
        "client_first_packet_to_decode_unit": local_metric(client, 1, 2),
        "client_decode_unit_to_jni_submission": local_metric(client, 2, 3),
        "client_jni_submission_to_codec_input": local_metric(client, 3, 4),
        "client_codec_input_to_output": local_metric(client, 4, 5),
        "client_codec_output_to_surface_release": local_metric(client, 5, 6),
        "client_surface_release_to_render_feedback": local_metric(client, 6, 8),
        "client_first_packet_to_render_feedback": local_metric(client, 1, 8),
        "client_render_feedback_intervals": feedback_intervals(client),
        "host_first_send_to_first_packet": cross_metric(host, client, sync, 7, 1),
        "host_encoder_call_to_render_feedback": cross_metric(host, client, sync, 3, 8),
        "host_capture_handoff_to_render_feedback": cross_metric(host, client, sync, 1, 8),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", type=Path)
    parser.add_argument("android", type=Path)
    parser.add_argument("clock", type=Path)
    args = parser.parse_args()
    print(json.dumps(report(args.host, args.android, args.clock), indent=2))


if __name__ == "__main__":
    main()
