// Exercise the production ancillary iterator on synthetic records without sockets.
#define _GNU_SOURCE
#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#include <mswsock.h>
#define msghdr _WSAMSG
#define msg_control Control.buf
#define msg_controllen Control.len
#ifdef CMSG_DATA
#undef CMSG_DATA
#endif
#define CMSG_DATA WSA_CMSG_DATA
#else
#include <sys/socket.h>
#include <netinet/in.h>
#endif
#include <assert.h>
#include "../../main/jni/moonlight-core/moonlight-common-c/src/EchoPacketInfo.h"

static void append(struct msghdr* msg, int level, int type, const void* data, size_t bytes) {
    struct cmsghdr* c = (struct cmsghdr*)((char*)msg->msg_control + msg->msg_controllen);
    c->cmsg_level = level;
    c->cmsg_type = type;
    c->cmsg_len = CMSG_LEN(bytes);
    memcpy(CMSG_DATA(c), data, bytes);
    msg->msg_controllen += CMSG_SPACE(bytes);
}

int main(void) {
    union { struct cmsghdr align; char data[512]; } storage = {0};
    struct msghdr msg = {0};
    msg.msg_control = storage.data;
    struct in_pktinfo v4 = {0};
    struct in6_pktinfo v6 = {0};
    v4.ipi_ifindex = 5;
    v6.ipi6_ifindex = 9;
    uint64_t stamp[2] = {123, 456};
    assert(ingressIndex(&msg) == 0);
    for (int first = 0; first <= 1; first++) {
        for (int ipv6 = 0; ipv6 <= 1; ipv6++) {
            msg.msg_controllen = 0;
            if (first) append(&msg, SOL_SOCKET, 123, stamp, sizeof(stamp));
            if (ipv6) append(&msg, IPPROTO_IPV6, IPV6_PKTINFO, &v6, sizeof(v6));
            else append(&msg, IPPROTO_IP, IP_PKTINFO, &v4, sizeof(v4));
            if (!first) append(&msg, SOL_SOCKET, 123, stamp, sizeof(stamp));
            assert(ingressIndex(&msg) == (ipv6 ? 9u : 5u));
            append(&msg, IPPROTO_IP, IP_PKTINFO, &v4, sizeof(v4));
            assert(ingressIndex(&msg) == 0);
        }
    }
    msg.msg_controllen = 0;
    append(&msg, IPPROTO_IPV6, IPV6_PKTINFO, &v6, sizeof(v6) - 1);
    assert(ingressIndex(&msg) == 0);
    msg.msg_controllen = 0;
    append(&msg, IPPROTO_IP, IP_PKTINFO, &v4, sizeof(v4));
    CMSG_FIRSTHDR(&msg)->cmsg_len = 500;
    assert(ingressIndex(&msg) == 0);
    CMSG_FIRSTHDR(&msg)->cmsg_len = 0;
    assert(ingressIndex(&msg) == 0);
    return 0;
}
