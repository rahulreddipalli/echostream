"""Check opt-in host pacing traces in publication order, without inferring wire times."""
import argparse
from collections import Counter
import json
from pathlib import Path

from trace_report import read_trace

MS = 1_000_000
SENDER = frozenset((5, 6, 7, 8, 9, 10, 11, 12, 24, 25, 26))
# Up to 4 blocks of 255 packets. Even individual sends and fallback markers fit.
MAX_ROWS = 6_144


def frame_metrics(events):
    """Require the exact frame envelope, packet totals and pacing check identities."""
    cursor = 0

    def take(stage):
        nonlocal cursor
        if cursor >= len(events) or events[cursor][0] != stage:
            raise ValueError("sequence")
        _, time, value = events[cursor]
        cursor += 1
        if time <= 0 or not 0 <= value <= 0xffffffff:
            raise ValueError("range")
        return time, value

    if any(k == 12 for k,_,_ in events):
        raise ValueError("send_error")
    start, _ = take(5)
    first, _ = take(7)
    prior = start
    sent = group = rate = anchor = 0
    metrics = Counter(fallback_batches=0)
    while cursor < len(events) and events[cursor][0] == 8:
        requested, count = take(8)
        if not (prior <= requested and 1 <= count <= 64):
            raise ValueError("batch")
        fallback = None
        if cursor < len(events) and events[cursor][0] == 9:
            fallback, size = take(9)
            if size != count:
                raise ValueError("fallback")
            metrics["fallback_batches"] += 1
        returned, duration = take(10)
        if returned < requested or (fallback is not None and not requested <= fallback <= returned):
            raise ValueError("return")
        if sent == 0 or group >= rate:
            if sent == 0:
                anchor, rate = take(24)
                if not (0 < rate <= 100_000 and start <= anchor and start <= first <= requested):
                    raise ValueError("anchor")
                due = anchor
            else:
                due, offset = take(26)
                if offset != sent or due != anchor + sent*MS//rate:
                    raise ValueError("due")
            checked, offset = take(25)
            if offset != sent or not prior <= checked <= (requested if sent else first):
                raise ValueError("check")
            metrics["checks"] += 1
            metrics["sleep_requests"] += checked < due
            metrics["planned_wait_ns"] += max(0,due-checked)
            metrics["late_on_check_ns"] += max(0,checked-due)
            residual = requested - max(due,checked)
            metrics["post_check_ns"] += max(0,residual)
            metrics["early_request_ns"] += max(0,-residual)
            metrics["peak_post_check_ns"] = max(metrics["peak_post_check_ns"],residual)
            group = 0
        metrics["batches"] += 1
        metrics["recorded_call_ns"] += duration
        metrics["saturated_calls"] += duration == 0xffffffff
        prior = returned
        group += count
        sent += count
    end, packets = take(6)
    parity_time, parity = take(11)
    if not (0 <= parity < packets == sent and prior <= end <= parity_time and cursor == len(events)):
        raise ValueError("totals")
    metrics.update(packets=sent, parity=parity, packetization_to_first_ns=first-start,
                   first_to_done_ns=end-first)
    return metrics


def grouped(rows):
    """Only a single video sender publishes these stages for this session."""
    current = None
    block = []
    for r in rows:
        k = int(r["stage"])
        if k not in SENDER:
            continue
        f = int(r["frame"])
        if current is not None and current != f:
            yield current,block
            block = []
        current = f
        if len(block) <= MAX_ROWS:
            block.append((k,int(r["time_ns"]),int(r["value"])))
    if block:
        yield current,block


def summarize(meta, rows):
    if meta.get("send_timing") != "1":
        return {"status":"unavailable"}
    if meta.get("clock") != "host_steady_ns" or not meta.get("loss","").isdecimal():
        return {"status":"invalid_header"}
    counts,invalid = Counter(),Counter()
    observed = 0
    previous = None
    discontinuities = peak = 0
    try:
        for f,events in grouped(rows):
            observed += 1
            if previous is not None and f != (previous+1) % (1 << 32):
                discontinuities += 1
            previous = f
            if len(events) > MAX_ROWS or not 0 <= f <= 0xffffffff:
                invalid["range"] += 1
                continue
            try:
                frame = frame_metrics(events)
            except ValueError as error:
                invalid[str(error)] += 1
                continue
            peak = max(peak,frame.pop("peak_post_check_ns"))
            counts.update(frame)
    except (TypeError,KeyError,ValueError):
        return {"status":"malformed_row"}
    loss = int(meta["loss"])
    valid = observed - sum(invalid.values())
    status = "no_valid_frames" if not valid else (
        "partial" if invalid or loss or discontinuities or counts["saturated_calls"] else "ok")
    return dict(status=status, trace_loss=loss, observed=observed, valid=valid,
                discontinuities=discontinuities, rejected=dict(invalid),
                totals=dict(counts) if valid else None, peak_post_check_ns=peak if valid else None)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trace",type=Path)
    args = parser.parse_args()
    print(json.dumps(summarize(*read_trace(args.trace)),indent=2,sort_keys=True))
