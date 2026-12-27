/* SPDX-License-Identifier: BSD-2-Clause */
/* The same text as each kind of string: a made one, a mutable one, one whose characters are the program's, and a
   program's own class with the two primitive methods alone. What a case says holds for all. */
#import <Foundation/Foundation.h>
#include "../Harness/tq.h"

enum { PLAIN = 3, FORMS }; /* PLAIN is the program's class */
NSString *form_of(NSString *text, int form);

/* The body sees s, a string with the text. */
#define EACH_FORM(s, text)                                                                          \
    for (int form = 0; form < FORMS; form++)                                                        \
        for (NSString *s = form_of((text), form), *once = s; once; once = nil)

/* Two strings by their characters, with no comparison of the library's. */
bool same_units(NSString *a, NSString *b, const char *file, int line);
#define EXPECT_TEXT(a, b) same_units((a), (b), __FILE__, __LINE__)

#define EXPECT_RANGE(a, l, n)                                                                       \
    do {                                                                                            \
        NSRange tq_range = (a);                                                                     \
        EXPECT_UINT(tq_range.location, (NSUInteger)(l));                                            \
        EXPECT_UINT(tq_range.length, (NSUInteger)(n));                                              \
    } while (0)
