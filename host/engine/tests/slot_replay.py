"""M5.2 passive one-slot accounting. No output from this tool drives presentation."""
from argparse import ArgumentParser
from collections import Counter, defaultdict
from math import atan2, cos, hypot, isfinite, sin, tau
from pathlib import Path
import json

from delivery_replay import MS, SECOND
from fold_replay import runs, save_csv
from presentation_report import summarize
from trace_report import read_trace, stats

SHIFTS = (0, 500_000, MS, 2*MS)
COUNTS = ("decisions", "fallback", "discarded", "budget_discard", "no_timeline",
          "ambiguous", "no_release", "scored", "submitted_past_deadline",
          "prior_ready", "prior_submitted", "prior_allowed", "shown", "early",
          "late", "neighbours_unknown", "reserved", "previous_shown_late",
          "cadence_cost", "cadence_safe", "unknown_lead", "lead_mismatch",
          "strict", "strict500us", "strict1ms", "strict2ms",
          "eligible", "shift500us", "shift1ms", "shift2ms")
SHIFT_KEYS = COUNTS[-4:]
STRICT_KEYS = COUNTS[-8:-4]


def circular(values, period):
    """Wrap relative to the deadline instead of averaging across a discontinuity."""
    if not values:
        return None, None
    x = sum(cos(tau*(v % period)/period) for v in values)
    y = sum(sin(tau*(v % period)/period) for v in values)
    concentration = hypot(x, y)/len(values)
    phase = None if concentration < 1e-6 else atan2(y, x)/tau
    return phase, concentration


def guarded_spacing(before, after, ratio):
    """Moving this target back one slot cannot increase pair error or maximum gap."""
    if before < 2 or after < 1 or ratio < .998:
        return False
    multiple = round(ratio)
    if abs(ratio-multiple) <= .002*multiple:
        ratio = multiple
    def cost(a, b):
        return abs(a-ratio)+abs(b-ratio)
    return (cost(before-1, after+1) <= cost(before, after)+1e-6
            and max(before-1, after+1) <= max(before, after))


def phase_margin(events, meta, period):
    mode = meta.get("adaptive_lead_policy")
    if mode in ("budget_only", "device", "stay", "small_budget"):
        return events.get(26, 0)
    if mode == "floor" and "adaptive_lead_hundredths" in meta:
        try:
            lead = int(meta["adaptive_lead_hundredths"])
        except (TypeError, ValueError):
            return None
        if 0 < lead <= 120:
            return max(0, period*lead//100-(events[22]-events[23]))
    return None


def parsed(rows, begin, end):
    table = defaultdict(dict)
    ambiguous = set()
    for row in rows:
        stamp = int(row["time_ns"])
        if not begin <= stamp < end:
            continue
        stage = int(row["stage"])
        if stage not in (5, 6, 7, 22, 23, 25, 26, 27, 28):
            continue
        f = int(row["frame"])
        if stage in table[f]:
            ambiguous.add(f)
        table[f][stage] = stamp if stage in (5, 6) else int(row["value"])
    return table, ambiguous


def slot_screen(meta, rows, display):
    periods = display["display_refresh_periods_ns"]
    if len(periods) != 1 or periods[0] <= 0 or display["presentation_layer_count"] != 1:
        return {"status": "unstable_grid"}
    if meta["renderer"] != "surface_view":
        return {"status": "unsupported_renderer"}
    period = periods[0]
    fps = float(meta["requested_fps"])
    if not isfinite(fps) or fps <= 0:
        raise ValueError("Invalid requested FPS")
    ratio = SECOND / (period*fps)
    begin, end = (int(meta[k]) for k in ("benchmark_start_ns", "benchmark_end_ns"))
    frames, ambiguous = parsed(rows, begin, end)
    counts = Counter()
    shown = display["matchedPresentations"]
    positions = {t: i for i, t in enumerate(display["presentations"])}
    spans = display["unobservedSpans"]
    ready_slack, submit_slack, errors, durations = [], [], [], []

    def valid(f):
        e = frames.get(f, {})
        return (f not in ambiguous and 7 not in e and not e.get(27, 0) & 1
                and all(k in e for k in (5, 6, 28))
                and 0 < e.get(23, 0) < e.get(22, 0)
                and begin <= e.get(5, 0) <= e.get(28, 0) <= e.get(6, 0) < end)

    for f, e in frames.items():
        if 22 not in e and 28 not in e:
            continue
        counts["decisions"] += 1
        if f in ambiguous or (6 in e and 7 in e):
            counts["ambiguous"] += 1
            continue
        if 7 in e:
            counts["discarded"] += 1
            counts["budget_discard"] += e[7] == 2
            continue
        if e.get(27, 0) & 1:
            counts["fallback"] += 1
            continue
        if 6 not in e:
            counts["no_release"] += 1
            continue
        if not valid(f):
            counts["no_timeline"] += 1
            continue
        target, deadline, ready, release = e[22], e[23], e[28], e[6]
        cutoff, earlier = deadline-period, target-period
        counts["scored"] += 1
        ready_slack.append(deadline-ready)
        submit_slack.append(deadline-release)
        durations.append(release-ready)
        counts["submitted_past_deadline"] += release > deadline
        counts["prior_ready"] += ready <= cutoff
        counts["prior_submitted"] += release <= cutoff
        allowed = 0 < e.get(25, 0) <= earlier+period//10
        counts["prior_allowed"] += release <= cutoff and allowed
        if f in shown:
            counts["shown"] += 1
            errors.append(shown[f]-target)
            counts["late"] += errors[-1] > period/2
            counts["early"] += errors[-1] < -period/2
        ids = (f-1, f, f+1)
        if not all(valid(i) and shown.get(i) in positions for i in ids):
            counts["neighbours_unknown"] += 1
            continue
        a, b, c = (shown[i] for i in ids)
        left, right = target-frames[f-1][22], frames[f+1][22]-target
        before, after = round(left/period), round(right/period)
        if (positions[b] != positions[a]+1 or positions[c] != positions[b]+1
                or any(a < hi and c > lo for lo, hi in spans)
                or min(before, after) < 1
                or max(abs(left-before*period), abs(right-after*period)) > period/10
                or abs(b-target) > period/2 or abs(c-frames[f+1][22]) > period/2):
            counts["neighbours_unknown"] += 1
            continue
        if before < 2:
            counts["reserved"] += 1
            continue
        if earlier-a < period/2:
            counts["previous_shown_late"] += 1
            continue
        # In addition to the requested spacing guard, require observed neighbours
        # to pass the same check under a one-refresh shift of the middle handoff.
        if not (guarded_spacing(before, after, ratio) and
                guarded_spacing(round((b-a)/period), round((c-b)/period), ratio)):
            counts["cadence_cost"] += 1
            continue
        counts["cadence_safe"] += 1
        margin = phase_margin(e, meta, period)
        if 25 not in e or margin is None or margin < 0:
            counts["unknown_lead"] += 1
            continue
        earliest_slack = e[25]-(target-deadline)-margin-ready
        if not -period/100 <= earliest_slack <= period*1.01:
            counts["lead_mismatch"] += 1
            continue
        reduces_worst = (before > after+1 and
                         round((b-a)/period) > round((c-b)/period)+1)
        for shift, key, strict in zip(SHIFTS, SHIFT_KEYS, STRICT_KEYS):
            if (ready-shift <= cutoff-margin and release-shift <= cutoff
                    and (allowed or shift > 0)):
                counts[key] += 1
                counts[strict] += reduces_worst

    phase, concentration = circular(ready_slack, period)
    summary = dict(status="scored" if ready_slack else "no_usable_decisions",
                   refresh_ns=period, ratio=ratio, phase_cycles=phase, concentration=concentration,
                   **{k: counts[k] for k in COUNTS})
    for name, values in (("ready", ready_slack), ("submit", submit_slack),
                         ("decision", durations), ("present_error", errors)):
        s = stats(values)
        for p in ("p50_ms", "p95_ms"):
            summary[name+"_"+p] = s.get(p)
    return summary


def analyze(path):
    trace, = path.glob("*-android-[0-9]*[0-9].csv")
    meta, rows = read_trace(trace)
    snapshot, = path.glob("*-compositor.json")
    if (not trace.stem.endswith("-"+meta["run_id"]) or
            snapshot.stem != "benchmark-"+meta["run_id"]+"-compositor"):
        raise ValueError("Mixed trials")
    display = summarize(trace, json.loads(snapshot.read_text(encoding="utf-8")), details=True)
    return dict(fps=meta["requested_fps"], pacing=meta["pacing"],
                policy=meta.get("adaptive_lead_policy"), dropped=meta.get("dropped"),
                **slot_screen(meta, rows, display))


def main():
    parser = ArgumentParser(description=__doc__)
    for key in ("m410", "m49", "m49e"):
        parser.add_argument("--"+key, type=Path, required=True)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    rows = []
    for cohort in ("m410", "m49", "m49e"):
        for name, link, path, _ in runs(cohort, getattr(args, cohort)):
            result = analyze(path)
            rows.append(dict(cohort=cohort, trial=name, link=link, **result))
    fields = dict.fromkeys(k for r in rows for k in r)
    save_csv(args.output, [fields | {k: round(v, 6) if isinstance(v, float) else v
                                     for k, v in r.items()} for r in rows])


if __name__ == "__main__":
    main()
