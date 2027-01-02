#pragma once

#include "Video.h"
#include "EchoIngress.h"
#include "EchoStampAudit.h"

typedef struct _RTPV_QUEUE_ENTRY {
    struct _RTPV_QUEUE_ENTRY* next;
    struct _RTPV_QUEUE_ENTRY* prev;
    PRTP_PACKET packet;
    uint64_t receiveTimeMs;
    uint64_t traceFirstPacketNs;
    uint32_t presentationTimeMs;
    int length;
    bool isParity;
} RTPV_QUEUE_ENTRY, *PRTPV_QUEUE_ENTRY;

typedef struct _RTPV_QUEUE_LIST {
    PRTPV_QUEUE_ENTRY head;
    PRTPV_QUEUE_ENTRY tail;
    uint32_t count;
} RTPV_QUEUE_LIST, *PRTPV_QUEUE_LIST;

typedef struct _RTP_VIDEO_QUEUE {
    RTPV_QUEUE_LIST pendingFecBlockList;
    RTPV_QUEUE_LIST completedFecBlockList;

    uint64_t bufferFirstRecvTimeMs;
    uint64_t traceBlockFirstPacketNs;
    uint32_t bufferLowestSequenceNumber;
    uint32_t bufferHighestSequenceNumber;
    uint32_t bufferFirstParitySequenceNumber;
    uint32_t bufferDataPackets;
    uint32_t bufferParityPackets;
    uint32_t receivedDataPackets;
    uint32_t receivedParityPackets;
    uint32_t receivedHighestSequenceNumber;
    uint32_t fecPercentage;
    uint32_t nextContiguousSequenceNumber;
    uint32_t missingPackets; // # of holes behind receivedHighestSequenceNumber
    bool useFastQueuePath;
    bool reportedLostFrame;

    uint32_t currentFrameNumber;

    bool multiFecCapable;
    uint8_t multiFecCurrentBlockNumber;
    uint8_t multiFecLastBlockNumber;

    uint32_t lastOosFramePresentationTimestamp;
    bool receivedOosData;
} RTP_VIDEO_QUEUE, *PRTP_VIDEO_QUEUE;

#define RTPF_RET_QUEUED    0
#define RTPF_RET_REJECTED  1

void RtpvInitializeQueue(PRTP_VIDEO_QUEUE queue);
void RtpvCleanupQueue(PRTP_VIDEO_QUEUE queue);
void EchoSetVideoTraceEnabled(bool enabled);
bool EchoBenchmarkReceiving(void);
void EchoEnableBenchmarkIngress(void);
EchoIngress* EchoBenchmarkIngress(void);
void EchoEnableStampAudit(void);
EchoStampAudit* EchoBenchmarkStampAudit(void);
void EchoBenchmarkSubmitAttempt(bool direct);
bool EchoReadSubmitAttempts(uint64_t counts[2]);
void EchoBenchmarkRecoveryInit(bool strictIdr);
bool EchoReadBenchmarkRecovery(uint64_t counts[7]);
void EchoBenchmarkRead(uint64_t start, uint64_t received, uint64_t kernel);
void EchoSetBenchmarkNetworkEnabled(bool enabled);
bool EchoReadBenchmarkNetwork(uint32_t firstPacket, uint32_t endPacket,
                              uint32_t firstFrame, uint32_t endFrame, uint32_t counts[4]);
uint64_t EchoVideoTraceNowNs(void);

int RtpvAddPacket(PRTP_VIDEO_QUEUE queue, PRTP_PACKET packet, int length, PRTPV_QUEUE_ENTRY packetEntry);
uint32_t RtpvGetCurrentFrameNumber(PRTP_VIDEO_QUEUE queue);
void RtpvSubmitQueuedPackets(PRTP_VIDEO_QUEUE queue);
