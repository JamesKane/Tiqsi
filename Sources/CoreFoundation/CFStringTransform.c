/* SPDX-License-Identifier: BSD-2-Clause */
/* CFStringTransform and its names (docs/lld/locale-seam.md §8), and hyphens, of which nothing is known. */
#include "TqLocale.h"

#define NAME(WHICH) const CFStringRef kCFStringTransform##WHICH = CFSTR(")kCFStringTransform" #WHICH)
NAME(StripCombiningMarks);
NAME(ToLatin);
NAME(FullwidthHalfwidth);
NAME(LatinKatakana);
NAME(LatinHiragana);
NAME(HiraganaKatakana);
NAME(MandarinLatin);
NAME(LatinHangul);
NAME(LatinArabic);
NAME(LatinHebrew);
NAME(LatinThai);
NAME(LatinCyrillic);
NAME(LatinGreek);
NAME(ToXMLHex);
NAME(ToUnicodeName);
NAME(StripDiacritics);

Boolean CFStringTransform(CFMutableStringRef string, CFRange *range, CFStringRef transform, Boolean reverse) {
    const struct { CFStringRef name, known; } names[] = {
        {kCFStringTransformStripCombiningMarks, CFSTR("NFD; [:Mn:] Remove; NFC")},
        {kCFStringTransformStripDiacritics, CFSTR("NFD; [[:Mn:]-[\\u3099\\u309A]] Remove; NFC")},
        {kCFStringTransformToLatin, CFSTR("Any-Latin")},
        {kCFStringTransformFullwidthHalfwidth, CFSTR("Fullwidth-Halfwidth")},
        {kCFStringTransformLatinKatakana, CFSTR("Latin-Katakana")},
        {kCFStringTransformLatinHiragana, CFSTR("Latin-Hiragana")},
        {kCFStringTransformHiraganaKatakana, CFSTR("Hiragana-Katakana")},
        {kCFStringTransformMandarinLatin, CFSTR("Han-Latin")},
        {kCFStringTransformLatinHangul, CFSTR("Latin-Hangul")},
        {kCFStringTransformLatinArabic, CFSTR("Latin-Arabic")},
        {kCFStringTransformLatinHebrew, CFSTR("Latin-Hebrew")},
        {kCFStringTransformLatinThai, CFSTR("Latin-Thai")},
        {kCFStringTransformLatinCyrillic, CFSTR("Latin-Cyrillic")},
        {kCFStringTransformLatinGreek, CFSTR("Latin-Greek")},
        /* What is plain ASCII stays, and is no filter for the way back. */
        {kCFStringTransformToXMLHex, reverse ? CFSTR("Any-Hex/XML") : CFSTR("[^\\u0020-\\u007E] Any-Hex/XML")},
        {kCFStringTransformToUnicodeName, reverse ? CFSTR("Any-Name") : CFSTR("[^\\u0020-\\u007E] Any-Name")}};
    if (!transform)
        return false;
    for (size_t i = 0; i < sizeof names / sizeof *names; i++)
        if (CFEqual(transform, names[i].name)) {
            if (i < 2 && reverse) /* what was taken away does not come back */
                return true;
            transform = names[i].known;
            break;
        }
    CFRange all = {0, CFStringGetLength(string)};
    return TqDataTransform(transform, reverse, string, range ? range : &all);
}

Boolean CFStringIsHyphenationAvailableForLocale(CFLocaleRef locale) {
    (void)locale;
    return false;
}
CFIndex CFStringGetHyphenationLocationBeforeIndex(CFStringRef string, CFIndex location, CFRange limits, CFOptionFlags options, CFLocaleRef locale,
                                                  UTF32Char *character) {
    (void)string, (void)location, (void)limits, (void)options, (void)locale, (void)character;
    return kCFNotFound;
}
