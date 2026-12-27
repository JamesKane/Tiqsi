/* SPDX-License-Identifier: BSD-2-Clause */
/* What the files of sessions know of each other (docs/lld/url-session.md). W stands for a session's serial queue: what is
   marked so is called and read on it alone. */
#ifndef TQ_SESSION_H
#define TQ_SESSION_H

#include <dispatch/dispatch.h>
#include <pthread.h>

#include "TqLoading.h"
#include "TqTransport.h"

@class TqLoad;

typedef struct TqConfiguration {
    NSString *identifier, *container;
    NSURLRequestCachePolicy policy;
    NSTimeInterval request_timeout, resource_timeout;
    NSURLRequestNetworkServiceType service;
    BOOL cellular, expensive, constrained, waits, discretionary, launches, pipelining, cookies, idle;
    NSDictionary *proxies, *fields;
    uint16_t least_tls, most_tls;
    NSHTTPCookieAcceptPolicy accept;
    NSInteger connections;
    NSHTTPCookieStorage *cookie_storage;
    NSURLCredentialStorage *credential_storage;
    NSURLCache *cache;
    NSArray *protocols;
    NSURLSessionMultipathServiceType multipath;
} TqConfiguration;

typedef struct TqSession {
    NSURLSessionConfiguration *configuration;
    id delegate;             /* until the session is invalidated and empty */
    NSOperationQueue *queue;
    void (^runner)(dispatch_block_t call); /* in the place of the queue, for a connection */
    dispatch_queue_t work;   /* W */
    uint64_t number;
    bool shared, registered; /* the second: asks the classes that were registered */
    pthread_mutex_t lock;    /* of what follows */
    NSMutableArray *tasks;   /* that have not completed */
    NSUInteger last_identifier;
    bool invalid, told;
    NSString *description;
    NSMutableDictionary *trusted; /* W: what was decided of a server: the digest of its key, or empty for the system's check */
} TqSession;

typedef enum { TqDataTask, TqUploadTask, TqDownloadTask, TqWebSocketTask } TqTaskKind;

typedef struct TqTask {
    NSURLSession *session;
    TqTaskKind kind;
    NSUInteger identifier;
    pthread_mutex_t lock; /* of what follows, up to the mark */
    NSURLRequest *original, *current;
    NSURLResponse *response;
    NSError *error;
    NSURLSessionTaskState state;
    int64_t received, sent, to_receive, to_send, client_sends, client_receives;
    float priority;
    BOOL incremental;
    NSString *description;
    NSDate *begins;
    id delegate;
    NSProgress *progress;
    NSMutableArray *calls;  /* for the delegate, one after another */
    bool calling;
    NSMutableData *pending; /* that the delegate has not taken */
    bool wrote;             /* a call that will tell of it is under way */
    int64_t written_told;
    /* The mark. W: */
    id handler;             /* a block */
    NSMutableData *data;    /* for it */
    TqLoad *load;
    bool started, over;
    bool waiting;           /* for a network, and the delegate has been told */
    int redirects;
    int64_t sent_told;      /* of the body that goes out now */
    dispatch_source_t timer;
    NSData *body;           /* of an upload */
    NSURL *file;
    bool streams;           /* the delegate gives the body */
    int output;             /* of a download, or -1 */
    NSString *path;
    int64_t offset;         /* what a resumed download had already */
    void (^resume_handler)(NSData *data);
} TqTask;

@interface NSURLSessionConfiguration (Tq)
- (const TqConfiguration *)tq_values;
@end

@interface NSURLSession (Tq)
+ (NSURLSession *)tq_sessionWithConfiguration:(NSURLSessionConfiguration *)configuration delegate:(id)delegate runner:(void (^)(dispatch_block_t call))runner;
- (void)tq_ended:(NSURLSessionTask *)task;
/* Tells the delegate that the session is over, if it is. */
- (void)tq_checkOver;
@end

@interface NSURLSessionTask (Tq)
- (instancetype)tq_initWithSession:(NSURLSession *)session kind:(TqTaskKind)kind request:(NSURLRequest *)request;
- (TqTask *)tq_task;
/* W. What each kind of task does; a WebSocket has its own. */
- (void)tq_begin;
- (void)tq_pause:(bool)paused;
- (void)tq_stop; /* lets go of the network */
- (void)tq_tellEnd:(NSError *)error;
/* W. The end, once. */
- (void)tq_end:(NSError *)error;
- (void)tq_endWithCode:(NSInteger)code;
/* From any thread: the block is called in the delegate's queue, after those before it. */
- (void)tq_call:(dispatch_block_t)call;
- (void)tq_setCurrent:(NSURLRequest *)request;
- (void)tq_setResponse:(NSURLResponse *)response;
/* The delegate of the task or else of the session that has the method, retained and autoreleased, or nil. */
- (id)tq_delegateFor:(SEL)selector;
@end

/* One run of a protocol for a task. Its methods as a client may be called by any thread. */
@interface TqLoad : NSObject <NSURLProtocolClient> {
@package
    NSURLSessionTask *_task;
    NSURLRequest *_request;
    NSURLProtocol *_protocol;
    BOOL _ours, _served, _stopped, _closed; /* served: from the cache. closed: something is awaited, and events wait in _later */
    NSMutableArray *_later;
    NSCachedURLResponse *_cached;
    NSMutableData *_kept; /* for the cache, or nil */
    NSURLCacheStoragePolicy _storage;
    bool _slowed;
}
/* W */
+ (void)startTask:(NSURLSessionTask *)task request:(NSURLRequest *)request;
- (void)stop;
- (void)pause:(bool)paused;
/* From the protocol of ours: so much of the body has gone out. */
- (void)sent:(int64_t)total;
/* A new stream for the body. The reply comes on W. */
- (void)needStream:(void (^)(NSInputStream *stream))reply;
- (void)delivered; /* the delegate has taken its data */
/* An event, after those that wait. */
- (void)tq_event:(dispatch_block_t)event;
- (void)tq_gotResponse:(NSURLResponse *)response policy:(NSURLCacheStoragePolicy)policy;
- (void)tq_gotData:(NSData *)data;
- (void)tq_finished;
@end

/* What our own protocols can do beside. */
@interface NSURLProtocol (Tq)
- (void)tq_proceed;           /* the answer is wanted */
- (void)tq_pause:(bool)paused;
+ (NSArray *)tq_registered;
@end
@interface TqHTTPProtocol : NSURLProtocol
@end
@interface TqDataProtocol : NSURLProtocol
@end
@interface TqFileProtocol : NSURLProtocol
@end

/* Which classes load for a session, the first of which that takes the task is used. */
NSArray *TqBuiltInProtocols(void);

/* The fields that go out: the request's, the configuration's, and ours. */
NSMutableDictionary *TqFieldsOf(NSURLRequest *request, NSURLSession *session);
/* Fills in what a session sets for each transfer. The strings live as long as the autorelease pool. */
void TqFillTransfer(TqTransferRequest *transfer, NSURLRequest *request, NSDictionary *fields, NSURLSession *session, const char ***lines);
NSDictionary *TqFieldsOfHead(const char *lines, size_t length);

/* W. How a server is to be trusted: asks the delegate, if one wants to be asked. The answer comes on W: a code of NSURLErrorDomain or 0, the rule,
   and the digest of a key. */
void TqDecideTrust(NSURLSessionTask *task, NSURL *url, void (^decided)(int code, TqTrustRule rule, NSData *key));

/* The thread on whose run loop the protocols of a program run. */
void TqPerformOnLoader(dispatch_block_t block);

#endif
