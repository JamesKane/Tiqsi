/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/locale-seam.md §11 */
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>

#include "TqArchive.h"
#include "TqPattern.h"
#include "TqRuntime.h"

/* ---- What was found */

@interface TqRegexResult : NSTextCheckingResult {
@public
    NSRegularExpression *_regex;
    NSUInteger _count;
    NSRange *_ranges;
}
@end

@implementation NSTextCheckingResult
- (NSTextCheckingType)resultType { return 0; }
- (NSRange)range { return NSMakeRange(NSNotFound, 0); }
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
@end
@implementation NSTextCheckingResult (NSTextCheckingResultOptional)
- (NSRegularExpression *)regularExpression { return nil; }
- (NSUInteger)numberOfRanges { return 1; }
- (NSRange)rangeAtIndex:(NSUInteger)index {
    if (index >= [self numberOfRanges])
        TqRaise(TqInvalidArgument, "-[%s rangeAtIndex:]: index %lu out of range", class_getName([self class]), (unsigned long)index);
    return [self range];
}
- (NSRange)rangeWithName:(NSString *)name {
    (void)name;
    return NSMakeRange(NSNotFound, 0);
}
- (NSTextCheckingResult *)resultByAdjustingRangesWithOffset:(NSInteger)offset {
    (void)offset;
    return [[self retain] autorelease];
}
@end
@implementation NSTextCheckingResult (NSTextCheckingResultCreation)
+ (NSTextCheckingResult *)regularExpressionCheckingResultWithRanges:(NSRangePointer)ranges count:(NSUInteger)count
                                                  regularExpression:(NSRegularExpression *)regex {
    TqRegexResult *made = [[[TqRegexResult alloc] init] autorelease];
    made->_regex = [regex retain];
    made->_count = count;
    made->_ranges = malloc((count + 1) * sizeof *ranges);
    memcpy(made->_ranges, ranges, count * sizeof *ranges);
    return made;
}
@end

@implementation TqRegexResult
- (void)dealloc {
    [_regex release];
    free(_ranges);
    [super dealloc];
}
- (NSTextCheckingType)resultType { return NSTextCheckingTypeRegularExpression; }
- (NSRange)range { return _count ? _ranges[0] : NSMakeRange(NSNotFound, 0); }
- (NSRegularExpression *)regularExpression { return _regex; }
- (NSUInteger)numberOfRanges { return _count; }
- (NSRange)rangeAtIndex:(NSUInteger)index { return index < _count ? _ranges[index] : [super rangeAtIndex:index]; }
- (NSRange)rangeWithName:(NSString *)name {
    int number = -1;
    if (name) {
        const char *error;
        TqPattern *pattern = TqPatternCopyCached((CFStringRef)[_regex pattern], (unsigned)[_regex options], &error);
        if (pattern)
            number = TqPatternGroupNamed(pattern, [name UTF8String]);
        TqPatternRelease(pattern);
    }
    return number >= 0 && (NSUInteger)number < _count ? _ranges[number] : NSMakeRange(NSNotFound, 0);
}
- (NSTextCheckingResult *)resultByAdjustingRangesWithOffset:(NSInteger)offset {
    for (NSUInteger i = 0; i < _count; i++)
        if (_ranges[i].location != NSNotFound && offset < 0 && _ranges[i].location < (NSUInteger)-offset)
            TqRaise(TqInvalidArgument, "-[%s resultByAdjustingRangesWithOffset:]: %ld invalid offset for range {%lu, %lu}", class_getName([self class]),
                    (long)offset, (unsigned long)_ranges[i].location, (unsigned long)_ranges[i].length);
    TqRegexResult *made = (TqRegexResult *)[NSTextCheckingResult regularExpressionCheckingResultWithRanges:_ranges count:_count regularExpression:_regex];
    for (NSUInteger i = 0; i < _count; i++)
        if (_ranges[i].location != NSNotFound)
            made->_ranges[i].location += (NSUInteger)offset;
    return made;
}
- (BOOL)isEqual:(id)other {
    if (![other isKindOfClass:[TqRegexResult class]])
        return NO;
    TqRegexResult *that = other;
    if (_count != that->_count || ![_regex isEqual:that->_regex])
        return NO;
    for (NSUInteger i = 0; i < _count; i++)
        if (!NSEqualRanges(_ranges[i], that->_ranges[i]))
            return NO;
    return YES;
}
- (NSUInteger)hash { return [self range].location ^ [self range].length << 16; }
- (NSString *)description { return [NSString stringWithFormat:@"%@%@{%@}", [super description], NSStringFromRange([self range]), _regex]; }
@end

/* ---- The expression */

@implementation NSRegularExpression

+ (NSRegularExpression *)regularExpressionWithPattern:(NSString *)pattern options:(NSRegularExpressionOptions)options error:(NSError **)error {
    return [[[self alloc] initWithPattern:pattern options:options error:error] autorelease];
}
- (instancetype)initWithPattern:(NSString *)pattern options:(NSRegularExpressionOptions)options error:(NSError **)error {
    if (!pattern)
        TqRaise(TqInvalidArgument, "*** -[%s initWithPattern:options:error:]: nil argument", class_getName([self class]));
    if (!(self = [super init]))
        return nil;
    _tq_text = [pattern copy];
    _tq_options = options;
    _tq_compiled = TqPatternCreate((CFStringRef)_tq_text, (unsigned)options, NULL);
    if (_tq_compiled)
        return self;
    if (error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFormattingError userInfo:@{@"NSInvalidValue" : _tq_text}];
    [self release];
    return nil;
}
- (void)dealloc {
    TqPatternRelease(_tq_compiled);
    [_tq_text release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (NSString *)pattern { return _tq_text; }
- (NSRegularExpressionOptions)options { return _tq_options; }
- (NSUInteger)numberOfCaptureGroups { return (NSUInteger)TqPatternGroups(_tq_compiled); }
- (BOOL)isEqual:(id)other {
    return self == other || ([other isKindOfClass:[NSRegularExpression class]] && [other options] == _tq_options && [[other pattern] isEqualToString:_tq_text]);
}
- (NSUInteger)hash { return [_tq_text hash] ^ _tq_options; }
- (NSString *)description { return [NSString stringWithFormat:@"%@ %@ 0x%lx", [super description], _tq_text, (unsigned long)_tq_options]; }

static NSString *escape(NSString *string, const char *which) {
    NSMutableString *result = [NSMutableString string];
    NSUInteger length = [string length];
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [string characterAtIndex:i];
        if (c && c < 128 && strchr(which, c))
            [result appendString:@"\\"];
        [result appendString:[NSString stringWithCharacters:&c length:1]];
    }
    return result;
}
+ (NSString *)escapedPatternForString:(NSString *)string { return escape(string, "*?+[(){}^$|\\./"); }

@end

@implementation NSRegularExpression (NSMatching)

/* All the others go through this one, which a subclass may override. */
- (void)enumerateMatchesInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range
                      usingBlock:(void (^)(NSTextCheckingResult *, NSMatchingFlags, BOOL *))block {
    if (!string)
        TqRaise(TqInvalidArgument, "*** -[%s enumerateMatchesInString:options:range:usingBlock:]: nil argument", class_getName([self class]));
    if (range.location > [string length] || range.length > [string length] - range.location)
        TqRaise(TqRangeException, "*** -[%s enumerateMatchesInString:options:range:usingBlock:]: Range or index out of bounds", class_getName([self class]));
    TqPatternRun(_tq_compiled, (CFStringRef)string, CFRangeMake((CFIndex)range.location, (CFIndex)range.length), (unsigned)options,
                 ^bool(const CFRange *ranges, int count, unsigned flags) {
        BOOL stop = NO;
        @autoreleasepool {
            NSTextCheckingResult *result = nil;
            if (count) {
                NSRange found[count];
                for (int i = 0; i < count; i++)
                    found[i] = ranges[i].location == kCFNotFound ? NSMakeRange(NSNotFound, 0)
                                                                 : NSMakeRange((NSUInteger)ranges[i].location, (NSUInteger)ranges[i].length);
                result = [NSTextCheckingResult regularExpressionCheckingResultWithRanges:found count:(NSUInteger)count regularExpression:self];
            }
            block(result, flags, &stop);
        }
        return !stop;
    });
}
- (NSArray *)matchesInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range {
    NSMutableArray *all = [NSMutableArray array];
    [self enumerateMatchesInString:string options:options & ~(NSUInteger)3 range:range usingBlock:^(NSTextCheckingResult *result, NSMatchingFlags flags, BOOL *stop) {
        (void)flags, (void)stop;
        if (result)
            [all addObject:result];
    }];
    return all;
}
- (NSUInteger)numberOfMatchesInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range {
    __block NSUInteger count = 0;
    [self enumerateMatchesInString:string options:options & ~(NSUInteger)3 range:range usingBlock:^(NSTextCheckingResult *result, NSMatchingFlags flags, BOOL *stop) {
        (void)flags, (void)stop;
        count += result != nil;
    }];
    return count;
}
- (NSTextCheckingResult *)firstMatchInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range {
    __block NSTextCheckingResult *first = nil;
    [self enumerateMatchesInString:string options:options & ~(NSUInteger)3 range:range usingBlock:^(NSTextCheckingResult *result, NSMatchingFlags flags, BOOL *stop) {
        (void)flags;
        first = [result retain];
        *stop = YES;
    }];
    return [first autorelease];
}
- (NSRange)rangeOfFirstMatchInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range {
    NSTextCheckingResult *first = [self firstMatchInString:string options:options range:range];
    return first ? [first range] : NSMakeRange(NSNotFound, 0);
}
@end

@implementation NSRegularExpression (NSReplacement)
+ (NSString *)escapedTemplateForString:(NSString *)string { return escape(string, "$\\"); }
- (NSString *)replacementStringForResult:(NSTextCheckingResult *)result inString:(NSString *)string offset:(NSInteger)offset template:(NSString *)template {
    int count = (int)[result numberOfRanges];
    CFRange ranges[count + 1];
    for (int i = 0; i < count; i++) {
        NSRange range = [result rangeAtIndex:(NSUInteger)i];
        ranges[i] = range.location == NSNotFound ? CFRangeMake(kCFNotFound, 0) : CFRangeMake((CFIndex)range.location + offset, (CFIndex)range.length);
    }
    return [(NSString *)TqPatternFill((CFStringRef)template, (CFStringRef)string, ranges, count) autorelease];
}
static NSUInteger replace(NSRegularExpression *self, NSMutableString *in, NSString *string, NSMatchingOptions options, NSRange range, NSString *template) {
    NSInteger moved = 0;
    NSArray *all = [self matchesInString:string options:options range:range];
    for (NSTextCheckingResult *each in all) {
        NSRange found = [each range];
        NSString *piece = [self replacementStringForResult:each inString:string offset:0 template:template];
        found.location += (NSUInteger)moved;
        [in replaceCharactersInRange:found withString:piece];
        moved += (NSInteger)[piece length] - (NSInteger)found.length;
    }
    return [all count];
}
#define CHECK(STRING, TEMPLATE)                                                                     \
    if (!STRING || !TEMPLATE)                                                                       \
    TqRaise(TqInvalidArgument, "*** -[%s %s]: nil argument", class_getName([self class]), sel_getName(_cmd))
- (NSString *)stringByReplacingMatchesInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range withTemplate:(NSString *)template {
    CHECK(string, template);
    NSMutableString *result = [[string mutableCopy] autorelease];
    replace(self, result, string, options, range, template);
    return result;
}
- (NSUInteger)replaceMatchesInString:(NSMutableString *)string options:(NSMatchingOptions)options range:(NSRange)range withTemplate:(NSString *)template {
    CHECK(string, template);
    return replace(self, string, [[string copy] autorelease], options, range, template);
}
@end

/* ---- In archives */

@implementation NSRegularExpression (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeObject:_tq_text forKey:@"NSPattern"];
    [coder encodeInteger:(NSInteger)_tq_options forKey:@"NSOptions"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSString *pattern = TqDecode(coder, [NSString class], @"NSPattern");
    NSInteger options = [coder decodeIntegerForKey:@"NSOptions"];
    if (!pattern) {
        TqDamaged(coder, @"a regular expression has no pattern");
        [self release];
        return nil;
    }
    NSError *error = nil;
    self = [self initWithPattern:pattern options:(NSRegularExpressionOptions)options error:&error];
    if (!self)
        TqDamaged(coder, @"the pattern of a regular expression is faulty");
    return self;
}
@end
@implementation NSTextCheckingResult (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSMutableArray *ranges = [NSMutableArray array];
    for (NSUInteger i = 0; i < [self numberOfRanges]; i++)
        [ranges addObject:[NSValue valueWithRange:[self rangeAtIndex:i]]];
    [coder encodeInteger:(NSInteger)[self range].location forKey:@"NSRangeLocation"];
    [coder encodeInteger:(NSInteger)[self range].length forKey:@"NSRangeLength"];
    [coder encodeObject:ranges forKey:@"NSRangeArray"];
    [coder encodeObject:[self regularExpression] forKey:@"NSRegularExpression"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSRegularExpression *regex = TqDecode(coder, [NSRegularExpression class], @"NSRegularExpression");
    NSArray *values = TqDecodeAny(coder, @[[NSArray class], [NSValue class]], @"NSRangeArray");
    NSUInteger count = [values isKindOfClass:[NSArray class]] ? [values count] : 0;
    NSRange *ranges = calloc(count + 1, sizeof *ranges);
    bool good = count && regex;
    for (NSUInteger i = 0; i < count && good; i++) {
        NSValue *value = [values objectAtIndex:i];
        if ((good = [value isKindOfClass:[NSValue class]] && !strcmp([value objCType], @encode(NSRange))))
            ranges[i] = [value rangeValue];
    }
    NSTextCheckingResult *made = nil;
    if (good)
        made = [[NSTextCheckingResult regularExpressionCheckingResultWithRanges:ranges count:count regularExpression:regex] retain];
    else
        TqDamaged(coder, @"the result of a regular expression has no ranges");
    free(ranges);
    [self release];
    return made;
}
@end
@implementation TqRegexResult (TqArchive)
- (NSArray *)tq_archivedNames { return @[@"NSSimpleRegularExpressionCheckingResult", @"NSRegularExpressionCheckingResult", @"NSTextCheckingResult", @"NSObject"]; }
@end
