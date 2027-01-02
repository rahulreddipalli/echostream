"""Inspect original RTP identities and post-stall delivery for matched incident pairs.

Transient frame and sequence IDs are never exported. See delivery_pairs for selection.
"""
import argparse
from collections import defaultdict
from math import ceil
from pathlib import Path

from delivery_pairs import analyze_run
from fold_replay import DOCS, load_csv, runs, save_csv
from receive_report import HEADER, MS, RECEIPT


def originals(path, wanted):
    """Read all receipts, including packets ignored after block/frame completion."""
    found = defaultdict(list)
    with path.open("rb") as fp:
        data = fp.read(HEADER.size)
        if len(data) != HEADER.size:
            raise ValueError("Missing EXR1 header")
        magic, count, omitted, size = HEADER.unpack(data)
        if (magic != b"EXR1" or size != RECEIPT.size or
                path.stat().st_size != HEADER.size + count * size):
            raise ValueError("Invalid EXR1 trace")
        for chunk in iter(lambda: fp.read(size * 8192), b""):
            for record in RECEIPT.iter_unpack(chunk):
                read, kernel, frame, seq, length, _, _ = record
                if length and frame in wanted:
                    found[frame].append((read, seq, length))
    return found, omitted


def anchor(records, n):
    """Find the first slot of a complete circular sequence independent of order."""
    seqs = {seq for _, seq, _ in records}
    if not 0 < n < 32768 or len(seqs) != n:
        return None
    starts = [s for s in seqs if (s-1) % 65536 not in seqs]
    return starts[0] if len(starts) == 1 else None


def audit(f, n, found, batches, omitted):
    """Flank both ends. A wrapping sequence is accepted only within its frame."""
    lo, hi = f-1, f+n
    if omitted:
        return dict(status="trace_omitted")
    if any(i not in batches or not 0 <= batches[i]["fec"] < batches[i]["packets"]
           for i in range(lo-1, hi+2)):
        return dict(status="missing_host")
    if any(batches[i]["end"] > batches[i+1]["start"] for i in range(lo-1, hi+1)):
        return dict(status="host_overlap")
    starts = {}
    for i in (lo-1, hi+1):
        starts[i] = anchor(found.get(i, ()), batches[i]["packets"])
        if starts[i] is None:
            return dict(status="no_anchor")
    expected = sum(batches[i]["packets"] for i in range(lo, hi+1))
    start = (starts[lo-1] + batches[lo-1]["packets"]) % 65536
    if expected >= 32768 or (start+expected) % 65536 != starts[hi+1]:
        return dict(status="anchor_conflict")
    missing = duplicates = reordered = empty = pair_missing = byte_count = 0
    for i in range(lo, hi+1):
        seen = set()
        high = -1
        for _, seq, length in found.get(i, ()):
            offset = (seq-start) % 65536
            if offset >= batches[i]["packets"]:
                return dict(status="sequence_conflict")
            if offset in seen:
                duplicates += 1
                continue
            reordered += offset < high
            high = max(high, offset)
            seen.add(offset)
            byte_count += length
        absent = batches[i]["packets"] - len(seen)
        missing += absent
        pair_missing += absent if i <= f else 0
        empty += not seen
        start = (start+batches[i]["packets"]) % 65536
    return dict(status="accounted", expected=expected, missing=missing, pair_missing=pair_missing,
                duplicate=duplicates, within_frame_reordered=reordered, empty_frames=empty,
                observed_bytes=byte_count)


def peak(requests, interval):
    """Maximum requested packets in any half-open interval."""
    left = count = best = 0
    for t, n in requests:
        count += n
        while requests[left][0] <= t-interval:
            count -= requests[left][1]
            left += 1
        best = max(best, count)
    return best


def timing(f, n, fps, packets, batches):
    row = {}
    if any(i not in batches for i in (f-1, f)):
        return row
    row.update(pair_packets=sum(batches[i]["packets"] for i in (f-1, f)),
               pair_fec=sum(batches[i]["fec"] for i in (f-1, f)),
               burst_250us=peak(sorted(batches[f-1]["requests"]+batches[f]["requests"]), MS//4))
    if any(i not in packets or i not in batches for i in range(f-1, f+n+1)):
        return row
    if any(packets[i]["last"] > packets[i+1]["last"] for i in range(f-1, f+n)):
        return row
    sender = (batches[f+3]["end"] - batches[f]["end"])/MS
    receiver = (packets[f+3]["last"] - packets[f]["last"])/MS
    residual = ((packets[f+n]["last"] - packets[f-1]["last"]) -
                (batches[f+n]["end"] - batches[f-1]["end"]))/MS
    row.update(send_next3_ms=sender, kernel_next3_ms=receiver, residual_ms=residual,
               compressed=int(receiver <= 1500/fps and sender >= 2500/fps))
    return row


def recovery(f, client, shown):
    """First four IDs. Use only observed release and presentation timestamps.

    Stage 5 measures dequeue, not when a buffer became available inside the codec.
    A newer output before actual presentation could already be past latch.
    """
    ids = range(f, f+4)
    outputs = {i: client[i][5] for i in ids if 5 in client.get(i, {})}
    releases = {i: client[i][6] for i in ids if 6 in client.get(i, {})}
    displayed = {i: shown[i] for i in ids if i in shown}
    row = dict(outputs4=len(outputs), releases4=len(releases), shown4=len(displayed),
               discarded4=sum(7 in client.get(i, {}) for i in ids))
    if len(outputs) != 4 or any(outputs[i] > outputs[i+1] for i in range(f, f+3)):
        return row
    if any(t < outputs[i] for i, t in releases.items()):
        return row
    if any(i not in releases or releases[i] > t for i, t in displayed.items()):
        return row
    row.update(output_next3_ms=(outputs[f+3]-outputs[f])/MS,
               comparable_releases=sum(i < f+3 for i in releases),
               newer_by_release=sum(i < f+3 and outputs[i+1] <= t for i, t in releases.items()),
               comparable_shown=sum(i < f+3 for i in displayed),
               newer_by_present=sum(i < f+3 and outputs[i+1] <= t for i, t in displayed.items()))
    return row


def inspect(path, fps, packets, batches, selected, client, shown):
    n = max(3, ceil(fps/4))
    wanted = {i for _, case, control in selected for f in (case, control) if f is not None
              for i in range(f-2, f+n+2)}
    found, omitted = originals(path, wanted)
    for row, case, control in selected:
        for prefix, f in (("receipt_", case), ("control_", control)):
            if f is not None:
                result = audit(f, n, found, batches, omitted)
                result.update(timing(f, n, fps, packets, batches))
                result.update(recovery(f, client, shown))
                row.update({prefix+k: v for k, v in result.items()})


def collect(roots):
    previous = load_csv(DOCS / "fold5-delivery-pairs.csv")
    result = []
    for cohort, root in roots.items():
        for name, link, path, _ in runs(cohort, root):
            reference = [r for r in previous if r["cohort"] == cohort and r["trial"] == name]
            if not reference:
                continue
            cases = analyze_run(path, inspect)
            if len(cases) != len(reference):
                raise ValueError("Unexpected incident count")
            for r, old in zip(cases, reference):
                for key in ("start_s", "control_start_s", "status", "delivery_screen", "complete_ms"):
                    value = r.get(key)
                    actual = "" if value is None else str(round(value, 6) if isinstance(value, float) else value)
                    if actual != old[key]:
                        raise ValueError(f"Changed incident match: {name} {key}")
                record = dict(cohort=cohort, trial=name, link=link)
                for key, value in r.items():
                    if (key in ("start_s", "core", "status", "delivery_screen", "display_gap_ms")
                            or key.startswith("receipt_")
                            or (key.startswith("control_") and key not in old)):
                        record[key] = round(value, 6) if isinstance(value, float) else value
                result.append(record)
    if len(result) != len(previous):
        raise ValueError("Incomplete cohort coverage")
    fields = dict.fromkeys(k for r in result for k in r)
    return [fields | r for r in result]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("m410", "m49", "m49e"):
        parser.add_argument("--"+key, type=Path, required=True)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    save_csv(args.output, collect(dict(m410=args.m410, m49=args.m49, m49e=args.m49e)))


if __name__ == "__main__":
    main()
