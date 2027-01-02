#pragma once

#include <stdbool.h>
#include <stdint.h>

// One benchmark receive thread owns this diagnostic. Only relative aggregate
// counts and durations can leave it. Never alter packet timestamps or order.
typedef struct {
    uint64_t samples, invalid, pairs, resets;
    uint64_t rawTies, rawBack, mappedBack, tieBack, outside, maxWidth, maxBack;
    uint64_t priorRaw, priorWall, priorMapped, priorMid, priorRadius;
} EchoStampAudit;

static inline uint64_t echoAuditNs(int64_t sec, int64_t ns) {
    if (sec < 0 || ns < 0 || ns >= 1000000000 ||
        (uint64_t)sec > (UINT64_MAX - (uint64_t)ns) / 1000000000) return 0;
    return (uint64_t)sec * 1000000000 + (uint64_t)ns;
}

static inline void echoAuditStamp(EchoStampAudit* a, uint64_t raw, uint64_t wall,
                                  uint64_t before, uint64_t after, uint64_t mapped) {
    a->samples++;
    if (!raw || wall < raw || wall - raw >= 10000000000ULL ||
        !before || after < before || after - before >= 50000 ||
        !mapped || mapped > after) {
        a->invalid++;
        a->priorMid = 0;
        return;
    }
    uint64_t width = after - before;
    uint64_t mid = before + width / 2;
    uint64_t radius = (width + 1) / 2;
    if (width > a->maxWidth) a->maxWidth = width;
    if (a->priorMid) {
        bool reset = before < a->priorMid || wall < a->priorWall ||
                     mid - a->priorMid >= 1000000000;
        uint64_t uncertainty = 0;
        if (!reset) {
            // Reject large wall steps or suspend discontinuities. 1000 ppm
            // is a sensitivity assumption, not a guarantee of clock accuracy.
            uint64_t elapsed = mid - a->priorMid;
            uint64_t real = wall - a->priorWall;
            uncertainty = radius + a->priorRadius + (elapsed + 999) / 1000;
            reset = (elapsed > real ? elapsed - real : real - elapsed) > uncertainty;
        }
        if (reset) {
            a->resets++;
        } else {
            a->pairs++;
            a->rawTies += raw == a->priorRaw;
            a->rawBack += raw < a->priorRaw;
            if (mapped < a->priorMapped) {
                uint64_t delta = a->priorMapped - mapped;
                a->mappedBack++;
                a->tieBack += raw == a->priorRaw;
                a->outside += delta > uncertainty;
                if (delta > a->maxBack) a->maxBack = delta;
            }
        }
    }
    a->priorRaw = raw;
    a->priorWall = wall;
    a->priorMapped = mapped;
    a->priorMid = mid;
    a->priorRadius = radius;
}
