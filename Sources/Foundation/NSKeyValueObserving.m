/* SPDX-License-Identifier: BSD-2-Clause */
/* Key-value observing (docs/lld/key-value.md §3 to §6). */
#include "TqKeyValue.h"

#include <objc/message.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "TqInternal.h"

NSKeyValueChangeKey const NSKeyValueChangeKindKey = @"kind";
NSKeyValueChangeKey const NSKeyValueChangeNewKey = @"new";
NSKeyValueChangeKey const NSKeyValueChangeOldKey = @"old";
NSKeyValueChangeKey const NSKeyValueChangeIndexesKey = @"indexes";
NSKeyValueChangeKey const NSKeyValueChangeNotificationIsPriorKey = @"notificationIsPrior";

/* ---- What there is (§3) */

@interface TqObservance : NSObject {
@public
    id object;   /* not retained, and nil once it is gone */
    id observer; /* not retained */
    NSString *path, *key, *rest;
    NSUInteger options;
    void *context;
    bool removed;
    bool aside;               /* made for a path that the parent's key depends on */
    TqObservance *top;        /* what the program asked for: itself, or not retained */
    TqObservance *parent;     /* not retained */
    TqObservance *next;       /* for the rest of the path, on the value of the key */
    NSMutableSet *dependents; /* other keys of the object that change this one */
    NSMutableArray *sides;
}
@end
@implementation TqObservance
- (void)dealloc {
    [path release];
    [key release];
    [rest release];
    [next release];
    [dependents release];
    [sides release];
    [super dealloc];
}
@end

/* The class made for a class. Kept for ever. */
typedef struct Made {
    Class original, made;
    CFMutableSetRef keys; /* those whose methods are caught */
    struct Made *next;
} Made;

typedef struct Observed {
    void *object;
    NSMutableArray *observances; /* in the order that they were made */
    struct Observed *next;
} Observed;

enum { PLACES = 512 };
static Made *made_classes[PLACES];
static Observed *observed[PLACES];
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER; /* never held while a method of a program runs */
static bool any; /* whether anything was ever observed */

static size_t place_of(const void *pointer) { return ((uintptr_t)pointer >> 4) % PLACES; }

/* These three are called under the lock. */
static Made *made_from(Class class) {
    for (Made *each = made_classes[place_of((void *)class)]; each; each = each->next)
        if (each->original == class)
            return each;
    return NULL;
}
static Made *made_as(Class class) {
    /* A made class is directly below its original, except where another library's lies between. */
    Class above = class ? class_getSuperclass(class) : Nil;
    Made *made = above ? made_from(above) : NULL;
    return made && made->made == class ? made : NULL;
}
static Observed **observed_place(id object) {
    Observed **place = &observed[place_of((void *)object)];
    while (*place && (*place)->object != (void *)object)
        place = &(*place)->next;
    return place;
}

static bool ever(void) { return __atomic_load_n(&any, __ATOMIC_ACQUIRE); }

Class TqOriginalClass(id object) {
    Class class = object_getClass(object);
    if (!ever())
        return class;
    pthread_mutex_lock(&lock);
    Made *made = made_as(class);
    pthread_mutex_unlock(&lock);
    return made ? made->original : class;
}

bool TqAnnounces(id object, NSString *key) {
    if (!ever())
        return false;
    pthread_mutex_lock(&lock);
    bool is_observed = *observed_place(object) != NULL;
    pthread_mutex_unlock(&lock);
    return is_observed && [(id)TqOriginalClass(object) automaticallyNotifiesObserversForKey:key];
}

/* ---- The made class (§4) */

/* What a caught method changes. */
typedef enum {
    Setter, InsertOne, Insert, RemoveOne, Remove, ReplaceOne, Replace, AddToSet, AddSet, RemoveFromSet, RemoveSet, IntersectSet, KeyedSet, KeyedRemove
} Change;

typedef struct {
    const Made *made;
    Change change;
    SEL selector;
    NSString *key; /* NULL for the last two, which are given it */
} Caught;

/* What is said before and after. */
static void announce(id object, const Caught *caught, void **arguments, bool before) {
    NSString *key = caught->key;
    NSKeyValueChange change = NSKeyValueChangeInsertion;
    NSKeyValueSetMutationKind mutation = NSKeyValueUnionSetMutation;
    NSIndexSet *indexes = nil;
    NSSet *objects = nil;
#define ARGUMENT(type, index) (*(type *)arguments[index])
    switch (caught->change) {
    case Setter: break;
    case InsertOne: indexes = [NSIndexSet indexSetWithIndex:ARGUMENT(NSUInteger, 3)]; break;
    case Insert: indexes = ARGUMENT(NSIndexSet *, 3); break;
    case RemoveOne: change = NSKeyValueChangeRemoval, indexes = [NSIndexSet indexSetWithIndex:ARGUMENT(NSUInteger, 2)]; break;
    case Remove: change = NSKeyValueChangeRemoval, indexes = ARGUMENT(NSIndexSet *, 2); break;
    case ReplaceOne: change = NSKeyValueChangeReplacement, indexes = [NSIndexSet indexSetWithIndex:ARGUMENT(NSUInteger, 2)]; break;
    case Replace: change = NSKeyValueChangeReplacement, indexes = ARGUMENT(NSIndexSet *, 2); break;
    case AddToSet: objects = [NSSet setWithObject:ARGUMENT(id, 2)]; break;
    case AddSet: objects = ARGUMENT(NSSet *, 2); break;
    case RemoveFromSet: mutation = NSKeyValueMinusSetMutation, objects = [NSSet setWithObject:ARGUMENT(id, 2)]; break;
    case RemoveSet: mutation = NSKeyValueMinusSetMutation, objects = ARGUMENT(NSSet *, 2); break;
    case IntersectSet: mutation = NSKeyValueIntersectSetMutation, objects = ARGUMENT(NSSet *, 2); break;
    case KeyedSet: key = ARGUMENT(NSString *, 3); break;
    case KeyedRemove: key = ARGUMENT(NSString *, 2); break;
    }
    if (indexes && before)
        [object willChange:change valuesAtIndexes:indexes forKey:key];
    else if (indexes)
        [object didChange:change valuesAtIndexes:indexes forKey:key];
    else if (objects && before)
        [object willChangeValueForKey:key withSetMutation:mutation usingObjects:objects];
    else if (objects)
        [object didChangeValueForKey:key withSetMutation:mutation usingObjects:objects];
    else if (before)
        [object willChangeValueForKey:key];
    else
        [object didChangeValueForKey:key];
}

/* Whether the arguments are what the method's name says. */
static bool is_sound(const Caught *caught, void **arguments) {
    switch (caught->change) {
    case Setter: case InsertOne: case RemoveOne: case ReplaceOne: return true;
    case Insert: return [ARGUMENT(id, 3) isKindOfClass:[NSIndexSet class]];
    case Remove: case Replace: return [ARGUMENT(id, 2) isKindOfClass:[NSIndexSet class]];
    case AddToSet: case RemoveFromSet: return ARGUMENT(id, 2) != nil;
    case AddSet: case RemoveSet: case IntersectSet: return [ARGUMENT(id, 2) isKindOfClass:[NSSet class]];
    case KeyedSet: return [ARGUMENT(id, 3) isKindOfClass:[NSString class]];
    case KeyedRemove: return [ARGUMENT(id, 2) isKindOfClass:[NSString class]];
    }
    return false;
}
#undef ARGUMENT

static void *newest(void);
static void drop_down_to(void *entry);

static void catch_change(const TqCallShape *shape, const void *context, void *result, void **arguments) {
    const Caught *caught = context;
    id object = *(id *)arguments[0];
    void (*original)(void) = (void (*)(void))(void *)class_getMethodImplementation(caught->made->original, caught->selector);
    if (!is_sound(caught, arguments)) {
        TqCallMake(shape, original, result, arguments);
        return;
    }
    [object retain]; /* the method may let go of the last reference */
    void *before = newest();
    announce(object, caught, arguments, true);
    @try {
        TqCallMake(shape, original, result, arguments);
    } @catch (id raised) {
        drop_down_to(before);
        [object autorelease];
        @throw raised;
    }
    announce(object, caught, arguments, false);
    [object autorelease];
}

static void add_method(Made *made, Change change, SEL selector, NSString *key) {
    Method method = class_getInstanceMethod(made->original, selector);
    const char *types = method_getTypeEncoding(method), *fault;
    const TqCallShape *shape = types ? TqCallShapeFor(types, &fault) : NULL;
    /* What each argument has to be: an object, an index, or anything. */
    static const char *const wanted[] = {"*", "@i", "@@", "i", "@", "i@", "@@", "@", "@", "@", "@", "@", "@@", "@"};
    const char *kinds = wanted[change];
    if (!shape || shape->count != strlen(kinds) + 2)
        return;
    for (unsigned i = 0; kinds[i]; i++) {
        char kind = shape->parts[i + 3].kind;
        if ((kinds[i] == '@' && kind != '@') || (kinds[i] == 'i' && (!strchr("qQlL", kind) || shape->parts[i + 3].size != sizeof(NSUInteger))))
            return;
    }
    Caught *caught = malloc(sizeof *caught);
    if (!caught)
        TqFail("no memory for an observed class");
    *caught = (Caught){made, change, selector, [key copy]};
    void (*function)(void) = TqCallCatch(shape, catch_change, caught);
    if (function)
        class_addMethod(made->made, selector, (IMP)(void *)function, types);
    else {
        [caught->key release];
        free(caught);
    }
}

static void purge(id object);

/* Associated objects lie in a hidden class between an object and its class. libobjc2 after 2.3 moves that when the class
   is changed; before, object_setClass loses it, and they are gone. */
#ifdef __APPLE__
static bool loses_hidden_class(id object) {
    (void)object;
    return false;
}
#else
static bool moves_hidden_classes;
static void try_hidden_class(void) {
    static char mark;
    id object = [[TqObservance alloc] init];
    objc_setAssociatedObject(object, &mark, @"mark", OBJC_ASSOCIATION_ASSIGN);
    object_setClass(object, [NSObject class]);
    moves_hidden_classes = objc_getAssociatedObject(object, &mark) != nil;
    object_setClass(object, [TqObservance class]);
    [object release];
}
static bool loses_hidden_class(id object) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, try_hidden_class);
    return !moves_hidden_classes && *(Class *)(void *)object != object_getClass(object);
}
#endif

/* Under the lock: gives the object the made class, or its methods. */
static void enter_class(id object, const Made *made) {
    if (object_getClass(object) != made->original)
        return;
    if (!loses_hidden_class(object)) {
        object_setClass(object, made->made);
        return;
    }
#ifndef __APPLE__
    unsigned count = 0;
    Method *methods = class_copyMethodList(made->made, &count);
    for (unsigned i = 0; i < count; i++)
        if (!sel_isEqual(method_getName(methods[i]), @selector(class)))
            object_replaceMethod_np(object, method_getName(methods[i]), method_getImplementation(methods[i]), method_getTypeEncoding(methods[i]));
    free(methods);
#endif
}
/* Under the lock. A class that cannot be left without losing something is kept: its methods find no observer. */
static void leave_class(id object) {
    const Made *made = made_as(object_getClass(object));
    if (made && !loses_hidden_class(object))
        object_setClass(object, made->original);
}

static Class class_of_original(id self, SEL _cmd) {
    pthread_mutex_lock(&lock);
    Class class = object_getClass(self);
    Made *made = made_as(class), *above = made;
    while (class && !above)
        above = made_as(class = class_getSuperclass(class));
    pthread_mutex_unlock(&lock);
    return made ? made->original : ((Class (*)(id, SEL))(void *)class_getMethodImplementation(above->original, _cmd))(self, _cmd);
}
static void ended(id self, SEL _cmd) {
    pthread_mutex_lock(&lock);
    Made *made = NULL;
    for (Class class = object_getClass(self); class && !made; class = class_getSuperclass(class))
        made = made_as(class);
    if (!made)
        made = made_from(object_getClass(self)); /* it has the methods in a class of its own */
    pthread_mutex_unlock(&lock);
    purge(self);
    ((void (*)(id, SEL))(void *)class_getMethodImplementation(made->original, _cmd))(self, _cmd);
}

/* Under the lock. */
static Made *make_class(Class original) {
    Made *made = made_from(original);
    if (made)
        return made;
    const char *name = class_getName(original);
    size_t size = strlen(name) + 40;
    char wanted[size];
    snprintf(wanted, size, "NSKVONotifying_%s", name);
    Class class = objc_allocateClassPair(original, wanted, 0);
    for (unsigned number = 2; !class && number < 1000; number++) {
        snprintf(wanted, size, "NSKVONotifying_%s_%u", name, number);
        class = objc_allocateClassPair(original, wanted, 0);
    }
    if (!class)
        return NULL;
    class_addMethod(class, @selector(class), (IMP)(void *)class_of_original, "#16@0:8");
    class_addMethod(class, sel_registerName("dealloc"), (IMP)(void *)ended, "v16@0:8");
    objc_registerClassPair(class);
    made = malloc(sizeof *made);
    if (!made)
        TqFail("no memory for an observed class");
    Made **place = &made_classes[place_of((void *)original)];
    *made = (Made){original, class, CFSetCreateMutable(NULL, 0, &kCFTypeSetCallBacks), *place};
    *place = made;
    return made;
}

/* Whether the object lies in memory of its own, and can end. */
static bool can_change_class(id object) {
    uintptr_t address = (uintptr_t)object;
    return address % 8 == 0 && !class_isMetaClass(object_getClass(object)) && [object retainCount] != NSUIntegerMax;
}

/* Has the methods that change the key caught in the class made for this one, if the class allows it. */
static void catch_key(Class original, NSString *key) {
    if (![(id)original automaticallyNotifiesObserversForKey:key])
        return;
    static const struct { const char *format; Change change; } methods[] = {
        {"insertObject:in%KAtIndex:", InsertOne}, {"insert%K:atIndexes:", Insert}, {"removeObjectFrom%KAtIndex:", RemoveOne},
        {"remove%KAtIndexes:", Remove}, {"replaceObjectIn%KAtIndex:withObject:", ReplaceOne}, {"replace%KAtIndexes:with%K:", Replace},
        {"add%KObject:", AddToSet}, {"add%K:", AddSet}, {"remove%KObject:", RemoveFromSet}, {"remove%K:", RemoveSet}, {"intersect%K:", IntersectSet}};
    enum { COUNT = sizeof methods / sizeof *methods };
    const TqAccess *access = TqWriting(original, key);
    SEL setter = access && access->kind == TqAccessMethod ? access->selector : NULL, selectors[COUNT];
    for (size_t i = 0; i < COUNT; i++)
        selectors[i] = TqKeySelector(original, methods[i].format, key);
    bool keyed = [(id)original isSubclassOfClass:[NSMutableDictionary class]];

    NSString *held = [[key copy] autorelease];
    pthread_mutex_lock(&lock);
    Made *made = make_class(original);
    if (made && !CFSetContainsValue(made->keys, (CFStringRef)held)) {
        if (keyed && !CFSetGetCount(made->keys)) {
            add_method(made, KeyedSet, @selector(setObject:forKey:), nil);
            add_method(made, KeyedRemove, @selector(removeObjectForKey:), nil);
        }
        CFSetAddValue(made->keys, (CFStringRef)held);
        if (setter)
            add_method(made, Setter, setter, held);
        for (size_t i = 0; i < COUNT; i++)
            if (selectors[i])
                add_method(made, methods[i].change, selectors[i], held);
    }
    pthread_mutex_unlock(&lock);
    /* Its +initialize runs now and not at the first message to an object. That may be the retain in objc_getProperty,
       which holds a lock that libobjc2 needs for it. */
    if (made)
        [(id)made->made self];
}

/* ---- Beginning and ending */

static void attach(TqObservance *node);

static void refuse_collection(id object, SEL selector, NSString *path) {
    [NSException raise:NSInvalidArgumentException format:@"[<%@ %p> %s] is not supported. Key path: %@", [object class], (void *)object, sel_getName(selector), path];
}

/* A new one below another. */
static TqObservance *node_for(TqObservance *parent, id object, NSString *path) {
    TqObservance *node = [[TqObservance alloc] init];
    NSRange dot = [path rangeOfString:@"." options:NSLiteralSearch];
    node->object = object;
    node->path = [path copy];
    node->key = [(dot.length ? [path substringToIndex:dot.location] : path) copy];
    node->rest = dot.length ? [[path substringFromIndex:dot.location + 1] copy] : nil;
    node->parent = parent;
    node->top = parent ? parent->top : node;
    return node;
}

/* Observes the rest of the path on the value that the key has now. */
static void nest(TqObservance *node) {
    if (!node->rest || !node->object || [node->rest hasPrefix:@"@"])
        return;
    id value = [node->object valueForKey:node->key];
    if (!value)
        return;
    if ([value isKindOfClass:[NSArray class]] || [value isKindOfClass:[NSSet class]] || [value isKindOfClass:[NSOrderedSet class]])
        refuse_collection(value, @selector(addObserver:forKeyPath:options:context:), node->rest);
    node->next = node_for(node, value, node->rest);
    attach(node->next);
}

/* Whether this one, or one that it was made for, is for the same key: paths that depend on each other in a circle. */
static bool is_circle(TqObservance *node, NSString *key) {
    for (; node; node = node->parent)
        if ([node->key isEqualToString:key])
            return true;
    return false;
}

static void attach(TqObservance *node) {
    id object = node->object;
    Class original = TqOriginalClass(object);
    NSMutableArray *asking = [NSMutableArray arrayWithObject:node->key], *paths = [NSMutableArray array];
    node->dependents = [[NSMutableSet alloc] init];
    node->sides = [[NSMutableArray alloc] init];
    for (NSUInteger i = 0; i < [asking count]; i++)
        for (NSString *path in [(id)original keyPathsForValuesAffectingValueForKey:[asking objectAtIndex:i]]) {
            if ([path rangeOfString:@"." options:NSLiteralSearch].length)
                [paths addObject:path];
            else if (![asking containsObject:path]) {
                [asking addObject:path];
                [node->dependents addObject:path];
            }
        }
    bool changes_class = can_change_class(object);
    if (changes_class)
        for (NSString *key in asking)
            catch_key(original, key);

    pthread_mutex_lock(&lock);
    __atomic_store_n(&any, true, __ATOMIC_RELEASE);
    Observed **place = observed_place(object);
    if (!*place) {
        *place = calloc(1, sizeof **place);
        if (!*place)
            TqFail("no memory for an observed object");
        (*place)->object = (void *)object;
        (*place)->observances = [[NSMutableArray alloc] init];
    }
    [(*place)->observances addObject:node];
    Made *made = changes_class ? made_from(original) : NULL;
    if (made)
        enter_class(object, made);
    pthread_mutex_unlock(&lock);

    for (NSString *path in paths) {
        TqObservance *side = node_for(node, object, path);
        side->aside = true;
        if (!is_circle(node, side->key)) {
            [node->sides addObject:side];
            attach(side);
        }
        [side release];
    }
    nest(node);
}

/* Ends this one and all below it. */
static void detach(TqObservance *node) {
    TqObservance *next = node->next;
    NSMutableArray *sides = node->sides;
    node->next = nil, node->sides = nil;
    if (next)
        detach(next);
    for (TqObservance *side in sides)
        detach(side);

    Observed *gone = NULL;
    [node retain];
    pthread_mutex_lock(&lock);
    node->removed = true;
    id object = node->object;
    Observed **place = object ? observed_place(object) : NULL;
    if (place && *place) {
        [(*place)->observances removeObjectIdenticalTo:node];
        if (![(*place)->observances count]) {
            gone = *place;
            *place = gone->next;
            leave_class(object);
        }
    }
    pthread_mutex_unlock(&lock);
    if (gone)
        [gone->observances release];
    free(gone);
    [node release];
    [next release];
    [sides release];
}

/* The object ends, or a program lets go of all its observers. */
static void purge(id object) {
    pthread_mutex_lock(&lock);
    Observed **place = observed_place(object), *gone = *place;
    if (gone) {
        *place = gone->next;
        for (TqObservance *node in gone->observances) {
            node->object = nil;
            if (node->top == node)
                node->removed = true;
        }
    }
    pthread_mutex_unlock(&lock);
    if (!gone)
        return;
    for (TqObservance *node in gone->observances)
        detach(node);
    [gone->observances release];
    free(gone);
}

/* ---- A change (§5) */

typedef struct {
    TqObservance *node, *top; /* retained */
    bool tells;               /* the first of its top in this change */
    bool elements;            /* told as it is, and not as a new value */
    id old;
} Told;

typedef struct Pending {
    struct Pending *before;
    id object; /* only to compare */
    NSString *key;
    NSKeyValueChange kind;
    NSIndexSet *indexes;
    NSSet *came, *went; /* of a set */
    NSUInteger count;
    Told told[];
} Pending;

static pthread_key_t pending_key;
static pthread_once_t pending_once = PTHREAD_ONCE_INIT;

static void free_pending(Pending *entry) {
    for (NSUInteger i = 0; i < entry->count; i++) {
        [entry->told[i].old release];
        [entry->told[i].node release];
        [entry->told[i].top release];
    }
    [entry->key release];
    [entry->indexes release];
    [entry->came release];
    [entry->went release];
    free(entry);
}
static void free_all(void *entry) {
    for (Pending *each = entry, *before; each; each = before) {
        before = each->before;
        free_pending(each);
    }
}
static void make_key(void) { pthread_key_create(&pending_key, free_all); }

static void *newest(void) {
    pthread_once(&pending_once, make_key);
    return pthread_getspecific(pending_key);
}
static void drop_down_to(void *entry) {
    Pending *each = newest();
    /* The entry may itself be told and gone, if the program's announcements do not match. */
    bool there = !entry;
    for (Pending *at = each; at && !there; at = at->before)
        there = at == entry;
    while (there && each && each != entry) {
        Pending *before = each->before;
        pthread_setspecific(pending_key, before);
        free_pending(each);
        each = before;
    }
}

static id or_null(id value) { return value ? value : [NSNull null]; }

static void tell(const Told *told, const Pending *entry, bool prior) {
    TqObservance *top = told->top;
    if (top->removed || !told->tells)
        return;
    NSKeyValueChange kind = told->elements ? entry->kind : NSKeyValueChangeSetting;
    NSMutableDictionary *change = [[NSMutableDictionary alloc] init];
    [change setObject:[NSNumber numberWithUnsignedInteger:kind] forKey:NSKeyValueChangeKindKey];
    if (told->elements && entry->indexes)
        [change setObject:entry->indexes forKey:NSKeyValueChangeIndexesKey];
    if (prior)
        [change setObject:[NSNumber numberWithBool:YES] forKey:NSKeyValueChangeNotificationIsPriorKey];
    if ((top->options & NSKeyValueObservingOptionOld) && !(told->elements && kind == NSKeyValueChangeInsertion))
        [change setObject:or_null(told->old) forKey:NSKeyValueChangeOldKey];
    if ((top->options & NSKeyValueObservingOptionNew) && !prior && !(told->elements && kind == NSKeyValueChangeRemoval)) {
        id value;
        if (!told->elements)
            value = [top->object valueForKeyPath:top->path];
        else if (entry->indexes)
            value = [[told->node->object valueForKey:told->node->key] objectsAtIndexes:entry->indexes];
        else
            value = entry->came;
        [change setObject:or_null(value) forKey:NSKeyValueChangeNewKey];
    }
    id object = top->object;
    if (object)
        [top->observer observeValueForKeyPath:top->path ofObject:object change:change context:top->context];
    [change release];
}

static void will_change(id object, NSString *key, NSKeyValueChange kind, NSIndexSet *indexes, NSKeyValueSetMutationKind mutation, NSSet *objects) {
    if (!ever() || !key)
        return;
    pthread_mutex_lock(&lock);
    Observed *there = *observed_place(object);
    NSArray *all = there ? [[NSArray alloc] initWithArray:there->observances] : nil;
    pthread_mutex_unlock(&lock);
    if (!all)
        return;
    Pending *entry = calloc(1, sizeof *entry + [all count] * sizeof(Told));
    if (!entry)
        TqFail("no memory for a change");
    entry->object = object;
    entry->key = [key copy];
    entry->kind = kind;
    entry->indexes = [indexes copy];
    if (objects) {
        NSSet *now = [object valueForKey:key];
        if ([now isKindOfClass:[NSSet class]] || !now) {
            NSMutableSet *came = [[NSMutableSet alloc] init], *went = [[NSMutableSet alloc] init];
            if (mutation == NSKeyValueUnionSetMutation || mutation == NSKeyValueSetSetMutation)
                for (id each in objects)
                    if (![now containsObject:each])
                        [came addObject:each];
            if (mutation != NSKeyValueUnionSetMutation)
                for (id each in now)
                    if ([objects containsObject:each] == (mutation == NSKeyValueMinusSetMutation))
                        [went addObject:each];
            entry->came = came, entry->went = went;
        } else
            entry->kind = NSKeyValueChangeSetting;
    }
    for (TqObservance *node in all) {
        bool own = [node->key isEqualToString:key];
        if (!own && ![node->dependents containsObject:key])
            continue;
        Told *told = &entry->told[entry->count];
        *told = (Told){.node = [node retain], .top = [node->top retain], .tells = true};
        for (NSUInteger i = 0; i < entry->count; i++)
            if (entry->told[i].top == node->top)
                told->tells = false;
        bool aside = false;
        for (TqObservance *each = node; each; each = each->parent)
            aside |= each->aside;
        told->elements = own && !node->rest && !aside && entry->kind != NSKeyValueChangeSetting;
        entry->count++;
    }
    [all release];
    pthread_once(&pending_once, make_key);
    for (NSUInteger i = 0; i < entry->count; i++) {
        Told *told = &entry->told[i];
        TqObservance *top = told->top;
        if (told->tells && !top->removed && (top->options & NSKeyValueObservingOptionOld)) {
            if (!told->elements)
                told->old = [top->object valueForKeyPath:top->path];
            else if (entry->went)
                told->old = entry->went;
            else if (kind != NSKeyValueChangeInsertion)
                told->old = [[object valueForKey:key] objectsAtIndexes:indexes];
            [told->old retain];
        }
        TqObservance *next = told->node->next;
        if (next) {
            told->node->next = nil;
            detach(next);
            [next release];
        }
        if (top->options & NSKeyValueObservingOptionPrior)
            tell(told, entry, true);
    }
    entry->before = pthread_getspecific(pending_key);
    pthread_setspecific(pending_key, entry);
}

static void did_change(id object, NSString *key) {
    if (!ever() || !key)
        return;
    Pending *newer = NULL, *entry = newest();
    while (entry && !(entry->object == object && [entry->key isEqualToString:key]))
        newer = entry, entry = entry->before;
    if (!entry)
        return;
    if (newer)
        newer->before = entry->before;
    else
        pthread_setspecific(pending_key, entry->before);
    for (NSUInteger i = entry->count; i-- > 0;) {
        TqObservance *node = entry->told[i].node, *next = node->next;
        if (!node->removed && node->rest) {
            node->next = nil;
            if (next)
                detach(next);
            [next release];
            nest(node);
        }
        tell(&entry->told[i], entry, false);
    }
    free_pending(entry);
}

/* ---- */

static void add(id object, id observer, NSString *path, NSUInteger options, void *context) {
    if (![path length])
        [NSException raise:NSInvalidArgumentException format:@"[<%@ %p> addObserver:<%@ %p> forKeyPath:options:context:]: the key path is empty",
                                                             [object class], (void *)object, [observer class], (void *)observer];
    TqObservance *node = [node_for(nil, object, path) autorelease];
    node->observer = observer;
    node->options = options;
    node->context = context;
    NSMutableDictionary *first = nil;
    if (options & NSKeyValueObservingOptionInitial) {
        first = [NSMutableDictionary dictionaryWithObject:[NSNumber numberWithUnsignedInteger:NSKeyValueChangeSetting] forKey:NSKeyValueChangeKindKey];
        if (options & NSKeyValueObservingOptionNew) {
            NSException *undefined = nil;
            @try {
                [first setObject:or_null([object valueForKeyPath:path]) forKey:NSKeyValueChangeNewKey];
            } @catch (NSException *raised) {
                if (![[raised name] isEqualToString:NSUndefinedKeyException])
                    @throw raised;
                undefined = raised;
            }
            if (undefined)
                [[NSException exceptionWithName:NSUndefinedKeyException
                                         reason:[NSString stringWithFormat:@"[<%@ %p> addObserver:<%@ %p> forKeyPath:@\"%@\" options:%lx context:0x%lx] was sent to an "
                                                                           @"object that is not KVC-compliant for the \"%@\" property.",
                                                                           [object class], (void *)object, [observer class], (void *)observer, path,
                                                                           (unsigned long)options, (unsigned long)(uintptr_t)context, node->key]
                                       userInfo:[undefined userInfo]] raise];
        }
    }
    @try {
        attach(node);
    } @catch (id raised) {
        detach(node);
        @throw raised;
    }
    if (first)
        [observer observeValueForKeyPath:node->path ofObject:object change:first context:context];
}

static void take_off(id object, id observer, NSString *path, bool with_context, void *context) {
    TqObservance *found = nil;
    pthread_mutex_lock(&lock);
    Observed *there = *observed_place(object);
    NSArray *all = there ? [[NSArray alloc] initWithArray:there->observances] : nil;
    pthread_mutex_unlock(&lock);
    for (TqObservance *node in [all reverseObjectEnumerator])
        if (node->top == node && !node->removed && node->observer == observer && (!with_context || node->context == context) && [node->path isEqualToString:path]) {
            found = node;
            break;
        }
    if (found)
        detach(found);
    [all release];
    if (!found)
        [NSException raise:NSRangeException format:@"Cannot remove an observer <%@ %p> for the key path \"%@\" from <%@ %p> because it is not registered as an observer.",
                                                   [observer class], (void *)observer, path, [object class], (void *)object];
}

static NSMutableDictionary *triggers; /* the name of a class: a key: the keys that it depends on. Under the lock */

@implementation NSObject (NSKeyValueObserving)

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    [NSException raise:NSInternalInconsistencyException
                format:@"<%@: %p>: An -observeValueForKeyPath:ofObject:change:context: message was received but not handled.\nKey path: %@\nObserved object: %@\n"
                       @"Change: %@\nContext: 0x%lx",
                       [self class], (void *)self, path, object, change, (unsigned long)(uintptr_t)context];
}

- (void)addObserver:(NSObject *)observer forKeyPath:(NSString *)path options:(NSKeyValueObservingOptions)options context:(void *)context {
    add(self, observer, path, options, context);
}
- (void)removeObserver:(NSObject *)observer forKeyPath:(NSString *)path context:(void *)context { take_off(self, observer, path, true, context); }
- (void)removeObserver:(NSObject *)observer forKeyPath:(NSString *)path { take_off(self, observer, path, false, NULL); }

- (void)willChangeValueForKey:(NSString *)key { will_change(self, key, NSKeyValueChangeSetting, nil, 0, nil); }
- (void)didChangeValueForKey:(NSString *)key { did_change(self, key); }
- (void)willChange:(NSKeyValueChange)kind valuesAtIndexes:(NSIndexSet *)indexes forKey:(NSString *)key { will_change(self, key, kind, indexes, 0, nil); }
- (void)didChange:(NSKeyValueChange)kind valuesAtIndexes:(NSIndexSet *)indexes forKey:(NSString *)key {
    (void)kind, (void)indexes;
    did_change(self, key);
}
- (void)willChangeValueForKey:(NSString *)key withSetMutation:(NSKeyValueSetMutationKind)mutation usingObjects:(NSSet *)objects {
    static const NSKeyValueChange kinds[] = {NSKeyValueChangeSetting, NSKeyValueChangeInsertion, NSKeyValueChangeRemoval, NSKeyValueChangeRemoval, NSKeyValueChangeReplacement};
    will_change(self, key, kinds[mutation], nil, mutation, objects ? objects : [NSSet set]);
}
- (void)didChangeValueForKey:(NSString *)key withSetMutation:(NSKeyValueSetMutationKind)mutation usingObjects:(NSSet *)objects {
    (void)mutation, (void)objects;
    did_change(self, key);
}

+ (NSSet *)keyPathsForValuesAffectingValueForKey:(NSString *)key {
    SEL selector = TqKeySelector(object_getClass(self), "keyPathsForValuesAffecting%K", key);
    NSSet *paths = selector ? TQ_SEND(NSSet *)(self, selector) : nil;
    if (paths)
        return paths;
    NSMutableSet *found = [NSMutableSet set];
    pthread_mutex_lock(&lock);
    for (Class class = self; triggers && class; class = class_getSuperclass(class))
        [found addObjectsFromArray:[[[triggers objectForKey:NSStringFromClass(class)] objectForKey:key] allObjects]];
    pthread_mutex_unlock(&lock);
    return found;
}
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    SEL selector = TqKeySelector(object_getClass(self), "automaticallyNotifiesObserversOf%K", key);
    return selector ? TQ_SEND(BOOL)(self, selector) : YES;
}
+ (void)setKeys:(NSArray *)keys triggerChangeNotificationsForDependentKey:(NSString *)dependent {
    NSString *name = NSStringFromClass(self);
    pthread_mutex_lock(&lock);
    if (!triggers)
        triggers = [[NSMutableDictionary alloc] init];
    NSMutableDictionary *of_class = [triggers objectForKey:name];
    if (!of_class)
        [triggers setObject:of_class = [NSMutableDictionary dictionary] forKey:name];
    [of_class setObject:[NSSet setWithArray:keys] forKey:dependent];
    pthread_mutex_unlock(&lock);
}

/* Not a pointer to follow: whether there is any. */
- (void *)observationInfo {
    if (!ever())
        return NULL;
    pthread_mutex_lock(&lock);
    void *info = *observed_place(self);
    pthread_mutex_unlock(&lock);
    return info;
}
- (void)setObservationInfo:(void *)info {
    if (!info && [self observationInfo]) {
        purge(self);
        pthread_mutex_lock(&lock);
        leave_class(self);
        pthread_mutex_unlock(&lock);
    }
}

@end

#define REFUSES                                                                                     \
    -(void)addObserver : (NSObject *)observer forKeyPath : (NSString *)path options : (NSKeyValueObservingOptions)options context : (void *)context { \
        (void)observer, (void)options, (void)context;                                               \
        refuse_collection(self, _cmd, path);                                                        \
    }                                                                                               \
    -(void)removeObserver : (NSObject *)observer forKeyPath : (NSString *)path context : (void *)context { \
        (void)observer, (void)context;                                                              \
        refuse_collection(self, _cmd, path);                                                        \
    }                                                                                               \
    -(void)removeObserver : (NSObject *)observer forKeyPath : (NSString *)path {                    \
        (void)observer;                                                                             \
        refuse_collection(self, _cmd, path);                                                        \
    }

@implementation NSArray (NSKeyValueObserverRegistration)
REFUSES
- (void)addObserver:(NSObject *)observer toObjectsAtIndexes:(NSIndexSet *)indexes forKeyPath:(NSString *)path options:(NSKeyValueObservingOptions)options context:(void *)context {
    for (id each in [self objectsAtIndexes:indexes])
        [each addObserver:observer forKeyPath:path options:options context:context];
}
- (void)removeObserver:(NSObject *)observer fromObjectsAtIndexes:(NSIndexSet *)indexes forKeyPath:(NSString *)path context:(void *)context {
    for (id each in [self objectsAtIndexes:indexes])
        [each removeObserver:observer forKeyPath:path context:context];
}
- (void)removeObserver:(NSObject *)observer fromObjectsAtIndexes:(NSIndexSet *)indexes forKeyPath:(NSString *)path {
    for (id each in [self objectsAtIndexes:indexes])
        [each removeObserver:observer forKeyPath:path];
}
@end
@implementation NSSet (NSKeyValueObserverRegistration)
REFUSES
@end
@implementation NSOrderedSet (NSKeyValueObserverRegistration)
REFUSES
@end
