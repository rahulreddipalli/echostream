// Offline C11 test. No sockets or Android runtime required.
#include "../../main/jni/moonlight-core/moonlight-common-c/src/EchoIngress.h"
#include <assert.h>

int main(void) {
    EchoInterfaceSample info = {0};
    echoInterfaceCandidate(&info, 8);
    assert(info.index == 8);
    echoInterfaceCandidate(&info, 8);
    assert(info.index == 0);
    echoInterfaceCandidate(&info, 9);
    assert(info.index == 0);
    info = (EchoInterfaceSample){0};
    echoInterfaceCandidate(&info, -1);
    assert(info.index == 0);
    EchoIngress sample = {0};
    assert(echoSingleIngress(&sample) == 0);
    echoObserveIngress(&sample, 0, 4, false);
    assert(sample.datagrams == 0);
    echoObserveIngress(&sample, 1240, 4, false);
    echoObserveIngress(&sample, 300, 4, false);
    assert(echoSingleIngress(&sample) == 4);
    echoObserveIngress(&sample, 250, 7, false);
    echoObserveIngress(&sample, 340, 4, false);
    assert(sample.transitions == 2 && sample.lastIndex == 4);
    assert(sample.identified == 4 && sample.payloadBytes == 2130);
    assert(echoSingleIngress(&sample) == 0);

    sample = (EchoIngress){0};
    echoObserveIngress(&sample, 1500, 0, false);
    echoObserveIngress(&sample, 720, 4, false);
    assert(echoSingleIngress(&sample) == 0);
    echoObserveIngress(&sample, 600, 9, true);
    echoObserveIngress(&sample, 100, 0, false);
    echoObserveIngress(&sample, 750, 6, false);
    assert(sample.transitions == 1 && sample.truncated == 1);
    assert(sample.datagrams == 5 && sample.identified == 2);
    assert(sample.payloadBytes == 3670 && sample.identifiedBytes == 1470);
    assert(echoSingleIngress(&sample) == 0);

    sample = (EchoIngress){0};
    echoObserveIngress(&sample, 900, 4, true);
    echoObserveIngress(&sample, 100, 4, false);
    assert(sample.identified == 1 && echoSingleIngress(&sample) == 0);

    sample = (EchoIngress){0};
    for (int i = 0; i < 5000000; i++) echoObserveIngress(&sample, 1392, 2, false);
    assert(sample.datagrams == 5000000 && sample.identified == 5000000);
    assert(sample.payloadBytes == UINT64_C(6960000000));
    assert(sample.identifiedBytes == sample.payloadBytes);
    assert(echoSingleIngress(&sample) == 2);
    return 0;
}
