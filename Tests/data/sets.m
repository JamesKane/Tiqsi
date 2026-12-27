/* SPDX-License-Identifier: BSD-2-Clause */
/* NSCharacterSet and CFCharacterSet. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <string.h>

TEST(members, "-[NSCharacterSet longCharacterIsMember:]") {
    static const struct { CFCharacterSetPredefinedSet set; const char *in, *out; } rows[] = {
        {kCFCharacterSetControl, "\x01\xC2\xAD", " a"}, {kCFCharacterSetWhitespace, " \t\xC2\xA0\xE3\x80\x80", "\n\ra"},
        {kCFCharacterSetWhitespaceAndNewline, " \t\n\r\xC2\x85\xE2\x80\xA8", "a_"}, {kCFCharacterSetDecimalDigit, "09\xD9\xA0", "a\xC2\xB2"},
        {kCFCharacterSetLetter, "aZ\xC3\xA9\xCC\x81\xE4\xB8\x80", "0_ "}, {kCFCharacterSetLowercaseLetter, "a\xC3\x9F", "A0"},
        {kCFCharacterSetUppercaseLetter, "A\xC3\x89\xC7\x85", "a0"}, {kCFCharacterSetNonBase, "\xCC\x81", "a"},
        {kCFCharacterSetDecomposable, "\xC3\xA9\xEA\xB0\x80", "a"}, {kCFCharacterSetAlphaNumeric, "a0\xC2\xB2", "_ "},
        {kCFCharacterSetPunctuation, "!_(\xC2\xAB", "a+$"}, {kCFCharacterSetCapitalizedLetter, "\xC7\x85", "A"},
        {kCFCharacterSetSymbol, "+$^\xC2\xA9", "!a"}, {kCFCharacterSetNewline, "\n\r\xC2\x85\xE2\x80\xA8", " \t"},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++)
        for (int inside = 0; inside < 2; inside++) {
            NSString *text = [NSString stringWithUTF8String:inside ? rows[i].in : rows[i].out];
            for (NSUInteger c = 0; c < [text length]; c++) {
                tq_note("set %ld, U+%04X", (long)rows[i].set, [text characterAtIndex:c]);
                NSCharacterSet *set = (NSCharacterSet *)CFCharacterSetGetPredefined(rows[i].set);
                EXPECT_INT([set characterIsMember:[text characterAtIndex:c]], inside);
                EXPECT_INT([[set invertedSet] characterIsMember:[text characterAtIndex:c]], !inside);
                EXPECT_INT(CFCharacterSetIsLongCharacterMember((CFCharacterSetRef)set, [text characterAtIndex:c]), inside);
            }
        }
    EXPECT([[NSCharacterSet letterCharacterSet] longCharacterIsMember:0x10400]);
    EXPECT([[NSCharacterSet illegalCharacterSet] characterIsMember:0xFFFF]);
}

TEST(made, "+[NSCharacterSet characterSetWithCharactersInString:]") {
    NSCharacterSet *set = [NSCharacterSet characterSetWithCharactersInString:@"ab\U0001F600"];
    EXPECT([set characterIsMember:'a']);
    EXPECT(![set characterIsMember:'c']);
    EXPECT([set longCharacterIsMember:0x1F600]);
    EXPECT(![set characterIsMember:0xD83D]);
    EXPECT([set hasMemberInPlane:0]);
    EXPECT([set hasMemberInPlane:1]);
    EXPECT(![set hasMemberInPlane:2]);
    EXPECT([set isEqual:[NSCharacterSet characterSetWithCharactersInString:@"\U0001F600ba"]]);
    EXPECT_UINT([set hash], [[NSCharacterSet characterSetWithCharactersInString:@"\U0001F600ba"] hash]);
    EXPECT(![set isEqual:[NSCharacterSet characterSetWithRange:NSMakeRange('a', 2)]]);
    EXPECT([set isSupersetOfSet:[NSCharacterSet characterSetWithRange:NSMakeRange('a', 2)]]);
    EXPECT(![set isSupersetOfSet:[NSCharacterSet characterSetWithRange:NSMakeRange('a', 3)]]);
    EXPECT_UINT(CFGetTypeID((CFTypeRef)set), CFCharacterSetGetTypeID());
    EXPECT([[[set copy] autorelease] isEqual:set]);
}

TEST(bitmaps, "-[NSCharacterSet bitmapRepresentation]") {
    NSCharacterSet *set = [NSCharacterSet characterSetWithCharactersInString:@"a\U0001F600"];
    NSData *bits = [set bitmapRepresentation];
    REQUIRE([bits length] == 8192 + 8193);
    const unsigned char *bytes = [bits bytes];
    EXPECT_UINT(bytes['a' >> 3], 1 << ('a' & 7));
    EXPECT_UINT(bytes[8192], 1);
    EXPECT_UINT(bytes[8193 + (0xF600 >> 3)], 1);
    EXPECT([[NSCharacterSet characterSetWithBitmapRepresentation:bits] isEqual:set]);
    EXPECT_UINT([[[NSCharacterSet characterSetWithRange:NSMakeRange('a', 1)] bitmapRepresentation] length], 8192);
}

TEST(changed, "-[NSMutableCharacterSet addCharactersInRange:]") {
    NSMutableCharacterSet *set = [[[NSMutableCharacterSet alloc] init] autorelease];
    EXPECT(![set characterIsMember:'a']);
    [set addCharactersInRange:NSMakeRange('a', 26)];
    [set removeCharactersInString:@"xyz"];
    [set addCharactersInString:@"\U0001F600!"];
    EXPECT([set characterIsMember:'w']);
    EXPECT(![set characterIsMember:'x']);
    NSCharacterSet *kept = [[set copy] autorelease];
    [set formIntersectionWithCharacterSet:[NSCharacterSet letterCharacterSet]];
    EXPECT(![set characterIsMember:'!']);
    EXPECT(![set longCharacterIsMember:0x1F600]);
    EXPECT([kept characterIsMember:'!']);
    [set formUnionWithCharacterSet:[NSCharacterSet decimalDigitCharacterSet]];
    EXPECT([set characterIsMember:'5']);
    [set invert];
    EXPECT(![set characterIsMember:'5']);
    EXPECT([set characterIsMember:'!']);
    [set removeCharactersInRange:NSMakeRange('!', 1)];
    EXPECT(![set characterIsMember:'!']);
    EXPECT([set characterIsMember:'#']);
    NSMutableCharacterSet *letters = [[[NSCharacterSet letterCharacterSet] mutableCopy] autorelease];
    [letters addCharactersInString:@"_"];
    EXPECT([letters characterIsMember:'_'] && [letters characterIsMember:'q'] && ![letters characterIsMember:'5']);
}

TEST(core, "CFCharacterSetCreateMutable") {
    CFMutableCharacterSetRef set = CFCharacterSetCreateMutable(NULL);
    CFCharacterSetAddCharactersInRange(set, CFRangeMake('a', 3));
    CFCharacterSetAddCharactersInString(set, CFSTR("xy"));
    CFCharacterSetUnion(set, CFCharacterSetGetPredefined(kCFCharacterSetDecimalDigit));
    EXPECT(CFCharacterSetIsCharacterMember(set, 'c'));
    EXPECT(CFCharacterSetIsLongCharacterMember(set, '7'));
    EXPECT(!CFCharacterSetIsLongCharacterMember(set, 'z'));
    CFDataRef bits = CFCharacterSetCreateBitmapRepresentation(NULL, set);
    CFCharacterSetRef back = CFCharacterSetCreateWithBitmapRepresentation(NULL, bits);
    EXPECT(CFCharacterSetIsCharacterMember(back, 'y') && !CFCharacterSetIsCharacterMember(back, 'z'));
    CFCharacterSetRef range = CFCharacterSetCreateWithCharactersInRange(NULL, CFRangeMake('a', 2));
    EXPECT(CFCharacterSetIsSupersetOfSet(set, range));
    CFCharacterSetRemoveCharactersInRange(set, CFRangeMake('a', 1));
    EXPECT(!CFCharacterSetIsSupersetOfSet(set, range));
    CFCharacterSetRef other = CFCharacterSetCreateInvertedSet(NULL, range);
    EXPECT(!CFCharacterSetIsCharacterMember(other, 'a') && CFCharacterSetIsCharacterMember(other, 'c'));
    CFRelease(other);
    CFRelease(range);
    CFRelease(back);
    CFRelease(bits);
    CFRelease(set);
}

TEST(url_parts, "+[NSCharacterSet URLQueryAllowedCharacterSet]") {
#define COMMON "!$&'()*+,-.0123456789;=ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz~"
    const struct { NSCharacterSet *set; const char *members; } rows[] = {
        {[NSCharacterSet URLUserAllowedCharacterSet], COMMON}, {[NSCharacterSet URLPasswordAllowedCharacterSet], COMMON},
        {[NSCharacterSet URLHostAllowedCharacterSet], COMMON ":[]"}, {[NSCharacterSet URLPathAllowedCharacterSet], COMMON "/:@"},
        {[NSCharacterSet URLQueryAllowedCharacterSet], COMMON "/:?@"}, {[NSCharacterSet URLFragmentAllowedCharacterSet], COMMON "/:?@"},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++)
        for (int c = 1; c < 256; c++) {
            if ([rows[i].set characterIsMember:(unichar)c] != (c < 128 && strchr(rows[i].members, c) != NULL)) {
                tq_note("set %zu, character %d", i, c);
                EXPECT(false);
            }
        }
}
