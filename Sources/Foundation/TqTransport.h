/* SPDX-License-Identifier: BSD-2-Clause */
/* HTTP and WebSocket on the network (docs/lld/transport.md). */
#ifndef TQ_TRANSPORT_H
#define TQ_TRANSPORT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct TqTransfer TqTransfer;

typedef enum {
    TqTrustOfSystem, /* the certificate is checked against the system's store */
    TqTrustAsked,    /* connects, reads the certificates, and ends with nothing sent */
    TqTrustOfKey,    /* the server's key must have the digest */
} TqTrustRule;

enum { TqNoBody = -2, TqLengthUnknown = -1 };

/* Copied when the transfer starts. */
typedef struct {
    const char *url, *method;
    const char *const *fields; /* "Name: value", and "Name;" for one without a value */
    int field_count;
    int64_t length;            /* of the body, or one of the above */
    double timeout;            /* without a byte, in seconds. 0 for none */
    const char *proxy;         /* a URL, "" for none, NULL for the environment's */
    const char *proxy_user;    /* "name:password", or NULL */
    TqTrustRule trust;
    uint8_t key[32];
    int least_tls, most_tls;   /* 0x0303 is 1.2. 0 for curl's own */
    uint64_t session;
    int limit;                 /* of the session's transfers to one host. 0 for none */
    bool websocket;
} TqTransferRequest;

typedef struct {
    const uint8_t *bytes;
    size_t length;
} TqCertificate;

/* All are called by the one thread of the transport, and must not wait. */
typedef struct {
    /* The transfer then stands still until TqTransferProceed, unless it is a WebSocket. One of these is open if the status is 101, and ends else. */
    void (*head)(void *owner, int status, const char *version, const char *lines, size_t length);
    void (*body)(void *owner, const void *bytes, size_t length);
    void (*sent)(void *owner, int64_t total);
    /* TqTransferGive is awaited. */
    void (*wants)(void *owner);
    /* A piece of a frame, of which so many bytes are still to come. */
    void (*frame)(void *owner, unsigned kind, const void *bytes, size_t length, int64_t left);
    /* Once and last. code is of NSURLErrorDomain, or 0. */
    void (*ended)(void *owner, int code, const TqCertificate *certificates, int count);
    /* No event follows, and the owner may go. */
    void (*gone)(void *owner);
} TqTransferEvents;

/* The bits of a frame's kind. */
enum { TqFrameText = 1, TqFrameBinary = 2, TqFrameContinues = 4, TqFrameClose = 8, TqFramePing = 16, TqFramePong = 64 };

/* From any thread. A transfer lasts until TqTransferAbandon, which every one needs. */
TqTransfer *TqTransferStart(const TqTransferRequest *request, const TqTransferEvents *events, void *owner);
void TqTransferProceed(TqTransfer *transfer);
void TqTransferPause(TqTransfer *transfer, bool paused);
/* The next bytes of the body, which are copied, or with last its end. */
void TqTransferGive(TqTransfer *transfer, const void *bytes, size_t length, bool last);
void TqTransferSendFrame(TqTransfer *transfer, unsigned kind, const void *bytes, size_t length);
/* The end of the owner's interest. What is left of a short answer is read, so that the connection can be kept. */
void TqTransferAbandon(TqTransfer *transfer);

#endif
