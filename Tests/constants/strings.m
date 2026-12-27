/* SPDX-License-Identifier: BSD-2-Clause */
/* Constant strings (docs/lld/constants.md §7). A length is of UTF-16 units. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <objc/runtime.h>

/* The ELF compiler packs up to eight ASCII characters into the pointer, so eight and nine differ there. */
#define EMPTY ""
#define ONE "x"
#define EIGHT "12345678"
#define NINE "123456789"
#define ABOVE_ASCII "h\u00e9"
#define ABOVE_THE_BMP "\U0001F600"
#define WITH_ZERO "a\0b"

#define EACH(USE)                                                                                   \
    USE(EMPTY, 0) USE(ONE, 1) USE(EIGHT, 8) USE(NINE, 9) USE(ABOVE_ASCII, 2) USE(ABOVE_THE_BMP, 2) USE(WITH_ZERO, 3)

TEST(length, "-[NSString length]") {
#define USE(text, count) EXPECT_UINT([@text length], count);
    EACH(USE)
#undef USE
}

TEST(length_of_cfstr, "-[NSString length]") {
#define USE(text, count) EXPECT_UINT([(id)CFSTR(text) length], count);
    EACH(USE)
#undef USE
}

TEST(cf_length, "CFStringGetLength") {
#define USE(text, count) EXPECT_INT(CFStringGetLength((CFStringRef)@text), count);
    EACH(USE)
#undef USE
}

TEST(cf_length_of_cfstr, "CFStringGetLength") {
#define USE(text, count) EXPECT_INT(CFStringGetLength(CFSTR(text)), count);
    EACH(USE)
#undef USE
}

TEST(type, "CFGetTypeID") {
#define USE(text, count)                                                                            \
    EXPECT_UINT(CFGetTypeID((CFTypeRef)@text), CFStringGetTypeID());                                \
    EXPECT_UINT(CFGetTypeID(CFSTR(text)), CFStringGetTypeID());
    EACH(USE)
#undef USE
}

TEST(type_of_another_object, "CFGetTypeID") {
    NSObject *object = [[NSObject alloc] init];
    EXPECT(CFGetTypeID((CFTypeRef)object) != CFStringGetTypeID());
    [object release];
}

static void has_characters(NSString *string, const unichar *characters, NSUInteger count) {
    REQUIRE([string length] == count);
    for (NSUInteger i = 0; i < count; i++) {
        EXPECT_UINT([string characterAtIndex:i], characters[i]);
        EXPECT_UINT(CFStringGetCharacterAtIndex((CFStringRef)string, (CFIndex)i), characters[i]);
    }
}

TEST(characters, "-[NSString characterAtIndex:]") {
    has_characters(@EIGHT, (const unichar[]){'1', '2', '3', '4', '5', '6', '7', '8'}, 8);
    has_characters((NSString *)CFSTR(EIGHT), (const unichar[]){'1', '2', '3', '4', '5', '6', '7', '8'}, 8);
    has_characters(@NINE, (const unichar[]){'1', '2', '3', '4', '5', '6', '7', '8', '9'}, 9);
    has_characters(@"\x01\x7f", (const unichar[]){1, 0x7F}, 2);
    has_characters(@ABOVE_ASCII, (const unichar[]){'h', 0xE9}, 2);
    has_characters(@ABOVE_THE_BMP, (const unichar[]){0xD83D, 0xDE00}, 2);
    has_characters((NSString *)CFSTR(ABOVE_THE_BMP), (const unichar[]){0xD83D, 0xDE00}, 2);
    has_characters(@WITH_ZERO, (const unichar[]){'a', 0, 'b'}, 3);
}

/* What ran before main, looked at by the next two cases. */
static NSUInteger loaded[3], constructed[3];

@interface TqtLoaded : NSObject
@end

@implementation TqtLoaded
+ (void)load {
    loaded[0] = [@EIGHT length];
    loaded[1] = [@NINE length];
    loaded[2] = (NSUInteger)CFStringGetLength(CFSTR(ONE));
}
@end

__attribute__((constructor)) static void construct(void) {
    constructed[0] = [@EIGHT length];
    constructed[1] = [@NINE length];
    constructed[2] = (NSUInteger)CFStringGetLength(CFSTR(ONE));
}

TEST(in_load, "+[NSObject load]") {
    EXPECT_UINT(loaded[0], 8);
    EXPECT_UINT(loaded[1], 9);
    EXPECT_UINT(loaded[2], 1);
}

TEST(in_a_constructor, "-[NSString length]") {
    EXPECT_UINT(constructed[0], 8);
    EXPECT_UINT(constructed[1], 9);
    EXPECT_UINT(constructed[2], 1);
}

TEST(released_often, "CFRelease") {
    NSString *const strings[] = {@EIGHT, @NINE, @ABOVE_ASCII, (NSString *)CFSTR(NINE)};
    for (int which = 0; which < 4; which++) {
        for (int i = 0; i < 1000; i++) {
            [strings[which] release];
            CFRelease((CFTypeRef)strings[which]);
        }
        EXPECT_PTR([strings[which] retain], strings[which]);
        EXPECT_PTR(CFRetain((CFTypeRef)strings[which]), strings[which]);
        EXPECT_PTR([strings[which] autorelease], strings[which]);
    }
    EXPECT_UINT([strings[0] length], 8);
    EXPECT_UINT([strings[1] length], 9);
    EXPECT_UINT([strings[2] length], 2);
    EXPECT_UINT([strings[3] length], 9);
}

extern id objc_initWeak(id *location, id object);
extern id objc_loadWeak(id *location);
extern void objc_destroyWeak(id *location);

TEST(weak_reference, "a weak reference to a constant") {
    NSString *const strings[] = {@EIGHT, @NINE, (NSString *)CFSTR(NINE)};
    for (int which = 0; which < 3; which++) {
        id weak;
        objc_initWeak(&weak, strings[which]);
        EXPECT_PTR(objc_loadWeak(&weak), strings[which]);
        objc_destroyWeak(&weak);
    }
}

@interface TqtCountsItself : NSObject {
    NSUInteger count;
}
@end

@implementation TqtCountsItself
- (instancetype)retain { count++; return self; }
- (oneway void)release { if (count-- == 0) [self dealloc]; }
- (instancetype)autorelease { return self; }
- (NSUInteger)retainCount { return count + 1; }
@end

TEST(weak_reference_to_own_count, "a weak reference to an object whose class overrides the counting") {
    TqtCountsItself *object = [[TqtCountsItself alloc] init];
    id weak;
    objc_initWeak(&weak, object);
    EXPECT_PTR(objc_loadWeak(&weak), object);
    objc_destroyWeak(&weak);
}

TEST(copy, "-[NSObject copy]") {
    EXPECT_PTR([@EIGHT copy], @EIGHT);
    NSString *nine = @NINE;
    EXPECT_PTR([nine copy], nine);
}

/* A program's own subclass, with the two primitive methods alone. */
@interface TqtString : NSString
@end

@implementation TqtString
- (NSUInteger)length { return 5; }
- (unichar)characterAtIndex:(NSUInteger)index { return (unichar)('a' + index); }
@end

TEST(subclass, "CFStringGetLength") {
    TqtString *string = [[TqtString alloc] init];
    EXPECT_INT(CFStringGetLength((CFStringRef)string), 5);
    EXPECT_UINT(CFStringGetCharacterAtIndex((CFStringRef)string, 2), 'c');
    EXPECT_UINT(CFGetTypeID((CFTypeRef)string), CFStringGetTypeID());
    [string release];
}

static int freed;

@interface TqtCounted : NSObject
@end

@implementation TqtCounted
- (void)dealloc {
    freed++;
    [super dealloc];
}
@end

TEST(one_count, "CFRetain") {
    freed = 0;
    TqtCounted *object = [[TqtCounted alloc] init];
    CFRetain((CFTypeRef)object);
    [object release];
    EXPECT_INT(freed, 0);
    [object retain];
    CFRelease((CFTypeRef)object);
    EXPECT_INT(freed, 0);
    CFRelease((CFTypeRef)object);
    EXPECT_INT(freed, 1);
}
