// Offline two-mailbox model. Only the schedule implementation is production code.
#include "../native/src/capture_schedule.h"
#include "../native/src/capture_confidence.h"
#include <cassert>
#include <cmath>
#include <iostream>
#include <string>
#include <vector>

namespace {
using Schedule = echostream_host::capture_schedule;
using Ns = std::int64_t;
using namespace std::chrono_literals;
constexpr Ns start = 1'000'000'000;
constexpr int warm = 64, slots = 768;
enum class Picker { legacy, production, immediate, bounded, confidence, recovery };
struct Job {
    Ns arrive, pickup = 0, ready = 0, output = 0;
    unsigned id, policy = 0;
    Job(Ns t, unsigned n): arrive(t), id(n) {}
};
struct Result {
    std::vector<Job> captured, output;
    unsigned overwritten = 0, displaced = 0, rejected = 0, resets = 0;
};
struct Work {
    Ns period;
    unsigned pressure, seed;
    // Time-indexed disturbance shared by policies, not a policy-specific RNG stream.
    Ns wake(Ns when) const {
        if (!pressure) return 0;
        auto i = unsigned((when - start) / period) + seed;
        if (pressure == 4) return i % 73 == 0 ? 2'000'000 : 50'000 + (i * 37 % 231) * 1000;
        if (pressure == 2 && i % 83 == 0) return period * 3 / 4;
        return period * (1 + (i * 17 % 6)) / 200;
    }
    Ns copy(Ns at) const {
        if (!pressure) return 0;
        if (pressure == 4) return 250'000;
        return pressure == 2 && ((at - start) / period + seed) % 51 == 0 ?
            period * 6 / 5 : period / 40;
    }
    Ns encode(Ns at) const {
        if (!pressure) return 0;
        auto slot = (at - start) / period + seed;
        if (pressure == 4) return slot % 61 == 0 ? 9'000'000 : 2'600'000 + (slot * 13 % 20) * 100'000;
        if (pressure == 3 && slot % 160 < 48) return period * 7 / 5;
        return period * 3 / 10;
    }
};

Result replay(const std::vector<Job>& source, Work work, Picker picker, bool bypass) {
    using Clock = Schedule::time;
    auto point = [](Ns t) { return Clock{std::chrono::nanoseconds{t}}; };
    Ns p = work.period;
    assert(p > 0);
    Schedule schedule{std::chrono::nanoseconds{p}};
    echostream_host::capture_confidence confidence{std::chrono::nanoseconds{p}};
    const bool gated = picker == Picker::confidence || picker == Picker::recovery;
    const bool timed = picker == Picker::production || gated;
    Result run;
    Ns available = start, group = 0, creditTick = 0, prior = 0;
    size_t index = 0;
    while (index < source.size()) {
        bool useSchedule = timed && schedule.policy() != Schedule::mode::learning &&
          (!gated || confidence.trusted());
        bool grouped = picker == Picker::legacy || (timed && !useSchedule);
        Ns due = 0;
        if (useSchedule) {
            due = schedule.next().time_since_epoch().count();
            if (gated) {
                // Offline-only alternative. If the last picture waited over a
                // quarter period, permit a bounded earlier recovery pickup.
                const auto &last = run.captured.back();
                if (picker == Picker::recovery && last.pickup - last.arrive > p/4) {
                    due = std::max(due, last.pickup + 3*p/4);
                } else {
                    due = confidence.next(schedule.next()).time_since_epoch().count();
                }
            }
        }
        else if (grouped && group > available) due = group;
        else if (picker == Picker::bounded && prior) due = std::max(prior + p * 3/4, creditTick - p/4);
        Ns now = due > available ? due + work.wake(due) : available;
        const bool pollHit = grouped && due > 0 && source[index].arrive <= now;
        if (source[index].arrive > now + 200'000'000) {
            available = now + 210'000'000; // empty blocking snapshot and 10 ms backoff
            schedule.reset();
            confidence.reset();
            group = creditTick = prior = 0;
            ++run.resets;
            continue;
        }
        if (source[index].arrive > now) {
            now = source[index].arrive;
            now += work.wake(now);
        }
        const auto first = index;
        while (index + 1 < source.size() && source[index+1].arrive <= now) ++index;
        run.overwritten += unsigned(index - first);
        Job job = source[index++];
        job.pickup = now;
        job.ready = now + work.copy(now);
        job.policy = useSchedule ? unsigned(schedule.policy()) : unsigned(!grouped);
        if (timed) schedule.observe(job.id, point(job.arrive), point(now));
        if (gated) {
            confidence.observe(job.id, point(job.arrive), point(now));
            confidence.account(std::chrono::nanoseconds{job.ready - now},
                               std::chrono::nanoseconds{due > available ? work.wake(due) : 0});
        }
        // Pickup is a proxy for the legacy frame timestamp. Do not substitute WGC stage 18.
        group = (pollHit ? group : now) + p;
        creditTick = !prior || now > creditTick + p ? now + p : creditTick + p;
        prior = now;
        available = job.ready;
        run.captured.push_back(job);
    }
    // safe::event_t::raise replaces any queued image. Encoding never blocks
    // the upstream capture worker in this model. Service includes conversion.
    Ns freeAt = start, expected = 0;
    index = 0;
    while (index < run.captured.size()) {
        Ns pop = std::max(freeAt, run.captured[index].ready);
        const auto first = index;
        while (index + 1 < run.captured.size() && run.captured[index+1].ready <= pop) ++index;
        run.displaced += unsigned(index - first);
        Job job = run.captured[index++];
        Ns delta = job.pickup - expected;
        if (delta < -(p/4) && !(bypass && (!timed || job.policy))) {
            ++run.rejected;
            continue;
        }
        expected = (delta >= -(p/4) && delta < p/4 ? expected : job.pickup) + p;
        job.output = freeAt = pop + work.encode(pop);
        assert(job.output >= job.ready && job.ready >= job.pickup && job.pickup >= job.arrive);
        assert(run.output.empty() || job.id > run.output.back().id);
        run.output.push_back(job);
    }
    assert(source.size() == run.overwritten + run.captured.size());
    assert(run.captured.size() == run.displaced + run.rejected + run.output.size());
    return run;
}

// Stable deterministic generator. IDs count callback observations, never game renders.
std::vector<Job> producer(Ns p, unsigned seed, unsigned regime) {
    std::vector<Job> jobs;
    std::uint32_t rng = seed;
    auto sample = [&]() {
        rng = 1664525U * rng + 1013904223U;
        return double(rng >> 8) / 16777216.;
    };
    Ns t = start + Ns(sample() * p), end = start + (warm + slots)*p;
    while (t < end) {
        auto i = jobs.size();
        auto phase = (t - start) / p;
        jobs.emplace_back(t, unsigned(i + 1));
        double step = 1;
        switch (regime) {
            case 0: step = 1.6; break;                        // supply limited
            case 1: step = 1; break;
            case 2: step = .5; break;
            case 3: step = .35 + .25 * sample(); break;       // variable surplus
            case 4: step = i % 2 ? 1.45 : .55; break;
            case 5: step = (.55 + 1.1 * sample()) * ((phase / 80) % 2 ? 1.3 : .65); break;
            case 6: step = i % 15 == 0 ? 3 : i % 15 < 4 ? 1./3 : 1; break;
            case 7: step = i % 200 == 199 ? 350'000'000. / p : .85; break;
            case 8: step = (1'000'000'000. / 144) / p; break;
            case 9: step = (1'001'000'000. / 60) / p; break;
            // Independent compositor slots with callback jitter and occasional
            // missed slots. Unlike the legacy synthetic cases this is neither
            // a flat producer nor a repeating burst.
            case 10: {
                const auto slot = std::llround((t-start)/double(p));
                const int advance = sample() < .035 ? 2 : 1;
                t = start + Ns(std::llround((slot + advance + .4 * (sample() - .5)) * p));
                continue;
            }
            default: assert(false);
        }
        t += std::max<Ns>(1, std::llround(p * step));
    }
    return jobs;
}

void check() {
    constexpr Ns p = 10'000'000;
    Work quiet{p, 0, 7};
    for (auto picker : {Picker::legacy, Picker::production, Picker::immediate, Picker::bounded}) {
        for (bool bypass : {false, true}) {
            auto equal = replay(producer(p, 7, 1), quiet, picker, bypass);
            assert(equal.output.size() == slots + warm);
            for (auto &j : equal.output) assert(j.output == j.arrive);
        }
    }
    auto twice = producer(p, 7, 2);
    auto legacy = replay(twice, quiet, Picker::legacy, false);
    auto instant = replay(twice, quiet, Picker::immediate, true);
    assert(instant.output.size() == twice.size() && legacy.overwritten > 800);
    assert(replay(twice, quiet, Picker::immediate, false).rejected > 800);
    assert(replay(twice, {p,3,7}, Picker::immediate, true).displaced > 0);
    auto stalled = replay(producer(p, 7, 7), quiet, Picker::production, true);
    assert(stalled.resets >= 2);
    auto learned = replay(twice, quiet, Picker::production, true);
    assert(learned.captured.back().policy == unsigned(Schedule::mode::surplus));
    // Ties replace the earlier pending item. A later arrival is never seen early.
    auto tie = replay({{start,1},{start+p,2},{start+p,3},{start+p+1,4}}, quiet, Picker::legacy, false);
    assert(tie.output.size() == 3 && tie.output[1].id == 3 && tie.output.back().id == 4);
}

void score(const std::vector<Job>& jobs, Work work, unsigned hz1000, unsigned regime,
           unsigned method, bool bypass) {
    auto run = replay(jobs, work, Picker(method), bypass);
    Ns p = work.period, lo = start + warm*p, hi = lo + slots*p;
    std::vector<Ns> ages, intervals;
    Ns previous = 0;
    unsigned gaps = 0, copies = 0, compressed = 0;
    for (auto &job : run.captured) copies += job.pickup >= lo && job.pickup < hi;
    for (auto &job : run.output) {
        if (job.output < lo || job.output >= hi) continue;
        ages.push_back(job.output - job.arrive);
        if (previous) {
            intervals.push_back(job.output - previous);
            gaps += 2*(job.output-previous) > 3*p;
            compressed += 4*(job.output-previous) < 3*p;
        }
        previous = job.output;
    }
    assert(!intervals.empty());
    auto quantile = [p](auto &series, unsigned percent) {
        auto k = (series.size() * percent - 1) / 100;
        std::nth_element(series.begin(), series.begin()+k, series.end());
        return double(series[k])/p;
    };
    const char* names[] = {"m2", "m31", "immediate", "bounded", "confidence", "recovery"};
    const char* supply[] = {"slow","equal","double","surplus","alternating","variable","burst","static",
                            "fixed144","fixed59_94","jittered"};
    std::cout << work.seed << ',' << hz1000 << ',' << supply[regime] << ',' << work.pressure
              << ',' << names[method] << ',' << bypass << ',' << jobs.size() << ',' << run.overwritten
              << ',' << run.displaced << ',' << run.rejected << ',' << run.resets << ',' << copies
              << ',' << ages.size() << ',' << gaps << ',' << quantile(ages,50) << ',' << quantile(ages,95)
              << ',' << quantile(intervals,99) << ',' << *std::max_element(intervals.begin(),intervals.end())/double(p)
              << ',' << compressed << ',' << quantile(intervals,1) << '\n';
}
// Export synthetic event times only. Keep encoder and arrival traces on
// the same relative clock for the offline network queue simulation.
void delivery(unsigned seed, bool confidence) {
    std::cout << "seed,hz1000,regime,pressure,picker,bypass,period,source_id,arrival,output\n";
    for (unsigned hz : {30000, 59940, 90000, 120000}) {
        Ns p = 1'000'000'000'000LL / hz;
        for (unsigned regime : {1,3,5,6,10}) {
            if (!confidence && regime == 10) continue;
            auto jobs = producer(p,seed,regime);
            for (unsigned pressure : {1,2,3}) {
                for (Picker picker : {Picker::legacy,Picker::production,Picker::confidence}) {
                    if (!confidence && picker == Picker::confidence) continue;
                    for (bool bypass : {false,true}) {
                        if (confidence && bypass != (picker != Picker::legacy)) continue;
                        auto run = replay(jobs,{p,pressure,seed},picker,bypass);
                        for (const auto& j : run.output) {
                            if (j.output >= start + (warm+slots)*p) break;
                            std::cout << seed << ',' << hz << ',' << regime << ',' << pressure
                                      << ',' << (picker==Picker::legacy ? "m2" :
                                                 picker==Picker::production ? "m31" : "confidence")
                                      << ',' << bypass << ',' << p << ',' << j.id
                                      << ',' << j.arrive-start << ',' << j.output-start << '\n';
                        }
                    }
                }
            }
        }
    }
}
} // namespace

int main(int argc, char** argv) {
    check();
    if (argc == 1) return 0;
    if (argc == 3 && (std::string(argv[1]) == "--delivery" || std::string(argv[1]) == "--confidence-delivery")) {
        delivery(unsigned(std::stoul(argv[2])), std::string(argv[1]) == "--confidence-delivery");
        return 0;
    }
    std::cout.precision(10);
    std::cout << "seed,millihz,supply,pressure,picker,bypass,produced,overwritten,displaced,rejected,resets,"
                 "copies,fresh,gaps,age50,age95,interval99,worst,compressed,interval01\n";
    const bool candidate = std::string(argv[1]) == "--confidence";
    for (int arg = candidate ? 2 : 1; arg < argc; ++arg) {
        unsigned seed = unsigned(std::stoul(argv[arg]));
        for (unsigned hz : {23976, 30000, 59940, 60000, 90000, 119880, 120000, 144000, 240000}) {
            Ns p = 1'000'000'000'000LL / hz;
            for (unsigned source = 0; source < (candidate ? 11u : 10u); ++source) {
                auto jobs = producer(p, seed, source);
                for (unsigned pressure = 1; pressure <= 4; ++pressure)
                    for (unsigned method = 0; method < (candidate ? 6u : 4u); ++method)
                        for (bool bypass : {false, true})
                            score(jobs, {p, pressure, seed}, hz, source, method, bypass);
            }
        }
    }
}
