#include "echo_fec_fixture.h"

#ifndef ECHO_STRICT_IDR_GUARD
#define ECHO_STRICT_IDR_GUARD 0
#endif

// The real linked blocking queue is used with one thread and immediate drain.
int PltCreateMutex(PLT_MUTEX *m) { (void)m; return 0; }
void PltDeleteMutex(PLT_MUTEX *m) { (void)m; }
void PltLockMutex(PLT_MUTEX *m) { (void)m; }
void PltUnlockMutex(PLT_MUTEX *m) { (void)m; }
int PltCreateConditionVariable(PLT_COND *c, PLT_MUTEX *m) { (void)c; (void)m; return 0; }
void PltDeleteConditionVariable(PLT_COND *c) { (void)c; }
void PltSignalConditionVariable(PLT_COND *c) { (void)c; }
void PltWaitForConditionVariable(PLT_COND *c, PLT_MUTEX *m) { (void)c; (void)m; CHECK(false); }

int NegotiatedVideoFormat = VIDEO_FORMAT_AV1_MAIN8;
DECODER_RENDERER_CALLBACKS VideoCallbacks;
static bool rfi;
static unsigned requests, idrs, sent, accepted;
static unsigned long_run, current, first_idr, count;
static unsigned first_submit, last_submit;
static int expected_bytes;
uint64_t LiGetMillis(void) { return PltGetMillis(); }
void connectionSawFrame(uint32_t frame) { (void)frame; }
void connectionSendFrameFecStatus(PSS_FRAME_FEC_STATUS status) { (void)status; }
void connectionDetectedFrameLoss(uint32_t start, uint32_t end) {
    CHECK(start <= end);
    requests++;
}
void connectionReceivedCompleteFrame(uint32_t frame) {
    if (!long_run) accepted |= 1u << frame;
}
void notifyKeyFrameReceived(void) {}
bool isReferenceFrameInvalidationEnabled(void) { return rfi; }
bool LiGetCurrentHostDisplayHdrMode(void) { return false; }
void LiRequestIdrFrame(void) { if (!idrs++) first_idr = current; }

static int submit(PDECODE_UNIT du) {
    if (long_run) {
        CHECK((unsigned)du->frameNumber == current);
        if (!count) first_submit = current;
        last_submit = current;
        count++;
        return DR_OK;
    }
    CHECK(du->frameNumber > 0 && du->frameNumber <= 7);
    CHECK(!(sent & (1u << du->frameNumber)));
    CHECK(du->fullLength == expected_bytes);
    sent |= 1u << du->frameNumber;
    return DR_OK;
}

static void trial(int direct, int kind) {
    long_run = 0;
    arrival = requests = idrs = sent = accepted = 0;
    length = 1408;
    StreamConfig.packetSize = 1392;
    expected_bytes = 10*(StreamConfig.packetSize-16)-8;
    VideoCallbacks.capabilities = direct ? CAPABILITY_DIRECT_SUBMIT : 0;
    VideoCallbacks.submitDecodeUnit = submit;
    RtpvInitializeQueue(&queue);
    initializeVideoDepacketizer(StreamConfig.packetSize);
    unsigned base = 0;
    for (unsigned id=1;id<=7;id++) {
        Frame f;
        // IDR, test P, P, RFI response, IDR, repeat test P, P
        make_frame(&f,id,base,10,20,id==1 || id==5 ? 2 : id==4 ? 5 : 1);
        base += f.total;
        int mode = id == 2 || id == 6 ? kind : 0;
        for (unsigned i=0;i<f.total;i++) {
            if ((mode == 1 && i==0) || (mode == 3 && i<3)) continue;
            send_shard(&f,mode == 2 ? f.total-1-i : i);
        }
        if (!direct) {
            VIDEO_FRAME_HANDLE handle;
            PDECODE_UNIT du;
            while (LiPollNextVideoFrame(&handle,&du)) {
                LiCompleteVideoFrame(handle,submit(du));
            }
        }
        for (unsigned i=0;i<f.total;i++) free(f.bytes[i]);
    }
    CHECK(accepted == sent);
    CHECK((sent & 0x22) == 0x22);
    if (kind <= 1) CHECK(sent == 0xfe);
    if (kind == 2) CHECK(sent == (rfi ? 0xf2 : ECHO_STRICT_IDR_GUARD ? 0xfe : 0xe2));
    if (kind == 3) CHECK(sent == (rfi ? 0x32 : 0x22));
    printf("sequence,%d,%d,%d,%d,",NegotiatedVideoFormat,direct,rfi,kind);
    for (int id=1;id<=7;id++) if (sent & (1u << id)) printf("%d",id);
    printf(",%u,%u\n",requests,idrs);
    RtpvCleanupQueue(&queue);
    destroyVideoDepacketizer();
}

static void strict_reorder(unsigned ahead) {
    long_run = 1;
    count = requests = idrs = first_idr = arrival = 0;
    rfi = false;
    length = 1408;
    StreamConfig.packetSize = 1392;
    VideoCallbacks.capabilities = CAPABILITY_DIRECT_SUBMIT;
    VideoCallbacks.submitDecodeUnit = submit;
    RtpvInitializeQueue(&queue);
    initializeVideoDepacketizer(StreamConfig.packetSize);
    for (current=1;current<=145;current++) {
        Frame f;
        make_frame(&f,current,(current-1)*12,10,20,current==1 || current==145 ? 2 : 1);
        for (unsigned i=0;i<f.total;i++) {
            unsigned x = current==2 && i>=1 && i<=ahead ? (i==1 ? ahead : i-1) : i;
            send_shard(&f,x);
        }
        CHECK(RtpvGetCurrentFrameNumber(&queue) == current+1);
        for (unsigned i=0;i<f.total;i++) free(f.bytes[i]);
    }
    fprintf(stderr,"second index=%u, handed off=%u/145, first IDR request frame=%u\n",ahead,count,first_idr);
    if (ahead <= 3 || ECHO_STRICT_IDR_GUARD) CHECK(count == 145 && !idrs);
    else CHECK(count == 2 && first_idr == 120);
    RtpvCleanupQueue(&queue);
    destroyVideoDepacketizer();
}

static void strict_loss(unsigned start, unsigned run, int direct, int whole) {
    long_run = 1;
    count = requests = idrs = first_idr = arrival = first_submit = last_submit = 0;
    rfi = false;
    length = 1040;
    StreamConfig.packetSize = 1024;
    VideoCallbacks.capabilities = direct ? CAPABILITY_DIRECT_SUBMIT : 0;
    VideoCallbacks.submitDecodeUnit = submit;
    initializeVideoDepacketizer(StreamConfig.packetSize);
    RtpvInitializeQueue(&queue);
    unsigned last = start+run+3;
    for (current=1;current<=last;current++) {
        Frame f;
        make_frame(&f,current,(current-1)*12,10,20,current==1 || current==last ? 2 : 1);
        bool lose = current >= start && current < start+run;
        for (unsigned i=lose ? (whole ? f.total : 3) : 0;i<f.total;i++) send_shard(&f,i);
        if (!direct) {
            VIDEO_FRAME_HANDLE handle;
            PDECODE_UNIT du;
            while (LiPollNextVideoFrame(&handle,&du)) LiCompleteVideoFrame(handle,submit(du));
        }
        for (unsigned i=0;i<f.total;i++) free(f.bytes[i]);
    }
    // No complete predicted picture may reach the consumer until the next actual IDR.
    CHECK(count == start && last_submit == last && first_submit == (start==1 ? last : 1));
    CHECK(first_idr > 0 && first_idr <= start+run);
    printf("loss,%d,%d,%u,%u,%d,%u,%u\n",NegotiatedVideoFormat,direct,start,run,whole,first_idr,idrs);
    RtpvCleanupQueue(&queue);
    destroyVideoDepacketizer();
}

static void matrix(void) {
    for (int direct=0;direct<=1;direct++)
    for (int use=0;use<=1;use++)
    for (int mode=0;mode<4;mode++) {
        rfi = use;
        trial(direct,mode);
    }
    strict_reorder(3);
    strict_reorder(4);
    unsigned spans[] = {1,2,5,60,118,119,120,121,240};
    for (int direct=0;direct<=1;direct++)
    for (unsigned start=1;start<=2;start++)
    for (int whole=0;whole<=1;whole++)
    for (unsigned i=0;i<sizeof(spans)/sizeof(*spans);i++)
        strict_loss(start,spans[i],direct,whole);
}

// Session = IDR, target P, dependent P, recovery IDR. For a late block, the
// remaining shards arrive immediately after the first packet of the next block.
static void blocks(unsigned n, unsigned data, unsigned target, unsigned mode,
                   int direct, unsigned history) {
    long_run = 0;
    arrival = requests = idrs = sent = accepted = first_idr = 0;
    StreamConfig.packetSize = 1392;
    length = StreamConfig.packetSize + MAX_RTP_HEADER_SIZE;
    expected_bytes = n*data*(StreamConfig.packetSize-16)-8;
    VideoCallbacks.capabilities = direct ? CAPABILITY_DIRECT_SUBMIT : 0;
    VideoCallbacks.submitDecodeUnit = submit;
    initializeVideoDepacketizer(StreamConfig.packetSize);
    RtpvInitializeQueue(&queue);
    unsigned base = 0;
    Frame delayed = {0};
    for (current=1;current<=4;current++) {
        for (unsigned b=0;b<n;b++) {
            Frame f;
            make_block(&f,current,base,data,20,current==1 || current==4 ? 2 : 1,b,n);
            unsigned p = f.total - f.data;
            base += f.total;
            unsigned action = current==2 && b==target ? mode : 0;
            if (history==2 && current>=2) {
                for (unsigned i=0;i<f.total;i++)
                    ((PRTP_PACKET)f.bytes[i])->timestamp += 301000*90;
            }
            for (unsigned i=0;i<f.total;i++) {
                if (action==4 || (action==3 && i<=p) || (action==1 && !i)) continue;
                if (action==5 && i==data-1) {
                    delayed = f;
                    break;
                }
                unsigned ahead = action==2 ? p+2 : history && current==1 && b==0 ? 2 : 0;
                send_shard(&f,i>=1 && i<=ahead ? (i==1 ? ahead : i-1) : i);
                if (delayed.total) {
                    for (unsigned j=data-1;j<delayed.total;j++) send_shard(&delayed,j);
                    for (unsigned j=0;j<delayed.total;j++) free(delayed.bytes[j]);
                    delayed.total = 0;
                }
            }
            if (!delayed.total) {
                for (unsigned i=0;i<f.total;i++) free(f.bytes[i]);
            }
        }
        if (!direct) {
            VIDEO_FRAME_HANDLE handle;
            PDECODE_UNIT du;
            while (LiPollNextVideoFrame(&handle,&du)) LiCompleteVideoFrame(handle,submit(du));
        }
    }
    CHECK(!delayed.total && accepted==sent);
    if (mode>=3) CHECK(sent==0x12);
    if (mode<2 || (mode==2 && (history==1 || (!rfi && ECHO_STRICT_IDR_GUARD))))
        CHECK(sent==0x1e);
    if (mode==2) CHECK(sent==0x12 || sent==0x1e);
    printf("blocks,%u,%u,%u,%u,%d,%d,%u,%u,%u,%u,%u\n",n,data,target,mode,direct,rfi,
           history,sent,requests,idrs,first_idr);
    RtpvCleanupQueue(&queue);
    destroyVideoDepacketizer();
}

int main(void) {
    int formats[] = {VIDEO_FORMAT_AV1_MAIN8,VIDEO_FORMAT_H264,VIDEO_FORMAT_H265};
    for (unsigned i=0;i<sizeof(formats)/sizeof(*formats);i++) {
        NegotiatedVideoFormat = formats[i];
        matrix();
    }
    NegotiatedVideoFormat = VIDEO_FORMAT_AV1_MAIN8;
    for (unsigned n=2;n<=4;n++)
    for (unsigned d=12;d<=36;d+=24)
    for (unsigned b=0;b<n;b++)
    for (unsigned mode=0;mode<6;mode++)
    for (unsigned history=0;history<3;history++)
    for (int direct=0;direct<=1;direct++)
    for (int use=0;use<=1;use++) {
        rfi = use;
        blocks(n,d,b,mode,direct,history);
    }
    // At 20% the current sender needs >212 data shards to use multiple blocks.
    // 169 data shards per block yields 2/3/4 blocks under its actual split rule.
    for (unsigned n=2;n<=4;n++)
    for (unsigned b=0;b<n;b++)
    for (unsigned mode=0;mode<6;mode++) {
        rfi = false;
        blocks(n,169,b,mode,1,0);
    }
    uint64_t obs[7];
    CHECK(!EchoReadBenchmarkRecovery(obs));
    EchoSetBenchmarkNetworkEnabled(true);
    CHECK(!EchoReadBenchmarkRecovery(obs));
    // One prediction despite multiple packets crossing the threshold. Reuse
    // allocation over successive initializations to catch stale observations.
    for (int use=0;use<=1;use++) {
        rfi = use;
        for (unsigned mode=2;mode<=3;mode++) {
            blocks(3,12,1,mode,1,0);
            CHECK(EchoReadBenchmarkRecovery(obs));
            CHECK(obs[0]==1 && obs[1]==!use && obs[2]==ECHO_STRICT_IDR_GUARD);
            unsigned deferred = !use && ECHO_STRICT_IDR_GUARD;
            CHECK(obs[3]==!deferred && obs[5]==deferred);
            CHECK(obs[4]==(!deferred && mode==2) && obs[6]==(deferred && mode==2));
        }
    }
    EchoSetBenchmarkNetworkEnabled(false);
    CHECK(!EchoReadBenchmarkRecovery(obs));
    return 0;
}
