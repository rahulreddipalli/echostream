#pragma once

#include <stdbool.h>
#include <stdint.h>

// Benchmark-only video socket observations, before decryption and FEC.
// One receive thread owns the counters. Read them only after joining that thread.
// No interface name or packet address is stored. Zero is an unknown interface.
typedef struct {
    uint64_t datagrams;
    uint64_t payloadBytes;
    uint64_t identified;
    uint64_t identifiedBytes;
    uint64_t truncated;
    uint64_t transitions;
    uint32_t lastIndex;
    bool packetInfo;
} EchoIngress;

// An absent, invalid or duplicate packet-info record cannot identify a read.
typedef struct {
    uint32_t index;
    bool seen;
} EchoInterfaceSample;

static inline void echoInterfaceCandidate(EchoInterfaceSample* sample, int index) {
    sample->index = !sample->seen && index > 0 ? (uint32_t)index : 0;
    sample->seen = true;
}

static inline void echoObserveIngress(EchoIngress* counts, uint32_t bytes,
                                     uint32_t index, bool truncated) {
    if (bytes == 0) return;
    counts->datagrams++;
    counts->payloadBytes += bytes;
    if (truncated) {
        counts->truncated++;
        return;
    }
    if (!index) return;
    counts->identified++;
    counts->identifiedBytes += bytes;
    if (counts->lastIndex && counts->lastIndex != index) counts->transitions++;
    counts->lastIndex = index;
}

// Resolve this index after stop. Partial coverage and A -> B -> A are ambiguous.
static inline uint32_t echoSingleIngress(const EchoIngress* counts) {
    return counts->datagrams && counts->datagrams == counts->identified &&
           counts->payloadBytes == counts->identifiedBytes && !counts->transitions &&
           !counts->truncated ? counts->lastIndex : 0;
}
