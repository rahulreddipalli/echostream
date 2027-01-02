"""Offline M3-to-M6 timing audit. No socket operations or client/host clock subtraction."""
import argparse
from pathlib import Path
from statistics import median

from delivery_pairs import control_distance, host_batches
from fold_replay import runs, save_csv
from replay_report import packet_frames
from trace_report import read_trace

SECOND = 1_000_000_000
MS = SECOND // 1000
RATIOS = (1.2, 2, 4)


def adjacent(batches, f):
    a, b = batches.get(f-1), batches.get(f)
    return bool(a and b and a["ready"] <= b["ready"] and a["end"] <= b["start"])


def match(batches, short, normal):
    """One-to-one, local controls. Do not match on a delivery outcome."""
    used = set(short) | {f-1 for f in short}
    pairs = []
    for f in sorted(short):
        candidates = []
        for g in range(f-120, f+121):
            if g not in normal or g in used or g-1 in used:
                continue
            distance = control_distance(f, g, batches)
            if distance is None:
                continue
            errors = [abs(batches[f+k]["packets"]-batches[g+k]["packets"]) /
                      batches[f+k]["packets"] for k in (-1, 0)]
            if max(errors) <= .10:
                candidates.append((distance+sum(errors), abs(f-g), g))
        if candidates:
            g = min(candidates)[2]
            pairs.append((f, g))
            used.update((g-1, g))
    return pairs


def residual(batches, ns_per_packet):
    """No loss, constant service, equal packet cost. Use observed batch requests."""
    if ns_per_packet <= 0:
        raise ValueError("invalid capacity")
    ready = 0.
    work = {}
    for f, frame in sorted(batches.items()):
        if not adjacent(batches, f):
            ready = 0.
        work[f] = max(0., ready-frame["requests"][0][0])
        for t, n in frame["requests"]:
            ready = max(t, ready) + n*ns_per_packet
    return work


def mid(values):
    seq = list(values)
    return round(median(seq), 5) if seq else None


def spacing_groups(batches, period, trim):
    if not batches or period <= 0 or trim < 0:
        raise ValueError("missing observations or invalid time base")
    start = min(x["ready"] for x in batches.values())
    end = max(x["ready"] for x in batches.values())
    ids = {f for f, frame in batches.items() if start+trim <= frame["ready"] <= end-trim}
    if len(ids) < 2:
        raise ValueError("empty window")
    valid = {f for f in ids if f-1 in ids and adjacent(batches, f)}
    def gap(f, key, data=batches):
        return data[f][key] - data[f-1][key]
    short = {f for f in valid if gap(f, "ready") < .75*period}
    normal = {f for f in valid if .9*period <= gap(f, "ready") <= 1.1*period}
    return ids, valid, short, normal


def measure(batches, rx, period, trim=0):
    ids, valid, short, normal = spacing_groups(batches, period, trim)
    def gap(f, key, data=batches):
        return data[f][key] - data[f-1][key]
    prior = [f for f in short if f-1 in valid]
    controls = match(batches, short, normal)
    paired = [f for f in short if f in rx and f-1 in rx]
    row = dict(valid_frames=len(ids), possible_pairs=max(ids)-min(ids), valid_pairs=len(valid),
               excluded_pairs=max(ids)-min(ids)-len(valid), short=len(short), normal=len(normal),
               short_submission=sum(gap(f, "start") < .75*period for f in short),
               short_done=sum(gap(f, "end") < .75*period for f in short),
               short_prior_observed=len(prior),
               prior_long=sum(gap(f-1, "ready") > 1.5*period for f in prior),
               prior_bytes=mid(batches[f-1]["encoded"] for f in short),
               next_bytes=mid(batches[f]["encoded"] for f in short),
               change_bytes=mid(batches[f]["encoded"]-batches[f-1]["encoded"] for f in short),
               prior_packets=mid(batches[f-1]["packets"] for f in short),
               next_packets=mid(batches[f]["packets"] for f in short),
               rx_pairs=len(paired), matched=len(controls))
    for field in ("first","last","done"):
        gaps = [gap(f, field, rx) for f in paired]
        row["rx_"+field+"_short"] = sum(0 <= g < .75*period for g in gaps)
        row["rx_"+field+"_inverted"] = sum(g < 0 for g in gaps)
    packets = sum(b["packets"] for b in batches.values())
    start = min(x["ready"] for x in batches.values())
    end = max(x["ready"] for x in batches.values())
    packet_cost = (end-start+period)/packets
    row["observed_pps"] = round(SECOND / packet_cost, 2)
    for multiple in RATIOS:
        q = residual(batches, packet_cost/multiple)
        label = f"x{int(10*multiple)}_"
        row[label+"case_busy"] = sum(q[f] > 0 for f,g in controls)
        row[label+"control_busy"] = sum(q[g] > 0 for f,g in controls)
        row[label+"paired_ms"] = mid((q[f]-q[g])/MS for f,g in controls)
        row[label+"mean_ms"] = (round(sum(q[f]-q[g] for f,g in controls)/len(controls)/MS, 5)
                                 if controls else None)
    return row


def clean_batches(rows):
    return {f:b for f,b in host_batches(rows).items()
            if b["ready"] <= b["start"] and b["encoded"] > 0 and 0 <= b["fec"] < b["packets"]}


def replay(root):
    for trial, link, folder, config in runs("m410", root):
        files = [f for f in folder.glob("host-benchmark-*.csv") if not f.name.endswith("-source.csv")]
        rx_file, = folder.glob("*-rx.bin")
        if len(files) != 1:
            raise ValueError(f"{trial} ambiguous host")
        meta, rows = read_trace(files[0])
        fps = float(config["fps"])
        if (float(meta["framerate"]) != fps or int(meta["loss"]) != int(config["host_loss"])):
            raise ValueError(f"{trial} archive mismatch")
        batches = clean_batches(rows)
        rx, observed = packet_frames(rx_file, 0, 2**63-1)
        for seconds in (0, 5):
            yield dict(trial=trial, link=link, build=config["build"], cap=config["cap"],
                       capture=config["capture"], policy=config["policy"], host_loss=meta["loss"],
                       invalid_stamps=observed["invalid_stamps"], omitted=observed["omitted"],
                       trim=seconds, **measure(batches, rx, SECOND/fps, seconds*SECOND))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    scores = list(replay(args.archive))
    save_csv(args.output, scores)
    print(len(scores), "windows")
