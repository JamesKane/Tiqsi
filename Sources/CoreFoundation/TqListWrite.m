/* SPDX-License-Identifier: BSD-2-Clause */
/* Writing property lists as XML, and what may be written (docs/lld/property-lists.md §5). */
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>

#include "TqPropertyList.h"
#include "TqText.h"

static NSString *reason(id object, bool to_text, int depth) {
    uint32_t reference;
    if (depth > TqDeepest)
        return @"it has containers in too many others, or in themselves";
    if (!object)
        return @"it has no object";
    if ([object isKindOfClass:[NSArray class]]) {
        for (id each in object) {
            NSString *why = reason(each, to_text, depth + 1);
            if (why)
                return why;
        }
        return nil;
    }
    if ([object isKindOfClass:[NSDictionary class]]) {
        for (id key in object) {
            if (![key isKindOfClass:[NSString class]])
                return [NSString stringWithFormat:@"it has a key of the class %s, and keys are strings", object_getClassName(key)];
            NSString *why = reason([object objectForKey:key], to_text, depth + 1);
            if (why)
                return why;
        }
        return nil;
    }
    if ([object isKindOfClass:[NSString class]] || [object isKindOfClass:[NSData class]])
        return nil;
    if (!to_text && ([object isKindOfClass:[NSNumber class]] || [object isKindOfClass:[NSDate class]] || TqArchiveReferenceIs(object, &reference)))
        return nil;
    return [NSString stringWithFormat:@"it has an object of the class %s", object_getClassName(object)];
}
NSString *TqListReason(id list, bool to_text) { return reason(list, to_text, 0); }

NSInteger TqListKeyOrder(id a, id b, void *context) {
    (void)context;
    return CFStringCompare((CFStringRef)a, (CFStringRef)b, TqLiteral);
}

/* ---- XML */

static void put(NSMutableData *data, const char *text) { [data appendBytes:text length:strlen(text)]; }
static void put_tabs(NSMutableData *data, int count) {
    for (; count > 0; count--)
        put(data, "\t");
}
static void put_string(NSMutableData *data, NSString *string) {
    NSData *text = [(NSData *)CFStringCreateExternalRepresentation(NULL, (CFStringRef)string, kCFStringEncodingUTF8, '?') autorelease];
    const char *bytes = [text bytes];
    NSUInteger length = [text length], from = 0;
    for (NSUInteger i = 0; i < length; i++) {
        const char *escape = bytes[i] == '&' ? "&amp;" : bytes[i] == '<' ? "&lt;" : bytes[i] == '>' ? "&gt;" : NULL;
        if (!escape)
            continue;
        [data appendBytes:bytes + from length:i - from];
        put(data, escape);
        from = i + 1;
    }
    [data appendBytes:bytes + from length:length - from];
}
static void put_data(NSMutableData *data, NSData *bytes, int depth) {
    const char *text = [[bytes base64EncodedStringWithOptions:0] UTF8String];
    size_t length = strlen(text), width = (size_t)(76 - 8 * (depth < 8 ? depth : 8));
    put(data, "<data>\n");
    for (size_t at = 0; at < length; at += width) {
        put_tabs(data, depth);
        [data appendBytes:text + at length:length - at < width ? length - at : width];
        put(data, "\n");
    }
    put_tabs(data, depth);
    put(data, "</data>");
}
static void put_real(NSMutableData *data, double value) {
    NSString *text = value != value ? @"nan" : value == __builtin_inf() ? @"+infinity" : value == -__builtin_inf() ? @"-infinity"
                                             : [NSString stringWithFormat:@"%.17g", value];
    put(data, [text UTF8String]);
}

static void put_element(NSMutableData *data, id object, int depth) {
    uint32_t reference;
    put_tabs(data, depth);
    if ([object isKindOfClass:[NSString class]]) {
        put(data, "<string>");
        put_string(data, object);
        put(data, "</string>");
    } else if ([object isKindOfClass:[NSArray class]]) {
        put(data, [object count] ? "<array>\n" : "<array/>");
        for (id each in object)
            put_element(data, each, depth + 1);
        if ([object count]) {
            put_tabs(data, depth);
            put(data, "</array>");
        }
    } else if ([object isKindOfClass:[NSDictionary class]]) {
        put(data, [object count] ? "<dict>\n" : "<dict/>");
        for (NSString *key in [[object allKeys] sortedArrayUsingFunction:TqListKeyOrder context:NULL]) {
            put_tabs(data, depth + 1);
            put(data, "<key>");
            put_string(data, key);
            put(data, "</key>\n");
            put_element(data, [object objectForKey:key], depth + 1);
        }
        if ([object count]) {
            put_tabs(data, depth);
            put(data, "</dict>");
        }
    } else if ([object isKindOfClass:[NSData class]]) {
        put_data(data, object, depth);
    } else if ([object isKindOfClass:[NSDate class]]) {
        int64_t year;
        int month, day, hour, minute, second;
        TqDateOf([object timeIntervalSinceReferenceDate], &year, &month, &day, &hour, &minute, &second);
        put(data, [[NSString stringWithFormat:@"<date>%04lld-%02d-%02dT%02d:%02d:%02dZ</date>", (long long)year, month, day, hour, minute, second] UTF8String]);
    } else if (TqArchiveReferenceIs(object, &reference)) {
        put(data, "<dict>\n");
        put_tabs(data, depth + 1);
        put(data, "<key>CF$UID</key>\n");
        put_tabs(data, depth + 1);
        put(data, [[NSString stringWithFormat:@"<integer>%u</integer>\n", reference] UTF8String]);
        put_tabs(data, depth);
        put(data, "</dict>");
    } else if ((CFTypeRef)object == kCFBooleanTrue || (CFTypeRef)object == kCFBooleanFalse) {
        put(data, (CFTypeRef)object == kCFBooleanTrue ? "<true/>" : "<false/>");
    } else if (CFNumberIsFloatType((CFNumberRef)object)) {
        put(data, "<real>");
        put_real(data, [object doubleValue]);
        put(data, "</real>");
    } else {
        put(data, "<integer>");
        put(data, [[object stringValue] UTF8String]);
        put(data, "</integer>");
    }
    put(data, "\n");
}

NSData *TqListWriteXML(id list) {
    NSMutableData *data = [NSMutableData data];
    put(data, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
              "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
              "<plist version=\"1.0\">\n");
    put_element(data, list, 0);
    put(data, "</plist>\n");
    return data;
}
