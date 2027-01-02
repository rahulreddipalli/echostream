"""Archived offered load at host batch submission. Never a physical throughput measurement."""
import argparse
from collections import Counter
from math import ceil
from pathlib import Path

from fold_replay import DOCS, load_csv, runs, save_csv
from group_opportunity import observed
from trace_report import ClockMapping, ClockSample, read_trace

SECOND = 1_000_000_000


def frame_model(encoded, packet_size=1392, fec=20, minimum=2):
    """Single-block model, before any IDR payload replacement."""
    if encoded <= 0 or packet_size <= 16 or packet_size % 16 or not 0 <= fec <= 100 or minimum < 0:
        raise ValueError("invalid envelope")
    usable = packet_size - 16
    data = (encoded + 8 + usable - 1) // usable
    parity = max(minimum, (data * fec + 99) // 100) if fec else 0
    if data + parity > 255:
        raise ValueError("outside single-block model")
    return data, parity, data * usable - encoded - 8


def counts_in_windows(requests, duration, phase=0):
    """Nonoverlapping full windows from the first request + phase to the last request."""
    if duration <= 0 or not 0 <= phase < duration or not requests:
        raise ValueError("invalid window")
    begin = min(t for t, _ in requests) + phase
    count = (max(t for t, _ in requests) - begin) // duration
    if count <= 0:
        raise ValueError("no complete window")
    result = [0] * count
    for t, n in requests:
        if n <= 0 or t < 0:
            raise ValueError("invalid submission")
        index = (t - begin) // duration
        if 0 <= index < count:
            result[index] += n
    return sorted(result)


def demand(requests, selected_kbps, packet_size):
    """Two possible video UDP payload sizes. Includes RTP, FEC and padding."""
    result = {}
    for ms in (100, 1000):
        duration = ms * 1_000_000
        counts = counts_in_windows(requests, duration)
        shifted = counts_in_windows(requests, duration, duration // 2)
        result[f"n{ms}"] = len(counts)
        result[f"shift_n{ms}"] = len(shifted)
        for tag, prefix in (("plain", 0), ("enc", 32)):
            name = f"{tag}{ms}"
            bits = 8 * (packet_size + 16 + prefix)
            limit = selected_kbps * ms
            result[name + "_above"] = sum(n * bits > limit for n in counts)
            result[name + "_shift_above"] = sum(n * bits > limit for n in shifted)
            result[name + "_p99"] = counts[ceil(len(counts) * .99) - 1] * bits / (ms * 1000)
            result[name + "_max"] = counts[-1] * bits / (ms * 1000)
    return result


def scene_rate(frames, mapping, begin, end, packet_size):
    if end <= begin:
        raise ValueError("invalid scene")
    low = mid = high = packets = unknown = 0
    for f in frames.values():
        t, size = f["ready"], f["encoded"]
        bounds = mapping.bounds_at(t)
        if bounds is None:
            unknown += 1
            high += size
            continue
        left, right = (t + v for v in bounds)
        if begin <= left and right < end:
            low += size
        if left < end and right >= begin:
            high += size
        if begin <= (left + right)//2 < end:
            mid += size
            packets += f["packets"]
    scale = 8000 / (end - begin)
    return dict(scene_unknown=unknown, scene_min=low*scale, scene_mbps=mid*scale,
                scene_max=high*scale, scene_plain=packets*(packet_size+16)*scale,
                scene_enc=packets*(packet_size+48)*scale)


def audit(meta, rows, selected_kbps=50000, packet_size=1392, scene=None):
    fps = float(meta["framerate"])
    target = int(meta["bitrate_kbps"])
    if fps <= 0 or target <= 0 or selected_kbps <= 0:
        raise ValueError("invalid rate")
    seen, frames = observed(rows)
    if not frames:
        raise ValueError("no complete frames")
    ids = sorted(frames)
    holes = ids[-1] - ids[0] + 1 - len(ids)
    counts = Counter()
    requests = []
    for f in frames.values():
        packets, parity = f["packets"], f["fec"]
        data = packets - parity
        counts.update(data=data, parity=parity, encoded=f["encoded"], fallback=f["fallback"])
        requests.extend(f["requests"])
        try:
            expected, check, pad = frame_model(f["encoded"], packet_size)
        except ValueError:
            counts["outside"] += 1
            continue
        counts["data_diff"] += data != expected
        counts["fec_diff"] += parity != check
        if data == expected and parity == check:
            counts["padding"] += pad
            counts["matched"] += 1
            counts["minimum"] += data <= 5
    times = [b["ready"] for b in frames.values()]
    elapsed = max(times) - min(times) + SECOND / fps
    encoded_mbps = counts["encoded"] * 8000 / elapsed
    pps = (counts["data"] + counts["parity"]) * SECOND / elapsed
    stats = dict(fps=fps, host_loss=int(meta["loss"]), target_kbps=target, nominal_kbps=selected_kbps,
                 valid=len(frames), rejected=len(seen)-len(frames), holes=holes,
                 **{k: counts[k] for k in ("data", "parity", "encoded", "fallback", "outside", "data_diff",
                                            "fec_diff", "matched", "minimum", "padding")},
                 encoded_mbps=encoded_mbps, target_fraction=encoded_mbps*1000/target,
                 parity_per_data=counts["parity"]/counts["data"],
                 plain_mbps=pps*(packet_size+16)*8e-6, enc_mbps=pps*(packet_size+48)*8e-6,
                 **demand(requests, selected_kbps, packet_size))
    stats["complete"] = int(not any(stats[k] for k in ("rejected","holes","host_loss","fallback"))
                            and stats["matched"] == len(frames))
    if scene:
        stats.update(scene_rate(frames, *scene, packet_size))
    return {k: round(v, 7) if isinstance(v, float) else v for k, v in stats.items()}


def replay(roots):
    for cohort, root in roots.items():
        published = {r.get("run",r.get("trial")):float(r["encoded_mbps"])
                     for r in load_csv(DOCS/f"fold5-{cohort}.csv")}
        for name, link, folder, _ in runs(cohort, root):
            trace, = [f for f in folder.glob("host-benchmark-*.csv") if not f.name.endswith("-source.csv")]
            android, = folder.glob("*-android-[0-9]*[0-9].csv")
            clock, = folder.glob("*-clock.csv")
            with android.open(encoding="utf-8-sig") as stream:
                meta = dict(s.split("=",1) for s in stream.readline().strip().split(",") if "=" in s)
            _, samples = read_trace(clock)
            mapping = ClockMapping([ClockSample(*(int(r[k]) for k in
                ("client_start_ns","host_receive_ns","host_send_ns","client_end_ns"))) for r in samples])
            scene = (mapping,int(meta["benchmark_start_ns"]),int(meta["benchmark_end_ns"]))
            stats = audit(*read_trace(trace), selected_kbps=int(meta["configured_bitrate_kbps"]), scene=scene)
            yield dict(cohort=cohort, trial=name, link=link,
                       delta_mbps=round(stats["scene_mbps"]-published[name],7), **stats)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("m410", "m49", "m49e", "output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    records = list(replay({k:getattr(args,k) for k in ("m410","m49","m49e")}))
    save_csv(args.output, records)
    print("sessions", len(records), "clean", sum(r["complete"] for r in records))
    print({k:sum(r[k] for r in records) for k in ("valid","matched","outside","data_diff","fec_diff")})
