/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/locale-seam.md §11. */
#include "../Fixtures/story.h"

static NSString *ranges(NSTextCheckingResult *result) {
    NSMutableArray *all = [NSMutableArray array];
    for (NSUInteger i = 0; i < [result numberOfRanges]; i++) {
        NSRange range = [result rangeAtIndex:i];
        [all addObject:range.location == NSNotFound ? @"-" : [NSString stringWithFormat:@"%lu+%lu", (unsigned long)range.location, (unsigned long)range.length]];
    }
    return [all componentsJoinedByString:@" "];
}
static NSRegularExpression *expression(NSString *pattern, NSRegularExpressionOptions options) {
    NSError *error = nil;
    NSRegularExpression *made = [NSRegularExpression regularExpressionWithPattern:pattern options:options error:&error];
    if (!made)
        say(@"%@: %@ %ld %@", pattern, [error domain], (long)[error code], [[error userInfo] objectForKey:@"NSInvalidValue"]);
    return made;
}

TEST(matches, "-[NSRegularExpression matchesInString:options:range:]") {
    const struct { const char *pattern, *text; unsigned long options; } cases[] = {
        {"b+", "abbab", 0}, {"(a)|(b)", "ab", 0}, {"^x", "a\nx", 0}, {"^x", "a\nx", 16}, {"a.c", "a\nc", 0}, {"a.c", "a\nc", 8}, {"HÉ", "hé", 1},
        {"a b # c", "ab", 2}, {"a.b", "a.b axb", 4}, {"", "ab", 0}, {"\\bfoo\\b", "foo food foo", 0}, {"(?<year>\\d{4})", "in 1984", 0}, {"\U0001F600", "x\U0001F600", 0}};
    for (size_t i = 0; i < sizeof cases / sizeof *cases; i++) {
        NSString *text = [NSString stringWithUTF8String:cases[i].text];
        NSMutableArray *all = [NSMutableArray array];
        for (NSTextCheckingResult *each in [expression([NSString stringWithUTF8String:cases[i].pattern], cases[i].options) matchesInString:text options:0 range:NSMakeRange(0, [text length])])
            [all addObject:ranges(each)];
        say(@"%@: %@", [NSString stringWithUTF8String:cases[i].pattern], [all componentsJoinedByString:@" / "]);
    }
    SAYS("b+: 1+2 / 4+1\n(a)|(b): 0+1 0+1 - / 1+1 - 1+1\n^x: \n^x: 2+1\na.c: \na.c: 0+3\nHÉ: 0+2\na b # c: 0+2\na.b: 0+3\n: NSCocoaErrorDomain 2048 \n: \n\\bfoo\\b: 0+3 / 9+3\n(?<year>\\d{4}): 3+4 3+4\n😀: 1+2", told());
}
TEST(faulty_patterns, "-[NSRegularExpression initWithPattern:options:error:]") {
    expression(@"(", 0);
    expression(@"[a", 0);
    expression(@"*", 0);
    NSRegularExpression *good = expression(@"(a)(?:b)(c)", 1);
    say(@"%lu %@ %lu", (unsigned long)[good numberOfCaptureGroups], [good pattern], (unsigned long)[good options]);
    say(@"%d %d", [good isEqual:expression(@"(a)(?:b)(c)", 1)], [good isEqual:expression(@"(a)(?:b)(c)", 0)]);
    SAYS("(: NSCocoaErrorDomain 2048 (\n[a: NSCocoaErrorDomain 2048 [a\n*: NSCocoaErrorDomain 2048 *\n2 (a)(?:b)(c) 1\n1 0", told());
}
TEST(replacing, "-[NSRegularExpression stringByReplacingMatchesInString:options:range:withTemplate:]") {
    const char *const templates[] = {"<$1>", "$0$0", "\\$1", "$2", "$9", "$", "x\\\\y", "$1a"};
    for (int i = 0; i < 8; i++)
        say(@"%s: %@", templates[i], [expression(@"(\\w)(\\d)?", 0) stringByReplacingMatchesInString:@"a1 b" options:0 range:NSMakeRange(0, 4) withTemplate:[NSString stringWithUTF8String:templates[i]]]);
    NSMutableString *text = [NSMutableString stringWithString:@"one two"];
    say(@"%lu %@", (unsigned long)[expression(@"o", 0) replaceMatchesInString:text options:0 range:NSMakeRange(1, 6) withTemplate:@"00"], text);
    say(@"%@ %@", [NSRegularExpression escapedPatternForString:@"a.b*[c]\\"], [NSRegularExpression escapedTemplateForString:@"$1\\"]);
    say(@"%@", [@"2024-05" stringByReplacingOccurrencesOfString:@"(\\d+)-(\\d+)" withString:@"$2/$1" options:NSRegularExpressionSearch range:NSMakeRange(0, 7)]);
    say(@"%@", NSStringFromRange([@"xxabc" rangeOfString:@"[a-c]+" options:NSRegularExpressionSearch]));
    SAYS("<$1>: <a> <b>\n$0$0: a1a1 bb\n\\$1: $1 $1\n$2: 1 \n$9:  \n$: $ $\nx\\\\y: x\\y x\\y\n$1a: aa ba\n1 one tw00\na\\.b\\*\\[c]\\\\ \\$1\\\\\n05/2024\n{2, 3}", told());
}
TEST(stopping_and_bounds, "-[NSRegularExpression enumerateMatchesInString:options:range:usingBlock:]") {
    [expression(@"a", 0) enumerateMatchesInString:@"aaaa" options:0 range:NSMakeRange(1, 3) usingBlock:^(NSTextCheckingResult *result, NSMatchingFlags flags, BOOL *stop) {
        say(@"%@ %lu", ranges(result), (unsigned long)flags);
        *stop = [result range].location == 2;
    }];
    NSRegularExpression *line = expression(@"^b", 0);
    say(@"%lu %lu", (unsigned long)[line numberOfMatchesInString:@"ab" options:0 range:NSMakeRange(1, 1)],
        (unsigned long)[line numberOfMatchesInString:@"ab" options:NSMatchingWithoutAnchoringBounds range:NSMakeRange(1, 1)]);
    say(@"%@", NSStringFromRange([expression(@"b", 0) rangeOfFirstMatchInString:@"ab" options:NSMatchingAnchored range:NSMakeRange(0, 2)]));
    NSTextCheckingResult *found = [expression(@"(?<two>b)(c)?", 0) firstMatchInString:@"ab" options:0 range:NSMakeRange(0, 2)];
    say(@"%@ %@ %@", ranges(found), NSStringFromRange([found rangeWithName:@"two"]), ranges([found resultByAdjustingRangesWithOffset:3]));
    SAYS("1+1 0\n2+1 0\n1 0\n{9223372036854775807, 0}\n1+1 1+1 - {1, 1} 4+1 4+1 -", told());
}
