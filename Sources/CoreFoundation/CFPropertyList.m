/* SPDX-License-Identifier: BSD-2-Clause */
/* The functions of property lists (docs/lld/property-lists.md). */
#import <Foundation/FoundationErrors.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSString.h>

#include "TqPropertyList.h"

CFPropertyListRef CFPropertyListCreateWithData(CFAllocatorRef allocator, CFDataRef data, CFOptionFlags options, CFPropertyListFormat *format, CFErrorRef *error) {
    (void)allocator;
    return (CFPropertyListRef)TqListRead((NSData *)data, options, format, error);
}

static CFErrorRef make_error(NSInteger code, NSString *text) {
    return (CFErrorRef)[[NSError alloc] initWithDomain:NSCocoaErrorDomain code:code userInfo:@{NSDebugDescriptionErrorKey : text}];
}

CFPropertyListRef CFPropertyListCreateWithStream(CFAllocatorRef allocator, CFReadStreamRef stream, CFIndex length, CFOptionFlags options,
                                                 CFPropertyListFormat *format, CFErrorRef *error) {
    NSMutableData *data = [[NSMutableData alloc] init];
    CFPropertyListRef list = NULL;
    UInt8 room[4096];
    CFIndex left = length > 0 ? length : LONG_MAX, count = 1;
    while (left > 0 && (count = CFReadStreamRead(stream, room, left < (CFIndex)sizeof room ? left : (CFIndex)sizeof room)) > 0) {
        [data appendBytes:room length:(NSUInteger)count];
        left -= count;
    }
    if (count >= 0)
        list = CFPropertyListCreateWithData(allocator, (CFDataRef)data, options, format, error);
    else if (error)
        *error = make_error(NSPropertyListReadStreamError, @"The stream of the list could not be read.");
    [data release];
    return list;
}

CFDataRef CFPropertyListCreateData(CFAllocatorRef allocator, CFPropertyListRef list, CFPropertyListFormat format, CFOptionFlags options, CFErrorRef *error) {
    (void)allocator, (void)options;
    NSData *data = nil;
    @autoreleasepool {
        NSString *why = format == kCFPropertyListXMLFormat_v1_0 || format == kCFPropertyListBinaryFormat_v1_0
                            ? TqListReason((id)list, false) : @"the format cannot be written";
        if (!why)
            data = [(format == kCFPropertyListXMLFormat_v1_0 ? TqListWriteXML((id)list) : TqListWriteBinary((id)list)) retain];
        else if (error)
            *error = make_error(NSPropertyListWriteStreamError, [NSString stringWithFormat:@"The property list cannot be written: %@.", why]);
    }
    return (CFDataRef)data;
}

CFIndex CFPropertyListWrite(CFPropertyListRef list, CFWriteStreamRef stream, CFPropertyListFormat format, CFOptionFlags options, CFErrorRef *error) {
    CFDataRef data = CFPropertyListCreateData(NULL, list, format, options, error);
    if (!data)
        return 0;
    CFIndex length = CFDataGetLength(data), written = 0;
    while (written < length) {
        CFIndex count = CFWriteStreamWrite(stream, CFDataGetBytePtr(data) + written, length - written);
        if (count <= 0) {
            if (error)
                *error = make_error(NSPropertyListWriteStreamError, @"The stream did not take the property list.");
            written = 0;
            break;
        }
        written += count;
    }
    CFRelease(data);
    return written;
}

Boolean CFPropertyListIsValid(CFPropertyListRef list, CFPropertyListFormat format) {
    return !TqListReason((id)list, format == kCFPropertyListOpenStepFormat);
}

static id copy(id object, CFOptionFlags options) {
    TqListReader reader = {.options = options};
    if ([object isKindOfClass:[NSArray class]]) {
        NSMutableArray *array = [[NSMutableArray alloc] initWithCapacity:[object count]];
        for (id each in object) {
            id one = copy(each, options);
            [array addObject:one];
            [one release];
        }
        return TqListArray(&reader, array);
    }
    if ([object isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *dictionary = [[NSMutableDictionary alloc] initWithCapacity:[object count]];
        for (id key in object) {
            id one = copy([object objectForKey:key], options);
            [dictionary setObject:one forKey:key];
            [one release];
        }
        return TqListDictionary(&reader, dictionary);
    }
    bool changes = options & kCFPropertyListMutableContainersAndLeaves && ([object isKindOfClass:[NSString class]] || [object isKindOfClass:[NSData class]]);
    return changes ? [object mutableCopy] : [object copy];
}
CFPropertyListRef CFPropertyListCreateDeepCopy(CFAllocatorRef allocator, CFPropertyListRef list, CFOptionFlags options) {
    (void)allocator;
    return CFPropertyListIsValid(list, kCFPropertyListBinaryFormat_v1_0) ? (CFPropertyListRef)copy((id)list, options) : NULL;
}

/* ---- With a string for an error */

static void tell(CFErrorRef error, CFStringRef *text) {
    if (!error)
        return;
    if (text)
        *text = (CFStringRef)[[[(NSError *)error userInfo] objectForKey:NSDebugDescriptionErrorKey] copy];
    CFRelease(error);
}
CFPropertyListRef CFPropertyListCreateFromXMLData(CFAllocatorRef allocator, CFDataRef data, CFOptionFlags options, CFStringRef *text) {
    CFErrorRef error = NULL;
    if (text)
        *text = NULL;
    CFPropertyListRef list = CFPropertyListCreateWithData(allocator, data, options, NULL, &error);
    tell(error, text);
    return list;
}
CFDataRef CFPropertyListCreateXMLData(CFAllocatorRef allocator, CFPropertyListRef list) {
    return CFPropertyListCreateData(allocator, list, kCFPropertyListXMLFormat_v1_0, 0, NULL);
}
CFPropertyListRef CFPropertyListCreateFromStream(CFAllocatorRef allocator, CFReadStreamRef stream, CFIndex length, CFOptionFlags options,
                                                 CFPropertyListFormat *format, CFStringRef *text) {
    CFErrorRef error = NULL;
    if (text)
        *text = NULL;
    CFPropertyListRef list = CFPropertyListCreateWithStream(allocator, stream, length, options, format, &error);
    tell(error, text);
    return list;
}
CFIndex CFPropertyListWriteToStream(CFPropertyListRef list, CFWriteStreamRef stream, CFPropertyListFormat format, CFStringRef *text) {
    CFErrorRef error = NULL;
    if (text)
        *text = NULL;
    CFIndex count = CFPropertyListWrite(list, stream, format, 0, &error);
    tell(error, text);
    return count;
}
