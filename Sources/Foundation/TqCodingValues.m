/* SPDX-License-Identifier: BSD-2-Clause */
/* The values of Foundation in archives (docs/lld/keyed-archives.md §6). */
#include <stdlib.h>
#include <string.h>

#include "TqArchive.h"
#include "TqRuntime.h"

/* The object that takes the place of what alloc gave. */
#define INSTEAD(OBJECT)                                                                             \
    do {                                                                                            \
        id made_ = [(OBJECT) retain];                                                               \
        [self release];                                                                             \
        return made_;                                                                               \
    } while (0)
#define SECURE + (BOOL)supportsSecureCoding { return YES; }

/* ---- Strings, data, numbers */

@implementation NSString (NSCoding)
SECURE
- (Class)classForCoder { return [NSString class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    if ([coder allowsKeyedCoding]) {
        [coder tq_encodeText:self forKey:@"NS.string"];
        return;
    }
    NSData *bytes = [self dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
    [coder encodeBytes:[bytes bytes] length:[bytes length]];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ([coder allowsKeyedCoding]) {
        NSString *text = [coder tq_decodeTextForKey:@"NS.string"];
        return [self initWithString:text ? text : @""];
    }
    NSUInteger length = 0;
    const void *bytes = [coder decodeBytesWithReturnedLength:&length];
    NSString *text = [[[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding] autorelease];
    return [self initWithString:text ? text : @""];
}
@end
@interface NSMutableString (TqCoding)
@end
@implementation NSMutableString (TqCoding)
- (Class)classForCoder { return [NSMutableString class]; }
@end

@implementation NSData (NSCoding)
SECURE
- (Class)classForCoder { return [NSData class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    if ([coder allowsKeyedCoding])
        [coder encodeBytes:[self bytes] length:[self length] forKey:@"NS.data"];
    else
        [coder encodeDataObject:self];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (![coder allowsKeyedCoding]) {
        NSData *data = [coder decodeDataObject];
        return [self initWithData:data ? data : [NSData data]];
    }
    NSUInteger length = 0;
    const uint8_t *bytes = [coder decodeBytesForKey:@"NS.data" returnedLength:&length];
    return [self initWithBytes:bytes length:length];
}
@end
@interface NSMutableData (TqCoding)
@end
@implementation NSMutableData (TqCoding)
- (Class)classForCoder { return [NSMutableData class]; }
@end

static bool is_type(NSValue *value, const char *type) { return !strcmp([value objCType], type); }

@implementation NSValue (NSCoding)
SECURE
- (Class)classForCoder { return [NSValue class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    int special = is_type(self, @encode(NSPoint)) ? 1 : is_type(self, @encode(NSSize)) ? 2 : is_type(self, @encode(NSRect)) ? 3 :
                  is_type(self, @encode(NSRange)) ? 4 : is_type(self, @encode(NSEdgeInsets)) ? 12 : 0;
    if (!special || ![coder allowsKeyedCoding]) {
        const char *type = [self objCType];
        NSUInteger size;
        NSGetSizeAndAlignment(type, &size, NULL);
        void *bytes = calloc(1, size + 1);
        [self getValue:bytes];
        @try {
            [coder encodeValueOfObjCType:@encode(char *) at:&type];
            [coder encodeValueOfObjCType:type at:bytes];
        } @catch (id exception) {
            free(bytes);
            @throw exception;
        }
        free(bytes);
        return;
    }
    [coder encodeInt:special forKey:@"NS.special"];
    if (special == 1)
        [coder encodePoint:[self pointValue] forKey:@"NS.pointval"];
    else if (special == 2)
        [coder encodeSize:[self sizeValue] forKey:@"NS.sizeval"];
    else if (special == 3)
        [coder encodeRect:[self rectValue] forKey:@"NS.rectval"];
    else if (special == 4) {
        NSRange range = [self rangeValue];
        [coder encodeObject:[NSNumber numberWithUnsignedInteger:range.length] forKey:@"NS.rangeval.length"];
        [coder encodeObject:[NSNumber numberWithUnsignedInteger:range.location] forKey:@"NS.rangeval.location"];
    } else {
        NSEdgeInsets insets;
        [self getValue:&insets];
        [coder encodeDouble:insets.top forKey:@"NS.edgeval.top"];
        [coder encodeDouble:insets.left forKey:@"NS.edgeval.left"];
        [coder encodeDouble:insets.bottom forKey:@"NS.edgeval.bottom"];
        [coder encodeDouble:insets.right forKey:@"NS.edgeval.right"];
    }
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    int special = [coder allowsKeyedCoding] ? [coder decodeIntForKey:@"NS.special"] : 0;
    switch (special) {
    case 0: {
        /* A type that names a structure, or an array, would have the size that a file says. */
        char *type = NULL;
        [coder decodeValueOfObjCType:@encode(char *) at:&type size:sizeof type];
        union {
            uint8_t bytes[16];
            long long aligned;
        } value = {{0}};
        if (!type || strlen(type) != 1 || !strchr("cCsSiIlLqQfdB", *type)) {
            TqDamaged(coder, @"the type of a value is not known");
            [self release];
            return nil;
        }
        NSUInteger size;
        NSGetSizeAndAlignment(type, &size, NULL);
        [coder decodeValueOfObjCType:type at:value.bytes size:size];
        return [self initWithBytes:value.bytes objCType:type];
    }
    case 1: INSTEAD([NSValue valueWithPoint:[coder decodePointForKey:@"NS.pointval"]]);
    case 2: INSTEAD([NSValue valueWithSize:[coder decodeSizeForKey:@"NS.sizeval"]]);
    case 3: INSTEAD([NSValue valueWithRect:[coder decodeRectForKey:@"NS.rectval"]]);
    case 4: {
        NSNumber *location = TqDecode(coder, [NSNumber class], @"NS.rangeval.location"), *length = TqDecode(coder, [NSNumber class], @"NS.rangeval.length");
        INSTEAD([NSValue valueWithRange:NSMakeRange([location unsignedIntegerValue], [length unsignedIntegerValue])]);
    }
    case 12: {
        NSEdgeInsets insets = NSEdgeInsetsMake([coder decodeDoubleForKey:@"NS.edgeval.top"], [coder decodeDoubleForKey:@"NS.edgeval.left"],
                                               [coder decodeDoubleForKey:@"NS.edgeval.bottom"], [coder decodeDoubleForKey:@"NS.edgeval.right"]);
        return [self initWithBytes:&insets objCType:@encode(NSEdgeInsets)];
    }
    default:
        TqDamaged(coder, @"the kind of a value is not known");
        [self release];
        return nil;
    }
}
@end
@interface NSNumber (TqCoding)
@end
@implementation NSNumber (TqCoding)
- (Class)classForCoder { return [NSNumber class]; }
@end

@implementation NSNull (NSCoding)
SECURE
- (void)encodeWithCoder:(NSCoder *)coder { (void)coder; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    (void)coder;
    INSTEAD([NSNull null]);
}
@end

@implementation NSDate (NSCoding)
SECURE
- (Class)classForCoder { return [NSDate class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    double seconds = [self timeIntervalSinceReferenceDate];
    if ([coder allowsKeyedCoding])
        [coder encodeDouble:seconds forKey:@"NS.time"];
    else
        [coder encodeValueOfObjCType:@encode(double) at:&seconds];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    double seconds = 0;
    if ([coder allowsKeyedCoding])
        seconds = [coder decodeDoubleForKey:@"NS.time"];
    else
        [coder decodeValueOfObjCType:@encode(double) at:&seconds size:sizeof seconds];
    return [self initWithTimeIntervalSinceReferenceDate:seconds];
}
@end

@implementation NSUUID (NSCoding)
SECURE
- (Class)classForCoder { return [NSUUID class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    uint8_t bytes[16];
    [self getUUIDBytes:bytes];
    [coder encodeBytes:bytes length:sizeof bytes forKey:@"NS.uuidbytes"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSUInteger length = 0;
    const uint8_t *bytes = [coder decodeBytesForKey:@"NS.uuidbytes" returnedLength:&length];
    if (length != 16) {
        TqDamaged(coder, @"a UUID has not 16 bytes");
        [self release];
        return nil;
    }
    return [self initWithUUIDBytes:bytes];
}
@end

@implementation NSURL (NSCoding)
SECURE
- (Class)classForCoder { return [NSURL class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeObject:[self baseURL] forKey:@"NS.base"];
    [coder encodeObject:[self relativeString] forKey:@"NS.relative"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSURL *base = TqDecode(coder, [NSURL class], @"NS.base");
    NSString *text = TqDecode(coder, [NSString class], @"NS.relative");
    if (!text) {
        [self release];
        return nil;
    }
    return [self initWithString:text relativeToURL:base];
}
@end

/* ---- Indexes: one, or many as packed numbers */

@implementation NSIndexSet (NSCoding)
SECURE
- (Class)classForCoder { return [NSIndexSet class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    __block NSUInteger count = 0;
    __block NSRange first = {0, 0};
    NSMutableData *data = [NSMutableData data];
    [self enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
        (void)stop;
        if (!count++)
            first = range;
        TqAppendPacked(data, range.location);
        TqAppendPacked(data, range.length);
    }];
    [coder encodeInteger:(NSInteger)count forKey:@"NSRangeCount"];
    if (count == 1) {
        [coder encodeInteger:(NSInteger)first.location forKey:@"NSLocation"];
        [coder encodeInteger:(NSInteger)first.length forKey:@"NSLength"];
    } else if (count)
        [coder encodeObject:data forKey:@"NSRangeData"];
}
static bool add_range(NSMutableIndexSet *set, uint64_t location, uint64_t length) {
    if (!length || location >= NSNotFound || length > NSNotFound - location)
        return false;
    [set addIndexesInRange:NSMakeRange(location, length)];
    return true;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    NSInteger count = [coder decodeIntegerForKey:@"NSRangeCount"];
    bool good = count >= 0;
    if (count == 1 && ![coder containsValueForKey:@"NSRangeData"])
        good = add_range(set, (uint64_t)[coder decodeIntegerForKey:@"NSLocation"], (uint64_t)[coder decodeIntegerForKey:@"NSLength"]);
    else if (count > 0) {
        NSData *data = TqDecode(coder, [NSData class], @"NSRangeData");
        NSUInteger at = 0;
        uint64_t location, length;
        for (NSInteger i = 0; i < count && good; i++)
            good = TqReadPacked([data bytes], [data length], &at, &location) && TqReadPacked([data bytes], [data length], &at, &length) &&
                   add_range(set, location, length);
    }
    if (!good) {
        TqDamaged(coder, @"the ranges of an index set make no sense");
        [self release];
        return nil;
    }
    return [self initWithIndexSet:set];
}
@end
@interface NSMutableIndexSet (TqCoding)
@end
@implementation NSMutableIndexSet (TqCoding)
- (Class)classForCoder { return [NSMutableIndexSet class]; }
@end

@implementation NSIndexPath (NSCoding)
SECURE
- (Class)classForCoder { return [NSIndexPath class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSUInteger length = [self length];
    [coder encodeInteger:(NSInteger)length forKey:@"NSIndexPathLength"];
    if (length == 1)
        [coder encodeInteger:(NSInteger)[self indexAtPosition:0] forKey:@"NSIndexPathValue"];
    else if (length) {
        NSMutableData *data = [NSMutableData data];
        for (NSUInteger i = 0; i < length; i++)
            TqAppendPacked(data, [self indexAtPosition:i]);
        [coder encodeObject:data forKey:@"NSIndexPathData"];
    }
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSInteger length = [coder decodeIntegerForKey:@"NSIndexPathLength"];
    if (length == 1)
        return [self initWithIndex:(NSUInteger)[coder decodeIntegerForKey:@"NSIndexPathValue"]];
    NSData *data = length > 0 ? TqDecode(coder, [NSData class], @"NSIndexPathData") : nil;
    if (length < 0 || (NSUInteger)length > [data length]) { /* each has a byte at least */
        TqDamaged(coder, @"the length of an index path makes no sense");
        [self release];
        return nil;
    }
    NSUInteger *indexes = calloc((size_t)length + 1, sizeof *indexes), at = 0;
    bool good = true;
    for (NSInteger i = 0; i < length && good; i++) {
        uint64_t index;
        good = TqReadPacked([data bytes], [data length], &at, &index);
        indexes[i] = (NSUInteger)index;
    }
    if (good)
        self = [self initWithIndexes:indexes length:(NSUInteger)length];
    else {
        TqDamaged(coder, @"the indexes of a path end too early");
        [self release];
        self = nil;
    }
    free(indexes);
    return self;
}
@end

/* ---- Sets of characters */

/* The one range of a bitmap of the first plane, or a length of 0 if there is not one alone. */
static NSRange only_range(NSData *bitmap) {
    if ([bitmap length] != 8192)
        return NSMakeRange(0, 0);
    const uint8_t *bytes = [bitmap bytes];
    NSUInteger first = NSNotFound, last = 0, count = 0;
    for (NSUInteger i = 0; i < 65536; i++)
        if (bytes[i >> 3] & 1 << (i & 7)) {
            if (first == NSNotFound)
                first = i;
            last = i;
            count++;
        }
    return count && last - first + 1 == count ? NSMakeRange(first, count) : NSMakeRange(0, 0);
}
@implementation NSCharacterSet (NSCoding)
SECURE
- (Class)classForCoder { return [NSCharacterSet class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSData *bitmap = [self bitmapRepresentation];
    NSRange range = only_range(bitmap);
    if (range.length)
        [coder encodeInt64:(int64_t)range.location << 32 | (int64_t)range.length forKey:@"NSRange"];
    else
        [coder encodeBytes:[bitmap bytes] length:[bitmap length] forKey:@"NSBitmap"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSCharacterSet *set = nil;
    if ([coder containsValueForKey:@"NSBuiltinID"]) {
        int which = [coder decodeIntForKey:@"NSBuiltinID"];
        if (which >= kCFCharacterSetControl && which <= kCFCharacterSetNewline)
            set = (NSCharacterSet *)CFCharacterSetGetPredefined(which);
    } else if ([coder containsValueForKey:@"NSRange"]) {
        uint64_t range = (uint64_t)[coder decodeInt64ForKey:@"NSRange"];
        if ((range >> 32) + (uint32_t)range <= 0x110000)
            set = [NSCharacterSet characterSetWithRange:NSMakeRange(range >> 32, (uint32_t)range)];
    } else if ([coder containsValueForKey:@"NSString"]) {
        NSString *text = [coder tq_decodeTextForKey:@"NSString"];
        if (text)
            set = [NSCharacterSet characterSetWithCharactersInString:text];
    } else if ([coder containsValueForKey:@"NSBitmap"]) {
        NSUInteger length = 0;
        const uint8_t *bytes = [coder decodeBytesForKey:@"NSBitmap" returnedLength:&length];
        if (length >= 8192)
            set = [NSCharacterSet characterSetWithBitmapRepresentation:[NSData dataWithBytes:bytes length:length]];
    }
    if (!set)
        TqDamaged(coder, @"a character set has no characters that make sense");
    else if ([coder containsValueForKey:@"NSIsInverted"] && [coder decodeBoolForKey:@"NSIsInverted"])
        set = [set invertedSet];
    bool changes = [self isKindOfClass:[NSMutableCharacterSet class]];
    [self release];
    return changes ? [set mutableCopy] : [set copy];
}
@end
@interface NSMutableCharacterSet (TqCoding)
@end
@implementation NSMutableCharacterSet (TqCoding)
- (Class)classForCoder { return [NSMutableCharacterSet class]; }
@end

/* ---- Locales, zones, calendars */

@implementation NSLocale (NSCoding)
SECURE
- (Class)classForCoder { return [NSLocale class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeObject:[self localeIdentifier] forKey:@"NS.identifier"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSString *identifier = TqDecode(coder, [NSString class], @"NS.identifier");
    return [self initWithLocaleIdentifier:identifier ? identifier : @""];
}
@end

@implementation NSTimeZone (NSCoding)
SECURE
- (Class)classForCoder { return [NSTimeZone class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSData *data = [[[self data] copy] autorelease];
    [coder encodeObject:[self name] forKey:@"NS.name"];
    [coder encodeObject:data ? data : [NSData data] forKey:@"NS.data"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSString *name = TqDecode(coder, [NSString class], @"NS.name");
    NSData *data = TqDecode(coder, [NSData class], @"NS.data");
    /* The system's file is the newer one. */
    NSTimeZone *zone = name ? [NSTimeZone timeZoneWithName:name] : nil;
    if (!zone && name && [data length])
        zone = [NSTimeZone timeZoneWithName:name data:data];
    if (!zone)
        TqDamaged(coder, @"a time zone has no name that is known");
    INSTEAD(zone);
}
@end

@implementation NSCalendar (NSCoding)
SECURE
- (Class)classForCoder { return [NSCalendar class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeObject:[self calendarIdentifier] forKey:@"NS.identifier"];
    [coder encodeObject:[self locale] forKey:@"NS.locale"];
    [coder encodeObject:[self timeZone] forKey:@"NS.timezone"];
    [coder encodeInteger:(NSInteger)[self firstWeekday] forKey:@"NS.firstwkdy"];
    [coder encodeInteger:(NSInteger)[self minimumDaysInFirstWeek] forKey:@"NS.mindays"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSString *identifier = TqDecode(coder, [NSString class], @"NS.identifier");
    NSLocale *locale = TqDecode(coder, [NSLocale class], @"NS.locale");
    NSTimeZone *zone = TqDecode(coder, [NSTimeZone class], @"NS.timezone");
    NSInteger first = [coder decodeIntegerForKey:@"NS.firstwkdy"], least = [coder decodeIntegerForKey:@"NS.mindays"];
    NSCalendar *calendar = identifier ? [NSCalendar calendarWithIdentifier:identifier] : nil;
    if (!calendar)
        TqDamaged(coder, @"a calendar has no identifier that is known");
    if (locale)
        [calendar setLocale:locale];
    if (zone)
        [calendar setTimeZone:zone];
    if (first >= 1 && first <= 7)
        [calendar setFirstWeekday:(NSUInteger)first];
    if (least >= 1 && least <= 7)
        [calendar setMinimumDaysInFirstWeek:(NSUInteger)least];
    INSTEAD(calendar);
}
@end

static const struct {
    NSString *key;
    NSCalendarUnit unit;
} component_keys[] = {
    {@"NS.era", NSCalendarUnitEra}, {@"NS.year", NSCalendarUnitYear}, {@"NS.month", NSCalendarUnitMonth}, {@"NS.day", NSCalendarUnitDay},
    {@"NS.hour", NSCalendarUnitHour}, {@"NS.minute", NSCalendarUnitMinute}, {@"NS.second", NSCalendarUnitSecond},
    {@"NS.nanosec", NSCalendarUnitNanosecond}, {@"NS.weekday", NSCalendarUnitWeekday}, {@"NS.weekdayOrdinal", NSCalendarUnitWeekdayOrdinal},
    {@"NS.quarter", NSCalendarUnitQuarter}, {@"NS.weekOfMonth", NSCalendarUnitWeekOfMonth}, {@"NS.weekOfYear", NSCalendarUnitWeekOfYear},
    {@"NS.yearForWOY", NSCalendarUnitYearForWeekOfYear}, {@"NS.dayOfYear", NSCalendarUnitDayOfYear},
};
@implementation NSDateComponents (NSCoding)
SECURE
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    if ([self calendar])
        [coder encodeObject:[self calendar] forKey:@"NS.calendar"];
    if ([self timeZone])
        [coder encodeObject:[self timeZone] forKey:@"NS.timezone"];
    for (size_t i = 0; i < sizeof component_keys / sizeof *component_keys; i++) {
        NSInteger value = [self valueForComponent:component_keys[i].unit];
        if (value != NSDateComponentUndefined)
            [coder encodeInteger:value forKey:component_keys[i].key];
    }
    [coder encodeInteger:[self isLeapMonth] forKey:@"NS.leapMonth"];
    [coder encodeBool:NO forKey:@"NS.repeatedDay"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    if (!(self = [self init]))
        return nil;
    NSCalendar *calendar = TqDecode(coder, [NSCalendar class], @"NS.calendar");
    NSTimeZone *zone = TqDecode(coder, [NSTimeZone class], @"NS.timezone");
    if (calendar)
        [self setCalendar:calendar];
    if (zone)
        [self setTimeZone:zone];
    for (size_t i = 0; i < sizeof component_keys / sizeof *component_keys; i++)
        if ([coder containsValueForKey:component_keys[i].key])
            [self setValue:[coder decodeIntegerForKey:component_keys[i].key] forComponent:component_keys[i].unit];
    if ([coder decodeIntegerForKey:@"NS.leapMonth"] == 1)
        [self setLeapMonth:YES];
    return self;
}
@end

/* ---- What went wrong, and what happened */

/* What a dictionary with any values may hold without a program having said so. */
static NSArray *usual_classes(void) {
    return @[[NSDictionary class], [NSArray class], [NSString class], [NSNumber class], [NSData class], [NSDate class], [NSURL class], [NSError class]];
}
static NSDictionary *user_info(NSCoder *coder, NSString *key) {
    NSDictionary *info = TqDecodeAny(coder, usual_classes(), key);
    if (info && ![info isKindOfClass:[NSDictionary class]])
        return TqDamaged(coder, @"a user info is no dictionary");
    return info;
}
@implementation NSError (NSCoding)
SECURE
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeObject:[self domain] forKey:@"NSDomain"];
    [coder encodeInteger:[self code] forKey:@"NSCode"];
    [coder encodeObject:[[self userInfo] count] ? [self userInfo] : nil forKey:@"NSUserInfo"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSString *domain = TqDecode(coder, [NSString class], @"NSDomain");
    return [self initWithDomain:domain ? domain : @"" code:[coder decodeIntegerForKey:@"NSCode"] userInfo:user_info(coder, @"NSUserInfo")];
}
@end
@implementation NSException (NSCoding)
SECURE
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeObject:[self name] forKey:@"NS.name"];
    [coder encodeObject:[self reason] forKey:@"NS.reason"];
    [coder encodeObject:[self userInfo] forKey:@"NS.userinfo"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSString *name = TqDecode(coder, [NSString class], @"NS.name"), *reason = TqDecode(coder, [NSString class], @"NS.reason");
    return [self initWithName:name ? name : @"" reason:reason userInfo:user_info(coder, @"NS.userinfo")];
}
@end
@implementation NSNotification (NSCoding)
- (Class)classForCoder { return [NSNotification class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeObject:[self name] forKey:@"NS.name"];
    [coder encodeObject:[self object] forKey:@"NS.object"];
    [coder encodeObject:[self userInfo] forKey:@"NS.userinfo"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSString *name = TqDecode(coder, [NSString class], @"NS.name");
    NSDictionary *info = [coder decodeObjectForKey:@"NS.userinfo"];
    if (!name || (info && ![info isKindOfClass:[NSDictionary class]])) {
        TqDamaged(coder, @"a notification has no name, or a user info that is no dictionary");
        [self release];
        return nil;
    }
    return [self initWithName:name object:[coder decodeObjectForKey:@"NS.object"] userInfo:info];
}
@end

/* ---- Strings with attributes: the runs, and each dictionary once */

/* What attributes may be beside the usual: AppKit's, if it is there. */
static NSArray *attribute_classes(void) {
    static NSString *const others[] = {@"NSFont", @"NSColor", @"NSParagraphStyle", @"NSShadow", @"NSTextAttachment", @"NSCursor", @"NSGlyphInfo"};
    NSMutableArray *classes = [NSMutableArray arrayWithArray:usual_classes()];
    for (size_t i = 0; i < sizeof others / sizeof *others; i++) {
        Class class = NSClassFromString(others[i]);
        if (class)
            [classes addObject:(id)class];
    }
    return classes;
}
@implementation NSAttributedString (NSCoding)
SECURE
- (Class)classForCoder { return [NSAttributedString class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSUInteger length = [self length], at = 0;
    [coder encodeObject:[self string] forKey:@"NSString"];
    if (!length)
        return;
    NSMutableArray *dictionaries = [NSMutableArray array];
    NSMutableData *runs = [NSMutableData data];
    while (at < length) {
        NSRange range;
        NSDictionary *attributes = [self attributesAtIndex:at effectiveRange:&range];
        if (!attributes)
            attributes = @{};
        NSUInteger place = [dictionaries indexOfObject:attributes];
        if (place == NSNotFound)
            place = [dictionaries count], [dictionaries addObject:attributes];
        TqAppendPacked(runs, NSMaxRange(range) - at);
        TqAppendPacked(runs, place);
        at = NSMaxRange(range);
    }
    if ([dictionaries count] == 1)
        [coder encodeObject:[dictionaries objectAtIndex:0] forKey:@"NSAttributes"];
    else {
        [coder encodeObject:dictionaries forKey:@"NSAttributes"];
        [coder encodeObject:runs forKey:@"NSAttributeInfo"];
    }
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSString *text = TqDecode(coder, [NSString class], @"NSString");
    id attributes = TqDecodeAny(coder, attribute_classes(), @"NSAttributes");
    NSData *runs = TqDecode(coder, [NSData class], @"NSAttributeInfo");
    NSMutableAttributedString *made = [[[NSMutableAttributedString alloc] initWithString:text ? text : @""] autorelease];
    NSUInteger length = [made length], at = 0, place = 0;
    if ([attributes isKindOfClass:[NSDictionary class]])
        [made setAttributes:attributes range:NSMakeRange(0, length)];
    else if ([attributes isKindOfClass:[NSArray class]])
        while (at < length) {
            uint64_t count, index;
            if (!TqReadPacked([runs bytes], [runs length], &place, &count) || !TqReadPacked([runs bytes], [runs length], &place, &index) || !count ||
                count > length - at || index >= [attributes count] || ![[attributes objectAtIndex:index] isKindOfClass:[NSDictionary class]]) {
                TqDamaged(coder, @"the runs of an attributed string make no sense");
                break;
            }
            [made setAttributes:[attributes objectAtIndex:index] range:NSMakeRange(at, count)];
            at += count;
        }
    else if (attributes)
        TqDamaged(coder, @"the attributes of a string are no dictionary");
    return [self initWithAttributedString:made];
}
@end
@interface NSMutableAttributedString (TqCoding)
@end
@implementation NSMutableAttributedString (TqCoding)
- (Class)classForCoder { return [NSMutableAttributedString class]; }
@end
