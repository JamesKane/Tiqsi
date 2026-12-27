/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/keyed-archives.md §2 to §4 */
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "TqArchive.h"
#include "TqPropertyList.h"
#include "TqRuntime.h"

NSExceptionName const NSInvalidUnarchiveOperationException = @"NSInvalidUnarchiveOperationException";

typedef struct Frame {
    struct Frame *outer;
    NSDictionary *values;
    unsigned next;
    NSSet *allowed; /* what the object was asked for as; nil if nobody said */
} Frame;
struct TqUnarchive {
    NSData *data;
    NSArray *objects;
    NSUInteger count;
    id *made;             /* by place, once the object is allocated */
    uint8_t *done;        /* by place: its own reading is over */
    Class *classes;       /* by place */
    NSMutableDictionary *names;
    NSMutableArray *held; /* sets of classes */
    Frame top, *frame;
    NSError *error;
    id<NSKeyedUnarchiverDelegate> delegate;
    const char *stack;    /* where the outermost object is read */
    size_t deepest;
    NSDecodingFailurePolicy policy;
    bool secure, finished;
};

static pthread_mutex_t names_lock = PTHREAD_MUTEX_INITIALIZER;
static NSMutableDictionary *names; /* that are set for all: classes by name */

@implementation NSKeyedUnarchiver

#define A (_tq_archive)

static id fail_with(NSKeyedUnarchiver *self, NSInteger code, NSString *text) {
    [self failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:@{NSDebugDescriptionErrorKey : text}]];
    return nil;
}
#define FAIL(...) fail_with(self, NSCoderReadCorruptError, [NSString stringWithFormat:__VA_ARGS__])

/* An exception of its own, where errors are exceptions. */
static void too_large(NSKeyedUnarchiver *self, NSString *key, NSNumber *value) {
    if (self->_tq_archive->policy == NSDecodingFailurePolicyRaiseException)
        TqRaise((CFStringRef)NSRangeException, "the value for %s is too large for the type that is asked for", [key UTF8String]);
    FAIL(@"the value for %@, %@, is too large for the type that is asked for", key, value);
}

/* ---- The values of the object that is being read */

/* False if nothing can be read any more. */
static bool check_open(NSKeyedUnarchiver *self) {
    if (self->_tq_archive->finished)
        TqRaise((CFStringRef)NSInvalidUnarchiveOperationException, "the archive is finished, and nothing more can be decoded");
    return !self->_tq_archive->error;
}
static id held_for(NSKeyedUnarchiver *self, NSString *key) {
    if ([key hasPrefix:@"$"])
        key = [@"$" stringByAppendingString:key];
    return key ? [self->_tq_archive->frame->values objectForKey:key] : nil;
}
static id value_for(NSKeyedUnarchiver *self, NSString *key) { return check_open(self) ? held_for(self, key) : nil; }
static id next_value(NSKeyedUnarchiver *self) {
    if (!check_open(self))
        return nil;
    Frame *frame = self->_tq_archive->frame;
    id value = [frame->values objectForKey:[NSString stringWithFormat:@"$%u", frame->next]];
    if (!value)
        return FAIL(@"there is no further value without a key");
    frame->next++;
    return value;
}
typedef enum { Whole, Real, Truth, Other } Kind;
static Kind kind_of(id value) {
    if (![value isKindOfClass:[NSNumber class]])
        return Other;
    if (CFGetTypeID(value) == CFBooleanGetTypeID())
        return Truth;
    return CFNumberIsFloatType((CFNumberRef)value) ? Real : Whole;
}
static int64_t whole(NSKeyedUnarchiver *self, id value, NSString *key, int64_t least, int64_t most) {
    if (!value)
        return 0;
    if (kind_of(value) != Whole) {
        FAIL(@"the value for %@ is no whole number", key);
        return 0;
    }
    int64_t number = [value longLongValue];
    if (number < least || number > most) {
        too_large(self, key, value);
        return 0;
    }
    return number;
}
static double real(NSKeyedUnarchiver *self, id value, NSString *key) {
    if (value && kind_of(value) != Real) {
        FAIL(@"the value for %@ is no floating-point number", key);
        return 0;
    }
    return [value doubleValue];
}

/* ---- Classes */

static NSString *string_in(NSDictionary *entry, NSString *key) {
    id value = [entry objectForKey:key];
    return [value isKindOfClass:[NSString class]] ? value : nil;
}
static NSArray *strings_in(NSDictionary *entry, NSString *key) {
    NSArray *value = [entry objectForKey:key];
    if (![value isKindOfClass:[NSArray class]])
        return nil;
    for (id each in value)
        if (![each isKindOfClass:[NSString class]])
            return nil;
    return value;
}
static Class class_named(NSKeyedUnarchiver *self, NSString *name) {
    Class class = [self classForClassName:name];
    if (!class)
        class = [[self class] classForClassName:name];
    if (!class)
        class = TqClassOfArchivedName(name);
    return class ? class : NSClassFromString(name);
}
static Method class_method(Class class, SEL selector) { return class_getClassMethod(class, selector); }
/* The class that defines the method which this one has. */
static Class definer(Class class, SEL selector, Method (*get)(Class, SEL)) {
    Method method = get(class, selector);
    for (Class above; (above = class_getSuperclass(class)) && get(above, selector) == method;)
        class = above;
    return class;
}
static bool is_secure(NSKeyedUnarchiver *self, Class class) {
    if (![class conformsToProtocol:@protocol(NSSecureCoding)] || ![class supportsSecureCoding]) {
        FAIL(@"the class %@ does not support secure coding", NSStringFromClass(class));
        return false;
    }
    Class says = definer(class, @selector(supportsSecureCoding), class_method), reads = definer(class, @selector(initWithCoder:), class_getInstanceMethod);
    if (reads != says && [reads isSubclassOfClass:says]) {
        FAIL(@"the class %@ has its own -initWithCoder: and does not say itself that it supports secure coding", NSStringFromClass(reads));
        return false;
    }
    return true;
}
static Class class_at(NSKeyedUnarchiver *self, id reference, NSString *key) {
    struct TqUnarchive *archive = self->_tq_archive;
    uint32_t index;
    if (!TqArchiveReferenceIs(reference, &index) || index == 0)
        return FAIL(@"the object for %@ has no class", key);
    if (index >= archive->count)
        return FAIL(@"a reference is beyond the end of the archive");
    if (archive->classes[index])
        return archive->classes[index];
    NSDictionary *entry = [archive->objects objectAtIndex:index];
    NSString *name = [entry isKindOfClass:[NSDictionary class]] ? string_in(entry, @"$classname") : nil;
    if (!name)
        return FAIL(@"the class of the object for %@ has no name", key);
    Class class = class_named(self, name);
    if (!class) {
        NSArray *hints = strings_in(entry, @"$classhints"), *all = strings_in(entry, @"$classes");
        for (NSUInteger i = 0; i < [hints count] && !class; i++)
            class = class_named(self, [hints objectAtIndex:i]);
        if (!class && [archive->delegate respondsToSelector:@selector(unarchiver:cannotDecodeObjectOfClassName:originalClasses:)])
            class = [archive->delegate unarchiver:self cannotDecodeObjectOfClassName:name originalClasses:all];
    }
    if (!class)
        return FAIL(@"there is no class %@, which the object for %@ is of", name, key);
    class = [class classForKeyedUnarchiver];
    if (archive->secure && !is_secure(self, class))
        return Nil;
    if (![class instancesRespondToSelector:@selector(initWithCoder:)])
        return FAIL(@"the class %@, which the object for %@ is of, cannot be decoded", name, key);
    archive->classes[index] = class;
    return class;
}

/* docs/lld/keyed-archives.md §4: what a class that is asked for also accepts */
static Class accepted(Class class) {
    static Class pairs[8][2];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class all[8][2] = {{[NSMutableString class], [NSString class]}, {[NSMutableData class], [NSData class]}, {[NSMutableArray class], [NSArray class]},
                           {[NSMutableDictionary class], [NSDictionary class]}, {[NSMutableSet class], [NSSet class]},
                           {[NSMutableOrderedSet class], [NSOrderedSet class]}, {[NSMutableIndexSet class], [NSIndexSet class]},
                           {[NSMutableAttributedString class], [NSAttributedString class]}};
        memcpy(pairs, all, sizeof pairs);
    });
    for (int i = 0; i < 8; i++)
        if (class == pairs[i][0])
            return pairs[i][1];
    return class;
}
static bool is_allowed(NSKeyedUnarchiver *self, Class class, NSSet *allowed, NSString *key) {
    if (!self->_tq_archive->secure)
        return true;
    for (Class each in allowed)
        if ([class isSubclassOfClass:accepted(each)])
            return true;
    NSMutableArray *list = [NSMutableArray array];
    for (Class each in allowed)
        [list addObject:NSStringFromClass(each)];
    [list sortUsingSelector:@selector(compare:)];
    FAIL(@"the value for %@ is of the class %@, and allowed are: %@", key, NSStringFromClass(class), [list componentsJoinedByString:@", "]);
    return false;
}

/* ---- Objects */

static id object_at(NSKeyedUnarchiver *self, id reference, NSString *key, NSSet *allowed);

/* Of the object in the archive that is an array of C, one value into memory. */
static bool take_value(NSKeyedUnarchiver *self, char type, id value, void *at, NSSet *allowed) {
#define WHOLE(CODE, TYPE, LEAST, MOST) case CODE: *(TYPE *)at = (TYPE)whole(self, value, @"$", LEAST, MOST); break;
    switch (type) {
        WHOLE('c', signed char, INT8_MIN, INT8_MAX)
        WHOLE('C', unsigned char, 0, UINT8_MAX)
        WHOLE('s', short, INT16_MIN, INT16_MAX)
        WHOLE('S', unsigned short, 0, UINT16_MAX)
        WHOLE('i', int, INT32_MIN, INT32_MAX)
        WHOLE('I', unsigned, 0, UINT32_MAX)
        WHOLE('l', int, INT32_MIN, INT32_MAX)
        WHOLE('L', unsigned, 0, UINT32_MAX)
        WHOLE('q', long long, INT64_MIN, INT64_MAX)
        WHOLE('Q', unsigned long long, INT64_MIN, INT64_MAX)
    case 'f': *(float *)at = (float)real(self, value, @"$"); break;
    case 'd': *(double *)at = real(self, value, @"$"); break;
    case 'B':
        if (value && kind_of(value) != Truth)
            FAIL(@"a value is no truth value");
        *(bool *)at = [value boolValue];
        break;
    case '@': *(id *)at = [object_at(self, value, @"$", allowed) retain]; break;
    case '#':
    case ':':
    case '*': {
        NSString *text = object_at(self, value, @"$", allowed);
        if (text && ![text isKindOfClass:[NSString class]])
            text = FAIL(@"a value is no string");
        if (type == '#')
            *(Class *)at = text ? NSClassFromString(text) : Nil;
        else if (type == ':')
            *(SEL *)at = text ? NSSelectorFromString(text) : NULL;
        else
            *(const char **)at = text ? [text UTF8String] : NULL;
        break;
    }
    default: TqRaise(TqInvalidArgument, "an unarchiver cannot decode the type %c", type ? type : ' ');
    }
    return !self->_tq_archive->error;
}

static id read_object(NSKeyedUnarchiver *self, uint32_t index, NSDictionary *entry, Class class, NSString *key, NSSet *allowed) {
    struct TqUnarchive *archive = self->_tq_archive;
    char here;
    bool outermost = !archive->stack;
    if (outermost)
        archive->stack = &here;
    if ((size_t)labs(archive->stack - &here) > archive->deepest)
        return FAIL(@"the objects for %@ are too deep within each other", key);
    Frame frame = {archive->frame, entry, 0, allowed};
    id object = [class alloc];
    archive->made[index] = object;
    archive->frame = &frame;
    @try {
        object = [object initWithCoder:self];
        archive->made[index] = object;
        if (object && !archive->error) {
            object = [object awakeAfterUsingCoder:self];
            archive->made[index] = object;
        }
    } @catch (id exception) {
        archive->made[index] = nil; /* whoever raised has it */
        archive->frame = frame.outer;
        if (outermost)
            archive->stack = NULL;
        @throw exception;
    }
    archive->frame = frame.outer;
    if (outermost)
        archive->stack = NULL;
    archive->done[index] = 1;
    if (!object || archive->error)
        return nil;
    if ([archive->delegate respondsToSelector:@selector(unarchiver:didDecodeObject:)]) {
        id other = [archive->delegate unarchiver:self didDecodeObject:object];
        if (other != object) {
            if ([archive->delegate respondsToSelector:@selector(unarchiver:willReplaceObject:withObject:)])
                [archive->delegate unarchiver:self willReplaceObject:object withObject:other];
            archive->made[index] = [other retain];
            [object autorelease];
            object = other;
        }
    }
    return object;
}
static id object_at(NSKeyedUnarchiver *self, id reference, NSString *key, NSSet *allowed) {
    struct TqUnarchive *archive = self->_tq_archive;
    uint32_t index;
    if (archive->error || !TqArchiveReferenceIs(reference, &index))
        return nil;
    if (index >= archive->count)
        return FAIL(@"the reference for %@ is beyond the end of the archive", key);
    id entry = [archive->objects objectAtIndex:index];
    if (![entry isKindOfClass:[NSDictionary class]]) {
        if ([entry isKindOfClass:[NSArray class]] || TqArchiveReferenceIs(entry, &index))
            return FAIL(@"the object for %@ has no class", key);
        return [entry isKindOfClass:[NSString class]] && [entry isEqualToString:@"$null"] ? nil : entry;
    }
    Class class = class_at(self, [entry objectForKey:@"$class"], key);
    if (!class || !is_allowed(self, class, allowed, key))
        return nil;
    id made = archive->made[index];
    if (made && !archive->done[index] && strstr(object_getClassName(made), "Placeholder"))
        return nil; /* a container within itself, which is no object yet */
    if (made || archive->done[index])
        return [[made retain] autorelease];
    return [[read_object(self, index, entry, class, key, allowed) retain] autorelease];
}
static id decode_for(NSKeyedUnarchiver *self, NSString *key, NSSet *allowed) {
    id value = value_for(self, key);
    return value ? object_at(self, value, key, allowed) : nil;
}

/* ---- Making one */

static bool looks_right(NSDictionary *list, NSString **why) {
    if (![list isKindOfClass:[NSDictionary class]] || ![[list objectForKey:@"$archiver"] isKindOfClass:[NSString class]]) {
        *why = @"the data is no keyed archive";
        return false;
    }
    id version = [list objectForKey:@"$version"];
    if (kind_of(version) != Whole || [version longLongValue] != 100000) {
        *why = [NSString stringWithFormat:@"the archive is of the version %@, which is unknown", version];
        return false;
    }
    if (![[list objectForKey:@"$objects"] isKindOfClass:[NSArray class]]) {
        *why = @"the archive has no objects";
        return false;
    }
    return true;
}
static id open_archive(NSKeyedUnarchiver *self, NSData *data, NSError **error) {
    NSString *why = nil;
    NSDictionary *list = nil;
    if (!data)
        why = @"the data is nil";
    else if (![data length])
        why = @"the data is empty: was -finishEncoding sent to the archiver?";
    else {
        list = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
        looks_right(list, &why);
    }
    if (why) {
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderReadCorruptError userInfo:@{NSDebugDescriptionErrorKey : why}];
        [self release];
        return nil;
    }
    struct TqUnarchive *archive = self->_tq_archive = calloc(1, sizeof *archive);
    NSArray *objects = [list objectForKey:@"$objects"];
    if (archive) {
        archive->count = [objects count];
        archive->made = calloc(archive->count + 1, sizeof *archive->made);
        archive->done = calloc(archive->count + 1, 1);
        archive->classes = calloc(archive->count + 1, sizeof *archive->classes);
    }
    if (!archive || !archive->made || !archive->done || !archive->classes)
        TqFail("no memory for an unarchiver");
    archive->objects = [objects retain];
    archive->names = [[NSMutableDictionary alloc] init];
    NSDictionary *top = [list objectForKey:@"$top"];
    archive->top.values = [top isKindOfClass:[NSDictionary class]] ? [top retain] : [[NSDictionary alloc] init];
    archive->frame = &archive->top;
    archive->deepest = [NSThread isMainThread] ? 4 << 20 : 384 << 10;
    return self;
}
- (instancetype)init {
    [self release];
    TqRaise(TqInvalidArgument, "an unarchiver is made with data");
}
- (instancetype)initForReadingFromData:(NSData *)data error:(NSError **)error {
    if ((self = open_archive([super init], data, error)))
        A->secure = true, A->policy = NSDecodingFailurePolicySetErrorAndReturn;
    return self;
}
- (instancetype)initForReadingWithData:(NSData *)data { return open_archive([super init], data, NULL); }
- (void)dealloc {
    if (A) {
        for (NSUInteger i = 0; i < A->count; i++)
            [A->made[i] release];
        free(A->made);
        free(A->done);
        free(A->classes);
        [A->objects release];
        [A->names release];
        [A->top.values release];
        [A->error release];
        free(A);
    }
    [super dealloc];
}

+ (id)unarchiveObjectWithData:(NSData *)data {
    NSKeyedUnarchiver *unarchiver = [[[self alloc] initForReadingWithData:data] autorelease];
    id object = [unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey];
    [unarchiver finishDecoding];
    return object;
}
+ (id)unarchiveTopLevelObjectWithData:(NSData *)data error:(NSError **)error {
    NSKeyedUnarchiver *unarchiver = [[[self alloc] initForReadingFromData:data error:error] autorelease];
    [unarchiver setRequiresSecureCoding:NO];
    id object = [unarchiver decodeTopLevelObjectForKey:NSKeyedArchiveRootObjectKey error:error];
    [unarchiver finishDecoding];
    return object;
}
+ (id)unarchiveObjectWithFile:(NSString *)path {
    NSData *data = [NSData dataWithContentsOfFile:path];
    return data ? [self unarchiveObjectWithData:data] : nil;
}

/* The object for the root's key, or an error, also if there is nothing. */
static id root_of(Class class, NSData *data, NSError **error, id (^decode)(NSKeyedUnarchiver *)) {
    NSKeyedUnarchiver *unarchiver = [[[class alloc] initForReadingFromData:data error:error] autorelease];
    if (!unarchiver)
        return nil;
    id object = decode(unarchiver);
    NSError *failure = [[[unarchiver error] retain] autorelease];
    if (!object && !failure)
        failure = [NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderValueNotFoundError
                                  userInfo:@{NSDebugDescriptionErrorKey : @"the archive has no object for the key root"}];
    [unarchiver finishDecoding];
    if (failure && error)
        *error = failure;
    return failure ? nil : object;
}
+ (id)unarchivedObjectOfClass:(Class)class fromData:(NSData *)data error:(NSError **)error {
    return [self unarchivedObjectOfClasses:class ? [NSSet setWithObject:class] : nil fromData:data error:error];
}
+ (id)unarchivedObjectOfClasses:(NSSet *)classes fromData:(NSData *)data error:(NSError **)error {
    return root_of(self, data, error, ^(NSKeyedUnarchiver *unarchiver) { return [unarchiver decodeObjectOfClasses:classes forKey:NSKeyedArchiveRootObjectKey]; });
}
+ (NSArray *)unarchivedArrayOfObjectsOfClass:(Class)class fromData:(NSData *)data error:(NSError **)error {
    return [self unarchivedArrayOfObjectsOfClasses:class ? [NSSet setWithObject:class] : nil fromData:data error:error];
}
+ (NSArray *)unarchivedArrayOfObjectsOfClasses:(NSSet *)classes fromData:(NSData *)data error:(NSError **)error {
    return root_of(self, data, error, ^(NSKeyedUnarchiver *unarchiver) {
        return [unarchiver decodeArrayOfObjectsOfClasses:classes forKey:NSKeyedArchiveRootObjectKey];
    });
}
+ (NSDictionary *)unarchivedDictionaryWithKeysOfClass:(Class)keys objectsOfClass:(Class)class fromData:(NSData *)data error:(NSError **)error {
    return [self unarchivedDictionaryWithKeysOfClasses:keys ? [NSSet setWithObject:keys] : nil objectsOfClasses:class ? [NSSet setWithObject:class] : nil
                                              fromData:data error:error];
}
+ (NSDictionary *)unarchivedDictionaryWithKeysOfClasses:(NSSet *)keys objectsOfClasses:(NSSet *)classes fromData:(NSData *)data error:(NSError **)error {
    return root_of(self, data, error, ^(NSKeyedUnarchiver *unarchiver) {
        return [unarchiver decodeDictionaryWithKeysOfClasses:keys objectsOfClasses:classes forKey:NSKeyedArchiveRootObjectKey];
    });
}

- (void)finishDecoding {
    if (A->finished)
        return;
    if ([A->delegate respondsToSelector:@selector(unarchiverWillFinish:)])
        [A->delegate unarchiverWillFinish:self];
    A->finished = true;
    if ([A->delegate respondsToSelector:@selector(unarchiverDidFinish:)])
        [A->delegate unarchiverDidFinish:self];
}

- (id<NSKeyedUnarchiverDelegate>)delegate { return A->delegate; }
- (void)setDelegate:(id<NSKeyedUnarchiverDelegate>)delegate { A->delegate = delegate; }
- (BOOL)requiresSecureCoding { return A->secure; }
- (void)setRequiresSecureCoding:(BOOL)secure { A->secure = secure; }
- (NSDecodingFailurePolicy)decodingFailurePolicy { return A->policy; }
- (void)setDecodingFailurePolicy:(NSDecodingFailurePolicy)policy { A->policy = policy; }
- (NSError *)error { return A->error; }
- (void)failWithError:(NSError *)error {
    [super failWithError:error]; /* raises, if that is the policy */
    if (!A->error)
        A->error = [error retain];
}
- (NSSet *)allowedClasses { return A->frame->allowed; }
- (BOOL)allowsKeyedCoding { return YES; }
- (unsigned)systemVersion { return 2000; }
- (NSInteger)versionForClassName:(NSString *)name { return [NSClassFromString(name) version]; }

+ (void)setClass:(Class)class forClassName:(NSString *)name {
    pthread_mutex_lock(&names_lock);
    if (!names)
        names = [[NSMutableDictionary alloc] init];
    if (class)
        [names setObject:(id)class forKey:name];
    else
        [names removeObjectForKey:name];
    pthread_mutex_unlock(&names_lock);
}
+ (Class)classForClassName:(NSString *)name {
    pthread_mutex_lock(&names_lock);
    Class class = [names objectForKey:name];
    pthread_mutex_unlock(&names_lock);
    return class;
}
- (void)setClass:(Class)class forClassName:(NSString *)name {
    if (class)
        [A->names setObject:(id)class forKey:name];
    else
        [A->names removeObjectForKey:name];
    memset(A->classes, 0, A->count * sizeof *A->classes);
}
- (Class)classForClassName:(NSString *)name { return [A->names objectForKey:name]; }

/* ---- With keys */

- (BOOL)containsValueForKey:(NSString *)key { return held_for(self, key) != nil; } /* also after an error */
- (id)decodeObjectForKey:(NSString *)key { return decode_for(self, key, A->frame->allowed); }
- (id)decodeObjectOfClasses:(NSSet *)classes forKey:(NSString *)key { return decode_for(self, key, classes ? classes : A->frame->allowed); }
- (BOOL)decodeBoolForKey:(NSString *)key {
    id value = value_for(self, key);
    if (value && kind_of(value) != Truth) {
        FAIL(@"the value for %@ is no truth value", key);
        return NO;
    }
    return [value boolValue];
}
- (int)decodeIntForKey:(NSString *)key { return (int)whole(self, value_for(self, key), key, INT32_MIN, INT32_MAX); }
- (int32_t)decodeInt32ForKey:(NSString *)key { return (int32_t)whole(self, value_for(self, key), key, INT32_MIN, INT32_MAX); }
- (int64_t)decodeInt64ForKey:(NSString *)key { return whole(self, value_for(self, key), key, INT64_MIN, INT64_MAX); }
- (float)decodeFloatForKey:(NSString *)key {
    double value = real(self, value_for(self, key), key);
    if (isfinite(value) && isinf((float)value))
        too_large(self, key, [NSNumber numberWithDouble:value]);
    return (float)value;
}
- (double)decodeDoubleForKey:(NSString *)key { return real(self, value_for(self, key), key); }
static const uint8_t *bytes_of(NSKeyedUnarchiver *self, id value, NSString *key, NSUInteger *length) {
    if (length)
        *length = 0;
    if (value && ![value isKindOfClass:[NSData class]])
        value = FAIL(@"the value for %@ is no data", key);
    if (![value length])
        return NULL;
    if (length)
        *length = [value length];
    return [value bytes];
}
- (const uint8_t *)decodeBytesForKey:(NSString *)key returnedLength:(NSUInteger *)length { return bytes_of(self, value_for(self, key), key, length); }
- (NSArray *)tq_decodeObjectsForKey:(NSString *)key {
    NSArray *references = value_for(self, key);
    if (!references)
        return A->error ? nil : [super tq_decodeObjectsForKey:key];
    if (![references isKindOfClass:[NSArray class]])
        return FAIL(@"the value for %@ is no array of references", key);
    NSMutableArray *objects = [NSMutableArray arrayWithCapacity:[references count]];
    for (id each in references) {
        uint32_t index;
        if (!TqArchiveReferenceIs(each, &index))
            return FAIL(@"the value for %@ holds what is no reference", key);
        id object = object_at(self, each, key, A->frame->allowed);
        if (!object)
            return nil;
        [objects addObject:object];
    }
    return objects;
}
- (NSString *)tq_decodeTextForKey:(NSString *)key {
    id value = value_for(self, key);
    if (!value)
        return A->error ? nil : [super tq_decodeTextForKey:key];
    if (TqArchiveReferenceIs(value, &(uint32_t){0}))
        value = object_at(self, value, key, A->frame->allowed);
    return !value || [value isKindOfClass:[NSString class]] ? value : FAIL(@"the value for %@ is no string", key);
}

/* ---- Without */

- (id)decodeObject { return object_at(self, next_value(self), @"$", A->frame->allowed); }
- (id)tq_decodeNextOfClasses:(NSSet *)classes { return object_at(self, next_value(self), @"$", classes); }
- (NSData *)decodeDataObject {
    id data = [self decodeObject];
    return !data || [data isKindOfClass:[NSData class]] ? data : FAIL(@"a value is no data");
}
- (id)decodePropertyList { return [self decodeObject]; }
- (void *)decodeBytesWithReturnedLength:(NSUInteger *)length { return (void *)bytes_of(self, next_value(self), @"$", length); }
- (void)decodeValueOfObjCType:(const char *)type at:(void *)address size:(NSUInteger)room {
    if (!type || !address)
        TqRaise(TqInvalidArgument, "a value cannot be decoded without a type or an address");
    NSUInteger size;
    NSGetSizeAndAlignment(type, &size, NULL);
    if (size > room)
        TqRaise(TqInvalidArgument, "a value of %lu bytes does not fit into %lu", (unsigned long)size, (unsigned long)room);
    memset(address, 0, size);
    id value = next_value(self);
    if (!value)
        return;
    if (*type != '[') {
        take_value(self, *type, value, address, A->frame->allowed);
        return;
    }
    char *item;
    NSUInteger count = strtoul(type + 1, &item, 10), each;
    NSGetSizeAndAlignment(item, &each, NULL);
    uint32_t index;
    NSDictionary *entry = TqArchiveReferenceIs(value, &index) && index < A->count ? [A->objects objectAtIndex:index] : nil;
    if (![entry isKindOfClass:[NSDictionary class]] || kind_of([entry objectForKey:@"NS.count"]) != Whole || kind_of([entry objectForKey:@"NS.type"]) != Whole ||
        [[entry objectForKey:@"NS.count"] unsignedIntegerValue] != count || [[entry objectForKey:@"NS.type"] intValue] != *item) {
        FAIL(@"a value is no array of %lu items of the type %c", (unsigned long)count, *item);
        return;
    }
    for (NSUInteger i = 0; i < count; i++)
        if (!take_value(self, *item, [entry objectForKey:[NSString stringWithFormat:@"$%lu", (unsigned long)i]], (char *)address + i * each, A->frame->allowed))
            return;
}

@end
