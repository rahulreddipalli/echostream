# EchoStream
- Preserve existing Apollo/Artemis streaming and pairing; do not rewrite decoders.
- Keep host API read-only and certificate pinned. Never commit local credentials.
- No performance, pump or fan changes. Hardware control is opt-in and must fail safe.
- Never claim true headless wake or automatic mode restoration without tests on actual hardware.
- Run host unittest and Flutter tests when available. Explain untested targets.

## Significant streaming performance work

Judge each change by realistic play at the user's selected quality and pacing preference. Use [the roadmap](docs/performance-roadmap.md) as a set of hypotheses. Reassess priority before taking the next item. Preserve existing instructions above, working defaults, expert choices, uncommitted work and unsuccessful evidence.

1. **Understand.** Check branch, revision, dirty tree, local builds and raw evidence. Trace the actual launch, preference resolution, host acceptance, hot path, diagnostics and cleanup. Identify the player symptom and first avoidable delay. Separate inherited, live, lab, local-only, unvalidated and proposed behaviour.
2. **Research.** Check [primary sources and pinned implementations](docs/performance-research.md) against current versions. Inspect callers, preset gates, licences, evaluation conditions and limits. Update the evidence row. Reuse proven mechanisms where applicable.
3. **Hypothesise.** Name the baseline, alternative, affected stages, expected benefit, eligible and adverse regimes, falsifier, minimum worthwhile effect and regression margins before implementation.
4. **Design.** Use [the evidence matrix](docs/performance-policy.md). Prefer the simplest bounded option. Define observations, confidence, activation, hysteresis, expiry, reset, telemetry, fallback, compatibility and rollback. Allocate one end-to-end wait budget. Preserve encoded dependencies and user settings. Adaptive engineering applies across presets. Quality adaptation needs explicit opt-in.
5. **Implement incrementally.** Isolate one causal change behind a reversible gate. Keep observer changes separate. Use factorial controls before combining independent algorithms. Never change games, power or hardware settings to make a comparison pass.
6. **Validate.** Follow [the run card and mandatory gate](docs/performance-acceptance.md). Run relevant automated suites, controlled falsifiers, uncapped ultra and lighter gameplay, variable and CPU-limited supply, actual interaction, affected presets, device/network and sustained checks. Record blocked tests honestly. Synthetic, capped, replay and compile results alone cannot promote a feature.
7. **Review.** Compare requested, resolved, accepted and observed settings. Check freshness, ordered cadence, latency, tails, delivered quality, audio, resources and session reliability. Retain anomalies, rejected attempts and fallback time. Separate compositor estimates from physical response. Avoid claims based on incomparable internal counters.
8. **Document.** Update roadmap status, research and decision, test commands, versions, per-run evidence, limitations, active conditions, fallback and remaining work. Preserve historical definitions and report schema changes.
9. **Decide.** Reject or redesign an unsupported hypothesis, limit deployment to validated conditions or leave it experimental if evidence is missing. Promote only after every gate passes and rollback is exercised. Explicitly review changed assumptions and better-supported alternatives.
