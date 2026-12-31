from bisect import bisect_left, bisect_right

MS = 1_000_000
SECOND = 1_000_000_000


def detect_incidents(presents, begin, fps, series, phases=(), unobserved=(), frame_at=None):
    if not presents or fps <= 0:
        return []
    ideal = SECOND / fps
    gaps = []
    for before, after in zip(presents, presents[1:]):
        if after - before < max(2.5 * ideal, 24 * MS):
            continue
        if any(before <= end and after >= start for start, end in unobserved):
            continue
        if gaps and before == gaps[-1][1]:
            gaps[-1] = (gaps[-1][0], after)
        else:
            gaps.append((before, after))

    incidents = []
    for start, end in gaps:
        duration = (end - start) / MS
        onset = (start - begin) / SECOND
        evidence = {}
        for label, points in series.items():
            left = bisect_left(points, start - 4 * ideal)
            right = bisect_right(points, end + ideal)
            candidates = points[max(0, left - 1):min(len(points), right + 1)]
            gap = max((b - a for a, b in zip(candidates, candidates[1:])), default=0)
            evidence[label] = round(gap / MS, 3) if len(candidates) >= 2 else None
        first = next((stage for stage, gap in evidence.items()
                      if gap is not None and gap >= max(3 * ideal / MS, duration * .60)), None)
        upstream = list(evidence).index(first) if first else 0
        has_prior = any(value is not None for value in list(evidence.values())[:upstream])
        confidence = "medium" if first and has_prior else "low"
        label = next((phase["label"] for phase in phases
                      if phase["start"] <= onset < phase["end"]), None)
        severity = ("major interruption" if duration >= 500 else "severe freeze" if duration >= 250
                    else "short freeze" if duration >= 100 else "noticeable interruption" if duration >= 50
                    else "frame cadence interruption")
        incidents.append({"time": round(onset, 4), "durationMs": round(duration, 3),
                          "phase": label, "severity": severity,
                          "beforeFrame": (frame_at or {}).get(start), "afterFrame": (frame_at or {}).get(end),
                          "cause": first or "Unknown", "confidence": confidence, "evidenceMs": evidence})
    return incidents
