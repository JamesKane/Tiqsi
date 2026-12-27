/* SPDX-License-Identifier: BSD-2-Clause */
/* Writes the archives that the library under test makes of the things (docs/lld/keyed-archives.md §7): archives FOLDER NAME. */
#include <stdio.h>

#include "../archives/things.h"

static bool write_all(NSString *path, bool secure) {
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initRequiringSecureCoding:secure] autorelease];
    NSDictionary *all = things();
    for (NSString *name in [[all allKeys] sortedArrayUsingSelector:@selector(compare:)])
        if (!secure || [[[all objectForKey:name] class] conformsToProtocol:@protocol(NSSecureCoding)])
            [archiver encodeObject:[all objectForKey:name] forKey:name];
    [archiver finishEncoding];
    return [[archiver encodedData] writeToFile:path atomically:NO];
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 3) {
            fprintf(stderr, "usage: archives FOLDER NAME\n");
            return 2;
        }
        NSString *path = [NSString stringWithFormat:@"%@/%@", [NSString stringWithUTF8String:argv[1]], [NSString stringWithUTF8String:argv[2]]];
        if (!write_all([path stringByAppendingString:@".plist"], false) || !write_all([path stringByAppendingString:@"-secure.plist"], true)) {
            fprintf(stderr, "archives: cannot write below %s\n", argv[1]);
            return 1;
        }
    }
    return 0;
}
