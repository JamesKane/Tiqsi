/* SPDX-License-Identifier: BSD-2-Clause */
/* Reading a string piece by piece. A number ends where no more of it can follow, and one out of range is the nearest. */
#import <Foundation/Foundation.h>
#include <limits.h>
#include <stdlib.h>

#include "TqInternal.h"

@implementation NSScanner

- (instancetype)initWithString:(NSString *)string {
    if ((self = [super init])) {
        if (!string)
            NSLog(@"NSScanner: nil string argument");
        _tq_string = [string copy];
        _tq_skipped = [[NSCharacterSet whitespaceAndNewlineCharacterSet] retain];
    }
    return self;
}
- (instancetype)init {
    if ((self = [super init]))
        _tq_skipped = [[NSCharacterSet whitespaceAndNewlineCharacterSet] retain];
    return self;
}
- (void)dealloc {
    [_tq_string release];
    [_tq_skipped release];
    [_tq_locale release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    NSScanner *made = [[[self class] allocWithZone:zone] initWithString:[self string]];
    [made setCharactersToBeSkipped:[self charactersToBeSkipped]];
    [made setLocale:[self locale]];
    [made setCaseSensitive:[self caseSensitive]];
    [made setScanLocation:[self scanLocation]];
    return made;
}

- (NSString *)string { return _tq_string; }
- (NSUInteger)scanLocation { return _tq_place; }
- (void)setScanLocation:(NSUInteger)place {
    if (place > [[self string] length])
        TqRaise(TqRangeException, "*** -[%s setScanLocation:]: Index %lu out of bounds; string length %lu", class_getName([self class]), (unsigned long)place,
                (unsigned long)[[self string] length]);
    _tq_place = place;
}
- (NSCharacterSet *)charactersToBeSkipped { return _tq_skipped; }
- (void)setCharactersToBeSkipped:(NSCharacterSet *)set {
    set = [set copy];
    [_tq_skipped release];
    _tq_skipped = set;
}
- (BOOL)caseSensitive { return _tq_exact; }
- (void)setCaseSensitive:(BOOL)exact { _tq_exact = exact; }
- (id)locale { return _tq_locale; }
- (void)setLocale:(id)locale {
    [locale retain];
    [_tq_locale release];
    _tq_locale = locale;
}

@end

@implementation NSScanner (NSExtendedScanner)

+ (instancetype)scannerWithString:(NSString *)string { return [[[self alloc] initWithString:string] autorelease]; }
+ (id)localizedScannerWithString:(NSString *)string {
    NSScanner *made = [self scannerWithString:string];
    [made setLocale:[NSLocale currentLocale]];
    return made;
}

/* The place after characters that are, or are not, in the set. */
static NSUInteger past(NSString *string, NSUInteger place, NSCharacterSet *set, bool in) {
    NSUInteger length = [string length];
    while (place < length) {
        unichar c = [string characterAtIndex:place];
        UTF32Char whole = c;
        NSUInteger units = 1;
        if (CFStringIsSurrogateHighCharacter(c) && place + 1 < length && CFStringIsSurrogateLowCharacter([string characterAtIndex:place + 1])) {
            whole = CFStringGetLongCharacterForSurrogatePair(c, [string characterAtIndex:place + 1]);
            units = 2;
        }
        if ((bool)[set longCharacterIsMember:whole] != in)
            break;
        place += units;
    }
    return place;
}
static NSUInteger begin(NSScanner *self) {
    NSCharacterSet *skipped = [self charactersToBeSkipped];
    return skipped ? past([self string], [self scanLocation], skipped, true) : [self scanLocation];
}
static BOOL take(NSScanner *self, NSRange range, NSString **result) {
    if (!range.length)
        return NO;
    if (result)
        *result = [[self string] substringWithRange:range];
    [self setScanLocation:NSMaxRange(range)];
    return YES;
}

- (BOOL)isAtEnd { return begin(self) >= [[self string] length]; }

- (BOOL)scanString:(NSString *)string intoString:(NSString **)result {
    NSUInteger from = begin(self);
    NSRange found = [[self string] rangeOfString:string options:NSAnchoredSearch | ([self caseSensitive] ? 0 : NSCaseInsensitiveSearch)
                                           range:NSMakeRange(from, [[self string] length] - from)
                                          locale:[self locale]];
    return found.location != NSNotFound && take(self, found, result);
}
- (BOOL)scanUpToString:(NSString *)string intoString:(NSString **)result {
    NSUInteger from = begin(self), length = [[self string] length];
    NSRange found = [[self string] rangeOfString:string options:[self caseSensitive] ? 0 : NSCaseInsensitiveSearch range:NSMakeRange(from, length - from)
                                          locale:[self locale]];
    return take(self, NSMakeRange(from, (found.length ? found.location : length) - from), result);
}
- (BOOL)scanCharactersFromSet:(NSCharacterSet *)set intoString:(NSString **)result {
    NSUInteger from = begin(self);
    return take(self, NSMakeRange(from, past([self string], from, set, true) - from), result);
}
- (BOOL)scanUpToCharactersFromSet:(NSCharacterSet *)set intoString:(NSString **)result {
    NSUInteger from = begin(self);
    return take(self, NSMakeRange(from, past([self string], from, set, false) - from), result);
}

/* ---- Numbers */

typedef struct {
    NSString *string;
    NSUInteger place, length;
} At;
static unichar peek(At at) { return at.place < at.length ? [at.string characterAtIndex:at.place] : 0; }
static At at_begin(NSScanner *self) { return (At){[self string], begin(self), [[self string] length]}; }

/* The sign, after which spaces may stand, and digits. The value goes no higher than most. */
static bool whole(NSScanner *self, bool *negative, unsigned long long most, unsigned long long *value) {
    At at = at_begin(self);
    *negative = peek(at) == '-';
    if (peek(at) == '-' || peek(at) == '+') {
        at.place++;
        if ([self charactersToBeSkipped])
            at.place = past(at.string, at.place, [self charactersToBeSkipped], true);
    }
    if (*negative && most == ULLONG_MAX)
        return false;
    if (*negative)
        most++;
    unsigned long long sum = 0;
    NSUInteger from = at.place;
    for (int digit; at.place < at.length && (digit = TqDigitOf(peek(at))) >= 0; at.place++)
        sum = sum > (most - (unsigned)digit) / 10 ? most : sum * 10 + (unsigned)digit;
    if (at.place == from)
        return false;
    [self setScanLocation:at.place];
    *value = *negative ? 0 - sum : sum;
    return true;
}
#define WHOLE(TYPE, MOST)                                                                           \
    bool negative;                                                                                  \
    unsigned long long value;                                                                       \
    if (!whole(self, &negative, MOST, &value))                                                      \
        return NO;                                                                                  \
    if (result)                                                                                     \
        *result = (TYPE)value;                                                                      \
    return YES
- (BOOL)scanInt:(int *)result { WHOLE(int, INT_MAX); }
- (BOOL)scanInteger:(NSInteger *)result { WHOLE(NSInteger, NSIntegerMax); }
- (BOOL)scanLongLong:(long long *)result { WHOLE(long long, LLONG_MAX); }
- (BOOL)scanUnsignedLongLong:(unsigned long long *)result { WHOLE(unsigned long long, ULLONG_MAX); }

static int hex_digit(unichar c) {
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}
/* Past 0x, if a digit follows it. */
static bool prefix(At *at) {
    At next = *at;
    if (peek(next) != '0' || (next.place++, (peek(next) | 32) != 'x') || (next.place++, hex_digit(peek(next)) < 0))
        return false;
    *at = next;
    return true;
}
static bool hex(NSScanner *self, unsigned long long most, unsigned long long *value) {
    At at = at_begin(self);
    prefix(&at);
    NSUInteger from = at.place;
    for (int digit; (digit = hex_digit(peek(at))) >= 0; at.place++)
        *value = *value > most >> 4 ? most : (*value << 4) + (unsigned)digit;
    if (at.place == from)
        return false;
    [self setScanLocation:at.place];
    return true;
}
- (BOOL)scanHexInt:(unsigned *)result {
    unsigned long long value = 0;
    if (!hex(self, UINT_MAX, &value))
        return NO;
    if (result)
        *result = (unsigned)value;
    return YES;
}
- (BOOL)scanHexLongLong:(unsigned long long *)result {
    unsigned long long value = 0;
    if (!hex(self, ULLONG_MAX, &value))
        return NO;
    if (result)
        *result = value;
    return YES;
}

/* The number in ASCII for the C library, or NULL. Free it. */
static char *real_text(NSScanner *self, bool in_hex) {
    At at = at_begin(self);
    char *text = malloc((at.length - at.place) * 1 + 8), *to = text;
    NSString *separator = [self locale] ? [[self locale] objectForKey:NSLocaleDecimalSeparator] : nil;
    unichar point = [separator length] == 1 ? [separator characterAtIndex:0] : '.';
    if (!in_hex && (peek(at) == '-' || peek(at) == '+'))
        *to++ = (char)peek(at), at.place++;
    if (in_hex) {
        if (!prefix(&at)) {
            free(text);
            return NULL;
        }
        *to++ = '0', *to++ = 'x';
    }
    NSUInteger digits = 0;
    for (int part = 0; part < 2; part++) {
        for (int digit; at.place < at.length && (digit = in_hex ? hex_digit(peek(at)) : TqDigitOf(peek(at))) >= 0; at.place++, digits++)
            *to++ = "0123456789abcdef"[digit];
        if (part || peek(at) != point)
            break;
        *to++ = '.', at.place++;
    }
    if (!digits) {
        free(text);
        return NULL;
    }
    At power = at;
    if ((peek(power) | 32) == (in_hex ? 'p' : 'e')) {
        char *kept = to;
        *to++ = (char)peek(power), power.place++;
        if (peek(power) == '-' || peek(power) == '+')
            *to++ = (char)peek(power), power.place++;
        NSUInteger from = power.place;
        for (int digit; power.place < power.length && (digit = TqDigitOf(peek(power))) >= 0; power.place++)
            *to++ = (char)('0' + digit);
        if (power.place == from)
            to = kept;
        else
            at = power;
    }
    *to = 0;
    [self setScanLocation:at.place];
    return text;
}
#define REAL(TYPE, IN_HEX)                                                                          \
    char *text = real_text(self, IN_HEX);                                                           \
    if (!text)                                                                                      \
        return NO;                                                                                  \
    if (result)                                                                                     \
        *result = (TYPE)TqRealFrom(text);                                                           \
    free(text);                                                                                     \
    return YES
- (BOOL)scanFloat:(float *)result { REAL(float, false); }
- (BOOL)scanDouble:(double *)result { REAL(double, false); }
- (BOOL)scanHexFloat:(float *)result { REAL(float, true); }
- (BOOL)scanHexDouble:(double *)result { REAL(double, true); }

@end
