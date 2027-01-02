"""Offline packet-pacing counterfactuals. Times in ns. Never opens a socket.

The sender follows the packet counters and due-time arithmetic of stream.cpp.
The link is an ideal serial server with optional tail drop and changes in residual
service. Systematic-only completion and an optimistic threshold are both reported.
Parity uses capacity. Neither score simulates a decoder or actual FEC recovery.
"""
from collections import deque
from dataclasses import dataclass
from math import ceil
from random import Random
from statistics import median

MS = 1_000_000
SECOND = MS * 1000


@dataclass(frozen=True)
class Frame:
    ready: int
    blocks: tuple  # (systematic, parity) counts in transmission order

    def __post_init__(self):
        if self.ready < 0 or not 1 <= len(self.blocks) <= 4:
            raise ValueError("invalid frame")
        if any(d <= 0 or p < 0 or d+p > 255 for d, p in self.blocks):
            raise ValueError("invalid shard counts")


@dataclass(frozen=True)
class Policy:
    name: str
    cap: int = 64
    smooth: bool = False
    mbps: int = 800


LIVE = Policy("grouped")
ARMS = (LIVE, Policy("small", 12), Policy("smooth", smooth=True),
        Policy("both", 12, True))


def sends(frames, size, policy=LIVE):
    """Yield (frame index, block index, send time, count, systematic count).

    One timestamp per batch. No per-call overhead, timer overshoot, or memory cost.
    Smooth checks every batch. Grouped checks after >=1 ms worth of packets.
    Smaller batches alone do not imply smaller timed bursts.
    """
    limit = min(64, 65536 // size, policy.cap) if size > 0 else 0
    group = (policy.mbps * 125 // size) if limit else 0
    if limit <= 0 or group <= 0:
        raise ValueError("unrepresentable sender settings")
    next_frame = previous = 0
    for i, f in enumerate(frames):
        if f.ready < previous:
            raise ValueError("unordered host supply")
        previous = f.ready
        anchor = max(next_frame, f.ready)
        sent = burst = 0
        for j, (data, parity) in enumerate(f.blocks):
            for offset in range(0, data+parity, limit):
                if policy.smooth or not sent or burst >= group:
                    due = anchor + MS * sent // group
                    burst = 0
                count = min(limit, data+parity-offset)
                yield i, j, due, count, min(count, max(0, data-offset))
                sent += count
                burst += count
        next_frame = anchor + MS * sent // group


@dataclass(frozen=True)
class Path:
    name: str
    service: tuple  # (effective time in ns, residual Mbps). Zero means complete hold.
    depth: int | None = None  # includes packet in service
    transit: int = 0

    def __post_init__(self):
        if (not self.service or self.service[0][0] != 0 or self.service[-1][1] <= 0
                or self.transit < 0 or (self.depth is not None and self.depth < 1)
                or any(r < 0 for _, r in self.service)
                or any(b[0] <= a[0] for a, b in zip(self.service, self.service[1:]))):
            raise ValueError("invalid service profile")


class Server:
    """Work-conserving packet queue. Only admitted packets consume serialization."""
    def __init__(self, link, size):
        if size <= 0:
            raise ValueError("empty packet")
        self.link = link
        self.work = size * 8000  # bits * 1000 / Mbps -> ns
        self.capacity = link.service
        self.index = self.end = self.last = self.peak = 0
        self.pending = deque()

    def offer(self, at):
        if at < self.last:
            raise ValueError("unordered packets")
        self.last = at
        queue = self.pending
        while queue and queue[0] <= at:
            queue.popleft()
        if self.link.depth is not None and len(queue) >= self.link.depth:
            return None
        t, work = max(self.end, at), self.work
        i, profile = self.index, self.capacity
        while i+1 < len(profile):
            edge = profile[i+1][0]
            if edge > t:
                capacity = (edge-t) * profile[i][1]
                if capacity >= work:
                    break
                work -= capacity
                t = edge
            i += 1
        rate = profile[i][1]
        self.index = i
        self.end = t + (work + rate - 1) // rate
        queue.append(self.end)
        self.peak = max(self.peak, len(queue))
        return self.end + self.link.transit


@dataclass(frozen=True)
class Delivery:
    first: tuple
    done: tuple  # missing systematic packets -> None
    ideal: tuple  # earliest sufficient shard counts with perfect per-block repair
    packets: int
    data: int
    drops: int
    losses: int
    reordered: int
    peak: int
    calls: int


def transmit(frames, size, link, policy=LIVE, faults=None):
    """Faults keyed by original packet ordinal. None erases, ns delays after service."""
    server = Server(link, size)
    faults = faults or {}
    first = [None] * len(frames)
    done = [0] * len(frames)
    broken = set()
    ideal = [0] * len(frames)
    current = None
    arrivals = []

    def finish_block():
        if current is not None:
            frame, block = current
            needed = frames[frame].blocks[block][0]
            if len(arrivals) < needed:
                ideal[frame] = None
            elif ideal[frame] is not None:
                arrivals.sort()
                ideal[frame] = max(ideal[frame], arrivals[needed-1])
            arrivals.clear()

    packet = drops = losses = latest = reordered = calls = data = 0
    for i, block, due, count, useful in sends(frames, size, policy):
        if current != (i, block):
            finish_block()
            current = i, block
        calls += 1
        data += useful
        for k in range(count):
            arrival = server.offer(due)
            hold = faults.get(packet, 0)
            packet += 1
            if arrival is None:
                drops += 1
            elif hold is None:
                losses += 1
                arrival = None
            else:
                if hold < 0:
                    raise ValueError("negative delay")
                arrival += hold
                reordered += arrival < latest
                latest = max(latest, arrival)
                arrivals.append(arrival)
            if k >= useful:
                continue
            if arrival is None:
                broken.add(i)
            else:
                if first[i] is None or arrival < first[i]:
                    first[i] = arrival
                if arrival > done[i]:
                    done[i] = arrival
    finish_block()
    for i in broken:
        done[i] = None
    return Delivery(tuple(first), tuple(done), tuple(ideal), packet, data, drops, losses, reordered,
                    server.peak, calls)


def workload(seed, fps, mbps, size, seconds=10, stall=None):
    """Synthetic variable-size frames. Demand excludes parity. No real game model.

    Stall=(start, duration) skips supply while a host is blocked. Never burst
    skipped frames on release. This is deliberately distinct from a link hold.
    """
    if min(fps, mbps, size, seconds) <= 0:
        raise ValueError("invalid workload")
    rng = Random(seed)
    frames = []
    for i in range(round(seconds*fps)):
        ready = round(i*SECOND/fps)
        # A small periodic large frame plus motion and scene variation.
        factor = rng.uniform(.6, 1.3) * (2.5 if i % 73 == 0 else 1)
        if stall and stall[0] <= ready < sum(stall):
            continue
        n = max(1, round(mbps * 125000 * factor / (fps * size)))
        blocks = ceil(n / 212)
        width = ceil(n / blocks)
        shards = [min(n-j, width) for j in range(0, n, width)]
        frames.append(Frame(ready, tuple((d, (d+4)//5) for d in shards)))
    return frames


def metrics(frames, result, period):
    if not frames or len(frames) != len(result.done) or period <= 0:
        raise ValueError("invalid timeline")
    first = [t-f.ready for t, f in zip(result.first, frames) if t is not None]
    delays = sorted(t-f.ready for t, f in zip(result.done, frames) if t is not None)
    arrivals = sorted(t for t in result.done if t is not None)
    # Gaps cover both edges of the supply window. No inference about presentation.
    times = [frames[0].ready] + arrivals
    times.append(max(times[-1], frames[-1].ready + period))
    gaps = [b-a for a, b in zip(times, times[1:])]
    return dict(frames=len(frames), packets=result.packets, data=result.data,
                calls=result.calls, peak=result.peak, dropped=result.drops,
                erased=result.losses, reordered=result.reordered,
                missing=len(frames)-len(delays),
                on_time_pct=100 * sum(d <= period for d in delays) / len(frames),
                first_p50_ms=median(first)/MS if first else None,
                p50_ms=median(delays)/MS if delays else None,
                p95_ms=delays[ceil(.95*len(delays))-1]/MS if delays else None,
                gaps50=sum(g >= 50*MS for g in gaps), max_gap_ms=max(gaps)/MS)
