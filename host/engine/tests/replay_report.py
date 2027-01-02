"""Replay aligned Android benchmark folders, producing aggregate CSVs only."""
import argparse
from bisect import bisect_left, bisect_right
import csv
import json
from collections import Counter, defaultdict
from pathlib import Path

from benchmark_timeline import load_host_trace
from cadence_replay import Frame, MS, POLICIES, percentile, score
from presentation_report import summarize
from receive_report import HEADER, RECEIPT
from trace_report import frame_events, read_trace


def packet_frames(path, begin, end):
    """Group pre-completion packets, preserving kernel and app timing separately."""
    packets = defaultdict(list)
    complete = {}
    tail = invalid = 0
    with path.open("rb") as fp:
        head = fp.read(HEADER.size)
        if len(head) != HEADER.size:
            raise ValueError("Missing EXR1 header")
        magic, count, omitted, size = HEADER.unpack(head)
        if (magic != b"EXR1" or size != RECEIPT.size or
                path.stat().st_size != HEADER.size + count * size):
            raise ValueError("Invalid EXR1 trace")
        for chunk in iter(lambda: fp.read(size * 8192), b""):
            for read, kernel, f, seq, length, wait, processing in RECEIPT.iter_unpack(chunk):
                if not begin <= read < end:
                    continue
                if not length:
                    complete.setdefault(f, read)
                elif f in complete:
                    tail += 1
                else:
                    invalid += not (0 < kernel <= read)
                    packets[f].append((read, kernel, length))
    frames = {}
    for f, done in complete.items():
        data = packets.pop(f, [])
        if not data or any(not 0 < k <= r for r, k, _ in data):
            continue
        stamps = sorted(k for r, k, _ in data)
        frames[f] = dict(first=stamps[0], last=stamps[-1], done=done, count=len(data),
                         rtp_kb=sum(n for _, _, n in data) / 1000,
                         spread=(stamps[-1] - stamps[0]) / MS,
                         largest_gap=max((b-a for a, b in zip(stamps, stamps[1:])), default=0) / MS,
                         backlog=max(r-k for r, k, _ in data) / MS,
                         tail=(done-stamps[-1]) / MS,
                         assembly=(done-data[0][0]) / MS)
        if len(data) >= 8:
            frames[f]["first8"] = (data[7][0] - data[0][0]) / MS
            frames[f]["remaining8"] = (done - data[7][0]) / MS
    return frames, dict(completed=len(complete), invalid_stamps=invalid, incomplete=len(packets),
                        omitted=omitted, post_completion=tail)


def packet_metrics(frames, host_rows):
    hosts, _ = frame_events(host_rows, host_trace=True)
    batches = Counter()
    sizes = {}
    for row in host_rows:
        f, event = int(row["frame"]), int(row["stage"])
        if event == 8:
            batches[f] += 1
        if event == 4:
            sizes[f] = int(row["value"])
    for f, rec in frames.items():
        h = hosts.get(f, {})
        if 6 in h and 7 in h:
            rec["send_span"] = (h[6] - h[7]) / MS
            rec["spread_minus_send"] = rec["spread"] - rec["send_span"]
            rec["batches"] = batches[f]
        if f in sizes:
            rec["encoded_kb"] = sizes[f] / 1000
        if f-1 in frames and 7 in h and 7 in hosts.get(f-1, {}):
            # Interval changes cancel a constant inter-device clock offset.
            prior = frames[f-1]
            send_interval = h[7] - hosts[f-1][7]
            rec["first_change"] = (rec["first"] - prior["first"] - send_interval) / MS
            rec["last_change"] = (rec["last"] - prior["last"] - send_interval) / MS
            rec["previous_spread"] = prior["spread"]
            rec["previous_backlog"] = prior["backlog"]


def discrimination(positive, negative):
    """Rank AUC including ties. A value below .5 means smaller values rank higher."""
    if not positive or not negative:
        return None
    ordered = sorted(negative)
    return sum(bisect_left(ordered, v) + bisect_right(ordered, v)
               for v in positive) / (2 * len(ordered) * len(positive))


def describe(rows):
    out = dict(samples=len(rows))
    for key in ("encoded_kb", "rtp_kb", "count", "batches", "send_span", "spread",
                "spread_minus_send", "first8", "remaining8", "largest_gap", "backlog", "tail", "assembly", "first_change", "last_change",
                "previous_spread", "previous_backlog"):
        values = [r[key] for r in rows if key in r]
        out[key + "_n"] = len(values)
        for q in (50, 95, 99, 100):
            out[f"{key}_p{q}"] = percentile(values, q/100)
    return out


def analyze(folder):
    trace, = folder.glob("*-android-[0-9]*[0-9].csv")
    meta, rows = read_trace(trace)
    def path(suffix):
        return trace.with_name(trace.stem + suffix)

    if not trace.stem.endswith("-" + meta["run_id"]):
        raise ValueError("Mixed runs")
    begin, end = (int(meta["benchmark_" + part + "_ns"]) for part in ("start", "end"))
    fps = float(meta["requested_fps"])
    _, clocks = read_trace(path("-clock.csv"))
    host, host_rows, _ = load_host_trace(folder, clocks)
    if not host or host.get("framerate") is None or abs(float(host["framerate"]) - fps) > .01:
        raise ValueError("Missing matching host trace")
    display = summarize(trace, json.loads((folder / ("benchmark-" + meta["run_id"] +
                            "-compositor.json")).read_text(encoding="utf8")), details=True)
    if len(display["display_refresh_periods_ns"]) != 1:
        raise ValueError("Replay requires a single observed refresh period")
    refresh, = display["display_refresh_periods_ns"]
    packets, quality = packet_frames(path("-rx.bin"), begin, end)
    packet_metrics(packets, host_rows)
    events = defaultdict(dict)
    for row in rows:
        t = int(row["time_ns"])
        if t < end:
            events[int(row["frame"])][int(row["stage"])] = (t, int(row["value"]))
    recorded = {}
    warmup = []
    frames = []
    misses = set()
    lead = meta.get("adaptive_lead_policy")
    auto = lead in ("device", "stay", "small_budget", "budget_only")
    reference_name = "auto" if lead == "device" else lead if auto else "fixed"
    for number, e in events.items():
        if not {5, 22, 23, 25} <= e.keys():
            continue
        logged, target = e[22]
        ready = e[28][1] if 28 in e else logged
        deadline, grid = e[23][1], e[25][1]
        if not 0 < deadline < target or grid <= 0:
            continue
        flags = e.get(27, (0, 0))[1]
        if logged >= begin and flags & 16:
            misses.add(number)
        if logged >= begin and 6 in e:
            recorded[number] = target
        sample = Frame(number, e[5][0], ready, grid, target-deadline,
                       e.get(26, (0, 0))[1] if auto else None, bool(flags & 1))
        (warmup if logged < begin else frames).append(sample)
    warmup.sort(key=lambda f: f.ready)
    frames.sort(key=lambda f: f.ready)
    info = dict(group=folder.parent.name, run=folder.name, fps=fps, hz=1e9/refresh,
                fullscreen=meta.get("fullscreen", "false"), kbps=meta["configured_bitrate_kbps"],
                pacing=meta["pacing"], auto=auto, trace_loss=meta["dropped"], host_loss=host["loss"])
    groups = {"all": list(packets.values())}
    if misses:
        groups["miss"] = [packets[f] for f in misses if f in packets]
        groups["other"] = [packets[f.number] for f in frames
                           if f.number in packets and f.number not in misses]
    diagnostics = [dict(**info, **quality, subset=name, **describe(group))
                   for name, group in groups.items()]
    # Only prior-frame signals are available one frame ahead. Current-frame
    # statistics diagnose the path; they must not become advance predictors.
    for key in ("previous_spread", "previous_backlog", "encoded_kb", "send_span",
                "first_change", "last_change", "first8", "spread", "largest_gap", "backlog", "tail"):
        diagnostics[0][key + "_auc"] = discrimination(
            [r[key] for r in groups.get("miss", []) if key in r],
            [r[key] for r in groups.get("other", []) if key in r])
    replay = []
    if meta["pacing"] == "adaptive":
        if not auto and meta.get("adaptive_lead_hundredths") != "110":
            raise ValueError("Reference must be Adaptive Auto or fixed 1.1")
        for policy in POLICIES:
            reference = policy.name == reference_name
            result = score(frames, refresh, fps, policy, recorded if reference else None, warmup)
            replay.append(dict(**info, reference_policy=reference_name, observed_misses=len(misses),
                               outputs=sum(5 in e and e[5][0] >= begin for e in events.values()),
                               recorded_releases=len(recorded), **result))
    return replay, diagnostics


def export(path, rows):
    if not rows:
        path.write_bytes(b"")
        return
    with path.open("w", newline="", encoding="utf8") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0], lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({k: round(v, 5) if isinstance(v, float) else v for k, v in row.items()})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folders", nargs="+", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    replay, packets = [], []
    for folder in args.folders:
        print(folder.parent.name, folder.name, flush=True)
        scores, diagnostics = analyze(folder)
        replay.extend(scores)
        packets.extend(diagnostics)
    args.out.mkdir(exist_ok=True, parents=True)
    export(args.out / "replay.csv", replay)
    export(args.out / "delivery.csv", packets)


if __name__ == "__main__":
    main()
