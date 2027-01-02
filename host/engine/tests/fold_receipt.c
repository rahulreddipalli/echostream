// M6.1 standalone Android lab receiver. No replies, no device changes.
// Bind one specific address and accept datagrams only from the test sender.
#include <arpa/inet.h>
#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

enum { LIMIT = 20000 };
struct sample { uint64_t index, stamp, read; };
static struct sample samples[LIMIT];

static uint64_t ns(struct timespec ts) {
    return (uint64_t)ts.tv_sec * 1000000000 + ts.tv_nsec;
}

static uint64_t now(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts)) exit(2);
    return ns(ts);
}

int main(int argc, char **argv) {
    if (argc != 6) return 1;
    int port = atoi(argv[3]), count = atoi(argv[4]);
    struct sockaddr_in local = {.sin_family = AF_INET};
    struct sockaddr_in peer = {.sin_family = AF_INET, .sin_port = htons(port)};
    if (port < 1024 || port > 65535 || count < 1 || count > LIMIT ||
        inet_pton(AF_INET, argv[1], &local.sin_addr) != 1 || !local.sin_addr.s_addr ||
        inet_pton(AF_INET, argv[2], &peer.sin_addr) != 1 || !peer.sin_addr.s_addr) return 1;
    int s = socket(AF_INET, SOCK_DGRAM, 0), on = 1;
    socklen_t len = sizeof local;
    if (s < 0 || setsockopt(s, SOL_SOCKET, SO_TIMESTAMPNS, &on, sizeof on) ||
        bind(s, (void *)&local, len) || connect(s, (void *)&peer, sizeof peer) ||
        getsockname(s, (void *)&local, &len)) return 2;
    int requested = 1024 * 1024, effective = 0;
    if (atoi(argv[5]) && setsockopt(s, SOL_SOCKET, SO_RCVBUF, &requested, sizeof requested)) return 6;
    len = sizeof effective;
    if (getsockopt(s, SOL_SOCKET, SO_RCVBUF, &effective, &len)) return 7;
    int overflow = setsockopt(s, SOL_SOCKET, SO_RXQ_OVFL, &on, sizeof on) ? -1 : 0;
    printf("ready %u %d\n", ntohs(local.sin_port), effective);
    fflush(stdout);
    uint64_t end = now() + 5000000000ULL;
    int n = 0;
    struct pollfd p = {.fd=s, .events=POLLIN};
    while (n < count && now() < end) {
        int result = poll(&p, 1, 400);
        if (!result && n) break;
        if (!result || (result < 0 && errno == EINTR)) continue;
        if (result < 0 || !(p.revents & POLLIN)) return 3;
        uint32_t buf[375];
        struct iovec iov = {buf, sizeof buf};
        union { struct cmsghdr align; char data[CMSG_SPACE(sizeof(struct timespec))+
                                               CMSG_SPACE(sizeof(uint32_t))]; } control;
        struct msghdr msg = {.msg_iov=&iov, .msg_iovlen=1, .msg_control=control.data,
                              .msg_controllen=sizeof control.data};
        ssize_t bytes = recvmsg(s, &msg, 0);
        uint64_t read = now();
        if (bytes < 8 || (msg.msg_flags & (MSG_TRUNC | MSG_CTRUNC)) ||
            memcmp(buf, "ECH6", 4)) return 4;
        uint64_t stamp = 0;
        for (struct cmsghdr *c = CMSG_FIRSTHDR(&msg); c; c = CMSG_NXTHDR(&msg, c)) {
            if (c->cmsg_level == SOL_SOCKET && c->cmsg_type == SO_RXQ_OVFL &&
                c->cmsg_len == CMSG_LEN(sizeof(uint32_t))) memcpy(&overflow, CMSG_DATA(c), sizeof overflow);
            if (c->cmsg_level == SOL_SOCKET && c->cmsg_type == SO_TIMESTAMPNS &&
                c->cmsg_len == CMSG_LEN(sizeof(struct timespec))) {
                struct timespec ts;
                memcpy(&ts, CMSG_DATA(c), sizeof ts);
                stamp = ns(ts);
            }
        }
        if (!stamp) return 5;
        samples[n++] = (struct sample){ntohl(buf[1]), stamp, read};
    }
    close(s);
    printf("samples %d %d\n", n, overflow);
    return fwrite(samples, sizeof samples[0], n, stdout) != (size_t)n;
}
