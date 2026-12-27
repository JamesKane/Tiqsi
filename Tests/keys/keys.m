/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/key-value.md §1, §2. */
#include "../Fixtures/story.h"


typedef struct { int a; float b; } Pair;

@interface Thing : NSObject {
@public
    int _under, plain;
    BOOL _isMarked;
    NSObject *kept;
    __unsafe_unretained NSObject *loose;
    char *pointer;
    NSMutableArray *list;
    NSMutableSet *crowd;
    NSMutableArray *called;
}
@property int number;
@property BOOL flag;
@property char letter;
@property unsigned char byte;
@property float real;
@property double big;
@property long long wide;
@property unsigned long long vast;
@property NSRect frame;
@property NSRange range;
@property Pair pair;
@property (copy) NSString *text;
@property (retain) Thing *next;
@property Class kind;
@property (retain) NSArray *whole;
@end
@implementation Thing
- (instancetype)init {
    if ((self = [super init])) {
        list = [[NSMutableArray alloc] initWithObjects:@1, @2, nil];
        crowd = [[NSMutableSet alloc] initWithObjects:@1, nil];
        called = [[NSMutableArray alloc] init];
    }
    return self;
}
- (void)dealloc {
    [kept release];
    [list release];
    [crowd release];
    [called release];
    [_text release];
    [_next release];
    [_whole release];
    [super dealloc];
}
- (NSString *)getFirst { return @"get"; }
- (NSString *)first { return @"plain"; }
- (NSString *)isSecond { return @"is"; }
- (NSString *)_third { return @"under"; }
- (NSString *)_getThird { return @"under get"; }
- (void)nothing {}
- (const char *)letters { return "abc"; }
- (SEL)selector { return @selector(first); }
- (void)_setHidden:(id)value { [called addObject:[NSString stringWithFormat:@"_setHidden:%@", value]]; }
- (void)setIsShown:(BOOL)shown { [called addObject:[NSString stringWithFormat:@"setIsShown:%d", shown]]; }
/* a list by its elements */
- (NSUInteger)countOfItems { return [list count]; }
- (id)objectInItemsAtIndex:(NSUInteger)index { return [list objectAtIndex:index]; }
- (void)insertObject:(id)object inItemsAtIndex:(NSUInteger)index {
    [called addObject:[NSString stringWithFormat:@"insert %@ %d", object, (int)index]];
    [list insertObject:object atIndex:index];
}
- (void)removeObjectFromItemsAtIndex:(NSUInteger)index {
    [called addObject:[NSString stringWithFormat:@"remove %d", (int)index]];
    [list removeObjectAtIndex:index];
}
/* by several at once */
- (NSUInteger)countOfGroups { return [list count]; }
- (NSArray *)groupsAtIndexes:(NSIndexSet *)indexes { return [list objectsAtIndexes:indexes]; }
/* a set by its elements */
- (NSUInteger)countOfCrowd { return [crowd count]; }
- (NSEnumerator *)enumeratorOfCrowd { return [crowd objectEnumerator]; }
- (id)memberOfCrowd:(id)object { return [crowd member:object]; }
- (void)addCrowdObject:(id)object {
    [called addObject:[NSString stringWithFormat:@"add %@", object]];
    [crowd addObject:object];
}
- (void)removeCrowdObject:(id)object {
    [called addObject:[NSString stringWithFormat:@"take %@", object]];
    [crowd removeObject:object];
}
- (BOOL)validateNumber:(id *)value error:(NSError **)error {
    if ([*value intValue] > 100) {
        if (error)
            *error = [NSError errorWithDomain:@"mine" code:7 userInfo:nil];
        return NO;
    }
    if ([*value intValue] < 0)
        *value = @0;
    return YES;
}
@end

@interface Strict : Thing
@end
@implementation Strict
+ (BOOL)accessInstanceVariablesDirectly { return NO; }
- (id)valueForUndefinedKey:(NSString *)key { return [@"undefined " stringByAppendingString:key]; }
- (void)setNilValueForKey:(NSString *)key { [called addObject:[@"nil for " stringByAppendingString:key]]; }
@end

static NSString *volatile nothing;
static Thing *thing(void) { return [[[Thing alloc] init] autorelease]; }

TEST(reading, "-[NSObject valueForKey:]") {
    Thing *object = thing();
    object.number = 5, object.flag = YES, object.letter = 'a', object.byte = 200, object.real = 0.5f, object.big = 0.25;
    object.wide = -(1LL << 40), object.vast = 1ULL << 63, object.frame = NSMakeRect(1, 2, 3, 4), object.range = NSMakeRange(5, 6), object.text = @"text";
    object.kind = [NSString class];
    object->_under = 7, object->plain = 8, object->_isMarked = YES;
    for (NSString *key in @[ @"number", @"flag", @"letter", @"byte", @"real", @"big", @"wide", @"vast", @"frame", @"range", @"text", @"next", @"kind", @"under", @"plain", @"marked" ]) {
        id value = [object valueForKey:key];
        /* Whether a BOOL or a char has a sign depends on the system. */
        const char *type = [value isKindOfClass:[NSValue class]] ? [value objCType] : "";
        say(@"%@ = %@ %s", key, value, *type == 'c' ? "s" : type);
    }
    for (NSString *key in @[ @"first", @"second", @"third", @"nothing", @"letters", @"selector", @"pointer", @"none", @"" ])
        TRY(say(@"%@ = %@", key, [object valueForKey:key]));
    TRY([object valueForKey:nothing]);
    say(@"%@ %@ %@", [object valueForKey:@"items"], [object valueForKey:@"groups"], [object valueForKey:@"crowd"]);
    say(@"%@ %@", [[NSNull null] valueForKey:@"any"], [@"abc" valueForKey:@"length"]);
    Strict *strict = [[[Strict alloc] init] autorelease];
    say(@"%@ %@", [strict valueForKey:@"plain"], [strict valueForKey:@"number"]);
    SAYS("number = 5 i\nflag = 1 s\nletter = 97 s\nbyte = 200 s\nreal = 0.5 f\nbig = 0.25 d\nwide = -1099511627776 q\nvast = 9223372036854775808 Q\nframe = NSRect: {{1, 2}, {3, 4}} {CGRect={CGPoint=dd}{CGSize=dd}}\nrange = NSRange: {5, 6} {_NSRange=QQ}\ntext = text \nnext = (null) \nkind = NSString \nunder = 7 i\nplain = 8 i\nmarked = 1 s\nfirst = get\nsecond = is\nthird = under get\nnothing = (null)\nNSUnknownKeyException: [<Thing PTR> valueForUndefinedKey:]: this class is not key value coding-compliant for the key letters.\nNSUnknownKeyException: [<Thing PTR> valueForUndefinedKey:]: this class is not key value coding-compliant for the key selector.\nNSUnknownKeyException: [<Thing PTR> valueForUndefinedKey:]: this class is not key value coding-compliant for the key pointer.\nNSUnknownKeyException: [<Thing PTR> valueForUndefinedKey:]: this class is not key value coding-compliant for the key none.\nNSUnknownKeyException: [<Thing PTR> valueForUndefinedKey:]: this class is not key value coding-compliant for the key .\nNSInvalidArgumentException: *** -[Thing valueForKey:]: attempt to retrieve a value for a nil key\n( 1, 2 ) ( 1, 2 ) {( 1 )}\n<null> 3\nundefined plain 0", told());
}

TEST(writing, "-[NSObject setValue:forKey:]") {
    Thing *object = thing();
    [object setValue:@7 forKey:@"number"];
    [object setValue:@"12" forKey:@"wide"];
    [object setValue:@97 forKey:@"letter"];
    [object setValue:@1.5 forKey:@"real"];
    [object setValue:[NSValue valueWithRect:NSMakeRect(1, 2, 3, 4)] forKey:@"frame"];
    Pair pair = {3, 4.5f};
    [object setValue:[NSValue valueWithBytes:&pair objCType:@encode(Pair)] forKey:@"pair"];
    [object setValue:@"t" forKey:@"text"];
    [object setValue:@9 forKey:@"under"];
    [object setValue:@YES forKey:@"marked"];
    [object setValue:@"h" forKey:@"hidden"];
    [object setValue:@YES forKey:@"shown"];
    [object setValue:[NSArray class] forKey:@"kind"];
    say(@"%d %lld %d %g %@ %d %g %@ %d %d %@ %@", object.number, object.wide, object.letter, (double)object.real, NSStringFromRect(object.frame), object.pair.a, (double)object.pair.b,
        object.text, object->_under, object->_isMarked, object->called, object.kind);
    [object setValue:@1 forKey:@"frame"];
    say(@"%@", NSStringFromRect(object.frame));
    TRY([object setValue:nil forKey:@"number"]);
    TRY([object setValue:@1 forKey:@"none"]);
    TRY([object setValue:@1 forKey:nothing]);
    [object setValue:nil forKey:@"text"];
    EXPECT_PTR(object.text, NULL);
    Strict *strict = [[[Strict alloc] init] autorelease];
    [strict setValue:nil forKey:@"number"];
    say(@"%@", strict->called);
    SAYS("7 12 97 1.5 {{1, 2}, {3, 4}} 3 4.5 t 9 1 ( \"_setHidden:h\", \"setIsShown:1\" ) NSArray\n{{0, 0}, {0, 0}}\nNSInvalidArgumentException: [<Thing PTR> setNilValueForKey]: could not set nil as the value for the key number.\nNSUnknownKeyException: [<Thing PTR> setValue:forUndefinedKey:]: this class is not key value coding-compliant for the key none.\nNSInvalidArgumentException: *** -[Thing setValue:forKey:]: attempt to set a value for a nil key\n( \"nil for number\" )", told());
}

TEST(fields, "a field that holds an object") {
    Thing *object = thing();
    NSObject *one = [[NSObject alloc] init], *two = [[NSObject alloc] init];
    @autoreleasepool {
        [object setValue:one forKey:@"kept"];
    }
    EXPECT_UINT([one retainCount], 2);
    @autoreleasepool {
        [object setValue:two forKey:@"kept"];
    }
    EXPECT_UINT([one retainCount], 1);
    EXPECT_UINT([two retainCount], 2);
    @autoreleasepool {
        [object setValue:nil forKey:@"kept"];
    }
    EXPECT_UINT([two retainCount], 1);
    EXPECT_PTR(object->kept, NULL);
    [one release];
    [two release];
}

TEST(paths, "-[NSObject valueForKeyPath:]") {
    Thing *object = thing();
    object.next = thing();
    [object setValue:@"deep" forKeyPath:@"next.text"];
    say(@"%@ %@ %@", object.next.text, [object valueForKeyPath:@"next.text.length"], [object valueForKeyPath:@"next.next.text"]);
    TRY([object valueForKeyPath:@"next.none"]);
    say(@"%@", [[object dictionaryWithValuesForKeys:@[ @"text" ]] objectForKey:@"text"]);
    [object setValuesForKeysWithDictionary:@{@"number" : @3, @"text" : @"set"}];
    say(@"%d %@", object.number, object.text);
    [object setValuesForKeysWithDictionary:@{@"text" : [NSNull null]}];
    EXPECT_PTR(object.text, NULL);
    id value = @200;
    NSError *error = nil;
    say(@"%d %@ %ld", [object validateValue:&value forKey:@"number" error:&error], [error domain], (long)[error code]);
    value = @-4;
    say(@"%d %@", [object validateValue:&value forKeyPath:@"next.number" error:NULL], value);
    say(@"%d", [object validateValue:&value forKey:@"none" error:NULL]);
    SAYS("deep 4 (null)\nNSUnknownKeyException: [<Thing PTR> valueForUndefinedKey:]: this class is not key value coding-compliant for the key none.\n<null>\n3 set\n0 mine 7\n1 0\n1", told());
}

TEST(collections, "-[NSArray valueForKeyPath:]") {
    NSArray *rows = @[ @{@"n" : @3, @"l" : @[ @1, @2 ]}, @{@"n" : @1, @"l" : @[ @2 ]}, @{@"n" : @3, @"l" : @[]} ];
    say(@"%@ %@", [rows valueForKey:@"n"], [rows valueForKey:@"m"]);
    for (NSString *path in @[ @"@count", @"@sum.n", @"@max.n", @"@min.n", @"@unionOfObjects.n", @"@unionOfArrays.l", @"n.@sum.self", @"l.@count" ])
        say(@"%@ = %@", path, [rows valueForKeyPath:path]);
    say(@"%@", [[rows valueForKeyPath:@"@distinctUnionOfObjects.n"] sortedArrayUsingSelector:@selector(compare:)]);
    say(@"%@", [[rows valueForKeyPath:@"@distinctUnionOfArrays.l"] sortedArrayUsingSelector:@selector(compare:)]);
    say(@"%@ %@ %@", [@[] valueForKeyPath:@"@sum.n"], [@[] valueForKeyPath:@"@max.n"], [@[] valueForKeyPath:@"@count"]);
    EXPECT_REAL([[rows valueForKeyPath:@"@avg.n"] doubleValue], 7.0 / 3, 1e-12);
    @try {
        [rows valueForKeyPath:@"@none.n"];
        EXPECT(false);
    } @catch (NSException *raised) {
        EXPECT_CSTR([[raised name] UTF8String], "NSInvalidArgumentException");
        EXPECT([[raised reason] hasSuffix:@"valueForKeyPath:]: this class does not implement the none operation."]);
    }
    NSSet *set = [NSSet setWithObjects:@{@"n" : @3}, @{@"n" : @1}, @{}, nil];
    say(@"%@ %@ %lu", [set valueForKeyPath:@"@sum.n"], [set valueForKeyPath:@"@max.n"], (unsigned long)[[set valueForKey:@"n"] count]);
    say(@"%@", [[NSOrderedSet orderedSetWithArray:rows] valueForKeyPath:@"@min.n"]);
    NSMutableDictionary *table = [NSMutableDictionary dictionaryWithDictionary:@{@"a" : @{@"b" : @1}, @"c.d" : @2}];
    say(@"%@ %@ %@ %@", [table valueForKeyPath:@"a.b"], [table valueForKeyPath:@"c.d"], [table valueForKey:@"@count"], [table valueForKey:@"none"]);
    [table setValue:nil forKey:@"a"];
    [table setValue:@5 forKey:@"e"];
    say(@"%@", [[table allKeys] sortedArrayUsingSelector:@selector(compare:)]);
    NSArray *things = @[ thing(), thing() ];
    [things setValue:@4 forKey:@"number"];
    say(@"%@", [things valueForKeyPath:@"@sum.number"]);
    SAYS("( 3, 1, 3 ) ( \"<null>\", \"<null>\", \"<null>\" )\n@count = 3\n@sum.n = 7\n@max.n = 3\n@min.n = 1\n@unionOfObjects.n = ( 3, 1, 3 )\n@unionOfArrays.l = ( 1, 2, 2 )\nn.@sum.self = 7\nl.@count = 3\n( 1, 3 )\n( 1, 2 )\n0 (null) 0\n4 3 2\n1\n1 2 2 (null)\n( \"c.d\", e )\n8", told());
}

TEST(proxies, "-[NSObject mutableArrayValueForKey:]") {
    Thing *object = thing();
    NSMutableArray *items = [object mutableArrayValueForKey:@"items"];
    [items addObject:@3];
    [items replaceObjectAtIndex:0 withObject:@9];
    [items removeLastObject];
    [items insertObjects:@[ @5, @6 ] atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)]];
    say(@"%@ %@", object->called, items);
    [object->called removeAllObjects];
    [items removeAllObjects];
    say(@"%@ %lu", object->called, (unsigned long)[items count]);

    object.whole = @[ @1 ];
    NSArray *before = object.whole;
    NSMutableArray *whole = [object mutableArrayValueForKey:@"whole"];
    [whole addObject:@2];
    say(@"%@ %@ %d", object.whole, before, object.whole == before);

    NSMutableSet *crowd = [object mutableSetValueForKey:@"crowd"];
    [object->called removeAllObjects];
    [crowd addObject:@4];
    [crowd removeObject:@1];
    say(@"%@ %@", object->called, crowd);
    [object setValue:[NSMutableArray arrayWithObject:@"in"] forKey:@"kept"];
    [[object mutableArrayValueForKey:@"kept"] addObject:@"more"];
    say(@"%@", object->kept);
    TRY([[object mutableArrayValueForKey:@"none"] count]);
    [[object mutableArrayValueForKeyPath:@"next.items"] addObject:@1];
    SAYS("( \"insert 3 2\", \"remove 0\", \"insert 9 0\", \"remove 2\", \"insert 5 0\", \"insert 6 1\" ) ( 5, 6, 9, 2 )\n( \"remove 3\", \"remove 2\", \"remove 1\", \"remove 0\" ) 0\n( 1, 2 ) ( 1 ) 0\n( \"add 4\", \"take 1\" ) {( 4 )}\n( in, more )\nNSUnknownKeyException: [<Thing PTR> valueForUndefinedKey:]: this class is not key value coding-compliant for the key none.", told());
}
