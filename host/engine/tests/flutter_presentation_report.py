"""Match sampled Flutter video textures to queued and presented window buffers."""
import argparse
from bisect import bisect_left, bisect_right
import json
from pathlib import Path

from trace_report import frame_events, read_trace, stats


def correlate(rows, presents, queues, begin, end):
    frames, _ = frame_events(rows)
    releases = {}
    samples = []
    for row in rows:
        stage = int(row["stage"])
        value = int(row["value"])
        if stage == 6 and value > 0:
            releases[value] = None if value in releases else int(row["frame"])
        elif stage == 10:
            samples.append((int(row["time_ns"]), value))
    samples.sort()
    sample_times = [time for time, _ in samples]
    queue_starts = [start for start, _ in queues]
    latest_by_present = {}
    for desired, present in presents:
        if begin <= present <= end:
            latest_by_present[present] = max(desired, latest_by_present.get(present, 0))
    joined = []
    queue_matches = covered = 0
    for present, desired in sorted(latest_by_present.items()):
        i = bisect_right(queue_starts, desired) - 1
        if i < 1 or desired > queues[-1][1]:
            continue
        covered += 1
        start, finish = queues[i]
        previous_finish = queues[i - 1][1]
        if desired > finish or previous_finish >= start:
            continue
        queue_matches += 1
        first = bisect_left(sample_times, previous_finish)
        last = bisect_right(sample_times, start)
        if last - first != 1:
            continue
        time, producer_timestamp = samples[first]
        frame = releases.get(producer_timestamp)
        if frame is not None and present >= time:
            joined.append((present, frame, time))

    def elapsed(stage):
        return stats([present - frames[frame][stage] for present, frame, _ in joined
                      if stage in frames[frame] and present >= frames[frame][stage]])

    return {
        "observed_compositor_updates": len(latest_by_present),
        "compositor_updates_in_perfetto_queue_window": covered,
        "compositor_updates_matched_to_queue": queue_matches,
        "unique_video_frames_matched": len({frame for _, frame, _ in joined}),
        "matched_presentations": len(joined),
        "matched_span_seconds": (joined[-1][0] - joined[0][0]) / 1e9 if len(joined) > 1 else 0,
        "first_packet_to_present": elapsed(1),
        "assembled_frame_to_present": elapsed(2),
        "decoder_surface_submission_to_present": elapsed(6),
        "texture_sample_to_present": stats([present - time for present, _, time in joined]),
    }


def read_queues(processor):
    # The SurfaceFlinger dumps and the app use Android's monotonic clock.
    clocks = list(processor.query(
        "select min(ts-clock_value) lo, max(ts-clock_value) hi "
        "from clock_snapshot where clock_name='MONOTONIC'"
    ))[0]
    if clocks.lo is None or clocks.hi - clocks.lo > 1_000:
        raise ValueError("A stable Android monotonic-to-trace clock mapping is unavailable")
    tracks = list(processor.query(
        "select distinct track_id from slice "
        "where name like 'dequeueBuffer - %SurfaceView[com.echostream.client/%'"
    ))
    if len(tracks) != 1:
        raise ValueError("Could not uniquely identify the Flutter window buffer queue thread")
    track_id = int(tracks[0].track_id)
    offset = (clocks.lo + clocks.hi) // 2
    # Nested graphics instrumentation can name the same invocation twice.
    return [(item.ts - offset, item.ts + item.dur - offset) for item in processor.query(
        f"select s.ts,s.dur from slice s left join slice p on s.parent_id=p.id "
        f"where s.track_id={track_id} and s.name='queueBuffer' and s.dur>=0 "
        "and coalesce(p.name, '')!='queueBuffer' order by s.ts"
    )]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("android_csv", type=Path)
    parser.add_argument("compositor_json", type=Path)
    parser.add_argument("graphics_trace", type=Path)
    args = parser.parse_args()
    from perfetto.trace_processor import TraceProcessor

    metadata, rows = read_trace(args.android_csv)
    compositor = json.loads(args.compositor_json.read_text(encoding="utf-8"))
    if metadata.get("renderer") != "flutter_texture" or compositor["renderer"] != "flutter_texture":
        raise ValueError("Both inputs must be from a Flutter texture benchmark")
    begin, end = (int(metadata[key]) for key in ("benchmark_start_ns", "benchmark_end_ns"))
    layers = {snapshot["layer"] for snapshot in compositor["samples"]
              if any(begin <= row[1] <= end for row in snapshot["frames"])}
    if len(layers) != 1:
        raise ValueError("The benchmark must use one Flutter compositor layer")
    presents = {(desired, presented) for snapshot in compositor["samples"]
                for desired, presented, _ in snapshot["frames"] if snapshot["layer"] in layers}
    with TraceProcessor(trace=str(args.graphics_trace)) as tp:
        queues = read_queues(tp)
    print(json.dumps(correlate(rows, presents, queues, begin, end), indent=2))


if __name__ == "__main__":
    main()
