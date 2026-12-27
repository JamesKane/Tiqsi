/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/keyed-archives.md §1, §2 */
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "TqArchive.h"
#include "TqPropertyList.h"
#include "TqRuntime.h"

NSExceptionName const NSInvalidArchiveOperationException = @"NSInvalidArchiveOperationException";
NSString *const NSKeyedArchiveRootObjectKey = @"root";

typedef struct Frame {
    struct Frame *outer;
    NSMutableDictionary *values;
    unsigned next; /* of the values without a key */
} Frame;
struct TqArchive {
    NSMutableData *data;
    NSMutableArray *objects, *held;
    CFMutableDictionaryRef places;   /* of objects, by address: the place and one */
    CFMutableDictionaryRef replaced; /* by address; CFNull if by nil */
    CFMutableDictionaryRef classes;  /* the places of classes, by name */
    NSMutableDictionary *names;
    Frame top, *frame;
    NSPropertyListFormat format;
    id<NSKeyedArchiverDelegate> delegate;
    bool secure, finished;
};

static pthread_mutex_t names_lock = PTHREAD_MUTEX_INITIALIZER;
static NSMutableDictionary *names; /* that are set for all archivers: by the class's name */

@implementation NSKeyedArchiver

#define A (_tq_archive)

static void check_open(NSKeyedArchiver *self) {
    if (self->_tq_archive->finished)
        TqRaise((CFStringRef)NSInvalidArchiveOperationException, "the archive is finished, and nothing more can be encoded");
}
static id place(uint32_t index) { return [TqArchiveReferenceMake(index) autorelease]; }

static void put(NSKeyedArchiver *self, NSString *key, id value) {
    check_open(self);
    if (!key)
        TqRaise(TqInvalidArgument, "a value cannot be encoded for the key nil");
    if ([key hasPrefix:@"$"])
        key = [@"$" stringByAppendingString:key];
    [self->_tq_archive->frame->values setObject:value forKey:key];
}
static void put_next(NSKeyedArchiver *self, id value) {
    check_open(self);
    Frame *frame = self->_tq_archive->frame;
    [frame->values setObject:value forKey:[NSString stringWithFormat:@"$%u", frame->next++]];
}

/* ---- Classes */

static NSString *name_of(NSKeyedArchiver *self, Class class) {
    NSString *name = [self classNameForClass:class];
    if (!name)
        name = [[self class] classNameForClass:class];
    return name;
}
/* The first of the list is the name. A class that was given another name has no list of what it is. */
static id reference_of_names(NSKeyedArchiver *self, NSArray *list, NSArray *hints, bool renamed) {
    struct TqArchive *archive = self->_tq_archive;
    NSString *name = [list objectAtIndex:0];
    uintptr_t known = (uintptr_t)CFDictionaryGetValue(archive->classes, name);
    if (!known) {
        NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithObjectsAndKeys:name, @"$classname", renamed ? nil : list, @"$classes", nil];
        if ([hints count])
            [entry setObject:hints forKey:@"$classhints"];
        known = [archive->objects count];
        [archive->objects addObject:entry];
        CFDictionarySetValue(archive->classes, name, (const void *)known);
    }
    return place((uint32_t)known);
}
static id reference_of_class(NSKeyedArchiver *self, id object) {
    if ([object respondsToSelector:@selector(tq_archivedNames)])
        return reference_of_names(self, [object tq_archivedNames], nil, false);
    Class class = [object classForKeyedArchiver];
    NSMutableArray *list = [NSMutableArray array];
    for (Class each = class; each; each = class_getSuperclass(each)) {
        NSString *name = name_of(self, each);
        [list addObject:name ? name : NSStringFromClass(each)];
    }
    return reference_of_names(self, list, [class classFallbacksForKeyedArchiver], name_of(self, class) != nil);
}

/* ---- Objects */

static uint32_t reserve(NSKeyedArchiver *self, id object) {
    struct TqArchive *archive = self->_tq_archive;
    NSUInteger index = [archive->objects count];
    if (index >= UINT32_MAX)
        TqRaise(TqInvalidArgument, "an archive cannot hold so many objects");
    [archive->objects addObject:@"$null"];
    [archive->held addObject:object];
    CFDictionarySetValue(archive->places, object, (const void *)(uintptr_t)(index << 1));
    return (uint32_t)index;
}
/* What stands for the object, or nil. */
static id replacement_of(NSKeyedArchiver *self, id object) {
    struct TqArchive *archive = self->_tq_archive;
    id known = (id)CFDictionaryGetValue(archive->replaced, object);
    if (known)
        return known == (id)kCFNull ? nil : known;
    id result = [object replacementObjectForKeyedArchiver:self];
    if (result && [archive->delegate respondsToSelector:@selector(archiver:willEncodeObject:)])
        result = [archive->delegate archiver:self willEncodeObject:result];
    if (result != object) {
        if ([archive->delegate respondsToSelector:@selector(archiver:willReplaceObject:withObject:)])
            [archive->delegate archiver:self willReplaceObject:object withObject:result];
        [archive->held addObject:object];
    }
    if (result)
        [archive->held addObject:result];
    CFDictionarySetValue(archive->replaced, object, result ? (void *)result : (void *)kCFNull);
    return result;
}
/* What stands in the list of objects itself, or nil if the object has a dictionary there. */
static id inline_value(NSKeyedArchiver *self, id object) {
    if ([object respondsToSelector:@selector(tq_archivedNames)])
        return nil;
    Class class = [object classForKeyedArchiver];
    if (name_of(self, class))
        return nil;
    if (class == [NSString class])
        return [object isEqualToString:@"$null"] ? nil : [NSString stringWithString:object];
    if (class == [NSData class])
        return [NSData dataWithData:object];
    return class == [NSNumber class] ? object : nil;
}
/* A place's value in the table is twice the place, and one more once the object is there. */
static id reference(NSKeyedArchiver *self, id object, bool conditional) {
    struct TqArchive *archive = self->_tq_archive;
    check_open(self);
    if (!object)
        return place(0);
    uintptr_t known;
    const void *found;
    if (CFDictionaryGetValueIfPresent(archive->places, object, &found) && ((uintptr_t)found & 1 || conditional))
        return place((uint32_t)((uintptr_t)found >> 1));
    if (conditional)
        return place(reserve(self, object));
    id original = object;
    object = replacement_of(self, object);
    if (!object)
        return place(0);
    uint32_t index;
    if (CFDictionaryGetValueIfPresent(archive->places, object, &found)) {
        known = (uintptr_t)found;
        if (known & 1)
            return place((uint32_t)(known >> 1));
        index = (uint32_t)(known >> 1);
    } else if (CFDictionaryGetValueIfPresent(archive->places, original, &found))
        index = (uint32_t)((uintptr_t)found >> 1); /* it was conditional: its place is the replacement's */
    else
        index = reserve(self, object);
    CFDictionarySetValue(archive->places, object, (const void *)((uintptr_t)index << 1 | 1));
    [archive->held addObject:object];

    id value = inline_value(self, object);
    if (value)
        [archive->objects replaceObjectAtIndex:index withObject:value];
    else {
        Class class = [object classForKeyedArchiver];
        if (archive->secure && !([class conformsToProtocol:@protocol(NSSecureCoding)] && [class supportsSecureCoding]))
            /* That name is Apple's. */
            @throw [NSException exceptionWithName:NSInvalidUnarchiveOperationException
                                           reason:[NSString stringWithFormat:@"the class %@ does not support secure coding", NSStringFromClass(class)]
                                         userInfo:nil];
        Frame frame = {archive->frame, [NSMutableDictionary dictionary], 0};
        [archive->objects replaceObjectAtIndex:index withObject:frame.values];
        archive->frame = &frame;
        @try {
            [object encodeWithCoder:self];
        } @catch (id exception) {
            archive->frame = frame.outer;
            @throw exception;
        }
        archive->frame = frame.outer;
        [frame.values setObject:reference_of_class(self, object) forKey:@"$class"];
    }
    if ([archive->delegate respondsToSelector:@selector(archiver:didEncodeObject:)])
        [archive->delegate archiver:self didEncodeObject:object];
    return place(index);
}

/* ---- Making one */

- (instancetype)initForWritingWithMutableData:(NSMutableData *)data {
    if (!(self = [super init]))
        return nil;
    A = calloc(1, sizeof *A);
    if (!A)
        TqFail("no memory for an archiver");
    A->data = data ? [data retain] : [[NSMutableData alloc] init];
    A->objects = [[NSMutableArray alloc] initWithObjects:@"$null", nil];
    A->held = [[NSMutableArray alloc] init];
    A->places = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    A->replaced = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    A->classes = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, NULL);
    A->names = [[NSMutableDictionary alloc] init];
    A->top.values = [[NSMutableDictionary alloc] init];
    A->frame = &A->top;
    A->format = NSPropertyListBinaryFormat_v1_0;
    return self;
}
- (instancetype)init { return [self initForWritingWithMutableData:nil]; }
- (instancetype)initRequiringSecureCoding:(BOOL)secure {
    if ((self = [self initForWritingWithMutableData:nil]))
        A->secure = secure;
    return self;
}
- (void)dealloc {
    if (A) {
        [A->data release];
        [A->objects release];
        [A->held release];
        CFRelease(A->places);
        CFRelease(A->replaced);
        CFRelease(A->classes);
        [A->names release];
        [A->top.values release];
        free(A);
    }
    [super dealloc];
}

+ (NSData *)archivedDataWithRootObject:(id)object requiringSecureCoding:(BOOL)secure error:(NSError **)error {
    NSKeyedArchiver *archiver = [[[self alloc] initRequiringSecureCoding:secure] autorelease];
    @try {
        [archiver encodeObject:object forKey:NSKeyedArchiveRootObjectKey];
        return [archiver encodedData];
    } @catch (NSException *exception) {
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderInvalidValueError
                                     userInfo:@{NSDebugDescriptionErrorKey : [exception reason] ? [exception reason] : [exception name]}];
        return nil;
    }
}
+ (NSData *)archivedDataWithRootObject:(id)object {
    NSKeyedArchiver *archiver = [[[self alloc] initForWritingWithMutableData:nil] autorelease];
    [archiver encodeObject:object forKey:NSKeyedArchiveRootObjectKey];
    return [archiver encodedData];
}
+ (BOOL)archiveRootObject:(id)object toFile:(NSString *)path { return [[self archivedDataWithRootObject:object] writeToFile:path atomically:YES]; }

- (void)finishEncoding {
    if (A->finished)
        return;
    if ([A->delegate respondsToSelector:@selector(archiverWillFinish:)])
        [A->delegate archiverWillFinish:self];
    NSDictionary *list = @{@"$version" : @100000, @"$archiver" : @"NSKeyedArchiver", @"$top" : A->top.values, @"$objects" : A->objects};
    NSError *error = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:list format:A->format options:0 error:&error];
    if (!data)
        TqRaise((CFStringRef)NSInvalidArchiveOperationException, "the archive cannot be written as a property list");
    [A->data setData:data];
    A->finished = true;
    if ([A->delegate respondsToSelector:@selector(archiverDidFinish:)])
        [A->delegate archiverDidFinish:self];
}
- (NSData *)encodedData {
    [self finishEncoding];
    return [[A->data copy] autorelease];
}

- (id<NSKeyedArchiverDelegate>)delegate { return A->delegate; }
- (void)setDelegate:(id<NSKeyedArchiverDelegate>)delegate { A->delegate = delegate; }
- (NSPropertyListFormat)outputFormat { return A->format; }
- (void)setOutputFormat:(NSPropertyListFormat)format {
    if (format != NSPropertyListBinaryFormat_v1_0 && format != NSPropertyListXMLFormat_v1_0)
        TqRaise(TqInvalidArgument, "an archive cannot be written in the format %lu", (unsigned long)format);
    A->format = format;
}
- (BOOL)requiresSecureCoding { return A->secure; }
- (void)setRequiresSecureCoding:(BOOL)secure { A->secure = secure; }
- (BOOL)allowsKeyedCoding { return YES; }
- (unsigned)systemVersion { return 2000; }
- (NSInteger)versionForClassName:(NSString *)name { return [NSClassFromString(name) version]; }

+ (void)setClassName:(NSString *)name forClass:(Class)class {
    pthread_mutex_lock(&names_lock);
    if (!names)
        names = [[NSMutableDictionary alloc] init];
    NSString *copy = [name copy];
    if (copy)
        [names setObject:copy forKey:NSStringFromClass(class)];
    else
        [names removeObjectForKey:NSStringFromClass(class)];
    [copy release];
    pthread_mutex_unlock(&names_lock);
}
+ (NSString *)classNameForClass:(Class)class {
    pthread_mutex_lock(&names_lock);
    NSString *name = [[[names objectForKey:NSStringFromClass(class)] retain] autorelease];
    pthread_mutex_unlock(&names_lock);
    return name;
}
- (void)setClassName:(NSString *)name forClass:(Class)class {
    if (name)
        [A->names setObject:[[name copy] autorelease] forKey:NSStringFromClass(class)];
    else
        [A->names removeObjectForKey:NSStringFromClass(class)];
}
- (NSString *)classNameForClass:(Class)class { return [A->names objectForKey:NSStringFromClass(class)]; }

/* ---- With keys */

- (void)encodeObject:(id)object forKey:(NSString *)key { put(self, key, reference(self, object, false)); }
- (void)encodeConditionalObject:(id)object forKey:(NSString *)key { put(self, key, reference(self, object, true)); }
- (void)encodeBool:(BOOL)value forKey:(NSString *)key { put(self, key, [NSNumber numberWithBool:value]); }
- (void)encodeInt:(int)value forKey:(NSString *)key { put(self, key, [NSNumber numberWithInt:value]); }
- (void)encodeInt32:(int32_t)value forKey:(NSString *)key { put(self, key, [NSNumber numberWithInt:value]); }
- (void)encodeInt64:(int64_t)value forKey:(NSString *)key { put(self, key, [NSNumber numberWithLongLong:value]); }
- (void)encodeInteger:(NSInteger)value forKey:(NSString *)key { put(self, key, [NSNumber numberWithInteger:value]); }
- (void)encodeFloat:(float)value forKey:(NSString *)key { put(self, key, [NSNumber numberWithFloat:value]); }
- (void)encodeDouble:(double)value forKey:(NSString *)key { put(self, key, [NSNumber numberWithDouble:value]); }
- (void)encodeBytes:(const uint8_t *)bytes length:(NSUInteger)length forKey:(NSString *)key { put(self, key, [NSData dataWithBytes:bytes length:length]); }
- (void)tq_encodeObjects:(NSArray *)objects forKey:(NSString *)key {
    NSMutableArray *references = [NSMutableArray array];
    for (id each in objects)
        [references addObject:reference(self, each, false)];
    put(self, key, references);
}
- (void)tq_encodeText:(NSString *)text forKey:(NSString *)key { put(self, key, [NSString stringWithString:text]); }

/* ---- Without */

- (void)encodeObject:(id)object { put_next(self, reference(self, object, false)); }
- (void)encodeConditionalObject:(id)object { put_next(self, reference(self, object, true)); }
- (void)encodeDataObject:(NSData *)data { [self encodeObject:data]; }
- (void)encodePropertyList:(id)list { [self encodeObject:list]; }
- (void)encodeBytes:(const void *)bytes length:(NSUInteger)length { put_next(self, [NSData dataWithBytes:bytes length:length]); }

static id value_at(NSKeyedArchiver *self, char type, const void *at) {
    switch (type) {
#define NUMBER(CODE, TYPE, METHOD) case CODE: return [NSNumber METHOD *(const TYPE *)at];
        NUMBER('c', signed char, numberWithChar:)
        NUMBER('C', unsigned char, numberWithUnsignedChar:)
        NUMBER('s', short, numberWithShort:)
        NUMBER('S', unsigned short, numberWithUnsignedShort:)
        NUMBER('i', int, numberWithInt:)
        NUMBER('I', unsigned, numberWithUnsignedInt:)
        NUMBER('l', int, numberWithInt:) /* on every system of 64 bits, l is written for 32 */
        NUMBER('L', unsigned, numberWithUnsignedInt:)
        NUMBER('q', long long, numberWithLongLong:)
        NUMBER('Q', unsigned long long, numberWithUnsignedLongLong:)
        NUMBER('f', float, numberWithFloat:)
        NUMBER('d', double, numberWithDouble:)
        NUMBER('B', bool, numberWithBool:)
    case '@': return reference(self, *(const id *)at, false);
    case '#': return reference(self, *(const Class *)at ? NSStringFromClass(*(const Class *)at) : nil, false);
    case ':': return reference(self, *(const SEL *)at ? NSStringFromSelector(*(const SEL *)at) : nil, false);
    case '*': return reference(self, *(char *const *)at ? [NSString stringWithUTF8String:*(char *const *)at] : nil, false);
    case '{':
    case '(': TqRaise(TqInvalidArgument, "an archiver cannot encode a structure");
    default: TqRaise(TqInvalidArgument, "an archiver cannot encode the type %c", type ? type : ' ');
    }
}
- (void)encodeValueOfObjCType:(const char *)type at:(const void *)address {
    check_open(self);
    if (!type || !address)
        TqRaise(TqInvalidArgument, "a value cannot be encoded without a type or an address");
    if (*type != '[') {
        put_next(self, value_at(self, *type, address));
        return;
    }
    char *item;
    NSUInteger count = strtoul(type + 1, &item, 10), size;
    NSGetSizeAndAlignment(item, &size, NULL);
    NSMutableDictionary *entry = [NSMutableDictionary dictionary];
    uint32_t index = reserve(self, entry);
    for (NSUInteger i = 0; i < count; i++)
        [entry setObject:value_at(self, *item, (const char *)address + i * size) forKey:[NSString stringWithFormat:@"$%lu", (unsigned long)i]];
    [entry setObject:[NSNumber numberWithUnsignedInteger:count] forKey:@"NS.count"];
    [entry setObject:[NSNumber numberWithUnsignedInteger:size] forKey:@"NS.size"];
    [entry setObject:[NSNumber numberWithInt:*item] forKey:@"NS.type"];
    [entry setObject:reference_of_names(self, @[@"_NSKeyedCoderOldStyleArray", @"NSObject"], nil, false) forKey:@"$class"];
    [A->objects replaceObjectAtIndex:index withObject:entry];
    put_next(self, place(index));
}

@end
