/* SPDX-License-Identifier: BSD-2-Clause */
/* The collections in archives (docs/lld/keyed-archives.md §6). Each may be a program's subclass, so only what it must have is used. */
#include "TqArchive.h"

/* Without keys: how many, and each. */
static void put_all(NSCoder *coder, NSArray *objects) {
    unsigned count = (unsigned)[objects count];
    [coder encodeValueOfObjCType:@encode(unsigned) at:&count];
    for (id each in objects)
        [coder encodeObject:each];
}
static NSArray *take_all(NSCoder *coder) {
    unsigned count = 0;
    [coder decodeValueOfObjCType:@encode(unsigned) at:&count size:sizeof count];
    NSMutableArray *objects = [NSMutableArray array];
    while (count--) {
        id object = [coder decodeObject];
        if (!object)
            return nil;
        [objects addObject:object];
    }
    return objects;
}
static void encode_all(NSCoder *coder, NSArray *objects) {
    if ([coder allowsKeyedCoding])
        [coder tq_encodeObjects:objects forKey:@"NS.objects"];
    else
        put_all(coder, objects);
}
static NSArray *decode_all(NSCoder *coder) { return [coder allowsKeyedCoding] ? [coder tq_decodeObjectsForKey:@"NS.objects"] : take_all(coder); }

#define COLLECTION(CLASS)                                                                           \
    @interface CLASS (TqCoding)                                                                     \
    @end                                                                                            \
    @implementation CLASS (TqCoding)                                                                \
    - (Class)classForCoder { return [CLASS class]; }                                                \
    @end
#define NOTHING() do { [self release]; return nil; } while (0)

@implementation NSArray (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSArray class]; }
- (void)encodeWithCoder:(NSCoder *)coder { encode_all(coder, self); }
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSArray *objects = decode_all(coder);
    if (!objects)
        NOTHING();
    return [self initWithArray:objects];
}
@end
COLLECTION(NSMutableArray)

@implementation NSSet (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSSet class]; }
- (void)encodeWithCoder:(NSCoder *)coder { encode_all(coder, [self allObjects]); }
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSArray *objects = decode_all(coder);
    if (!objects)
        NOTHING();
    return [self initWithArray:objects];
}
@end
COLLECTION(NSMutableSet)

@interface NSCountedSet (TqCoding)
@end
@implementation NSCountedSet (TqCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSCountedSet class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    unsigned long i = 0;
    [coder encodeInteger:(NSInteger)[self count] forKey:@"NS.count"];
    for (id each in self) {
        [coder encodeObject:each forKey:[NSString stringWithFormat:@"NS.object%lu", i]];
        [coder encodeInteger:(NSInteger)[self countForObject:each] forKey:[NSString stringWithFormat:@"NS.count%lu", i++]];
    }
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSInteger count = [coder decodeIntegerForKey:@"NS.count"];
    self = [self initWithCapacity:0];
    for (NSInteger i = 0; i < count; i++) {
        id object = [coder decodeObjectForKey:[NSString stringWithFormat:@"NS.object%ld", (long)i]];
        NSInteger times = [coder decodeIntegerForKey:[NSString stringWithFormat:@"NS.count%ld", (long)i]];
        if (!object || times < 1 || times > INT32_MAX) {
            TqDamaged(coder, @"an object of a counted set is missing, or its count makes no sense");
            NOTHING();
        }
        [self tq_addObject:object times:(NSUInteger)times];
    }
    return self;
}
@end

@implementation NSOrderedSet (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSOrderedSet class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    unsigned long i = 0;
    for (id each in self)
        [coder encodeObject:each forKey:[NSString stringWithFormat:@"NS.object.%lu", i++]];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSArray *objects = decode_all(coder);
    if (!objects)
        NOTHING();
    return [self initWithArray:objects];
}
@end
COLLECTION(NSMutableOrderedSet)

@implementation NSDictionary (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSDictionary class]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    NSMutableArray *keys = [NSMutableArray array], *objects = [NSMutableArray array];
    for (id key in self) {
        [keys addObject:key];
        [objects addObject:[self objectForKey:key]];
    }
    if ([coder allowsKeyedCoding]) {
        [coder tq_encodeObjects:keys forKey:@"NS.keys"];
        [coder tq_encodeObjects:objects forKey:@"NS.objects"];
    } else {
        put_all(coder, keys);
        put_all(coder, objects);
    }
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    bool keyed = [coder allowsKeyedCoding];
    NSArray *keys = keyed ? [coder tq_decodeObjectsForKey:@"NS.keys"] : take_all(coder);
    NSArray *objects = keyed ? [coder tq_decodeObjectsForKey:@"NS.objects"] : take_all(coder);
    if (!keys || !objects)
        NOTHING();
    if ([keys count] != [objects count]) {
        TqDamaged(coder, @"a dictionary has not as many keys as objects");
        NOTHING();
    }
    for (id each in keys)
        if (![each respondsToSelector:@selector(copyWithZone:)]) {
            TqDamaged(coder, @"a key of a dictionary cannot be copied");
            NOTHING();
        }
    return [self initWithObjects:objects forKeys:keys];
}
@end
COLLECTION(NSMutableDictionary)
