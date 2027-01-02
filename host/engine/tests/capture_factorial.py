"""Audit the M3.2 Fold 5 trials. Export only measurements, never local identities."""
import argparse
import csv
from datetime import datetime
from math import ceil
from pathlib import Path
from statistics import mean, pstdev

from capture_authority import read, wgc_age_ns
from fold_replay import save_csv
from order_observations import observations
from replay_report import packet_frames
from trace_report import read_trace
from uncapped_matrix import NS, replay, rounded

ORDER = (
    "light-A-B ultra-A-F light-A-F ultra-A-B "
    "light-A-F ultra-D-F light-B-F ultra-C-F light-D-F ultra-A-F light-C-F ultra-B-F "
    "ultra-B-F light-C-F ultra-A-F light-D-F ultra-C-F light-B-F ultra-D-F light-A-F"
).split()
GAP_FIELDS = """start_s core display_gap_ms status delivery_screen game_peak_ms arrival_ms pickup_ms
ready_ms send_end_ms last_kernel_ms complete_ms output_ms receipt_expected receipt_missing
receipt_compressed control_send_end_ms control_last_kernel_ms""".split()
FIRST_PASS = "light-A ultra-E light-D ultra-A light-E ultra-D".split()
CONFIDENCE_ORDER = [case+"-F" for case in FIRST_PASS + FIRST_PASS[::-1] + FIRST_PASS[::-1] + FIRST_PASS]


def pct(xs, quantile=95):
    return sorted(xs)[ceil(len(xs)*quantile/100)-1] if xs else None


def validate(row, arm, background):
    if row["arm"] != arm or row["background"] != background or row["overflow"]:
        raise ValueError("wrong experiment or truncated decisions")
    if not row["seq"] or row["wgc_100ns"] <= 0 or row["qpc_hz"] <= 0:
        raise ValueError("missing raw clock or identity")
    if not 0 < row["callback"] <= row["available"] <= row["pickup"] <= row["dequeue"]:
        raise ValueError("invalid event order")
    if row["schedule"] not in range(4) or (arm in "AB" and row["schedule"]):
        raise ValueError("unexpected pickup schedule")
    reason = row.get("confidence", 0)
    if arm == "E":
        if reason not in (1, 2, 3) or (reason == 2) != bool(row["schedule"]):
            raise ValueError("missing confidence evidence")
    elif reason:
        raise ValueError("candidate used in control")
    bypass = arm == "B" or (arm in ("D", "E") and row["schedule"] != 0)
    diff = row["input"] - row["deadline"]
    tol = row["tolerance"]
    reject = diff < -tol and not bypass
    used = row["deadline"] if -tol <= diff < tol else row["input"]
    if (tol != NS//120//4 or row["bypass"] != bypass or reject != (row["frame"] == 0)
            or row["used"] != (0 if reject else used)):
        raise ValueError("guard or timestamp mismatch")
    age = wgc_age_ns(row["qpc"], row["wgc_100ns"], row["qpc_hz"])
    if not 0 <= row["source"] - (row["sampled"]-age) < 100:
        raise ValueError("QPC side channel disagrees with WGC conversion")


def decisions(folder, arm, background):
    path, = folder.glob("decisions-*.csv")
    rows = []
    with path.open(newline="") as src:
        for raw in csv.DictReader(src):
            row = {k: v if k == "arm" else int(v) for k, v in raw.items()}
            validate(row, arm, background)
            if rows and row["seq"] != rows[-1]["seq"] + row["replaced"] + 1:
                raise ValueError("unexplained sequence gap")
            rows.append(row)
    if not rows or (arm in "CD" and not any(r["schedule"] for r in rows)):
        raise ValueError("missing decisions or scheduled pickups")
    return rows


def resources(folder):
    # Host process CPU is expressed as cores. GPU samples are a coarse proxy
    # from within full WGC log windows, not per-picture GPU completion times.
    times = [datetime.strptime(line[1:24], "%Y-%m-%d %H:%M:%S.%f")
             for line in (folder/"wgc.txt").read_text(encoding="utf-8-sig").splitlines()
             if "Benchmark WGC ms=" in line]
    with (folder/"gpu.csv").open() as src:
        labs = [(int(g), int(e), int(m)) for t, g, e, m in csv.reader(src)
                if times[0] <= datetime.strptime(t, "%Y/%m/%d %H:%M:%S.%f") <= times[-1]]
    with (folder/"cpu.csv").open(encoding="utf-8-sig") as src:
        cpu = [(datetime.fromisoformat(r["timestamp"]), float(r["CPU"])) for r in csv.DictReader(src)
               if r["Name"] == "echostream_host_engine"]
    gpu, enc, mem = zip(*labs)
    return dict(gpu_samples=len(gpu), gpu_mean=mean(gpu), gpu_p95=pct(gpu), gpu_ge95=sum(g >= 95 for g in gpu),
                nvenc_p95=pct(enc), mem_peak_mib=max(mem),
                host_cores=(cpu[-1][1]-cpu[0][1])/(cpu[-1][0]-cpu[0][0]).total_seconds())


def recovery(samples, period=NS//120):
    # We know when the replacement was published. Its predecessor's timestamp
    # is missing. Count exposure to a shorter floor, never infer a save.
    active = early = exposed = overdue = transitions = 0
    for previous, current in zip(samples, samples[1:]):
        if not current["replaced"] or not current["schedule"]:
            continue
        active += 1
        gap = current["pickup"] - previous["pickup"]
        early += gap < period
        exposed += (3*period//4 < current["available"]-previous["pickup"] <= 7*period//8)
        overdue += previous["pickup"]-previous["available"] > period//4
        transitions += not previous["schedule"]
    return dict(scheduled_overwrite_events=active, subperiod_overwrites=early,
                floor_exposed=exposed, after_old_pickup=overdue, after_fallback=transitions)


def consistency(samples, period):
    """Compositor only. Include every observed presentation, even without a video ID."""
    times = [t for t, _ in samples if NS <= t < 63*NS]
    gaps = [b-a for a, b in zip(times, times[1:])]
    if not gaps or min(gaps) <= 0 or period <= 0:
        raise ValueError("invalid compositor timeline")
    slots = [round(dt/period) for dt in gaps]
    # Count observed presentations in each rolling [t, t + 1s) starting
    # immediately after a presentation. Include the beginning of the core.
    right, minimum = 0, len(times)
    for left in range(len(times)+1):
        start = NS if left == 0 else times[left-1] + 1
        if start > 62*NS:
            break
        right = max(right, left)
        while right < len(times) and times[right] < start+NS:
            right += 1
        minimum = min(minimum, right-left)
    return dict(core_p99_ms=pct(gaps, 99)/1e6, core_p999_ms=pct(gaps, 99.9)/1e6,
                core_worst_ms=max(gaps)/1e6, core_missed_slots=sum(max(0,s-1) for s in slots),
                core_holds3=sum(s >= 3 for s in slots), core_worst_second=minimum)


def detail(folder, arm, background):
    rows = decisions(folder, arm, background)
    trace, = (p for p in folder.glob("host-benchmark-*.csv") if not p.name.endswith("-source.csv"))
    host, frames, rejected = read(trace)
    expected = [r["seq"] for r in rows if not r["frame"]]
    lost = int(host["loss"])
    seen = set(rejected)
    if len(expected)-len(rejected) > lost or rejected != [seq for seq in expected if seq in seen]:
        raise ValueError("rejection trace mismatch")
    obs = observations(folder)
    ids = [f for t, f in obs["samples"] if NS <= t < 63*NS and f is not None]
    lo, hi = ids[0], ids[-1]
    samples = [r for r in rows if frames[lo]["18"][1] < r["seq"] <= frames[hi]["18"][1]]
    accepted = [r for r in samples if r["frame"]]
    if not all(a["frame"] < b["frame"] for a, b in zip(accepted, accepted[1:])):
        raise ValueError("reordered encoder identities")
    matched = [r for r in accepted if "18" in frames.get(r["frame"], {})]
    if (len(accepted)-len(matched) > lost or
            any(frames[r["frame"]]["18"][1] != r["seq"] for r in matched)):
        raise ValueError("host identity mismatch")
    fgs = sum(r["foreground"] for r in samples)
    margins = [(r["deadline"]-r["input"]-r["tolerance"])/1e6 for r in samples if not r["frame"]]
    corrected = [r["source"]-r["available"] for r in samples]
    out = dict(focus="foreground" if fgs == len(samples) else "mixed" if fgs else "background",
               focused=fgs, decisions=len(samples), qpc_hz=rows[0]["qpc_hz"],
               future_pct=100*sum(x > 0 for x in corrected)/len(samples),
               source_minus_available_ms=pct(corrected, 50)/1e6,
               input_minus_pickup_us=pct([(r["input"]-r["pickup"])/1000 for r in samples], 50),
               reject_margin_p50=pct(margins, 50), reject_margin_p95=pct(margins),
               bypass_count=sum(r["bypass"] for r in samples),
               missed_ids=len(accepted)-len(matched), logged_rejects=len(margins),
               early_kept=sum(r["input"] < r["deadline"]-r["tolerance"] for r in accepted),
               scheduled=sum(bool(r["schedule"]) for r in samples),
               overwritten=sum(r["replaced"] for r in samples), no_pickup=hi-lo-len(accepted),
               **resources(folder))
    for a, b in [("callback", "available"), ("available", "pickup"), ("pickup", "dequeue")]:
        out[a+"_to_"+b+"_p95"] = pct([(r[b]-r[a])/1e6 for r in samples])
    if "confidence" in rows[0]:
        states = [r["confidence"] for r in samples]
        out.update(consistency(obs["samples"], obs["periods"][0]))
        out.update(recovery(samples))
        out.update(learning_or_unstable=states.count(1), pressure=states.count(3),
                   transitions=sum(a != b for a, b in zip(states, states[1:])),
                   scheduled_pct=100*out["scheduled"]/len(samples))
    with trace.open(encoding="utf-8-sig") as src:
        next(src)
        next(src)
        for t, f, stage, value in csv.reader(src):
            if stage in ("2", "6") and lo <= int(f) <= hi:
                frames[int(f)][stage] = (int(t), int(value))
    for a, b, label in [("1", "2", "convert"), ("2", "3", "pre_encode"), ("3", "4", "encode")]:
        out[label+"_p95"] = pct([(frames[r["frame"]][b][0]-frames[r["frame"]][a][0])/1e6 for r in accepted
                                 if {a, b} <= frames[r["frame"]].keys()])
    for k, label in [("4", "ready"), ("6", "send")]:
        intervals = [(frames[f][k][0]-frames[f-1][k][0])/1e6 for f in range(lo+1, hi+1)
                     if k in frames[f] and k in frames[f-1]]
        out[label+"_pairs"] = len(intervals)
        out[label+"_short"] = sum(t < 500/120 for t in intervals)
        out[label+"_jitter"] = pstdev(intervals)
        out[label+"_p99"] = pct(intervals, 99)
    out["encoded_mbps"] = (sum(frames[f]["4"][1]*8 for f in range(lo+1, hi+1))*1000/
                           (frames[hi]["4"][0]-frames[lo]["4"][0]) if out["ready_pairs"] == hi-lo else None)
    client, = folder.glob("*-android-[0-9]*[0-9].csv")
    meta, _ = read_trace(client)
    packets, _ = packet_frames(client.with_name(client.stem+"-rx.bin"),
                               int(meta["benchmark_start_ns"]), int(meta["benchmark_end_ns"]))
    for k, label in [("last", "kernel"), ("done", "complete")]:
        gaps = [(packets[f][k]-packets[f-1][k])/1e6 for f in range(lo+1, hi+1)
                if f in packets and f-1 in packets]
        out[label+"_pairs"] = len(gaps)
        out[label+"_short"] = sum(t < 500/120 for t in gaps)
        out[label+"_jitter"] = pstdev(gaps)
        out[label+"_p99"] = pct(gaps, 99)
    return out


def analyze(folder, confidence=False):
    index, profile, arm, focus, *_ = folder.name.split("-")
    order = CONFIDENCE_ORDER if confidence else ORDER
    link = "wifi" if confidence and int(index) <= 12 else "wired"
    if confidence and folder.name.split("-")[4:5] != [link]:
        raise ValueError("wrong transport block")
    if not 1 <= int(index) <= len(order) or order[int(index)-1] != f"{profile}-{arm}-{focus}":
        raise ValueError("unknown trial")
    return audit_trial(folder, profile, arm, focus, link, confidence)


def audit_trial(folder, profile, arm, focus, link, require_probe):
    """Shared trial checks after the caller validates its own experiment order."""
    expected = folder.parent / ("game-light.json" if profile == "light" else "game-1.json")
    if expected.read_bytes() != (folder/"input.json").read_bytes():
        raise ValueError("wrong game profile")
    extra = detail(folder, arm, focus == "B")
    if require_probe and ("pressure" not in extra or extra["focus"] != "background"):
        raise ValueError("wrong probe or focus")
    run_id, record, incidents = replay(folder, link, 120, "legacy" if arm in "AB" else "source", costs=True)
    # Old core_unexplained sees only replacements on *accepted* pickups
    # and counts encoded frames without a new picture in its output rate.
    residual = (record["core_retrieved"] - record["core_emitted"] - extra["logged_rejects"]
                - extra["overwritten"] + extra["no_pickup"])
    if residual or extra["no_pickup"] < 0:
        raise ValueError("unreconciled capture counts")
    extra["decision_residual"] = residual
    gaps = [rounded(dict(trial=folder.name, **{k: event.get(k) for k in GAP_FIELDS})) for event in incidents]
    return run_id, rounded(dict(**record, **extra)), gaps


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--confidence", action="store_true", help="require the full 24-trial M3.2c matrix")
    args = parser.parse_args()
    results, gaps, ids = [], [], set()
    for folder in sorted(args.archive.glob("[0-9][0-9]-*")):
        if not (folder/"pass.txt").exists():
            continue
        run, record, incidents = analyze(folder, args.confidence)
        if not run or run in ids:
            raise ValueError("missing or duplicate trial")
        ids.add(run)
        results.append(record)
        gaps.extend(incidents)
        print(folder.name, record["focus"], record["core_encode_hz"], record["core_cadence"], flush=True)
    if not results:
        raise ValueError("no completed trials")
    if args.confidence and [int(r["trial"][:2]) for r in results] != list(range(1,25)):
        raise ValueError("incomplete or duplicate M3.2c trial")
    save_csv(args.output, results)
    with args.output.with_name(args.output.stem+"-gaps.csv").open("w", encoding="utf-8", newline="") as dest:
        writer = csv.DictWriter(dest, fieldnames=["trial", *GAP_FIELDS], lineterminator="\n")
        writer.writeheader()
        writer.writerows(gaps)


if __name__ == "__main__":
    main()
