/* SPDX-License-Identifier: BSD-2-Clause */
/* Paths as strings (docs/lld/string-storage.md §11). Here, and not in the Foundation library, since bundles use them. */
#import <Foundation/NSArray.h>
#import <Foundation/NSCharacterSet.h>
#import <Foundation/NSObjCRuntime.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSString.h>

#include <limits.h>
#include <stdlib.h>
#include <unistd.h>

#include "TqFolders.h"

/* One slash between parts and none at the end. */
static NSString *tidy(NSString *path) {
    NSUInteger length = [path length], kept = 0;
    if (![path hasSuffix:@"/"] && [path rangeOfString:@"//" options:NSLiteralSearch].location == NSNotFound)
        return [[path copy] autorelease];
    unichar *units = malloc(length * sizeof *units);
    if (!units)
        return nil;
    [path getCharacters:units range:NSMakeRange(0, length)];
    for (NSUInteger i = 0; i < length; i++)
        if (units[i] != '/' || kept == 0 || units[kept - 1] != '/')
            units[kept++] = units[i];
    if (kept > 1 && units[kept - 1] == '/')
        kept--;
    NSString *result = [NSString stringWithCharacters:units length:kept];
    free(units);
    return result;
}

/* Where the last part of a tidy path begins. */
static NSUInteger last_part(NSString *path) {
    NSUInteger slash = [path rangeOfString:@"/" options:NSBackwardsSearch | NSLiteralSearch].location;
    return slash == NSNotFound || [path length] == 1 ? 0 : slash + 1;
}

/* Where the point before the extension of a tidy path is, or NSNotFound. */
static NSUInteger extension_point(NSString *path) {
    NSUInteger start = last_part(path), length = [path length];
    NSUInteger point = [path rangeOfString:@"." options:NSBackwardsSearch | NSLiteralSearch
                                     range:NSMakeRange(start, length - start)].location;
    if (point == NSNotFound || point == start || point + 1 == length)
        return NSNotFound;
    NSRange space = [path rangeOfString:@" " options:NSLiteralSearch range:NSMakeRange(point, length - point)];
    return space.location == NSNotFound ? point : NSNotFound;
}

/* The path of the file with no link in it, or nil if there is no such file. */
static NSString *real_path(NSString *path) {
    char bytes[PATH_MAX], real[PATH_MAX];
    if (![path getFileSystemRepresentation:bytes maxLength:sizeof bytes] || !realpath(bytes, real))
        return nil;
    return [(NSString *)CFStringCreateWithFileSystemRepresentation(NULL, real) autorelease];
}

#ifdef __APPLE__
static BOOL exists(NSString *path) {
    char bytes[PATH_MAX];
    return [path getFileSystemRepresentation:bytes maxLength:sizeof bytes] && access(bytes, F_OK) == 0;
}

/* A Mac's /var, /tmp and /etc are links into /private, which nobody is shown. */
static NSString *without_private(NSString *path) {
    if ([path hasPrefix:@"/private/"]) {
        NSString *shorter = [path substringFromIndex:8];
        if (exists(shorter))
            return shorter;
    }
    return path;
}
#else
static NSString *without_private(NSString *path) { return path; }
#endif

/* Without the parts that are a point and, if parents is true, with .. taken back by the text alone. */
static NSString *without_points(NSString *path, BOOL parents) {
    NSMutableString *result = [NSMutableString string];
    NSUInteger length = [path length];
    BOOL absolute = [path hasPrefix:@"/"];
    for (NSUInteger start = absolute, end; start < length; start = end + 1) {
        end = [path rangeOfString:@"/" options:NSLiteralSearch range:NSMakeRange(start, length - start)].location;
        if (end == NSNotFound)
            end = length;
        NSString *part = [path substringWithRange:NSMakeRange(start, end - start)];
        if ([part isEqualToString:@"."])
            continue;
        if (parents && [part isEqualToString:@".."]) {
            NSUInteger slash = [result rangeOfString:@"/" options:NSBackwardsSearch | NSLiteralSearch].location;
            if (slash != NSNotFound)
                [result deleteCharactersInRange:NSMakeRange(slash, [result length] - slash)];
            continue;
        }
        if (absolute || [result length])
            [result appendString:@"/"];
        [result appendString:part];
    }
    if (![result length] && length)
        return absolute ? @"/" : @".";
    return result;
}

static BOOL has_parent_part(NSString *path) {
    return [[path stringByAppendingString:@"/"] rangeOfString:@"/../" options:NSLiteralSearch].location != NSNotFound;
}

@implementation NSString (NSStringPathExtensions)

- (BOOL)isAbsolutePath { return [self hasPrefix:@"/"] || [self hasPrefix:@"~"]; }

/* "/" for the start, and for a slash at the end. */
- (NSArray *)pathComponents {
    NSMutableArray *parts = [NSMutableArray array];
    if ([self hasPrefix:@"/"])
        [parts addObject:@"/"];
    for (NSString *part in [self componentsSeparatedByString:@"/"])
        if ([part length])
            [parts addObject:part];
    if ([self length] > 1 && [self hasSuffix:@"/"])
        [parts addObject:@"/"];
    return parts;
}
+ (NSString *)pathWithComponents:(NSArray *)parts {
    NSMutableString *path = [NSMutableString string];
    for (NSString *part in parts) {
        if ([path length] && [part length])
            [path appendString:@"/"];
        [path appendString:part];
    }
    return tidy(path);
}
- (NSArray *)stringsByAppendingPaths:(NSArray *)paths {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *path in paths)
        [result addObject:[self stringByAppendingPathComponent:path]];
    return result;
}

- (NSString *)lastPathComponent {
    NSString *path = tidy(self);
    return [path substringFromIndex:last_part(path)];
}

- (NSString *)stringByDeletingLastPathComponent {
    NSString *path = tidy(self);
    NSUInteger start = last_part(path);
    return start ? [path substringToIndex:start == 1 ? 1 : start - 1] : [path hasPrefix:@"/"] ? path : @"";
}

- (NSString *)stringByAppendingPathComponent:(NSString *)part {
    if (![part length])
        return tidy(self);
    return tidy([self length] ? [NSString stringWithFormat:@"%@/%@", self, part] : part);
}

- (NSString *)pathExtension {
    NSString *path = tidy(self);
    NSUInteger point = extension_point(path);
    return point == NSNotFound ? @"" : [path substringFromIndex:point + 1];
}

- (NSString *)stringByDeletingPathExtension {
    NSString *path = tidy(self);
    NSUInteger point = extension_point(path);
    return point == NSNotFound ? path : [path substringToIndex:point];
}

- (NSString *)stringByAppendingPathExtension:(NSString *)extension {
    if (!extension)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: nil argument", object_getClassName(self), sel_getName(_cmd));
    if (![extension length])
        return [[self copy] autorelease];
    NSString *path = tidy(self);
    if (![path length] || [path isEqualToString:@"/"]
        || [extension rangeOfString:@"/" options:NSLiteralSearch].location != NSNotFound
        || [extension rangeOfString:@" " options:NSLiteralSearch].location != NSNotFound) {
        NSLog(@"*** -[%s %s]: cannot append extension '%@' to path '%@'", object_getClassName(self), sel_getName(_cmd), extension, self);
        return nil;
    }
    return [NSString stringWithFormat:@"%@.%@", path, extension];
}

- (NSString *)stringByExpandingTildeInPath {
    NSString *path = tidy(self);
    if (![path hasPrefix:@"~"])
        return path;
    NSUInteger end = [path rangeOfString:@"/" options:NSLiteralSearch].location;
    if (end == NSNotFound)
        end = [path length];
    NSString *user = [path substringWithRange:NSMakeRange(1, end - 1)];
    NSString *home = [(NSString *)(end == 1 ? TqHomeFolderCopy() : TqUserCopy([user UTF8String], TqUserHome)) autorelease];
    return home ? tidy([home stringByAppendingString:[path substringFromIndex:end]]) : path;
}

- (NSString *)stringByAbbreviatingWithTildeInPath {
    NSString *path = tidy(self), *home = tidy([(NSString *)TqHomeFolderCopy() autorelease]);
    if ([home isEqualToString:@"/"] || ![path hasPrefix:home])
        return path;
    NSString *rest = [path substringFromIndex:[home length]];
    return [rest length] && ![rest hasPrefix:@"/"] ? path : [@"~" stringByAppendingString:rest];
}

- (NSString *)stringByStandardizingPath {
    NSString *path = [self stringByExpandingTildeInPath];
    if (![path hasPrefix:@"/"])
        return without_points(path, NO);
    if ([path isEqualToString:@"/."])
        return path; /* as a Mac has it */
    NSString *real = has_parent_part(path) ? real_path(path) : nil;
    return without_private(real ? real : without_points(path, YES));
}

- (NSString *)stringByResolvingSymlinksInPath {
    NSString *path = [self stringByExpandingTildeInPath];
    if (![path hasPrefix:@"/"]) {
        /* Only a link to a path from the root is followed. */
        char bytes[PATH_MAX], first[1];
        if (![path getFileSystemRepresentation:bytes maxLength:sizeof bytes] || readlink(bytes, first, 1) != 1 || *first != '/')
            return without_points(path, NO);
    }
    NSString *real = real_path(path);
    return without_private(real ? real : without_points(path, [path hasPrefix:@"/"]));
}

@end
