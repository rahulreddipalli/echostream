#pragma once

#include "EchoIngress.h"
#include <string.h>

// Inspect only the ingress index. Never store the ancillary addresses.
static inline uint32_t ingressIndex(struct msghdr* msg) {
    EchoInterfaceSample sample = {0};
    for (struct cmsghdr* c = CMSG_FIRSTHDR(msg); c; c = CMSG_NXTHDR(msg, c)) {
        if (c->cmsg_len < CMSG_LEN(0) || c->cmsg_len > (size_t)((char*)msg->msg_control +
                msg->msg_controllen - (char*)c)) return 0;
        if (c->cmsg_level == IPPROTO_IP && c->cmsg_type == IP_PKTINFO) {
            struct in_pktinfo info;
            if (c->cmsg_len < CMSG_LEN(sizeof(info))) return 0;
            memcpy(&info, CMSG_DATA(c), sizeof(info));
            echoInterfaceCandidate(&sample, info.ipi_ifindex);
        } else if (c->cmsg_level == IPPROTO_IPV6 && c->cmsg_type == IPV6_PKTINFO) {
            struct in6_pktinfo info;
            if (c->cmsg_len < CMSG_LEN(sizeof(info))) return 0;
            memcpy(&info, CMSG_DATA(c), sizeof(info));
            echoInterfaceCandidate(&sample, info.ipi6_ifindex);
        }
    }
    return sample.index;
}
