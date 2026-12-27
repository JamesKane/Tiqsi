/* SPDX-License-Identifier: BSD-2-Clause */
/* CFStringTokenizer, over the breaker that words and sentences have (docs/lld/locale-seam.md §7). */
#include <CoreFoundation/CFStringTokenizer.h>
#import <Foundation/NSObject.h>

#include <stdlib.h>
#include <string.h>

#include "TqLocale.h"
#include "TqRuntime.h"

typedef struct {
    TqInstance base;
    CFStringRef string;
    CFRange range;
    UniChar *units; /* of the range */
    TqLocale *locale;
    CFOptionFlags unit;
    TqBreaker *breaker; /* none for paragraphs */
    CFIndex next;       /* in the range, where to look on */
    CFRange token;      /* in the range; at kCFNotFound if there is none */
} Tokenizer;

@interface TqStringTokenizer : NSObject
@end
TQ_DECLARE_CLASS(TqStringTokenizer);

static Tokenizer *of(CFStringTokenizerRef tokenizer) { return (Tokenizer *)(void *)tokenizer; }

static void end_text(Tokenizer *tokenizer) {
    TqBreakerClose(tokenizer->breaker);
    free(tokenizer->units);
    if (tokenizer->string)
        CFRelease(tokenizer->string);
}

CFTypeID CFStringTokenizerGetTypeID(void) { return TqTypeStringTokenizer; }

CFStringTokenizerRef CFStringTokenizerCreate(CFAllocatorRef allocator, CFStringRef string, CFRange range, CFOptionFlags options, CFLocaleRef locale) {
    Tokenizer *tokenizer = TqCreate(allocator, TQ_CLASS_ADDRESS(TqStringTokenizer), TqTypeStringTokenizer, sizeof *tokenizer);
    if (!tokenizer)
        return NULL;
    tokenizer->unit = options & 0xFF;
    tokenizer->locale = locale ? TqLocaleOf(locale) : TqLocaleCurrent();
    CFStringTokenizerSetString((CFStringTokenizerRef)(void *)tokenizer, string, range);
    return (CFStringTokenizerRef)(void *)tokenizer;
}

void CFStringTokenizerSetString(CFStringTokenizerRef opaque, CFStringRef string, CFRange range) {
    Tokenizer *tokenizer = of(opaque);
    CFStringRef copy = CFStringCreateCopy(NULL, string);
    end_text(tokenizer);
    tokenizer->string = copy;
    tokenizer->range = TqClampRange(range, CFStringGetLength(copy));
    tokenizer->units = malloc((size_t)tokenizer->range.length * sizeof(UniChar) + 1);
    if (!tokenizer->units)
        TqFail("no memory for a text of %ld units", (long)tokenizer->range.length);
    CFStringGetCharacters(copy, tokenizer->range, tokenizer->units);
    TqBreakKind kind = tokenizer->unit == kCFStringTokenizerUnitSentence ? TqBreakSentences
                     : tokenizer->unit == kCFStringTokenizerUnitLineBreak ? TqBreakLines : TqBreakWords;
    tokenizer->breaker = tokenizer->unit == kCFStringTokenizerUnitParagraph
                             ? NULL : TqBreakerOpen(TqLocaleName(tokenizer->locale), kind, tokenizer->units, tokenizer->range.length);
    tokenizer->next = 0;
    tokenizer->token = CFRangeMake(kCFNotFound, 0);
}

static bool is_ideograph(UniChar unit) { return (unit >= 0x3400 && unit <= 0x9FFF) || (unit >= 0xF900 && unit <= 0xFAFF) || (unit >= 0xD840 && unit <= 0xD88F); }

/* The piece from start on, and its type; 0 if it is none of those that are wanted. */
static CFStringTokenizerTokenType piece(Tokenizer *tokenizer, CFIndex start, CFIndex *end) {
    CFIndex length = tokenizer->range.length;
    CFStringTokenizerTokenType type = kCFStringTokenizerTokenNormal;
    if (tokenizer->breaker) {
        *end = TqBreakAfter(tokenizer->breaker, start);
    } else {
        CFIndex after;
        CFStringGetParagraphBounds(tokenizer->string, CFRangeMake(tokenizer->range.location + start, 0), NULL, &after, NULL);
        *end = after - tokenizer->range.location;
    }
    if (*end <= start || *end > length)
        *end = length;
    bool words = tokenizer->unit == kCFStringTokenizerUnitWord, pieces = tokenizer->unit == kCFStringTokenizerUnitWordBoundary;
    if (!words && !pieces)
        return type;
    if (!tokenizer->breaker || !TqBreakIsWord(tokenizer->breaker))
        return words ? kCFStringTokenizerTokenNone : type | kCFStringTokenizerTokenHasNonLettersMask;
    for (CFIndex i = start; i < *end; i++) {
        UniChar unit = tokenizer->units[i];
        if (unit >= '0' && unit <= '9')
            type |= kCFStringTokenizerTokenHasHasNumbersMask | (words ? kCFStringTokenizerTokenHasSubTokensMask : 0);
        if (is_ideograph(unit))
            type |= kCFStringTokenizerTokenIsCJWordMask;
    }
    return type;
}

CFStringTokenizerTokenType CFStringTokenizerAdvanceToNextToken(CFStringTokenizerRef opaque) {
    Tokenizer *tokenizer = of(opaque);
    while (tokenizer->next < tokenizer->range.length) {
        CFIndex start = tokenizer->next, end;
        CFStringTokenizerTokenType type = piece(tokenizer, start, &end);
        tokenizer->next = end;
        if (type) {
            tokenizer->token = CFRangeMake(start, end - start);
            return type;
        }
    }
    tokenizer->token = CFRangeMake(kCFNotFound, 0);
    return kCFStringTokenizerTokenNone;
}

CFStringTokenizerTokenType CFStringTokenizerGoToTokenAtIndex(CFStringTokenizerRef opaque, CFIndex index) {
    Tokenizer *tokenizer = of(opaque);
    tokenizer->token = CFRangeMake(kCFNotFound, 0);
    index -= tokenizer->range.location;
    if (index < 0 || index >= tokenizer->range.length)
        return kCFStringTokenizerTokenNone;
    CFIndex start = index, end;
    if (tokenizer->breaker) {
        start = TqBreakAt(tokenizer->breaker, index);
    } else {
        CFStringGetParagraphBounds(tokenizer->string, CFRangeMake(tokenizer->range.location + index, 0), &start, NULL, NULL);
        start -= tokenizer->range.location;
    }
    if (start < 0)
        start = 0;
    CFStringTokenizerTokenType type = piece(tokenizer, start, &end);
    tokenizer->next = end;
    if (type)
        tokenizer->token = CFRangeMake(start, end - start);
    return type;
}

CFRange CFStringTokenizerGetCurrentTokenRange(CFStringTokenizerRef opaque) {
    const Tokenizer *tokenizer = of(opaque);
    if (tokenizer->token.location == kCFNotFound)
        return tokenizer->token;
    return CFRangeMake(tokenizer->range.location + tokenizer->token.location, tokenizer->token.length);
}

/* In Latin letters, if the token is of a script that has one way to write them. */
CFTypeRef CFStringTokenizerCopyCurrentTokenAttribute(CFStringTokenizerRef opaque, CFOptionFlags attribute) {
    const Tokenizer *tokenizer = of(opaque);
    if (attribute != kCFStringTokenizerAttributeLatinTranscription || tokenizer->token.location == kCFNotFound)
        return NULL;
    CFRange token = tokenizer->token;
    for (CFIndex i = 0; i < token.length; i++)
        if (is_ideograph(tokenizer->units[token.location + i]))
            return NULL;
    CFMutableStringRef text = CFStringCreateMutable(NULL, 0);
    CFStringAppendCharacters(text, tokenizer->units + token.location, token.length);
    if (CFStringTransform(text, NULL, kCFStringTransformToLatin, false))
        return text;
    CFRelease(text);
    return NULL;
}

CFIndex CFStringTokenizerGetCurrentSubTokens(CFStringTokenizerRef opaque, CFRange *ranges, CFIndex most, CFMutableArrayRef derived) {
    CFRange token = CFStringTokenizerGetCurrentTokenRange(opaque);
    if (token.location == kCFNotFound || most < 1)
        return 0;
    if (ranges)
        *ranges = token;
    if (derived) {
        CFStringRef text = CFStringCreateWithSubstring(NULL, of(opaque)->string, token);
        CFArrayAppendValue(derived, text);
        CFRelease(text);
    }
    return 1;
}

/* By the script alone: the first letter of one that a single language writes. */
CFStringRef CFStringTokenizerCopyBestStringLanguage(CFStringRef string, CFRange range) {
    range = TqClampRange(range, CFStringGetLength(string));
    TqReader reader;
    TqReaderOpen(&reader, string);
    bool ideographs = false;
    for (CFIndex i = range.location; i < range.location + range.length; i++) {
        static const struct { UniChar first, last; CFStringRef language; } scripts[] = {
            {0x0370, 0x03FF, CFSTR("el")}, {0x0530, 0x058F, CFSTR("hy")}, {0x0590, 0x05FF, CFSTR("he")}, {0x0E00, 0x0E7F, CFSTR("th")},
            {0x0E80, 0x0EFF, CFSTR("lo")}, {0x10A0, 0x10FF, CFSTR("ka")}, {0x1100, 0x11FF, CFSTR("ko")}, {0x1780, 0x17FF, CFSTR("km")},
            {0x1F00, 0x1FFF, CFSTR("el")}, {0x3041, 0x30FF, CFSTR("ja")}, {0xAC00, 0xD7A3, CFSTR("ko")}};
        UniChar unit = TqRead(&reader, i);
        for (size_t s = 0; s < sizeof scripts / sizeof *scripts; s++)
            if (unit >= scripts[s].first && unit <= scripts[s].last)
                return CFRetain(scripts[s].language);
        ideographs |= is_ideograph(unit);
    }
    return ideographs ? CFSTR("zh-Hans") : NULL;
}

@implementation TqStringTokenizer
- (CFTypeID)tq_typeID { return TqTypeStringTokenizer; }
- (void)dealloc {
    end_text((Tokenizer *)self);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end
