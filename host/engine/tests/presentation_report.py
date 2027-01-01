"""Capture Android presentation timing over ADB and correlate benchmark video frames."""
import argparse
import math
import os
import json
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import time

from trace_report import read_trace, stats
from benchmark_timeline import build_timeline


PENDING = (1 << 63) - 1
PHONE_TRACE_DIR = "/sdcard/Android/data/com.echostream.client/files/performance"


def surface_layers(dump, renderer):
    layers = []
    for line in dump.splitlines():
        if "com.echostream.client" not in line:
            continue
        name = re.sub(r"^RequestedLayerState\{|\s+parentId=.*$|\}$", "", line.strip())
        if renderer == "surface_view":
            if "SurfaceView[" not in name or "(BLAST)" not in name:
                continue
        elif any(token in name for token in ("InputSink", "ActivityRecord", "Background for", "Bounds for",
                                              "animation-leash")):
            continue
        elif "SurfaceView[" in name and "(BLAST)" not in name:
            continue
        layers.append(name)
    return sorted(layers, key=lambda name: ("(BLAST)" in name,
                                           int(name.rsplit("#", 1)[-1]) if name.rsplit("#", 1)[-1].isdigit() else 0),
                  reverse=True)


def read_latency(output):
    lines = output.strip().splitlines()
    if not lines or not lines[0].strip().isdigit():
        return None, []
    rows = []
    for line in lines[1:]:
        parts = line.split()
        if len(parts) == 3 and all(part.isdigit() for part in parts):
            desired, presented, ready = map(int, parts)
            if 0 < presented < PENDING:
                rows.append((desired, presented, ready))
    return int(lines[0]), rows


def measure(adb, serial, renderer, seconds, finished=None, progress=None):
    def shell(command):
        return subprocess.run([adb, "-s", serial, "shell", command], capture_output=True,
                              text=True, encoding="utf-8", errors="replace", timeout=4).stdout

    samples = []
    deadline = time.monotonic() + seconds
    layer = None
    discovery = 0
    failures = 0
    last_present = {}
    next_check = 0
    next_progress = 0
    while time.monotonic() < deadline:
        started = time.monotonic()
        try:
            if not layer or started >= discovery:
                names = surface_layers(shell("dumpsys SurfaceFlinger --list"), renderer)
                discovery = started + 3
            else:
                names = [layer]
            layer = None
            for name in names:
                period, frames = read_latency(shell("dumpsys SurfaceFlinger --latency " + shlex.quote(name)))
                if frames and frames[-1][1] > last_present.get(name, 0):
                    layer = name
                    previous = last_present.get(name, 0)
                    last_present[name] = frames[-1][1]
                    # Retain a single overlap marker to distinguish real gaps from a full history ring.
                    boundary = [row for row in frames if row[1] == previous]
                    unique = [row for row in frames if row[1] > previous]
                    samples.append({"layer": name, "period_ns": period, "frames": boundary + unique,
                                    "history_count": len(frames)})
                    if progress is not None and started >= next_progress:
                        progress(period, frames)
                        next_progress = started + 4
                    break
        except subprocess.TimeoutExpired:
            failures += 1
        if finished is not None and started >= next_check:
            if finished():
                break
            next_check = started + 2
        time.sleep(max(0, 0.48 - (time.monotonic() - started)))
    return {"renderer": renderer, "samples": samples, "adb_timeouts": failures}


def observed_repeats(presentations, period):
    gaps = [b - a for a, b in zip(presentations, presentations[1:])]
    return repeat_slots(gaps, period)


def repeat_slots(gaps, period):
    if not period or not gaps:
        return None
    refreshes = [max(1, round(gap / period)) for gap in gaps]
    off_cadence = [gap for gap, slots in zip(gaps, refreshes)
                   if abs(gap - slots * period) > period / 4]
    if len(off_cadence) > len(gaps) * 0.02:
        return None
    return sum(slots - 1 for slots in refreshes)


def summarize(android, snapshots, details=False):
    metadata, rows = read_trace(android)
    begin = int(metadata["benchmark_start_ns"])
    end = int(metadata["benchmark_end_ns"])
    renderer = metadata["renderer"]
    if snapshots["renderer"] != renderer:
        raise ValueError("The compositor capture uses a different renderer")
    layer_times = {}
    periods = set()
    previous_present = {}
    snapshot_boundaries = []
    unobserved_spans = []
    for snapshot in snapshots["samples"]:
        layer = snapshot["layer"]
        usable = [row for row in snapshot["frames"] if begin <= row[1] <= end]
        if usable:
            periods.add(snapshot["period_ns"])
            first, last = min(row[1] for row in usable), max(row[1] for row in usable)
            if layer in previous_present and first > previous_present[layer]:
                snapshot_boundaries.append(first - previous_present[layer])
                if snapshot.get("history_count", 128) >= 120 and first - previous_present[layer] > 1.5 * snapshot["period_ns"]:
                    unobserved_spans.append((previous_present[layer], first))
            previous_present[layer] = max(last, previous_present.get(layer, 0))
            layer_times.setdefault(layer, set()).update((desired, present) for desired, present, _ in usable)
    events = set().union(*layer_times.values())
    latest_by_present = {}
    for desired, present in events:
        latest_by_present[present] = max(desired, latest_by_present.get(present, 0))
    presents = sorted(latest_by_present)
    gaps = [b - a for a, b in zip(presents, presents[1:])]
    frame_stage = {}
    desired_lookup = {}
    for row in rows:
        frame, stage = int(row["frame"]), int(row["stage"])
        timestamp, value = int(row["time_ns"]), int(row["value"])
        frame_stage.setdefault(frame, {}).setdefault(stage, timestamp)
        if stage == 6 and value > 0 and renderer == "surface_view":
            if value in desired_lookup:
                desired_lookup[value] = None
            else:
                desired_lookup[value] = frame
    shown = {}
    for present in presents:
        # The codec queues sequentially. Of several buffers attributed to
        # one layer's display update, only its final buffer can be visible.
        desired = latest_by_present[present]
        frame = desired_lookup.get(desired)
        if frame is not None and frame_stage[frame][6] <= present:
            shown.setdefault(frame, present)
    matches = len(shown)
    complete = len(presents) > 1 and matches / len(presents) >= 0.95
    duration = (presents[-1] - presents[0]) / 1e9 if len(presents) >= 2 else 0
    period = next(iter(periods)) if len(periods) == 1 else None
    unobserved_slots = repeat_slots(snapshot_boundaries, period) if snapshot_boundaries else 0
    # Apply the slot model only at a verified fixed cadence that does not require
    # intentional repeats because the stream is slower than the display.
    repeat = None
    if complete and period and 1e9 / period <= float(metadata["requested_fps"]) + 1:
        repeat = observed_repeats(presents, period)
    repeat_bounds = None
    if repeat is not None and unobserved_slots is not None:
        repeat_bounds = [max(0, repeat - unobserved_slots), repeat]

    # Use the same observed interval for every stage so rates can be compared.
    stage_rates = {}
    for stage, name in ((2, "received"), (5, "decoder_output"),
                        (6, "surface_submission"), (8, "surface_feedback")):
        count = sum(presents[0] <= stages[stage] < presents[-1]
                    for stages in frame_stage.values() if stage in stages) if duration else 0
        stage_rates[name] = count / duration if count else None

    def elapsed(stage):
        return stats([present - frame_stage[frame][stage] for frame, present in shown.items()
                      if stage in frame_stage[frame] and present >= frame_stage[frame][stage]])

    missing = None
    received_never_shown_pct = None
    if complete and periods and min(periods) > 0:
        # Leave a boundary margin so frames accepted just before shutdown are
        # not marked missing while they are still queued.
        margin = 100_000_000
        eligible = {frame for frame, stages in frame_stage.items()
                    if 2 in stages and presents[0] + margin <= stages[2] <= presents[-1] - margin}
        observed_missing = len(eligible - shown.keys())
        # Missing video identities do not require a fixed screen cadence.
        # Bound holes conservatively using the shortest observed refresh and
        # allow every unmatched compositor update to be an eligible frame.
        unseen_updates = sum(max(0, math.ceil(gap / min(periods) - 0.25) - 1)
                             for gap in snapshot_boundaries)
        unknown = unseen_updates + len(presents) - matches
        missing = [max(0, observed_missing - unknown), observed_missing]
        if eligible:
            received_never_shown_pct = [100 * count / len(eligible) for count in missing]

    report = {
        "renderer": renderer,
        "display_refresh_periods_ns": sorted(periods),
        "observed_seconds": duration,
        "observed_compositor_updates": len(presents),
        "presentation_coverage": min(1.0, max(0.0, duration - sum(
            (b - a) / 1e9 for a, b in set(unobserved_spans))) / ((end - begin) / 1e9)) if end > begin else 0,
        "presentation_layer_count": len(layer_times),
        "matched_video_frames": matches,
        "observed_presented_fps": (len(presents) - 1) / duration if complete else None,
        "observed_window_stage_fps": stage_rates,
        "coalesced_buffer_records": len(events) - len(presents),
        "possibly_unobserved_refresh_slots": unobserved_slots,
        "adb_timeouts": snapshots.get("adb_timeouts", 0),
        "trace_events_dropped": int(metadata["dropped"]),
        "compositor_intervals": stats(gaps),
        "first_packet_to_present": elapsed(1),
        "assembled_frame_to_present": elapsed(2),
        "surface_submission_to_present": elapsed(6),
        "estimated_repeated_refreshes": repeat_bounds,
        "estimated_repeated_refreshes_per_minute":
            [count * 60 / duration for count in repeat_bounds] if repeat_bounds is not None else None,
        "assembled_frames_without_observed_presentation": missing,
        "received_frames_never_shown_pct": received_never_shown_pct,
    }
    if details:
        report["unobservedSpans"] = unobserved_spans
        report["presentations"] = presents
        report["matchedPresentations"] = shown if complete else {}
    return report


def phone_frame_traces(adb, serial):
    command = f"if [ -d {PHONE_TRACE_DIR} ]; then ls -1 {PHONE_TRACE_DIR}; fi"
    result = subprocess.run([adb, "-s", serial, "shell", command], check=True,
                            capture_output=True, text=True, timeout=10)
    return {name for name in result.stdout.splitlines()
            if re.fullmatch(r"android-[0-9]{1,19}\.csv", name)}


def phone_report_payload(run_id, report):
    presentation = report["first_packet_to_present"]
    if (not re.fullmatch(r"[0-9]{1,19}", run_id)
            or report["renderer"] != "surface_view" or report["observed_presented_fps"] is None
            or presentation.get("p95_ms") is None or presentation["count"] < 20):
        raise ValueError("The capture did not match enough SurfaceView frames to publish a presentation P95.")
    return {
        "schema": 1,
        "runId": run_id,
        "firstPacketToPresentP95": presentation["p95_ms"],
        "samples": presentation["count"],
        "receivedNeverShownPct": report["received_frames_never_shown_pct"],
    }


def publish_benchmark(adb, serial, output, snapshots, before, host_traces=None, expected=None):
    deadline = time.monotonic() + 15
    while True:
        new = phone_frame_traces(adb, serial) - before
        if expected is not None:
            new &= {f"android-{expected}.csv"}
        if new:
            break
        if time.monotonic() >= deadline:
            raise ValueError("No completed Android benchmark trace appeared.")
        time.sleep(1)
    if len(new) != 1:
        raise ValueError("More than one benchmark trace appeared. Capture one benchmark at a time.")
    name = new.pop()
    trace = output.with_name(f"{output.stem}-{name}")
    subprocess.run([adb, "-s", serial, "pull", f"{PHONE_TRACE_DIR}/{name}", str(trace)],
                   check=True, timeout=15)
    metadata, _ = read_trace(trace)
    run_id = metadata.get("run_id", "")
    if name != f"android-{run_id}.csv":
        raise ValueError("The Android trace filename and run ID do not match.")
    clock = trace.with_name(trace.stem + "-clock.csv")
    network = trace.with_name(trace.stem + "-network.csv")
    for path, suffix in ((clock, "-clock.csv"), (network, "-network.csv")):
        subprocess.run([adb, "-s", serial, "pull", f"{PHONE_TRACE_DIR}/android-{run_id}{suffix}", str(path)],
                       check=True, timeout=15)
    # Optional on older clients. An unavailable sidecar must not lose the report.
    try:
        subprocess.run([adb, "-s", serial, "pull", f"{PHONE_TRACE_DIR}/android-{run_id}-rx.bin",
                        str(trace.with_name(trace.stem + "-rx.bin"))], timeout=60)
    except subprocess.TimeoutExpired:
        print("Packet trace pull timed out", flush=True)
    _, network_rows = read_trace(network)
    game = None
    if metadata.get("requested_workload") == "cyberpunk":
        from cyberpunk_window import align_trace
        try:
            game = align_trace(trace, clock)
            scene_meta, _ = read_trace(trace)
            begin, end = (int(scene_meta[key]) for key in ("benchmark_start_ns", "benchmark_end_ns"))
            network_rows = [row for row in network_rows if begin <= int(row["client_first_request_ns"])
                            <= int(row["client_last_response_ns"]) <= end]
        except (OSError, ValueError, KeyError) as error:
            game = {"alignmentUnavailable": str(error)}
    try:
        report = summarize(trace, snapshots, details=True)
    except ValueError as error:
        # The rest of the benchmark is useful even when the layer was replaced.
        report = {"renderer": metadata["renderer"], "first_packet_to_present": {"count": 0},
                  "observed_presented_fps": None, "presentation_unavailable": str(error)}
    for key in ("ultra_low_latency", "qti_low_latency_hint"):
        if metadata.get(key) in {"true", "false"}:
            report[key] = metadata[key] == "true"
    timeline = build_timeline(trace, clock, network_rows, host_traces, report)
    if game is not None:
        report["gameBenchmark"] = game
    report.pop("presentations", None)
    report.pop("unobservedSpans", None)
    report.pop("matchedPresentations", None)
    report["timeline"] = timeline
    output.with_name(f"{output.stem}-report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    try:
        payload = phone_report_payload(run_id, report)
    except ValueError:
        payload = {"schema": 1, "runId": run_id}
    payload["schema"] = 2
    payload["timeline"] = timeline
    if game is not None:
        payload["sceneAligned"] = "alignmentUnavailable" not in game
        if payload["sceneAligned"]:
            payload["gameSceneSeconds"] = game["gameSeconds"]
            payload["gameAverageFps"] = game["gameAverageFps"]
    for source, destination in (("observed_presented_fps", "presentedFps"),
                                ("presentation_coverage", "presentationCoverage")):
        if report.get(source) is not None:
            payload[destination] = report[source]
    interval_p99 = report.get("compositor_intervals", {}).get("p99_ms")
    if interval_p99 is not None and report.get("observed_presented_fps") is not None:
        payload["presentationIntervalP99"] = interval_p99
    if timeline["presentationMatched"]:
        payload["observedFreezes"] = timeline["freezeCount"]
        payload["interruptionMs"] = timeline["interruptionMs"]
        bounds = report.get("estimated_repeated_refreshes")
        if bounds is not None:
            payload["repeatedRefreshesLow"], payload["repeatedRefreshesHigh"] = bounds
    if timeline["presentationMatched"] and report.get("presentation_coverage", 0) >= .98 and len(
            report.get("display_refresh_periods_ns", [])) == 1:
        if not timeline.get("onsetUncertain"):
            payload["freezeCount"] = timeline["freezeCount"]
        if timeline["worstFreezeMs"] > 0:
            payload["worstFreezeMs"] = timeline["worstFreezeMs"]
    payload.update(timeline.get("workloadConfig", {}))
    destination = f"{PHONE_TRACE_DIR}/android-{run_id}-presentation.json"
    with tempfile.TemporaryDirectory() as directory:
        local_file = Path(directory) / "presentation.json"
        local_file.write_text(json.dumps(payload, separators=(",", ":"), allow_nan=False), encoding="utf-8")
        subprocess.run([adb, "-s", serial, "push", str(local_file), destination + ".tmp"],
                       check=True, timeout=15)
        subprocess.run([adb, "-s", serial, "shell", "mv", destination + ".tmp", destination],
                       check=True, timeout=10)
    p95 = payload.get("firstPacketToPresentP95")
    print(f"Published benchmark {run_id} timeline" + (f" and {p95:.2f} ms presentation P95." if p95 is not None else "."))


def active_benchmark(adb, serial):
    marker = f"{PHONE_TRACE_DIR}/benchmark-active"
    # The client removes the marker during teardown. If it disappears
    # between test and cat, finish the capture instead of losing its history.
    command = f"if [ -f {marker} ]; then cat {marker} || [ ! -f {marker} ]; fi"
    result = subprocess.run([adb, "-s", serial, "shell", command],
                            check=True, capture_output=True, text=True, timeout=10)
    return re.fullmatch(r"([0-9]{1,19}),(surface_view|flutter_texture)(?:,([0-9]{1,4}))?",
                        result.stdout.strip())


def publish_live(adb, serial, run_id, period, rows):
    presents = sorted({row[1] for row in rows})
    span = (presents[-1] - presents[0]) / 1e9 if len(presents) > 1 else 0
    if span < .1:
        return
    content = json.dumps({"schema": 1, "runId": run_id, "lastPresentNs": presents[-1],
                          "compositorUpdatesFps": (len(presents) - 1) / span},
                         separators=(",", ":"))
    path = f"{PHONE_TRACE_DIR}/android-{run_id}-live.json"
    command = f"printf %s {shlex.quote(content)} > {path}.tmp && mv {path}.tmp {path}"
    try:
        subprocess.run([adb, "-s", serial, "shell", command], timeout=2, check=True,
                       capture_output=True)
    except (OSError, subprocess.SubprocessError):
        pass


def archive_host(folder, host_traces, log_offset):
    """Keep only the trace owner and its source before the eight-slot rotation."""
    if not host_traces:
        return
    clock, = folder.glob("*-clock.csv")
    _, clocks = read_trace(clock)
    sessions = {row["session"] for row in clocks}
    if len(sessions) != 1:
        return
    session = sessions.pop()
    if not session.isdecimal():
        return
    stream = host_traces / f"host-benchmark-{int(session) % 8}.csv"
    if not stream.is_file():
        return
    meta, _ = read_trace(stream)
    if meta.get("session") != session:
        return
    shutil.copyfile(stream, folder / stream.name)
    owner = meta.get("source_session", "")
    if owner.isdecimal() and int(owner):
        source = host_traces / f"host-benchmark-{int(owner) % 8}-source.csv"
        if source.is_file() and read_trace(source)[0].get("session") == owner:
            shutil.copyfile(source, folder / source.name)
    log = host_traces.parent / "engine.log"
    if log_offset is not None and log.is_file():
        with log.open("rb") as handle:
            handle.seek(log_offset)
            lines = [line.decode("utf-8", "replace") for line in handle if b"Benchmark WGC " in line]
        (folder / "wgc.txt").write_text("".join(lines), encoding="utf-8")


def watch_benchmarks(adb, serial, directory, host_traces, once, archive=False):
    directory.mkdir(parents=True, exist_ok=True)
    last_run = None
    log = host_traces.parent / "engine.log" if archive and host_traces else None
    log_offset = log.stat().st_size if log and log.is_file() else None
    last_error = None
    print("Watching for EchoStream benchmarks on the connected phone.", flush=True)
    while True:
        try:
            active = active_benchmark(adb, serial)
            last_error = None
            if active and active[1] != last_run:
                run_id, renderer, requested_seconds = active.groups()
                duration = min(3600, int(requested_seconds)) if requested_seconds else 24
                last_run = run_id
                folder = directory
                if archive:
                    folder = directory / run_id
                    folder.mkdir(exist_ok=False)
                output = folder / f"benchmark-{run_id}-compositor.json"
                print(f"Capturing {renderer} benchmark {run_id}.", flush=True)

                def finished():
                    current = active_benchmark(adb, serial)
                    return not current or current[1] != run_id

                snapshots = measure(
                    adb, serial, renderer, duration + 90,
                    finished=finished,
                    progress=lambda period, rows: publish_live(adb, serial, run_id, period, rows),
                )
                output.write_text(json.dumps(snapshots), encoding="utf-8")
                publish_benchmark(adb, serial, output, snapshots, set(), host_traces, expected=run_id)
                if archive:
                    archive_host(folder, host_traces, log_offset)
                    log_offset = log.stat().st_size if log and log.is_file() else None
                if once:
                    return
        except (OSError, subprocess.SubprocessError, ValueError) as error:
            if str(error) != last_error:
                print(f"Benchmark capture unavailable: {error}", flush=True)
                last_error = str(error)
            if once:
                raise SystemExit(1)
            time.sleep(4)
        time.sleep(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    appdata = os.environ.get("LOCALAPPDATA")
    default_host = Path(appdata) / "EchoStream Host/benchmark-traces" if appdata else None
    capture = commands.add_parser("capture")
    capture.add_argument("--adb", default="adb")
    capture.add_argument("--serial", required=True)
    capture.add_argument("--renderer", choices=("flutter_texture", "surface_view"), required=True)
    capture.add_argument("--seconds", type=float, default=38)
    capture.add_argument("--output", type=Path, required=True)
    capture.add_argument("--publish", action="store_true", help="send the merged benchmark report back to the phone")
    capture.add_argument("--host-traces", type=Path, default=default_host,
                         help="directory containing Windows host traces")
    watch = commands.add_parser("watch", help="capture and publish combined reports as benchmarks start")
    watch.add_argument("--adb", default="adb")
    watch.add_argument("--serial", required=True)
    watch.add_argument("--output-dir", type=Path, required=True)
    watch.add_argument("--host-traces", type=Path, default=default_host)
    watch.add_argument("--once", action="store_true")
    watch.add_argument("--archive", action="store_true",
                       help="create a separate directory per run with matching Windows traces")
    report = commands.add_parser("report")
    report.add_argument("android", type=Path)
    report.add_argument("compositor", type=Path)
    args = parser.parse_args()
    if args.command == "capture":
        before = phone_frame_traces(args.adb, args.serial) if args.publish else None
        payload = measure(args.adb, args.serial, args.renderer, args.seconds)
        args.output.write_text(json.dumps(payload), encoding="utf-8")
        if before is not None:
            publish_benchmark(args.adb, args.serial, args.output, payload, before, args.host_traces)
    elif args.command == "watch":
        watch_benchmarks(args.adb, args.serial, args.output_dir, args.host_traces, args.once, args.archive)
    else:
        print(json.dumps(summarize(args.android, json.loads(args.compositor.read_text(encoding="utf-8"))), indent=2))


if __name__ == "__main__":
    main()
