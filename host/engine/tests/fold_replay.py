"""Recompute published Fold cohorts from local archives. Export aggregate timings only."""
import argparse
import csv
from pathlib import Path
import re

from receive_report import report

DOCS = Path(__file__).resolve().parents[3] / "docs"


def load_csv(path):
    with path.open(encoding="utf-8-sig", newline="") as src:
        return list(csv.DictReader(src))


def save_csv(path, rows):
    with path.open("w", encoding="utf-8", newline="") as out:
        writer = csv.DictWriter(out, fieldnames=rows[0], lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def runs(cohort, root):
    for r in load_csv(DOCS / f"fold5-{cohort}.csv"):
        if cohort == "m410":
            name = r["trial"]
            if not re.fullmatch(r"(wired|wifi)-(old-[abc]|[ABCD][FZ]-[123])", name):
                raise ValueError(f"Unexpected trial {name}")
            path = root / name
            if r["build"] == "old":
                path = (root / "oldwifi" if r["link"] == "wifi" else root) / ("VF60-50" + name[-1])
            yield name, r["link"], path, r
        else:
            name = r["run"]
            if not re.fullmatch(r"V[BFZ](60|90|120)-50[abc]", name):
                raise ValueError(f"Unexpected trial {name}")
            yield name, "wired" if cohort == "m49e" else "wifi", root / name, None


def replay_row(cohort, name, link, result):
    replay = result["replay"]
    clock, deadline = replay["clock"], replay["deadline"]
    if clock["status"] != "ok":
        raise ValueError(f"{name} has no reliable clock join: {clock['status']}")
    row = dict(cohort=cohort, trial=name, link=link, fps=result["meta"]["requested_fps"],
               pacing=result["meta"]["pacing"], joined=clock["joined"], kernel=clock["kernel_frames"],
               causal_n=clock["causal_half_bound"]["count"], offline_n=clock["offline_half_bound"]["count"],
               causal_1ms=clock["causal_1ms"], offline_1ms=clock["offline_1ms"],
               causal_tenth_period=clock["causal_tenth_period"],
               causal_p95_ms=clock["causal_half_bound"].get("p95_ms"),
               offline_p95_ms=clock["offline_half_bound"].get("p95_ms"),
               midpoint_delta_p95_ms=clock["midpoint_difference"].get("p95_ms"),
               clock_reasons=" | ".join(f"{k}={v}" for k, v in sorted(clock["reasons"].items())),
               deadline=deadline["status"], decisions=deadline.get("decisions"),
               ready_n=deadline.get("ready_slack", {}).get("count"),
               ready_p50_ms=deadline.get("ready_slack", {}).get("p50_ms"),
               prior_cutoff_n=deadline.get("previous_cutoff_met"),
               shown_n=deadline.get("actual_minus_target", {}).get("count"),
               late_n=deadline.get("later_than_target"),
               recovery_eligible=bool(replay["gaps"]["integer_slots"]))
    return {k: round(v, 6) if isinstance(v, float) else v for k, v in row.items()}


def check_trial(r, result):
    meta = result["meta"]
    begin, end = (int(meta[k]) for k in ("benchmark_start_ns", "benchmark_end_ns"))
    gaps = result["replay"]["gaps"]["events"]
    metrics = dict(gaps50=len(gaps), core_gaps50=sum(e["core"] for e in gaps),
                   core_freezes=sum(e["core"] and e["end_ns"]-e["start_ns"] >= 100_000_000
                                    for e in gaps),
                   freezes=result["gaps_above_ms"]["100"],
                   fresh_presented_fps=result["diagnostics"]["presentations_with_handoff"] * 1e9 / (end-begin),
                   presented_fps=result["display"]["observed_presented_fps"],
                   output_p50=result["timing"]["output_to_display"]["p50_ms"],
                   arrival_p50=result["diagnostics"]["arrival_to_present_estimate"]["p50_ms"])
    for key, value in metrics.items():
        if abs(value - float(r[key])) > 0.00001:
            raise ValueError(f"{r['trial']} {key} changed: {r[key]} vs {value}")


def gap_rows(name, result):
    begin = int(result["meta"]["benchmark_start_ns"])
    stalls = {gap["present_ns"]: gap["next_frame_packets"]
              for gap in result["cadence_incidents"] if "next_frame_packets" in gap}
    for event, original in zip(result["replay"]["gaps"]["events"], result["incidents"], strict=True):
        pair = event["spacing"]
        start, end = event["start_ns"], event["end_ns"]
        row = dict(trial=name, start_s=round((start-begin)/1e9, 6), end_s=round((end-begin)/1e9, 6),
                   core=int(event["core"]), gap_ms=round((end-start)/1e6, 4))
        for stage in ("wgc_arrival", "handoff", "encode", "send", "kernel", "read", "complete", "unit", "output"):
            row[stage + "_interval_ms"] = round(original[stage], 4) if stage in original else None
        # First-packet intervals can look excellent during a burst that stalls
        # partway through the frame. Retain the matched receive-call evidence.
        packets = stalls.get(start, {})
        row.update(span_uncertain=int(event["unobserved"]), pair_status=pair["status"],
                   paired_send_ms=pair.get("send_ms"), paired_kernel_ms=pair.get("kernel_ms"),
                   spacing_change_ms=pair.get("spacing_change_ms"),
                   next_frame_read_gap_ms=packets.get("max_read_gap_ms"),
                   kernel_at_read_gap_ms=packets.get("kernel_gap_at_max_read_ms"),
                   recv_call_ms=packets.get("recv_call_at_max_read_ms"))
        yield row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("m410", "m49", "m49e"):
        parser.add_argument("--" + key, type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    summaries, gaps, clusters = [], [], []
    for cohort in ("m410", "m49", "m49e"):
        for name, link, path, trial in runs(cohort, getattr(args, cohort)):
            print(cohort, name, flush=True)
            result = report(path, replay=True)
            summaries.append(replay_row(cohort, name, link, result))
            if trial:
                check_trial(trial, result)
                gaps.extend(gap_rows(name, result))
                for cluster in result["replay"]["gaps"]["clusters"]:
                    clusters.append(dict(trial=name, **cluster))
    args.output.mkdir(parents=True, exist_ok=True)
    save_csv(args.output / "fold5-m410-gaps.csv", gaps)
    save_csv(args.output / "fold5-m410-clusters.csv", clusters)
    save_csv(args.output / "fold5-clock-replay.csv", summaries)


if __name__ == "__main__":
    main()
