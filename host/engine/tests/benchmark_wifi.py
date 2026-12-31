"""Extract Wi-Fi scan times over ADB. Never persist raw service dumps or network IDs."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import subprocess


def clock_offset(snapshot):
    # Android PowerManagerService reports uptimeMillis and relative ages.
    lines = snapshot.strip().splitlines()
    match = re.search(r"mLastWakeTime=(\d+) \((\d+) ms ago\)", snapshot)
    if not match or not lines or not all(re.fullmatch(r"\d+\.\d+", s) for s in (lines[0], lines[-1])):
        raise ValueError("Cannot align phone uptime to wall time")
    before, after = float(lines[0]), float(lines[-1])
    if not 0 <= after - before <= 0.25:
        raise ValueError("Phone clock sample outside tolerance")
    uptime = sum(map(int, match.groups())) / 1000
    return (before + after) / 2 - uptime, (after - before) / 2 + .001


def scan_windows(dump, now):
    start = None
    scans = []
    pattern = (r"time=(\d\d-\d\d \d\d:\d\d:\d\d\.\d+) .*?dest=(ScanningState|IdleState) "
               r"what=(WifiScanner.CMD_START_SINGLE_SCAN|CMD_SCAN_RESULTS_AVAILABLE)\b")
    for timestamp, state, event in re.findall(pattern, dump):
        wall = datetime.strptime(f"{now.year}-{timestamp}", "%Y-%m-%d %H:%M:%S.%f").replace(tzinfo=now.tzinfo)
        if (wall - now).total_seconds() > 86400:
            wall = wall.replace(year=now.year - 1)
        if state == "ScanningState" and event == "WifiScanner.CMD_START_SINGLE_SCAN":
            start = wall
        elif state == "IdleState" and event == "CMD_SCAN_RESULTS_AVAILABLE" and start:
            if 0 < (wall - start).total_seconds() < 120:
                scans.append((start.timestamp(), wall.timestamp()))
            start = None
    return scans


def correlate(report, offset, error, windows):
    begin = int(report["meta"]["benchmark_start_ns"]) / 1e9 + offset
    end = int(report["meta"]["benchmark_end_ns"]) / 1e9 + offset
    relevant = [(a - begin, b - begin) for a, b in windows if a < end and b > begin]
    freezes = [(event["present_ns"] / 1e9 + offset - begin)
               for event in report["incidents"] if event["gap_ms"] >= 100]
    return {"run": report["meta"]["run_id"], "clock_sample_half_width_s": error,
            "scan_windows_s": relevant, "freeze_onsets_s": freezes,
            "inside": sum(any(a + error <= x <= b - error for a, b in relevant) for x in freezes),
            "boundary_uncertain": sum(any(min(abs(x-a), abs(x-b)) <= error for a, b in relevant)
                                      for x in freezes)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", default="adb")
    parser.add_argument("--serial", required=True)
    parser.add_argument("reports", nargs="+", type=Path)
    args = parser.parse_args()

    def shell(command):
        return subprocess.check_output([args.adb, "-s", args.serial, "shell", command],
                                       timeout=15, encoding="utf-8", errors="replace")

    offset, error = clock_offset(shell("date +%s.%N; dumpsys power | grep mLastWakeTime=; date +%s.%N"))
    local_now = datetime.strptime(shell("date +%Y-%m-%dT%H:%M:%S%z").strip(), "%Y-%m-%dT%H:%M:%S%z")
    windows = scan_windows(shell("dumpsys wifiscanner"), local_now)
    if not windows:
        raise SystemExit("No compatible completed scan history available")
    print(json.dumps({"sample_utc": local_now.astimezone(timezone.utc).isoformat(),
                      "uptime_offset_s": offset, "runs": [
                          correlate(json.loads(path.read_text(encoding="utf-8-sig")), offset, error, windows)
                          for path in args.reports]}, indent=2))
