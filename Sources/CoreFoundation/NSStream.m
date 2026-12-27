/* SPDX-License-Identifier: BSD-2-Clause */
/* NSStream and its two subclasses (docs/lld/streams.md §5). */
#import <Foundation/NSData.h>
#import <Foundation/NSError.h>
#import <Foundation/NSRunLoop.h>
#import <Foundation/NSStream.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSString.h>

#include "TqRuntime.h"
#include "TqStream.h"

NSStreamPropertyKey const NSStreamDataWrittenToMemoryStreamKey = @"kCFStreamPropertyDataWritten";
NSStreamPropertyKey const NSStreamFileCurrentOffsetKey = @"kCFStreamPropertyFileCurrentOffset";

@interface TqInputStream : NSInputStream
@end
@interface TqOutputStream : NSOutputStream
@end

#define ABSTRACT                                                                                    \
    TqRaise(TqInvalidArgument, "*** -%s only defined for abstract class.  Define -[%s %s]!", sel_getName(_cmd), \
            object_getClassName(self), sel_getName(_cmd))

@implementation NSStream
- (void)open { ABSTRACT; }
- (void)close { ABSTRACT; }
- (id<NSStreamDelegate>)delegate { ABSTRACT; }
- (void)setDelegate:(id<NSStreamDelegate>)delegate {
    (void)delegate;
    ABSTRACT;
}
- (id)propertyForKey:(NSStreamPropertyKey)key {
    (void)key;
    ABSTRACT;
}
- (BOOL)setProperty:(id)property forKey:(NSStreamPropertyKey)key {
    (void)property, (void)key;
    ABSTRACT;
}
- (void)scheduleInRunLoop:(NSRunLoop *)loop forMode:(NSString *)mode {
    (void)loop, (void)mode;
    ABSTRACT;
}
- (void)removeFromRunLoop:(NSRunLoop *)loop forMode:(NSString *)mode {
    (void)loop, (void)mode;
    ABSTRACT;
}
- (NSStreamStatus)streamStatus { ABSTRACT; }
- (NSError *)streamError { ABSTRACT; }
@end

@implementation NSStream (NSStreamBoundPairCreationExtensions)
+ (void)getBoundStreamsWithBufferSize:(NSUInteger)size inputStream:(NSInputStream **)input outputStream:(NSOutputStream **)output {
    CFReadStreamRef reader;
    CFWriteStreamRef writer;
    CFStreamCreateBoundPair(NULL, &reader, &writer, (CFIndex)size);
    [(id)reader autorelease];
    [(id)writer autorelease];
    if (input)
        *input = (NSInputStream *)reader;
    if (output)
        *output = (NSOutputStream *)writer;
}
@end

/* What an init method of the class itself answers: a stream of ours in its place. */
static id instead(id self, CFTypeRef made) {
    [self release];
    return (id)made;
}

@implementation NSInputStream
- (CFTypeID)tq_typeID { return TqTypeReadStream; }
+ (instancetype)inputStreamWithData:(NSData *)data { return [[[self alloc] initWithData:data] autorelease]; }
- (instancetype)initWithData:(NSData *)data {
    if ([self class] != [NSInputStream class])
        return [super init];
    CFDataRef copy = CFDataCreateCopy(NULL, (CFDataRef)data);
    if (!copy)
        return instead(self, NULL);
    CFReadStreamRef made = TqReadStreamCreateWithData(copy);
    CFRelease(copy);
    return instead(self, made);
}
- (instancetype)initWithURL:(NSURL *)url {
    if ([self class] != [NSInputStream class])
        return [super init];
    return instead(self, CFReadStreamCreateWithFile(NULL, (CFURLRef)url));
}
- (instancetype)initWithFileAtPath:(NSString *)path { return [self initWithURL:path ? [NSURL fileURLWithPath:path isDirectory:NO] : nil]; }
+ (instancetype)inputStreamWithURL:(NSURL *)url { return [[[self alloc] initWithURL:url] autorelease]; }
+ (instancetype)inputStreamWithFileAtPath:(NSString *)path { return [[[self alloc] initWithFileAtPath:path] autorelease]; }
- (NSInteger)read:(uint8_t *)buffer maxLength:(NSUInteger)length {
    (void)buffer, (void)length;
    ABSTRACT;
}
- (BOOL)getBuffer:(uint8_t **)buffer length:(NSUInteger *)length {
    (void)buffer, (void)length;
    return NO;
}
- (BOOL)hasBytesAvailable { ABSTRACT; }
@end

@implementation NSOutputStream
- (CFTypeID)tq_typeID { return TqTypeWriteStream; }
+ (instancetype)outputStreamToMemory { return [[[self alloc] initToMemory] autorelease]; }
+ (instancetype)outputStreamToBuffer:(uint8_t *)buffer capacity:(NSUInteger)capacity {
    return [[[self alloc] initToBuffer:buffer capacity:capacity] autorelease];
}
- (instancetype)initToMemory {
    if ([self class] != [NSOutputStream class])
        return [super init];
    return instead(self, CFWriteStreamCreateWithAllocatedBuffers(NULL, NULL));
}
- (instancetype)initToBuffer:(uint8_t *)buffer capacity:(NSUInteger)capacity {
    if ([self class] != [NSOutputStream class])
        return [super init];
    return instead(self, CFWriteStreamCreateWithBuffer(NULL, buffer, (CFIndex)capacity));
}
- (instancetype)initWithURL:(NSURL *)url append:(BOOL)append {
    if ([self class] != [NSOutputStream class])
        return [super init];
    CFWriteStreamRef made = CFWriteStreamCreateWithFile(NULL, (CFURLRef)url);
    if (made && append)
        CFWriteStreamSetProperty(made, kCFStreamPropertyAppendToFile, kCFBooleanTrue);
    return instead(self, made);
}
- (instancetype)initToFileAtPath:(NSString *)path append:(BOOL)append {
    return [self initWithURL:path ? [NSURL fileURLWithPath:path isDirectory:NO] : nil append:append];
}
+ (instancetype)outputStreamWithURL:(NSURL *)url append:(BOOL)append { return [[[self alloc] initWithURL:url append:append] autorelease]; }
+ (instancetype)outputStreamToFileAtPath:(NSString *)path append:(BOOL)append {
    return [[[self alloc] initToFileAtPath:path append:append] autorelease];
}
- (NSInteger)write:(const uint8_t *)buffer maxLength:(NSUInteger)length {
    (void)buffer, (void)length;
    ABSTRACT;
}
- (BOOL)hasSpaceAvailable { ABSTRACT; }
@end

#define STREAM ((TqStream *)(void *)self)
#define OF_BOTH(PREFIX, REF)                                                                        \
    - (void)dealloc {                                                                               \
        TqStreamEnd(STREAM);                                                                        \
        TqDestroy(self);                                                                            \
        return;                                                                                     \
        [super dealloc]; /* not reached: TqDestroy has ended the object */                          \
    }                                                                                               \
    - (void)open { PREFIX##Open((REF)self); }                                                       \
    - (void)close { PREFIX##Close((REF)self); }                                                     \
    - (id<NSStreamDelegate>)delegate { return STREAM->delegate; }                                   \
    - (void)setDelegate:(id<NSStreamDelegate>)delegate { TqStreamSetDelegate(STREAM, delegate); }    \
    - (id)propertyForKey:(NSStreamPropertyKey)key {                                                 \
        return [(id)PREFIX##CopyProperty((REF)self, (CFStringRef)key) autorelease];                 \
    }                                                                                               \
    - (BOOL)setProperty:(id)property forKey:(NSStreamPropertyKey)key {                              \
        return PREFIX##SetProperty((REF)self, (CFStringRef)key, (CFTypeRef)property);               \
    }                                                                                               \
    - (void)scheduleInRunLoop:(NSRunLoop *)loop forMode:(NSString *)mode {                          \
        PREFIX##ScheduleWithRunLoop((REF)self, [loop getCFRunLoop], (CFStringRef)mode);             \
    }                                                                                               \
    - (void)removeFromRunLoop:(NSRunLoop *)loop forMode:(NSString *)mode {                          \
        PREFIX##UnscheduleFromRunLoop((REF)self, [loop getCFRunLoop], (CFStringRef)mode);           \
    }                                                                                               \
    - (NSStreamStatus)streamStatus { return (NSStreamStatus)PREFIX##GetStatus((REF)self); }         \
    - (NSError *)streamError { return [(NSError *)PREFIX##CopyError((REF)self) autorelease]; }

@implementation TqInputStream
OF_BOTH(CFReadStream, CFReadStreamRef)
- (NSInteger)read:(uint8_t *)buffer maxLength:(NSUInteger)length { return CFReadStreamRead((CFReadStreamRef)self, buffer, (CFIndex)length); }
- (BOOL)hasBytesAvailable { return CFReadStreamHasBytesAvailable((CFReadStreamRef)self); }
@end

@implementation TqOutputStream
OF_BOTH(CFWriteStream, CFWriteStreamRef)
- (NSInteger)write:(const uint8_t *)buffer maxLength:(NSUInteger)length {
    return CFWriteStreamWrite((CFWriteStreamRef)self, buffer, (CFIndex)length);
}
- (BOOL)hasSpaceAvailable { return CFWriteStreamCanAcceptBytes((CFWriteStreamRef)self); }
@end
