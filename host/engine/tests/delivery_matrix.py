"""Uncapped M3.1 observer crossover. Reject mixed configurations before pooling."""
import argparse
import csv
from pathlib import Path
import re

from capture_factorial import audit_trial
from delivery_localize import localize
from fold_replay import save_csv
from send_timing_report import summarize
from trace_report import read_trace
from uncapped_matrix import rounded


def design(index):
    if not 1 <= index <= 16:
        raise ValueError("unexpected trial")
    # Each transport sees each game profile under all four observer settings.
    return ("wifi" if index <= 4 or index > 12 else "wired",
            "light" if index % 2 else "ultra",
            index in (2, 3, 5, 8, 10, 11, 13, 16),
            5 <= index <= 8 or index > 12)


def audit(folder, followup=False):
    number = int(folder.name.split("-")[0])
    if followup:
        if number not in (17, 18, 19):
            raise ValueError("unknown timestamp control")
        link, profile, sender, receiver = "wired", "ultra", False, number == 18
    else:
        link, profile, sender, receiver = design(number)
    name = f"{number:02}-{profile}-D-F-{link}"
    if folder.name.split("-r")[0] != name:
        raise ValueError("wrong trial")
    source, = (p for p in folder.glob("host-benchmark-*.csv") if not p.name.endswith("-source.csv"))
    trace, = folder.glob("*-android-[0-9]*[0-9].csv")
    meta, _ = read_trace(trace)
    host, rows = read_trace(source)
    timed = summarize(host, rows)
    if timed["status"] not in (("ok", "partial") if sender else ("unavailable",)):
        raise ValueError(f"unexpected sender trace {timed['status']}")
    if receiver != ("stamp_audit" in meta) or receiver and meta["stamp_audit"] not in ("observed", "partial"):
        raise ValueError("missing or unexpected timestamp audit")
    key, row, events = audit_trial(folder, profile, "D", "F", link, True)
    if (row["target_kbps"] != 38988 or row["fec_pct"] != 20 or meta.get("metered_bitrate_selected") != "false"
            or meta.get("video_ingress_changes") != "0" or meta.get("video_ingress_truncated") != "0"
            or meta.get("observed_submit_path") != "direct" or meta.get("recovery_path") != "rfi"):
        raise ValueError("changed quality, route or decoder path")
    row.update(sender=int(sender), receiver=int(receiver), timing=timed["status"],
               valid_timed=timed.get("valid"), timed_total=timed.get("observed"))
    for field in ("launch_transport", "network_hint", "launch_hint_conflict_seen", "video_ingress_transport",
                  "video_ingress_reads", "observed_submit_path", "recovery_path", "speculative_frames",
                  "speculative_assembled", "deferred_frames", "deferred_assembled"):
        row[field] = meta.get(field)
    for field in ("audit", "samples", "pairs", "resets", "invalid", "raw_ties", "raw_back",
                  "mapped_back", "tie_back", "outside", "max_width_ns", "max_back_ns"):
        row["stamp_"+field] = meta.get("stamp_"+field)
    return key, row, events


SNAPSHOT = r"(?m)^\d\d-\d\d \d\d:\d\d:\d\d\.\d+\s*$"


def scan_delta(text):
    # The Android history is a rolling buffer. Its rec[N] labels move when
    # later entries arrive. Require overlapping timestamps to detect wrap.
    history = re.split(SNAPSHOT, text)[1:]
    if len(history) != 2:
        return None
    before, after = [
        set(re.findall(r"time=(\d\d-\d\d \d\d:\d\d:\d\d\.\d+).*CMD_START_SINGLE_SCAN", part))
        for part in history]
    return len(after-before) if before & after else None


def context(folder, link):
    text = (folder/"observer.txt").read_text()
    blocks = re.split(SNAPSHOT, text)[1:]
    if len(blocks) < 3 or not all("Locks held:" in sample for sample in blocks):
        raise ValueError("missing lock samples")
    lock = ["EchoStream:Video type=4 " in sample for sample in blocks]
    conditions = (folder/"conditions.txt").read_text()
    rssi = list(map(int, re.findall(r"RSSI: (-?\d+)", conditions)))
    temp = list(map(int, re.findall(r"temperature: (\d+)", conditions)))
    thermal = list(map(int, re.findall(r"Thermal Status: (\d+)", conditions)))
    new_scans = scan_delta((folder/"scans.txt").read_text())
    with (folder/"both.csv").open(encoding="utf-8-sig") as src:
        rows = list(csv.DictReader(src))
    def delta(name):
        values = [int(r["SentBytes"]) for r in rows if r["Name"] == name]
        if len(values) < 2 or values != sorted(values):
            raise ValueError("missing or reset interface counters")
        return values[-1]-values[0]
    if delta("WiFi" if link == "wifi" else "Ethernet") < 60000000:
        raise ValueError("low interface traffic")
    freq = set(re.findall(r"Frequency: (\d+)", text))
    return dict(lock_before=int(lock[0]), lock_seen=sum(lock[1:-1]), lock_checks=len(lock)-2,
                lock_after=int(lock[-1]), scan_requests=new_scans, usb_powered=int(all(
                    "USB powered: true" in x for x in blocks)), min_rssi=min(rssi), max_rssi=max(rssi),
                freq_mhz=next(iter(freq)) if len(freq) == 1 else None, max_thermal=max(thermal),
                start_c=temp[0]/10, end_c=temp[-1]/10, tx_wifi=delta("WiFi"), tx_ethernet=delta("Ethernet"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--followup", action="store_true", help="separate wired stamp off/on/off check")
    args = parser.parse_args()
    ids, results, incidents, holds = set(), [], [], []
    for folder in sorted(args.archive.glob("[0-9][0-9]-*")):
        if not (folder/"pass.txt").exists():
            continue
        if (int(folder.name[:2]) > 16) != args.followup:
            continue
        key, row, events = audit(folder, args.followup)
        if not key or key in ids or int(folder.name[:2]) != len(results)+(17 if args.followup else 1):
            raise ValueError("missing or duplicate run")
        ids.add(key)
        long = []
        detail = localize(folder, long)
        if row["core_holds3"] != len(long):
            raise ValueError("inconsistent display periods")
        holds.extend(rounded(dict(trial=folder.name, **item)) for item in long)
        results.append(rounded(row | context(folder, row["link"]) | detail))
        incidents.extend(events)
        print(folder.name, flush=True)
    if len(results) != (3 if args.followup else 16):
        raise ValueError("incomplete matrix")
    save_csv(args.output, results)
    if incidents:
        save_csv(args.output.with_name(args.output.stem+"-gaps.csv"), incidents)
    if holds:
        save_csv(args.output.with_name(args.output.stem+"-holds.csv"), holds)


if __name__ == "__main__":
    main()
