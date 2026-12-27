/* SPDX-License-Identifier: BSD-2-Clause */
/* Comparing and searching (docs/lld/string-storage.md §6). */
#import "forms.h"

TEST(equal, "-[NSString isEqualToString:]") {
    EACH_FORM(s, @"caf\u00e9") {
        for (int other = 0; other < FORMS; other++) {
            EXPECT([s isEqualToString:form_of(@"caf\u00e9", other)]);
            EXPECT([s isEqual:form_of(@"caf\u00e9", other)]);
            EXPECT_UINT([s hash], [form_of(@"caf\u00e9", other) hash]);
        }
        EXPECT(![s isEqualToString:@"cafe\u0301"]);
        EXPECT(![s isEqualToString:@"caf"]);
        EXPECT(![s isEqual:@5]);
        NSString *none = nil;
        EXPECT(![s isEqualToString:none]);
        EXPECT_INT([s compare:@"cafe\u0301"], NSOrderedSame);
        EXPECT_INT([s compare:@"cafe\u0301" options:NSLiteralSearch], NSOrderedDescending);
    }
}

TEST(hash_of_long, "-[NSString hash]") {
    NSMutableString *text = [NSMutableString string];
    for (int i = 0; i < 300; i++)
        [text appendFormat:@"%d,", i];
    for (int form = 0; form < FORMS; form++)
        EXPECT_UINT([form_of(text, form) hash], [text hash]);
}

TEST(order, "-[NSString compare:]") {
    EACH_FORM(s, @"b") {
        EXPECT_INT([s compare:@"a"], NSOrderedDescending);
        EXPECT_INT([s compare:@"b"], NSOrderedSame);
        EXPECT_INT([s compare:@"ba"], NSOrderedAscending);
        EXPECT_INT([s compare:@"B"], NSOrderedDescending);
        EXPECT_INT([s compare:@""], NSOrderedDescending);
        NSString *none = nil;
        EXPECT_INT([s compare:none], NSOrderedDescending);
        EXPECT_INT([s caseInsensitiveCompare:@"B"], NSOrderedSame);
    }
    EXPECT_INT([@"Stra\u00dfe" caseInsensitiveCompare:@"STRASSE"], NSOrderedSame);
    EXPECT_INT([@"\u00c9" caseInsensitiveCompare:@"\u00e9"], NSOrderedSame);
}

TEST(order_of_numbers, "-[NSString compare:options:]") {
    EACH_FORM(s, @"file10") {
        EXPECT_INT([s compare:@"file9" options:NSNumericSearch], NSOrderedDescending);
        EXPECT_INT([s compare:@"file9" options:0], NSOrderedAscending);
        EXPECT_INT([s compare:@"file10" options:NSNumericSearch], NSOrderedSame);
        EXPECT_INT([s compare:@"FILE010" options:NSNumericSearch | NSCaseInsensitiveSearch], NSOrderedSame);
    }
}

TEST(order_without_marks, "-[NSString compare:options:]") {
    EACH_FORM(s, @"r\u00e9sum\u00e9") {
        EXPECT_INT([s compare:@"resume" options:NSDiacriticInsensitiveSearch], NSOrderedSame);
        EXPECT_INT([s compare:@"RESUME" options:NSDiacriticInsensitiveSearch | NSCaseInsensitiveSearch], NSOrderedSame);
        EXPECT_INT([s compare:@"resume" options:0], NSOrderedDescending);
    }
    EXPECT_INT([@"\uff21" compare:@"A" options:NSWidthInsensitiveSearch], NSOrderedSame);
    EXPECT([@"a" compare:@"A" options:NSCaseInsensitiveSearch | NSForcedOrderingSearch] != NSOrderedSame);
}

TEST(order_of_a_range, "-[NSString compare:options:range:]") {
    EACH_FORM(s, @"xabcx") {
        EXPECT_INT([s compare:@"abc" options:0 range:NSMakeRange(1, 3)], NSOrderedSame);
        EXPECT_INT([s compare:@"a" options:0 range:NSMakeRange(0, 0)], NSOrderedAscending);
    }
}

TEST(ends, "-[NSString hasPrefix:]") {
    EACH_FORM(s, @"caf\u00e9 noir") {
        EXPECT([s hasPrefix:@"caf"]);
        EXPECT_INT([s hasPrefix:@"cafe\u0301"], form == PLAIN);
        EXPECT(![s hasPrefix:@"cafe"]);
        EXPECT(![s hasPrefix:@"Caf"]);
        EXPECT(![s hasPrefix:@""]);
        EXPECT([s hasSuffix:@"noir"]);
        EXPECT_INT([s hasSuffix:@"e\u0301 noir"], form == PLAIN);
        EXPECT(![s hasSuffix:@""]);
        EXPECT(![s hasSuffix:@"xcaf\u00e9 noir"]);
        NSString *none = nil;
        EXPECT(CAUGHT([s hasPrefix:none]) != nil);
        EXPECT(CAUGHT([s hasSuffix:none]) != nil);
    }
}

TEST(found, "-[NSString rangeOfString:options:range:]") {
    EACH_FORM(s, @"abcabcABC") {
        EXPECT_RANGE([s rangeOfString:@"bc"], 1, 2);
        EXPECT_RANGE([s rangeOfString:@"bc" options:NSBackwardsSearch], 4, 2);
        EXPECT_RANGE([s rangeOfString:@"BC" options:0], 7, 2);
        EXPECT_RANGE([s rangeOfString:@"BC" options:NSCaseInsensitiveSearch], 1, 2);
        EXPECT_RANGE([s rangeOfString:@"BC" options:NSCaseInsensitiveSearch | NSBackwardsSearch], 7, 2);
        EXPECT_RANGE([s rangeOfString:@"bc" options:NSAnchoredSearch], NSNotFound, 0);
        EXPECT_RANGE([s rangeOfString:@"ab" options:NSAnchoredSearch], 0, 2);
        EXPECT_RANGE([s rangeOfString:@"BC" options:NSAnchoredSearch | NSBackwardsSearch], 7, 2);
        EXPECT_RANGE([s rangeOfString:@"bc" options:0 range:NSMakeRange(2, 7)], 4, 2);
        EXPECT_RANGE([s rangeOfString:@"bc" options:0 range:NSMakeRange(2, 3)], NSNotFound, 0);
        EXPECT_RANGE([s rangeOfString:@""], NSNotFound, 0);
        EXPECT_RANGE([s rangeOfString:@"xyz"], NSNotFound, 0);
        EXPECT([s containsString:@"cab"]);
        EXPECT(![s containsString:@"cb"]);
        NSString *none = nil;
        EXPECT(CAUGHT([s rangeOfString:none]) != nil);
        EXPECT(CAUGHT([s rangeOfString:@"a" options:0 range:NSMakeRange(9, 1)]) != nil);
    }
}

TEST(found_in_another_form, "-[NSString rangeOfString:options:]") {
    EACH_FORM(s, @"un cafe\u0301 noir") {
        EXPECT_RANGE([s rangeOfString:@"caf\u00e9"], 3, 5);
        EXPECT_RANGE([s rangeOfString:@"caf\u00e9" options:NSLiteralSearch], NSNotFound, 0);
        EXPECT_RANGE([s rangeOfString:@"cafe"], NSNotFound, 0);
        EXPECT_RANGE([s rangeOfString:@"cafe" options:NSDiacriticInsensitiveSearch], 3, 5);
        EXPECT_RANGE([s rangeOfString:@"cafe" options:NSLiteralSearch], 3, 4);
    }
}

TEST(replaced, "-[NSString stringByReplacingOccurrencesOfString:withString:]") {
    EACH_FORM(s, @"a-b-c") {
        EXPECT_TEXT([s stringByReplacingOccurrencesOfString:@"-" withString:@"--"], @"a--b--c");
        EXPECT_TEXT([s stringByReplacingOccurrencesOfString:@"-" withString:@""], @"abc");
        EXPECT_TEXT([s stringByReplacingOccurrencesOfString:@"-" withString:@"\u2014"], @"a\u2014b\u2014c");
        EXPECT_TEXT([s stringByReplacingOccurrencesOfString:@"" withString:@"x"], @"a-b-c");
        EXPECT_TEXT([s stringByReplacingOccurrencesOfString:@"-" withString:@"+" options:0 range:NSMakeRange(2, 3)], @"a-b+c");
        EXPECT_TEXT([s stringByReplacingOccurrencesOfString:@"B" withString:@"+" options:NSCaseInsensitiveSearch
                                                      range:NSMakeRange(0, 5)], @"a-+-c");
        EXPECT_TEXT([s stringByReplacingCharactersInRange:NSMakeRange(1, 3) withString:@"\u00e9"], @"a\u00e9c");
    }
}

TEST(from_a_set, "-[NSString rangeOfCharacterFromSet:options:range:]") {
    NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
    EACH_FORM(s, @"ab1c\U0001D7D82x") {
        EXPECT_RANGE([s rangeOfCharacterFromSet:digits], 2, 1);
        EXPECT_RANGE([s rangeOfCharacterFromSet:digits options:0 range:NSMakeRange(3, 5)], 4, 2);
        EXPECT_RANGE([s rangeOfCharacterFromSet:digits options:NSBackwardsSearch], 6, 1);
        EXPECT_RANGE([s rangeOfCharacterFromSet:digits options:NSBackwardsSearch range:NSMakeRange(0, 6)], 4, 2);
        EXPECT_RANGE([s rangeOfCharacterFromSet:digits options:NSAnchoredSearch], NSNotFound, 0);
        EXPECT_RANGE([s rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]], NSNotFound, 0);
    }
}

TEST(common_start, "-[NSString commonPrefixWithString:options:]") {
    EACH_FORM(s, @"Hello there") {
        EXPECT_TEXT([s commonPrefixWithString:@"Help" options:0], @"Hel");
        EXPECT_TEXT([s commonPrefixWithString:@"HELP" options:NSCaseInsensitiveSearch], @"Hel");
        EXPECT_TEXT([s commonPrefixWithString:@"x" options:0], @"");
    }
}
