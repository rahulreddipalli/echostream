"""Find the first long interval for adjacent IDs, without subtracting clocks."""
from collections import Counter, defaultdict, deque

from benchmark_timeline import load_host_trace
from capture_factorial import pct
from delivery_pairs import host_batches
from order_observations import observations
from receive_path import load, metric
from send_timing_report import frame_metrics, grouped, MS
from trace_report import frame_events, read_trace

PATH = ("callback", "ready", "request", "returned", "first", "last", "read", "complete", "output")


def persistence(frames, first, last, period):
    """Past-only relative variation. No estimate survives a missing ID or a long gap."""
    history = deque()
    ages = []
    streak = longest = elevated = guarded = 0
    for f in range(first, last+1):
        point = frames.get(f, {})
        if "last" not in point or "returned" not in point:
            streak = 0
            history.clear()
            continue
        t = point["returned"]
        if history and not 0 < t-history[-1][0] <= 250*MS:
            streak = 0
            history.clear()
        while history and t-history[0][0] > 1000*MS:
            history.popleft()
        # Subtract like-clock intervals, never interpret an epoch difference
        # as a one-way time. This is a local low-delay reference, not capacity.
        if history and t-history[0][0] >= 500*MS and len(history) >= 16:
            age = max((point["last"]-k)-(t-s) for s, k in history)
            ages.append(age/MS)
            above = age >= period
            elevated += above
            guarded += age >= period+MS
            streak = streak+1 if above else 0
            longest = max(longest, streak)
        else:
            streak = 0
        history.append((t, point["last"]))
    return dict(age_eligible=len(ages), age_period=elevated, age_guarded=guarded,
                age_peak_streak=longest, age_p99_ms=pct(ages, 99), age_max_ms=pct(ages, 100))


def locate(a, b, threshold):
    """First crossing on a single pair. A missing earlier boundary means unknown."""
    for stage in PATH:
        if stage not in a or stage not in b:
            return "unknown"
        if b[stage] - a[stage] >= threshold:
            return stage
    return "below"


def timings(rows, enabled):
    out = {}
    if enabled:
        for f, events in grouped(rows):
            try:
                values = frame_metrics(events)
            except ValueError:
                continue
            if not values["saturated_calls"]:
                out[f] = values
    return out


def localize(folder, incidents=None):
    trace, = folder.glob("*-android-[0-9]*[0-9].csv")
    meta, rows = read_trace(trace)
    _, clocks = read_trace(trace.with_name(trace.stem+"-clock.csv"))
    host, send_rows, _ = load_host_trace(folder, clocks)
    if not host:
        raise ValueError("unmatched sender")
    batches = host_batches(send_rows)
    timed = host.get("send_timing") == "1"
    checks = timings(send_rows, timed)
    host_events, _ = frame_events(send_rows, host_trace=True)
    client, _ = frame_events(rows)
    groups, done, _, omitted = load(trace.with_name(trace.stem+"-rx.bin"))
    obs = observations(folder)
    shown = [(t, f) for t, f in obs["samples"] if 1000*MS <= t < 63000*MS]
    ids = [f for t, f in shown if f is not None]
    if not ids or any(b <= a for a, b in zip(ids, ids[1:])):
        raise ValueError("non-increasing display matches")
    first, last = ids[0], ids[-1]
    period = 1000*MS/float(meta["requested_fps"])
    frames = {}
    counts, samples = Counter(), defaultdict(list)
    for f in range(first, last+1):
        b = batches.get(f)
        if b is None:
            counts["missing_sender"] += 1
            continue
        frame = frames[f] = dict(ready=b["ready"], request=b["requests"][0][0], returned=b["end"])
        if 19 in host_events[f]:
            frame["callback"] = host_events[f][19]
        if 5 in client.get(f, {}):
            frame["output"] = client[f][5]
        counts["multi"] += b["count"] > 1
        counts["fallback"] += b["fallback"]
        counts["packets"] += b["packets"]
        counts["parity"] += b["fec"]
        samples["bytes"].append(b["encoded"])
        samples["call_ms"].append(b["call"])
        samples["span_ms"].append(b["span"])
        if f in checks:
            v = checks[f]
            counts["timed"] += 1
            counts["extra_checks"] += v["checks"] - 1
            counts["waits"] += v["sleep_requests"]
            samples["wait_ms"].append(v["planned_wait_ns"]/MS)
            samples["post_check_ms"].append(v["peak_post_check_ns"]/MS)
            samples["late_check_ms"].append(v["late_on_check_ns"]/MS)
        records = groups.get(f, [])
        status, costs = metric(records, done.get(f), b["packets"])
        if status != "ok" or omitted:
            counts["rx_invalid"] += 1
            continue
        n, end = done[f]
        counts["rx_valid"] += 1
        counts["inverted"] += not costs["strict"]
        counts["unexpected_pre"] += n != b["packets"]-b["fec"]
        kernel = [r[1] for r in records[:n]]
        # Earliest and latest *required* receipt before completion. Also retain
        # a strict subset with no mapped reversals, never reorder the raw input.
        frame.update(first=min(kernel), last=max(kernel), read=records[n-1][0], complete=end,
                     strict=costs["strict"])
        samples["spread_ms"].append((max(kernel)-min(kernel))/MS)
        for k in ("critical", "queued", "read", "after_read"):
            samples[k+"_ms"].append(costs[k]/MS)
    if len(obs["periods"]) != 1 or abs(obs["periods"][0]-period) > 1000:
        raise ValueError("requires one verified display refresh per stream period")
    result = summarize(frames, shown, first, last, period, incidents)
    result.update(persistence(frames, first, last, period))
    keys = ("multi fallback packets parity missing_sender rx_valid rx_invalid inverted unexpected_pre").split()
    result.update({k: counts[k] for k in keys}, rx_omitted=omitted, frame_range=last-first+1)
    result.update({k: counts[k] if timed else None for k in ("timed", "extra_checks", "waits")})
    for k in ("bytes", "call_ms", "span_ms", "wait_ms", "post_check_ms", "late_check_ms",
              "spread_ms", "critical_ms", "queued_ms", "read_ms", "after_read_ms"):
        for q in (50, 95, 99, 100):
            result[f"{k}_p{q}"] = pct(samples[k], q)
    return result


def summarize(frames, shown, first, last, period, incidents=None):
    # Distinguish time spacing from the difference in spacing. The latter
    # cancels a fixed clock offset but still includes drift and timestamp noise.
    counts = Counter()
    changes = []
    boundary, extended = {}, set()
    for f in range(first+1, last+1):
        a, b = frames.get(f-1, {}), frames.get(f, {})
        stage = boundary[f] = locate(a, b, 1.5*period)
        counts[stage] += 1
        if "last" in a and "last" in b:
            stretch = (b["last"]-a["last"])-(b["returned"]-a["returned"])
            changes.append(stretch/MS)
            counts["stretch_half"] += stretch >= period/2
            counts["stretch_full"] += stretch >= period
            # A transient first-packet gap can close before the last shard.
            # Require a material spacing increase and a late completion on
            # the SAME two frame IDs before counting delivery exposure.
            limit = 1.5*period
            complete = b["complete"]-a["complete"] >= limit
            counts["first_recovers"] += stage == "first" and not complete
            if (b["returned"]-a["returned"] < limit and stretch >= period/2
                    and b["last"]-a["last"] >= limit and complete):
                extended.add(f)
                counts["strict_extended"] += a["strict"] and b["strict"]
                # Delta(last - send) = delta(first - send) + delta(spread).
                # Keep negative contributions. A boundary can absorb variation.
                start_change = (b["first"]-a["first"])-(b["returned"]-a["returned"])
                span_change = stretch-start_change
                counts["spread_led"] += span_change > start_change
                if stretch >= period:
                    counts["extended_full"] += 1
                    counts["full_spread_led"] += span_change > start_change
                if "output" in a and "output" in b:
                    counts["known_output"] += 1
                    counts["extended_output"] += b["output"]-a["output"] >= limit
    out = {"cross_"+k: counts[k] for k in (*PATH, "unknown", "below")}
    out.update(stretch_pairs=len(changes), stretch_half=counts["stretch_half"],
               stretch_full=counts["stretch_full"], stretch_p99_ms=pct(changes, 99))
    # One count per visible hold, even if several encoded IDs intervened.
    # Do not attribute the entire hold to one boundary.
    for (t, a), (u, b) in zip(shown, shown[1:]):
        if u-t < 1.5*period:
            continue
        counts["holds"] += 1
        if a is None or b is None or a >= b:
            label = "unmatched"
        else:
            within = range(a+1, b+1)
            stages = {boundary[f] for f in within} - {"below"}
            counts["exposed_holds"] += any(f in extended for f in within)
            if "unknown" in stages:
                label = "unmatched"
            elif len(stages) > 1:
                label = "multiple"
            elif stages:
                label = stages.pop()
            else:
                label = "no_crossing"
        counts["hold_"+label] += 1
        slots = round((u-t)/period)
        if slots >= 6:
            counts["six_slots"] += 1
        if incidents is not None and slots >= 3:
            row = dict(start_s=t/(1000*MS), gap_ms=(u-t)/MS, slots=slots, screen=label,
                       step=None, delivery_exposed=None, missing_callback=None)
            row.update({k+"_peak_ms": None for k in PATH})
            if a is not None and b is not None and a < b:
                row.update(step=b-a, delivery_exposed=int(any(f in extended for f in within)))
                # Each peak is a local maximum over the same ID range. Do
                # not subtract peaks, as they can refer to different pairs.
                points = [frames.get(i, {}) for i in range(a, b+1)]
                row["missing_callback"] = sum("callback" not in p for p in points)
                for k in PATH:
                    if all(k in p for p in points):
                        row[k+"_peak_ms"] = max(y[k]-x[k] for x, y in zip(points, points[1:]))/MS
            incidents.append(row)
    out["holds"] = counts["holds"]
    out["six_slots"] = counts["six_slots"]
    out["extended"] = len(extended)
    out.update({k: counts[k] for k in ("first_recovers", "strict_extended", "spread_led",
                                       "extended_full", "full_spread_led", "known_output",
                                       "extended_output", "exposed_holds")})
    out.update({"hold_"+k: counts["hold_"+k] for k in (*PATH, "multiple", "unmatched", "no_crossing")})
    return out
