// Exercise the linked release RTP queue with in-memory video shards and a fake clock.
// No socket, codec, display, session or control API. All frames contain synthetic bytes.
#include "Limelight-internal.h"
#include "rs.h"

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "%d: %s\n", __LINE__, #x); exit(1); } } while (0)
#define MAX_SHARDS 255

int AppVersionQuad[4] = {7, 1, 500, -1};
STREAM_CONFIGURATION StreamConfig;
CONNECTION_LISTENER_CALLBACKS ListenerCallbacks;

typedef struct {
    unsigned char *bytes[MAX_SHARDS];
    unsigned data, total, base, id, submitted;
    unsigned first_possible, completed, distinct;
    bool seen[MAX_SHARDS];
} Frame;

static unsigned arrival, length;
static RTP_VIDEO_QUEUE queue;
uint64_t PltGetMillis(void) { return 10000 + arrival; }
static PNV_VIDEO_PACKET video(void *bytes) {
    return (PNV_VIDEO_PACKET)((unsigned char *)bytes + MAX_RTP_HEADER_SIZE);
}

static void make_block(Frame *f, unsigned id, unsigned base, unsigned data, unsigned percent,
                       unsigned kind, unsigned block, unsigned total_blocks) {
    CHECK(block < total_blocks && total_blocks <= 4);
    unsigned tag = (block<<4) | ((total_blocks-1)<<6);
    unsigned parity = (data*percent + 99)/100;
    if (parity < 2 && percent) {
        parity = 2;
        percent = 100*parity/data;
    }
    CHECK(data && parity && data+parity <= MAX_SHARDS);
    *f = (Frame){.data=data, .total=data+parity, .base=base, .id=id};
    for (unsigned i=0; i<f->total; i++) {
        f->bytes[i] = calloc(1,length);
        CHECK(f->bytes[i]);
        if (i >= data) continue;
        PNV_VIDEO_PACKET p = video(f->bytes[i]);
        p->frameIndex = id;
        p->streamPacketIndex = (base+i)<<8;
        p->multiFecFlags = 0x10;
        p->multiFecBlocks = tag;
        p->flags = FLAG_CONTAINS_PIC_DATA | (i == 0 ? FLAG_SOF : 0) |
                   (i+1 == data ? FLAG_EOF : 0);
        uint32_t state = (17u*id + 65537u*i + 19u + 3919u*block);
        for (unsigned j=MAX_RTP_HEADER_SIZE+sizeof(*p); j<length; j++) {
            state = state*1664525u + 1013904223u;
            f->bytes[i][j] = (unsigned char)(state >> 24);
        }
    }
    if (kind && !block) {
        unsigned char *header = (unsigned char *)(video(f->bytes[0])+1);
        unsigned used = length - MAX_RTP_HEADER_SIZE - sizeof(NV_VIDEO_PACKET);
        memset(header,0,8);
        header[0] = 1;
        header[3] = (unsigned char)kind;
        header[4] = used & 255;
        header[5] = used >> 8;
        // Opaque bytes with Annex B boundary/type markers for the parser only.
        // No bitstream is decoded or sent to a device.
        if (NegotiatedVideoFormat & (VIDEO_FORMAT_MASK_H264 | VIDEO_FORMAT_MASK_H265)) {
            bool avc = (NegotiatedVideoFormat & VIDEO_FORMAT_MASK_H264) != 0;
            unsigned char types[] = {0x40,0x42,0x44,0x26};
            if (avc) { types[1]=0x67; types[2]=0x68; types[3]=0x65; }
            if (kind != 2) types[3] = avc ? 0x41 : 0x02;
            unsigned char *q = header + 8;
            memset(q,0x77,used-8);
            for (int j=kind==2 ? (avc ? 1 : 0) : 3; j<4; j++,q+=12) {
                q[0]=q[1]=q[2]=0;
                q[3]=1;
                q[4]=types[j];
                q[5]=1;
            }
        }
    }
    reed_solomon *rs = reed_solomon_new(data,parity);
    CHECK(rs);
    CHECK(reed_solomon_encode(rs,f->bytes,f->total,length) == 0);
    reed_solomon_release(rs);

    // The client receives host-order RTP fields after the socket layer has converted them.
    for (unsigned i=0; i<f->total; i++) {
        PRTP_PACKET rtp = (PRTP_PACKET)f->bytes[i];
        rtp->header = 0x80 | FLAG_EXTENSION;
        rtp->timestamp = id*1500;
        rtp->sequenceNumber = (uint16_t)(base+i);
        PNV_VIDEO_PACKET p = video(rtp);
        p->frameIndex = id;
        p->multiFecBlocks = tag;
        p->fecInfo = (i<<12) | (data<<22) | (percent<<4);
    }
}

static void make_frame(Frame *f, unsigned id, unsigned base, unsigned data, unsigned percent, unsigned kind) {
    make_block(f,id,base,data,percent,kind,0,1);
}

static void send_shard(Frame *f, unsigned i) {
    CHECK(i < f->total);
    ++arrival;
    if (!f->seen[i]) {
        f->seen[i] = true;
        if (++f->distinct == f->data) f->first_possible = arrival;
    }
    unsigned char *buf = calloc(1,length+sizeof(RTPV_QUEUE_ENTRY));
    CHECK(buf);
    memcpy(buf, f->bytes[i], length);
    int result = RtpvAddPacket(&queue,(PRTP_PACKET)buf,length,(PRTPV_QUEUE_ENTRY)(buf+length));
    if (result == RTPF_RET_REJECTED) free(buf);
    else CHECK(result == RTPF_RET_QUEUED);
}
