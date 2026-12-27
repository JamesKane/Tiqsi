/* SPDX-License-Identifier: BSD-2-Clause */
/* Every method here works on any string, by the two primitive ones (docs/lld/string-storage.md §4). */
#import <Foundation/NSArray.h>
#import <Foundation/NSCharacterSet.h>
#import <Foundation/NSData.h>
#import <Foundation/NSLocale.h>
#import <Foundation/NSString.h>

#include <stdlib.h>

#include "TqPattern.h"
#include "TqRuntime.h"
#include "TqLocale.h"

NSStringTransform const NSStringTransformLatinToKatakana = @")kCFStringTransformLatinKatakana";
NSStringTransform const NSStringTransformLatinToHiragana = @")kCFStringTransformLatinHiragana";
NSStringTransform const NSStringTransformLatinToHangul = @")kCFStringTransformLatinHangul";
NSStringTransform const NSStringTransformLatinToArabic = @")kCFStringTransformLatinArabic";
NSStringTransform const NSStringTransformLatinToHebrew = @")kCFStringTransformLatinHebrew";
NSStringTransform const NSStringTransformLatinToThai = @")kCFStringTransformLatinThai";
NSStringTransform const NSStringTransformLatinToCyrillic = @")kCFStringTransformLatinCyrillic";
NSStringTransform const NSStringTransformLatinToGreek = @")kCFStringTransformLatinGreek";
NSStringTransform const NSStringTransformToLatin = @")kCFStringTransformToLatin";
NSStringTransform const NSStringTransformMandarinToLatin = @")kCFStringTransformMandarinLatin";
NSStringTransform const NSStringTransformHiraganaToKatakana = @")kCFStringTransformHiraganaKatakana";
NSStringTransform const NSStringTransformFullwidthToHalfwidth = @")kCFStringTransformFullwidthHalfwidth";
NSStringTransform const NSStringTransformToXMLHex = @")kCFStringTransformToXMLHex";
NSStringTransform const NSStringTransformToUnicodeName = @")kCFStringTransformToUnicodeName";
NSStringTransform const NSStringTransformStripCombiningMarks = @")kCFStringTransformStripCombiningMarks";
NSStringTransform const NSStringTransformStripDiacritics = @")kCFStringTransformStripDiacritics";

TQ_DECLARE_CLASS(TqStringPlaceholder);
TQ_DECLARE_CLASS(TqMutableStringPlaceholder);
static const TqInstance string_placeholder = {TQ_CLASS_ADDRESS(TqStringPlaceholder), TqTypeString};
static const TqInstance mutable_placeholder = {TQ_CLASS_ADDRESS(TqMutableStringPlaceholder), TqTypeString};

static inline CFRange cf(NSRange range) { return CFRangeMake((CFIndex)range.location, (CFIndex)range.length); }
static inline NSRange ns(CFRange range) {
    return range.location == kCFNotFound ? NSMakeRange(NSNotFound, 0) : NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length);
}
static inline NSString *autoreleased(CFStringRef string) { return [(NSString *)string autorelease]; }

/* What an init method answers: the string made, in the place of the placeholder. */
static id finish(id self, SEL selector, CFStringRef made) {
    void *class = object_getClass(self);
    if (class == TQ_CLASS_ADDRESS(TqStringPlaceholder))
        return (id)made;
    if (class == TQ_CLASS_ADDRESS(TqMutableStringPlaceholder)) {
        if (!made)
            return nil;
        CFMutableStringRef copy = CFStringCreateMutableCopy(NULL, 0, made);
        CFRelease(made);
        return (id)copy;
    }
    if (made)
        CFRelease(made);
    TqRaise(TqInvalidArgument, "*** initialization method -%s cannot be sent to an abstract object of class %s: "
            "Create a concrete instance!", sel_getName(selector), object_getClassName(self));
}

void TqRaiseRange(CFTypeRef receiver, const char *method) {
    TqRaise(TqRangeException, "-[%s %s]: Range or index out of bounds", object_getClassName((id)receiver), method);
}

void TqRaiseNil(CFTypeRef receiver, const char *method) {
    TqRaise(TqInvalidArgument, "*** -[%s %s]: nil argument", object_getClassName((id)receiver), method);
}

/* ---- What other files send */

bool TqSendIsEqual(CFTypeRef a, CFTypeRef b) { return [(id)a isEqual:(id)b]; }
CFHashCode TqSendHash(CFTypeRef object) { return [(id)object hash]; }
CFIndex TqSendLength(CFTypeRef string) { return (CFIndex)[(NSString *)string length]; }
UniChar TqSendCharacterAtIndex(CFTypeRef string, CFIndex index) {
    return [(NSString *)string characterAtIndex:(NSUInteger)index];
}
void TqSendGetCharacters(CFTypeRef string, CFRange range, UniChar *units) {
    [(NSString *)string getCharacters:units range:ns(range)];
}
void TqSendReplace(CFMutableStringRef string, CFRange range, CFStringRef replacement) {
    [(NSMutableString *)string replaceCharactersInRange:ns(range) withString:(NSString *)replacement];
}
bool TqIsMutableString(CFTypeRef string) {
    return [(id)string isKindOfClass:[NSMutableString class]];
}

@implementation NSString

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSString class] ? (id)&string_placeholder : [super allocWithZone:zone];
}

- (instancetype)init { return [super init]; }

/* The two primitive methods are a subclass's to give. */
- (NSUInteger)length {
    TqRaise(TqInvalidArgument, "*** -length only defined for abstract class.  Define -[%s length]!", object_getClassName(self));
}

- (unichar)characterAtIndex:(NSUInteger)index {
    (void)index;
    TqRaise(TqInvalidArgument, "*** -characterAtIndex: only defined for abstract class.  Define -[%s characterAtIndex:]!",
            object_getClassName(self));
}

/* A string that does not change is its own copy. */
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}

- (id)mutableCopyWithZone:(NSZone *)zone {
    (void)zone;
    return (id)CFStringCreateMutableCopy(NULL, 0, (CFStringRef)self);
}

- (CFTypeID)tq_typeID { return TqTypeString; }

/* ---- Making */

- (instancetype)initWithCharacters:(const unichar *)characters length:(NSUInteger)length {
    return finish(self, _cmd, TqStringCreateUnits(NULL, characters, (CFIndex)length));
}

- (instancetype)initWithCharactersNoCopy:(unichar *)characters length:(NSUInteger)length freeWhenDone:(BOOL)free {
    return finish(self, _cmd, TqStringCreateOuter(NULL, characters, (CFIndex)length, true,
                                                  (TqDeallocator){.allocator = free ? kCFAllocatorMalloc : kCFAllocatorNull}));
}

- (instancetype)initWithCharactersNoCopy:(unichar *)characters length:(NSUInteger)length
                             deallocator:(void (^)(unichar *, NSUInteger))deallocator {
    TqDeallocator end = {.allocator = kCFAllocatorNull, .block = (void (^)(void *, unsigned long))deallocator};
    return finish(self, _cmd, TqStringCreateOuter(NULL, characters, (CFIndex)length, true, end));
}

- (instancetype)initWithUTF8String:(const char *)bytes {
    if (!bytes)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: NULL cString", object_getClassName(self), sel_getName(_cmd));
    return finish(self, _cmd, CFStringCreateWithCString(NULL, bytes, kCFStringEncodingUTF8));
}

- (instancetype)initWithString:(NSString *)string {
    TQ_CHECK_NIL(string);
    return finish(self, _cmd, CFStringCreateCopy(NULL, (CFStringRef)string));
}

- (instancetype)initWithFormat:(NSString *)format locale:(id)locale arguments:(va_list)arguments {
    TQ_CHECK_NIL(format);
    return finish(self, _cmd, TqCreateWithFormat(NULL, locale, (CFStringRef)format, arguments));
}

- (instancetype)initWithFormat:(NSString *)format arguments:(va_list)arguments {
    return [self initWithFormat:format locale:nil arguments:arguments];
}

- (instancetype)initWithFormat:(NSString *)format, ... {
    va_list arguments;
    va_start(arguments, format);
    self = [self initWithFormat:format locale:nil arguments:arguments];
    va_end(arguments);
    return self;
}

- (instancetype)initWithFormat:(NSString *)format locale:(id)locale, ... {
    va_list arguments;
    va_start(arguments, locale);
    self = [self initWithFormat:format locale:locale arguments:arguments];
    va_end(arguments);
    return self;
}

- (instancetype)initWithBytes:(const void *)bytes length:(NSUInteger)length encoding:(NSStringEncoding)encoding {
    return finish(self, _cmd, TqDecode(NULL, bytes, (CFIndex)length, TqEncodingFromNS(encoding), TqMarkIsObeyed));
}

- (instancetype)initWithData:(NSData *)data encoding:(NSStringEncoding)encoding {
    return [self initWithBytes:[data bytes] length:[data length] encoding:encoding];
}

- (id)tq_initWithBytes:(void *)bytes length:(NSUInteger)length encoding:(NSStringEncoding)encoding
           deallocator:(TqDeallocator)deallocator {
    CFStringEncoding known = TqEncodingFromNS(encoding);
    const uint8_t *all = bytes;
    bool ascii = TqEncodingExtendsASCII(known);
    for (NSUInteger i = 0; ascii && i < length; i++)
        ascii = all[i] < 0x80;
    if (ascii && object_getClass(self) == (Class)TQ_CLASS_ADDRESS(TqStringPlaceholder))
        return (id)TqStringCreateOuter(NULL, bytes, (CFIndex)length, false, deallocator);
    id made = [self initWithBytes:bytes length:length encoding:encoding];
    if (made) {
        TqDeallocatorKeep(&deallocator);
        TqDeallocatorRun(&deallocator, bytes, length);
    }
    return made;
}

- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length encoding:(NSStringEncoding)encoding
                       freeWhenDone:(BOOL)free {
    return [self tq_initWithBytes:bytes length:length encoding:encoding
                      deallocator:(TqDeallocator){.allocator = free ? kCFAllocatorMalloc : kCFAllocatorNull}];
}

- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length encoding:(NSStringEncoding)encoding
                        deallocator:(void (^)(void *, NSUInteger))deallocator {
    return [self tq_initWithBytes:bytes length:length encoding:encoding
                      deallocator:(TqDeallocator){.allocator = kCFAllocatorNull, .block = deallocator}];
}

- (instancetype)initWithCString:(const char *)bytes encoding:(NSStringEncoding)encoding {
    if (!bytes)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: NULL cString", object_getClassName(self), sel_getName(_cmd));
    return finish(self, _cmd, CFStringCreateWithCString(NULL, bytes, TqEncodingFromNS(encoding)));
}

- (id)initWithCString:(const char *)bytes {
    return [self initWithCString:bytes encoding:[NSString defaultCStringEncoding]];
}

- (id)initWithCString:(const char *)bytes length:(NSUInteger)length {
    return [self initWithBytes:bytes length:length encoding:[NSString defaultCStringEncoding]];
}

+ (instancetype)string { return [[[self alloc] init] autorelease]; }
+ (instancetype)stringWithString:(NSString *)string { return [[[self alloc] initWithString:string] autorelease]; }
+ (instancetype)stringWithCharacters:(const unichar *)characters length:(NSUInteger)length {
    return [[[self alloc] initWithCharacters:characters length:length] autorelease];
}
+ (instancetype)stringWithUTF8String:(const char *)bytes {
    if (!bytes)
        TqRaise(TqInvalidArgument, "*** +[%s %s]: NULL cString", class_getName(self), sel_getName(_cmd));
    return [[[self alloc] initWithUTF8String:bytes] autorelease];
}
+ (instancetype)stringWithCString:(const char *)bytes encoding:(NSStringEncoding)encoding {
    return [[[self alloc] initWithCString:bytes encoding:encoding] autorelease];
}
+ (id)stringWithCString:(const char *)bytes { return [[[self alloc] initWithCString:bytes] autorelease]; }
+ (id)stringWithCString:(const char *)bytes length:(NSUInteger)length {
    return [[[self alloc] initWithCString:bytes length:length] autorelease];
}

+ (instancetype)stringWithFormat:(NSString *)format, ... {
    va_list arguments;
    va_start(arguments, format);
    id string = [[self alloc] initWithFormat:format locale:nil arguments:arguments];
    va_end(arguments);
    return [string autorelease];
}

+ (instancetype)localizedStringWithFormat:(NSString *)format, ... {
    va_list arguments;
    va_start(arguments, format);
    id string = [[self alloc] initWithFormat:format locale:(id)TqLocaleCurrent() arguments:arguments];
    va_end(arguments);
    return [string autorelease];
}

/* ---- Parts */

- (void)getCharacters:(unichar *)buffer range:(NSRange)range {
    TqCharacters direct;
    if (TqStringGetCharacters(self, &direct)) {
        TQ_CHECK_RANGE(range, (NSUInteger)direct.length);
        for (NSUInteger i = 0; i < range.length; i++)
            buffer[i] = TqCharacterAt(&direct, (CFIndex)(range.location + i));
        return;
    }
    TQ_CHECK_RANGE(range, [self length]);
    for (NSUInteger i = 0; i < range.length; i++)
        buffer[i] = [self characterAtIndex:range.location + i];
}

- (void)getCharacters:(unichar *)buffer { [self getCharacters:buffer range:NSMakeRange(0, [self length])]; }

- (NSString *)substringWithRange:(NSRange)range {
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    if (range.location > (NSUInteger)reader.length || range.length > (NSUInteger)reader.length - range.location)
        TqRaise(TqRangeException, "-[%s substringWithRange:]: Range {%lu, %lu} out of bounds; string length %ld",
                object_getClassName(self), range.location, range.length, reader.length);
    return autoreleased(TqStringCreateRange(NULL, &reader, cf(range)));
}

- (NSString *)substringFromIndex:(NSUInteger)from {
    NSUInteger length = [self length];
    if (from > length)
        TqRaise(TqRangeException, "*** -[%s substringFromIndex:]: Index %lu out of bounds; string length %lu",
                object_getClassName(self), from, length);
    return [self substringWithRange:NSMakeRange(from, length - from)];
}

- (NSString *)substringToIndex:(NSUInteger)to {
    NSUInteger length = [self length];
    if (to > length)
        TqRaise(TqRangeException, "*** -[%s substringToIndex:]: Index %lu out of bounds; string length %lu",
                object_getClassName(self), to, length);
    return [self substringWithRange:NSMakeRange(0, to)];
}

/* ---- Comparing */

- (BOOL)isEqualToString:(NSString *)string {
    return string && TqStringsAreEqual((CFStringRef)self, (CFStringRef)string);
}

- (BOOL)isEqual:(id)object {
    return self == object || ([object isKindOfClass:[NSString class]] && [self isEqualToString:object]);
}

- (NSUInteger)hash { return TqStringHash((CFStringRef)self); }

- (NSComparisonResult)compare:(NSString *)string options:(NSStringCompareOptions)options range:(NSRange)range locale:(id)locale {
    CFRange taken = TqClampRange(cf(range), (CFIndex)[self length]);
    return string ? (NSComparisonResult)TqCompareInLocale((CFStringRef)self, taken, (CFStringRef)string, options, TqLocaleOf(locale))
                  : NSOrderedDescending;
}
- (NSComparisonResult)compare:(NSString *)string options:(NSStringCompareOptions)options range:(NSRange)range {
    return [self compare:string options:options range:range locale:nil];
}
- (NSComparisonResult)compare:(NSString *)string options:(NSStringCompareOptions)options {
    return [self compare:string options:options range:NSMakeRange(0, [self length]) locale:nil];
}
- (NSComparisonResult)compare:(NSString *)string { return [self compare:string options:0]; }
- (NSComparisonResult)caseInsensitiveCompare:(NSString *)string {
    return [self compare:string options:NSCaseInsensitiveSearch];
}

- (NSComparisonResult)tq_compareHere:(NSString *)string options:(NSStringCompareOptions)options {
    return [self compare:string options:options range:NSMakeRange(0, [self length]) locale:(id)TqLocaleCurrent()];
}
- (NSComparisonResult)localizedCompare:(NSString *)string { return [self tq_compareHere:string options:0]; }
- (NSComparisonResult)localizedCaseInsensitiveCompare:(NSString *)string {
    return [self tq_compareHere:string options:NSCaseInsensitiveSearch];
}
- (NSComparisonResult)localizedStandardCompare:(NSString *)string {
    return [self tq_compareHere:string options:NSCaseInsensitiveSearch | NSNumericSearch | NSWidthInsensitiveSearch | NSForcedOrderingSearch];
}

/* Unit by unit for a string of ours, and for a program's own class as rangeOfString: finds it: as on a Mac. */
static bool has_end(NSString *self, NSString *string, NSStringCompareOptions options) {
    TqCharacters characters;
    if (TqStringGetCharacters(self, &characters))
        return TqStringHasEnd((CFStringRef)self, (CFStringRef)string, options & NSBackwardsSearch);
    return [self rangeOfString:string options:options | NSAnchoredSearch].length > 0;
}

- (BOOL)hasPrefix:(NSString *)string {
    TQ_CHECK_NIL(string);
    return has_end(self, string, 0);
}

- (BOOL)hasSuffix:(NSString *)string {
    TQ_CHECK_NIL(string);
    return has_end(self, string, NSBackwardsSearch);
}

/* Whole sequences that are equal under the options. */
- (NSString *)commonPrefixWithString:(NSString *)string options:(NSStringCompareOptions)options {
    TqReader a, b;
    TqReaderOpen(&a, (CFStringRef)self);
    TqReaderOpen(&b, (CFStringRef)string);
    CFIndex i = 0, j = 0;
    while (i < a.length && j < b.length) {
        CFRange p = TqClusterRange((CFStringRef)self, i, true), q = TqClusterRange((CFStringRef)string, j, true);
        CFStringRef part = TqStringCreateRange(NULL, &b, q);
        CFComparisonResult result = TqStringCompare((CFStringRef)self, p, part, options);
        CFRelease(part);
        if (result != kCFCompareEqualTo)
            break;
        i = p.location + p.length;
        j = q.location + q.length;
    }
    return [self substringToIndex:(NSUInteger)i];
}

/* ---- Searching */

- (NSRange)rangeOfString:(NSString *)string options:(NSStringCompareOptions)options range:(NSRange)range locale:(id)locale {
    TQ_CHECK_NIL(string);
    TQ_CHECK_RANGE(range, [self length]);
    if (options & NSRegularExpressionSearch)
        return ns(TqStringFindPattern((CFStringRef)self, (CFStringRef)string, cf(range), options));
    return ns(TqStringFind((CFStringRef)self, (CFStringRef)string, cf(range), TqOptionsInLocale(options, TqLocaleOf(locale))));
}
- (NSRange)rangeOfString:(NSString *)string options:(NSStringCompareOptions)options range:(NSRange)range {
    return [self rangeOfString:string options:options range:range locale:nil];
}
- (NSRange)rangeOfString:(NSString *)string options:(NSStringCompareOptions)options {
    return [self rangeOfString:string options:options range:NSMakeRange(0, [self length]) locale:nil];
}
- (NSRange)rangeOfString:(NSString *)string { return [self rangeOfString:string options:0]; }
- (BOOL)containsString:(NSString *)string { return [self rangeOfString:string].length > 0; }
- (BOOL)localizedCaseInsensitiveContainsString:(NSString *)string {
    return [self rangeOfString:string options:NSCaseInsensitiveSearch range:NSMakeRange(0, [self length]) locale:(id)TqLocaleCurrent()].length > 0;
}
- (NSRange)localizedStandardRangeOfString:(NSString *)string {
    return [self rangeOfString:string options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch range:NSMakeRange(0, [self length])
                        locale:(id)TqLocaleCurrent()];
}
- (BOOL)localizedStandardContainsString:(NSString *)string { return [self localizedStandardRangeOfString:string].length > 0; }

- (NSRange)rangeOfCharacterFromSet:(NSCharacterSet *)set options:(NSStringCompareOptions)options range:(NSRange)range {
    TQ_CHECK_NIL(set);
    TQ_CHECK_RANGE(range, [self length]);
    CFRange found;
    if (CFStringFindCharacterFromSet((CFStringRef)self, (CFCharacterSetRef)set, cf(range), options, &found))
        return ns(found);
    return NSMakeRange(NSNotFound, 0);
}
- (NSRange)rangeOfCharacterFromSet:(NSCharacterSet *)set options:(NSStringCompareOptions)options {
    return [self rangeOfCharacterFromSet:set options:options range:NSMakeRange(0, [self length])];
}
- (NSRange)rangeOfCharacterFromSet:(NSCharacterSet *)set { return [self rangeOfCharacterFromSet:set options:0]; }

- (NSRange)rangeOfComposedCharacterSequenceAtIndex:(NSUInteger)index {
    if (index >= [self length])
        TqRaise(TqRangeException, "*** -[%s rangeOfComposedCharacterSequenceAtIndex:]: The index %lu is invalid",
                object_getClassName(self), index);
    return ns(TqClusterRange((CFStringRef)self, (CFIndex)index, true));
}

- (NSRange)rangeOfComposedCharacterSequencesForRange:(NSRange)range {
    NSUInteger length = [self length];
    TQ_CHECK_RANGE(range, length);
    NSUInteger start = range.location, end = NSMaxRange(range);
    if (start < length) { /* a range of no length has the sequence that it is in */
        NSRange first = [self rangeOfComposedCharacterSequenceAtIndex:start];
        start = first.location;
        if (range.length == 0)
            end = NSMaxRange(first);
    }
    if (range.length)
        end = NSMaxRange([self rangeOfComposedCharacterSequenceAtIndex:end - 1]);
    return NSMakeRange(start, end - start);
}

/* ---- Making others from it */

- (NSString *)stringByAppendingString:(NSString *)string {
    TQ_CHECK_NIL(string);
    TqReader a, b;
    TqReaderOpen(&a, (CFStringRef)self);
    TqReaderOpen(&b, (CFStringRef)string);
    TQ_UNITS(text);
    TqUnitsRoom(&text, a.length + b.length);
    TqUnitsPutRange(&text, &a, CFRangeMake(0, a.length));
    TqUnitsPutRange(&text, &b, CFRangeMake(0, b.length));
    return autoreleased(TqStringCreateText(NULL, &text));
}

- (NSString *)stringByAppendingFormat:(NSString *)format, ... {
    TQ_CHECK_NIL(format);
    NSMutableString *copy = [[self mutableCopy] autorelease];
    va_list arguments;
    va_start(arguments, format);
    TqFormat((CFMutableStringRef)copy, (CFStringRef)format, NULL, arguments);
    va_end(arguments);
    return [[copy copy] autorelease];
}

- (NSString *)stringByReplacingCharactersInRange:(NSRange)range withString:(NSString *)string {
    TQ_CHECK_NIL(string);
    TQ_CHECK_RANGE(range, [self length]);
    TqReader a, b;
    TqReaderOpen(&a, (CFStringRef)self);
    TqReaderOpen(&b, (CFStringRef)string);
    CFIndex after = (CFIndex)NSMaxRange(range);
    TQ_UNITS(text);
    TqUnitsPutRange(&text, &a, CFRangeMake(0, (CFIndex)range.location));
    TqUnitsPutRange(&text, &b, CFRangeMake(0, b.length));
    TqUnitsPutRange(&text, &a, CFRangeMake(after, a.length - after));
    return autoreleased(TqStringCreateText(NULL, &text));
}

- (NSString *)stringByReplacingOccurrencesOfString:(NSString *)target withString:(NSString *)replacement
                                           options:(NSStringCompareOptions)options range:(NSRange)range {
    TQ_CHECK_NIL(target);
    TQ_CHECK_NIL(replacement);
    TQ_CHECK_RANGE(range, [self length]);
    NSMutableString *copy = [[self mutableCopy] autorelease];
    if (![copy replaceOccurrencesOfString:target withString:replacement options:options range:range])
        return [[self copy] autorelease];
    return [[copy copy] autorelease];
}

- (NSString *)stringByReplacingOccurrencesOfString:(NSString *)target withString:(NSString *)replacement {
    return [self stringByReplacingOccurrencesOfString:target withString:replacement options:0
                                                range:NSMakeRange(0, [self length])];
}

- (NSString *)tq_withCase:(TqCaseMapping)mapping {
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    TQ_UNITS(text);
    TqChangeCase(&text, &reader, mapping);
    return autoreleased(TqStringCreateText(NULL, &text));
}
- (NSString *)uppercaseString { return [self tq_withCase:TqToUpper]; }
- (NSString *)lowercaseString { return [self tq_withCase:TqToLower]; }
- (NSString *)capitalizedString { return [self tq_withCase:TqToTitle]; }

- (NSString *)tq_withCase:(TqCaseMapping)mapping localeCase:(TqLocaleCase)to in:(TqLocale *)locale {
    CFStringRef string = TqCreateInCase((CFStringRef)self, to, locale);
    return string ? [(NSString *)string autorelease] : [self tq_withCase:mapping];
}
- (NSString *)uppercaseStringWithLocale:(NSLocale *)locale { return [self tq_withCase:TqToUpper localeCase:TqLocaleUpper in:TqLocaleOf(locale)]; }
- (NSString *)lowercaseStringWithLocale:(NSLocale *)locale { return [self tq_withCase:TqToLower localeCase:TqLocaleLower in:TqLocaleOf(locale)]; }
- (NSString *)capitalizedStringWithLocale:(NSLocale *)locale { return [self tq_withCase:TqToTitle localeCase:TqLocaleTitle in:TqLocaleOf(locale)]; }
- (NSString *)stringByApplyingTransform:(NSStringTransform)transform reverse:(BOOL)reverse {
    CFMutableStringRef text = CFStringCreateMutableCopy(NULL, 0, (CFStringRef)self);
    if (CFStringTransform(text, NULL, (CFStringRef)transform, reverse))
        return [(NSString *)text autorelease];
    CFRelease(text);
    return nil;
}
- (NSString *)localizedUppercaseString { return [self uppercaseStringWithLocale:(id)TqLocaleCurrent()]; }
- (NSString *)localizedLowercaseString { return [self lowercaseStringWithLocale:(id)TqLocaleCurrent()]; }
- (NSString *)localizedCapitalizedString { return [self capitalizedStringWithLocale:(id)TqLocaleCurrent()]; }

- (NSString *)tq_normalized:(TqNormalForm)form {
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    TQ_UNITS(text);
    TqNormalize(&text, &reader, form);
    return autoreleased(TqStringCreateText(NULL, &text));
}
- (NSString *)decomposedStringWithCanonicalMapping { return [self tq_normalized:TqFormD]; }
- (NSString *)precomposedStringWithCanonicalMapping { return [self tq_normalized:TqFormC]; }
- (NSString *)decomposedStringWithCompatibilityMapping { return [self tq_normalized:TqFormKD]; }
- (NSString *)precomposedStringWithCompatibilityMapping { return [self tq_normalized:TqFormKC]; }

- (NSString *)stringByFoldingWithOptions:(NSStringCompareOptions)options locale:(id)locale {
    (void)locale;
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    TQ_UNITS(text);
    TqFold(&text, &reader, options);
    return autoreleased(TqStringCreateText(NULL, &text));
}

/* The parts between those of string that next finds in a range. */
static NSArray *parts_between(NSString *string, NSRange (^next)(NSRange)) {
    NSMutableArray *parts = [NSMutableArray array];
    NSUInteger start = 0, length = [string length];
    for (;;) {
        NSRange found = next(NSMakeRange(start, length - start));
        if (!found.length) {
            [parts addObject:[string substringFromIndex:start]];
            return parts;
        }
        [parts addObject:[string substringWithRange:NSMakeRange(start, found.location - start)]];
        start = NSMaxRange(found);
    }
}
- (NSArray *)componentsSeparatedByString:(NSString *)separator {
    TQ_CHECK_NIL(separator);
    return parts_between(self, ^(NSRange range) { return [self rangeOfString:separator options:0 range:range]; });
}
- (NSArray *)componentsSeparatedByCharactersInSet:(NSCharacterSet *)set {
    TQ_CHECK_NIL(set);
    return parts_between(self, ^(NSRange range) { return [self rangeOfCharacterFromSet:set options:0 range:range]; });
}

/* Unit by unit, as on a Mac: a character of two units is not trimmed. */
- (NSString *)stringByTrimmingCharactersInSet:(NSCharacterSet *)set {
    TQ_CHECK_NIL(set);
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    CFIndex start = 0, end = reader.length;
    while (start < end && CFCharacterSetIsCharacterMember((CFCharacterSetRef)set, TqRead(&reader, start)))
        start++;
    while (end > start && CFCharacterSetIsCharacterMember((CFCharacterSetRef)set, TqRead(&reader, end - 1)))
        end--;
    return autoreleased(TqStringCreateRange(NULL, &reader, CFRangeMake(start, end - start)));
}

- (NSString *)stringByPaddingToLength:(NSUInteger)length withString:(NSString *)padding startingAtIndex:(NSUInteger)index {
    NSUInteger now = [self length];
    if (length <= now)
        return [self substringToIndex:length];
    if (![padding length])
        TqRaise(TqInvalidArgument, "*** -[%s %s]: nil or empty padString", object_getClassName(self), sel_getName(_cmd));
    if (index >= [padding length])
        TqRaise(TqRangeException, "*** -[%s %s]: index %lu out of range", object_getClassName(self), sel_getName(_cmd), index);
    NSMutableString *copy = [[self mutableCopy] autorelease];
    CFStringPad((CFMutableStringRef)copy, (CFStringRef)padding, (CFIndex)length, (CFIndex)index);
    return [[copy copy] autorelease];
}

/* ---- Lines */

- (void)getLineStart:(NSUInteger *)start end:(NSUInteger *)end contentsEnd:(NSUInteger *)contents forRange:(NSRange)range {
    TQ_CHECK_RANGE(range, [self length]);
    CFStringGetLineBounds((CFStringRef)self, cf(range), (CFIndex *)start, (CFIndex *)end, (CFIndex *)contents);
}
- (NSRange)lineRangeForRange:(NSRange)range {
    NSUInteger start, end;
    [self getLineStart:&start end:&end contentsEnd:NULL forRange:range];
    return NSMakeRange(start, end - start);
}
- (void)getParagraphStart:(NSUInteger *)start end:(NSUInteger *)end contentsEnd:(NSUInteger *)contents forRange:(NSRange)range {
    TQ_CHECK_RANGE(range, [self length]);
    CFStringGetParagraphBounds((CFStringRef)self, cf(range), (CFIndex *)start, (CFIndex *)end, (CFIndex *)contents);
}
- (NSRange)paragraphRangeForRange:(NSRange)range {
    NSUInteger start, end;
    [self getParagraphStart:&start end:&end contentsEnd:NULL forRange:range];
    return NSMakeRange(start, end - start);
}

/* The part that has the index, and what encloses it. */
- (NSRange)tq_partAt:(NSUInteger)index kind:(NSStringEnumerationOptions)kind enclosing:(NSRange *)enclosing {
    NSUInteger start, end, contents;
    if (kind == NSStringEnumerationByComposedCharacterSequences)
        return *enclosing = [self rangeOfComposedCharacterSequenceAtIndex:index];
    if (kind == NSStringEnumerationByLines)
        [self getLineStart:&start end:&end contentsEnd:&contents forRange:NSMakeRange(index, 0)];
    else
        [self getParagraphStart:&start end:&end contentsEnd:&contents forRange:NSMakeRange(index, 0)];
    *enclosing = NSMakeRange(start, end - start);
    return NSMakeRange(start, contents - start);
}

static void close_breaker(TqBreaker **breaker) { TqBreakerClose(*breaker); }

/* Words and sentences (docs/lld/locale-seam.md §7). What encloses a word goes to the next one. */
- (void)tq_enumerateIn:(NSRange)range options:(NSStringEnumerationOptions)options
            usingBlock:(void (^)(NSString *, NSRange, NSRange, BOOL *))block {
    TQ_UNITS(text);
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    TqUnitsPutRange(&text, &reader, cf(range));
    bool words = (options & 0xFF) == NSStringEnumerationByWords, backwards = options & NSStringEnumerationReverse;
    TqLocale *locale = options & NSStringEnumerationLocalized ? TqLocaleCurrent() : TqLocaleOf([NSLocale systemLocale]);
    __attribute__((cleanup(close_breaker))) TqBreaker *breaker =
        TqBreakerOpen(TqLocaleName(locale), words ? TqBreakWords : TqBreakSentences, text.units, text.length);
    if (!breaker)
        return;
    NSMutableData *ranges = [NSMutableData data]; /* two for each part, since the block may come back here */
    for (CFIndex start = 0, end; start < text.length; start = end) {
        end = TqBreakAfter(breaker, start);
        if (end <= start)
            end = text.length;
        NSRange pair[2] = {NSMakeRange(range.location + (NSUInteger)start, (NSUInteger)(end - start)), {0, 0}};
        pair[1] = pair[0];
        if (!words || TqBreakIsWord(breaker))
            [ranges appendBytes:pair length:sizeof pair];
        else if ([ranges length])
            ((NSRange *)[ranges mutableBytes])[[ranges length] / sizeof(NSRange) - 1].length += pair[0].length;
    }
    const NSRange *found = [ranges bytes];
    NSUInteger count = [ranges length] / sizeof(NSRange) / 2;
    BOOL stop = NO;
    for (NSUInteger i = 0; i < count && !stop; i++) {
        const NSRange *pair = found + 2 * (backwards ? count - 1 - i : i);
        @autoreleasepool {
            block(options & NSStringEnumerationSubstringNotRequired ? nil : [self substringWithRange:pair[0]], pair[0], pair[1], &stop);
        }
    }
}

- (void)enumerateSubstringsInRange:(NSRange)range options:(NSStringEnumerationOptions)options
                        usingBlock:(void (^)(NSString *, NSRange, NSRange, BOOL *))block {
    TQ_CHECK_NIL(block);
    TQ_CHECK_RANGE(range, [self length]);
    NSStringEnumerationOptions kind = options & 0xFF;
    if (kind == NSStringEnumerationByWords || kind == NSStringEnumerationBySentences)
        return [self tq_enumerateIn:range options:options usingBlock:block];
    BOOL stop = NO;
    NSUInteger low = range.location, high = NSMaxRange(range);
    while (low < high && !stop) {
        NSRange enclosing, part = [self tq_partAt:options & NSStringEnumerationReverse ? high - 1 : low kind:kind
                                        enclosing:&enclosing];
        part = NSIntersectionRange(part, range);
        enclosing = NSIntersectionRange(enclosing, range);
        if (part.length == 0)
            part.location = enclosing.location;
        if (options & NSStringEnumerationReverse)
            high = enclosing.location;
        else
            low = NSMaxRange(enclosing);
        @autoreleasepool {
            block(options & NSStringEnumerationSubstringNotRequired ? nil : [self substringWithRange:part], part,
                  enclosing, &stop);
        }
    }
}

- (void)enumerateLinesUsingBlock:(void (^)(NSString *, BOOL *))block {
    TQ_CHECK_NIL(block);
    [self enumerateSubstringsInRange:NSMakeRange(0, [self length]) options:NSStringEnumerationByLines
                          usingBlock:^(NSString *line, NSRange range, NSRange enclosing, BOOL *stop) {
        (void)range, (void)enclosing;
        block(line, stop);
    }];
}

/* ---- Numbers */

- (int)intValue { return (int)TqStringInteger((CFStringRef)self, INT_MIN, INT_MAX); }
- (NSInteger)integerValue { return TqStringInteger((CFStringRef)self, INT64_MIN, INT64_MAX); }
- (long long)longLongValue { return TqStringInteger((CFStringRef)self, INT64_MIN, INT64_MAX); }
- (double)doubleValue { return TqStringDouble((CFStringRef)self); }
- (float)floatValue { return (float)TqStringDouble((CFStringRef)self); }
- (BOOL)boolValue { return TqStringBoolean((CFStringRef)self); }

/* ---- Bytes */

+ (NSStringEncoding)defaultCStringEncoding { return NSMacOSRomanStringEncoding; }

- (const char *)cStringUsingEncoding:(NSStringEncoding)encoding {
    CFStringEncoding known = TqEncodingFromNS(encoding);
    const char *direct = CFStringGetCStringPtr((CFStringRef)self, known);
    if (direct)
        return direct;
    char *copy = TqCopyCString((CFStringRef)self, known);
    return copy ? TqAutoreleasedBytes(copy) : NULL;
}
- (const char *)UTF8String { return [self cStringUsingEncoding:NSUTF8StringEncoding]; }

- (BOOL)getFileSystemRepresentation:(char *)buffer maxLength:(NSUInteger)size {
    CFStringRef string = (CFStringRef)self;
    return [self length] && [self rangeOfString:@"\0" options:NSLiteralSearch].location == NSNotFound
        && CFStringGetFileSystemRepresentation(string, buffer, (CFIndex)MIN(size, (NSUInteger)LONG_MAX));
}

- (const char *)fileSystemRepresentation {
    if (![self length])
        TqRaise(TqInvalidArgument, "*** -[NSString fileSystemRepresentation]: Cannot form file system representation of empty string");
    CFIndex size = CFStringGetMaximumSizeOfFileSystemRepresentation((CFStringRef)self);
    char *bytes = malloc((size_t)size);
    if (!bytes)
        TqFail("no memory for a path of %ld bytes", (long)size);
    TqAutoreleasedBytes(bytes);
    if (![self getFileSystemRepresentation:bytes maxLength:(NSUInteger)size])
        TqRaise(TqInvalidArgument, "*** -[NSString fileSystemRepresentation]: Unable to form file system representation for string");
    return bytes;
}
- (const char *)cString { return [self cStringUsingEncoding:[NSString defaultCStringEncoding]]; }

- (NSData *)dataUsingEncoding:(NSStringEncoding)encoding allowLossyConversion:(BOOL)lossy {
    CFStringEncoding known = TqEncodingFromNS(encoding);
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    CFRange all = {0, reader.length};
    TqLoss loss = lossy ? TqLossTable : TqLossNone;
    TqConversion counted = TqEncode(&reader, all, known, loss, 0, NULL, 0);
    if (counted.end != TqConverted)
        return nil;
    uint8_t mark[4];
    int before = TqByteOrderMarkOf(known, mark);
    uint8_t *bytes = malloc((size_t)(before + counted.written) + 1);
    if (!bytes)
        TqFail("no memory for %ld bytes", counted.written);
    memcpy(bytes, mark, (size_t)before);
    TqEncode(&reader, all, known, loss, 0, bytes + before, counted.written);
    return [NSData dataWithBytesNoCopy:bytes length:(NSUInteger)(before + counted.written)];
}
- (NSData *)dataUsingEncoding:(NSStringEncoding)encoding {
    return [self dataUsingEncoding:encoding allowLossyConversion:NO];
}

- (BOOL)getCString:(char *)buffer maxLength:(NSUInteger)size encoding:(NSStringEncoding)encoding {
    return CFStringGetCString((CFStringRef)self, buffer, size > LONG_MAX ? LONG_MAX : (CFIndex)size, TqEncodingFromNS(encoding));
}

- (BOOL)getBytes:(void *)buffer maxLength:(NSUInteger)size usedLength:(NSUInteger *)used encoding:(NSStringEncoding)encoding
         options:(NSStringEncodingConversionOptions)options range:(NSRange)range remainingRange:(NSRangePointer)left {
    TQ_CHECK_RANGE(range, [self length]);
    CFStringEncoding known = TqEncodingFromNS(encoding);
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    uint8_t mark[4];
    NSUInteger before = options & NSStringEncodingConversionExternalRepresentation ? (NSUInteger)TqByteOrderMarkOf(known, mark) : 0;
    TqConversion done = {0, 0, TqNoRoom};
    if (size == 0 || !buffer) { /* it is asked how much there would be, as on a Mac */
        size = LONG_MAX;
        buffer = NULL;
    }
    if (size >= before) {
        if (buffer)
            memcpy(buffer, mark, before);
        done = TqEncode(&reader, cf(range), known, options & NSStringEncodingConversionAllowLossy ? TqLossTable : TqLossNone,
                        0, buffer ? (uint8_t *)buffer + before : NULL, size > LONG_MAX ? LONG_MAX : (CFIndex)(size - before));
    }
    if (used)
        *used = done.read ? before + (NSUInteger)done.written : 0;
    if (left)
        *left = NSMakeRange(range.location + (NSUInteger)done.read, range.length - (NSUInteger)done.read);
    return done.read > 0;
}

- (NSUInteger)maximumLengthOfBytesUsingEncoding:(NSStringEncoding)encoding {
    return (NSUInteger)CFStringGetMaximumSizeForEncoding((CFIndex)[self length], TqEncodingFromNS(encoding));
}

- (NSUInteger)lengthOfBytesUsingEncoding:(NSStringEncoding)encoding {
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    TqConversion counted = TqEncode(&reader, CFRangeMake(0, reader.length), TqEncodingFromNS(encoding), TqLossNone, 0, NULL, 0);
    return counted.end == TqConverted ? (NSUInteger)counted.written : 0;
}

/* Of UTF-8 it is said without a look, as on a Mac: half a pair cannot be converted. */
- (BOOL)canBeConvertedToEncoding:(NSStringEncoding)encoding {
    if (encoding == NSUTF8StringEncoding)
        return YES;
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    return TqEncode(&reader, CFRangeMake(0, reader.length), TqEncodingFromNS(encoding), TqLossNone, 0, NULL, 0).end == TqConverted;
}

- (NSStringEncoding)fastestEncoding {
    return CFStringConvertEncodingToNSStringEncoding(CFStringGetFastestEncoding((CFStringRef)self));
}
- (NSStringEncoding)smallestEncoding {
    return CFStringConvertEncodingToNSStringEncoding(CFStringGetSmallestEncoding((CFStringRef)self));
}

- (NSString *)description { return self; }

/* ---- Percent signs */

static void put_escaped(TqUnits *text, uint8_t byte) {
    static const char digits[] = "0123456789ABCDEF";
    TqUnitsPut(text, '%');
    TqUnitsPut(text, (uint8_t)digits[byte >> 4]);
    TqUnitsPut(text, (uint8_t)digits[byte & 15]);
}

- (NSString *)stringByAddingPercentEncodingWithAllowedCharacters:(NSCharacterSet *)allowed {
    char *bytes = TqCopyCString((CFStringRef)self, kCFStringEncodingUTF8);
    if (!bytes)
        return nil;
    TqAutoreleasedBytes(bytes);
    NSUInteger length = [self lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    TQ_UNITS(text);
    for (NSUInteger i = 0; i < length; i++) {
        uint8_t byte = (uint8_t)bytes[i];
        if (byte < 0x80 && [allowed characterIsMember:byte])
            TqUnitsPut(&text, byte);
        else
            put_escaped(&text, byte);
    }
    return autoreleased(TqStringCreateText(NULL, &text));
}

static int hexadecimal(UniChar c) {
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}

- (NSString *)tq_withoutPercents:(CFStringEncoding)encoding {
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    char *plain = TqCopyCString((CFStringRef)self, encoding);
    if (!plain)
        return nil;
    TqAutoreleasedBytes(plain);
    CFIndex length = TqEncode(&reader, CFRangeMake(0, reader.length), encoding, TqLossNone, 0, NULL, 0).written, count = 0;
    for (CFIndex i = 0; i < length; i++) {
        if (plain[i] == '%') {
            int high = i + 2 < length ? hexadecimal((uint8_t)plain[i + 1]) : -1;
            int low = high >= 0 ? hexadecimal((uint8_t)plain[i + 2]) : -1;
            if (low < 0)
                return nil;
            plain[count++] = (char)(high << 4 | low);
            i += 2;
        } else {
            plain[count++] = plain[i];
        }
    }
    CFStringRef made = TqDecode(NULL, (const uint8_t *)plain, count, encoding, TqMarkIsText);
    return made ? autoreleased(made) : nil;
}
- (NSString *)stringByRemovingPercentEncoding { return [self tq_withoutPercents:kCFStringEncodingUTF8]; }
- (NSString *)stringByReplacingPercentEscapesUsingEncoding:(NSStringEncoding)encoding {
    return [self tq_withoutPercents:TqEncodingFromNS(encoding)];
}

- (NSString *)stringByAddingPercentEscapesUsingEncoding:(NSStringEncoding)encoding {
    NSData *data = [self dataUsingEncoding:encoding];
    if (!data)
        return nil;
    const uint8_t *bytes = [data bytes];
    TQ_UNITS(text);
    for (NSUInteger i = 0; i < [data length]; i++) {
        uint8_t byte = bytes[i];
        if (byte <= ' ' || byte >= 0x7F || strchr("\"#%<>[\\]^`{|}", byte))
            put_escaped(&text, byte);
        else
            TqUnitsPut(&text, byte);
    }
    return autoreleased(TqStringCreateText(NULL, &text));
}

@end

@implementation NSMutableString

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSMutableString class] ? (id)&mutable_placeholder : [super allocWithZone:zone];
}

- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)string {
    (void)range, (void)string;
    TqRaise(TqInvalidArgument, "*** -replaceCharactersInRange:withString: only defined for abstract class.  "
            "Define -[%s replaceCharactersInRange:withString:]!", object_getClassName(self));
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)self);
    return (id)TqStringCreateRange(NULL, &reader, CFRangeMake(0, reader.length));
}

- (NSMutableString *)initWithCapacity:(NSUInteger)capacity {
    if (object_getClass(self) == (Class)TQ_CLASS_ADDRESS(TqMutableStringPlaceholder))
        return (id)TqMutableStringCreate(NULL, capacity > LONG_MAX ? LONG_MAX : (CFIndex)capacity);
    return [self init];
}
+ (NSMutableString *)stringWithCapacity:(NSUInteger)capacity { return [[[self alloc] initWithCapacity:capacity] autorelease]; }

- (BOOL)applyTransform:(NSStringTransform)transform reverse:(BOOL)reverse range:(NSRange)range updatedRange:(NSRangePointer)result {
    TQ_CHECK_RANGE(range, [self length]);
    CFMutableStringRef part = CFStringCreateMutable(NULL, 0);
    CFStringAppend(part, (CFStringRef)[self substringWithRange:range]);
    BOOL done = CFStringTransform(part, NULL, (CFStringRef)transform, reverse);
    if (done) {
        [self replaceCharactersInRange:range withString:(NSString *)part];
        if (result)
            *result = NSMakeRange(range.location, (NSUInteger)CFStringGetLength(part));
    }
    CFRelease(part);
    return done;
}

- (void)insertString:(NSString *)string atIndex:(NSUInteger)index {
    TQ_CHECK_NIL(string);
    if (index > [self length])
        TqRaiseRange(self, sel_getName(_cmd));
    [self replaceCharactersInRange:NSMakeRange(index, 0) withString:string];
}

- (void)deleteCharactersInRange:(NSRange)range {
    TQ_CHECK_RANGE(range, [self length]);
    [self replaceCharactersInRange:range withString:@""];
}

- (void)appendString:(NSString *)string {
    TQ_CHECK_NIL(string);
    [self replaceCharactersInRange:NSMakeRange([self length], 0) withString:string];
}

- (void)appendFormat:(NSString *)format, ... {
    TQ_CHECK_NIL(format);
    va_list arguments;
    va_start(arguments, format);
    TqFormat((CFMutableStringRef)self, (CFStringRef)format, NULL, arguments);
    va_end(arguments);
}

- (void)setString:(NSString *)string {
    TQ_CHECK_NIL(string);
    [self replaceCharactersInRange:NSMakeRange(0, [self length]) withString:string];
}

- (NSUInteger)replaceOccurrencesOfString:(NSString *)target withString:(NSString *)replacement
                                 options:(NSStringCompareOptions)options range:(NSRange)range {
    TQ_CHECK_NIL(target);
    TQ_CHECK_NIL(replacement);
    TQ_CHECK_RANGE(range, [self length]);
    if (options & NSRegularExpressionSearch)
        return (NSUInteger)TqReplacePattern((CFMutableStringRef)self, (CFStringRef)target, (CFStringRef)replacement, cf(range), options);
    return (NSUInteger)TqReplaceAll((CFMutableStringRef)self, (CFStringRef)target, (CFStringRef)replacement, cf(range), options);
}

@end
