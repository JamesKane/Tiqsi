/* SPDX-License-Identifier: BSD-2-Clause */
/* Answers that are kept, in memory (docs/lld/url-session.md §6). */
#include <pthread.h>
#include <stdlib.h>

#include "TqLoading.h"
#include "TqRuntime.h"

@implementation NSCachedURLResponse

- (instancetype)initWithResponse:(NSURLResponse *)response data:(NSData *)data {
    return [self initWithResponse:response data:data userInfo:nil storagePolicy:NSURLCacheStorageAllowed];
}
- (instancetype)initWithResponse:(NSURLResponse *)response data:(NSData *)data userInfo:(NSDictionary *)info storagePolicy:(NSURLCacheStoragePolicy)policy {
    if ((self = [super init])) {
        _tq_response = [response copy];
        _tq_data = [data copy];
        _tq_info = [info copy];
        _tq_policy = policy;
        _tq_time = CFAbsoluteTimeGetCurrent();
    }
    return self;
}
- (void)dealloc {
    [_tq_response release];
    [_tq_data release];
    [_tq_info release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (NSURLResponse *)response { return _tq_response; }
- (NSData *)data { return _tq_data; }
- (NSDictionary *)userInfo { return _tq_info; }
- (NSURLCacheStoragePolicy)storagePolicy { return _tq_policy; }

@end

/* What a kept answer costs beside its data. */
enum { Around = 512 };

typedef struct {
    pthread_mutex_t lock;
    NSUInteger memory, disk, used;
    NSMutableDictionary *entries; /* by URL: an array of the answer and the date */
    NSMutableArray *order;        /* the URLs, the one used last at the end */
} Cache;
#define OWN ((Cache *)_tq_cache)

static NSString *key_of(NSURLRequest *request) {
    return [[request HTTPMethod] isEqual:@"GET"] ? [[request URL] absoluteString] : nil;
}

@implementation NSURLCache

static NSURLCache *shared;
static pthread_mutex_t shared_lock = PTHREAD_MUTEX_INITIALIZER;
+ (NSURLCache *)sharedURLCache {
    pthread_mutex_lock(&shared_lock);
    if (!shared)
        shared = [[self alloc] initWithMemoryCapacity:512000 diskCapacity:20000000 diskPath:nil];
    NSURLCache *cache = [shared retain];
    pthread_mutex_unlock(&shared_lock);
    return [cache autorelease];
}
+ (void)setSharedURLCache:(NSURLCache *)cache {
    pthread_mutex_lock(&shared_lock);
    NSURLCache *old = shared;
    shared = [cache retain];
    pthread_mutex_unlock(&shared_lock);
    [old release];
}
- (instancetype)init { return [self initWithMemoryCapacity:0 diskCapacity:0 diskPath:nil]; }
- (instancetype)initWithMemoryCapacity:(NSUInteger)memory diskCapacity:(NSUInteger)disk diskPath:(NSString *)path {
    if ((self = [super init])) {
        _tq_cache = calloc(1, sizeof(Cache));
        pthread_mutex_init(&OWN->lock, NULL);
        OWN->memory = memory, OWN->disk = disk;
        OWN->entries = [[NSMutableDictionary alloc] init];
        OWN->order = [[NSMutableArray alloc] init];
    }
    return self;
}
- (instancetype)initWithMemoryCapacity:(NSUInteger)memory diskCapacity:(NSUInteger)disk directoryURL:(NSURL *)directory {
    return [self initWithMemoryCapacity:memory diskCapacity:disk diskPath:[directory path]];
}
- (void)dealloc {
    pthread_mutex_destroy(&OWN->lock);
    [OWN->entries release];
    [OWN->order release];
    free(OWN);
    [super dealloc];
}

static NSUInteger cost(NSArray *entry) { return [[[entry objectAtIndex:0] data] length] + Around; }
/* With the lock. */
static void drop(Cache *own, NSString *key) {
    NSArray *entry = [own->entries objectForKey:key];
    if (!entry)
        return;
    own->used -= cost(entry);
    [own->entries removeObjectForKey:key];
    [own->order removeObject:key];
}
static void shrink(Cache *own) {
    while (own->used > own->memory && [own->order count])
        drop(own, [[[own->order objectAtIndex:0] retain] autorelease]);
}

- (NSCachedURLResponse *)cachedResponseForRequest:(NSURLRequest *)request {
    NSString *key = key_of(request);
    if (!key)
        return nil;
    pthread_mutex_lock(&OWN->lock);
    NSCachedURLResponse *found = [[[OWN->entries objectForKey:key] objectAtIndex:0] retain];
    if (found) {
        [OWN->order removeObject:key];
        [OWN->order addObject:key];
    }
    pthread_mutex_unlock(&OWN->lock);
    return [found autorelease];
}
- (void)storeCachedResponse:(NSCachedURLResponse *)response forRequest:(NSURLRequest *)request {
    NSString *key = key_of(request);
    if (!key || !response || [response storagePolicy] == NSURLCacheStorageNotAllowed)
        return;
    NSArray *entry = @[response, [NSDate date]];
    pthread_mutex_lock(&OWN->lock);
    drop(OWN, key);
    if (cost(entry) <= OWN->memory / 20) {
        [OWN->entries setObject:entry forKey:key];
        [OWN->order addObject:key];
        OWN->used += cost(entry);
        shrink(OWN);
    }
    pthread_mutex_unlock(&OWN->lock);
}
- (void)removeCachedResponseForRequest:(NSURLRequest *)request {
    NSString *key = key_of(request);
    pthread_mutex_lock(&OWN->lock);
    if (key)
        drop(OWN, key);
    pthread_mutex_unlock(&OWN->lock);
}
- (void)removeAllCachedResponses {
    pthread_mutex_lock(&OWN->lock);
    [OWN->entries removeAllObjects];
    [OWN->order removeAllObjects];
    OWN->used = 0;
    pthread_mutex_unlock(&OWN->lock);
}
- (void)removeCachedResponsesSinceDate:(NSDate *)date {
    pthread_mutex_lock(&OWN->lock);
    for (NSString *key in [OWN->entries allKeys])
        if ([[[OWN->entries objectForKey:key] objectAtIndex:1] compare:date] != NSOrderedAscending)
            drop(OWN, key);
    pthread_mutex_unlock(&OWN->lock);
}

#define READ(FIELD)                                                                                              \
    pthread_mutex_lock(&OWN->lock);                                                                              \
    NSUInteger value = OWN->FIELD;                                                                               \
    pthread_mutex_unlock(&OWN->lock);                                                                            \
    return value;
- (NSUInteger)memoryCapacity { READ(memory) }
- (NSUInteger)diskCapacity { READ(disk) }
- (NSUInteger)currentMemoryUsage { READ(used) }
- (NSUInteger)currentDiskUsage { return 0; }
- (void)setMemoryCapacity:(NSUInteger)capacity {
    pthread_mutex_lock(&OWN->lock);
    OWN->memory = capacity;
    shrink(OWN);
    pthread_mutex_unlock(&OWN->lock);
}
- (void)setDiskCapacity:(NSUInteger)capacity {
    pthread_mutex_lock(&OWN->lock);
    OWN->disk = capacity;
    pthread_mutex_unlock(&OWN->lock);
}

@end

@implementation NSURLCache (NSURLSessionTaskAdditions)
- (void)storeCachedResponse:(NSCachedURLResponse *)response forDataTask:(NSURLSessionDataTask *)task { [self storeCachedResponse:response forRequest:[task currentRequest]]; }
- (void)getCachedResponseForDataTask:(NSURLSessionDataTask *)task completionHandler:(void (^)(NSCachedURLResponse *))handler {
    handler([self cachedResponseForRequest:[task currentRequest]]);
}
- (void)removeCachedResponseForDataTask:(NSURLSessionDataTask *)task { [self removeCachedResponseForRequest:[task currentRequest]]; }
@end
