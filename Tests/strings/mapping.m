/* SPDX-License-Identifier: BSD-2-Clause */
/* Case, normal forms, folding, sequences and lines (docs/lld/unicode-tables.md, string-storage §7). */
#import "forms.h"

#include <math.h>

TEST(cases, "-[NSString uppercaseString]") {
    EACH_FORM(s, @"stra\u00dfe \u01c6 \ufb01") {
        EXPECT_TEXT([s uppercaseString], @"STRASSE \u01c4 FI");
        EXPECT_TEXT([s capitalizedString], @"Stra\u00dfe \u01c5 Fi");
    }
    EACH_FORM(s, @"\u039f\u0394\u039f\u03a3 \u0130X") EXPECT_TEXT([s lowercaseString], @"\u03bf\u03b4\u03bf\u03c2 i\u0307x");
    EACH_FORM(s, @"hello wORLD") EXPECT_TEXT([s capitalizedString], @"Hello World");
    EXPECT_TEXT([@"\U00010428" uppercaseString], @"\U00010400");
}

TEST(normal_forms, "-[NSString precomposedStringWithCanonicalMapping]") {
    EACH_FORM(s, @"\u00e9\ufb01\uac00") {
        EXPECT_TEXT([s decomposedStringWithCanonicalMapping], @"e\u0301\ufb01\u1100\u1161");
        EXPECT_TEXT([s decomposedStringWithCompatibilityMapping], @"e\u0301fi\u1100\u1161");
        EXPECT_TEXT([s precomposedStringWithCompatibilityMapping], @"\u00e9fi\uac00");
        EXPECT_TEXT([[s decomposedStringWithCanonicalMapping] precomposedStringWithCanonicalMapping], s);
    }
    /* Marks are put in order. */
    EXPECT_TEXT([@"a\u0301\u0323" precomposedStringWithCanonicalMapping], @"\u1ea1\u0301");
}

TEST(folded, "-[NSString stringByFoldingWithOptions:locale:]") {
    EACH_FORM(s, @"\u00c9a\u0301\uff21\u00df") {
        EXPECT_TEXT([s stringByFoldingWithOptions:NSDiacriticInsensitiveSearch locale:nil], @"Ea\uff21\u00df");
        EXPECT_TEXT([s stringByFoldingWithOptions:NSCaseInsensitiveSearch locale:nil], @"\u00e9a\u0301\uff41ss");
        EXPECT_TEXT([s stringByFoldingWithOptions:NSWidthInsensitiveSearch locale:nil], @"\u00c9a\u0301A\u00df");
    }
}

TEST(sequences, "-[NSString rangeOfComposedCharacterSequenceAtIndex:]") {
    EACH_FORM(s, @"ae\u0301\U0001F468\u200d\U0001F469\U0001F1E9\U0001F1EAz\r\n") {
        EXPECT_RANGE([s rangeOfComposedCharacterSequenceAtIndex:0], 0, 1);
        EXPECT_RANGE([s rangeOfComposedCharacterSequenceAtIndex:1], 1, 2);
        EXPECT_RANGE([s rangeOfComposedCharacterSequenceAtIndex:2], 1, 2);
        EXPECT_RANGE([s rangeOfComposedCharacterSequenceAtIndex:5], 3, 5);
        EXPECT_RANGE([s rangeOfComposedCharacterSequenceAtIndex:11], 8, 4);
        EXPECT_RANGE([s rangeOfComposedCharacterSequenceAtIndex:12], 12, 1);
        EXPECT_RANGE([s rangeOfComposedCharacterSequencesForRange:NSMakeRange(2, 3)], 1, 7);
        EXPECT_RANGE([s rangeOfComposedCharacterSequencesForRange:NSMakeRange(2, 0)], 1, 2);
        EXPECT(CAUGHT([s rangeOfComposedCharacterSequenceAtIndex:15]) != nil);
    }
}

TEST(line_bounds, "-[NSString getLineStart:end:contentsEnd:forRange:]") {
    static const struct { NSString *text; NSUInteger at, length, start, end, contents, paragraph_end, paragraph_contents; } rows[] = {
        {@"a\r\nb", 0, 1, 0, 3, 1, 3, 1}, {@"a\r\nb", 2, 0, 0, 3, 1, 3, 1}, {@"a\u2028b\n", 0, 1, 0, 2, 1, 4, 3},
        {@"a\nb", 2, 0, 2, 3, 3, 3, 3}, {@"a\n", 2, 0, 2, 2, 2, 2, 2}, {@"a\nb\nc", 0, 3, 0, 4, 3, 4, 3},
        {@"a\nb\nc", 0, 2, 0, 2, 1, 2, 1}, {@"", 0, 0, 0, 0, 0, 0, 0}, {@"a\xC2\x85" @"b", 0, 0, 0, 2, 1, 3, 3},
        {@"a\u2029b", 0, 0, 0, 2, 1, 2, 1}, {@"a\n\nb", 2, 0, 2, 3, 2, 3, 2},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++)
        EACH_FORM(s, rows[i].text) {
            tq_note("row %zu, form %d", i, form);
            NSUInteger start = 99, end = 99, contents = 99;
            [s getLineStart:&start end:&end contentsEnd:&contents forRange:NSMakeRange(rows[i].at, rows[i].length)];
            EXPECT_UINT(start, rows[i].start);
            EXPECT_UINT(end, rows[i].end);
            EXPECT_UINT(contents, rows[i].contents);
            [s getParagraphStart:&start end:&end contentsEnd:&contents forRange:NSMakeRange(rows[i].at, rows[i].length)];
            EXPECT_UINT(end, rows[i].paragraph_end);
            EXPECT_UINT(contents, rows[i].paragraph_contents);
        }
    EXPECT_RANGE([@"ab\ncd\n" lineRangeForRange:NSMakeRange(4, 0)], 3, 3);
    EXPECT_RANGE([@"ab\ncd\n" paragraphRangeForRange:NSMakeRange(1, 3)], 0, 6);
}

TEST(each_line, "-[NSString enumerateLinesUsingBlock:]") {
    EACH_FORM(s, @"one\r\n\ntwo\nthree") {
        NSMutableString *seen = [NSMutableString string];
        [s enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
            [seen appendFormat:@"[%@]", line];
            if ([line isEqualToString:@"two"])
                *stop = YES;
        }];
        EXPECT_TEXT(seen, @"[one][][two]");
    }
}

static NSString *parts(NSString *s, NSRange range, NSStringEnumerationOptions options) {
    NSMutableString *seen = [NSMutableString string];
    [s enumerateSubstringsInRange:range options:options usingBlock:^(NSString *part, NSRange r, NSRange e, BOOL *stop) {
        (void)stop;
        [seen appendFormat:@"%@{%lu,%lu}{%lu,%lu} ", part, (unsigned long)r.location, (unsigned long)r.length,
                           (unsigned long)e.location, (unsigned long)e.length];
    }];
    return seen;
}

TEST(each_part, "-[NSString enumerateSubstringsInRange:options:usingBlock:]") {
    EACH_FORM(s, @"a\nbe\u0301\n") {
        NSRange all = NSMakeRange(0, 6);
        EXPECT_TEXT(parts(s, all, NSStringEnumerationByLines), @"a{0,1}{0,2} be\u0301{2,3}{2,4} ");
        EXPECT_TEXT(parts(s, all, NSStringEnumerationByLines | NSStringEnumerationReverse), @"be\u0301{2,3}{2,4} a{0,1}{0,2} ");
        EXPECT_TEXT(parts(s, NSMakeRange(2, 4), NSStringEnumerationByComposedCharacterSequences),
                    @"b{2,1}{2,1} e\u0301{3,2}{3,2} \n{5,1}{5,1} ");
        EXPECT_TEXT(parts(s, all, NSStringEnumerationByParagraphs | NSStringEnumerationSubstringNotRequired),
                    @"(null){0,1}{0,2} (null){2,3}{2,4} ");
    }
}

TEST(numbers, "-[NSString doubleValue]") {
    static const struct { NSString *text; long long integer; double real; bool boolean; } rows[] = {
        {@"42", 42, 42, true}, {@"  -7x", -7, -7, true}, {@"+3", 3, 3, true}, {@"", 0, 0, false}, {@"abc", 0, 0, false},
        {@"1.5e3", 1, 1500, true}, {@".5", 0, 0.5, false}, {@"0x10", 0, 0, false}, {@"yes", 0, 0, true}, {@"True", 0, 0, true},
        {@"no", 0, 0, false}, {@"00", 0, 0, false}, {@"001", 1, 1, true}, {@"-", 0, 0, false},
        {@"99999999999999999999", INT64_MAX, 1e20, true}, {@"-99999999999999999999", INT64_MIN, -1e20, true},
        {@"inf", 0, 0, false}, {@"1e400", 1, HUGE_VAL, true}, {@"0.1", 0, 0.1, false},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++)
        EACH_FORM(s, rows[i].text) {
            tq_note("row %zu, form %d", i, form);
            EXPECT_INT([s longLongValue], rows[i].integer);
            EXPECT_INT([s integerValue], rows[i].integer);
            EXPECT_INT([s intValue], rows[i].integer > INT_MAX ? INT_MAX : rows[i].integer < INT_MIN ? INT_MIN : (int)rows[i].integer);
            EXPECT_REAL([s doubleValue], rows[i].real, 0);
            EXPECT_REAL([s floatValue], (float)rows[i].real, 0);
            EXPECT_INT([s boolValue], rows[i].boolean);
        }
}

TEST(percent, "-[NSString stringByRemovingPercentEncoding]") {
    NSCharacterSet *path = [NSCharacterSet URLPathAllowedCharacterSet];
    EACH_FORM(s, @"a b/\u00e9?%") {
        EXPECT_TEXT([s stringByAddingPercentEncodingWithAllowedCharacters:path], @"a%20b/%C3%A9%3F%25");
        EXPECT_TEXT([[s stringByAddingPercentEncodingWithAllowedCharacters:path] stringByRemovingPercentEncoding], s);
    }
    EXPECT_PTR([@"%4" stringByRemovingPercentEncoding], nil);
    EXPECT_PTR([@"%zz" stringByRemovingPercentEncoding], nil);
    EXPECT_PTR([@"%C3" stringByRemovingPercentEncoding], nil);
    EXPECT_TEXT([@"%41%c3%a9" stringByRemovingPercentEncoding], @"A\u00e9");
}
