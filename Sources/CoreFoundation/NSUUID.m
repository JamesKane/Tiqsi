/* SPDX-License-Identifier: BSD-2-Clause */
/* NSUUID and CFUUID, which are not bridged to each other. */
#include <CoreFoundation/CFUUID.h>
#import <Foundation/NSString.h>
#import <Foundation/NSUUID.h>

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#ifdef __linux__
#include <sys/random.h>
#endif

#include "TqRuntime.h"
#include "TqText.h"
#include "TqUncounted.h"

typedef struct TqUUIDLayout {
    TqInstance base;
    uint8_t bytes[16];
    struct TqUUIDLayout *next; /* of CFUUID, in the table below */
} TqUUIDLayout;

TQ_DECLARE_CLASS(TqUUID);
TQ_DECLARE_CLASS(TqUUIDPlaceholder);
static const TqInstance placeholder = {TQ_CLASS_ADDRESS(TqUUIDPlaceholder), TqTypeObject};

/* Version 4 of RFC 9562: random, but for six bits. */
static void make_random(uint8_t bytes[16]) {
#ifdef __linux__
    if (getrandom(bytes, 16, 0) != 16)
        TqFail("getrandom() gives no bytes");
#else
    arc4random_buf(bytes, 16);
#endif
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    bytes[8] = (bytes[8] & 0x3F) | 0x80;
}

/* XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX, from index on. */
static bool read_text(TqReader *reader, CFIndex index, uint8_t bytes[16]) {
    if (reader->length - index < 36)
        return false;
    for (int i = 0, digits = 0; i < 36; i++) {
        UniChar c = TqRead(reader, index + i);
        if (i == 8 || i == 13 || i == 18 || i == 23) {
            if (c != '-')
                return false;
            continue;
        }
        int value = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
        if (value < 0)
            return false;
        bytes[digits / 2] = (uint8_t)(digits % 2 ? bytes[digits / 2] | value : value << 4);
        digits++;
    }
    return true;
}

static CFStringRef create_text(CFAllocatorRef allocator, const uint8_t b[16]) {
    char text[37];
    snprintf(text, sizeof text, "%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X", b[0], b[1], b[2], b[3],
             b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]);
    return CFStringCreateWithCString(allocator, text, kCFStringEncodingASCII);
}

/* ---- NSUUID */

static id create(const uint8_t *bytes) {
    TqUUIDLayout *uuid = TqCreate(NULL, TQ_CLASS_ADDRESS(TqUUID), TqTypeObject, sizeof *uuid);
    if (!uuid)
        return nil;
    if (bytes)
        memcpy(uuid->bytes, bytes, 16);
    else
        make_random(uuid->bytes);
    return (id)uuid;
}

@implementation NSUUID

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSUUID class] ? (id)&placeholder : [super allocWithZone:zone];
}
+ (instancetype)UUID { return [[[self alloc] init] autorelease]; }

- (instancetype)init { return [super init]; }
- (instancetype)initWithUUIDString:(NSString *)string {
    (void)string;
    return [self init];
}
- (instancetype)initWithUUIDBytes:(const uuid_t)bytes {
    (void)bytes;
    return [self init];
}
- (void)getUUIDBytes:(uuid_t)bytes {
    (void)bytes;
    TqRaise(TqInvalidArgument, "*** -getUUIDBytes: only defined for abstract class.  Define -[%s getUUIDBytes:]!",
            object_getClassName(self));
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (NSString *)UUIDString {
    uint8_t bytes[16];
    [self getUUIDBytes:bytes];
    return [(NSString *)create_text(NULL, bytes) autorelease];
}
- (NSString *)description { return [self UUIDString]; }
- (NSString *)debugDescription {
    return [NSString stringWithFormat:@"<%s %p> %@", object_getClassName(self), (void *)self, [self UUIDString]];
}
- (NSComparisonResult)compare:(NSUUID *)other {
    if (!other)
        TqRaise(TqInvalidArgument, "*** -[%s compare:]: nil argument", object_getClassName(self));
    uint8_t a[16], b[16];
    [self getUUIDBytes:a];
    [other getUUIDBytes:b];
    int result = memcmp(a, b, 16);
    return (NSComparisonResult)((result > 0) - (result < 0));
}
- (BOOL)isEqual:(id)object {
    return self == object || ([object isKindOfClass:[NSUUID class]] && [self compare:object] == NSOrderedSame);
}
- (NSUInteger)hash {
    uint8_t bytes[16];
    uint64_t halves[2];
    [self getUUIDBytes:bytes];
    memcpy(halves, bytes, 16);
    return halves[0] ^ halves[1];
}

@end

@interface TqUUIDPlaceholder : NSUUID
@end
@implementation TqUUIDPlaceholder
- (instancetype)init { return create(NULL); }
- (instancetype)initWithUUIDBytes:(const uuid_t)bytes { return create(bytes); }
- (instancetype)initWithUUIDString:(NSString *)string {
    if (!string)
        return nil;
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)string);
    uint8_t bytes[16];
    return reader.length == 36 && read_text(&reader, 0, bytes) ? create(bytes) : nil;
}
TQ_NEVER_COUNTED
@end

@interface TqUUID : NSUUID
@end
@implementation TqUUID
- (void)getUUIDBytes:(uuid_t)bytes { memcpy(bytes, ((TqUUIDLayout *)(void *)self)->bytes, 16); }
- (void)dealloc {
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

/* ---- CFUUID. There is one object for each value, and it stays: so equal ones are the same pointer. */

@interface TqCFUUID : NSObject
@end
@implementation TqCFUUID
- (CFTypeID)tq_typeID { return TqTypeUUID; }
- (NSString *)description {
    CFStringRef text = create_text(NULL, ((TqUUIDLayout *)(void *)self)->bytes);
    NSString *made = [NSString stringWithFormat:@"<CFUUID %p> %@", (void *)self, text];
    CFRelease(text);
    return made;
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return self;
}
- (NSUInteger)hash {
    uint64_t halves[2];
    memcpy(halves, ((TqUUIDLayout *)(void *)self)->bytes, 16);
    return halves[0] ^ halves[1];
}
TQ_NEVER_COUNTED
@end

static CFUUIDRef unique(const uint8_t bytes[16]) {
    static TqUUIDLayout *table[256];
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    TqUUIDLayout **slot = &table[bytes[0] ^ bytes[15]];
    Class class = [TqCFUUID class];
    pthread_mutex_lock(&lock);
    TqUUIDLayout *uuid = *slot;
    while (uuid && memcmp(uuid->bytes, bytes, 16))
        uuid = uuid->next;
    if (!uuid && (uuid = TqCreate(NULL, class, TqTypeUUID, sizeof *uuid))) {
        memcpy(uuid->bytes, bytes, 16);
        uuid->next = *slot;
        *slot = uuid;
    }
    pthread_mutex_unlock(&lock);
    return (CFUUIDRef)uuid;
}

CFTypeID CFUUIDGetTypeID(void) { return TqTypeUUID; }

CFUUIDRef CFUUIDCreate(CFAllocatorRef allocator) {
    (void)allocator;
    uint8_t bytes[16];
    make_random(bytes);
    return unique(bytes);
}

CFUUIDRef CFUUIDCreateFromUUIDBytes(CFAllocatorRef allocator, CFUUIDBytes bytes) {
    (void)allocator;
    return unique(&bytes.byte0);
}

CFUUIDRef CFUUIDCreateWithBytes(CFAllocatorRef allocator, uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4, uint8_t b5,
                                uint8_t b6, uint8_t b7, uint8_t b8, uint8_t b9, uint8_t b10, uint8_t b11, uint8_t b12,
                                uint8_t b13, uint8_t b14, uint8_t b15) {
    CFUUIDBytes bytes = {b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15};
    return CFUUIDCreateFromUUIDBytes(allocator, bytes);
}

CFUUIDRef CFUUIDGetConstantUUIDWithBytes(CFAllocatorRef allocator, uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4,
                                         uint8_t b5, uint8_t b6, uint8_t b7, uint8_t b8, uint8_t b9, uint8_t b10, uint8_t b11,
                                         uint8_t b12, uint8_t b13, uint8_t b14, uint8_t b15) {
    CFUUIDBytes bytes = {b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15};
    return CFUUIDCreateFromUUIDBytes(allocator, bytes);
}

/* A brace may come before it. What is no UUID gives the one of zeros. */
CFUUIDRef CFUUIDCreateFromString(CFAllocatorRef allocator, CFStringRef string) {
    (void)allocator;
    if (!string)
        return NULL;
    TqReader reader;
    TqReaderOpen(&reader, string);
    uint8_t bytes[16];
    if (!read_text(&reader, reader.length > 0 && TqRead(&reader, 0) == '{', bytes))
        memset(bytes, 0, 16);
    return unique(bytes);
}

CFStringRef CFUUIDCreateString(CFAllocatorRef allocator, CFUUIDRef uuid) {
    return create_text(allocator, ((const TqUUIDLayout *)(const void *)uuid)->bytes);
}

CFUUIDBytes CFUUIDGetUUIDBytes(CFUUIDRef uuid) {
    CFUUIDBytes bytes;
    memcpy(&bytes, ((const TqUUIDLayout *)(const void *)uuid)->bytes, 16);
    return bytes;
}
