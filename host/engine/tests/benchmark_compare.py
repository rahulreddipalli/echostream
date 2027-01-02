"""Summarise archived benchmark runs. Keep incompatible profiles and rejected runs separate."""
import argparse
import csv
import json
from pathlib import Path
import re
from statistics import median

import game_profile
from receive_report import report


# Keep request identity even when two different hints yield the same final Hz.
# Session transitions are outcomes, so preserve them without selecting on them.
REQUEST_FIELDS = ("requested_host_hz", "requested_phone_hz", "requested_phone_highest",
                  "configured_rate_token", "requested_surface_hz", "phone_rate_selection",
                  "phone_rate_fallback", "surface_rate_hint", "capture_request", "capture_override",
                  "metered_bitrate_selected", "launch_transport", "network_hint", "network_hint_source",
                  "video_ingress_status", "video_ingress_transport")


def ingress_counts(meta, issues, warnings):
    fields = ("video_socket_reads", "video_socket_bytes", "video_ingress_reads",
              "video_ingress_bytes", "video_ingress_truncated", "video_ingress_changes")
    counts = {name: int(meta[name]) if name in meta else None for name in fields}
    status, route = meta.get("video_ingress_status"), meta.get("video_ingress_transport")
    if status == "single":
        reads, size, known, known_size, truncated, changes = counts.values()
        if (not reads or reads < 0 or size is None or size < reads or reads != known or
                size != known_size or truncated != 0 or changes != 0 or
                route not in ("Wi-Fi", "Ethernet", "Cellular")):
            issues.append("inconsistent video ingress coverage")
        elif meta.get("launch_transport") in ("Wi-Fi", "Ethernet", "Cellular",) and route != meta["launch_transport"]:
            warnings.append("video and launch interfaces differed")
    elif route:
        issues.append("unconfirmed video interface assignment")
    elif status:
        warnings.append("no single confirmed video ingress class")
    return counts


def session_evidence(meta, issues, warnings):
    cleanup = meta.get("benchmark_cleanup")
    if cleanup and cleanup not in ("closed", "already_idle"):
        warnings.append("benchmark cleanup " + cleanup)
    if meta.get("native_renderer") and meta["native_renderer"] != meta.get("renderer"):
        issues.append("native renderer mismatch")
    if meta.get("phone_rate_fallback") == "true":
        warnings.append("phone request fell back")
    if meta.get("surface_rate_hint") in ("failed", "invalid_surface", "unattempted"):
        warnings.append("video surface hint unavailable")
    changes = meta.get("display_or_rate_changes")
    if changes is not None and int(changes) > 0:
        warnings.append("display or rate changed since startup")
    hint_changes = meta.get("network_hint_changes")
    if hint_changes is not None and int(hint_changes) > 0:
        warnings.append("Android network hint changed since startup")
    if meta.get("launch_hint_conflict_seen") == "true":
        warnings.append("launch socket and network hint disagreed")
    if meta.get("network_hint") in ("VPN", "Multiple", "Unknown"):
        warnings.append("ambiguous Android network hint")
    return {key: meta.get(key) for key in REQUEST_FIELDS} | ingress_counts(meta, issues, warnings) | {
        "network_hint_changes": int(hint_changes) if hint_changes is not None else None,
        "launch_hint_conflict_seen": meta.get("launch_hint_conflict_seen"),
        "launch_hint_conflict": meta.get("launch_hint_conflict"),
        "display_or_rate_changes": int(changes) if changes is not None else None,
        "reported_refresh_hz": meta.get("reported_refresh_hz"),
        "native_renderer": meta.get("native_renderer"),
        "benchmark_cleanup": cleanup,
    }


WGC_FIELDS = ("wgc_interval_state", "wgc_config_fps", "wgc_pool",
              "wgc_requested_100ns", "wgc_reported_100ns")


def capture_interval(folder, issues, warnings):
    """Versioned WGC setup evidence. Do not assume the requested rate was applied."""
    result = dict.fromkeys(WGC_FIELDS)
    path = folder / "wgc.txt"
    if not path.is_file():
        return result
    lines = path.read_text(encoding="utf-8").splitlines()
    entries = [line.partition("Benchmark WGC interval_v=")[2] for line in lines
               if "Benchmark WGC interval_v=" in line]
    if not entries:
        return result
    if len(entries)!=1 or sum("Benchmark WGC output=" in line for line in lines)>1:
        issues.append("ambiguous WGC setup")
        return result
    match = re.fullmatch(r"1 fps=([1-9][0-9]{0,5}) pool=([1-9][0-9]{0,2}) "
                         r"state=(reported|query_failed|unavailable|set_failed|read_failed) "
                         r"requested_100ns=(-1|[0-9]{1,18}) reported_100ns=(-1|[0-9]{1,18})",entries[0])
    if not match:
        issues.append("malformed WGC setup")
        return result
    fps,pool,state,request,reported = match.groups()
    request,reported = int(request),int(reported)
    if ((state in ("query_failed","unavailable")) != (request == -1)
            or request == 0 or (state == "reported") != (reported >= 0)):
        issues.append("inconsistent WGC setup")
        return result
    if state!="reported":
        warnings.append("WGC update interval unverified")
    elif request!=reported:
        warnings.append("WGC update interval differs from request")
    return dict(zip(WGC_FIELDS,(state,int(fps),int(pool),request if request>=0 else None,
                               reported if reported>=0 else None)))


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
    evidence = session_evidence(meta, issues, warnings)
    evidence.update(capture_interval(folder,issues,warnings))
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
        evidence.update(game_profile.evidence(folder,game,issues,warnings))
        if not game or game.get("capturePrerollSeconds", 0) < 1 or game.get("resultAfterCaptureSeconds", 1) > 0:
            issues.append("incomplete scene")
        if not game_profile.numeric(game.get("gameFrameGenerationType")) or game["gameFrameGenerationType"] != 0:
            issues.append("frame generation unverified or active")
        if (game_profile.numeric(game.get("gameFpsCap")) and game["gameFpsCap"]>0
                and game_profile.numeric(game.get("gameAverageFps"))
                and game["gameAverageFps"] < game["gameFpsCap"] * .9975):
            warnings.append("source below cap")
    else:
        evidence.update(dict.fromkeys(game_profile.COLUMNS))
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
               capture_policy=meta.get("capture_policy"), transport=meta.get("transport"),
               transport_source=meta.get("transport_source"), settings_mode=meta.get("settings_mode"),
               pacing=meta["pacing"], ull=meta["ultra_low_latency"],
               lead=lead, lead_policy=meta.get("adaptive_lead_policy", "floor" if lead else None),
               kbps=meta["configured_bitrate_kbps"],
               video_kbps=host.get("bitrate_kbps"), stream_fps=fps, host_hz=host_hz, phone_hz=phone,
               cap=game.get("gameFpsCap") if game_profile.numeric(game.get("gameFpsCap")) else None,
               game_fps=game.get("gameAverageFps"),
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
    return row | evidence

PROFILE = ("workload", "decoder", "qti_hint", "width", "height", "codec", "renderer", "fullscreen", "pacing", "ull", "lead", "lead_policy",
           "kbps", "video_kbps", "stream_fps", "host_hz", "phone_hz", "cap",
           "capture_policy", "transport", "transport_source", "settings_mode") + REQUEST_FIELDS + WGC_FIELDS + game_profile.COLUMNS


def compare(rows):
    groups = {}
    for row in rows:
        if not row["issues"]:
            key = tuple(row.get(k) if k in REQUEST_FIELDS + WGC_FIELDS + game_profile.COLUMNS else row[k] for k in PROFILE)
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
    parser.add_argument("--uncapped-screen", action="store_true",
                        help="Require reported zero Cyberpunk clamp, VSync off and graphics evidence. "
                             "Does not establish GPU pressure, surplus or lack of external limiters.")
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
                if games:
                    trace, = folder.glob("*-android-[0-9]*[0-9].csv")
                    if len(games)!=1 or games[0].stem != trace.stem+"-game":
                        raise ValueError("mixed game evidence")
                game = json.loads(games[0].read_text(encoding="utf-8")) if len(games) == 1 else {}
                row = run_row(folder, data, game, observed_host(folder))
                if args.uncapped_screen:
                    row["issues"] = " | ".join(filter(None,[row["issues"],*game_profile.uncapped_issues(row)]))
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
