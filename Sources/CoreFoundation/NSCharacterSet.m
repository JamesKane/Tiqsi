/* SPDX-License-Identifier: BSD-2-Clause */
/* NSCharacterSet and CFCharacterSet (docs/lld/unicode-tables.md §5). */
#import <Foundation/NSCharacterSet.h>
#import <Foundation/NSData.h>

#include <stdlib.h>

#include "TqRuntime.h"
#include "TqText.h"

enum { PlaneBytes = 8192, Planes = 17 };

/* A plane's bitmap may be missing: then none of it is in the set. A set of properties has no bitmap. */
typedef struct {
    TqInstance base;
    CFIndex predefined; /* 0 if it is bitmaps */
    bool inverted;
    uint8_t *planes[Planes];
} TqCharacterSetLayout;

TQ_DECLARE_CLASS(TqCharacterSet);
TQ_DECLARE_CLASS(TqMutableCharacterSet);

static TqCharacterSetLayout *ours(CFTypeRef set) {
    return TQ_IS(set, TqCharacterSet) || TQ_IS(set, TqMutableCharacterSet) ? (TqCharacterSetLayout *)(uintptr_t)set : NULL;
}

static bool is_predefined_member(CFIndex kind, uint32_t c) {
    const TqUnicodeRecord *record = TqUnicodeOf(c);
    unsigned category = record->category;
    switch (kind) {
    case kCFCharacterSetControl: return category == TqCc || category == TqCf;
    case kCFCharacterSetWhitespace: return category == TqZs || c == '\t' || c == 0x200B;
    case kCFCharacterSetWhitespaceAndNewline:
        return category >= TqZl || (c >= '\t' && c <= '\r') || c == 0x85 || c == 0x200B;
    case kCFCharacterSetNewline: return (c >= '\n' && c <= '\r') || c == 0x85 || c == 0x2028 || c == 0x2029;
    case kCFCharacterSetDecimalDigit: return category == TqNd;
    case kCFCharacterSetLetter: return category >= TqLl && category <= TqMn;
    case kCFCharacterSetAlphaNumeric: return category >= TqLl && category <= TqNo;
    case kCFCharacterSetLowercaseLetter: return category == TqLl;
    case kCFCharacterSetUppercaseLetter: return category == TqLu || category == TqLt;
    case kCFCharacterSetCapitalizedLetter: return category == TqLt;
    case kCFCharacterSetNonBase: return TqIsMarkCategory(category);
    case kCFCharacterSetPunctuation: return category >= TqPc && category <= TqPs;
    case kCFCharacterSetSymbol: return category >= TqSc && category <= TqSo;
    case kCFCharacterSetDecomposable:
        return record->flags & TqHasCanonical || record->cluster == TqClusterLV || record->cluster == TqClusterLVT;
    default: return category == TqCn;
    }
}

static bool is_member(const TqCharacterSetLayout *set, uint32_t c) {
    if (c >= 0x110000)
        return false;
    if (set->predefined)
        return is_predefined_member(set->predefined, c) != set->inverted;
    const uint8_t *plane = set->planes[c >> 16];
    return (plane && plane[(c & 0xFFFF) >> 3] & 1 << (c & 7)) != set->inverted;
}

/* For a program's subclass too, whose one primitive is characterIsMember:. */
static bool any_is_member(CFTypeRef set, uint32_t c) {
    const TqCharacterSetLayout *own = ours(set);
    return own ? is_member(own, c) : [(NSCharacterSet *)set longCharacterIsMember:c];
}

static TqCharacterSetLayout *create(CFAllocatorRef allocator, bool changes) {
    return TqCreate(allocator, changes ? TQ_CLASS_ADDRESS(TqMutableCharacterSet) : TQ_CLASS_ADDRESS(TqCharacterSet),
                    TqTypeCharacterSet, sizeof(TqCharacterSetLayout));
}

static uint8_t *plane_of(TqCharacterSetLayout *set, unsigned plane) {
    if (!set->planes[plane] && !(set->planes[plane] = calloc(1, PlaneBytes)))
        TqFail("no memory for a character set");
    return set->planes[plane];
}

/* Before a change: bitmaps that say what the set says. */
static void open_up(TqCharacterSetLayout *set) {
    if (!set->predefined && !set->inverted)
        return;
    TqCharacterSetLayout before = *set;
    set->predefined = 0;
    set->inverted = false;
    for (unsigned plane = 0; plane < Planes; plane++) {
        if (!before.predefined) {
            uint8_t *bits = plane_of(set, plane);
            for (int i = 0; i < PlaneBytes; i++)
                bits[i] = (uint8_t)~bits[i];
            continue;
        }
        for (uint32_t c = plane << 16; c < (plane + 1) << 16; c++)
            if (is_member(&before, c))
                plane_of(set, plane)[(c & 0xFFFF) >> 3] |= 1 << (c & 7);
    }
}

static void set_range(TqCharacterSetLayout *set, NSUInteger start, NSUInteger length, bool value) {
    open_up(set);
    NSUInteger end = start >= 0x110000 ? start : length > 0x110000 - start ? 0x110000 : start + length;
    for (NSUInteger c = start; c < end; c++) {
        uint8_t *byte = plane_of(set, (unsigned)(c >> 16)) + ((c & 0xFFFF) >> 3);
        if ((c & 7) == 0 && end - c >= 8) {
            *byte = value ? 0xFF : 0;
            c += 7;
        } else if (value) {
            *byte |= 1 << (c & 7);
        } else {
            *byte &= ~(1 << (c & 7));
        }
    }
}

static void set_string(TqCharacterSetLayout *set, CFStringRef string, bool value) {
    if (!string)
        return;
    TqReader reader;
    TqReaderOpen(&reader, string);
    int units;
    for (CFIndex i = 0; i < reader.length; i += units)
        set_range(set, TqReadCharacter(&reader, i, reader.length, &units), 1, value);
}

typedef enum { Union, Intersection } Operation;

static void combine(TqCharacterSetLayout *set, CFTypeRef other, Operation operation) {
    open_up(set);
    const TqCharacterSetLayout *own = ours(other);
    for (unsigned plane = 0; plane < Planes; plane++) {
        if (own && !own->predefined && !own->inverted) {
            const uint8_t *theirs = own->planes[plane];
            if (!theirs && operation == Union)
                continue;
            uint8_t *bits = plane_of(set, plane);
            for (int i = 0; i < PlaneBytes; i++)
                bits[i] = operation == Union ? bits[i] | theirs[i] : bits[i] & (theirs ? theirs[i] : 0);
            continue;
        }
        for (uint32_t c = plane << 16; c < (plane + 1) << 16; c++) {
            bool theirs = any_is_member(other, c);
            if (operation == Union && theirs)
                plane_of(set, plane)[(c & 0xFFFF) >> 3] |= 1 << (c & 7);
            else if (operation == Intersection && !theirs && set->planes[plane])
                set->planes[plane][(c & 0xFFFF) >> 3] &= ~(1 << (c & 7));
        }
    }
}

static CFTypeRef copy_of(CFAllocatorRef allocator, CFTypeRef set, bool changes) {
    TqCharacterSetLayout *copy = create(allocator, changes);
    const TqCharacterSetLayout *own = ours(set);
    if (!copy)
        return NULL;
    if (!own) {
        combine(copy, set, Union);
        return copy;
    }
    copy->predefined = own->predefined;
    copy->inverted = own->inverted;
    for (unsigned plane = 0; plane < Planes; plane++)
        if (own->planes[plane])
            memcpy(plane_of(copy, plane), own->planes[plane], PlaneBytes);
    return copy;
}

static bool has_plane(CFTypeRef set, unsigned plane) {
    const TqCharacterSetLayout *own = ours(set);
    if (own && !own->predefined && !own->inverted && !own->planes[plane])
        return false;
    for (uint32_t c = plane << 16; c < (plane + 1) << 16; c++)
        if (any_is_member(set, c))
            return true;
    return false;
}

static CFDataRef create_bitmap(CFAllocatorRef allocator, CFTypeRef set) {
    CFMutableDataRef data = CFDataCreateMutable(allocator, 0);
    for (unsigned plane = 0; plane < Planes; plane++) {
        if (plane && !has_plane(set, plane))
            continue;
        uint8_t bits[PlaneBytes] = {0}, number = (uint8_t)plane;
        for (uint32_t c = 0; c < 0x10000; c++)
            if (any_is_member(set, plane << 16 | c))
                bits[c >> 3] |= 1 << (c & 7);
        if (plane)
            CFDataAppendBytes(data, &number, 1);
        CFDataAppendBytes(data, bits, PlaneBytes);
    }
    return data;
}

/* ---- CFCharacterSet */

CFTypeID CFCharacterSetGetTypeID(void) { return TqTypeCharacterSet; }

CFCharacterSetRef CFCharacterSetGetPredefined(CFCharacterSetPredefinedSet kind) {
    static CFTypeRef made[kCFCharacterSetNewline + 1];
    if (kind < kCFCharacterSetControl || kind > kCFCharacterSetNewline)
        TqFail("CFCharacterSetGetPredefined() of %ld", kind);
    CFTypeRef found = __atomic_load_n(&made[kind], __ATOMIC_ACQUIRE);
    if (!found) {
        TqCharacterSetLayout *set = create(NULL, false);
        set->predefined = kind;
        if (__atomic_compare_exchange_n(&made[kind], &found, (CFTypeRef)set, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE))
            found = set;
        else
            CFRelease(set);
    }
    return found;
}

CFCharacterSetRef CFCharacterSetCreateWithCharactersInRange(CFAllocatorRef allocator, CFRange range) {
    TqCharacterSetLayout *set = create(allocator, false);
    set_range(set, (NSUInteger)range.location, (NSUInteger)range.length, true);
    return (CFCharacterSetRef)set;
}
CFCharacterSetRef CFCharacterSetCreateWithCharactersInString(CFAllocatorRef allocator, CFStringRef string) {
    TqCharacterSetLayout *set = create(allocator, false);
    set_string(set, string, true);
    return (CFCharacterSetRef)set;
}
CFCharacterSetRef CFCharacterSetCreateWithBitmapRepresentation(CFAllocatorRef allocator, CFDataRef data) {
    TqCharacterSetLayout *set = create(allocator, false);
    CFIndex length = data ? CFDataGetLength(data) : 0;
    const uint8_t *bytes = data ? CFDataGetBytePtr(data) : NULL;
    if (length)
        memcpy(plane_of(set, 0), bytes, (size_t)(length < PlaneBytes ? length : PlaneBytes));
    for (CFIndex at = PlaneBytes; at + 1 + PlaneBytes <= length; at += 1 + PlaneBytes)
        if (bytes[at] < Planes)
            memcpy(plane_of(set, bytes[at]), bytes + at + 1, PlaneBytes);
    return (CFCharacterSetRef)set;
}
CFCharacterSetRef CFCharacterSetCreateInvertedSet(CFAllocatorRef allocator, CFCharacterSetRef set) {
    TqCharacterSetLayout *copy = (TqCharacterSetLayout *)(uintptr_t)copy_of(allocator, set, false);
    if (copy)
        copy->inverted = !copy->inverted;
    return (CFCharacterSetRef)copy;
}
CFCharacterSetRef CFCharacterSetCreateCopy(CFAllocatorRef allocator, CFCharacterSetRef set) {
    if (TQ_IS(set, TqCharacterSet) && TqAllocatorIsStatic(allocator))
        return CFRetain(set);
    return copy_of(allocator, set, false);
}
CFMutableCharacterSetRef CFCharacterSetCreateMutable(CFAllocatorRef allocator) {
    return (CFMutableCharacterSetRef)create(allocator, true);
}
CFMutableCharacterSetRef CFCharacterSetCreateMutableCopy(CFAllocatorRef allocator, CFCharacterSetRef set) {
    return (CFMutableCharacterSetRef)(uintptr_t)copy_of(allocator, set, true);
}

Boolean CFCharacterSetIsSupersetOfSet(CFCharacterSetRef set, CFCharacterSetRef other) {
    const TqCharacterSetLayout *own = ours(other);
    for (unsigned plane = 0; plane < Planes; plane++) {
        if (own && !own->predefined && !own->inverted && !own->planes[plane])
            continue;
        for (uint32_t c = plane << 16; c < (plane + 1) << 16; c++)
            if (any_is_member(other, c) && !any_is_member(set, c))
                return false;
    }
    return true;
}
Boolean CFCharacterSetHasMemberInPlane(CFCharacterSetRef set, CFIndex plane) {
    return plane >= 0 && plane < Planes && has_plane(set, (unsigned)plane);
}
Boolean CFCharacterSetIsCharacterMember(CFCharacterSetRef set, UniChar c) { return any_is_member(set, c); }
Boolean CFCharacterSetIsLongCharacterMember(CFCharacterSetRef set, UTF32Char c) { return any_is_member(set, c); }
CFDataRef CFCharacterSetCreateBitmapRepresentation(CFAllocatorRef allocator, CFCharacterSetRef set) {
    return create_bitmap(allocator, set);
}

static inline NSRange ns(CFRange range) { return NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length); }
#define CHANGED(SET) ((NSMutableCharacterSet *)(SET))
void CFCharacterSetAddCharactersInRange(CFMutableCharacterSetRef set, CFRange range) { [CHANGED(set) addCharactersInRange:ns(range)]; }
void CFCharacterSetRemoveCharactersInRange(CFMutableCharacterSetRef set, CFRange range) { [CHANGED(set) removeCharactersInRange:ns(range)]; }
void CFCharacterSetAddCharactersInString(CFMutableCharacterSetRef set, CFStringRef string) { [CHANGED(set) addCharactersInString:(NSString *)string]; }
void CFCharacterSetRemoveCharactersInString(CFMutableCharacterSetRef set, CFStringRef string) { [CHANGED(set) removeCharactersInString:(NSString *)string]; }
void CFCharacterSetUnion(CFMutableCharacterSetRef set, CFCharacterSetRef other) { [CHANGED(set) formUnionWithCharacterSet:(NSCharacterSet *)other]; }
void CFCharacterSetIntersect(CFMutableCharacterSetRef set, CFCharacterSetRef other) { [CHANGED(set) formIntersectionWithCharacterSet:(NSCharacterSet *)other]; }
void CFCharacterSetInvert(CFMutableCharacterSetRef set) { [CHANGED(set) invert]; }

/* ---- The classes */

@implementation NSCharacterSet

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSCharacterSet class] ? (id)create(NULL, false) : [super allocWithZone:zone];
}

- (CFTypeID)tq_typeID { return TqTypeCharacterSet; }

#define PREDEFINED(NAME, KIND)                                                                      \
    +(NSCharacterSet *)NAME {                                                                       \
        return (NSCharacterSet *)CFCharacterSetGetPredefined(KIND);                                 \
    }
PREDEFINED(controlCharacterSet, kCFCharacterSetControl)
PREDEFINED(whitespaceCharacterSet, kCFCharacterSetWhitespace)
PREDEFINED(whitespaceAndNewlineCharacterSet, kCFCharacterSetWhitespaceAndNewline)
PREDEFINED(decimalDigitCharacterSet, kCFCharacterSetDecimalDigit)
PREDEFINED(letterCharacterSet, kCFCharacterSetLetter)
PREDEFINED(lowercaseLetterCharacterSet, kCFCharacterSetLowercaseLetter)
PREDEFINED(uppercaseLetterCharacterSet, kCFCharacterSetUppercaseLetter)
PREDEFINED(nonBaseCharacterSet, kCFCharacterSetNonBase)
PREDEFINED(alphanumericCharacterSet, kCFCharacterSetAlphaNumeric)
PREDEFINED(decomposableCharacterSet, kCFCharacterSetDecomposable)
PREDEFINED(illegalCharacterSet, kCFCharacterSetIllegal)
PREDEFINED(punctuationCharacterSet, kCFCharacterSetPunctuation)
PREDEFINED(capitalizedLetterCharacterSet, kCFCharacterSetCapitalizedLetter)
PREDEFINED(symbolCharacterSet, kCFCharacterSetSymbol)
PREDEFINED(newlineCharacterSet, kCFCharacterSetNewline)

/* On a mutable class they give a mutable set. */
static id made(Class class, CFCharacterSetRef set) {
    if (![class isSubclassOfClass:[NSMutableCharacterSet class]])
        return [(id)set autorelease];
    CFMutableCharacterSetRef copy = CFCharacterSetCreateMutableCopy(NULL, set);
    CFRelease(set);
    return [(id)copy autorelease];
}
+ (NSCharacterSet *)characterSetWithRange:(NSRange)range {
    return made(self, CFCharacterSetCreateWithCharactersInRange(NULL, CFRangeMake((CFIndex)range.location, (CFIndex)range.length)));
}
+ (NSCharacterSet *)characterSetWithCharactersInString:(NSString *)string {
    return made(self, CFCharacterSetCreateWithCharactersInString(NULL, (CFStringRef)string));
}
+ (NSCharacterSet *)characterSetWithBitmapRepresentation:(NSData *)data {
    return made(self, CFCharacterSetCreateWithBitmapRepresentation(NULL, (CFDataRef)data));
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return ours(self) ? (id)CFCharacterSetCreateCopy(NULL, (CFCharacterSetRef)self) : [self retain];
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    (void)zone;
    return (id)CFCharacterSetCreateMutableCopy(NULL, (CFCharacterSetRef)self);
}

- (BOOL)longCharacterIsMember:(UTF32Char)c {
    const TqCharacterSetLayout *own = ours(self);
    return own ? is_member(own, c) : c < 0x10000 && [self characterIsMember:(unichar)c];
}
- (BOOL)characterIsMember:(unichar)c {
    const TqCharacterSetLayout *own = ours(self);
    if (!own)
        TqRaise(TqInvalidArgument, "*** -characterIsMember: only defined for abstract class.  Define -[%s characterIsMember:]!",
                object_getClassName(self));
    return is_member(own, c);
}
- (NSData *)bitmapRepresentation { return [(id)create_bitmap(NULL, self) autorelease]; }
- (NSCharacterSet *)invertedSet { return [(id)CFCharacterSetCreateInvertedSet(NULL, (CFCharacterSetRef)self) autorelease]; }
- (BOOL)isSupersetOfSet:(NSCharacterSet *)other { return CFCharacterSetIsSupersetOfSet((CFCharacterSetRef)self, (CFCharacterSetRef)other); }
- (BOOL)hasMemberInPlane:(uint8_t)plane { return CFCharacterSetHasMemberInPlane((CFCharacterSetRef)self, plane); }

- (BOOL)isEqual:(id)object {
    if (self == object)
        return YES;
    if (![object isKindOfClass:[NSCharacterSet class]])
        return NO;
    const TqCharacterSetLayout *a = ours(self), *b = ours(object);
    if (a && b && a->predefined && a->predefined == b->predefined)
        return a->inverted == b->inverted;
    for (uint32_t c = 0; c < 0x110000; c++)
        if (any_is_member(self, c) != any_is_member(object, c))
            return NO;
    return YES;
}
/* Equal sets may be kept in different ways, so only the members count: those of the first plane's start. */
- (NSUInteger)hash {
    NSUInteger hash = 0;
    for (uint32_t c = 0; c < 0x180; c++)
        hash = hash * 31 + any_is_member(self, c);
    return hash;
}

/* ---- What a part of an URL may have */

#define SUB_DELIMITERS "!$&'()*+,;="
#define UNRESERVED "-.0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz~"
#define URL_PART(NAME, CHARACTERS)                                                                  \
    +(NSCharacterSet *)NAME {                                                                       \
        static CFTypeRef kept;                                                                      \
        CFTypeRef found = __atomic_load_n(&kept, __ATOMIC_ACQUIRE);                                 \
        if (!found) {                                                                               \
            CFTypeRef set = CFCharacterSetCreateWithCharactersInString(NULL, CFSTR(CHARACTERS));    \
            if (__atomic_compare_exchange_n(&kept, &found, set, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) \
                found = set;                                                                        \
            else                                                                                    \
                CFRelease(set);                                                                     \
        }                                                                                           \
        return (NSCharacterSet *)found;                                                             \
    }
URL_PART(URLUserAllowedCharacterSet, UNRESERVED SUB_DELIMITERS)
URL_PART(URLPasswordAllowedCharacterSet, UNRESERVED SUB_DELIMITERS)
URL_PART(URLHostAllowedCharacterSet, UNRESERVED SUB_DELIMITERS ":[]")
URL_PART(URLPathAllowedCharacterSet, UNRESERVED SUB_DELIMITERS ":@/")
URL_PART(URLQueryAllowedCharacterSet, UNRESERVED SUB_DELIMITERS ":@/?")
URL_PART(URLFragmentAllowedCharacterSet, UNRESERVED SUB_DELIMITERS ":@/?")

@end

@implementation NSMutableCharacterSet

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSMutableCharacterSet class] ? (id)create(NULL, true) : [super allocWithZone:zone];
}

static TqCharacterSetLayout *changed(id self, SEL selector) {
    TqCharacterSetLayout *set = ours(self);
    if (!set)
        TqRaise(TqInvalidArgument, "*** -%s only defined for abstract class.  Define -[%s %s]!", sel_getName(selector),
                object_getClassName(self), sel_getName(selector));
    return set;
}

- (void)addCharactersInRange:(NSRange)range { set_range(changed(self, _cmd), range.location, range.length, true); }
- (void)removeCharactersInRange:(NSRange)range { set_range(changed(self, _cmd), range.location, range.length, false); }
- (void)addCharactersInString:(NSString *)string { set_string(changed(self, _cmd), (CFStringRef)string, true); }
- (void)removeCharactersInString:(NSString *)string { set_string(changed(self, _cmd), (CFStringRef)string, false); }
- (void)formUnionWithCharacterSet:(NSCharacterSet *)other { combine(changed(self, _cmd), other, Union); }
- (void)formIntersectionWithCharacterSet:(NSCharacterSet *)other { combine(changed(self, _cmd), other, Intersection); }
- (void)invert {
    TqCharacterSetLayout *set = changed(self, _cmd);
    set->inverted = !set->inverted;
}

@end

#define TQ_SET_ENDS                                                                                 \
    -(void)dealloc {                                                                                \
        for (int i = 0; i < Planes; i++)                                                            \
            free(((TqCharacterSetLayout *)(void *)self)->planes[i]);                                \
        TqDestroy(self);                                                                            \
        return;                                                                                     \
        [super dealloc]; /* not reached: TqDestroy has ended the object */                          \
    }

@interface TqCharacterSet : NSCharacterSet
@end
@implementation TqCharacterSet
TQ_SET_ENDS
@end

@interface TqMutableCharacterSet : NSMutableCharacterSet
@end
@implementation TqMutableCharacterSet
TQ_SET_ENDS
@end
