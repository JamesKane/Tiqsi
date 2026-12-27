/* SPDX-License-Identifier: BSD-2-Clause */
/* The person and their folders (docs/lld/files.md §6). */
#import <Foundation/NSArray.h>
#import <Foundation/NSCharacterSet.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSString.h>

#include "TqFolders.h"

NSArray *NSSearchPathForDirectoriesInDomains(NSSearchPathDirectory kind, NSSearchPathDomainMask domains, BOOL expands) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSUInteger domain = 1; domain <= NSSystemDomainMask; domain <<= 1) {
        if (!(domains & domain))
            continue;
        NSArray *folders = [(NSArray *)TqFoldersCopy(kind, domain) autorelease];
        for (NSString *path in folders)
            [result addObject:expands ? [path stringByExpandingTildeInPath] : path];
    }
    return result;
}

NSString *NSUserName(void) {
    NSString *name = [(NSString *)TqUserCopy(NULL, TqUserName) autorelease];
    return name ? name : @"";
}

NSString *NSFullUserName(void) {
    NSString *name = [(NSString *)TqUserCopy(NULL, TqUserFullName) autorelease];
    return name ? name : @"";
}

NSString *NSHomeDirectory(void) { return [(NSString *)TqHomeFolderCopy() autorelease]; }

NSString *NSHomeDirectoryForUser(NSString *name) {
    return name ? [(NSString *)TqUserCopy([name UTF8String], TqUserHome) autorelease] : NSHomeDirectory();
}

NSString *NSTemporaryDirectory(void) { return [(NSString *)TqTemporaryFolderCopy() autorelease]; }

@implementation NSArray (NSArrayPathExtensions)
- (NSArray *)pathsMatchingExtensions:(NSArray *)types {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *path in self)
        if ([types containsObject:[path pathExtension]])
            [result addObject:path];
    return result;
}
@end

/* NSDictionaryOfVariableBindings(a, b), a macro of AppKit's: the names with commas between, then the values. */
FOUNDATION_EXPORT NSDictionary *_NSDictionaryOfVariableBindings(NSString *names, id first, ...);
NSDictionary *_NSDictionaryOfVariableBindings(NSString *names, id first, ...) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    va_list arguments;
    va_start(arguments, first);
    id value = first;
    for (NSString *name in [names componentsSeparatedByString:@","]) {
        name = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!value)
            TqRaise(TqInvalidArgument, "NSDictionaryOfVariableBindings: the value of %s is nil", [name UTF8String]);
        [result setObject:value forKey:name];
        value = va_arg(arguments, id); /* a nil follows the last */
    }
    va_end(arguments);
    return [[result copy] autorelease];
}
