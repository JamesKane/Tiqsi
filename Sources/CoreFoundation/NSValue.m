/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSRange.h>
#import <Foundation/NSValue.h>

#include <string.h>

#include "TqNumbers.h"
#include "TqRuntime.h"
#include "TqUncounted.h"

/* The bytes, then the encoding. */
typedef struct {
    TqInstance base;
    size_t size;
    char *type;
    unsigned char bytes[];
} TqValueLayout;

@interface TqValue : NSValue
@end

/* The one instance that +[NSValue alloc] gives. */
@interface TqValuePlaceholder : NSValue
@end

static size_t size_of(NSValue *value) {
    size_t size, alignment;
    const char *type = [value objCType];
    if (!TqEncodingSize(type, &size, &alignment))
        TqRaise(TqInvalidArgument, "NSValue: the type encoded as %s has no size", type ? type : "(null)");
    return size;
}

@implementation NSValue

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSValue class] ? (id)&TqValuePlaceholderObject : [super allocWithZone:zone];
}

/* The two primitive methods are a subclass's to give. */
- (const char *)objCType {
    TqRaise(TqInvalidArgument, "-[%s objCType]: a subclass must give it", object_getClassName(self));
}

- (void)getValue:(void *)value {
    (void)value;
    TqRaise(TqInvalidArgument, "-[%s getValue:]: a subclass must give it", object_getClassName(self));
}

- (void)getValue:(void *)value size:(NSUInteger)size {
    size_t expected = size_of(self);
    if (size != expected)
        TqRaise(TqInvalidArgument,
                "Cannot get value with size %lu. The type encoded as %s is expected to be %zu bytes", size,
                [self objCType], expected);
    [self getValue:value];
}

- (instancetype)initWithBytes:(const void *)value objCType:(const char *)type {
    (void)value, (void)type;
    TqRaise(TqInvalidArgument, "*** initialization method -%s cannot be sent to an abstract object of class %s: "
            "Create a concrete instance!", sel_getName(_cmd), object_getClassName(self));
}

+ (NSValue *)valueWithBytes:(const void *)value objCType:(const char *)type {
    return [[[self alloc] initWithBytes:value objCType:type] autorelease];
}

+ (NSValue *)value:(const void *)value withObjCType:(const char *)type {
    return [self valueWithBytes:value objCType:type];
}

+ (NSValue *)valueWithNonretainedObject:(id)anObject {
    return [NSValue valueWithBytes:&anObject objCType:@encode(void *)];
}

+ (NSValue *)valueWithPointer:(const void *)pointer {
    return [NSValue valueWithBytes:&pointer objCType:@encode(void *)];
}

+ (NSValue *)valueWithRange:(NSRange)range {
    return [NSValue valueWithBytes:&range objCType:@encode(NSRange)];
}

/* The first bytes, whatever the value's type is. */
- (void)tq_getBytes:(void *)result size:(size_t)size {
    size_t held = size_of(self);
    unsigned char bytes[held + 1];
    [self getValue:bytes];
    memcpy(result, bytes, held < size ? held : size);
}

- (id)nonretainedObjectValue {
    return (id)[self pointerValue];
}

- (void *)pointerValue {
    void *pointer = NULL;
    [self tq_getBytes:&pointer size:sizeof pointer];
    return pointer;
}

- (NSRange)rangeValue {
    NSRange range = {0, 0};
    [self tq_getBytes:&range size:sizeof range];
    return range;
}

- (BOOL)isEqualToValue:(NSValue *)value {
    if (self == value)
        return YES;
    if (!value || strcmp([self objCType], [value objCType]) != 0)
        return NO;
    size_t size = size_of(self);
    unsigned char ours[size + 1], theirs[size + 1];
    [self getValue:ours];
    [value getValue:theirs];
    return memcmp(ours, theirs, size) == 0;
}

- (BOOL)isEqual:(id)object {
    return self == object || (object && [object isKindOfClass:[NSValue class]] && [self isEqualToValue:object]);
}

- (NSUInteger)hash {
    size_t size = size_of(self);
    unsigned char bytes[size + 1];
    [self getValue:bytes];
    NSUInteger hash = 0xCBF29CE484222325u;
    for (size_t i = 0; i < size; i++)
        hash = (hash ^ bytes[i]) * 0x100000001B3u;
    return hash;
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}

@end

@implementation TqValue

- (const char *)objCType {
    return ((TqValueLayout *)self)->type;
}

- (void)getValue:(void *)value {
    TqValueLayout *layout = (TqValueLayout *)self;
    memcpy(value, layout->bytes, layout->size);
}

- (void)dealloc {
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}

@end

@implementation TqValuePlaceholder

- (instancetype)init { return nil; }

- (instancetype)initWithBytes:(const void *)value objCType:(const char *)type {
    size_t size, alignment;
    if (!TqEncodingSize(type, &size, &alignment))
        TqRaise(TqInvalidArgument, "NSValue: the type encoded as %s has no size", type ? type : "(null)");
    size_t length = strlen(type) + 1;
    TqValueLayout *made = TqCreate(NULL, [TqValue class], TqTypeObject, sizeof *made + size + length);
    if (!made)
        return nil;
    made->size = size;
    made->type = (char *)made->bytes + size;
    memcpy(made->bytes, value, size);
    memcpy(made->type, type, length);
    return (id)made;
}

TQ_NEVER_COUNTED

@end
