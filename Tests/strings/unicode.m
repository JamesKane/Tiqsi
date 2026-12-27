/* SPDX-License-Identifier: BSD-2-Clause */
/* Unicode's own tests, but for the lines that a Mac answers otherwise (docs/lld/unicode-tables.md §7). */
#import "forms.h"

#include <stdlib.h>
#include <string.h>

/* The characters of a list in hexadecimal, up to one of the ends. */
static NSString *characters(const char *at, const char *end, const char *ends) {
    unichar units[64];
    NSUInteger count = 0;
    while (at < end && !strchr(ends, *at) && count < 62) {
        if (*at == ' ') {
            at++;
            continue;
        }
        char *after;
        unsigned long c = strtoul(at, &after, 16);
        if (after == at)
            break;
        at = after;
        if (c > 0xFFFF) {
            units[count++] = (unichar)(0xD800 + ((c - 0x10000) >> 10));
            units[count++] = (unichar)(0xDC00 + ((c - 0x10000) & 0x3FF));
        } else {
            units[count++] = (unichar)c;
        }
    }
    return [NSString stringWithCharacters:units length:count];
}

static bool same(NSString *a, NSString *b) {
    unichar ua[256], ub[256];
    NSUInteger length = [a length];
    if ([b length] != length || length > 256)
        return false;
    [a getCharacters:ua range:NSMakeRange(0, length)];
    [b getCharacters:ub range:NSMakeRange(0, length)];
    return !memcmp(ua, ub, length * 2);
}

typedef struct {
    const char *at, *end; /* a line, without its end */
    int number;
} Lines;

static Lines lines_of(const char *name) {
    size_t length = 0;
    const char *bytes = tq_fixture(name, &length);
    return (Lines){bytes, bytes ? bytes + length : NULL, 0};
}

static bool next(Lines *lines, const char **line, const char **line_end) {
    if (lines->at >= lines->end)
        return false;
    *line = lines->at;
    *line_end = memchr(lines->at, '\n', (size_t)(lines->end - lines->at));
    if (!*line_end)
        *line_end = lines->end;
    lines->at = *line_end + 1;
    lines->number++;
    return true;
}

/* The next line that a Mac answers otherwise, and what is said of it. */
static int next_other(Lines *others, const char **said) {
    const char *line, *end;
    while (next(others, &line, &end)) {
        char *after;
        long number = strtol(line, &after, 10);
        if (number) {
            *said = after + 1;
            return (int)number;
        }
    }
    return 0;
}

TEST(normalisation_test, "-[NSString precomposedStringWithCanonicalMapping]") {
    Lines lines = lines_of("unicode/NormalizationTest.txt"), others = lines_of("unicode/normalization-differs.tsv");
    REQUIRE(lines.at && others.at);
    const char *line, *end, *said = NULL;
    int other = next_other(&others, &said), wrong = 0, count = 0;
    while (next(&lines, &line, &end)) {
        int left_out = 0;
        if (lines.number == other) {
            left_out = atoi(said);
            other = next_other(&others, &said);
        }
        if (*line == '#' || *line == '@' || line == end)
            continue;
        @autoreleasepool {
            NSString *field[5];
            const char *at = line;
            for (int i = 0; i < 5; i++) {
                field[i] = characters(at, end, ";");
                at = (const char *)memchr(at, ';', (size_t)(end - at)) + 1;
            }
            count++;
            for (int i = 0; i < 5; i++) {
                bool good = (left_out & 1 || same([field[i] precomposedStringWithCanonicalMapping], field[i < 3 ? 1 : 3]))
                    && (left_out & 2 || same([field[i] decomposedStringWithCanonicalMapping], field[i < 3 ? 2 : 4]))
                    && (left_out & 4 || same([field[i] precomposedStringWithCompatibilityMapping], field[3]))
                    && (left_out & 8 || same([field[i] decomposedStringWithCompatibilityMapping], field[4]));
                if (!good && wrong++ < 5)
                    tq_note("line %d, field %d", lines.number, i + 1);
            }
        }
    }
    EXPECT_INT(wrong, 0);
    EXPECT(count > 20000);
}

TEST(cluster_test, "-[NSString rangeOfComposedCharacterSequenceAtIndex:]") {
    Lines lines = lines_of("unicode/GraphemeBreakTest.txt"), others = lines_of("unicode/clusters-differ.tsv");
    REQUIRE(lines.at && others.at);
    const char *line, *end, *said = NULL;
    int other = next_other(&others, &said), wrong = 0, count = 0;
    while (next(&lines, &line, &end)) {
        if (*line == '#')
            continue;
        /* The marks are U+00F7 for a break and U+00D7 for none, both in two bytes. */
        char plain[512];
        NSUInteger starts[64], expected = 0, length = 0;
        size_t written = 0;
        for (const char *at = line; at < end;) {
            if ((unsigned char)*at == 0xC3) {
                if ((unsigned char)at[1] == 0xB7)
                    starts[expected++] = length;
                at += 2;
            } else if (*at == ' ') {
                plain[written++] = *at++;
            } else {
                char *after;
                length += strtoul(at, &after, 16) > 0xFFFF ? 2 : 1;
                while (at < after)
                    plain[written++] = *at++;
            }
        }
        expected--; /* the break at the end */
        if (lines.number == other) {
            char *at = (char *)(uintptr_t)said;
            for (expected = 0; *at != '\n';)
                starts[expected++] = strtoul(at, &at, 10);
            other = next_other(&others, &said);
        }
        NSString *text = characters(plain, plain + written, "");
        count++;
        NSUInteger seen = 0;
        bool good = [text length] == length;
        for (NSUInteger at = 0; at < length && good;) {
            NSRange range = [text rangeOfComposedCharacterSequenceAtIndex:at];
            good = seen < expected && range.location == at && starts[seen++] == at && range.length > 0;
            at = NSMaxRange(range);
        }
        if ((!good || seen != expected) && wrong++ < 5)
            tq_note("line %d", lines.number);
    }
    EXPECT_INT(wrong, 0);
    EXPECT(count > 700);
}
