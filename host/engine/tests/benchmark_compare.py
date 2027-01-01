"""Summarise archived benchmark runs. Keep incompatible profiles and rejected runs separate."""
import argparse
import csv
import json
from pathlib import Path
import re
from statistics import median

from receive_report import report


def observed_host(folder):
    log = folder / "wgc.txt"
    if not log.exists():
        return None
    outputs = [line for line in log.read_text(encoding="utf-8").splitlines()
               if "Benchmark WGC output=" in line]
    if not outputs or "same_monitor=true" not in outputs[-1]:
        return None
    match = re.search(r"\bhz=(\d+(?:\.\d+)?)", outputs[-1])
    return float(match[1]) if match else None


def run_row(folder, data, game, host_hz):
    meta, host = data["meta"], data["host"]
    d, timing, diag = data["display"], data["timing"], data["diagnostics"]
    periods = d["display_refresh_periods_ns"]
    phone = round(1e9 / periods[0], 2) if len(periods) == 1 and periods[0] else None
    fps = float(meta["requested_fps"])
    workload = meta["requested_workload"]
    seconds = (int(meta["benchmark_end_ns"]) - int(meta["benchmark_start_ns"])) / 1e9
    issues, warnings = [], []
    if host and (host.get("workload") != workload or
                 any(host.get(k) != meta[k] for k in ("width", "height"))):
        issues.append("host workload or resolution mismatch")
    if not host or not diag["handoff_to_present_estimate"]["count"]:
        issues.append("no aligned host")
    if not host_hz:
        issues.append("unverified host display")
    if not phone:
        issues.append("variable or unknown phone refresh")
    for name, actual in (("host", host_hz), ("phone", phone)):
        request = int(meta.get(f"requested_{name}_hz", 0))
        if request and actual and abs(actual - request) > request * .004:
            issues.append(name + " refresh mismatch")
    if host and abs(float(host["framerate"]) - fps) > fps * .004:
        issues.append("stream FPS mismatch")
    if workload == "cyberpunk":
        if not game or game.get("capturePrerollSeconds", 0) < 1 or game.get("resultAfterCaptureSeconds", 1) > 0:
            issues.append("incomplete scene")
        if game.get("gameFrameGenerationType") != 0:
            issues.append("frame generation unverified or active")
        if game.get("gameFpsCap") and game["gameAverageFps"] < game["gameFpsCap"] * .9975:
            warnings.append("source below cap")
    if diag["wgc_timestamp_after_arrival"]:
        warnings.append("WGC timestamp can follow callback")
    if not diag["source_samples_in_scene"]:
        warnings.append("no WGC timestamps")
    if (d.get("presentation_coverage") or 0) < .999 or d.get("possibly_unobserved_refresh_slots"):
        warnings.append("limited presentation coverage")
    if data["packet"]["omitted_full_session"]:
        warnings.append("packet trace truncated")
    if int(meta["dropped"]) or int(host.get("loss", 0)):
        warnings.append("trace events lost")
    if (timing["clock_half_bound"].get("p95_ms") or float("inf")) > 1:
        warnings.append("clock half-bound exceeds 1 ms")
    # Preserve the old tenths column (including 7.5 for a 0.75 lead).
    hundredths = meta.get("adaptive_lead_hundredths")
    lead = str(int(hundredths) / 10).removesuffix(".0") if hundredths else meta.get("adaptive_lead_tenths")
    row = dict(run=folder.name, issues=" | ".join(issues), warnings=" | ".join(warnings),
               workload=workload, width=meta["width"], height=meta["height"], codec=meta["codec"],
               decoder=meta["decoder"], qti_hint=meta.get("qti_low_latency_hint"),
               renderer=meta["renderer"], fullscreen=meta.get("fullscreen", "false"),
               pacing=meta["pacing"], ull=meta["ultra_low_latency"],
               lead=lead, lead_policy=meta.get("adaptive_lead_policy", "floor" if lead else None),
               kbps=meta["configured_bitrate_kbps"],
               video_kbps=host.get("bitrate_kbps"), stream_fps=fps, host_hz=host_hz, phone_hz=phone,
               cap=game.get("gameFpsCap"), game_fps=game.get("gameAverageFps"),
               handoff_fps=diag["handoffs_in_scene"] / seconds,
               handoff_jitter=diag["handoff_intervals"].get("stddev_ms"),
               handoff_gaps=diag["handoff_gaps_over_1_5_periods"],
               earlier_deadline_pct=(100 * diag["prior_deadline_met_at_release"] / diag["deadline_samples"]
                                     if diag["deadline_samples"] and phone else None),
               fresh_presented_fps=diag["presentations_with_handoff"] / seconds,
               presented_fps=d["observed_presented_fps"], coverage=d["presentation_coverage"],
               uniform_pct=diag["uniform_percent"], legal_pct=diag["legal_percent"],
               jitter_ms=d["compositor_intervals"]["stddev_ms"],
               intervals_p99=d["compositor_intervals"]["p99_ms"],
               worst_ms=d["compositor_intervals"]["max_ms"],
               gaps_1_5=diag["gaps_over_1_5_periods"], freezes=data["gaps_above_ms"]["100"],
               missing_packets=data["network"]["missing_packets"],
               missing_frames=data["network"]["missing_frames"],
               host_loss=int(host.get("loss", 0)), android_loss=int(meta["dropped"]),
               replacements=diag["overwrites_before_accepted_pickups"], rejected=diag["early_rejects"],
               wgc_samples=diag["source_to_present_estimate"]["count"],
               matched=d["matched_video_frames"], late_slots=diag["late_by_half_refresh"])
    for label, dist in (
        ("handoff", diag["handoff_to_present_estimate"]), ("wgc", diag["source_to_present_estimate"]),
        ("arrival", diag["arrival_to_present_estimate"]), ("age", diag["arrival_to_handoff"]), ("pickup", diag["queue_to_pickup"]),
        ("offset", diag["source_to_queue"]), ("wake_error", diag["wake_error"]), ("slack", diag["deadline_slack_at_output"]),
        ("first_packet", d["first_packet_to_present"]), ("surface", d["surface_submission_to_present"]),
        ("assembly", timing["first_read_to_complete"]), ("send_kernel", timing["send_to_kernel_estimate"]),
        ("decode", timing["codec_queued_to_output"]), ("clock", timing["clock_half_bound"]),
    ):
        for p in ("p50", "p95", "p99"):
            row[label + "_" + p] = dist.get(p + "_ms")
    return row

PROFILE = ("workload", "decoder", "qti_hint", "width", "height", "codec", "renderer", "fullscreen", "pacing", "ull", "lead", "lead_policy",
           "kbps", "video_kbps", "stream_fps", "host_hz", "phone_hz", "cap")


def compare(rows):
    groups = {}
    for row in rows:
        if not row["issues"]:
            key = tuple(row[k] for k in PROFILE)
            groups.setdefault(key, {}).setdefault(row["cohort"], []).append(row)
    for key, cohorts in groups.items():
        for name, records in cohorts.items():
            for metric in records[0]:
                if metric in PROFILE:
                    continue
                values = [r[metric] for r in records if isinstance(r[metric], (int, float))]
                if not values:
                    continue
                prior = [r[metric] for r in cohorts.get("baseline", [])
                         if isinstance(r[metric], (int, float))]
                yield dict(zip(PROFILE, key)) | dict(cohort=name, metric=metric, n=len(values),
                    minimum=min(values), median=median(values), maximum=max(values),
                    delta=median(values) - median(prior) if prior and name != "baseline" else None)


def write_csv(path, rows):
    with path.open("w", newline="", encoding="utf-8") as out:
        if rows:
            writer = csv.DictWriter(out, fieldnames=rows[0].keys())
            writer.writeheader()
            writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runs", nargs="+", type=Path, help="one directory per run")
    parser.add_argument("--baseline", nargs="+", type=Path, default=[])
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    rows, seen, failures = [], set(), []
    for cohort, folders in (("baseline", args.baseline), ("current", args.runs)):
        for folder in folders:
            try:
                data = report(folder)
                run_id = data["meta"]["run_id"]
                if run_id in seen:
                    raise ValueError("duplicate run")
                games = list(folder.glob("*-game.json"))
                game = json.loads(games[0].read_text(encoding="utf-8")) if len(games) == 1 else {}
                row = run_row(folder, data, game, observed_host(folder))
                seen.add(run_id)
                rows.append({"cohort": cohort, **row})
                print(cohort, folder.name, row["issues"] or "included", flush=True)
            except (ValueError, KeyError, OSError, TypeError) as error:
                failures.append(dict(cohort=cohort, run=folder.name, error=str(error)))
    write_csv(args.output / "runs.csv", rows)
    write_csv(args.output / "comparison.csv", list(compare(rows)))
    write_csv(args.output / "errors.csv", failures)
    if failures or any(row["issues"] for row in rows):
        raise SystemExit("Review excluded or unreadable runs in runs.csv and errors.csv")


if __name__ == "__main__":
    main()
