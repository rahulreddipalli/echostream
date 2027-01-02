"""Repeatable M6.1 service and fault schedules. No network I/O, integer ns."""
from collections import defaultdict
from dataclasses import dataclass
from hashlib import sha256
from heapq import merge
from random import Random

from delivery_model import Frame, LIVE, MS, Path, Server, sends, workload
from delivery_pairs import host_batches
from order_observations import observations
from trace_report import read_trace

CASES = ("clean", "variation", "isolated", "burst", "reorder", "stall", "step", "competing")


@dataclass(frozen=True)
class Plan:
    # (target ns, original packet ordinal) after virtual service
    packets: tuple
    size: int
    count: int
    competition: int
    faults: tuple
    service: tuple
    requests: tuple  # source time indexed by original ordinal, including erasures

    def digest(self):
        return sha256(repr(self).encode("ascii")).hexdigest()


def source(folder):
    """A short one-block workload using measured supply gaps and exact shard counts."""
    host, = (p for p in folder.glob("host-benchmark-*.csv") if not p.name.endswith("-source.csv"))
    meta, rows = read_trace(host)
    batches = host_batches(rows)
    size = int(meta["rate_packet"])+16
    if meta["rate_prefix"] != "0" or not 512 <= size <= 1450:
        raise ValueError("unsupported packet format")
    start = next(f for t, f in observations(folder)["samples"] if t >= 10000*MS and f is not None)
    origin = batches[start]["start"]
    frames = []
    for f in range(start, max(batches)+1):
        b = batches[f]
        t = b["start"]-origin
        if t >= 1800*MS:
            return frames, size
        if b["count"] != 1:
            raise ValueError("cannot infer multi-block layout")
        frames.append(Frame(t, ((b["packets"]-b["fec"], b["fec"]),)))
    raise ValueError("short trace")


def schedule(frames, size, case, seed, policy=LIVE):
    """Share packet ordinals and service time epochs across sender policies."""
    if case not in CASES or not frames or not 512 <= size <= 1450:
        raise ValueError("bad link scenario")
    total = sum(d+p for f in frames for d, p in f.blocks)
    if total < 100 or frames[-1].ready < 1000*MS:
        raise ValueError("insufficient workload")
    rng = Random(seed)
    index = rng.randrange(total//4, total//2)
    at = rng.randrange(350, 650)*MS
    service = ((0, 940),)
    faults = {}
    background = ()
    if case == "variation":
        # Positive transit variation. Permit overtaking and measure it.
        faults = {i: rng.randrange(1, 4*MS) for i in range(0, total, 37)}
    elif case == "isolated":
        faults[index] = None
    elif case == "burst":
        faults = dict.fromkeys(range(index, index+9))
    elif case == "reorder":
        faults[index] = 3*MS
    elif case in ("stall", "step"):
        service = ((0, 940), (at, 0 if case == "stall" else 24), (at+85*MS, 940))
    elif case == "competing":
        # Fixed-size cross traffic at 80 Mbps shares a 96 Mbps FIFO. These
        # packets consume virtual service only. Never flood a physical link.
        service = ((0, 96),)
        background = range(at, at + 120*MS, size*8000//80)
    server = Server(Path(case, service), size)
    video = ((t, n) for _, _, t, n, _ in sends(frames, size, policy))
    packets, requests = [], []
    ordinal = 0
    for t, count in merge(video, ((t, 0) for t in background)):
        if not count:
            server.offer(t)
            continue
        for _ in range(count):
            requests.append(t)
            due = server.offer(t)
            extra = faults.get(ordinal, 0)
            if extra is not None:
                packets.append((due+extra, ordinal))
            ordinal += 1
    return Plan(tuple(sorted(packets)), size, total, len(background),
                tuple(faults.items()), service, tuple(requests))


def exposure():
    """Synthetic demand sensitivity, not an estimate of actual timer waits."""
    for fps in (60000/1001, 60, 90, 120):
        for rate in (15, 50, 100):
            batches = defaultdict(list)
            for seed in (7, 31, 101, 137):
                frames = workload(seed, fps, rate, 1408, 6)
                for i, _, t, _, _ in sends(frames, 1408):
                    batches[seed, i].append(t)
            yield (round(fps, 2), rate, len(batches), sum(len(v) > 1 for v in batches.values()),
                   sum(len(set(v)) > 1 for v in batches.values()))


if __name__ == "__main__":
    print("fps,payload_mbps,frames,multiple_batches,multiple_due_times")
    for row in exposure():
        print(*row, sep=",")
