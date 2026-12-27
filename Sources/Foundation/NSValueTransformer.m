/* SPDX-License-Identifier: BSD-2-Clause */
/* Transformers of values, by name (docs/designs/dynamic.md §5). */
#import <Foundation/Foundation.h>
#include <pthread.h>

#include "TqByName.h"
#include "TqRuntime.h"

NSValueTransformerName const NSNegateBooleanTransformerName = @"NSNegateBoolean";
NSValueTransformerName const NSIsNilTransformerName = @"NSIsNil";
NSValueTransformerName const NSIsNotNilTransformerName = @"NSIsNotNil";
NSValueTransformerName const NSUnarchiveFromDataTransformerName = @"NSUnarchiveFromData";
NSValueTransformerName const NSKeyedUnarchiveFromDataTransformerName = @"NSKeyedUnarchiveFromData";
NSValueTransformerName const NSSecureUnarchiveFromDataTransformerName = @"NSSecureUnarchiveFromData";

/* Those of the system. */
@interface TqTransformer : NSValueTransformer {
@public
    NSString *name;
}
@end
@implementation TqTransformer
- (NSString *)description { return [NSString stringWithFormat:@"<shared %@ transformer>", name]; }
@end

@interface TqBooleanTransformer : TqTransformer
@end
@implementation TqBooleanTransformer
+ (Class)transformedValueClass { return [NSNumber class]; }
- (id)transformedValue:(id)value {
    bool answer = name == NSNegateBooleanTransformerName ? ![value boolValue] : (value == nil) == (name == NSIsNilTransformerName);
    return [NSNumber numberWithBool:answer];
}
@end

@interface TqArchiveTransformer : TqTransformer
@end
@implementation TqArchiveTransformer
+ (BOOL)allowsReverseTransformation { return YES; }
- (id)transformedValue:(id)value {
    if (![value isKindOfClass:[NSData class]] || name == NSUnarchiveFromDataTransformerName)
        return nil; /* the last reads archives without keys, and nothing else on a Mac either */
    if (name == NSKeyedUnarchiveFromDataTransformerName)
        return [NSKeyedUnarchiver unarchiveObjectWithData:value];
    NSSet *classes = [NSSet setWithObjects:[NSArray class], [NSDictionary class], [NSSet class], [NSString class], [NSNumber class], [NSDate class], [NSData class],
                                           [NSURL class], [NSUUID class], [NSNull class], nil];
    NSError *error = nil;
    id object = [NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:value error:&error];
    if (!object)
        @throw [NSException exceptionWithName:NSInvalidUnarchiveOperationException reason:[error localizedDescription] userInfo:nil];
    return object;
}
- (id)reverseTransformedValue:(id)value {
    if (name == NSUnarchiveFromDataTransformerName) {
        static bool said;
        TqMissing("the transformer that writes archives without keys", &said);
        return nil;
    }
    return [NSKeyedArchiver archivedDataWithRootObject:value requiringSecureCoding:name == NSSecureUnarchiveFromDataTransformerName error:NULL];
}
@end

static NSMutableDictionary *transformers; /* under the lock */
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static void begin(void) {
    transformers = [[NSMutableDictionary alloc] init];
    NSString *const names[] = {NSNegateBooleanTransformerName, NSIsNilTransformerName, NSIsNotNilTransformerName, NSUnarchiveFromDataTransformerName,
                               NSKeyedUnarchiveFromDataTransformerName, NSSecureUnarchiveFromDataTransformerName};
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        TqTransformer *made = i < 3 ? [[TqBooleanTransformer alloc] init] : [[TqArchiveTransformer alloc] init];
        made->name = names[i];
        [transformers setObject:made forKey:names[i]];
        [made release];
    }
}
static void enter(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, begin);
    pthread_mutex_lock(&lock);
}

@implementation NSValueTransformer

+ (void)setValueTransformer:(NSValueTransformer *)transformer forName:(NSString *)name {
    if (!name)
        [NSException raise:NSInvalidArgumentException format:@"*** +[NSValueTransformer setValueTransformer:forName:]: the name is nil"];
    enter();
    NSValueTransformer *old = [[transformers objectForKey:name] retain];
    [transformers setValue:transformer forKey:name];
    pthread_mutex_unlock(&lock);
    [old release];
}

+ (NSValueTransformer *)valueTransformerForName:(NSString *)name {
    if (!name)
        return nil;
    enter();
    NSValueTransformer *found = [[transformers objectForKey:name] retain];
    pthread_mutex_unlock(&lock);
    if (found)
        return [found autorelease];
    /* A class of that name serves too, and stays. */
    Class class = NSClassFromString(name);
    if (!class || class == [NSValueTransformer class] || ![(id)class respondsToSelector:@selector(isSubclassOfClass:)] || ![class isSubclassOfClass:[NSValueTransformer class]])
        return nil;
    found = [[[class alloc] init] autorelease];
    if (found)
        [NSValueTransformer setValueTransformer:found forName:name];
    return found;
}

+ (NSArray *)valueTransformerNames {
    enter();
    NSArray *names = [transformers allKeys];
    pthread_mutex_unlock(&lock);
    return names;
}

+ (Class)transformedValueClass { return Nil; }
+ (BOOL)allowsReverseTransformation { return YES; }
- (id)transformedValue:(id)value { return value; }
- (id)reverseTransformedValue:(id)value {
    if (![[self class] allowsReverseTransformation])
        [NSException raise:NSInvalidArgumentException format:@"*** -[%@ reverseTransformedValue:]: the transformation has no reverse", [self class]];
    return [self transformedValue:value];
}

@end
