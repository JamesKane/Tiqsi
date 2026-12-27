/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSDictionary.h>
#import <Foundation/NSData.h>
#import <Foundation/NSError.h>
#import <Foundation/NSPropertyList.h>
#import <Foundation/NSStream.h>
#import <Foundation/NSString.h>

#include "TqInternal.h"

#define GIVE(VALUE) [(id)(VALUE) autorelease]
#define READ(CALL)                                                                                  \
    CFErrorRef made = NULL;                                                                         \
    CFPropertyListFormat form = 0;                                                                  \
    id list = GIVE(CALL);                                                                           \
    if (list && format)                                                                             \
        *format = (NSPropertyListFormat)form;                                                       \
    if (made)                                                                                       \
        *error = GIVE(made);                                                                        \
    return list

@implementation NSPropertyListSerialization

+ (BOOL)propertyList:(id)list isValidForFormat:(NSPropertyListFormat)format {
    return list && CFPropertyListIsValid((CFPropertyListRef)list, (CFPropertyListFormat)format);
}
+ (NSData *)dataWithPropertyList:(id)list format:(NSPropertyListFormat)format options:(NSPropertyListWriteOptions)options error:(NSError **)error {
    CFErrorRef made = NULL;
    NSData *data = GIVE(CFPropertyListCreateData(NULL, (CFPropertyListRef)list, (CFPropertyListFormat)format, options, error ? &made : NULL));
    if (made)
        *error = GIVE(made);
    return data;
}
+ (NSInteger)writePropertyList:(id)list toStream:(NSOutputStream *)stream format:(NSPropertyListFormat)format
                       options:(NSPropertyListWriteOptions)options error:(NSError **)error {
    CFErrorRef made = NULL;
    NSInteger count = CFPropertyListWrite((CFPropertyListRef)list, (CFWriteStreamRef)stream, (CFPropertyListFormat)format, options, error ? &made : NULL);
    if (made)
        *error = GIVE(made);
    return count;
}
+ (id)propertyListWithData:(NSData *)data options:(NSPropertyListReadOptions)options format:(NSPropertyListFormat *)format error:(NSError **)error {
    if (!data)
        TqRaise(TqInvalidArgument, "there is no data to read a property list from");
    READ(CFPropertyListCreateWithData(NULL, (CFDataRef)data, options, &form, error ? &made : NULL));
}
+ (id)propertyListWithStream:(NSInputStream *)stream options:(NSPropertyListReadOptions)options format:(NSPropertyListFormat *)format
                       error:(NSError **)error {
    READ(CFPropertyListCreateWithStream(NULL, (CFReadStreamRef)stream, 0, options, &form, error ? &made : NULL));
}
+ (NSData *)dataFromPropertyList:(id)list format:(NSPropertyListFormat)format errorDescription:(NSString **)text {
    NSError *error = nil;
    NSData *data = [self dataWithPropertyList:list format:format options:0 error:&error];
    if (text)
        *text = [[error userInfo] objectForKey:NSDebugDescriptionErrorKey];
    return data;
}
+ (id)propertyListFromData:(NSData *)data mutabilityOption:(NSPropertyListMutabilityOptions)options format:(NSPropertyListFormat *)format
          errorDescription:(NSString **)text {
    NSError *error = nil;
    id list = [self propertyListWithData:data ? data : [NSData data] options:options format:format error:&error];
    if (text)
        *text = [[error userInfo] objectForKey:NSDebugDescriptionErrorKey];
    return list;
}
@end
