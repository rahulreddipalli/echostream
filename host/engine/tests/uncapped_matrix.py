"""Replay the uncapped Fold 5 control matrix. Reads private archives, exports measurements only."""
import argparse
import csv
from itertools import product
import json
from math import ceil
from pathlib import Path
from statistics import pstdev

from benchmark_compare import observed_host, run_row
from capture_authority import read
from delivery_audit import inspect
from delivery_pairs import analyze_run
from fold_replay import save_csv
from game_profile import uncapped_issues
from order_observations import observations
from receive_report import report
from wgc_supply import account

NS = 1_000_000_000
TRANSPORT = {"wifi": "Wi-Fi", "wired": "Ethernet"}
SETTINGS = {
    "pacing": "adaptive", "adaptive_lead_policy": "floor", "adaptive_lead_hundredths": "110",
    "capture_policy": "legacy", "capture_override": "false", "settings_mode": "custom",
    "configured_bitrate_kbps": "50000", "ultra_low_latency": "true", "fullscreen": "true",
    "width": "2560", "height": "1440", "codec": "256", "requested_workload": "cyberpunk",
    "video_ingress_status": "single", "requested_phone_hz": "120", "requested_host_hz": "120",
    "renderer": "surface_view", "native_renderer": "surface_view", "qti_low_latency_hint": "true",
}
COLUMNS = """game_fps handoff_fps fresh_presented_fps presented_fps coverage
arrival_p50 arrival_p95 first_packet_p50 first_packet_p95 first_packet_p99
surface_p50 surface_p95 decode_p95 assembly_p95 clock_p95 host_loss android_loss
missing_frames missing_packets worst_ms freezes warnings""".split()


def validate(meta, row, link, fps, scheduler="legacy"):
    wanted = SETTINGS | {"configured_rate_token": str(fps), "video_ingress_transport": TRANSPORT[link],
                         "launch_transport": TRANSPORT[link], "capture_policy": scheduler}
    issues = uncapped_issues(row)
    issues.extend(k for k, v in wanted.items() if meta.get(k) != v)
    if row["issues"]:
        issues.append(row["issues"])
    if (row["stream_fps"], row["host_hz"], row["phone_hz"]) != (fps, 120, 120):
        issues.append("observed rate mismatch")
    target = 10_000_000 // (fps * 2)
    if (row["wgc_interval_state"], row["wgc_config_fps"], row["wgc_pool"],
        row["wgc_requested_100ns"], row["wgc_reported_100ns"]) != ("reported", fps, 2, target, target):
        issues.append("capture settings mismatch")
    if meta.get("benchmark_cleanup") not in ("closed", "already_idle"):
        issues.append("unconfirmed cleanup")
    if issues:
        raise ValueError(", ".join(issues))


def cadence(samples, fps, period):
    # Use both endpoints inside the fixed core, including unmatched video IDs.
    times = [t for t, _ in samples if NS <= t < 63*NS]
    gaps = [b-a for a, b in zip(times, times[1:])]
    if not gaps or min(gaps) <= 0 or fps not in (60, 120) or period <= 0:
        raise ValueError("insufficient or invalid display observations")
    return dict(core_cadence=100*sum(round(g/period) == 120//fps for g in gaps)/len(gaps),
                core_jitter=pstdev(gaps)/1e6, core_gaps50=sum(g >= 50_000_000 for g in gaps),
                core_freezes=sum(g >= 100_000_000 for g in gaps))


def pair_details(trace, rate, packets, batches, selected, client, shown, frames, times):
    inspect(trace, rate, packets, batches, selected, client, shown)
    for event, fid, _ in selected:
        a, b = frames.get(fid-1, {}), frames.get(fid, {})
        for k, label in (("19", "arrival"), ("20", "pickup"), ("4", "ready")):
            if k in a and k in b:
                event[label+"_ms"] = (b[k][0]-a[k][0])/1e6
        event["game_peak_ms"] = max((dt for t, dt in times if abs(t-event["start_s"]) <= .5),
                                    default=None)


def replay(folder, link, fps, scheduler="legacy", costs=False):
    result = report(folder, costs=costs)
    meta = result["meta"]
    scene, = folder.glob("*-game.json")
    game = json.loads(scene.read_text(encoding="utf-8-sig"))
    row = run_row(folder, result, game, observed_host(folder))
    validate(meta, row, link, fps, scheduler)
    with (folder/"game-frames.csv").open(encoding="utf-8-sig") as src:
        intervals = [float(r["Frame time (ms)"]) for r in csv.DictReader(src, skipinitialspace=True)]
    times = []
    elapsed = 0
    for dt in intervals:
        elapsed += dt/1000
        times.append((elapsed, dt))
    if min(intervals) <= 0 or abs(elapsed-game["gameSeconds"]) > .1:
        raise ValueError("inconsistent game frame timings")
    obs = observations(folder)
    period, = obs["periods"]
    ids = [f for t, f in obs["samples"] if NS <= t < 63*NS and f is not None]
    if len(ids) < 2 or any(a >= b for a, b in zip(ids, ids[1:])):
        raise ValueError("missing or reordered core identities")
    trace, = (p for p in folder.glob("host-benchmark-*.csv") if not p.name.endswith("-source.csv"))
    host, frames, rejected = read(trace)
    supply = account(frames, rejected, ids[0], ids[-1], fps, 120)
    display = cadence(obs["samples"], fps, period)
    log = (folder/"wgc.txt").read_text(encoding="utf-8-sig")
    record = dict(trial=folder.name, link=link, fps=fps, clamp=game["gameFpsCap"],
                  game_p99=sorted(intervals)[ceil(len(intervals)*.99)-1],
                  **{k: row[k] for k in COLUMNS}, **display,
                  **{"core_"+k: supply[k] for k in (
                      "wgc_hz", "pickup_hz", "encode_hz", "retrieved", "emitted", "rejects",
                      "replacements", "unexplained", "supply_fraction")},
                  ingress_bytes=int(meta["video_ingress_bytes"]), target_kbps=int(host["bitrate_kbps"]),
                  fec_pct=int(host["rate_fec"]), cleanup=meta["benchmark_cleanup"],
                  foreground=log.count("foreground=true"), windows=log.count("foreground="),
                  unobserved_spans=len(obs["holes"]))
    incidents = analyze_run(folder, lambda *args: pair_details(*args, frames, times))
    if sum(r["core"] for r in incidents) != display["core_gaps50"]:
        raise ValueError("inconsistent incident count")
    if costs:
        record.update(result["costs"])
        record["arrival_p99"] = row["arrival_p99"]
        record["surface_p99"] = row["surface_p99"]
    return meta["run_id"], record, incidents


def rounded(row):
    return {k: round(v, 5) if isinstance(v, float) else v for k, v in row.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    seen, runs, gaps = set(), [], []
    fields = """start_s core display_gap_ms status delivery_screen game_peak_ms arrival_ms pickup_ms
              ready_ms send_end_ms last_kernel_ms complete_ms output_ms receipt_expected receipt_missing
              receipt_compressed control_send_end_ms control_last_kernel_ms""".split()
    for link, profile, fps, repeat in product(TRANSPORT, ("light", "ultra"), (60, 120), (1, 2)):
        name = f"{link}-{profile}{fps}-{repeat}"
        run_id, row, events = replay(args.archive/name, link, fps)
        if run_id in seen:
            raise ValueError(f"duplicate session in {name}")
        seen.add(run_id)
        runs.append(rounded(row))
        gaps.extend(rounded(dict(trial=name, **{k: e.get(k) for k in fields})) for e in events)
        print(name, flush=True)
    args.output.mkdir(parents=True, exist_ok=True)
    save_csv(args.output/"fold5-uncapped.csv", runs)
    with (args.output/"fold5-uncapped-gaps.csv").open("w", encoding="utf-8", newline="") as out:
        writer = csv.DictWriter(out, fieldnames=["trial", *fields], lineterminator="\n")
        writer.writeheader()
        writer.writerows(gaps)


if __name__ == "__main__":
    main()
