"""Correlate a Cyberpunk result with the companion's video capture."""
import ctypes
import json
from pathlib import Path
import time

from game_profile import graphics
from trace_report import ClockMapping, ClockSample, read_trace


def results_directory():
    documents = ctypes.create_unicode_buffer(32768)
    if ctypes.windll.shell32.SHGetFolderPathW(None, 5, None, 0, documents) != 0:
        raise ValueError("Windows Documents directory is unavailable")
    return Path(documents.value) / "CD Projekt Red/Cyberpunk 2077/benchmarkResults"


def scene_window(meta, clocks, results, wall_minus_host):
    mapping = ClockMapping([ClockSample(*(int(row[k]) for k in (
        "client_start_ns", "host_receive_ns", "host_send_ns", "client_end_ns"))) for row in clocks])
    capture_begin, capture_end = (int(meta[k]) for k in ("benchmark_start_ns", "benchmark_end_ns"))
    candidates = []
    for path in results.glob("*/summary.json"):
        host_end = path.stat().st_mtime_ns - wall_minus_host
        bounds = mapping.bounds_at(host_end)
        if bounds is None or not path.with_name("frames.csv").is_file():
            continue
        end = host_end + sum(bounds) // 2
        if not capture_begin < end <= capture_end + 2_000_000_000:
            continue
        data = json.loads(path.read_text(encoding="utf-8-sig"))["Data"]
        duration = float(data["time"])
        if 0 < duration <= 180:
            candidates.append((end - round(duration * 1e9), end, bounds, path, data))
    if len(candidates) != 1:
        raise ValueError("Could not associate exactly one Cyberpunk result with the video capture")
    begin, end, bounds, path, data = candidates[0]
    if begin < capture_begin:
        raise ValueError("Capture began after the estimated start of the Cyberpunk scene")
    return begin, min(end, capture_end), {
        "gameRun": path.parent.name,
        "gameSeconds": data["time"],
        "gameAverageFps": data["averageFps"],
        "gameFpsCap": data["fpsClamp"],
        "gameFrameGenerationType": data["frameGenerationType"],
        "gameGraphics": graphics(data),
        "clockHalfWidthMs": (bounds[1] - bounds[0]) / 2e6,
        "capturePrerollSeconds": (begin - capture_begin) / 1e9,
        "resultAfterCaptureSeconds": (end - capture_end) / 1e9,
        "method": "Estimated from summary write time and reported scene duration",
    }


def align_trace(trace, clock):
    meta, _ = read_trace(trace)
    _, clocks = read_trace(clock)
    before = time.monotonic_ns()
    wall = time.time_ns()
    after = time.monotonic_ns()
    begin, end, info = scene_window(meta, clocks, results_directory(), wall - (before + after) // 2)
    full = trace.with_name(trace.stem + "-full.csv")
    contents = trace.read_text(encoding="utf-8")
    header, records = contents.split("\n", 1)
    updates = {"benchmark_start_ns": begin, "benchmark_end_ns": end}
    fields = []
    for part in header.split(","):
        key = part.partition("=")[0]
        fields.append(f"{key}={updates[key]}" if key in updates else part)
    temporary = trace.with_suffix(".scene.tmp")
    temporary.write_text(",".join(fields) + "\n" + records, encoding="utf-8")
    trace.replace(full)
    temporary.replace(trace)
    trace.with_name(trace.stem + "-game.json").write_text(json.dumps(info, indent=2), encoding="utf-8")
    return info
