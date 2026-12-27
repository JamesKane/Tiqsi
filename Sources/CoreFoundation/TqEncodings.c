/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/encodings.md */
#include <stdlib.h>

#include "TqReplacements.h"
#include "TqText.h"

enum { NoCharacter = 0xFFFD };

/* The characters of the bytes 80 to 9F, and 80 to FF. */
static const uint16_t windows_1252[32] = {
    0x20AC, NoCharacter, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152,
    NoCharacter, 0x017D, NoCharacter, NoCharacter, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC,
    0x2122, 0x0161, 0x203A, 0x0153, NoCharacter, 0x017E, 0x0178,
};
static const uint16_t mac_roman[128] = {
    0xC4, 0xC5, 0xC7, 0xC9, 0xD1, 0xD6, 0xDC, 0xE1, 0xE0, 0xE2, 0xE4, 0xE3, 0xE5, 0xE7, 0xE9, 0xE8, 0xEA, 0xEB, 0xED,
    0xEC, 0xEE, 0xEF, 0xF1, 0xF3, 0xF2, 0xF4, 0xF6, 0xF5, 0xFA, 0xF9, 0xFB, 0xFC, 0x2020, 0xB0, 0xA2, 0xA3, 0xA7,
    0x2022, 0xB6, 0xDF, 0xAE, 0xA9, 0x2122, 0xB4, 0xA8, 0x2260, 0xC6, 0xD8, 0x221E, 0xB1, 0x2264, 0x2265, 0xA5, 0xB5,
    0x2202, 0x2211, 0x220F, 0x3C0, 0x222B, 0xAA, 0xBA, 0x3A9, 0xE6, 0xF8, 0xBF, 0xA1, 0xAC, 0x221A, 0x192, 0x2248,
    0x2206, 0xAB, 0xBB, 0x2026, 0xA0, 0xC0, 0xC3, 0xD5, 0x152, 0x153, 0x2013, 0x2014, 0x201C, 0x201D, 0x2018, 0x2019,
    0xF7, 0x25CA, 0xFF, 0x178, 0x2044, 0x20AC, 0x2039, 0x203A, 0xFB01, 0xFB02, 0x2021, 0xB7, 0x201A, 0x201E, 0x2030,
    0xC2, 0xCA, 0xC1, 0xCB, 0xC8, 0xCD, 0xCE, 0xCF, 0xCC, 0xD3, 0xD4, 0xF8FF, 0xD2, 0xDA, 0xDB, 0xD9, 0x131, 0x2C6,
    0x2DC, 0xAF, 0x2D8, 0x2D9, 0x2DA, 0xB8, 0x2DD, 0x2DB, 0x2C7,
};
static const uint16_t nextstep[128] = {
    0xA0, 0xC0, 0xC1, 0xC2, 0xC3, 0xC4, 0xC5, 0xC7, 0xC8, 0xC9, 0xCA, 0xCB, 0xCC, 0xCD, 0xCE, 0xCF,
    0xD0, 0xD1, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD9, 0xDA, 0xDB, 0xDC, 0xDD, 0xDE, 0xB5, 0xD7, 0xF7,
    0xA9, 0xA1, 0xA2, 0xA3, 0x2044, 0xA5, 0x192, 0xA7, 0xA4, 0x2019, 0x201C, 0xAB, 0x2039, 0x203A, 0xFB01, 0xFB02,
    0xAE, 0x2013, 0x2020, 0x2021, 0xB7, 0xA6, 0xB6, 0x2022, 0x201A, 0x201E, 0x201D, 0xBB, 0x2026, 0x2030, 0xAC, 0xBF,
    0xB9, 0x2CB, 0xB4, 0x2C6, 0x2DC, 0xAF, 0x2D8, 0x2D9, 0xA8, 0xB2, 0x2DA, 0xB8, 0xB3, 0x2DD, 0x2DB, 0x2C7,
    0x2014, 0xB1, 0xBC, 0xBD, 0xBE, 0xE0, 0xE1, 0xE2, 0xE3, 0xE4, 0xE5, 0xE7, 0xE8, 0xE9, 0xEA, 0xEB,
    0xEC, 0xC6, 0xED, 0xAA, 0xEE, 0xEF, 0xF0, 0xF1, 0x141, 0xD8, 0x152, 0xBA, 0xF2, 0xF3, 0xF4, 0xF5,
    0xF6, 0xE6, 0xF9, 0xFA, 0xFB, 0x131, 0xFC, 0xFD, 0x142, 0xF8, 0x153, 0xDF, 0xFE, 0xFF, 0xFFFD, 0xFFFD,
};

enum { Bytes8, UTF8, UTF16, UTF32 };

typedef struct {
    CFStringEncoding encoding;
    uint8_t form, most_bytes;
    bool big;
    const uint16_t *table;
    int first; /* the byte with which the table begins; those before it are characters of the same number */
} Encoding;

static const Encoding encodings[] = {
    {kCFStringEncodingMacRoman, Bytes8, 1, false, mac_roman, 0x80},
    {kCFStringEncodingWindowsLatin1, Bytes8, 1, false, windows_1252, 0x80},
    {kCFStringEncodingNextStepLatin, Bytes8, 1, false, nextstep, 0x80},
    {kCFStringEncodingISOLatin1, Bytes8, 1, false, NULL, 0x100},
    {kCFStringEncodingASCII, Bytes8, 1, false, NULL, 0x80},
    {kCFStringEncodingUTF8, UTF8, 3, false, NULL, 0},
    {kCFStringEncodingUTF16, UTF16, 2, false, NULL, 0},
    {kCFStringEncodingUTF16BE, UTF16, 2, true, NULL, 0},
    {kCFStringEncodingUTF16LE, UTF16, 2, false, NULL, 0},
    {kCFStringEncodingUTF32, UTF32, 4, false, NULL, 0},
    {kCFStringEncodingUTF32BE, UTF32, 4, true, NULL, 0},
    {kCFStringEncodingUTF32LE, UTF32, 4, false, NULL, 0},
};

static const Encoding *find(CFStringEncoding encoding) {
    for (size_t i = 0; i < sizeof encodings / sizeof *encodings; i++)
        if (encodings[i].encoding == encoding)
            return &encodings[i];
    return NULL;
}

bool TqEncodingIsKnown(CFStringEncoding encoding) {
    return find(encoding) != NULL;
}

bool TqEncodingExtendsASCII(CFStringEncoding encoding) {
    const Encoding *entry = find(encoding);
    return entry && (entry->form == Bytes8 || entry->form == UTF8);
}

/* ---- From units */

/* The byte of a character, or -1. */
static int byte_of(const Encoding *entry, uint32_t c) {
    if (c < (uint32_t)entry->first)
        return (int)c;
    if (!entry->table || c > 0xFFFF || c == NoCharacter)
        return -1;
    int count = entry->table == mac_roman ? 128 : 32;
    if (count == 32 && c >= 0xA0 && c < 0x100)
        return (int)c;
    for (int i = 0; i < count; i++)
        if (entry->table[i] == c)
            return entry->first + i;
    return -1;
}

static const char *replacement_of(uint32_t c) {
    size_t low = 0, high = sizeof replacements / sizeof *replacements;
    while (low < high) {
        size_t middle = (low + high) / 2;
        if (replacements[middle].unit == c)
            return replacements[middle].text;
        if (replacements[middle].unit < c)
            low = middle + 1;
        else
            high = middle;
    }
    return "?";
}

/* The bytes of one character, or 0 if it has none. */
static int encode_one(const Encoding *entry, uint32_t c, uint8_t out[4]) {
    bool half = c >= 0xD800 && c < 0xE000;
    switch (entry->form) {
    case Bytes8: {
        int byte = byte_of(entry, c);
        out[0] = (uint8_t)byte;
        return byte < 0 ? 0 : 1;
    }
    case UTF8:
        if (c < 0x80) {
            out[0] = (uint8_t)c;
            return 1;
        }
        if (half)
            return 0;
        if (c < 0x800) {
            out[0] = (uint8_t)(0xC0 | c >> 6);
            out[1] = (uint8_t)(0x80 | (c & 0x3F));
            return 2;
        }
        if (c < 0x10000) {
            out[0] = (uint8_t)(0xE0 | c >> 12);
            out[1] = (uint8_t)(0x80 | (c >> 6 & 0x3F));
            out[2] = (uint8_t)(0x80 | (c & 0x3F));
            return 3;
        }
        out[0] = (uint8_t)(0xF0 | c >> 18);
        out[1] = (uint8_t)(0x80 | (c >> 12 & 0x3F));
        out[2] = (uint8_t)(0x80 | (c >> 6 & 0x3F));
        out[3] = (uint8_t)(0x80 | (c & 0x3F));
        return 4;
    case UTF16: {
        uint16_t units[2];
        int count = TqPutUnits(c, units);
        for (int i = 0; i < count; i++) {
            out[2 * i + entry->big] = (uint8_t)units[i];
            out[2 * i + !entry->big] = (uint8_t)(units[i] >> 8);
        }
        return 2 * count;
    }
    default:
        if (half)
            return 0;
        for (int i = 0; i < 4; i++)
            out[entry->big ? 3 - i : i] = (uint8_t)(c >> 8 * i);
        return 4;
    }
}

TqConversion TqEncode(TqReader *reader, CFRange range, CFStringEncoding encoding, TqLoss loss, uint8_t loss_byte,
                      uint8_t *bytes, CFIndex size) {
    const Encoding *entry = find(encoding);
    TqConversion result = {0, 0, TqConverted};
    if (!entry) {
        result.end = TqNotConvertible;
        return result;
    }
    CFIndex index = range.location, end = range.location + range.length, written = 0;
    while (index < end) {
        int units, count;
        uint8_t out[8];
        uint32_t c = TqReadCharacter(reader, index, end, &units);
        /* A letter and its mark may be one character there. */
        if (entry->form == Bytes8 && encoding != kCFStringEncodingASCII && c < 0x250 && index + units < end) {
            uint32_t mark = TqRead(reader, index + units);
            uint32_t both = mark >= 0x300 && mark < 0x370 ? TqCompose(c, mark) : 0;
            if (both && byte_of(entry, both) >= 0) {
                c = both;
                units++;
            }
        }
        count = encode_one(entry, c, out);
        const uint8_t *from = out;
        if (!count) {
            if (loss == TqLossNone || (loss == TqLossTable && entry->form == UTF8)) {
                result.end = TqNotConvertible;
                break;
            }
            if (loss == TqLossTable && encoding == kCFStringEncodingASCII) {
                if (c < 0xA0) {
                    out[0] = (uint8_t)(c - 0x80);
                    count = 1;
                } else {
                    from = (const uint8_t *)replacement_of(c);
                    count = (int)strlen((const char *)from);
                }
            } else {
                /* Once for each unit, but in UTF-32. */
                uint8_t one[4];
                int each = encode_one(entry, loss == TqLossTable ? '?' : loss_byte, one);
                int times = entry->form == Bytes8 ? units : 1;
                for (int i = 0; i < times; i++)
                    memcpy(out + i * each, one, (size_t)each);
                count = each * times;
            }
        }
        if (bytes) {
            if (count > size - written) {
                result.end = TqNoRoom;
                break;
            }
            memcpy(bytes + written, from, (size_t)count);
        }
        written += count;
        index += units;
    }
    result.read = index - range.location;
    result.written = written;
    return result;
}

int TqByteOrderMarkOf(CFStringEncoding encoding, uint8_t mark[4]) {
    if (encoding != kCFStringEncodingUTF16 && encoding != kCFStringEncodingUTF32)
        return 0;
    memcpy(mark, "\xFF\xFE\0\0", 4);
    return encoding == kCFStringEncodingUTF16 ? 2 : 4;
}

/* ---- To units */

/* The length of the sequence at bytes, or 0 if it is none. */
static int decode_utf8(const uint8_t *bytes, CFIndex size, uint32_t *result) {
    uint32_t c = bytes[0];
    int count = c < 0x80 ? 1 : c < 0xC2 ? 0 : c < 0xE0 ? 2 : c < 0xF0 ? 3 : c < 0xF5 ? 4 : 0;
    if (count == 0 || count > size)
        return 0;
    if (count > 1)
        c &= 0x7Fu >> count;
    for (int i = 1; i < count; i++) {
        if ((bytes[i] & 0xC0) != 0x80)
            return 0;
        c = c << 6 | (bytes[i] & 0x3F);
    }
    if ((count == 3 && (c < 0x800 || (c >= 0xD800 && c < 0xE000))) || (count == 4 && (c < 0x10000 || c > 0x10FFFF)))
        return 0;
    *result = c;
    return count;
}

static bool decode(const Encoding *entry, bool big, const uint8_t *bytes, CFIndex size, TqUnits *text) {
    switch (entry->form) {
    case Bytes8: {
        UniChar *units = TqUnitsRoom(text, size);
        for (CFIndex i = 0; i < size; i++) {
            uint8_t byte = bytes[i];
            UniChar unit = byte;
            if (entry->table && byte >= entry->first && byte - entry->first < (entry->table == mac_roman ? 128 : 32))
                unit = entry->table[byte - entry->first];
            if (unit == NoCharacter)
                return false;
            units[i] = unit;
        }
        text->length += size;
        return true;
    }
    case UTF8: {
        UniChar *units = TqUnitsRoom(text, size);
        CFIndex count = 0;
        for (CFIndex i = 0; i < size;) {
            uint32_t c = bytes[i];
            int length = 1;
            if (c >= 0x80 && !(length = decode_utf8(bytes + i, size - i, &c)))
                return false;
            count += TqPutUnits(c, units + count);
            i += length;
        }
        text->length += count;
        return true;
    }
    case UTF16: {
        if (size == 1)
            return false;
        UniChar *units = TqUnitsRoom(text, size / 2);
        for (CFIndex i = 0; i < size / 2; i++)
            units[i] = (UniChar)(bytes[2 * i + big] | bytes[2 * i + !big] << 8);
        text->length += size / 2;
        return true;
    }
    default:
        for (CFIndex i = 0; i + 4 <= size; i += 4) {
            uint32_t c = 0;
            for (int j = 0; j < 4; j++)
                c |= (uint32_t)bytes[i + (big ? 3 - j : j)] << 8 * j;
            if (c > 0x10FFFF || (c >= 0xD800 && c < 0xE000))
                return false;
            TqUnitsPut(text, c);
        }
        return size == 0 || size >= 4;
    }
}

CFStringRef TqDecode(CFAllocatorRef allocator, const uint8_t *bytes, CFIndex size, CFStringEncoding encoding,
                     TqByteOrderMark mark) {
    const Encoding *entry = find(encoding);
    if (!entry)
        return NULL;
    bool big = entry->big;
    if (entry->form == UTF8 && size >= 3 && !memcmp(bytes, "\xEF\xBB\xBF", 3)) {
        bytes += 3;
        size -= 3;
    } else if (mark == TqMarkIsObeyed && (encoding == kCFStringEncodingUTF16 || encoding == kCFStringEncodingUTF32)) {
        int width = encoding == kCFStringEncodingUTF16 ? 2 : 4;
        big = true;
        if (size >= width && !memcmp(bytes, "\xFF\xFE\0\0", (size_t)width))
            big = false;
        else if (!(size >= width && !memcmp(bytes, width == 2 ? "\xFE\xFF" : "\0\0\xFE\xFF", (size_t)width)))
            width = 0;
        bytes += width;
        size -= width;
    }
    TQ_UNITS(text);
    return decode(entry, big, bytes, size, &text) ? TqStringCreateText(allocator, &text) : NULL;
}

/* ---- Numbers of encodings */

/* An NSStringEncoding below 32 is its place here. */
static const CFStringEncoding by_ns[] = {
    [1] = 0x0600, [2] = 0x0B01, [3] = 0x0920, [4] = 0x08000100, [5] = 0x0201, [6] = 0x0021, [7] = 0x0BFF, [8] = 0x0420,
    [9] = 0x0202, [10] = 0x0100, [11] = 0x0502, [12] = 0x0500, [13] = 0x0503, [14] = 0x0504, [15] = 0x0501,
    [21] = 0x0820, [30] = 0x10000 /* 0, Mac Roman */,
};

CFStringEncoding TqEncodingFromNS(unsigned long encoding) {
    if (encoding == 0)
        return kCFStringEncodingASCII;
    if (encoding & 0x80000000u)
        return (CFStringEncoding)(encoding & 0x7FFFFFFFu);
    CFStringEncoding found = encoding < sizeof by_ns / sizeof *by_ns ? by_ns[encoding] : 0;
    return found == 0x10000 ? kCFStringEncodingMacRoman : found ? found : kCFStringEncodingInvalidId;
}

CFStringEncoding CFStringConvertNSStringEncodingToEncoding(unsigned long encoding) {
    return TqEncodingFromNS(encoding);
}

unsigned long CFStringConvertEncodingToNSStringEncoding(CFStringEncoding encoding) {
    if (encoding == kCFStringEncodingMacRoman)
        return 30;
    for (unsigned long i = 1; i < sizeof by_ns / sizeof *by_ns; i++)
        if (by_ns[i] == encoding)
            return i;
    return 0x80000000u | encoding;
}

Boolean CFStringIsEncodingAvailable(CFStringEncoding encoding) {
    return TqEncodingIsKnown(encoding);
}

/* The names of the IANA's registry; the first of an encoding is the one that is given. */
static const struct {
    CFStringEncoding encoding;
    const CFStringRef name;
} names[] = {
    {kCFStringEncodingUTF8, CFSTR("utf-8")},
    {kCFStringEncodingASCII, CFSTR("us-ascii")},
    {kCFStringEncodingASCII, CFSTR("ascii")},
    {kCFStringEncodingISOLatin1, CFSTR("iso-8859-1")},
    {kCFStringEncodingISOLatin1, CFSTR("latin1")},
    {kCFStringEncodingISOLatin1, CFSTR("l1")},
    {kCFStringEncodingWindowsLatin1, CFSTR("windows-1252")},
    {kCFStringEncodingWindowsLatin1, CFSTR("cp1252")},
    {kCFStringEncodingMacRoman, CFSTR("macintosh")},
    {kCFStringEncodingMacRoman, CFSTR("x-mac-roman")},
    {kCFStringEncodingUTF16, CFSTR("utf-16")},
    {kCFStringEncodingUTF16, CFSTR("unicode")},
    {kCFStringEncodingUTF16BE, CFSTR("utf-16be")},
    {kCFStringEncodingUTF16LE, CFSTR("utf-16le")},
    {kCFStringEncodingUTF32, CFSTR("utf-32")},
    {kCFStringEncodingUTF32BE, CFSTR("utf-32be")},
    {kCFStringEncodingUTF32LE, CFSTR("utf-32le")},
    {kCFStringEncodingNextStepLatin, CFSTR("x-nextstep")},
};
CFStringRef CFStringConvertEncodingToIANACharSetName(CFStringEncoding encoding) {
    for (size_t i = 0; i < sizeof names / sizeof *names; i++)
        if (names[i].encoding == encoding)
            return names[i].name;
    return NULL;
}
/* The next letter, small, or digit. Other characters are no part of a name. */
static UniChar next_letter(CFStringRef name, CFIndex *index, CFIndex length) {
    while (*index < length) {
        UniChar c = CFStringGetCharacterAtIndex(name, (*index)++);
        if (c >= 'A' && c <= 'Z')
            return c | 32;
        if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9'))
            return c;
    }
    return 0;
}
CFStringEncoding CFStringConvertIANACharSetNameToEncoding(CFStringRef name) {
    CFIndex length = CFStringGetLength(name), start = 0;
    if (!next_letter(name, &start, length))
        return kCFStringEncodingInvalidId;
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        CFIndex a = 0, b = 0, known = CFStringGetLength(names[i].name);
        UniChar c;
        while ((c = next_letter(name, &a, length)) == next_letter(names[i].name, &b, known))
            if (!c)
                return names[i].encoding;
    }
    return kCFStringEncodingInvalidId;
}

CFStringEncoding CFStringGetSystemEncoding(void) {
    return kCFStringEncodingMacRoman;
}

CFIndex CFStringGetMaximumSizeForEncoding(CFIndex length, CFStringEncoding encoding) {
    const Encoding *entry = find(encoding);
    return length * (entry ? entry->most_bytes : 1);
}

char *TqCopyCString(CFStringRef string, CFStringEncoding encoding) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    CFRange all = {0, reader.length};
    TqConversion counted = TqEncode(&reader, all, encoding, TqLossNone, 0, NULL, 0);
    if (counted.end != TqConverted)
        return NULL;
    char *bytes = malloc((size_t)counted.written + 4); /* the zero may be of four bytes */
    if (!bytes)
        TqFail("no memory for %ld bytes", counted.written);
    TqEncode(&reader, all, encoding, TqLossNone, 0, (uint8_t *)bytes, counted.written);
    memset(bytes + counted.written, 0, 4);
    return bytes;
}
