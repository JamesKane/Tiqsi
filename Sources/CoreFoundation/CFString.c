/* SPDX-License-Identifier: BSD-2-Clause */
/* The functions of CFString, over those of TqText.h (docs/lld/string-storage.md). */
#include <stdio.h>
#include <stdlib.h>

#include "TqRuntime.h"
#include "TqLocale.h"

CFTypeID CFStringGetTypeID(void) {
    return TqTypeString;
}

static void check(CFStringRef string, CFRange range, const char *function) {
    CFIndex length = CFStringGetLength(string);
    if (range.location < 0 || range.length < 0 || range.location > length || range.length > length - range.location)
        TqFail("%s(): the range %ld, %ld of a string of length %ld", function, range.location, range.length, length);
}

/* ---- Making */

CFStringRef CFStringCreateWithBytes(CFAllocatorRef allocator, const uint8_t *bytes, CFIndex size,
                                    CFStringEncoding encoding, Boolean external) {
    return TqDecode(allocator, bytes, size, encoding, external ? TqMarkIsObeyed : TqMarkIsText);
}

CFStringRef CFStringCreateWithCString(CFAllocatorRef allocator, const char *string, CFStringEncoding encoding) {
    if (!string)
        return NULL;
    CFIndex size = 0;
    if (TqEncodingExtendsASCII(encoding)) {
        size = (CFIndex)strlen(string);
    } else {
        int width = encoding == kCFStringEncodingUTF16 || encoding == kCFStringEncodingUTF16BE || encoding == kCFStringEncodingUTF16LE ? 2 : 4;
        while (memcmp(string + size, "\0\0\0", (size_t)width))
            size += width;
    }
    return TqDecode(allocator, (const uint8_t *)string, size, encoding, TqMarkIsText);
}

CFStringRef CFStringCreateWithCharacters(CFAllocatorRef allocator, const UniChar *characters, CFIndex length) {
    return TqStringCreateUnits(allocator, characters, length);
}

CFStringRef CFStringCreateWithBytesNoCopy(CFAllocatorRef allocator, const uint8_t *bytes, CFIndex size,
                                          CFStringEncoding encoding, Boolean external, CFAllocatorRef deallocator) {
    TqDeallocator end = {.allocator = deallocator};
    bool ascii = TqEncodingExtendsASCII(encoding);
    for (CFIndex i = 0; ascii && i < size; i++)
        ascii = bytes[i] < 0x80;
    if (ascii)
        return TqStringCreateOuter(allocator, bytes, size, false, end);
    CFStringRef string = CFStringCreateWithBytes(allocator, bytes, size, encoding, external);
    if (string)
        TqDeallocate(deallocator, (void *)(uintptr_t)bytes);
    return string;
}

CFStringRef CFStringCreateWithCStringNoCopy(CFAllocatorRef allocator, const char *string, CFStringEncoding encoding,
                                            CFAllocatorRef deallocator) {
    if (!string)
        return NULL;
    if (TqEncodingExtendsASCII(encoding))
        return CFStringCreateWithBytesNoCopy(allocator, (const uint8_t *)string, (CFIndex)strlen(string), encoding,
                                             false, deallocator);
    CFStringRef made = CFStringCreateWithCString(allocator, string, encoding);
    if (made)
        TqDeallocate(deallocator, (void *)(uintptr_t)string);
    return made;
}

CFStringRef CFStringCreateWithCharactersNoCopy(CFAllocatorRef allocator, const UniChar *characters, CFIndex length,
                                               CFAllocatorRef deallocator) {
    return TqStringCreateOuter(allocator, characters, length, true, (TqDeallocator){.allocator = deallocator});
}

CFStringRef CFStringCreateWithSubstring(CFAllocatorRef allocator, CFStringRef string, CFRange range) {
    check(string, range, __func__);
    TqReader reader;
    TqReaderOpen(&reader, string);
    return TqStringCreateRange(allocator, &reader, range);
}

CFStringRef CFStringCreateCopy(CFAllocatorRef allocator, CFStringRef string) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    if (reader.ours && !TqIsMutableString(string) && TqAllocatorIsStatic(allocator))
        return CFRetain(string);
    return TqStringCreateRange(allocator, &reader, CFRangeMake(0, reader.length));
}

CFStringRef CFStringCreateWithFormatAndArguments(CFAllocatorRef allocator, CFTypeRef options, CFStringRef format,
                                                 va_list arguments) {
    (void)options;
    return TqCreateWithFormat(allocator, &TqPlainDescriptions, format, arguments);
}

CFStringRef CFStringCreateWithFormat(CFAllocatorRef allocator, CFTypeRef options, CFStringRef format, ...) {
    va_list arguments;
    va_start(arguments, format);
    CFStringRef string = CFStringCreateWithFormatAndArguments(allocator, options, format, arguments);
    va_end(arguments);
    return string;
}

CFStringRef CFStringCreateFromExternalRepresentation(CFAllocatorRef allocator, CFDataRef data, CFStringEncoding encoding) {
    return TqDecode(allocator, CFDataGetBytePtr(data), CFDataGetLength(data), encoding, TqMarkIsObeyed);
}

CFDataRef CFStringCreateExternalRepresentation(CFAllocatorRef allocator, CFStringRef string, CFStringEncoding encoding,
                                               uint8_t loss) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    CFRange all = {0, reader.length};
    uint8_t mark[4];
    int before = TqByteOrderMarkOf(encoding, mark);
    TqConversion counted = TqEncode(&reader, all, encoding, loss ? TqLossByte : TqLossNone, loss, NULL, 0);
    if (counted.end != TqConverted)
        return NULL;
    CFMutableDataRef data = CFDataCreateMutable(allocator, 0);
    CFDataSetLength(data, before + counted.written);
    uint8_t *bytes = CFDataGetMutableBytePtr(data);
    memcpy(bytes, mark, (size_t)before);
    TqEncode(&reader, all, encoding, loss ? TqLossByte : TqLossNone, loss, bytes + before, counted.written);
    return data;
}

CFStringRef CFStringCreateWithFileSystemRepresentation(CFAllocatorRef allocator, const char *path) {
    return CFStringCreateWithCString(allocator, path, kCFStringEncodingUTF8);
}

CFMutableStringRef CFStringCreateMutable(CFAllocatorRef allocator, CFIndex most) {
    (void)most; /* no limit, as on a Mac */
    return TqMutableStringCreate(allocator, 0);
}

CFMutableStringRef CFStringCreateMutableCopy(CFAllocatorRef allocator, CFIndex most, CFStringRef string) {
    CFMutableStringRef copy = CFStringCreateMutable(allocator, most);
    if (copy)
        TqMutableStringReplace(copy, CFRangeMake(0, 0), string);
    return copy;
}

/* ---- Reading */

CFIndex CFStringGetLength(CFStringRef string) {
    TqCharacters characters;
    return TqStringGetCharacters(string, &characters) ? characters.length : TqSendLength(string);
}

UniChar CFStringGetCharacterAtIndex(CFStringRef string, CFIndex index) {
    TqCharacters characters;
    if (!TqStringGetCharacters(string, &characters))
        return TqSendCharacterAtIndex(string, index);
    if (index < 0 || index >= characters.length)
        TqFail("CFStringGetCharacterAtIndex(): index %ld of a string of length %ld", index, characters.length);
    return TqCharacterAt(&characters, index);
}

void CFStringGetCharacters(CFStringRef string, CFRange range, UniChar *buffer) {
    check(string, range, __func__);
    TqReader reader;
    TqReaderOpen(&reader, string);
    TqReadUnits(&reader, range, buffer);
}

CFIndex CFStringGetBytes(CFStringRef string, CFRange range, CFStringEncoding encoding, uint8_t loss, Boolean external,
                         uint8_t *buffer, CFIndex size, CFIndex *used) {
    check(string, range, __func__);
    TqReader reader;
    TqReaderOpen(&reader, string);
    uint8_t mark[4];
    int before = external ? TqByteOrderMarkOf(encoding, mark) : 0;
    if (size == 0) /* it is asked how much there would be, as on a Mac */
        buffer = NULL;
    if (buffer) {
        if (size < before) {
            if (used)
                *used = 0;
            return 0;
        }
        memcpy(buffer, mark, (size_t)before);
    }
    TqConversion done = TqEncode(&reader, range, encoding, loss ? TqLossByte : TqLossNone, loss,
                                 buffer ? buffer + before : NULL, size - before);
    if (used)
        *used = before + done.written;
    return done.read;
}

Boolean CFStringGetCString(CFStringRef string, char *buffer, CFIndex size, CFStringEncoding encoding) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    int zero = TqEncodingExtendsASCII(encoding) ? 1 : (int)CFStringGetMaximumSizeForEncoding(1, encoding);
    if (size < zero)
        return false;
    TqConversion done = TqEncode(&reader, CFRangeMake(0, reader.length), encoding, TqLossNone, 0, (uint8_t *)buffer,
                                 size - zero);
    if (done.end != TqConverted) {
        buffer[0] = 0;
        return false;
    }
    memset(buffer + done.written, 0, (size_t)zero);
    return true;
}

/* A string whose bytes end with a zero. */
TQ_DECLARE_CLASS(TqMutableString);
TQ_DECLARE_CLASS(TqOuterString);
#if TQ_HAS_PACKED_STRINGS
TQ_DECLARE_CLASS(TqPackedString);
#endif

const char *CFStringGetCStringPtr(CFStringRef string, CFStringEncoding encoding) {
    TqCharacters characters;
#if TQ_HAS_PACKED_STRINGS
    if (TQ_IS(string, TqPackedString))
        return NULL;
#endif
    if (TQ_IS(string, TqMutableString) || TQ_IS(string, TqOuterString) || !TqEncodingExtendsASCII(encoding)
        || !TqStringGetCharacters(string, &characters))
        return NULL;
    return (const char *)characters.bytes;
}

const UniChar *CFStringGetCharactersPtr(CFStringRef string) {
    TqCharacters characters;
    return TqStringGetCharacters(string, &characters) ? characters.units : NULL;
}

Boolean CFStringGetFileSystemRepresentation(CFStringRef string, char *buffer, CFIndex size) {
#ifdef __APPLE__
    TqReader reader;
    TqReaderOpen(&reader, string);
    TQ_UNITS(text);
    TqNormalize(&text, &reader, TqFormPath);
    CFStringRef decomposed = TqStringCreateText(NULL, &text);
    Boolean done = CFStringGetCString(decomposed, buffer, size, kCFStringEncodingUTF8);
    CFRelease(decomposed);
    return done;
#else
    return CFStringGetCString(string, buffer, size, kCFStringEncodingUTF8);
#endif
}

CFIndex CFStringGetMaximumSizeOfFileSystemRepresentation(CFStringRef string) {
#ifdef __APPLE__
    return CFStringGetLength(string) * 3 * 3 + 1; /* the longest decomposition in UTF-8 */
#else
    return CFStringGetLength(string) * 3 + 1;
#endif
}

static bool converts(CFStringRef string, CFStringEncoding encoding) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    return TqEncode(&reader, CFRangeMake(0, reader.length), encoding, TqLossNone, 0, NULL, 0).end == TqConverted;
}

CFStringEncoding CFStringGetSmallestEncoding(CFStringRef string) {
    return converts(string, kCFStringEncodingASCII) ? kCFStringEncodingASCII
         : converts(string, kCFStringEncodingMacRoman) ? kCFStringEncodingMacRoman : kCFStringEncodingUTF16;
}

CFStringEncoding CFStringGetFastestEncoding(CFStringRef string) {
    TqCharacters characters;
    if (TqStringGetCharacters(string, &characters))
        return characters.bytes ? kCFStringEncodingASCII : kCFStringEncodingUTF16;
    return kCFStringEncodingUTF16;
}

int32_t CFStringGetIntValue(CFStringRef string) {
    return (int32_t)TqStringInteger(string, INT32_MIN, INT32_MAX);
}

double CFStringGetDoubleValue(CFStringRef string) {
    return TqStringDouble(string);
}

/* ---- Comparing and searching. These are literal unless told otherwise. */

static CFOptionFlags options_of(CFStringCompareFlags flags) {
    CFOptionFlags options = flags & ~(CFOptionFlags)(kCFCompareNonliteral | kCFCompareLocalized);
    return flags & kCFCompareNonliteral ? options : options | TqLiteral;
}

/* The locale counts if the flag asks for it; no locale is then the current one. */
static TqLocale *locale_of(CFStringCompareFlags flags, CFLocaleRef locale) {
    return !(flags & kCFCompareLocalized) ? NULL : locale ? TqLocaleOf(locale) : TqLocaleCurrent();
}

CFComparisonResult CFStringCompareWithOptionsAndLocale(CFStringRef a, CFStringRef b, CFRange range, CFStringCompareFlags flags,
                                                       CFLocaleRef locale) {
    return TqCompareInLocale(a, TqClampRange(range, CFStringGetLength(a)), b, options_of(flags), locale_of(flags, locale));
}

CFComparisonResult CFStringCompareWithOptions(CFStringRef a, CFStringRef b, CFRange range, CFStringCompareFlags flags) {
    return CFStringCompareWithOptionsAndLocale(a, b, range, flags, NULL);
}

CFComparisonResult CFStringCompare(CFStringRef a, CFStringRef b, CFStringCompareFlags flags) {
    return CFStringCompareWithOptionsAndLocale(a, b, CFRangeMake(0, CFStringGetLength(a)), flags, NULL);
}

Boolean CFStringFindWithOptions(CFStringRef string, CFStringRef wanted, CFRange range, CFStringCompareFlags flags,
                                CFRange *result) {
    return CFStringFindWithOptionsAndLocale(string, wanted, range, flags, NULL, result);
}

Boolean CFStringFindWithOptionsAndLocale(CFStringRef string, CFStringRef wanted, CFRange range, CFStringCompareFlags flags,
                                         CFLocaleRef locale, CFRange *result) {
    check(string, range, __func__);
    CFRange found = TqStringFind(string, wanted, range, TqOptionsInLocale(options_of(flags), locale_of(flags, locale)));
    if (found.location == kCFNotFound)
        return false;
    if (result)
        *result = found;
    return true;
}

CFRange CFStringFind(CFStringRef string, CFStringRef wanted, CFStringCompareFlags flags) {
    return TqStringFind(string, wanted, CFRangeMake(0, CFStringGetLength(string)), options_of(flags));
}

Boolean CFStringFindCharacterFromSet(CFStringRef string, CFCharacterSetRef set, CFRange range, CFStringCompareFlags flags,
                                     CFRange *result) {
    check(string, range, __func__);
    TqReader reader;
    TqReaderOpen(&reader, string);
    CFIndex end = range.location + range.length;
    int units;
    for (CFIndex step = 0; step < range.length; step++) {
        CFIndex index = flags & kCFCompareBackwards ? end - 1 - step : range.location + step;
        UniChar unit = TqRead(&reader, index);
        if (TqIsLow(unit) && index > range.location && TqIsHigh(TqRead(&reader, index - 1)))
            continue; /* it is looked at with the first half */
        uint32_t c = TqReadCharacter(&reader, index, end, &units);
        if (CFCharacterSetIsLongCharacterMember(set, c)) {
            if (result)
                *result = CFRangeMake(index, units);
            return true;
        }
        if (flags & kCFCompareAnchored)
            break;
    }
    return false;
}

Boolean CFStringHasPrefix(CFStringRef string, CFStringRef prefix) {
    return TqStringHasEnd(string, prefix, false);
}

Boolean CFStringHasSuffix(CFStringRef string, CFStringRef suffix) {
    return TqStringHasEnd(string, suffix, true);
}

CFRange CFStringGetRangeOfComposedCharactersAtIndex(CFStringRef string, CFIndex index) {
    check(string, CFRangeMake(index, 1), __func__);
    return TqClusterRange(string, index, true);
}

CFRange CFStringGetRangeOfCharacterClusterAtIndex(CFStringRef string, CFIndex index, CFIndex type) {
    if (index < 0 || index >= CFStringGetLength(string))
        return CFRangeMake(kCFNotFound, 0);
    if (type == 4) { /* what the delete key takes: one character */
        TqReader reader;
        TqReaderOpen(&reader, string);
        int units;
        if (index > 0 && TqIsLow(TqRead(&reader, index)) && TqIsHigh(TqRead(&reader, index - 1)))
            index--;
        TqReadCharacter(&reader, index, reader.length, &units);
        return CFRangeMake(index, units);
    }
    return TqClusterRange(string, index, type == 2);
}

/* ---- Lines. A paragraph does not end at U+0085 or U+2028. */

static bool ends_line(UniChar c, bool paragraph) {
    return c == '\n' || c == '\r' || c == 0x2029 || (!paragraph && (c == 0x85 || c == 0x2028));
}

static void bounds(CFStringRef string, CFRange range, bool paragraph, CFIndex *start, CFIndex *end, CFIndex *contents) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    CFIndex first = range.location;
    /* Between CR and LF is no end. */
    if (first > 0 && first < reader.length && TqRead(&reader, first) == '\n' && TqRead(&reader, first - 1) == '\r')
        first--;
    while (first > 0 && !ends_line(TqRead(&reader, first - 1), paragraph))
        first--;
    if (start)
        *start = first;
    if (!end && !contents)
        return;
    CFIndex last = range.location + (range.length ? range.length - 1 : 0);
    if (last < reader.length && last > 0 && TqRead(&reader, last) == '\n' && TqRead(&reader, last - 1) == '\r')
        last--;
    while (last < reader.length && !ends_line(TqRead(&reader, last), paragraph))
        last++;
    if (contents)
        *contents = last;
    if (last < reader.length)
        last += TqRead(&reader, last) == '\r' && last + 1 < reader.length && TqRead(&reader, last + 1) == '\n' ? 2 : 1;
    if (end)
        *end = last;
}

void CFStringGetLineBounds(CFStringRef string, CFRange range, CFIndex *start, CFIndex *end, CFIndex *contents) {
    check(string, range, __func__);
    bounds(string, range, false, start, end, contents);
}

void CFStringGetParagraphBounds(CFStringRef string, CFRange range, CFIndex *start, CFIndex *end, CFIndex *contents) {
    check(string, range, __func__);
    bounds(string, range, true, start, end, contents);
}

/* ---- Changing */

void CFStringReplace(CFMutableStringRef string, CFRange range, CFStringRef replacement) {
    check(string, range, __func__);
    TqStringReplace(string, range, replacement);
}

void CFStringAppend(CFMutableStringRef string, CFStringRef appended) {
    TqStringReplace(string, CFRangeMake(CFStringGetLength(string), 0), appended);
}

void CFStringInsert(CFMutableStringRef string, CFIndex index, CFStringRef inserted) {
    CFStringReplace(string, CFRangeMake(index, 0), inserted);
}

void CFStringDelete(CFMutableStringRef string, CFRange range) {
    CFStringReplace(string, range, CFSTR(""));
}

void CFStringReplaceAll(CFMutableStringRef string, CFStringRef replacement) {
    TqStringReplace(string, CFRangeMake(0, CFStringGetLength(string)), replacement);
}

static void append_and_release(CFMutableStringRef string, CFStringRef part) {
    if (part) {
        CFStringAppend(string, part);
        CFRelease(part);
    }
}

void CFStringAppendCharacters(CFMutableStringRef string, const UniChar *characters, CFIndex count) {
    append_and_release(string, TqStringCreateUnits(NULL, characters, count));
}

void CFStringAppendCString(CFMutableStringRef string, const char *characters, CFStringEncoding encoding) {
    append_and_release(string, CFStringCreateWithCString(NULL, characters, encoding));
}

void CFStringAppendFormatAndArguments(CFMutableStringRef string, CFTypeRef options, CFStringRef format, va_list arguments) {
    (void)options;
    TqFormat(string, format, &TqPlainDescriptions, arguments);
}

void CFStringAppendFormat(CFMutableStringRef string, CFTypeRef options, CFStringRef format, ...) {
    va_list arguments;
    va_start(arguments, format);
    CFStringAppendFormatAndArguments(string, options, format, arguments);
    va_end(arguments);
}

CFIndex CFStringFindAndReplace(CFMutableStringRef string, CFStringRef wanted, CFStringRef replacement, CFRange range,
                               CFStringCompareFlags flags) {
    check(string, range, __func__);
    return TqReplaceAll(string, wanted, replacement, range, options_of(flags));
}

/* ---- With arrays */

static const void *copy_range(CFAllocatorRef allocator, const void *range) {
    CFRange *copy = TqAllocate(allocator, sizeof *copy);
    if (copy)
        *copy = *(const CFRange *)range;
    return copy;
}
static void end_range(CFAllocatorRef allocator, const void *range) { TqDeallocate(allocator, (void *)(uintptr_t)range); }
static CFStringRef describe_range(const void *range) {
    const CFRange *it = range;
    return CFStringCreateWithFormat(NULL, NULL, CFSTR("{%ld, %ld}"), it->location, it->length);
}
static Boolean equal_ranges(const void *a, const void *b) { return memcmp(a, b, sizeof(CFRange)) == 0; }

CFArrayRef CFStringCreateArrayWithFindResults(CFAllocatorRef allocator, CFStringRef string, CFStringRef wanted, CFRange range,
                                              CFStringCompareFlags flags) {
    static const CFArrayCallBacks ranges = {0, copy_range, end_range, describe_range, equal_ranges};
    CFMutableArrayRef result = NULL;
    for (CFRange found; CFStringFindWithOptions(string, wanted, range, flags, &found) && found.length;) {
        if (!result)
            result = CFArrayCreateMutable(allocator, 0, &ranges);
        CFArrayAppendValue(result, &found);
        CFIndex end = range.location + range.length;
        if (flags & kCFCompareBackwards)
            range.length = found.location - range.location;
        else
            range = CFRangeMake(found.location + found.length, end - found.location - found.length);
    }
    return result;
}

CFArrayRef CFStringCreateArrayBySeparatingStrings(CFAllocatorRef allocator, CFStringRef string, CFStringRef separator) {
    CFMutableArrayRef parts = CFArrayCreateMutable(allocator, 0, &kCFTypeArrayCallBacks);
    CFRange left = {0, CFStringGetLength(string)}, found;
    bool more;
    do {
        more = CFStringFindWithOptions(string, separator, left, 0, &found) && found.length;
        CFIndex end = left.location + left.length, stop = more ? found.location : end;
        CFStringRef part = CFStringCreateWithSubstring(allocator, string, CFRangeMake(left.location, stop - left.location));
        CFArrayAppendValue(parts, part);
        CFRelease(part);
        if (more)
            left = CFRangeMake(found.location + found.length, end - found.location - found.length);
    } while (more);
    return parts;
}
CFStringRef CFStringCreateByCombiningStrings(CFAllocatorRef allocator, CFArrayRef strings, CFStringRef separator) {
    CFMutableStringRef text = CFStringCreateMutable(allocator, 0);
    for (CFIndex i = 0; i < CFArrayGetCount(strings); i++) {
        if (i)
            CFStringAppend(text, separator);
        CFStringAppend(text, CFArrayGetValueAtIndex(strings, i));
    }
    return text;
}

void CFStringPad(CFMutableStringRef string, CFStringRef padding, CFIndex length, CFIndex index) {
    CFIndex now = CFStringGetLength(string);
    if (length <= now) {
        CFStringDelete(string, CFRangeMake(length, now - length));
        return;
    }
    TqReader reader;
    TqReaderOpen(&reader, padding);
    TQ_UNITS(text);
    UniChar *units = TqUnitsRoom(&text, length - now);
    for (CFIndex i = 0; i < length - now; i++)
        units[i] = TqRead(&reader, (index + i) % reader.length);
    text.length = length - now;
    TqStringAppendText(string, &text);
}

void CFStringTrim(CFMutableStringRef string, CFStringRef trimmed) {
    CFIndex width = CFStringGetLength(trimmed);
    while (CFStringHasPrefix(string, trimmed))
        CFStringDelete(string, CFRangeMake(0, width));
    while (CFStringHasSuffix(string, trimmed))
        CFStringDelete(string, CFRangeMake(CFStringGetLength(string) - width, width));
}

void CFStringTrimWhitespace(CFMutableStringRef string) {
    CFCharacterSetRef space = CFCharacterSetGetPredefined(kCFCharacterSetWhitespaceAndNewline);
    CFIndex length = CFStringGetLength(string), start = 0, end = length;
    while (start < end && CFCharacterSetIsCharacterMember(space, CFStringGetCharacterAtIndex(string, start)))
        start++;
    while (end > start && CFCharacterSetIsCharacterMember(space, CFStringGetCharacterAtIndex(string, end - 1)))
        end--;
    CFStringDelete(string, CFRangeMake(end, length - end));
    CFStringDelete(string, CFRangeMake(0, start));
}

static void replace_all(CFMutableStringRef string, const TqUnits *text) {
    CFStringRef made = TqStringCreateText(NULL, text);
    CFStringReplaceAll(string, made);
    CFRelease(made);
}

static void change_case(CFMutableStringRef string, TqCaseMapping mapping, TqLocaleCase to, CFLocaleRef locale) {
    CFStringRef special = TqCreateInCase(string, to, TqLocaleOf(locale));
    if (special) {
        CFStringReplaceAll(string, special);
        CFRelease(special);
        return;
    }
    TqReader reader;
    TqReaderOpen(&reader, string);
    TQ_UNITS(text);
    TqChangeCase(&text, &reader, mapping);
    replace_all(string, &text);
}

void CFStringLowercase(CFMutableStringRef string, CFLocaleRef locale) {
    change_case(string, TqToLower, TqLocaleLower, locale);
}

void CFStringUppercase(CFMutableStringRef string, CFLocaleRef locale) {
    change_case(string, TqToUpper, TqLocaleUpper, locale);
}

void CFStringCapitalize(CFMutableStringRef string, CFLocaleRef locale) {
    change_case(string, TqToTitle, TqLocaleTitle, locale);
}

void CFStringNormalize(CFMutableStringRef string, CFStringNormalizationForm form) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    TQ_UNITS(text);
    TqNormalize(&text, &reader, (TqNormalForm)form);
    replace_all(string, &text);
}

void CFStringFold(CFMutableStringRef string, CFStringCompareFlags flags, CFLocaleRef locale) {
    flags = TqOptionsInLocale(flags, TqLocaleOf(locale));
    TqReader reader;
    TqReaderOpen(&reader, string);
    TQ_UNITS(text);
    TqFold(&text, &reader, flags);
    replace_all(string, &text);
}

void CFShow(CFTypeRef object) {
    CFStringRef text = !object ? CFSTR("(null)") : CFGetTypeID(object) == CFStringGetTypeID() ? CFRetain(object) : CFCopyDescription(object);
    char *bytes = text ? TqCopyCString(text, kCFStringEncodingUTF8) : NULL;
    if (bytes)
        fprintf(stderr, "%s\n", bytes);
    free(bytes);
    if (text)
        CFRelease(text);
}
