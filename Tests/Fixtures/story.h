/* SPDX-License-Identifier: BSD-2-Clause */
/* A test that tells what happens in lines, and compares them all at once. */
#ifndef TQ_STORY_H
#define TQ_STORY_H

#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <stdarg.h>
#include <string.h>

/* What happened, in lines. An address is written as PTR. */
static NSMutableString *story;
static void say(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *text = [[[NSString alloc] initWithFormat:format arguments:arguments] autorelease];
    va_end(arguments);
    const char *from = [text UTF8String];
    char line[4096], *to = line;
    while (*from && to < line + sizeof line - 8) {
        if (from[0] == '0' && from[1] == 'x' && strspn(from + 2, "0123456789abcdef") > 4) {
            memcpy(to, "PTR", 3), to += 3;
            from += 2 + strspn(from + 2, "0123456789abcdef");
        } else if (*from == '\n')
            *to++ = ' ', from += 1 + strspn(from + 1, " ");
        else
            *to++ = *from++;
    }
    *to = 0;
    if (!story)
        story = [[NSMutableString alloc] init];
    [story appendFormat:@"%s%@", [story length] ? "\n" : "", [NSString stringWithUTF8String:line]];
}
static NSString *told(void) {
    NSString *all = [[story copy] autorelease];
    [story setString:@""];
    return all;
}
#define TRY(...)                                                                                    \
    do {                                                                                            \
        @try {                                                                                      \
            __VA_ARGS__;                                                                            \
        } @catch (NSException * raised) {                                                           \
            say(@"%@: %@", [raised name], [raised reason]);                                         \
        }                                                                                           \
    } while (0)
#define SAYS(expected, actual) EXPECT_CSTR([(actual) UTF8String], expected)

#endif
