/* SPDX-License-Identifier: BSD-2-Clause */
/* NSData, NSMutableData and CFData. The methods of the abstract classes stand on length and bytes. */
#import <Foundation/NSData.h>
#import <Foundation/NSString.h>

#include <stdlib.h>

#include "TqRuntime.h"
#include "TqText.h"
#include "TqUncounted.h"

/* The bytes follow, at an address that any type may have, and a zero after them. */
typedef struct {
    TqInstance base;
    NSUInteger length;
    uint64_t unused;
    uint8_t bytes[];
} TqDataLayout;

typedef struct {
    TqInstance base;
    NSUInteger length;
    void *bytes;
    TqDeallocator deallocator;
} TqOuterDataLayout;

typedef struct {
    TqInstance base;
    NSUInteger length;
    uint8_t *bytes;
    NSUInteger capacity;
} TqMutableDataLayout;

TQ_DECLARE_CLASS(TqData);
TQ_DECLARE_CLASS(TqOuterData);
TQ_DECLARE_CLASS(TqMutableData);
TQ_DECLARE_CLASS(TqDataPlaceholder);
TQ_DECLARE_CLASS(TqMutableDataPlaceholder);
static const TqInstance data_placeholder = {TQ_CLASS_ADDRESS(TqDataPlaceholder), TqTypeData};
static const TqInstance mutable_placeholder = {TQ_CLASS_ADDRESS(TqMutableDataPlaceholder), TqTypeData};

CFTypeRef TqBytesCreate(CFAllocatorRef allocator, const void *bytes, CFIndex length) {
    TqDataLayout *data = TqCreate(allocator, TQ_CLASS_ADDRESS(TqData), TqTypeData, sizeof *data + (size_t)length + 1);
    if (!data)
        return NULL;
    data->length = (NSUInteger)length;
    if (length)
        memcpy(data->bytes, bytes, (size_t)length);
    return data;
}

static CFDataRef create_outer(CFAllocatorRef allocator, void *bytes, NSUInteger length, TqDeallocator deallocator) {
    TqOuterDataLayout *data = TqCreate(allocator, TQ_CLASS_ADDRESS(TqOuterData), TqTypeData, sizeof *data);
    if (!data)
        return NULL;
    data->length = length;
    data->bytes = bytes;
    data->deallocator = deallocator;
    TqDeallocatorKeep(&data->deallocator);
    return (CFDataRef)data;
}

void *TqAutoreleasedBytes(void *bytes) {
    [(NSData *)create_outer(NULL, bytes, 0, (TqDeallocator){.allocator = kCFAllocatorMalloc}) autorelease];
    return bytes;
}

static void set_length(TqMutableDataLayout *data, NSUInteger length) {
    if (length > data->capacity) {
        NSUInteger capacity = data->capacity + data->capacity / 2;
        if (capacity < length)
            capacity = length;
        if (capacity < 16)
            capacity = 16;
        uint8_t *moved = length < LONG_MAX ? realloc(data->bytes, capacity) : NULL;
        if (!moved)
            TqFail("no memory for data of %lu bytes", length);
        data->bytes = moved;
        data->capacity = capacity;
    }
    if (length > data->length)
        memset(data->bytes + data->length, 0, length - data->length);
    data->length = length;
}

static CFMutableDataRef create_mutable(CFAllocatorRef allocator, const void *bytes, NSUInteger length) {
    TqMutableDataLayout *data = TqCreate(allocator, TQ_CLASS_ADDRESS(TqMutableData), TqTypeData, sizeof *data);
    if (data && length) {
        set_length(data, length);
        if (bytes)
            memcpy(data->bytes, bytes, length);
    }
    return (CFMutableDataRef)data;
}

static bool is_mutable_placeholder(id object) {
    return object_getClass(object) == (Class)TQ_CLASS_ADDRESS(TqMutableDataPlaceholder);
}

static id from_bytes(id self, SEL selector, const void *bytes, NSUInteger length) {
    if (length > LONG_MAX)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: absurd length: %lu, maximum size: %lu bytes", object_getClassName(self),
                sel_getName(selector), length, (unsigned long)LONG_MAX);
    if (is_mutable_placeholder(self))
        return (id)create_mutable(NULL, bytes, length);
    if (object_getClass(self) == (Class)TQ_CLASS_ADDRESS(TqDataPlaceholder))
        return (id)TqBytesCreate(NULL, bytes, (CFIndex)length);
    TqRaise(TqInvalidArgument, "*** initialization method -%s cannot be sent to an abstract object of class %s: "
            "Create a concrete instance!", sel_getName(selector), object_getClassName(self));
}

static void check_range(NSData *self, SEL selector, NSRange range) {
    NSUInteger length = [self length];
    if (range.location > length || range.length > length - range.location)
        TqRaise(TqRangeException, "*** -[%s %s]: range {%lu, %lu} exceeds data length %lu", object_getClassName(self),
                sel_getName(selector), range.location, range.length, length);
}

@implementation NSData

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSData class] ? (id)&data_placeholder : [super allocWithZone:zone];
}

/* The two primitive methods are a subclass's to give. */
- (NSUInteger)length {
    TqRaise(TqInvalidArgument, "*** -length only defined for abstract class.  Define -[%s length]!", object_getClassName(self));
}
- (const void *)bytes {
    TqRaise(TqInvalidArgument, "*** -bytes only defined for abstract class.  Define -[%s bytes]!", object_getClassName(self));
}

- (CFTypeID)tq_typeID { return TqTypeData; }

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    (void)zone;
    return (id)create_mutable(NULL, [self bytes], [self length]);
}

- (instancetype)initWithBytes:(const void *)bytes length:(NSUInteger)length { return from_bytes(self, _cmd, bytes, length); }
- (instancetype)initWithData:(NSData *)data { return [self initWithBytes:[data bytes] length:[data length]]; }

- (id)tq_initWithBytes:(void *)bytes length:(NSUInteger)length deallocator:(TqDeallocator)deallocator {
    if (object_getClass(self) == (Class)TQ_CLASS_ADDRESS(TqDataPlaceholder))
        return (id)create_outer(NULL, bytes, length, deallocator);
    self = [self initWithBytes:bytes length:length];
    TqDeallocatorKeep(&deallocator);
    TqDeallocatorRun(&deallocator, bytes, length);
    return self;
}
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length freeWhenDone:(BOOL)free {
    return [self tq_initWithBytes:bytes length:length
                      deallocator:(TqDeallocator){.allocator = free ? kCFAllocatorMalloc : kCFAllocatorNull}];
}
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length {
    return [self initWithBytesNoCopy:bytes length:length freeWhenDone:YES];
}
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length
                        deallocator:(void (^)(void *, NSUInteger))deallocator {
    return [self tq_initWithBytes:bytes length:length
                      deallocator:(TqDeallocator){.allocator = kCFAllocatorNull, .block = deallocator}];
}

+ (instancetype)data { return [[[self alloc] init] autorelease]; }
+ (instancetype)dataWithBytes:(const void *)bytes length:(NSUInteger)length {
    return [[[self alloc] initWithBytes:bytes length:length] autorelease];
}
+ (instancetype)dataWithBytesNoCopy:(void *)bytes length:(NSUInteger)length {
    return [[[self alloc] initWithBytesNoCopy:bytes length:length] autorelease];
}
+ (instancetype)dataWithBytesNoCopy:(void *)bytes length:(NSUInteger)length freeWhenDone:(BOOL)free {
    return [[[self alloc] initWithBytesNoCopy:bytes length:length freeWhenDone:free] autorelease];
}
+ (instancetype)dataWithData:(NSData *)data { return [[[self alloc] initWithData:data] autorelease]; }

- (void)getBytes:(void *)buffer range:(NSRange)range {
    if (range.length == 0) /* wherever it is, as on a Mac */
        return;
    check_range(self, _cmd, range);
    memcpy(buffer, (const char *)[self bytes] + range.location, range.length);
}
- (void)getBytes:(void *)buffer length:(NSUInteger)length {
    NSUInteger all = [self length];
    [self getBytes:buffer range:NSMakeRange(0, length < all ? length : all)];
}

- (NSData *)subdataWithRange:(NSRange)range {
    check_range(self, _cmd, range);
    return [NSData dataWithBytes:range.length ? (const char *)[self bytes] + range.location : NULL length:range.length];
}

- (BOOL)isEqualToData:(NSData *)other {
    NSUInteger length = [self length];
    return self == other || (other && [other length] == length && (!length || !memcmp([self bytes], [other bytes], length)));
}
- (BOOL)isEqual:(id)object {
    return self == object || ([object isKindOfClass:[NSData class]] && [self isEqualToData:object]);
}

/* Of the length and the first bytes. */
- (NSUInteger)hash {
    NSUInteger length = [self length], count = length < 80 ? length : 80, hash = 0xCBF29CE484222325u ^ length;
    const uint8_t *bytes = [self bytes];
    for (NSUInteger i = 0; i < count; i++)
        hash = (hash ^ bytes[i]) * 0x100000001B3u;
    return hash;
}

- (NSRange)rangeOfData:(NSData *)wanted options:(NSDataSearchOptions)options range:(NSRange)range {
    if (!wanted)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: nil data argument", object_getClassName(self), sel_getName(_cmd));
    check_range(self, _cmd, range);
    NSUInteger length = [wanted length];
    if (length == 0 || length > range.length)
        return NSMakeRange(NSNotFound, 0);
    const uint8_t *bytes = [self bytes], *part = [wanted bytes];
    NSUInteger last = range.length - length;
    for (NSUInteger step = 0; step <= (options & NSDataSearchAnchored ? 0 : last); step++) {
        NSUInteger place = range.location + (options & NSDataSearchBackwards ? last - step : step);
        if (!memcmp(bytes + place, part, length))
            return NSMakeRange(place, length);
    }
    return NSMakeRange(NSNotFound, 0);
}

- (void)enumerateByteRangesUsingBlock:(void (^)(const void *, NSRange, BOOL *))block {
    BOOL stop = NO;
    if ([self length])
        block([self bytes], NSMakeRange(0, [self length]), &stop);
}

- (NSString *)description {
    NSUInteger length = [self length];
    const uint8_t *bytes = [self bytes];
    NSMutableString *text = [NSMutableString stringWithFormat:@"{length = %lu, bytes = 0x", length];
    if (length <= 24) {
        for (NSUInteger i = 0; i < length; i++)
            [text appendFormat:@"%02x", bytes[i]];
    } else {
        for (NSUInteger i = 0; i < 16; i++)
            [text appendFormat:i % 4 == 3 ? @"%02x " : @"%02x", bytes[i]];
        [text appendString:@"... "];
        for (NSUInteger i = 0; i < 8; i++)
            [text appendFormat:i % 4 == 3 ? @"%02x " : @"%02x", bytes[length - 8 + i]];
    }
    [text appendString:@"}"];
    return text;
}

- (NSString *)debugDescription {
    NSUInteger length = [self length];
    const uint8_t *bytes = [self bytes];
    NSMutableString *text = [NSMutableString stringWithString:@"<"];
    for (NSUInteger i = 0; i < length; i++)
        [text appendFormat:i % 4 == 3 && i + 1 < length ? @"%02x " : @"%02x", bytes[i]];
    [text appendString:@">"];
    return text;
}

/* ---- Base 64 */

static const char digits64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

- (NSData *)base64EncodedDataWithOptions:(NSDataBase64EncodingOptions)options {
    NSUInteger length = [self length], line = options & NSDataBase64Encoding64CharacterLineLength ? 64
        : options & NSDataBase64Encoding76CharacterLineLength ? 76 : 0;
    bool cr = options & NSDataBase64EncodingEndLineWithCarriageReturn, lf = options & NSDataBase64EncodingEndLineWithLineFeed;
    if (!cr && !lf)
        cr = lf = true;
    NSUInteger count = (length + 2) / 3 * 4, total = count + (line && count ? (count - 1) / line * (NSUInteger)(cr + lf) : 0);
    const uint8_t *bytes = [self bytes];
    char *result = malloc(total + 1), *at = result;
    if (!result)
        TqFail("no memory for %lu bytes", total);
    NSUInteger written = 0;
    for (NSUInteger i = 0; i < length; i += 3) {
        uint32_t three = (uint32_t)bytes[i] << 16 | (i + 1 < length ? bytes[i + 1] << 8 : 0) | (i + 2 < length ? bytes[i + 2] : 0);
        if (line && written && written % line == 0) {
            if (cr) *at++ = '\r';
            if (lf) *at++ = '\n';
        }
        *at++ = digits64[three >> 18];
        *at++ = digits64[three >> 12 & 63];
        *at++ = i + 1 < length ? digits64[three >> 6 & 63] : '=';
        *at++ = i + 2 < length ? digits64[three & 63] : '=';
        written += 4;
    }
    return [NSData dataWithBytesNoCopy:result length:total];
}

- (NSString *)base64EncodedStringWithOptions:(NSDataBase64EncodingOptions)options {
    NSData *data = [self base64EncodedDataWithOptions:options];
    return [[[NSString alloc] initWithData:data encoding:NSASCIIStringEncoding] autorelease];
}
- (NSString *)base64Encoding { return [self base64EncodedStringWithOptions:0]; }

/* Groups of four; a sign = counts for nothing but fills a group. */
- (instancetype)initWithBase64EncodedData:(NSData *)data options:(NSDataBase64DecodingOptions)options {
    const uint8_t *text = [data bytes];
    NSUInteger length = [data length], count = 0;
    uint8_t *result = malloc(length / 4 * 3 + 4);
    if (!result)
        TqFail("no memory for %lu bytes", length);
    uint32_t group = 0;
    int held = 0, padding = 0;
    bool good = true, ended = false;
    for (NSUInteger i = 0; i < length && good; i++) {
        const char *digit = text[i] ? strchr(digits64, text[i]) : NULL;
        if (!digit && text[i] != '=') {
            good = options & NSDataBase64DecodingIgnoreUnknownCharacters;
            continue;
        }
        if (text[i] == '=') {
            if (ended)
                continue;
            padding++;
        } else if (padding || ended) {
            good = false;
            break;
        }
        group = group << 6 | (digit ? (uint32_t)(digit - digits64) : 0);
        if (++held < 4)
            continue;
        int whole = padding > 1 ? 1 : 3 - padding;
        for (int j = 0; j < whole; j++)
            result[count++] = (uint8_t)(group >> (16 - 8 * j));
        ended = padding > 0;
        group = 0;
        held = padding = 0;
    }
    if (!good || held) {
        free(result);
        return nil;
    }
    return [self initWithBytesNoCopy:result length:count freeWhenDone:YES];
}

- (instancetype)initWithBase64EncodedString:(NSString *)string options:(NSDataBase64DecodingOptions)options {
    if (!string)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: nil string argument", object_getClassName(self), sel_getName(_cmd));
    return [self initWithBase64EncodedData:[string dataUsingEncoding:NSASCIIStringEncoding allowLossyConversion:YES] options:options];
}
- (id)initWithBase64Encoding:(NSString *)string {
    return string ? [self initWithBase64EncodedString:string options:NSDataBase64DecodingIgnoreUnknownCharacters] : nil;
}

@end

@implementation NSMutableData

@dynamic length;

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSMutableData class] ? (id)&mutable_placeholder : [super allocWithZone:zone];
}

- (void *)mutableBytes {
    TqRaise(TqInvalidArgument, "*** -mutableBytes only defined for abstract class.  Define -[%s mutableBytes]!",
            object_getClassName(self));
}
- (void)setLength:(NSUInteger)length {
    (void)length;
    TqRaise(TqInvalidArgument, "*** -setLength: only defined for abstract class.  Define -[%s setLength:]!",
            object_getClassName(self));
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return (id)TqBytesCreate(NULL, [self bytes], (CFIndex)[self length]);
}

- (instancetype)initWithCapacity:(NSUInteger)capacity {
    (void)capacity;
    return [self init];
}
- (instancetype)initWithLength:(NSUInteger)length {
    self = [self init];
    [self setLength:length];
    return self;
}
+ (instancetype)dataWithCapacity:(NSUInteger)capacity { return [[[self alloc] initWithCapacity:capacity] autorelease]; }
+ (instancetype)dataWithLength:(NSUInteger)length { return [[[self alloc] initWithLength:length] autorelease]; }

- (void)replaceBytesInRange:(NSRange)range withBytes:(const void *)bytes length:(NSUInteger)count {
    NSUInteger length = [self length];
    if (range.location > length)
        TqRaise(TqRangeException, "*** -[%s %s]: location %lu exceeds data length %lu", object_getClassName(self),
                sel_getName(_cmd), range.location, length);
    if (count > LONG_MAX - length)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: absurd length: %lu", object_getClassName(self), sel_getName(_cmd), count);
    if (range.length > length - range.location) /* what is after the end is replaced too */
        range.length = length - range.location;
    /* The bytes may be of this very object, which moves. */
    const uint8_t *own = [self bytes];
    void *copy = NULL;
    if (bytes && count && own && (const uint8_t *)bytes >= own && (const uint8_t *)bytes < own + length) {
        copy = malloc(count);
        if (!copy)
            TqFail("no memory for %lu bytes", count);
        bytes = memcpy(copy, bytes, count);
    }
    NSUInteger after = length - range.location - range.length, end = range.location + count;
    if (count > range.length)
        [self setLength:length + (count - range.length)];
    uint8_t *place = [self mutableBytes];
    if (after)
        memmove(place + end, place + range.location + range.length, after);
    if (count && bytes)
        memcpy(place + range.location, bytes, count);
    else if (count)
        memset(place + range.location, 0, count);
    if (count < range.length)
        [self setLength:end + after];
    free(copy);
}
- (void)replaceBytesInRange:(NSRange)range withBytes:(const void *)bytes {
    [self replaceBytesInRange:range withBytes:bytes length:range.length];
}
- (void)appendBytes:(const void *)bytes length:(NSUInteger)length {
    [self replaceBytesInRange:NSMakeRange([self length], 0) withBytes:bytes length:length];
}
- (void)appendData:(NSData *)other { [self appendBytes:[other bytes] length:[other length]]; }
- (void)increaseLengthBy:(NSUInteger)extra {
    NSUInteger length = [self length];
    if (extra > LONG_MAX - length)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: absurd extra length: %lu", object_getClassName(self), sel_getName(_cmd), extra);
    [self setLength:length + extra];
}
- (void)resetBytesInRange:(NSRange)range { [self replaceBytesInRange:range withBytes:NULL length:range.length]; }
- (void)setData:(NSData *)data {
    [self replaceBytesInRange:NSMakeRange(0, [self length]) withBytes:[data bytes] length:[data length]];
}

@end

@interface TqDataPlaceholder : NSData
@end
@implementation TqDataPlaceholder
- (instancetype)init { return (id)TqBytesCreate(NULL, NULL, 0); }
TQ_NEVER_COUNTED
@end

@interface TqMutableDataPlaceholder : NSMutableData
@end
@implementation TqMutableDataPlaceholder
- (instancetype)init { return (id)create_mutable(NULL, NULL, 0); }
TQ_NEVER_COUNTED
@end

#define LAYOUT(TYPE) ((TYPE *)(void *)self)

@interface TqData : NSData
@end
@implementation TqData
- (NSUInteger)length { return LAYOUT(TqDataLayout)->length; }
- (const void *)bytes { return LAYOUT(TqDataLayout)->length ? LAYOUT(TqDataLayout)->bytes : NULL; }
- (void)dealloc {
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

@interface TqOuterData : NSData
@end
@implementation TqOuterData
- (NSUInteger)length { return LAYOUT(TqOuterDataLayout)->length; }
- (const void *)bytes { return LAYOUT(TqOuterDataLayout)->bytes; }
- (void)dealloc {
    TqOuterDataLayout *data = LAYOUT(TqOuterDataLayout);
    TqDeallocatorRun(&data->deallocator, data->bytes, data->length);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

@interface TqMutableData : NSMutableData
@end
@implementation TqMutableData
- (NSUInteger)length { return LAYOUT(TqMutableDataLayout)->length; }
- (const void *)bytes { return LAYOUT(TqMutableDataLayout)->bytes; }
- (void *)mutableBytes { return LAYOUT(TqMutableDataLayout)->bytes; }
- (void)setLength:(NSUInteger)length {
    if (length > LONG_MAX)
        TqRaise(TqInvalidArgument, "*** -[%s setLength:]: absurd length: %lu", object_getClassName(self), length);
    set_length(LAYOUT(TqMutableDataLayout), length);
}
- (void)dealloc {
    free(LAYOUT(TqMutableDataLayout)->bytes);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

/* ---- CFData */

#define DATA(D) ((NSData *)(D))
#define CHANGED(D) ((NSMutableData *)(D))

CFTypeID CFDataGetTypeID(void) { return TqTypeData; }
CFDataRef CFDataCreate(CFAllocatorRef allocator, const uint8_t *bytes, CFIndex length) {
    return TqBytesCreate(allocator, bytes, length);
}
CFDataRef CFDataCreateWithBytesNoCopy(CFAllocatorRef allocator, const uint8_t *bytes, CFIndex length, CFAllocatorRef deallocator) {
    return create_outer(allocator, (void *)(uintptr_t)bytes, (NSUInteger)length, (TqDeallocator){.allocator = deallocator});
}
CFDataRef CFDataCreateCopy(CFAllocatorRef allocator, CFDataRef data) {
    return TqAllocatorIsStatic(allocator) ? (CFDataRef)[DATA(data) copy]
                                          : TqBytesCreate(allocator, [DATA(data) bytes], (CFIndex)[DATA(data) length]);
}
CFMutableDataRef CFDataCreateMutable(CFAllocatorRef allocator, CFIndex capacity) {
    (void)capacity;
    return create_mutable(allocator, NULL, 0);
}
CFMutableDataRef CFDataCreateMutableCopy(CFAllocatorRef allocator, CFIndex capacity, CFDataRef data) {
    (void)capacity;
    return create_mutable(allocator, [DATA(data) bytes], [DATA(data) length]);
}
CFIndex CFDataGetLength(CFDataRef data) { return (CFIndex)[DATA(data) length]; }
const uint8_t *CFDataGetBytePtr(CFDataRef data) { return [DATA(data) bytes]; }
uint8_t *CFDataGetMutableBytePtr(CFMutableDataRef data) { return [CHANGED(data) mutableBytes]; }
void CFDataGetBytes(CFDataRef data, CFRange range, uint8_t *buffer) {
    [DATA(data) getBytes:buffer range:NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length)];
}
void CFDataSetLength(CFMutableDataRef data, CFIndex length) { [CHANGED(data) setLength:(NSUInteger)length]; }
void CFDataIncreaseLength(CFMutableDataRef data, CFIndex extra) { [CHANGED(data) increaseLengthBy:(NSUInteger)extra]; }
void CFDataAppendBytes(CFMutableDataRef data, const uint8_t *bytes, CFIndex length) {
    [CHANGED(data) appendBytes:bytes length:(NSUInteger)length];
}
void CFDataReplaceBytes(CFMutableDataRef data, CFRange range, const uint8_t *bytes, CFIndex length) {
    [CHANGED(data) replaceBytesInRange:NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length) withBytes:bytes
                                length:(NSUInteger)length];
}
void CFDataDeleteBytes(CFMutableDataRef data, CFRange range) { CFDataReplaceBytes(data, range, NULL, 0); }
CFRange CFDataFind(CFDataRef data, CFDataRef wanted, CFRange range, CFDataSearchFlags flags) {
    NSRange found = [DATA(data) rangeOfData:DATA(wanted) options:flags
                                      range:NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length)];
    return found.length ? CFRangeMake((CFIndex)found.location, (CFIndex)found.length) : CFRangeMake(kCFNotFound, 0);
}
