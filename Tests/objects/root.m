/* SPDX-License-Identifier: BSD-2-Clause */
/* NSObject and the autorelease pool (docs/lld/nsobject.md §6). */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <objc/runtime.h>
#include <string.h>

static int ended;

@protocol TqtWalks
- (int)walk;
@end

@interface TqtAnimal : NSObject <TqtWalks>
@end

@implementation TqtAnimal
- (int)walk { return 4; }
- (id)same:(id)object { return object; }
- (id)second:(id)first of:(id)second { (void)first; return second; }
- (void)dealloc {
    ended++;
    [super dealloc];
}
@end

@interface TqtDog : TqtAnimal
@end
@implementation TqtDog
@end

typedef struct { long numbers[6]; } Large;

/* Declared, and implemented by nobody. */
@interface NSObject (TqtUnknown)
- (int)tqtUnknown;
- (Large)tqtUnknownLarge;
+ (void)tqtUnknownOfClass;
@end

static void reads(NSString *string, const char *text) {
    size_t length = strlen(text);
    REQUIRE([string length] >= length);
    for (size_t i = 0; i < length; i++)
        if ([string characterAtIndex:i] != (unichar)text[i]) {
            EXPECT_UINT([string characterAtIndex:i], text[i]);
            return;
        }
}

TEST(kinds, "-[NSObject isKindOfClass:]") {
    TqtDog *dog = [[TqtDog alloc] init];
    EXPECT([dog isKindOfClass:[TqtAnimal class]]);
    EXPECT(![dog isMemberOfClass:[TqtAnimal class]]);
    EXPECT([dog isMemberOfClass:[TqtDog class]]);
    EXPECT([TqtDog isSubclassOfClass:[NSObject class]]);
    EXPECT(![TqtAnimal isSubclassOfClass:[TqtDog class]]);
    EXPECT([(id)[TqtDog class] isKindOfClass:[NSObject class]]);
    EXPECT_PTR([dog superclass], [TqtAnimal class]);
    EXPECT_PTR([TqtDog superclass], [TqtAnimal class]);
    EXPECT(![dog isProxy]);
    EXPECT_UINT([TqtDog version], 0);
    [dog release];
}

TEST(protocols, "-[NSObject conformsToProtocol:]") {
    TqtDog *dog = [[TqtDog alloc] init];
    EXPECT([dog conformsToProtocol:@protocol(TqtWalks)]);
    EXPECT([TqtDog conformsToProtocol:@protocol(TqtWalks)]);
    EXPECT([dog conformsToProtocol:@protocol(NSObject)]);
    EXPECT(![dog conformsToProtocol:@protocol(NSCopying)]);
    EXPECT([NSNumber conformsToProtocol:@protocol(NSCopying)]);
    [dog release];
}

TEST(perform, "-[NSObject performSelector:withObject:]") {
    TqtDog *dog = [[TqtDog alloc] init];
    EXPECT_PTR([dog performSelector:@selector(self)], dog);
    EXPECT_PTR([dog performSelector:@selector(same:) withObject:@"x"], @"x");
    EXPECT_PTR([dog performSelector:@selector(second:of:) withObject:nil withObject:dog], dog);
    EXPECT_INT(((int (*)(id, SEL))(void *)[dog methodForSelector:@selector(walk)])(dog, @selector(walk)), 4);
    EXPECT_PTR([TqtDog instanceMethodForSelector:@selector(walk)], [dog methodForSelector:@selector(walk)]);
    EXPECT(CAUGHT([dog performSelector:(SEL)0]) != nil);
    [dog release];
}

TEST(responds, "-[NSObject respondsToSelector:]") {
    TqtDog *dog = [[TqtDog alloc] init];
    EXPECT([dog respondsToSelector:@selector(walk)]);
    EXPECT(![dog respondsToSelector:@selector(tqtUnknown)]);
    EXPECT([TqtDog instancesRespondToSelector:@selector(walk)]);
    EXPECT([(id)[TqtDog class] respondsToSelector:@selector(alloc)]);
    [dog release];
}

TEST(unknown_message, "-[NSObject doesNotRecognizeSelector:]") {
    TqtDog *dog = [[TqtDog alloc] init];
    NSException *thrown = CAUGHT([dog tqtUnknown]);
    REQUIRE([thrown isKindOfClass:[NSException class]]);
    reads([thrown name], "NSInvalidArgumentException");
    reads([thrown reason], "-[TqtDog tqtUnknown]: unrecognized selector sent to instance 0x");
    [dog release];
}

TEST(unknown_message_with_a_large_result, "-[NSObject doesNotRecognizeSelector:]") {
    TqtDog *dog = [[TqtDog alloc] init];
    NSException *thrown = CAUGHT((void)[dog tqtUnknownLarge]);
    REQUIRE([thrown isKindOfClass:[NSException class]]);
    reads([thrown reason], "-[TqtDog tqtUnknownLarge]: unrecognized selector sent to instance 0x");
    [dog release];
}

TEST(unknown_message_to_a_class, "+[NSObject doesNotRecognizeSelector:]") {
    NSException *thrown = CAUGHT([TqtDog tqtUnknownOfClass]);
    REQUIRE([thrown isKindOfClass:[NSException class]]);
    reads([thrown reason], "+[TqtDog tqtUnknownOfClass]: unrecognized selector sent to class 0x");
}

TEST(copy_without_the_method, "-[NSObject copy]") {
    TqtDog *dog = [[TqtDog alloc] init];
    NSException *thrown = CAUGHT([dog copy]);
    REQUIRE([thrown isKindOfClass:[NSException class]]);
    reads([thrown reason], "-[TqtDog copyWithZone:]: unrecognized selector");
    EXPECT_PTR([(id)[TqtDog class] copy], [TqtDog class]);
    [dog release];
}

static int zoned;

@interface TqtZoned : NSObject
@end
@implementation TqtZoned
+ (instancetype)allocWithZone:(NSZone *)zone {
    zoned++;
    return [super allocWithZone:zone];
}
@end

TEST(own_alloc_with_zone, "+[NSObject allocWithZone:]") {
    zoned = 0;
    [[[TqtZoned alloc] init] release];
    EXPECT_INT(zoned, 1);
    [[TqtZoned new] release];
    EXPECT_INT(zoned, 2);
}

extern id objc_initWeak(id *location, id object);
extern id objc_loadWeak(id *location);
extern void objc_destroyWeak(id *location);

@interface TqtRefuses : NSObject {
    NSUInteger count;
}
@end
@implementation TqtRefuses
- (instancetype)retain { count++; return self; }
- (oneway void)release { if (count-- == 0) [self dealloc]; }
- (instancetype)autorelease { return self; }
- (NSUInteger)retainCount { return count + 1; }
- (BOOL)retainWeakReference { return NO; }
@end

TEST(weak_reference_refused, "-[NSObject retainWeakReference]") {
    TqtRefuses *object = [[TqtRefuses alloc] init];
    id weak;
    objc_initWeak(&weak, object);
    EXPECT_PTR(objc_loadWeak(&weak), NULL);
    objc_destroyWeak(&weak);
}

TEST(pool, "-[NSAutoreleasePool drain]") {
    ended = 0;
    NSAutoreleasePool *outer = [[NSAutoreleasePool alloc] init];
    [[[TqtDog alloc] init] autorelease];
    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
    [NSAutoreleasePool addObject:[[TqtDog alloc] init]];
    CFAutorelease((CFTypeRef)[[TqtDog alloc] init]);
    [inner drain];
    EXPECT_INT(ended, 2);
    [outer release];
    EXPECT_INT(ended, 3);
}

TEST(pool_and_statement, "-[NSAutoreleasePool drain]") {
    ended = 0;
    NSAutoreleasePool *outer = [[NSAutoreleasePool alloc] init];
    [[[TqtDog alloc] init] autorelease];
    @autoreleasepool {
        NSAutoreleasePool *inner = [NSAutoreleasePool new];
        [[[TqtDog alloc] init] autorelease];
        [inner drain];
        EXPECT_INT(ended, 1);
        [[[TqtDog alloc] init] autorelease];
    }
    EXPECT_INT(ended, 2);
    [outer drain];
    EXPECT_INT(ended, 3);
}

TEST(pool_is_not_retained, "-[NSAutoreleasePool retain]") {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    EXPECT(CAUGHT([pool retain]) != nil);
    [pool drain];
}
