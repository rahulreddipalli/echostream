"""Screen for successful benchmark HTTP header starts preceding excess video silence."""
import argparse
from bisect import bisect_right
from pathlib import Path
from random import Random

from fold_replay import runs, save_csv
from group_opportunity import observed
from host_compression import adjacent, MS, SECOND
from receive_report import HEADER, RECEIPT
from trace_report import read_trace


def receipts(path):
    raw = path.read_bytes()
    magic, count, omitted, size = HEADER.unpack_from(raw)
    if magic != b"EXR1" or size != RECEIPT.size or len(raw) != HEADER.size + count*size:
        raise ValueError("bad EXR1")
    frames = {}
    previous = None
    for read, kernel, f, seq, n, _, _ in RECEIPT.iter_unpack(memoryview(raw)[HEADER.size:]):
        if not n:
            continue
        if f != previous:
            if f in frames:
                raise ValueError("interleaved video")
            frames[f] = [0, kernel, read, None, None, True]
        a = frames[f]
        a[0] += 1
        a[3:5] = kernel, read
        a[5] &= 0 < kernel <= read
        previous = f
    return frames, omitted


def gaps(tx, rx, begin, end, fps, index):
    events = []
    eligible = 0
    last = None
    for f, b in rx.items():
        a = rx.get(f-1)
        if not a or not adjacent(tx, f) or not a[5] or not b[5]:
            continue
        if a[0] != tx[f-1]["packets"] or b[0] != tx[f]["packets"]:
            continue
        start, stop = a[index+2], b[index]
        delta = tx[f]["requests"][0][0] - tx[f-1]["requests"][-1][0]
        if not begin <= start <= stop < end or not 0 <= delta <= 1.5*SECOND/fps:
            continue
        eligible += 1
        if stop-start-delta >= 25*MS:
            if last is None or start-last >= SECOND:
                events.append(start)
            last = start
    return eligible, events


def hits(events, starts, width=50*MS):
    return sum(bisect_right(starts, t) > 0 and starts[bisect_right(starts, t)-1] >= t-width
               for t in events)


def screen(events, pairs, begin, end, rng, draws=1999):
    starts = [s for s,e in pairs]
    n = hits(events, starts)
    active = sum(any(s <= t < e for s,e in pairs) for t in events)
    placebo = []
    for _ in range(draws):
        shift = rng.randrange(end-begin)
        placebo.append(hits([begin + (t-begin+shift) % (end-begin) for t in events], starts))
    return n, active, placebo


def analyze(folder, rng):
    trace, = folder.glob("*-android-[0-9]*[0-9].csv")
    meta, _ = read_trace(trace)
    begin, end = int(meta["benchmark_start_ns"]), int(meta["benchmark_end_ns"])
    fps = float(meta["requested_fps"])
    path, = (p for p in folder.glob("host-benchmark-*.csv") if not p.name.endswith("-source.csv"))
    host, rows = read_trace(path)
    _, tx = observed(rows)
    clock, requests = read_trace(trace.with_name(trace.stem+"-clock.csv"))
    pairs = [(int(r["client_start_ns"]), int(r["client_end_ns"])) for r in requests]
    if (any(r["session"] != host["session"] for r in requests)
            or any(e < s for s,e in pairs) or any(a[1] >= b[0] for a,b in zip(pairs,pairs[1:]))):
        raise ValueError("clock mismatch")
    starts = [s for s,e in pairs if begin <= s < end]
    bounds = [begin, *starts, end]
    longest_ms = max(b-a for a,b in zip(bounds,bounds[1:]))/MS
    rx, omitted = receipts(trace.with_name(trace.stem+"-rx.bin"))
    for i, source in enumerate(("kernel","read"), 1):
        eligible, events = gaps(tx, rx, begin, end, fps, i)
        n, active, placebo = screen(events, pairs, begin, end, rng)
        yield dict(source=source, fps=fps, omitted=omitted, failed=int(clock["failed_requests"]),
                   starts=len(starts), longest_ms=longest_ms, eligible=eligible,
                   clusters=len(events), hits=n, active=active, expected=sum(placebo)/len(placebo)), placebo


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("m410","m49","m49e","output"):
        parser.add_argument(arg, type=Path)
    args = parser.parse_args()
    rng = Random(1302)
    rows = []
    groups = {}
    for cohort in ("m410","m49","m49e"):
        for name, link, folder, config in runs(cohort, getattr(args, cohort)):
            label = "legacy" if config and config["build"] == "old" else cohort
            for row, placebo in analyze(folder, rng):
                rows.append(dict(cohort=cohort, trial=name, link=link, **row))
                groups.setdefault((label,link,row["source"]), []).append((row,placebo))
            if len(rows)%20 == 0:
                print(len(rows)//2, flush=True)
    save_csv(args.output,rows)
    for key, trials in groups.items():
        null = list(map(sum,zip(*(v for _,v in trials))))
        totals = {k:sum(row[k] for row,_ in trials) for k in
                  ("omitted","failed","starts","eligible","clusters","hits","active","expected")}
        rank = (1+sum(v>=totals["hits"] for v in null))/(1+len(null))
        print(key,len(trials),totals,rank,max(r["longest_ms"] for r,_ in trials))


if __name__ == "__main__":
    main()
