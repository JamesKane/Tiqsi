/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/keyed-archives.md §5 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "TqArchive.h"
#include "TqRuntime.h"

#define ABSTRACT() TqRaise(TqInvalidArgument, "%s does not define -%s, which a coder must", object_getClassName(self), sel_getName(_cmd))

@implementation NSCoder

- (void)encodeValueOfObjCType:(const char *)type at:(const void *)address { (void)type, (void)address, ABSTRACT(); }
- (void)encodeDataObject:(NSData *)data { (void)data, ABSTRACT(); }
- (NSData *)decodeDataObject { ABSTRACT(); }
- (NSInteger)versionForClassName:(NSString *)name { (void)name, ABSTRACT(); }
- (void)decodeValueOfObjCType:(const char *)type at:(void *)data size:(NSUInteger)size {
    /* A coder that was written before there was a size defines the other method. */
    SEL older = @selector(decodeValueOfObjCType:at:);
    if ([self methodForSelector:older] == [NSCoder instanceMethodForSelector:older])
        ABSTRACT();
    (void)size;
    [self decodeValueOfObjCType:type at:data];
}

@end

@implementation NSCoder (NSDeprecated)
- (void)decodeValueOfObjCType:(const char *)type at:(void *)data {
    NSUInteger size;
    NSGetSizeAndAlignment(type, &size, NULL);
    [self decodeValueOfObjCType:type at:data size:size];
}
@end

@implementation NSCoder (NSExtendedCoder)

/* ---- Without keys */

- (void)encodeObject:(id)object { [self encodeValueOfObjCType:@encode(id) at:&object]; }
- (void)encodeRootObject:(id)object { [self encodeObject:object]; }
- (void)encodeBycopyObject:(id)object { [self encodeObject:object]; }
- (void)encodeByrefObject:(id)object { [self encodeObject:object]; }
- (void)encodeConditionalObject:(id)object { [self encodeObject:object]; }
- (void)encodeValuesOfObjCTypes:(const char *)types, ... {
    va_list list;
    va_start(list, types);
    while (types && *types) {
        [self encodeValueOfObjCType:types at:va_arg(list, const void *)];
        types = NSGetSizeAndAlignment(types, NULL, NULL);
    }
    va_end(list);
}
static void array_type(char *text, size_t room, const char *type, NSUInteger count) {
    if ((size_t)snprintf(text, room, "[%lu%s]", (unsigned long)count, type) >= room)
        TqRaise(TqInvalidArgument, "the type of an array's items is too long");
}
- (void)encodeArrayOfObjCType:(const char *)type count:(NSUInteger)count at:(const void *)array {
    char text[512];
    array_type(text, sizeof text, type, count);
    [self encodeValueOfObjCType:text at:array];
}
- (void)encodeBytes:(const void *)bytes length:(NSUInteger)length {
    unsigned count = (unsigned)length;
    if (count != length)
        TqRaise(TqInvalidArgument, "too many bytes for a coder without keys");
    [self encodeValueOfObjCType:@encode(unsigned) at:&count];
    [self encodeArrayOfObjCType:"c" count:length at:bytes];
}
- (id)decodeObject {
    id object = nil;
    [self decodeValueOfObjCType:@encode(id) at:&object size:sizeof object];
    return [object autorelease];
}
- (void)decodeValuesOfObjCTypes:(const char *)types, ... {
    va_list list;
    va_start(list, types);
    while (types && *types) {
        NSUInteger size;
        const char *next = NSGetSizeAndAlignment(types, &size, NULL);
        [self decodeValueOfObjCType:types at:va_arg(list, void *) size:size];
        types = next;
    }
    va_end(list);
}
- (void)decodeArrayOfObjCType:(const char *)type count:(NSUInteger)count at:(void *)array {
    char text[512];
    NSUInteger size;
    array_type(text, sizeof text, type, count);
    NSGetSizeAndAlignment(type, &size, NULL);
    [self decodeValueOfObjCType:text at:array size:size * count];
}
- (void *)decodeBytesWithReturnedLength:(NSUInteger *)length {
    unsigned count = 0;
    [self decodeValueOfObjCType:@encode(unsigned) at:&count size:sizeof count];
    NSMutableData *data = [NSMutableData dataWithLength:count];
    [self decodeArrayOfObjCType:"c" count:count at:[data mutableBytes]];
    if (length)
        *length = count;
    return [data mutableBytes];
}
- (void)encodePropertyList:(id)list {
    [self encodeDataObject:list ? [NSPropertyListSerialization dataWithPropertyList:list format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL] : nil];
}
- (id)decodePropertyList {
    NSData *data = [self decodeDataObject];
    return data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL] : nil;
}
- (unsigned)systemVersion { return 1000; }
- (BOOL)allowsKeyedCoding { return NO; }

/* ---- With keys */

- (void)encodeObject:(id)object forKey:(NSString *)key { (void)object, (void)key, ABSTRACT(); }
- (void)encodeConditionalObject:(id)object forKey:(NSString *)key { (void)object, (void)key, ABSTRACT(); }
- (void)encodeBool:(BOOL)value forKey:(NSString *)key { (void)value, (void)key, ABSTRACT(); }
- (void)encodeInt:(int)value forKey:(NSString *)key { (void)value, (void)key, ABSTRACT(); }
- (void)encodeInt32:(int32_t)value forKey:(NSString *)key { (void)value, (void)key, ABSTRACT(); }
- (void)encodeInt64:(int64_t)value forKey:(NSString *)key { (void)value, (void)key, ABSTRACT(); }
- (void)encodeInteger:(NSInteger)value forKey:(NSString *)key { [self encodeInt64:value forKey:key]; }
- (void)encodeFloat:(float)value forKey:(NSString *)key { (void)value, (void)key, ABSTRACT(); }
- (void)encodeDouble:(double)value forKey:(NSString *)key { (void)value, (void)key, ABSTRACT(); }
- (void)encodeBytes:(const uint8_t *)bytes length:(NSUInteger)length forKey:(NSString *)key { (void)bytes, (void)length, (void)key, ABSTRACT(); }
- (BOOL)containsValueForKey:(NSString *)key { (void)key, ABSTRACT(); }
- (id)decodeObjectForKey:(NSString *)key { (void)key, ABSTRACT(); }
- (BOOL)decodeBoolForKey:(NSString *)key { (void)key, ABSTRACT(); }
- (int)decodeIntForKey:(NSString *)key { (void)key, ABSTRACT(); }
- (int32_t)decodeInt32ForKey:(NSString *)key { (void)key, ABSTRACT(); }
- (int64_t)decodeInt64ForKey:(NSString *)key { (void)key, ABSTRACT(); }
- (NSInteger)decodeIntegerForKey:(NSString *)key { return [self decodeInt64ForKey:key]; }
- (float)decodeFloatForKey:(NSString *)key { (void)key, ABSTRACT(); }
- (double)decodeDoubleForKey:(NSString *)key { (void)key, ABSTRACT(); }
- (const uint8_t *)decodeBytesForKey:(NSString *)key returnedLength:(NSUInteger *)length { (void)length, (void)key, ABSTRACT(); }

/* ---- Of classes */

- (BOOL)requiresSecureCoding { return NO; }
- (NSSet *)allowedClasses { return nil; }
- (NSDecodingFailurePolicy)decodingFailurePolicy { return NSDecodingFailurePolicyRaiseException; }
- (NSError *)error { return nil; }
- (void)failWithError:(NSError *)error {
    NSString *what = [[error userInfo] objectForKey:NSDebugDescriptionErrorKey];
    if ([self decodingFailurePolicy] == NSDecodingFailurePolicyRaiseException)
        @throw [NSException exceptionWithName:NSInvalidUnarchiveOperationException reason:what ? what : [error localizedDescription] userInfo:nil];
}

- (id)decodeObjectOfClass:(Class)class forKey:(NSString *)key { return [self decodeObjectOfClasses:class ? [NSSet setWithObject:class] : nil forKey:key]; }
- (id)decodeObjectOfClasses:(NSSet *)classes forKey:(NSString *)key {
    (void)classes; /* a coder that does not ask for secure coding does not look */
    return [self decodeObjectForKey:key];
}
- (id)decodePropertyListForKey:(NSString *)key {
    return [self decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSDictionary class], [NSString class], [NSNumber class], [NSData class], [NSDate class], nil]
                                forKey:key];
}

static bool is_of(id object, NSSet *classes) {
    for (Class class in classes)
        if ([object isKindOfClass:class])
            return true;
    return false;
}
static bool holds_containers(NSSet *classes) {
    for (Class class in classes)
        if ([class isSubclassOfClass:[NSArray class]] || [class isSubclassOfClass:[NSDictionary class]])
            return true;
    return false;
}
- (NSArray *)decodeArrayOfObjectsOfClass:(Class)class forKey:(NSString *)key {
    return [self decodeArrayOfObjectsOfClasses:class ? [NSSet setWithObject:class] : nil forKey:key];
}
- (NSArray *)decodeArrayOfObjectsOfClasses:(NSSet *)classes forKey:(NSString *)key {
    if (holds_containers(classes))
        return TqDamaged(self, @"an array of arrays or of dictionaries is read by -decodeObjectOfClasses:forKey:");
    NSArray *array = [self decodeObjectOfClasses:[(classes ? classes : [NSSet set]) setByAddingObject:[NSArray class]] forKey:key];
    if (!array)
        return nil;
    if (![array isKindOfClass:[NSArray class]])
        return TqDamaged(self, [NSString stringWithFormat:@"the value for %@ is no array", key]);
    for (id each in array)
        if ([each isKindOfClass:[NSArray class]] && !is_of(each, classes))
            return TqDamaged(self, [NSString stringWithFormat:@"the array for %@ holds another", key]);
    return array;
}
- (NSDictionary *)decodeDictionaryWithKeysOfClass:(Class)key_class objectsOfClass:(Class)class forKey:(NSString *)key {
    return [self decodeDictionaryWithKeysOfClasses:key_class ? [NSSet setWithObject:key_class] : nil
                                  objectsOfClasses:class ? [NSSet setWithObject:class] : nil forKey:key];
}
- (NSDictionary *)decodeDictionaryWithKeysOfClasses:(NSSet *)key_classes objectsOfClasses:(NSSet *)classes forKey:(NSString *)key {
    if (holds_containers(classes) || holds_containers(key_classes))
        return TqDamaged(self, @"a dictionary of arrays or of dictionaries is read by -decodeObjectOfClasses:forKey:");
    NSMutableSet *all = [NSMutableSet setWithObject:[NSDictionary class]];
    [all unionSet:key_classes ? key_classes : [NSSet set]];
    [all unionSet:classes ? classes : [NSSet set]];
    NSDictionary *dictionary = [self decodeObjectOfClasses:all forKey:key];
    if (!dictionary)
        return nil;
    if (![dictionary isKindOfClass:[NSDictionary class]])
        return TqDamaged(self, [NSString stringWithFormat:@"the value for %@ is no dictionary", key]);
    for (id each in dictionary)
        if (!is_of(each, key_classes) || !is_of([dictionary objectForKey:each], classes))
            return TqDamaged(self, [NSString stringWithFormat:@"the dictionary for %@ holds a key or a value of another class", key]);
    return dictionary;
}

/* ---- Of a whole archive: an error instead of an exception */

static id top_level(NSCoder *coder, NSError **error, id (^decode)(void)) {
    id object = nil;
    NSError *failure = nil;
    @try {
        object = decode();
        failure = [coder error];
    } @catch (NSException *exception) {
        if (![[exception name] isEqual:NSInvalidUnarchiveOperationException])
            @throw exception;
        failure = [NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderReadCorruptError
                                  userInfo:@{NSDebugDescriptionErrorKey : [exception reason] ? [exception reason] : @""}];
    }
    if (failure && error)
        *error = failure;
    return failure ? nil : object;
}
- (id)decodeTopLevelObjectAndReturnError:(NSError **)error {
    return top_level(self, error, ^{ return [self decodeObject]; });
}
- (id)decodeTopLevelObjectForKey:(NSString *)key error:(NSError **)error {
    return top_level(self, error, ^{ return [self decodeObjectForKey:key]; });
}
- (id)decodeTopLevelObjectOfClass:(Class)class forKey:(NSString *)key error:(NSError **)error {
    return top_level(self, error, ^{ return [self decodeObjectOfClass:class forKey:key]; });
}
- (id)decodeTopLevelObjectOfClasses:(NSSet *)classes forKey:(NSString *)key error:(NSError **)error {
    return top_level(self, error, ^{ return [self decodeObjectOfClasses:classes forKey:key]; });
}

@end

/* ---- Points, sizes and rectangles: two floats without a key, and a string with one */

@implementation NSCoder (NSGeometryCoding)
- (void)encodePoint:(NSPoint)point {
    float x = (float)point.x, y = (float)point.y;
    [self encodeValuesOfObjCTypes:"ff", &x, &y];
}
- (NSPoint)decodePoint {
    float x = 0, y = 0;
    [self decodeValuesOfObjCTypes:"ff", &x, &y];
    return NSMakePoint(x, y);
}
- (void)encodeSize:(NSSize)size { [self encodePoint:NSMakePoint(size.width, size.height)]; }
- (NSSize)decodeSize {
    NSPoint point = [self decodePoint];
    return NSMakeSize(point.x, point.y);
}
- (void)encodeRect:(NSRect)rect {
    [self encodePoint:rect.origin];
    [self encodeSize:rect.size];
}
- (NSRect)decodeRect {
    NSRect rect;
    rect.origin = [self decodePoint];
    rect.size = [self decodeSize];
    return rect;
}
@end

@implementation NSCoder (NSGeometryKeyedCoding)
- (void)encodePoint:(NSPoint)point forKey:(NSString *)key { [self encodeObject:NSStringFromPoint(point) forKey:key]; }
- (void)encodeSize:(NSSize)size forKey:(NSString *)key { [self encodeObject:NSStringFromSize(size) forKey:key]; }
- (void)encodeRect:(NSRect)rect forKey:(NSString *)key { [self encodeObject:NSStringFromRect(rect) forKey:key]; }
- (NSPoint)decodePointForKey:(NSString *)key {
    NSString *text = TqDecode(self, [NSString class], key);
    return text ? NSPointFromString(text) : NSZeroPoint;
}
- (NSSize)decodeSizeForKey:(NSString *)key {
    NSString *text = TqDecode(self, [NSString class], key);
    return text ? NSSizeFromString(text) : NSZeroSize;
}
- (NSRect)decodeRectForKey:(NSString *)key {
    NSString *text = TqDecode(self, [NSString class], key);
    return text ? NSRectFromString(text) : NSZeroRect;
}
@end

/* ---- What every object answers */

@implementation NSObject (NSCoderMethods)
- (Class)classForCoder { return [self class]; }
- (id)replacementObjectForCoder:(NSCoder *)coder {
    (void)coder;
    return self;
}
- (id)awakeAfterUsingCoder:(NSCoder *)coder {
    (void)coder;
    return self;
}
@end
@implementation NSObject (NSKeyedArchiverObjectSubstitution)
- (Class)classForKeyedArchiver { return [self classForCoder]; }
- (id)replacementObjectForKeyedArchiver:(NSKeyedArchiver *)archiver { return [self replacementObjectForCoder:archiver]; }
+ (NSArray *)classFallbacksForKeyedArchiver { return @[]; }
@end
@implementation NSObject (NSKeyedUnarchiverObjectSubstitution)
+ (Class)classForKeyedUnarchiver { return self; }
@end

/* ---- For the classes that are archived */

@implementation NSCoder (Tq)
- (void)tq_encodeObjects:(NSArray *)objects forKey:(NSString *)key {
    (void)key;
    NSUInteger i = 0;
    for (id each in objects)
        [self encodeObject:each forKey:[NSString stringWithFormat:@"NS.object.%lu", (unsigned long)i++]];
}
- (id)tq_decodeNextOfClasses:(NSSet *)classes {
    (void)classes;
    return [self decodeObject];
}
- (void)tq_encodeText:(NSString *)text forKey:(NSString *)key {
    (void)key;
    NSData *bytes = [text dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
    [self encodeBytes:[bytes bytes] length:[bytes length] forKey:@"NS.bytes"];
}
- (NSString *)tq_decodeTextForKey:(NSString *)key {
    (void)key;
    if (![self containsValueForKey:@"NS.bytes"])
        return nil;
    NSUInteger length = 0;
    const uint8_t *bytes = [self decodeBytesForKey:@"NS.bytes" returnedLength:&length];
    return [[[NSString alloc] initWithBytes:bytes ? (const void *)bytes : "" length:length encoding:NSUTF8StringEncoding] autorelease];
}
- (NSArray *)tq_decodeObjectsForKey:(NSString *)key {
    (void)key;
    NSMutableArray *objects = [NSMutableArray array];
    for (NSUInteger i = 0;; i++) {
        NSString *place = [NSString stringWithFormat:@"NS.object.%lu", (unsigned long)i];
        if (![self containsValueForKey:place])
            return objects;
        id object = [self decodeObjectForKey:place];
        if (!object)
            return nil;
        [objects addObject:object];
    }
}
@end

void TqNeedKeys(NSCoder *coder, id object) {
    if (![coder allowsKeyedCoding])
        TqRaise(TqInvalidArgument, "%s can be coded by a coder with keys only", object_getClassName(object));
}
id TqDamaged(NSCoder *coder, NSString *text) {
    [coder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderReadCorruptError userInfo:@{NSDebugDescriptionErrorKey : text}]];
    return nil;
}
id TqDecodeAny(NSCoder *coder, NSArray *classes, NSString *key) {
    NSSet *set = [NSSet setWithArray:classes];
    id object = [coder requiresSecureCoding] ? [coder decodeObjectOfClasses:set forKey:key] : [coder decodeObjectForKey:key];
    if (!object || is_of(object, set))
        return object;
    return TqDamaged(coder, [NSString stringWithFormat:@"the value for %@ is of the class %@", key, NSStringFromClass([object classForCoder])]);
}
id TqDecode(NSCoder *coder, Class class, NSString *key) { return TqDecodeAny(coder, @[class], key); }

void TqAppendPacked(NSMutableData *data, uint64_t value) {
    do {
        uint8_t byte = value & 0x7f;
        value >>= 7;
        if (value)
            byte |= 0x80;
        [data appendBytes:&byte length:1];
    } while (value);
}
bool TqReadPacked(const uint8_t *bytes, NSUInteger length, NSUInteger *at, uint64_t *value) {
    *value = 0;
    for (int shift = 0; shift < 64 && *at < length; shift += 7) {
        uint8_t byte = bytes[(*at)++];
        if (shift == 63 && byte > 1)
            return false;
        *value |= (uint64_t)(byte & 0x7f) << shift;
        if (!(byte & 0x80))
            return true;
    }
    return false;
}
