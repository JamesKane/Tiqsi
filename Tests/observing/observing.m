/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/key-value.md §3 to §5. */
#include "../Fixtures/story.h"


#include <objc/runtime.h>

/* Tells each notice as a line. */
@interface Watcher : NSObject
@property (copy) NSString *label;
@property (assign) id leaves; /* what it stops observing at the next notice */
@end
@implementation Watcher
- (void)dealloc {
    [_label release];
    [super dealloc];
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    NSMutableString *all = [NSMutableString string];
    for (NSString *key in [[change allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        id value = [change objectForKey:key];
        if ([value isKindOfClass:[NSIndexSet class]])
            value = [NSString stringWithFormat:@"%lu+%lu", (unsigned long)[value firstIndex], (unsigned long)[value count]];
        else if ([value isKindOfClass:[NSSet class]])
            value = [[value allObjects] sortedArrayUsingSelector:@selector(compare:)];
        [all appendFormat:@" %@=%@", key, value];
    }
    say(@"%@%@ %ld%@", _label ? _label : @"", path, (long)(intptr_t)context, all);
    if (_leaves) {
        id left = _leaves;
        _leaves = nil;
        [left removeObserver:self forKeyPath:path];
    }
}
@end

@interface Leaf : NSObject
@property (retain) id value;
@end
@implementation Leaf
- (void)dealloc {
    [_value release];
    [super dealloc];
}
@end

typedef struct { int a; float b; } Pair;

@interface Subject : NSObject {
@public
    int field, own;
    NSMutableArray *list;
    NSMutableSet *crowd;
}
@property int number;
@property BOOL flag;
@property float real;
@property double silent;
@property NSRect frame;
@property Pair pair;
@property (copy) NSString *first, *last;
@property (retain) Leaf *leaf;
@property (readonly) NSString *full;
@property (readonly) id deep;
@property (copy) NSArray *whole;
@end
@implementation Subject
- (instancetype)init {
    if ((self = [super init])) {
        list = [[NSMutableArray alloc] initWithObjects:@1, @2, nil];
        crowd = [[NSMutableSet alloc] initWithObjects:@1, nil];
    }
    return self;
}
- (void)dealloc {
    [list release];
    [crowd release];
    [_first release];
    [_last release];
    [_leaf release];
    [_whole release];
    [super dealloc];
}
- (NSString *)full { return [NSString stringWithFormat:@"%@ %@", _first, _last]; }
+ (NSSet *)keyPathsForValuesAffectingFull { return [NSSet setWithObjects:@"first", @"last", nil]; }
- (id)deep { return self.leaf.value; }
+ (NSSet *)keyPathsForValuesAffectingDeep { return [NSSet setWithObject:@"leaf.value"]; }
+ (BOOL)automaticallyNotifiesObserversOfSilent { return NO; }
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key { return ![key isEqual:@"own"] && [super automaticallyNotifiesObserversForKey:key]; }
- (void)setOwn:(int)value {
    [self willChangeValueForKey:@"own"];
    own = value;
    [self didChangeValueForKey:@"own"];
}
- (NSUInteger)countOfItems { return [list count]; }
- (id)objectInItemsAtIndex:(NSUInteger)index { return [list objectAtIndex:index]; }
- (void)insertObject:(id)object inItemsAtIndex:(NSUInteger)index { [list insertObject:object atIndex:index]; }
- (void)removeObjectFromItemsAtIndex:(NSUInteger)index { [list removeObjectAtIndex:index]; }
- (void)replaceObjectInItemsAtIndex:(NSUInteger)index withObject:(id)object { [list replaceObjectAtIndex:index withObject:object]; }
- (NSSet *)crowd { return crowd; }
- (void)addCrowdObject:(id)object { [crowd addObject:object]; }
- (void)removeCrowdObject:(id)object { [crowd removeObject:object]; }
- (void)addCrowd:(NSSet *)objects { [crowd unionSet:objects]; }
- (void)setRaising:(int)value {
    (void)value;
    [NSException raise:@"Mine" format:@"on purpose"];
}
- (int)raising { return 1; }
@end

enum { New = NSKeyValueObservingOptionNew, Old = NSKeyValueObservingOptionOld, Initial = NSKeyValueObservingOptionInitial, Prior = NSKeyValueObservingOptionPrior };
static Subject *subject(void) { return [[[Subject alloc] init] autorelease]; }
static Watcher *watcher(NSString *label) {
    Watcher *made = [[[Watcher alloc] init] autorelease];
    made.label = label;
    return made;
}
/* Observes the key while the rest runs. */
#define WATCH(object, path, with, ...)                                                              \
    do {                                                                                            \
        [(object) addObserver:watch forKeyPath:(path) options:(with) context:NULL];                 \
        __VA_ARGS__;                                                                                \
        [(object) removeObserver:watch forKeyPath:(path)];                                          \
    } while (0)

TEST(options, "-[NSObject addObserver:forKeyPath:options:context:]") {
    Subject *object = subject();
    Watcher *watch = watcher(nil);
    WATCH(object, @"number", 0, object.number = 1; object.number = 1; [object setValue:@2 forKey:@"number"]);
    WATCH(object, @"number", New | Old | Initial | Prior, object.number = 3);
    object.number = 4;
    WATCH(object, @"number", Initial, (void)0);
    WATCH(object, @"number", Old, object.number = 5);
    WATCH(object, @"first", New | Old | Prior, object.first = @"x"; object.first = nil);
    WATCH(object, @"frame", New | Old, object.frame = NSMakeRect(1, 2, 3, 4));
    WATCH(object, @"flag", New | Old, object.flag = YES);
    WATCH(object, @"real", New | Old, object.real = 2.5f);
    [object addObserver:watch forKeyPath:@"pair" options:0 context:NULL];
    object.pair = (Pair){1, 2.5f};
    say(@"%d %g", object.pair.a, (double)object.pair.b);
    [object removeObserver:watch forKeyPath:@"pair"];
    SAYS("number 0 kind=1\nnumber 0 kind=1\nnumber 0 kind=1\nnumber 0 kind=1 new=2\nnumber 0 kind=1 notificationIsPrior=1 old=2\nnumber 0 kind=1 new=3 old=2\nnumber 0 kind=1\nnumber 0 kind=1 old=4\nfirst 0 kind=1 notificationIsPrior=1 old=<null>\nfirst 0 kind=1 new=x old=<null>\nfirst 0 kind=1 notificationIsPrior=1 old=x\nfirst 0 kind=1 new=<null> old=x\nframe 0 kind=1 new=NSRect: {{1, 2}, {3, 4}} old=NSRect: {{0, 0}, {0, 0}}\nflag 0 kind=1 new=1 old=0\nreal 0 kind=1 new=2.5 old=0\npair 0 kind=1\n1 2.5", told());
}

TEST(named, "NSKVONotifying_") {
    Subject *object = subject();
    Watcher *watch = watcher(nil);
    WATCH(object, @"number", 0, say(@"%s", object_getClassName(object)));
    say(@"%s", object_getClassName(object));
    SAYS("NSKVONotifying_Subject\nSubject", told());
}

TEST(classes, "the class of an observed object") {
    Subject *object = subject();
    Watcher *watch = watcher(nil);
    static char mark;
    objc_setAssociatedObject(object, &mark, @"mark", OBJC_ASSOCIATION_RETAIN);
    [object addObserver:watch forKeyPath:@"number" options:0 context:NULL];
    object.number = 1;
    say(@"%@ %@ %d %d %d", [object class], [object superclass], [object isKindOfClass:[Subject class]],
        [object isMemberOfClass:[Subject class]], [object observationInfo] != NULL);
    say(@"%@ %@", object, objc_getAssociatedObject(object, &mark));
    TRY([(id)object performSelector:@selector(count)]);
    [object removeObserver:watch forKeyPath:@"number"];
    say(@"%@ %d %@", [object class], [object observationInfo] != NULL, objc_getAssociatedObject(object, &mark));
    /* The other order: the mark comes while it is observed. */
    object = subject();
    [object addObserver:watch forKeyPath:@"number" options:0 context:NULL];
    objc_setAssociatedObject(object, &mark, @"later", OBJC_ASSOCIATION_RETAIN);
    object.number = 1;
    [object removeObserver:watch forKeyPath:@"number"];
    object.number = 2;
    say(@"%@ %@", [object class], objc_getAssociatedObject(object, &mark));
    [object addObserver:watch forKeyPath:@"number" options:0 context:NULL];
    [object addObserver:watch forKeyPath:@"flag" options:0 context:NULL];
    object.number = 3;
    object.flag = YES;
    say(@"%@", objc_getAssociatedObject(object, &mark));
    [object removeObserver:watch forKeyPath:@"flag"];
    [object removeObserver:watch forKeyPath:@"number"];
    SAYS("number 0 kind=1\nSubject NSObject 1 1 1\n<Subject: PTR> mark\nNSInvalidArgumentException: -[Subject count]: unrecognized selector sent to instance PTR\nSubject 0 mark\nnumber 0 kind=1\nSubject later\nnumber 0 kind=1\nflag 0 kind=1\nlater", told());
}

TEST(announced, "-[NSObject willChangeValueForKey:]") {
    Subject *object = subject();
    Watcher *watch = watcher(nil);
    WATCH(object, @"own", New | Old, object.own = 4; [object setValue:@6 forKey:@"own"]);
    WATCH(object, @"silent", New, object.silent = 4; [object setValue:@6 forKey:@"silent"]);
    [object addObserver:watch forKeyPath:@"field" options:New | Old context:NULL];
    object->field = 1;
    [object setValue:@9 forKey:@"field"];
    [object willChangeValueForKey:@"field"];
    object->field = 2;
    [object didChangeValueForKey:@"field"];
    [object didChangeValueForKey:@"field"];
    [object willChangeValueForKey:@"field"];
    [object willChangeValueForKey:@"field"];
    object->field = 5;
    [object didChangeValueForKey:@"field"];
    [object didChangeValueForKey:@"field"];
    [object removeObserver:watch forKeyPath:@"field"];
    [object willChangeValueForKey:@"number"];
    [object didChangeValueForKey:@"number"];
    SAYS("own 0 kind=1 new=4 old=0\nown 0 kind=1 new=6 old=4\nfield 0 kind=1 new=9 old=1\nfield 0 kind=1 new=2 old=9\nfield 0 kind=1 new=5 old=2\nfield 0 kind=1 new=5 old=2", told());
}

TEST(dependent, "+[NSObject keyPathsForValuesAffectingValueForKey:]") {
    Subject *object = subject();
    Watcher *watch = watcher(nil);
    object.first = @"f", object.last = @"l";
    WATCH(object, @"full", New | Old, object.first = @"g"; object.last = @"m"; object.number = 1);
    Leaf *leaf = [[[Leaf alloc] init] autorelease];
    WATCH(object, @"deep", New | Old | Initial, object.leaf = leaf; leaf.value = @"v"; object.leaf = nil; leaf.value = @"w");
    say(@"%@ %lu", [[[Subject keyPathsForValuesAffectingValueForKey:@"full"] allObjects] sortedArrayUsingSelector:@selector(compare:)],
        (unsigned long)[[Subject keyPathsForValuesAffectingValueForKey:@"number"] count]);
    say(@"%d %d %d", [Subject automaticallyNotifiesObserversForKey:@"number"], [Subject automaticallyNotifiesObserversForKey:@"silent"],
        [Subject automaticallyNotifiesObserversForKey:@"none"]);
    SAYS("full 0 kind=1 new=g l old=f l\nfull 0 kind=1 new=g m old=g l\ndeep 0 kind=1 new=<null>\ndeep 0 kind=1 new=<null> old=<null>\ndeep 0 kind=1 new=v old=<null>\ndeep 0 kind=1 new=<null> old=v\n( first, last ) 0\n1 0 1", told());
}

TEST(paths, "observing a path") {
    Subject *object = subject();
    Watcher *watch = watcher(nil);
    Leaf *one = [[[Leaf alloc] init] autorelease], *two = [[[Leaf alloc] init] autorelease];
    two.value = @"2";
    object.leaf = one;
    WATCH(object, @"leaf.value", New | Old | Initial, one.value = @"1"; object.leaf = two; one.value = @"gone"; two.value = @"3"; object.leaf = nil; object.leaf = two);
    two.value = @"4";
    say(@"%s %s", object_getClassName(object), object_getClassName(two));
    object.whole = @[ @1 ];
    WATCH(object, @"whole.@count", New, object.whole = @[ @1, @2 ]);
    SAYS("leaf.value 0 kind=1 new=<null>\nleaf.value 0 kind=1 new=1 old=<null>\nleaf.value 0 kind=1 new=2 old=1\nleaf.value 0 kind=1 new=3 old=2\nleaf.value 0 kind=1 new=<null> old=3\nleaf.value 0 kind=1 new=3 old=<null>\nSubject Leaf\nwhole.@count 0 kind=1 new=2", told());
}

TEST(elements, "-[NSObject willChange:valuesAtIndexes:forKey:]") {
    Subject *object = subject();
    Watcher *watch = watcher(nil);
    WATCH(object, @"items", New | Old | Prior, NSMutableArray *items = [object mutableArrayValueForKey:@"items"]; [items addObject:@3]; [items removeObjectAtIndex:0]; [items replaceObjectAtIndex:0 withObject:@7];
          [object insertObject:@0 inItemsAtIndex:0]; [items removeAllObjects]);
    object.whole = @[ @1 ];
    WATCH(object, @"whole", New | Old, [[object mutableArrayValueForKey:@"whole"] addObject:@4]; object.whole = @[]);
    WATCH(object, @"crowd", New | Old, NSMutableSet *crowd = [object mutableSetValueForKey:@"crowd"]; [crowd addObject:@4]; [crowd addObject:@4]; [crowd removeObject:@1]; [object addCrowdObject:@5];
          [crowd unionSet:[NSSet setWithObjects:@5, @6, nil]]; [crowd setSet:[NSSet setWithObject:@8]]; [crowd intersectSet:[NSSet set]]);
    SAYS("items 0 indexes=2+1 kind=2 notificationIsPrior=1\nitems 0 indexes=2+1 kind=2 new=( 3 )\nitems 0 indexes=0+1 kind=3 notificationIsPrior=1 old=( 1 )\nitems 0 indexes=0+1 kind=3 old=( 1 )\nitems 0 indexes=0+1 kind=4 notificationIsPrior=1 old=( 2 )\nitems 0 indexes=0+1 kind=4 new=( 7 ) old=( 2 )\nitems 0 indexes=0+1 kind=2 notificationIsPrior=1\nitems 0 indexes=0+1 kind=2 new=( 0 )\nitems 0 indexes=2+1 kind=3 notificationIsPrior=1 old=( 3 )\nitems 0 indexes=2+1 kind=3 old=( 3 )\nitems 0 indexes=1+1 kind=3 notificationIsPrior=1 old=( 7 )\nitems 0 indexes=1+1 kind=3 old=( 7 )\nitems 0 indexes=0+1 kind=3 notificationIsPrior=1 old=( 0 )\nitems 0 indexes=0+1 kind=3 old=( 0 )\nwhole 0 indexes=1+1 kind=2 new=( 4 )\nwhole 0 kind=1 new=( ) old=( 1, 4 )\ncrowd 0 kind=2 new=( 4 )\ncrowd 0 kind=2 new=( )\ncrowd 0 kind=3 old=( 1 )\ncrowd 0 kind=2 new=( 5 )\ncrowd 0 kind=2 new=( 6 )\ncrowd 0 kind=4 new=( 8 ) old=( 4, 5, 6 )\ncrowd 0 kind=3 old=( 8 )", told());
}

TEST(order, "the order of notices") {
    Subject *object = subject();
    Watcher *one = watcher(@"one "), *two = watcher(@"two ");
    [object addObserver:one forKeyPath:@"number" options:Prior context:(void *)1];
    [object addObserver:two forKeyPath:@"number" options:Prior context:(void *)2];
    [object addObserver:one forKeyPath:@"number" options:New context:(void *)3];
    object.number = 1;
    [object removeObserver:one forKeyPath:@"number" context:(void *)3];
    two.leaves = object;
    object.number = 2;
    one.leaves = object;
    object.number = 3;
    object.number = 4;
    say(@"%s", object_getClassName(object));
    [object addObserver:one forKeyPath:@"number" options:0 context:(void *)1];
    [object addObserver:one forKeyPath:@"number" options:0 context:(void *)2];
    [object removeObserver:one forKeyPath:@"number"];
    object.number = 5;
    [object removeObserver:one forKeyPath:@"number"];
    SAYS("one number 1 kind=1 notificationIsPrior=1\ntwo number 2 kind=1 notificationIsPrior=1\none number 3 kind=1 new=1\ntwo number 2 kind=1\none number 1 kind=1\none number 1 kind=1 notificationIsPrior=1\ntwo number 2 kind=1 notificationIsPrior=1\none number 1 kind=1\none number 1 kind=1 notificationIsPrior=1\nSubject\none number 1 kind=1", told());
}

static void exchanged(id self, SEL _cmd, int value) {
    (void)self, (void)_cmd;
    say(@"exchanged %d", value);
}
TEST(swizzled, "a setter whose implementation the program exchanges") {
    Subject *object = subject();
    Watcher *watch = watcher(nil);
    Method method = class_getInstanceMethod([Subject class], @selector(setNumber:));
    [object addObserver:watch forKeyPath:@"number" options:New context:NULL];
    IMP old = method_setImplementation(method, (IMP)(void *)exchanged);
    object.number = 6;
    method_setImplementation(method, old);
    object.number = 7;
    [object removeObserver:watch forKeyPath:@"number"];
    method_setImplementation(method, (IMP)(void *)exchanged);
    WATCH(object, @"number", New, object.number = 8);
    method_setImplementation(method, old);
    WATCH(object, @"raising", New, TRY([object setRaising:1]); [object didChangeValueForKey:@"raising"]);
    SAYS("exchanged 6\nnumber 0 kind=1 new=0\nnumber 0 kind=1 new=7\nexchanged 8\nnumber 0 kind=1 new=7\nMine: on purpose", told());
}

TEST(errors, "-[NSObject removeObserver:forKeyPath:]") {
    Subject *object = subject();
    Watcher *watch = watcher(nil);
    TRY([object removeObserver:watch forKeyPath:@"number"]);
    TRY([object addObserver:watch forKeyPath:@"none" options:New | Initial context:NULL]);
    TRY([object removeObserver:watch forKeyPath:@"none"]);
    [object addObserver:watch forKeyPath:@"number" options:0 context:(void *)1];
    TRY([object removeObserver:watch forKeyPath:@"number" context:(void *)2]);
    [object removeObserver:watch forKeyPath:@"number" context:(void *)1];
    NSObject *deaf = [[[NSObject alloc] init] autorelease];
    [object addObserver:deaf forKeyPath:@"number" options:0 context:NULL];
    TRY(object.number = 9);
    say(@"%d", object.number);
    [object removeObserver:deaf forKeyPath:@"number"];
    for (id collection in @[ @[], [NSSet set], [NSOrderedSet orderedSet] ])
        @try {
            [collection addObserver:watch forKeyPath:@"count" options:0 context:NULL];
            EXPECT(false);
        } @catch (NSException *raised) {
            EXPECT_CSTR([[raised name] UTF8String], "NSInvalidArgumentException");
            EXPECT([[raised reason] hasSuffix:@"addObserver:forKeyPath:options:context:] is not supported. Key path: count"]);
        }
    Subject *short_lived = [[Subject alloc] init];
    [short_lived addObserver:watch forKeyPath:@"number" options:0 context:NULL];
    [short_lived release];
    EXPECT_UINT([watch retainCount], 1);
    SAYS("NSRangeException: Cannot remove an observer <Watcher PTR> for the key path \"number\" from <Subject PTR> because it is not registered as an observer.\nNSUnknownKeyException: [<Subject PTR> addObserver:<Watcher PTR> forKeyPath:@\"none\" options:5 context:0x0] was sent to an object that is not KVC-compliant for the \"none\" property.\nNSRangeException: Cannot remove an observer <Watcher PTR> for the key path \"none\" from <Subject PTR> because it is not registered as an observer.\nNSRangeException: Cannot remove an observer <Watcher PTR> for the key path \"number\" from <Subject PTR> because it is not registered as an observer.\nNSInternalInconsistencyException: <NSObject: PTR>: An -observeValueForKeyPath:ofObject:change:context: message was received but not handled. Key path: number Observed object: <Subject: PTR> Change: { kind = 1; } Context: 0x0\n9", told());
}

TEST(collections, "-[NSArray addObserver:toObjectsAtIndexes:forKeyPath:options:context:]") {
    Subject *one = subject(), *two = subject();
    Watcher *watch = watcher(nil);
    NSArray *both = @[ one, two ];
    NSIndexSet *second = [NSIndexSet indexSetWithIndex:1];
    [both addObserver:watch toObjectsAtIndexes:second forKeyPath:@"number" options:New context:NULL];
    one.number = 1;
    two.number = 2;
    [both removeObserver:watch fromObjectsAtIndexes:second forKeyPath:@"number"];
    NSMutableDictionary *table = [NSMutableDictionary dictionary];
    [table addObserver:watch forKeyPath:@"k" options:New | Old context:NULL];
    [table setObject:@1 forKey:@"k"];
    [table setObject:@0 forKey:@"other"];
    table[@"k"] = @2;
    [table setValue:@3 forKey:@"k"];
    CFDictionarySetValue((CFMutableDictionaryRef)table, @"k", @4);
    [table removeObjectForKey:@"k"];
    say(@"%ld", (long)CFDictionaryGetCount((CFDictionaryRef)table));
    [table removeObserver:watch forKeyPath:@"k"];
    say(@"%ld %@", (long)CFDictionaryGetCount((CFDictionaryRef)table), table);
    SAYS("number 0 kind=1 new=2\nk 0 kind=1 new=1 old=<null>\nk 0 kind=1 new=2 old=1\nk 0 kind=1 new=3 old=2\nk 0 kind=1 new=4 old=3\nk 0 kind=1 new=<null> old=4\n1\n1 { other = 0; }", told());
}

TEST(defaults, "observing a key of NSUserDefaults") {
    Watcher *watch = watcher(nil);
    NSString *domain = [@(tq_scratch()) stringByAppendingPathComponent:@"domain"];
    NSUserDefaults *own = [[[NSUserDefaults alloc] initWithSuiteName:domain] autorelease];
    WATCH(own, @"k", New | Old, [own setObject:@"a" forKey:@"k"]; [own setInteger:4 forKey:@"k"]; [own setObject:@4 forKey:@"k"]; [own setValue:@7 forKey:@"k"];
          [own removeObjectForKey:@"k"]; [own registerDefaults:@{@"k" : @9}]);
    SAYS("k 0 kind=1 new=a old=<null>\nk 0 kind=1 new=4 old=a\nk 0 kind=1 new=7 old=4\nk 0 kind=1 new=<null> old=7\nk 0 kind=1 new=9 old=<null>", told());
}
