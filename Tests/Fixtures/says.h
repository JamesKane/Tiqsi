/* SPDX-License-Identifier: BSD-2-Clause */
/* An answer as one line of text, for the tests that have many small ones. */
#ifndef TQ_SAYS_H
#define TQ_SAYS_H

#include "../Harness/tq.h"

#import <Foundation/Foundation.h>

static inline NSString *line_of(id answer) {
    if (!answer)
        return @"nil";
    if ([answer isKindOfClass:[NSDate class]])
        return [NSString stringWithFormat:@"%.3f", [answer timeIntervalSinceReferenceDate]];
    if ([answer isKindOfClass:[NSArray class]]) {
        NSMutableArray *lines = [NSMutableArray array];
        for (id each in answer)
            [lines addObject:line_of(each)];
        return [lines componentsJoinedByString:@"|"];
    }
    return [answer description];
}
#define SAYS(expected, ...) tq_cstring([line_of((__VA_ARGS__)) UTF8String], expected, #__VA_ARGS__, __FILE__, __LINE__)
#define TEXT(...) [NSString stringWithFormat:__VA_ARGS__]

#endif
