package com.limelight.binding.video;

import java.util.Locale;
import java.util.Arrays;

/**
 * Headless timeline replay. The pacer is the real production source, with no decoder,
 * network, display or Android callback delivery in this experiment.
 */
public final class AdaptiveTimelineReplay {
    private static final long START = 5_000_000_000L;
    private static final int RESUME = 73;
    private static final int END = RESUME + 4;
    private static final int PHASES = 32;

    static final class Stats {
        int attempts, sent, discarded, repeated, backwards, reused, overBudget, fallback;
        int affected, near;
        long wait;
        // Four refreshes at 144 FPS on a 60 Hz display contain at most ten outputs.
        final long[] decisions = new long[3 * 12];
    }

    static void exercise(AdaptiveFramePacer.Policy policy, float fps, double hz, int phase,
                         boolean burst, boolean skip, Stats stats) {
        simulate(policy, fps, hz, phase, burst, skip ? 1 : 0, 0,
                Boolean.getBoolean("echo.replay.preserveReservation"), stats);
    }

    static void simulate(AdaptiveFramePacer.Policy policy, float fps, double hz, int phase,
                         boolean burst, int omit, int offsetPct, boolean guard, Stats stats) {
        long period = Math.round(1e9 / hz);
        long stream = Math.round(1e9 / fps);
        AdaptiveFramePacer p = new AdaptiveFramePacer(11, fps, -1, true, policy, guard);
        long previousTarget = 0;
        long previousTimestamp = 0;
        int callback = 0;
        boolean hit = false;
        // A late picture immediately before the first post-skip callback, followed
        // by one closely spaced output. Nominal rate and identities are unchanged.
        long first = START + (phase * stream / PHASES);
        long lastBefore = (START + RESUME * period - 1 - first) / stream;
        for (long i = 0; ; i++) {
            long ready = first + i * stream;
            if (burst && i == lastBefore) {
                ready = Math.max(ready, START + RESUME * period - stream / 16);
            }
            if (ready >= START + END * period) break;
            while (START + callback * period <= ready) {
                if (callback < RESUME - omit || callback >= RESUME) {
                    long expected = START + (callback + 2L) * period;
                    if (callback >= RESUME) expected += offsetPct * period / 100;
                    p.updateDisplay(expected, expected - period, period);
                }
                callback++;
            }
            boolean score = ready >= START + RESUME * period;
            long timestamp = p.targetFor(ready);
            if (score) {
                int slot = 3 * (stats.attempts % 12);
                stats.decisions[slot] = timestamp;
                stats.decisions[slot + 1] = p.decisionPresentNs;
                stats.decisions[slot + 2] = p.decisionFlags;
                stats.attempts++;
            }
            if (timestamp == AdaptiveFramePacer.DISCARD) {
                if (score) stats.discarded++;
                continue;
            }
            long target = p.decisionPresentNs;
            if (target <= 0) throw new AssertionError("Unexpected untimed decision");
            if (score) {
                stats.sent++;
                if (timestamp == previousTimestamp) stats.repeated++;
                if (timestamp < previousTimestamp) stats.backwards++;
                if (target > previousTarget && target - previousTarget < period / 2) stats.near++;
                if (target <= previousTarget) {
                    stats.reused++;
                    hit = true;
                }
                if ((p.decisionFlags & AdaptiveFramePacer.TIMING_FALLBACK) != 0) stats.fallback++;
                long horizon = (policy == AdaptiveFramePacer.Policy.SMOOTHEST ? 4 : 3) * period
                        + p.decisionAllowanceNs - 1_000_000L;
                if (target > Math.max(p.decisionEarliestNs, ready + horizon)) stats.overBudget++;
                stats.wait += target - ready;
            }
            p.submitted(i + 1);
            previousTimestamp = timestamp;
            previousTarget = target;
        }
        if (hit) stats.affected++;
    }

    public static void main(String[] args) {
        if (args.length == 1 && "stress".equals(args[0])) {
            stress();
            return;
        }
        System.out.println("policy,video_fps,hz,burst,skip,phases,attempts,sent,discarded,repeated,"
                + "backwards,reused,affected,over_budget,fallback,mean_ms");
        for (AdaptiveFramePacer.Policy policy : new AdaptiveFramePacer.Policy[]{
                AdaptiveFramePacer.Policy.FIXED, AdaptiveFramePacer.Policy.ADAPTIVE,
                AdaptiveFramePacer.Policy.BUDGET_ONLY, AdaptiveFramePacer.Policy.SMOOTHEST}) {
            for (float fps : new float[]{30, 50, 59.94f, 60, 72, 90, 120, 144}) {
                for (double hz : new double[]{60, 90, 96, 119.88, 120, 144, 165}) {
                    for (boolean burst : new boolean[]{false, true}) {
                        for (boolean skip : new boolean[]{false, true}) {
                            Stats s = new Stats();
                            for (int k = 0; k < PHASES; k++) {
                                exercise(policy,fps,hz,k,burst,skip,s);
                            }
                            System.out.printf(Locale.ROOT,
                                    "%s,%s,%s,%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%.6f%n",
                                    policy,fps,hz,burst,skip,PHASES,s.attempts,s.sent,s.discarded,
                                    s.repeated,s.backwards,s.reused,s.affected,s.overBudget,s.fallback,
                                    s.sent == 0 ? 0 : s.wait / (1e6 * s.sent));
                        }
                    }
                }
            }
        }
    }

    private static void stress() {
        System.out.println("policy,omitted,offset_pct,cases,attempts,baseline_collisions,"
                + "guard_collisions,baseline_near,guard_near,regressions,baseline_drops,"
                + "guard_drops,clean_drops,over_budget,baseline_ns,guard_ns,clean_ns,"
                + "changed_cases,more_drops_than_clean");
        for (AdaptiveFramePacer.Policy policy : new AdaptiveFramePacer.Policy[]{
                AdaptiveFramePacer.Policy.FIXED, AdaptiveFramePacer.Policy.ADAPTIVE,
                AdaptiveFramePacer.Policy.BUDGET_ONLY, AdaptiveFramePacer.Policy.SMOOTHEST}) {
            for (int omit = 0; omit <= 4; omit++) {
                for (int offset : new int[]{-12,-5,0,5,12}) {
                    int cases = 0, attempts = 0, oldHits = 0, newHits = 0, oldNear = 0, newNear = 0;
                    int regressions = 0, oldDrops = 0, newDrops = 0, cleanDrops = 0, over = 0;
                    int changed = 0, more = 0;
                    long oldWait = 0, newWait = 0, cleanWait = 0;
                    for (float fps : new float[]{30,50,59.94f,60,72,90,120,144}) {
                        for (double hz : new double[]{60,90,96,119.88,120,144,165}) {
                            for (boolean burst : new boolean[]{false,true}) {
                                for (int k = 0; k < PHASES; k++) {
                                    Stats a = new Stats(), b = new Stats(), c = new Stats();
                                    simulate(policy,fps,hz,k,burst,omit,offset,false,a);
                                    simulate(policy,fps,hz,k,burst,omit,offset,true,b);
                                    simulate(policy,fps,hz,k,burst,0,offset,false,c);
                                    if (a.attempts > a.decisions.length / 3 ||
                                            a.attempts != b.attempts || b.attempts != c.attempts) {
                                        throw new AssertionError("Invalid replay length");
                                    }
                                    cases++;
                                    attempts += a.attempts;
                                    oldHits += a.reused;
                                    newHits += b.reused;
                                    oldNear += a.near;
                                    newNear += b.near;
                                    if (b.reused > a.reused || b.near > a.near) regressions++;
                                    oldDrops += a.discarded;
                                    newDrops += b.discarded;
                                    cleanDrops += c.discarded;
                                    if (b.discarded > c.discarded) more++;
                                    over += b.overBudget;
                                    oldWait += a.wait;
                                    newWait += b.wait;
                                    cleanWait += c.wait;
                                    if (!Arrays.equals(a.decisions,b.decisions)) changed++;
                                }
                            }
                        }
                    }
                    System.out.println(policy + "," + omit + "," + offset + "," + cases + "," + attempts
                            + "," + oldHits + "," + newHits + "," + oldNear + "," + newNear + ","
                            + regressions + "," + oldDrops + "," + newDrops + "," + cleanDrops + ","
                            + over + "," + oldWait + "," + newWait + "," + cleanWait + "," + changed
                            + "," + more);
                }
            }
        }
    }
}
