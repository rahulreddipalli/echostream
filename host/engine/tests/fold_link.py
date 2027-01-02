"""Opt-in private two-endpoint M6.1 replay. Requires an already authorized ADB phone."""
import argparse
from ipaddress import IPv4Address, IPv4Network
from pathlib import Path
import random
import socket
import struct
import subprocess
import time

from capture_factorial import pct
from delivery_model import ARMS, MS
from fold_replay import save_csv
from link_conditions import CASES, schedule, source
from uncapped_matrix import rounded

RECEIVER = "/data/local/tmp/echostream-fold-receipt"
SAMPLE = struct.Struct("<QQQ")
PRIVATE = tuple(map(IPv4Network, ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")))


def check_peer(host, phone, route):
    if host == phone or not any(host in net and phone in net for net in PRIVATE):
        raise ValueError("expected two private endpoints")
    tokens = route.split()
    if not tokens or tokens[0] != str(host) or "src" not in tokens or tokens[tokens.index("src")+1:][:1] != [str(phone)]:
        raise ValueError("destination is not the selected phone on this route")


def relative(plan, observed):
    # Compare the final observed packet per source batch. One physical packet
    # miss invalidates that batch. Intended erasures never enter either arm.
    frames = {}
    for i, t in enumerate(plan.requests):
        if i in observed:
            frames[t] = max(frames.get(t, 0), observed[i])
    epochs = sorted(set(plan.requests))
    missing = {plan.requests[i] for _, i in plan.packets if i not in observed}
    points = {j: dict(returned=t, last=frames[t]) for j, t in enumerate(epochs)
              if t in frames and t not in missing}
    # Fixed short window to cover the first fault at 350 ms. The real-game
    # rolling estimator uses a longer history.
    base = [v for v in points.values() if v["returned"] < 250*MS]
    if len(base) < 10:
        raise ValueError("insufficient pre-event reference")
    ref = min(base, key=lambda p: p["last"]-p["returned"])
    ages = [(p["last"]-ref["last"])-(p["returned"]-ref["returned"]) for p in points.values()]
    return max(ages)/MS


def measure(plan, sent, samples):
    due = dict((i, t) for t, i in plan.packets)
    ids = [i for i, _, _ in samples]
    if (not samples or len(set(ids)) != len(ids) or set(ids)-due.keys() or
            list(sent) != list(due) or not all(k and r for _, k, r in samples)):
        raise ValueError("unexpected packet identities or missing timestamp")
    error = [(sent[i]-t)/MS for i, t in due.items()]
    def gap(series):
        return max((b-a for a, b in zip(series, series[1:])), default=0)/MS
    def reversals(series):
        return sum(b < a for a, b in zip(series, series[1:]))
    stamps = [k for _, k, _ in samples]
    reads = [r for _, _, r in samples]
    return rounded(dict(digest=plan.digest(), generated=plan.count, virtual_competitors=plan.competition,
                        model_peak_ms=relative(plan, due), request_peak_ms=relative(plan, sent),
                        observed_peak_ms=relative(plan, {i: k for i, k, _ in samples}),
                        injected_drops=plan.count-len(due), additional_missing=len(due)-len(samples),
                        planned_reverse=reversals(list(due)), observed_reverse=reversals(ids),
                        raw_back=reversals(stamps), planned_gap_ms=gap(list(due.values())),
                        actual_request_gap_ms=gap(list(sent.values())), kernel_gap_ms=gap(stamps),
                        read_gap_ms=gap(reads), late_p99_ms=pct(error, 99), late_max_ms=max(error)))


def play(plan, adb, host, phone, large=False):
    if not (100 <= len(plan.packets) <= 20000 and 512 <= plan.size <= 1450 and
            1000*MS <= plan.packets[-1][0] <= 2500*MS):
        raise ValueError("outside probe envelope")
    route = subprocess.check_output([adb, "shell", "ip", "route", "get", str(host)], timeout=5, text=True)
    check_peer(host, phone, route)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind((str(host), 0))
        cmd = [adb, "exec-out", RECEIVER, str(phone), str(host), str(sock.getsockname()[1]),
               str(len(plan.packets)), str(int(large))]
        with subprocess.Popen(cmd, stdout=subprocess.PIPE) as proc:
            hello = proc.stdout.readline().split()
            if len(hello) != 3 or hello[0] != b"ready" or not 1024 <= int(hello[1]) <= 65535:
                raise ValueError("receiver did not bind")
            sock.connect((str(phone), int(hello[1])))
            sent = {}
            buf = bytearray(plan.size)
            buf[:4] = b"ECH6"
            zero = time.perf_counter_ns()
            for t, i in plan.packets:
                struct.pack_into("!I", buf, 4, i)
                left = t+zero-time.perf_counter_ns()
                if left > MS:
                    time.sleep((left-500000)/1e9)
                while time.perf_counter_ns() < zero+t:
                    pass
                sent[i] = time.perf_counter_ns()-zero
                if sock.send(buf) != len(buf):
                    raise ValueError("short UDP request")
            header = proc.stdout.readline().split()
            data = proc.stdout.read()
            if (proc.wait(timeout=5) or len(header) != 3 or header[0] != b"samples" or
                    int(header[1])*SAMPLE.size != len(data)):
                raise ValueError("incomplete receiver output")
    return dict(rcvbuf=int(hello[2]), overflow=int(header[2]), **measure(plan, sent, list(SAMPLE.iter_unpack(data))))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trial", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("host", type=IPv4Address)
    parser.add_argument("phone", type=IPv4Address)
    parser.add_argument("--adb", default="adb")
    parser.add_argument("--large", action="store_true", help="request a larger lab-socket buffer")
    parser.add_argument("--drain", action="store_true", help="repeat queue drains and clean controls")
    args = parser.parse_args()
    frames, size = source(args.trial)
    results = []
    cases = list(CASES)
    random.Random(31).shuffle(cases)
    for block, seed in enumerate((31, 137)):
        for i in (range(len(cases)) if not block else reversed(range(len(cases)))):
            case = cases[i]
            if args.drain and case not in ("competing", "stall", "step", "clean"):
                continue
            # A schedule contrast, never a player pacing setting.
            policies = (ARMS[0], ARMS[-1])
            for policy in (policies if (i+block)%2 else policies[::-1]):
                plan = schedule(frames, size, case, seed, policy)
                row = play(plan, args.adb, args.host, args.phone, args.large)
                results.append(dict(seed=seed, case=case, policy=policy.name, **row))
                save_csv(args.output, results)
                print(seed, case, policy.name, row["additional_missing"], row["late_p99_ms"], flush=True)


if __name__ == "__main__":
    main()
