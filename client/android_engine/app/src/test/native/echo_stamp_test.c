#include "../../main/jni/moonlight-core/moonlight-common-c/src/EchoStampAudit.h"
#include <assert.h>

int main(void) {
    assert(echoAuditNs(-1, 999) == 0);
    assert(echoAuditNs(INT64_MAX, 0) == 0);
    assert(echoAuditNs(1, 1000000000) == 0);
    assert(echoAuditNs(1, 50) == 1000000050);
    EchoStampAudit a = {0};
    // Raw timestamp is unchanged. Different midpoint errors invert the estimates.
    echoAuditStamp(&a, 10000, 10100, 1000, 1100, 950);
    echoAuditStamp(&a, 10000, 10350, 1200, 1300, 900);
    assert(a.rawTies == 1 && a.rawBack == 0 && a.mappedBack == 1 && a.tieBack == 1);
    assert(a.maxWidth == 100 && a.maxBack == 50 && a.outside == 0);
    // Arrival stamp moves backwards beyond the bracket, wall clock is continuous.
    echoAuditStamp(&a, 9600, 10550, 1400, 1500, 500);
    assert(a.rawBack == 1 && a.mappedBack == 2 && a.outside == 1);
    assert(a.maxBack == 400 && a.pairs == 2);
    // Wall-clock step and long idle interval invalidate the pair.
    echoAuditStamp(&a, 100000, 100050, 1600, 1700, 1600);
    echoAuditStamp(&a, 1000100000, 1000100050, 1000001600, 1000001700, 1000001600);
    assert(a.resets == 2 && a.pairs == 2);
    echoAuditStamp(&a, 0, 0, 0, 0, 0);
    echoAuditStamp(&a, 10, 11, 5, 50005, 50);
    echoAuditStamp(&a, 100, 99, 100, 110, 100);
    echoAuditStamp(&a, 10, 11, 100, 80, 80);
    echoAuditStamp(&a, 1, 10000000001ULL, 100, 101, 90);
    assert(a.invalid == 5 && a.priorMid == 0);
    echoAuditStamp(&a, 10, 20, 100, 110, 95);
    assert(a.samples == 11 && a.pairs == 2 && a.resets == 2);

    // Known-truth sweep. One hardware timestamp, independent asymmetric
    // sampling errors spanning the accepted bracket. None exceeds the bound.
    EchoStampAudit b = {0};
    for (uint64_t i = 0; i < 20000; i++) {
        uint64_t now = 2000000 + i * 60000;
        uint64_t width = (i * 37) % 50000;
        uint64_t observed = now + (i % 2 ? width : 0);
        echoAuditStamp(&b, 1000000, observed, now, now + width,
                       now + width / 2 - (observed - 1000000));
    }
    assert(b.pairs == 19999 && b.rawTies == b.pairs && !b.invalid && !b.resets);
    assert(b.mappedBack > 9000 && b.tieBack == b.mappedBack && b.outside == 0);
}
