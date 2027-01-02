#include "echo_fec_fixture.h"
int NegotiatedVideoFormat = VIDEO_FORMAT_AV1_MAIN8;
// Model a clean strict-IDR stream. The paired depacketizer test uses the real hook.
bool EchoDeferStrictIdrPrediction(void) { return true; }
static Frame frames[3];

static unsigned speculative, definite, lastFrame, reports;

void connectionSawFrame(uint32_t frame) { CHECK(frame == 1 || frame == 2); }
void connectionSendFrameFecStatus(PSS_FRAME_FEC_STATUS status) {
    CHECK(status != NULL);
    reports++;
}
void notifyFrameLost(unsigned frame, bool predicted) {
    CHECK(frame == 1);
    if (predicted) speculative++;
    else definite++;
}

// Real queue transfers ownership here, including packets synthesized by reconstruction.
void queueRtpPacket(PRTPV_QUEUE_ENTRY entry) {
    CHECK(!entry->isParity && entry->length == (int)length);
    PNV_VIDEO_PACKET payload = video(entry->packet);
    unsigned id = payload->frameIndex;
    CHECK(id == 1 || id == 2);
    CHECK(id >= lastFrame);
    lastFrame = id;
    Frame *f = &frames[id];
    unsigned i = f->submitted++;
    CHECK(i < f->data);
    CHECK(entry->packet->sequenceNumber == (uint16_t)(f->base + i));
    PNV_VIDEO_PACKET original = video(f->bytes[i]);
    CHECK(payload->streamPacketIndex == original->streamPacketIndex);
    CHECK(payload->flags == original->flags);
    CHECK(!memcmp(payload + 1, original + 1, length - MAX_RTP_HEADER_SIZE - sizeof(*payload)));
    if (f->submitted == f->data) f->completed = arrival;
    free(entry->packet);
}

static void start(unsigned data, unsigned percent, unsigned packet, bool wrap) {
    arrival = lastFrame = speculative = definite = reports = 0;
    StreamConfig.packetSize = packet;
    length = packet+MAX_RTP_HEADER_SIZE;
    RtpvInitializeQueue(&queue);
    // Model the next expected sequence just before a normal in-session wrap.
    unsigned base = wrap ? 65535-data/2 : 0;
    queue.nextContiguousSequenceNumber = base;
    make_frame(&frames[1],1,base,data,percent,0);
    make_frame(&frames[2],2,base+frames[1].total,4,20,0);
}

static void finish(bool recover) {
    Frame *f = &frames[1], *sentinel = &frames[2];
    for (unsigned i=0; i<sentinel->total; i++) send_shard(sentinel,i);
    CHECK(f->submitted == (recover ? f->data : 0));
    CHECK(!recover || (f->first_possible && f->completed == f->first_possible));
    CHECK(sentinel->completed && sentinel->completed == sentinel->first_possible);
    CHECK(RtpvGetCurrentFrameNumber(&queue) == 3);
    CHECK(recover || definite+speculative >= 1);
    RtpvCleanupQueue(&queue);
    for (int id=1;id<=2;id++)
        for (unsigned i=0;i<frames[id].total;i++) free(frames[id].bytes[i]);
}

static uint32_t draw(uint32_t *state) {
    *state = *state*1664525u + 1013904223u;
    return *state;
}

static void play(unsigned mode, unsigned seed) {
    Frame *f = &frames[1];
    unsigned d = f->data, n = f->total, p = n-d;
    switch (mode) {
        case 0: // Clean.
            for (unsigned i=0;i<n;i++) send_shard(f,i);
            break;
        case 1: // No parity.
            for (unsigned i=0;i<d;i++) send_shard(f,i);
            break;
        case 2: case 3: case 4: // One loss, full budget, or budget+1.
            for (unsigned i=mode==2 ? 1 : p+(mode==4); i<n;i++) send_shard(f,i);
            break;
        case 5:
            for (unsigned i=n;i>0;i--) send_shard(f,i-1);
            break;
        case 6:
            for (unsigned i=0;i<n;i++) {
                send_shard(f,i);
                send_shard(f,i);
            }
            break;
        case 7: // One short at the successor. All remaining packets eventually arrive.
            for (unsigned i=0;i<d-1;i++) send_shard(f,i);
            send_shard(&frames[2],0);
            for (unsigned i=d-1;i<n;i++) send_shard(f,i);
            break;
        case 8: // First systematic shard delayed behind the others but before parity.
            for (unsigned i=1;i<d;i++) send_shard(f,i);
            send_shard(f,0);
            for (unsigned i=d;i<n;i++) send_shard(f,i);
            break;
        default: {
            unsigned order[MAX_SHARDS];
            uint32_t state = seed + 7919*d + 257*p + 89*length + f->base;
            for (unsigned i=0;i<n;i++) order[i]=i;
            for (unsigned i=n;i>1;i--) {
                unsigned j=draw(&state)%i;
                unsigned item=order[j];
                order[j]=order[i-1];
                order[i-1]=item;
            }
            unsigned kept = n-draw(&state)%(p+1);
            for (unsigned i=0;i<kept;i++) {
                send_shard(f,order[i]);
                if (draw(&state)%7==0) send_shard(f,order[i]);
            }
        }
    }
    finish(mode!=4 && mode!=7);
}

int main(void) {
    unsigned sizes[] = {1,2,3,6,10,21,47,85,122};
    unsigned packet[] = {1024,1184,1392};
    unsigned seeds[] = {0,0,0,0,0,0,0,0,0,281,373,467,571};
    const char *names[] = {"clean","no_parity","first_missing","at_budget","over_budget",
                           "reverse","duplicate","overtaken","first_delayed",
                           "explore281","explore373","confirm467","confirm571"};
    puts("mode,cases,complete,late,speculative,definite,status_reports");
    for (unsigned m=0;m<sizeof(seeds)/sizeof(*seeds);m++) {
        unsigned count=0, ok=0, late=0, predicted=0, lost=0, status=0;
        for (unsigned i=0;i<sizeof(sizes)/sizeof(*sizes);i++)
        for (unsigned j=0;j<3;j++)
        for (unsigned pct=5;pct<=35;pct+=15)
        for (unsigned wrap=0;wrap<2;wrap++) {
            start(sizes[i],pct,packet[j],wrap!=0);
            play(m,seeds[m]);
            count++;
            ok += frames[1].completed != 0;
            late += frames[1].first_possible && !frames[1].completed;
            predicted += speculative;
            lost += definite;
            status += reports;
        }
        printf("%s,%u,%u,%u,%u,%u,%u\n",names[m],count,ok,late,predicted,lost,status);
    }
    return 0;
}
