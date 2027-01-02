"""Recheck the missing M4.10 cells separately. Never append to the frozen cohort."""
import argparse
import json
from pathlib import Path

from benchmark_compare import observed_host, run_row
from fold_replay import gap_rows, save_csv
from order_observations import observations
from receive_report import report
from uncapped_matrix import COLUMNS, cadence, rounded

ORDER = "AZ-2 BZ-2 AF-2 BZ-3 CF-3 AF-3 DZ-3 AZ-3 DF-3 BF-3 CZ-3".split()


def audit(folder, cell):
    game, = folder.glob("*-game.json")
    game = json.loads(game.read_text(encoding="utf-8-sig"))
    data = report(folder, replay=True)
    row = run_row(folder, data, game, observed_host(folder))
    meta = data["meta"]
    cap = 120 if cell[0] in "AB" else 60
    capture = "source" if cell[0] in "AC" else "legacy"
    policy = "floor" if cell[1] == "F" else "budget_only"
    expected = dict(capture_policy=capture, capture_override="false", adaptive_lead_policy=policy,
                    fullscreen="true", pacing="adaptive", codec="256", renderer="surface_view",
                    configured_bitrate_kbps="50000", width="2560", height="1440", settings_mode="custom",
                    requested_host_hz="120", requested_phone_hz="120", requested_workload="cyberpunk",
                    ultra_low_latency="true", qti_low_latency_hint="true")
    if policy == "floor":
        expected.update(adaptive_lead_hundredths="110")
    if row["issues"] or any(meta.get(k) != v for k, v in expected.items()):
        raise ValueError(f"{cell} profile mismatch")
    if (row["cap"], row["stream_fps"], row["host_hz"], row["phone_hz"]) != (cap, 60, 120, 120):
        raise ValueError(f"{cell} rate mismatch")
    if game["gameFrameGenerationType"] != 0 or game["capturePrerollSeconds"] < 1 or game["resultAfterCaptureSeconds"] > 0:
        raise ValueError(f"{cell} scene mismatch")
    log = (folder/"wgc.txt").read_text(encoding="utf-8-sig")
    route = [line.split() for line in (folder/"route.txt").read_text().splitlines()]
    if (any(r[3] != "WiFi" for r in route) or int(route[-1][4])-int(route[0][4]) < 60000000 or
            not 0 <= int(route[-1][2])-int(route[0][2]) < 50000000):
        raise ValueError(f"{cell} route mismatch")
    if log.count("foreground=false") < 50 or "foreground=true" in log:
        raise ValueError(f"{cell} focus mismatch")
    obs = observations(folder)
    display = cadence(obs["samples"], 60, obs["periods"][0])
    record = dict(trial=folder.name, capture=capture, policy=policy, cap=cap, focus="background",
                  output_p50=data["timing"]["output_to_display"]["p50_ms"],
                  **{k: row[k] for k in COLUMNS}, **display)
    return meta["run_id"], rounded(record), list(gap_rows(folder.name, data))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    seen, rows, events = set(), [], []
    for cell in ORDER:
        folder = args.archive / ("wifi-"+cell)
        if not (folder/"pass.txt").exists():
            raise ValueError(f"missing trial {cell}")
        identity, row, gaps = audit(folder, cell)
        if not identity or identity in seen:
            raise ValueError("missing or repeated session")
        seen.add(identity)
        rows.append(row)
        events.extend(gaps)
    save_csv(args.output, rows)
    if events:
        save_csv(args.output.with_name(args.output.stem+"-gaps.csv"), events)


if __name__ == "__main__":
    main()
