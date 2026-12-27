/* SPDX-License-Identifier: BSD-2-Clause */
/* NSAttributedString, NSMutableAttributedString and CFAttributedString (docs/lld/attributed-runs.md). */
#include <CoreFoundation/CFAttributedString.h>
#import <Foundation/NSAttributedString.h>

#include <stdlib.h>
#include <string.h>

#include "TqCollections.h"
#include "TqRuntime.h"
#include "TqUncounted.h"

typedef struct {
    CFIndex end; /* it begins where the one before ends */
    NSDictionary *attributes;
} TqRun;

typedef struct {
    TqInstance base;
    NSString *string;
    TqRun *runs;
    CFIndex count, capacity;
    CFIndex last; /* the run that was asked for last, in a mutable one */
} TqAttributedLayout;

TQ_DECLARE_CLASS(TqAttributedString);
TQ_DECLARE_CLASS(TqMutableAttributedString);
TQ_DECLARE_CLASS(TqAttributedStringPlaceholder);
TQ_DECLARE_CLASS(TqMutableAttributedStringPlaceholder);
static const TqInstance placeholder = {TQ_CLASS_ADDRESS(TqAttributedStringPlaceholder), TqTypeAttributedString};
static const TqInstance mutable_placeholder = {TQ_CLASS_ADDRESS(TqMutableAttributedStringPlaceholder), TqTypeAttributedString};

/* ---- The runs */

static CFIndex start_of(const TqAttributedLayout *text, CFIndex run) { return run ? text->runs[run - 1].end : 0; }

/* The run that has the character at index, or the count if it is beyond them. */
static CFIndex run_at(const TqAttributedLayout *text, CFIndex index) {
    CFIndex low = 0, high = text->count;
    while (low < high) {
        CFIndex middle = low + (high - low) / 2;
        if (text->runs[middle].end > index)
            high = middle;
        else
            low = middle + 1;
    }
    return low;
}

/* Room for some at a place among the runs; or, if negative, that many fewer from it on. */
static void change_runs(TqAttributedLayout *text, CFIndex at, CFIndex more) {
    CFIndex total = text->count + more;
    if (total > text->capacity) {
        CFIndex capacity = MAX(total, text->capacity + text->capacity / 2 + 1);
        TqRun *runs = realloc(text->runs, (size_t)capacity * sizeof *runs);
        if (!runs)
            TqFail("no memory for the runs of an attributed string");
        text->runs = runs;
        text->capacity = capacity;
    }
    CFIndex from = more < 0 ? at - more : at;
    if (text->count > from)
        memmove(text->runs + from + more, text->runs + from, (size_t)(text->count - from) * sizeof *text->runs);
    text->count = total;
    text->last = 0;
}

/* The run that begins at index, after a cut if none did. */
static CFIndex cut(TqAttributedLayout *text, CFIndex index) {
    CFIndex run = run_at(text, index);
    if (run == text->count || start_of(text, run) == index)
        return run;
    change_runs(text, run, 1);
    text->runs[run] = (TqRun){index, [text->runs[run + 1].attributes retain]};
    return run + 1;
}

static void set_run(TqAttributedLayout *text, NSRange range, NSDictionary *attributes) {
    if (!range.length)
        return;
    NSDictionary *held = attributes ? [attributes copy] : [[NSDictionary alloc] init];
    CFIndex first = cut(text, (CFIndex)range.location), after = cut(text, (CFIndex)NSMaxRange(range));
    CFIndex gone = after - first;
    TQ_ROOM(old, gone);
    for (CFIndex i = 0; i < gone; i++)
        old[i] = text->runs[first + i].attributes;
    if (gone != 1)
        change_runs(text, first, 1 - gone);
    text->runs[first] = (TqRun){(CFIndex)NSMaxRange(range), held};
    for (CFIndex i = 0; i < gone; i++)
        [(id)old[i] release];
}

/* The text at range has become length characters. */
static void move_runs(TqAttributedLayout *text, NSRange range, CFIndex length) {
    CFIndex from = (CFIndex)range.location, end = (CFIndex)NSMaxRange(range), more = length - (CFIndex)range.length;
    if (!text->count) {
        if (length) {
            change_runs(text, 0, 1);
            text->runs[0] = (TqRun){length, [[NSDictionary alloc] init]};
        }
        return;
    }
    CFIndex first = run_at(text, range.length || !from ? from : from - 1);
    if (!range.length) {
        for (CFIndex i = first; i < text->count; i++)
            text->runs[i].end += more;
        return;
    }
    for (CFIndex i = first; i < text->count; i++)
        text->runs[i].end = text->runs[i].end < end ? from + length : text->runs[i].end + more;
    /* Those with nothing left lie together: after the first, which keeps the new characters, or with it. */
    CFIndex empty = first;
    while (empty < text->count && text->runs[empty].end > start_of(text, empty))
        empty++;
    CFIndex gone = 0;
    while (empty + gone < text->count && text->runs[empty + gone].end <= start_of(text, empty))
        gone++;
    /* And two that meet after a deletion are joined. */
    CFIndex left = length ? 0 : run_at(text, from);
    TQ_ROOM(old, gone + 1);
    for (CFIndex i = 0; i < gone; i++)
        old[i] = text->runs[empty + i].attributes;
    if (gone)
        change_runs(text, empty, -gone);
    if (!length && from) {
        left = run_at(text, from - 1);
        if (left + 1 < text->count && text->runs[left].end == from
            && [text->runs[left].attributes isEqualToDictionary:text->runs[left + 1].attributes]) {
            old[gone++] = text->runs[left].attributes;
            change_runs(text, left, -1);
        }
    }
    for (CFIndex i = 0; i < gone; i++)
        [(id)old[i] release];
}

static NSDictionary *attributes_at(TqAttributedLayout *text, NSUInteger index, NSRangePointer range, bool remembers) {
    CFIndex run = remembers ? text->last : text->count, place = (CFIndex)index;
    if (run < text->count && text->runs[run].end <= place)
        run++; /* a text is mostly read from its start on */
    if (run >= text->count || place < start_of(text, run) || place >= text->runs[run].end)
        run = run_at(text, place);
    if (remembers)
        text->last = run;
    CFIndex start = start_of(text, run);
    if (range)
        *range = NSMakeRange((NSUInteger)start, (NSUInteger)(text->runs[run].end - start));
    return [[text->runs[run].attributes retain] autorelease];
}

static void end_text(TqAttributedLayout *text) {
    for (CFIndex i = 0; i < text->count; i++)
        [text->runs[i].attributes release];
    free(text->runs);
    [text->string release];
}

/* ---- Wrong arguments */

static _Noreturn void raise_abstract(id self, SEL selector) {
    TqRaise(TqInvalidArgument, "*** -%s only defined for abstract class.  Define -[%s %s]!", sel_getName(selector),
            object_getClassName(self), sel_getName(selector));
}
static _Noreturn void raise_nil(id self, SEL selector) {
    TqRaise(TqInvalidArgument, "%s %s: nil value", object_getClassName(self), sel_getName(selector));
}
static void check_range(id self, SEL selector, NSRange range, NSUInteger length) {
    if (range.location > length || range.length > length - range.location)
        TqRaise(TqRangeException, "%s %s: Out of bounds", object_getClassName(self), sel_getName(selector));
}

static id make(bool is_mutable, SEL selector, id asked, NSString *string) {
    if (!string)
        raise_nil(asked, selector);
    TqAttributedLayout *text = TqCreate(NULL, is_mutable ? TQ_CLASS_ADDRESS(TqMutableAttributedString)
                                                         : TQ_CLASS_ADDRESS(TqAttributedString),
                                        TqTypeAttributedString, sizeof *text);
    if (text)
        text->string = is_mutable ? [string mutableCopy] : [string copy];
    return (id)text;
}
static id make_with(bool is_mutable, SEL selector, id asked, NSString *string, NSDictionary *attributes) {
    id made = make(is_mutable, selector, asked, string);
    set_run((TqAttributedLayout *)(void *)made, NSMakeRange(0, [string length]), attributes);
    return made;
}
static id make_from(bool is_mutable, SEL selector, id asked, NSAttributedString *other, NSRange range) {
    NSString *string = [other string];
    if (string && range.length != [string length])
        string = [string substringWithRange:range];
    id made = make(is_mutable, selector, asked, string);
    TqAttributedLayout *text = (TqAttributedLayout *)(void *)made;
    for (NSUInteger i = range.location; i < NSMaxRange(range);) {
        NSRange run;
        NSDictionary *attributes = [other attributesAtIndex:i effectiveRange:&run];
        NSUInteger end = MIN(NSMaxRange(run), NSMaxRange(range));
        change_runs(text, text->count, 1);
        text->runs[text->count - 1] = (TqRun){(CFIndex)(end - range.location), [attributes copy]};
        i = end;
    }
    return made;
}
#define ALL(TEXT) NSMakeRange(0, [(TEXT) length])

/* ---- NSAttributedString */

@implementation NSAttributedString
@dynamic string;

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSAttributedString class] ? (id)&placeholder : [super allocWithZone:zone];
}
- (NSDictionary *)attributesAtIndex:(NSUInteger)location effectiveRange:(NSRangePointer)range {
    (void)location, (void)range;
    raise_abstract(self, _cmd);
}
- (NSString *)string { raise_abstract(self, _cmd); }
- (CFTypeID)tq_typeID { return TqTypeAttributedString; }

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return make_from(false, _cmd, self, self, ALL(self));
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    (void)zone;
    return make_from(true, _cmd, self, self, ALL(self));
}

- (BOOL)isEqual:(id)object {
    return self == object || ([object isKindOfClass:[NSAttributedString class]] && [self isEqualToAttributedString:object]);
}
- (NSUInteger)hash { return [[self string] hash]; }
- (NSString *)description {
    NSMutableString *text = [NSMutableString string];
    NSString *string = [self string];
    NSRange run;
    for (NSUInteger i = 0; i < [string length]; i = NSMaxRange(run)) {
        NSDictionary *attributes = [self attributesAtIndex:i effectiveRange:&run];
        [text appendString:[string substringWithRange:run]];
        [text appendString:[attributes description]];
    }
    return text;
}
@end

@implementation NSAttributedString (NSExtendedAttributedString)

- (NSUInteger)length { return [[self string] length]; }

- (id)attribute:(NSAttributedStringKey)name atIndex:(NSUInteger)location effectiveRange:(NSRangePointer)range {
    return [[self attributesAtIndex:location effectiveRange:range] objectForKey:name];
}

- (NSAttributedString *)attributedSubstringFromRange:(NSRange)range {
    check_range(self, _cmd, range, [self length]);
    return [make_from(false, _cmd, self, self, range) autorelease];
}

/* The range about a place in which one attribute, or with no name all of them, are equal to those there. */
static id longest(NSAttributedString *self, NSString *name, NSUInteger location, NSRangePointer range, NSRange limit) {
    NSRange run;
    NSDictionary *all = [self attributesAtIndex:location effectiveRange:&run];
    id value = name ? [all objectForKey:name] : all;
    if (!range)
        return value;
    NSUInteger start = run.location, end = NSMaxRange(run);
#define SAME()                                                                                      \
    ({                                                                                              \
        NSDictionary *others = [self attributesAtIndex:place effectiveRange:&run];                  \
        id other = name ? [others objectForKey:name] : others;                                      \
        other == value || (other && value && [other isEqual:value]);                                \
    })
    while (start > limit.location) {
        NSUInteger place = start - 1;
        if (!SAME())
            break;
        start = run.location;
    }
    while (end < NSMaxRange(limit)) {
        NSUInteger place = end;
        if (!SAME())
            break;
        end = NSMaxRange(run);
    }
    start = MAX(start, limit.location);
    end = MIN(end, NSMaxRange(limit));
    *range = NSMakeRange(start, end > start ? end - start : 0);
    return value;
}
- (NSDictionary *)attributesAtIndex:(NSUInteger)location longestEffectiveRange:(NSRangePointer)range inRange:(NSRange)limit {
    check_range(self, _cmd, limit, [self length]);
    return longest(self, nil, location, range, limit);
}
- (id)attribute:(NSAttributedStringKey)name atIndex:(NSUInteger)location longestEffectiveRange:(NSRangePointer)range
        inRange:(NSRange)limit {
    check_range(self, _cmd, limit, [self length]);
    return name ? longest(self, name, location, range, limit) : nil;
}

- (BOOL)isEqualToAttributedString:(NSAttributedString *)other {
    if (self == other)
        return YES;
    if (!other || ![[self string] isEqualToString:[other string]])
        return NO;
    NSRange mine, theirs;
    for (NSUInteger i = 0, length = [self length]; i < length; i = MIN(NSMaxRange(mine), NSMaxRange(theirs)))
        if (![[self attributesAtIndex:i effectiveRange:&mine] isEqualToDictionary:[other attributesAtIndex:i effectiveRange:&theirs]])
            return NO;
    return YES;
}

/* The block may change the attributes, and the length. */
static void enumerate(NSAttributedString *self, NSString *name, NSRange range, NSAttributedStringEnumerationOptions options,
                      void (^block)(id, NSRange, BOOL *)) {
    BOOL stop = NO;
    bool shortest = options & NSAttributedStringEnumerationLongestEffectiveRangeNotRequired;
    NSUInteger length = [self length];
    while (range.length && !stop) {
        bool reverse = options & NSAttributedStringEnumerationReverse;
        NSUInteger place = reverse ? NSMaxRange(range) - 1 : range.location;
        NSRange run;
        id value;
        if (shortest) {
            value = [self attributesAtIndex:place effectiveRange:&run];
            value = name ? [value objectForKey:name] : value;
            run = NSIntersectionRange(run, range);
        } else {
            value = longest(self, name, place, &run, range);
        }
        block(value, run, &stop);
        NSUInteger now = [self length];
        range.length -= run.length;
        if (!reverse)
            range.location = NSMaxRange(run) + now - length;
        length = now;
    }
}
- (void)enumerateAttributesInRange:(NSRange)range options:(NSAttributedStringEnumerationOptions)options
                        usingBlock:(void (^)(NSDictionary<NSAttributedStringKey, id> *, NSRange, BOOL *))block {
    check_range(self, _cmd, range, [self length]);
    enumerate(self, nil, range, options, block);
}
- (void)enumerateAttribute:(NSAttributedStringKey)name inRange:(NSRange)range options:(NSAttributedStringEnumerationOptions)options
                usingBlock:(void (^)(id, NSRange, BOOL *))block {
    check_range(self, _cmd, range, [self length]);
    if (name)
        enumerate(self, name, range, options, block);
}

- (instancetype)initWithString:(NSString *)string { return [self initWithString:string attributes:nil]; }
- (instancetype)initWithString:(NSString *)string attributes:(NSDictionary *)attributes {
    (void)string, (void)attributes;
    raise_abstract(self, _cmd);
}
- (instancetype)initWithAttributedString:(NSAttributedString *)other {
    (void)other;
    raise_abstract(self, _cmd);
}

@end

/* ---- NSMutableAttributedString */

/* Its text as a string that can be changed: each change goes by the primitive. */
@interface TqTextOfAttributed : NSMutableString {
    NSMutableAttributedString *_owner;
}
- (instancetype)initWithOwner:(NSMutableAttributedString *)owner;
@end
@implementation TqTextOfAttributed
- (instancetype)initWithOwner:(NSMutableAttributedString *)owner {
    self = [super init];
    _owner = [owner retain];
    return self;
}
- (void)dealloc {
    [_owner release];
    [super dealloc];
}
- (NSUInteger)length { return [[_owner string] length]; }
- (unichar)characterAtIndex:(NSUInteger)index { return [[_owner string] characterAtIndex:index]; }
- (void)getCharacters:(unichar *)buffer range:(NSRange)range { [[_owner string] getCharacters:buffer range:range]; }
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)string {
    [_owner replaceCharactersInRange:range withString:string];
}
/* One by one: the attributes between them stay. */
- (NSUInteger)replaceOccurrencesOfString:(NSString *)target withString:(NSString *)replacement
                                 options:(NSStringCompareOptions)options range:(NSRange)range {
    if (options & (NSBackwardsSearch | NSAnchoredSearch))
        return [super replaceOccurrencesOfString:target withString:replacement options:options range:range];
    NSUInteger count = 0, width = [replacement length];
    for (;; count++) {
        NSRange found = [self rangeOfString:target options:options range:range];
        if (!found.length)
            return count;
        [_owner replaceCharactersInRange:found withString:replacement];
        range = NSMakeRange(found.location + width, NSMaxRange(range) - NSMaxRange(found));
    }
}
@end

@implementation NSMutableAttributedString

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSMutableAttributedString class] ? (id)&mutable_placeholder : [super allocWithZone:zone];
}
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)string {
    (void)range, (void)string;
    raise_abstract(self, _cmd);
}
- (void)setAttributes:(NSDictionary *)attributes range:(NSRange)range {
    (void)range, (void)attributes;
    raise_abstract(self, _cmd);
}
- (instancetype)initWithString:(NSString *)string attributes:(NSDictionary *)attributes {
    if (!string)
        raise_nil(self, _cmd);
    self = [self init];
    [self replaceCharactersInRange:NSMakeRange(0, 0) withString:string];
    if (attributes && [string length])
        [self setAttributes:attributes range:NSMakeRange(0, [string length])];
    return self;
}
- (instancetype)initWithAttributedString:(NSAttributedString *)other {
    if (!other)
        raise_nil(self, _cmd);
    self = [self init];
    [self setAttributedString:other];
    return self;
}

@end

@implementation NSMutableAttributedString (NSExtendedMutableAttributedString)

- (NSMutableString *)mutableString { return [[[TqTextOfAttributed alloc] initWithOwner:self] autorelease]; }

/* Sets for each run what a change makes of its attributes. Runs with one dictionary between them get one again. */
static void change(NSMutableAttributedString *self, NSRange range, bool always, NSDictionary *(^changed)(NSDictionary *)) {
    NSDictionary *before = nil, *after = nil;
    for (NSUInteger i = range.location; i < NSMaxRange(range);) {
        NSRange run;
        NSDictionary *attributes = [self attributesAtIndex:i effectiveRange:&run];
        if (attributes != before || !before) {
            before = attributes;
            after = changed(attributes);
        }
        run = NSIntersectionRange(run, range);
        if (always || ![after isEqualToDictionary:before])
            [self setAttributes:after range:run];
        i = NSMaxRange(run);
    }
}
- (void)addAttribute:(NSAttributedStringKey)name value:(id)value range:(NSRange)range {
    if (!value)
        raise_nil(self, _cmd);
    if (name)
        [self addAttributes:[NSDictionary dictionaryWithObject:value forKey:name] range:range];
}
- (void)addAttributes:(NSDictionary *)added range:(NSRange)range {
    check_range(self, _cmd, range, [self length]);
    change(self, range, false, ^(NSDictionary *attributes) {
        NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:attributes];
        [result addEntriesFromDictionary:added];
        return (NSDictionary *)result;
    });
}
- (void)removeAttribute:(NSAttributedStringKey)name range:(NSRange)range {
    check_range(self, _cmd, range, [self length]);
    if (!name)
        return;
    change(self, range, true, ^(NSDictionary *attributes) {
        NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:attributes];
        [result removeObjectForKey:name];
        return (NSDictionary *)result;
    });
}

- (void)replaceCharactersInRange:(NSRange)range withAttributedString:(NSAttributedString *)other {
    if ((id)other == self)
        other = [[other copy] autorelease];
    [self replaceCharactersInRange:range withString:[other string]];
    NSRange run;
    for (NSUInteger i = 0, length = [other length]; i < length; i = NSMaxRange(run)) {
        NSDictionary *attributes = [other attributesAtIndex:i effectiveRange:&run];
        [self setAttributes:attributes range:NSMakeRange(range.location + run.location, run.length)];
    }
}
- (void)insertAttributedString:(NSAttributedString *)other atIndex:(NSUInteger)index {
    [self replaceCharactersInRange:NSMakeRange(index, 0) withAttributedString:other];
}
- (void)appendAttributedString:(NSAttributedString *)other {
    [self replaceCharactersInRange:NSMakeRange([self length], 0) withAttributedString:other];
}
- (void)deleteCharactersInRange:(NSRange)range { [self replaceCharactersInRange:range withString:@""]; }
- (void)setAttributedString:(NSAttributedString *)other { [self replaceCharactersInRange:ALL(self) withAttributedString:other]; }
- (void)beginEditing {}
- (void)endEditing {}

@end

/* ---- The classes that programs do not see */

#define TEXT ((TqAttributedLayout *)(void *)self)
/* An initializer of a placeholder answers another object. */
#pragma clang diagnostic ignored "-Wobjc-designated-initializers"

#define PLACEHOLDER(IS_MUTABLE)                                                                     \
    - (instancetype)init { return make((IS_MUTABLE), _cmd, self, @""); }                            \
    - (instancetype)initWithString:(NSString *)string { return make_with((IS_MUTABLE), _cmd, self, string, nil); } \
    - (instancetype)initWithString:(NSString *)string attributes:(NSDictionary *)attributes {       \
        return make_with((IS_MUTABLE), _cmd, self, string, attributes);                             \
    }                                                                                               \
    - (instancetype)initWithAttributedString:(NSAttributedString *)other {                          \
        return make_from((IS_MUTABLE), _cmd, self, other, ALL(other));                              \
    }                                                                                               \
    TQ_NEVER_COUNTED

@interface TqAttributedStringPlaceholder : NSAttributedString
@end
@implementation TqAttributedStringPlaceholder
PLACEHOLDER(false)
@end

@interface TqMutableAttributedStringPlaceholder : NSMutableAttributedString
@end
@implementation TqMutableAttributedStringPlaceholder
PLACEHOLDER(true)
@end

#define FAST_TEXT                                                                                   \
    - (NSUInteger)length { return [TEXT->string length]; }                                          \
    - (NSString *)string { return [[TEXT->string retain] autorelease]; }                            \
    - (void)dealloc {                                                                               \
        end_text(TEXT);                                                                             \
        TqDestroy(self);                                                                            \
        return;                                                                                     \
        [super dealloc]; /* not reached: TqDestroy has ended the object */                          \
    }

@interface TqAttributedString : NSAttributedString
@end
@implementation TqAttributedString
FAST_TEXT
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (NSDictionary *)attributesAtIndex:(NSUInteger)location effectiveRange:(NSRangePointer)range {
    NSUInteger length = [TEXT->string length];
    check_range(self, _cmd, NSMakeRange(location, 0), length);
    if (location == length) {
        if (range)
            *range = NSMakeRange(length, 0);
        return [NSDictionary dictionary];
    }
    return attributes_at(TEXT, location, range, false);
}
@end

@interface TqMutableAttributedString : NSMutableAttributedString
@end
@implementation TqMutableAttributedString
FAST_TEXT
- (NSDictionary *)attributesAtIndex:(NSUInteger)location effectiveRange:(NSRangePointer)range {
    if (location >= [TEXT->string length])
        TqRaise(TqRangeException, "%s %s: Out of bounds", object_getClassName(self), sel_getName(_cmd));
    return attributes_at(TEXT, location, range, true);
}
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)string {
    if (!string)
        TqRaise(TqInvalidArgument, "%s %s: nil argument", object_getClassName(self), sel_getName(_cmd));
    check_range(self, _cmd, range, [TEXT->string length]);
    CFIndex length = (CFIndex)[string length];
    [(NSMutableString *)TEXT->string replaceCharactersInRange:range withString:string];
    move_runs(TEXT, range, length);
}
- (void)setAttributes:(NSDictionary *)attributes range:(NSRange)range {
    check_range(self, _cmd, range, [TEXT->string length]);
    set_run(TEXT, range, attributes);
}
@end

/* ---- CFAttributedString */

#define ATTRIBUTED(S) ((NSAttributedString *)(S))
#define MUTABLE(S) ((NSMutableAttributedString *)(S))
#define RANGE(R) NSMakeRange((NSUInteger)(R).location, (NSUInteger)(R).length)

static void give(CFRange *range, NSRange found) {
    if (range)
        *range = CFRangeMake((CFIndex)found.location, (CFIndex)found.length);
}

CFTypeID CFAttributedStringGetTypeID(void) { return TqTypeAttributedString; }

CFAttributedStringRef CFAttributedStringCreate(CFAllocatorRef allocator, CFStringRef string, CFDictionaryRef attributes) {
    (void)allocator;
    return string ? (CFAttributedStringRef)[[NSAttributedString alloc] initWithString:(NSString *)string
                                                                           attributes:(NSDictionary *)attributes] : NULL;
}
CFAttributedStringRef CFAttributedStringCreateWithSubstring(CFAllocatorRef allocator, CFAttributedStringRef text, CFRange range) {
    (void)allocator;
    return (CFAttributedStringRef)[[ATTRIBUTED(text) attributedSubstringFromRange:RANGE(range)] retain];
}
CFAttributedStringRef CFAttributedStringCreateCopy(CFAllocatorRef allocator, CFAttributedStringRef text) {
    (void)allocator;
    return (CFAttributedStringRef)[ATTRIBUTED(text) copy];
}
CFMutableAttributedStringRef CFAttributedStringCreateMutable(CFAllocatorRef allocator, CFIndex max_length) {
    (void)allocator, (void)max_length;
    return (CFMutableAttributedStringRef)[[NSMutableAttributedString alloc] init];
}
CFMutableAttributedStringRef CFAttributedStringCreateMutableCopy(CFAllocatorRef allocator, CFIndex max_length, CFAttributedStringRef text) {
    (void)allocator, (void)max_length;
    return (CFMutableAttributedStringRef)[ATTRIBUTED(text) mutableCopy];
}
CFStringRef CFAttributedStringGetString(CFAttributedStringRef text) { return (CFStringRef)[ATTRIBUTED(text) string]; }
CFIndex CFAttributedStringGetLength(CFAttributedStringRef text) { return (CFIndex)[ATTRIBUTED(text) length]; }

CFDictionaryRef CFAttributedStringGetAttributes(CFAttributedStringRef text, CFIndex index, CFRange *range) {
    NSRange found;
    NSDictionary *attributes = [ATTRIBUTED(text) attributesAtIndex:(NSUInteger)index effectiveRange:&found];
    give(range, found);
    return (CFDictionaryRef)attributes;
}
CFTypeRef CFAttributedStringGetAttribute(CFAttributedStringRef text, CFIndex index, CFStringRef name, CFRange *range) {
    return [(NSDictionary *)CFAttributedStringGetAttributes(text, index, range) objectForKey:(id)name];
}
CFDictionaryRef CFAttributedStringGetAttributesAndLongestEffectiveRange(CFAttributedStringRef text, CFIndex index, CFRange limit, CFRange *range) {
    NSRange found;
    NSDictionary *attributes = [ATTRIBUTED(text) attributesAtIndex:(NSUInteger)index longestEffectiveRange:&found inRange:RANGE(limit)];
    give(range, found);
    return (CFDictionaryRef)attributes;
}
CFTypeRef CFAttributedStringGetAttributeAndLongestEffectiveRange(CFAttributedStringRef text, CFIndex index, CFStringRef name, CFRange limit, CFRange *range) {
    NSRange found = {0, 0};
    id value = [ATTRIBUTED(text) attribute:(NSString *)name atIndex:(NSUInteger)index longestEffectiveRange:&found inRange:RANGE(limit)];
    give(range, found);
    return value;
}

void CFAttributedStringReplaceString(CFMutableAttributedStringRef text, CFRange range, CFStringRef string) {
    [MUTABLE(text) replaceCharactersInRange:RANGE(range) withString:(NSString *)string];
}
CFMutableStringRef CFAttributedStringGetMutableString(CFMutableAttributedStringRef text) {
    return (CFMutableStringRef)[MUTABLE(text) mutableString];
}
void CFAttributedStringSetAttributes(CFMutableAttributedStringRef text, CFRange range, CFDictionaryRef attributes, Boolean clear) {
    if (clear)
        [MUTABLE(text) setAttributes:(NSDictionary *)attributes range:RANGE(range)];
    else
        [MUTABLE(text) addAttributes:(NSDictionary *)attributes range:RANGE(range)];
}
void CFAttributedStringSetAttribute(CFMutableAttributedStringRef text, CFRange range, CFStringRef name, CFTypeRef value) {
    [MUTABLE(text) addAttribute:(NSString *)name value:(id)value range:RANGE(range)];
}
void CFAttributedStringRemoveAttribute(CFMutableAttributedStringRef text, CFRange range, CFStringRef name) {
    [MUTABLE(text) removeAttribute:(NSString *)name range:RANGE(range)];
}
void CFAttributedStringReplaceAttributedString(CFMutableAttributedStringRef text, CFRange range, CFAttributedStringRef other) {
    [MUTABLE(text) replaceCharactersInRange:RANGE(range) withAttributedString:ATTRIBUTED(other)];
}
void CFAttributedStringBeginEditing(CFMutableAttributedStringRef text) { [MUTABLE(text) beginEditing]; }
void CFAttributedStringEndEditing(CFMutableAttributedStringRef text) { [MUTABLE(text) endEditing]; }
