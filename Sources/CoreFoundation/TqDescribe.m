/* SPDX-License-Identifier: BSD-2-Clause */
/* What each object says of itself (docs/lld/format-strings.md §6), and what CoreFoundation says of it. */
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSNull.h>
#import <Foundation/NSRange.h>
#import <Foundation/NSString.h>

#include <stdio.h>

#include "TqCollections.h"
#include "TqNumbers.h"
#include "TqRuntime.h"
#include "TqLocale.h"
#include "TqText.h"

NSString *const NSStringEncodingErrorKey = @"NSStringEncoding";

/* The same two methods are the runtime's own on Mach-O (docs/lld/nsobject.md §1). */
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

@implementation NSObject (TqDescribe)
- (NSString *)description { return [NSString stringWithFormat:@"<%s: %p>", class_getName([self class]), (void *)self]; }
- (NSString *)debugDescription { return [self description]; }
+ (NSString *)description { return [NSString stringWithUTF8String:class_getName(self)]; }
+ (NSString *)debugDescription { return [self description]; }
@end

@implementation NSNull (TqDescribe)
- (NSString *)description { return @"<null>"; }
@end

@implementation NSNumber (TqDescribe)
- (NSString *)descriptionWithLocale:(id)locale {
    TqNumberValue value = TqNumberGet(self);
    if (TqLocaleOf(locale))
        return TqIsReal(value) ? [[[NSString alloc] initWithFormat:value.type == 'f' ? @"%.7G" : @"%.16G" locale:locale, value.real] autorelease]
            : [[[NSString alloc] initWithFormat:TqIsLarge(value) ? @"%llu" : @"%lld" locale:locale, (long long)value.integer] autorelease];
    if (TqIsReal(value))
        return [NSString stringWithFormat:value.type == 'f' ? @"%.7g" : @"%.16g", value.real];
    return [NSString stringWithFormat:TqIsLarge(value) ? @"%llu" : @"%lld", (long long)value.integer];
}
- (NSString *)description { return [self descriptionWithLocale:nil]; }
- (NSString *)stringValue { return [self descriptionWithLocale:nil]; }
@end

@implementation NSValue (TqDescribe)
- (NSString *)description {
    const char *type = [self objCType];
    NSUInteger size, alignment;
    NSGetSizeAndAlignment(type, &size, &alignment);
    unsigned char bytes[size + 1];
    [self getValue:bytes];
    if (!strcmp(type, @encode(NSRange))) {
        NSRange range;
        memcpy(&range, bytes, sizeof range);
        return [NSString stringWithFormat:@"NSRange: {%lu, %lu}", range.location, range.length];
    }
    double d[4];
    if (size <= sizeof d)
        memcpy(d, bytes, size);
    if (!strcmp(type, "{CGPoint=dd}"))
        return [NSString stringWithFormat:@"NSPoint: {%.17g, %.17g}", d[0], d[1]];
    if (!strcmp(type, "{CGSize=dd}"))
        return [NSString stringWithFormat:@"NSSize: {%.17g, %.17g}", d[0], d[1]];
    if (!strcmp(type, "{CGRect={CGPoint=dd}{CGSize=dd}}"))
        return [NSString stringWithFormat:@"NSRect: {{%.17g, %.17g}, {%.17g, %.17g}}", d[0], d[1], d[2], d[3]];
    return [[NSData dataWithBytes:bytes length:size] description];
}
@end

const char *NSGetSizeAndAlignment(const char *type, NSUInteger *size, NSUInteger *alignment) {
    size_t held = 0, aligned = 1;
    const char *end = TqEncodingEnd(type, &held, &aligned);
    if (!end)
        TqRaise(TqInvalidArgument, "NSGetSizeAndAlignment(): unsupported type encoding spec '%s'", type);
    if (size)
        *size = held;
    if (alignment)
        *alignment = aligned;
    while (*end >= '0' && *end <= '9') /* a place in a frame, as in a method's encoding */
        end++;
    return end;
}

/* ---- Collections (docs/lld/hash-tables.md §8) */

void TqAppendDepth(NSMutableString *text, NSUInteger depth) {
    while (depth-- > 0)
        [text appendString:@"    "];
}

static bool is_plain(NSString *text) {
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)text);
    for (CFIndex i = 0; i < reader.length; i++) {
        UniChar c = TqRead(&reader, i);
        if (!((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')))
            return false;
    }
    return reader.length > 0;
}
NSString *TqDescribeQuoted(NSString *text) {
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)text);
    static const char escapes[][2] = {{'"', '"'}, {'\\', '\\'}, {'\n', 'n'}, {'\t', 't'}, {'\r', 'r'}, {'\a', 'a'}, {'\b', 'b'},
                                      {'\f', 'f'}, {'\v', 'v'}};
    TQ_UNITS(units);
    TqUnitsPut(&units, '"');
    for (CFIndex i = 0; i < reader.length; i++) {
        UniChar c = TqRead(&reader, i);
        char escape = 0;
        for (size_t j = 0; j < sizeof escapes / sizeof *escapes; j++)
            if (escapes[j][0] == c)
                escape = escapes[j][1];
        if (escape) {
            TqUnitsPut(&units, '\\');
            TqUnitsPut(&units, (uint8_t)escape);
        } else if (c > 0x7F) {
            char hex[8];
            snprintf(hex, sizeof hex, "\\U%04x", c);
            for (const char *digit = hex; *digit; digit++)
                TqUnitsPut(&units, (uint8_t)*digit);
        } else {
            TqUnitsPut(&units, c);
        }
    }
    TqUnitsPut(&units, '"');
    return [(NSString *)TqStringCreateText(NULL, &units) autorelease];
}

static NSString *quoted(NSString *text) { return is_plain(text) ? text : TqDescribeQuoted(text); }

NSString *TqDescribeElement(id object, id locale, NSUInteger depth) {
    if ([object isKindOfClass:[NSString class]])
        return quoted(object);
    if ([object isKindOfClass:[NSArray class]] || [object isKindOfClass:[NSDictionary class]])
        return [object descriptionWithLocale:locale indent:depth];
    NSString *text = [object description];
    return !text ? @"(null)" : [object isKindOfClass:[NSData class]] ? text : quoted(text);
}

/* ---- CoreFoundation's */

CFStringRef TqArrayCopyDescription(CFTypeRef array, const char *head);
CFStringRef TqDictionaryCopyDescription(CFTypeRef dictionary, const char *head);
CFStringRef TqSetCopyDescription(CFTypeRef set, const char *head);

static const char *const names[] = {
    [0] = "Not A Type", [TqTypeObject] = "CFType", [TqTypeString] = "CFString", [TqTypeAllocator] = "CFAllocator",
    [TqTypeNull] = "CFNull", [TqTypeBoolean] = "CFBoolean", [TqTypeNumber] = "CFNumber", [TqTypeData] = "CFData",
    [TqTypeDate] = "CFDate", [TqTypeCharacterSet] = "CFCharacterSet", [TqTypeUUID] = "CFUUID",
    [TqTypeArray] = "CFArray", [TqTypeDictionary] = "CFDictionary", [TqTypeSet] = "CFSet", [TqTypeBag] = "CFBag",
    [TqTypeError] = "CFError", [TqTypeAttributedString] = "CFAttributedString",
    [TqTypeNotificationCenter] = "CFNotificationCenter", [TqTypeRunLoop] = "CFRunLoop",
    [TqTypeRunLoopSource] = "CFRunLoopSource", [TqTypeRunLoopObserver] = "CFRunLoopObserver",
    [TqTypeRunLoopTimer] = "CFRunLoopTimer", [TqTypeFileDescriptor] = "CFFileDescriptor",
    [TqTypeURL] = "CFURL", [TqTypeBundle] = "CFBundle", [TqTypePlugIn] = "CFPlugIn", [TqTypeLocale] = "CFLocale",
    [TqTypeTimeZone] = "CFTimeZone", [TqTypeCalendar] = "CFCalendar", [TqTypeStringTokenizer] = "CFStringTokenizer", [TqTypeMessagePort] = "CFMessagePort",
    [TqTypeMachPort] = "CFMachPort", [TqTypeUserNotification] = "CFUserNotification", [TqTypeDateFormatter] = "CFDateFormatter", [TqTypeArchiveReference] = "CFKeyedArchiverUID", [TqTypeReadStream] = "CFReadStream", [TqTypeWriteStream] = "CFWriteStream",
};

const char *TqTypeName(CFTypeID type) {
    return type < sizeof names / sizeof *names ? names[type] : TqKitTypeName(type);
}

CFStringRef CFCopyTypeIDDescription(CFTypeID type) {
    const char *name = TqTypeName(type);
    return name ? CFStringCreateWithCString(NULL, name, kCFStringEncodingUTF8) : NULL;
}

static CFStringRef number_description(CFTypeRef number, const char *head) {
    static const struct { char type; const char *name; } types[] = {
        {'c', "kCFNumberSInt8Type"}, {'s', "kCFNumberSInt16Type"}, {'i', "kCFNumberSInt32Type"},
        {'I', "kCFNumberSInt64Type"}, {'q', "kCFNumberSInt64Type"}, {'f', "kCFNumberFloat32Type"},
        {'d', "kCFNumberFloat64Type"},
    };
    TqNumberValue value = TqNumberGet(number);
    const char *name = "kCFNumberSInt64Type";
    for (size_t i = 0; i < sizeof types / sizeof *types; i++)
        if (types[i].type == value.type)
            name = types[i].name;
    if (TqIsReal(value))
        return CFStringCreateWithFormat(NULL, NULL, CFSTR("%s{value = %+.*f, type = %s}"), head, value.type == 'f' ? 10 : 20,
                                        value.real, name);
    if (TqIsLarge(value))
        return CFStringCreateWithFormat(NULL, NULL, CFSTR("%s{value = +%llu, type = kCFNumberSInt128Type}"), head,
                                        (unsigned long long)value.integer);
    return CFStringCreateWithFormat(NULL, NULL, CFSTR("%s{value = %+lld, type = %s}"), head, (long long)value.integer, name);
}

CFStringRef CFCopyDescription(CFTypeRef object) {
    if (!object)
        return CFStringCreateWithCString(NULL, "(null)", kCFStringEncodingASCII);
    CFTypeID type = CFGetTypeID(object);
    const char *name = TqTypeName(type);
    char head[160];
    snprintf(head, sizeof head, "<%s %p [%p]>", name ? name : "CFType", object, (const void *)kCFAllocatorSystemDefault);
    switch (type) {
    case TqTypeString:
        return CFStringCreateWithFormat(NULL, NULL, CFSTR("%s{contents = \"%@\"}"), head, object);
    case TqTypeNull:
        return CFStringCreateWithCString(NULL, head, kCFStringEncodingUTF8);
    case TqTypeAllocator:
        return CFStringCreateWithFormat(NULL, NULL, CFSTR("%s{info = %p}"), head, TqAllocatorInfo(object));
    case TqTypeBoolean:
        return CFStringCreateWithFormat(NULL, NULL, CFSTR("%s{value = %s}"), head, CFBooleanGetValue(object) ? "true" : "false");
    case TqTypeNumber:
        return number_description(object, head);
    }
    CFStringRef text = type == TqTypeArray ? TqArrayCopyDescription(object, head)
        : type == TqTypeDictionary ? TqDictionaryCopyDescription(object, head)
        : type == TqTypeSet || type == TqTypeBag ? TqSetCopyDescription(object, head) : NULL;
    return text ? text : (CFStringRef)[[(id)object description] copy];
}
