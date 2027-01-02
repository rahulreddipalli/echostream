"""Join identical adjacent frame IDs across send, receive, decode and presentation."""
import argparse
from collections import defaultdict
import json
from pathlib import Path

from benchmark_timeline import load_host_trace
from delivery_replay import SECOND
from fold_replay import runs, save_csv
from receive_report import MS
from replay_report import packet_frames
from trace_report import frame_events, read_trace
from presentation_report import summarize


def host_batches(rows):
    """Stages 8 and 10 describe requests and calls, not packet departure times."""
    events = defaultdict(lambda: defaultdict(list))
    for r in rows:
        stage = int(r["stage"])
        if 4 <= stage <= 12:
            events[int(r["frame"])][stage].append((int(r["time_ns"]), int(r["value"])))
    batches = {}
    for f, e in events.items():
        if e.get(12) or any(len(e[k]) != 1 for k in (4, 6, 7, 11)):
            continue
        start, end = e[7][0][0], e[6][0][0]
        requests = sorted(e[8])
        durations = sorted(e[10])
        if (not requests or len(requests) != len(durations) or
                sum(n for _, n in requests) != e[6][0][1] or
                any(not start <= t <= d <= end or n <= 0
                    for (t, n), (d, _) in zip(requests, durations))):
            continue
        batches[f] = dict(ready=e[4][0][0], start=start, end=end, encoded=e[4][0][1],
                          packets=e[6][0][1], requests=requests,
                          count=len(requests), fallback=len(e[9]), fec=e[11][0][1],
                          span=(end-start)/MS, call=max(d for _, d in durations)/MS)
    return batches


def select_pair(left, right, packets):
    """Selection uses completion only. Never substitute a nearby ID for a missing one."""
    if left is None or right is None or not 0 < right-left <= 4096:
        return None
    if not all(i in packets for i in range(left, right+1)):
        return None
    gaps = [(packets[i]["done"] - packets[i-1]["done"], i) for i in range(left+1, right+1)]
    if any(g < 0 for g, _ in gaps):
        return None
    return max(gaps, key=lambda item: item[0])[1]


def compare_pair(f, packets, batches, client):
    x, y = packets[f-1], packets[f]
    a, b = batches[f-1], batches[f]
    start = (b["start"]-a["start"])/MS
    end = (b["end"]-a["end"])/MS
    first = (y["first"]-x["first"])/MS
    last = (y["last"]-x["last"])/MS
    done = (y["done"]-x["done"])/MS
    output = None
    if all(5 in client.get(i, {}) for i in (f-1, f)):
        output = (client[f][5]-client[f-1][5])/MS
    return dict(send_start_ms=start, send_end_ms=end, batch_count=b["count"],
                fallback_count=b["fallback"], encoded_bytes=b["encoded"],
                send_span_ms=b["span"], max_call_ms=b["call"],
                first_kernel_ms=first, last_kernel_ms=last, complete_ms=done,
                output_ms=output, arrival_stretch_ms=last-end, post_kernel_ms=done-last,
                post_complete_ms=None if output is None else output-done,
                next_spread_ms=y["spread"], next_read_backlog_ms=y["backlog"])


def control_distance(f, candidate, batches):
    """Compare both frames, excluding controls with different batching or fallback."""
    distance = 0
    for k in (-1, 0):
        x, y = batches[f+k], batches[candidate+k]
        if any(x[field] != y[field] for field in ("count", "fallback")):
            return None
        if x["encoded"] <= 0 or y["encoded"] <= 0:
            return None
        relative = abs(x["encoded"]-y["encoded"])/x["encoded"]
        if relative > .10:
            return None
        distance += relative
    return distance


def measures(presents, shown, spans, begin, period_ms, packets, batches, client, selected=None):
    frame_at = {t: f for f, t in shown.items()}
    intervals = list(zip(presents, presents[1:]))
    cases = [(a, b) for a, b in intervals if b-a >= 50*MS]
    controls = {}
    for a, b in intervals:
        if b-a >= 50*MS or not begin+SECOND <= a < b < begin+63*SECOND:
            continue
        if any(a < stop and start < b for start, stop in spans):
            continue
        if any(a < stop+SECOND and start-SECOND < b for start, stop in cases):
            continue
        f = select_pair(frame_at.get(a), frame_at.get(b), packets)
        if f and frame_at[a] == f-1 and frame_at[b] == f and f in batches and f-1 in batches:
            controls[f] = a

    # Reserve the best available controls for core gaps. No reuse within a trial.
    def core(ab):
        return begin+SECOND <= ab[0] < ab[1] < begin+63*SECOND

    rows = []
    for a, b in sorted(cases, key=lambda ab: not core(ab)):
        row = dict(start_s=(a-begin)/SECOND, core=int(core((a,b))), display_gap_ms=(b-a)/MS,
                   status="matched", delivery_screen=None, control_start_s=None)
        rows.append(row)
        f = select_pair(frame_at.get(a), frame_at.get(b), packets)
        if any(a < stop and start < b for start, stop in spans):
            row["status"] = "unobserved"
        elif f is None:
            row["status"] = "missing_or_reordered"
        elif f not in batches or f-1 not in batches:
            row["status"] = "missing_host"
        else:
            case = compare_pair(f, packets, batches, client)
            row.update(case)
            if min(case["send_start_ms"], case["send_end_ms"], case["last_kernel_ms"]) < 0:
                row["status"] = "reordered"
                continue
            row["delivery_screen"] = int(
                case["last_kernel_ms"] >= max(.6*row["display_gap_ms"], 1.5*period_ms)
                and case["send_end_ms"] < 1.5*period_ms)
            nearest = min(((distance, abs(a-t), other) for other, t in controls.items()
                           if (distance := control_distance(f, other, batches)) is not None), default=None)
            if nearest is not None:
                other = nearest[-1]
                row["control_start_s"] = (controls.pop(other) - begin)/SECOND
                match = compare_pair(other, packets, batches, client)
                row.update({"control_"+k: v for k, v in match.items()})
            else:
                row["status"] = "no_control"
            if selected is not None:
                selected.append((row, f, nearest[-1] if nearest is not None else None))
    return sorted(rows, key=lambda r: r["start_s"])


def analyze_run(path, inspect=None):
    trace, = path.glob("*-android-[0-9]*[0-9].csv")
    meta, android = read_trace(trace)
    begin, end = (int(meta[k]) for k in ("benchmark_start_ns", "benchmark_end_ns"))
    _, clocks = read_trace(trace.with_name(trace.stem + "-clock.csv"))
    host, rows, _ = load_host_trace(path, clocks)
    if not host or not trace.stem.endswith("-" + meta["run_id"]) or meta["requested_workload"] != "cyberpunk":
        raise ValueError("Missing matching Cyberpunk session")
    snapshots, = path.glob("*-compositor.json")
    if snapshots.stem != "benchmark-" + meta["run_id"] + "-compositor":
        raise ValueError("Mixed captures")
    display = summarize(trace, json.loads(snapshots.read_text(encoding="utf-8")), details=True)
    packets, quality = packet_frames(trace.with_name(trace.stem + "-rx.bin"), begin, end)
    client, _ = frame_events(r for r in android if begin <= int(r["time_ns"]) < end)
    batches = host_batches(rows)
    selected = []
    records = measures(display["presentations"], display["matchedPresentations"], display["unobservedSpans"],
                       begin, 1000/float(meta["requested_fps"]), packets, batches, client, selected)
    if inspect and selected:
        inspect(trace.with_name(trace.stem + "-rx.bin"), float(meta["requested_fps"]),
                packets, batches, selected, client, display["matchedPresentations"])
    return [dict(omitted=quality["omitted"], **r) for r in records]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cohort", choices=("m410", "m49", "m49e"))
    parser.add_argument("root", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    rows = []
    for name, link, path, _ in runs(args.cohort, args.root):
        for r in analyze_run(path):
            rows.append(dict(trial=name, link=link, **r))
    if not rows:
        parser.error("No incidents to export")
    fields = dict.fromkeys(k for r in rows for k in r)
    save_csv(args.output, [fields | {k: round(v, 6) if isinstance(v, float) else v
                                     for k, v in r.items()} for r in rows])


if __name__ == "__main__":
    main()
