/* SPDX-License-Identifier: BSD-2-Clause */
/* Archives by keys: identity, names, delegates, kinds of value, security, and what is damaged (docs/lld/keyed-archives.md). */
#include "../Fixtures/story.h"


/* The older methods too. */
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

/* The wording is each library's own. */
#undef TRY
#define TRY(...)                                                                                    \
    do {                                                                                            \
        @try {                                                                                      \
            __VA_ARGS__;                                                                            \
        } @catch (NSException * raised) {                                                           \
            say(@"%@", [raised name]);                                                              \
        }                                                                                           \
    } while (0)

@interface Node : NSObject <NSCoding> {
@public
    int number;
    id left, right;
}
@end
@implementation Node
+ (Node *)number:(int)number {
    Node *made = [[[self alloc] init] autorelease];
    made->number = number;
    return made;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    say(@"encode %d", number);
    [coder encodeInt:number forKey:@"number"];
    [coder encodeObject:left forKey:@"left"];
    [coder encodeConditionalObject:right forKey:@"right"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        number = [coder decodeIntForKey:@"number"];
        left = [[coder decodeObjectForKey:@"left"] retain];
        right = [[coder decodeObjectForKey:@"right"] retain];
        say(@"decode %d", number);
    }
    return self;
}
- (id)awakeAfterUsingCoder:(NSCoder *)coder {
    (void)coder;
    say(@"awake %d", number);
    return self;
}
@end
/* Something else in its place. */
@interface Stand : Node
@end
@implementation Stand
- (id)replacementObjectForKeyedArchiver:(NSKeyedArchiver *)archiver {
    (void)archiver;
    return @"stands for it";
}
@end
@interface Named : Node
@end
@implementation Named
- (Class)classForCoder { return [Node class]; }
@end
@interface Older : Node
@end
@implementation Older
+ (NSArray *)classFallbacksForKeyedArchiver { return @[@"Node"]; }
@end
@interface Turned : Node
@end
@implementation Turned
- (id)awakeAfterUsingCoder:(NSCoder *)coder {
    (void)coder;
    [self release];
    return [@"turned" retain];
}
@end
@interface Safe : NSObject <NSSecureCoding> {
@public
    id value;
    Class kind;
}
@end
static Class wanted;
@implementation Safe
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:value forKey:@"value"]; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init]))
        value = [[coder decodeObjectOfClass:wanted forKey:@"value"] retain];
    return self;
}
@end
/* Reads itself, and does not say that it does so securely. */
@interface Silent : Safe
@end
@implementation Silent
- (instancetype)initWithCoder:(NSCoder *)coder { return [super initWithCoder:coder]; }
@end

@interface Watcher : NSObject <NSKeyedArchiverDelegate, NSKeyedUnarchiverDelegate>
@end
@implementation Watcher
static NSString *kind(id object) { return object ? NSStringFromClass([object classForCoder]) : @"nil"; }
- (id)archiver:(NSKeyedArchiver *)archiver willEncodeObject:(id)object {
    (void)archiver;
    say(@"will encode %@", kind(object));
    return [object isEqual:@"swap"] ? @"swapped" : [object isEqual:@"drop"] ? nil : object;
}
- (void)archiver:(NSKeyedArchiver *)archiver didEncodeObject:(id)object {
    (void)archiver;
    say(@"did encode %@", kind(object));
}
- (void)archiver:(NSKeyedArchiver *)archiver willReplaceObject:(id)object withObject:(id)other {
    (void)archiver;
    say(@"replace %@ with %@", kind(object), kind(other));
}
- (void)archiverWillFinish:(NSKeyedArchiver *)archiver { (void)archiver, say(@"will finish"); }
- (void)archiverDidFinish:(NSKeyedArchiver *)archiver { (void)archiver, say(@"did finish"); }
- (Class)unarchiver:(NSKeyedUnarchiver *)unarchiver cannotDecodeObjectOfClassName:(NSString *)name originalClasses:(NSArray *)classes {
    (void)unarchiver, (void)classes;
    return [name isEqual:@"Gone"] ? [Node class] : Nil;
}
- (id)unarchiver:(NSKeyedUnarchiver *)unarchiver didDecodeObject:(id)object {
    (void)unarchiver;
    say(@"did decode %@", kind(object));
    return [object isEqual:@"swapped"] ? @"again" : object;
}
- (void)unarchiver:(NSKeyedUnarchiver *)unarchiver willReplaceObject:(id)object withObject:(id)other {
    (void)unarchiver;
    say(@"replace %@ with %@", object, other);
}
- (void)unarchiverWillFinish:(NSKeyedUnarchiver *)unarchiver { (void)unarchiver, say(@"will finish"); }
- (void)unarchiverDidFinish:(NSKeyedUnarchiver *)unarchiver { (void)unarchiver, say(@"did finish"); }
@end

/* The archives without security, which the older methods make too. */
static NSData *archive(id object) { return [NSKeyedArchiver archivedDataWithRootObject:object requiringSecureCoding:NO error:NULL]; }
static NSKeyedUnarchiver *reader(NSData *data) {
    NSKeyedUnarchiver *made = [[[NSKeyedUnarchiver alloc] initForReadingFromData:data error:NULL] autorelease];
    [made setRequiresSecureCoding:NO];
    return made;
}
static id unarchive(NSData *data) { return [reader(data) decodeObjectForKey:NSKeyedArchiveRootObjectKey]; }
static NSString *wrong(NSError *error) { return error ? [NSString stringWithFormat:@"%@ %ld", [error domain], (long)[error code]] : @"no error"; }
/* The class entries of an archive: each name, and those it stands for. */
static NSString *names(NSData *data) {
    NSMutableString *text = [NSMutableString string];
    for (id each in [[NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL] objectForKey:@"$objects"])
        if ([each isKindOfClass:[NSDictionary class]] && [each objectForKey:@"$classname"])
            [text appendFormat:@"%@: %@ (%@)  ", [each objectForKey:@"$classname"], [[each objectForKey:@"$classes"] componentsJoinedByString:@" "],
                               [[each objectForKey:@"$classhints"] componentsJoinedByString:@" "]];
    return text;
}

TEST(identity, "encodeObject:forKey:, encodeConditionalObject:forKey:") {
    Node *a = [Node number:1], *b = [Node number:2];
    a->left = b;
    b->right = a;
    b->left = @[@"x", a];
    NSData *data = archive(a);
    Node *read = unarchive(data), *other = read->left;
    say(@"ring %d", other->right == read);
    b->left = nil;
    b->right = @"nowhere else";
    read = unarchive(archive(a));
    say(@"conditional %@", ((Node *)read->left)->right);
    NSMutableString *text = [NSMutableString stringWithString:@"t"];
    NSArray *two = unarchive(archive(@[text, text, [NSMutableString stringWithString:@"t"]]));
    say(@"same %d, equal %d", [two objectAtIndex:0] == [two objectAtIndex:1], [two objectAtIndex:0] == [two objectAtIndex:2]);
    [[two objectAtIndex:0] appendString:@"u"];
    say(@"%@", two);
    SAYS("encode 1\nencode 2\ndecode 2\nawake 2\ndecode 1\nawake 1\nring 1\nencode 1\nencode 2\ndecode 2\nawake 2\ndecode 1\nawake 1\nconditional (null)\nsame 1, equal 0\n( tu, tu, t )", told());
}
TEST(names_of_classes, "classForKeyedArchiver, classFallbacksForKeyedArchiver, setClassName:forClass:") {
    say(@"%@", names(archive([Node number:1])));
    say(@"%@", names(archive([Stand number:1])));
    say(@"%@", names(archive([Named number:1])));
    say(@"%@", names(archive([Older number:1])));
    say(@"%@", names(archive(@[[NSMutableArray array], [NSMutableDictionary dictionary], [NSMutableSet set], [NSMutableString string], [NSMutableData data], [NSDate date]])));
    say(@"%@", unarchive(archive([Turned number:1])));
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initRequiringSecureCoding:NO] autorelease];
    [archiver setClassName:@"Gone" forClass:[Node class]];
    say(@"%@ %@", [archiver classNameForClass:[Node class]], [NSKeyedArchiver classNameForClass:[Node class]]);
    [archiver encodeObject:[Node number:4] forKey:NSKeyedArchiveRootObjectKey];
    NSData *data = [archiver encodedData];
    say(@"%@", names(data));
    TRY(say(@"%@", [NSKeyedUnarchiver unarchiveObjectWithData:data]));
    NSKeyedUnarchiver *unarchiver = reader(data);
    say(@"%@ %@", [unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey], wrong([unarchiver error]));
    unarchiver = reader(data);
    [unarchiver setClass:[Node class] forClassName:@"Gone"];
    say(@"%@ %@", [unarchiver classForClassName:@"Gone"], [NSKeyedUnarchiver classForClassName:@"Gone"]);
    say(@"%@", [[unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey] class]);
    unarchiver = reader(data);
    [unarchiver setDelegate:[[[Watcher alloc] init] autorelease]];
    say(@"%@", [[unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey] class]);
    [unarchiver setDelegate:nil];
    SAYS("encode 1\nNode: Node NSObject ((null))  \n\nencode 1\nNode: Node NSObject ((null))  \nencode 1\nOlder: Older Node NSObject (Node)  \nNSMutableArray: NSMutableArray NSArray NSObject ((null))  NSMutableDictionary: NSMutableDictionary NSDictionary NSObject ((null))  NSMutableSet: NSMutableSet NSSet NSObject ((null))  NSMutableString: NSMutableString NSString NSObject ((null))  NSMutableData: NSMutableData NSData NSObject ((null))  NSDate: NSDate NSObject ((null))  NSArray: NSArray NSObject ((null))  \nencode 1\ndecode 1\nturned\nGone (null)\nencode 4\nGone: (null) ((null))  \nNSInvalidUnarchiveOperationException\n(null) NSCocoaErrorDomain 4864\nNode (null)\ndecode 4\nawake 4\nNode\ndecode 4\nawake 4\ndid decode Node\nNode", told());
}
TEST(delegates, "NSKeyedArchiverDelegate, NSKeyedUnarchiverDelegate") {
    Watcher *watcher = [[[Watcher alloc] init] autorelease];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initRequiringSecureCoding:NO] autorelease];
    [archiver setDelegate:watcher];
    [archiver encodeObject:@[@"swap", @"x", @"drop"] forKey:@"a"];
    [archiver finishEncoding];
    NSKeyedUnarchiver *unarchiver = reader([archiver encodedData]);
    [unarchiver setDelegate:watcher];
    say(@"%@", [unarchiver decodeObjectForKey:@"a"]);
    [unarchiver finishDecoding];
    SAYS("will encode NSArray\nwill encode NSString\nreplace NSString with NSString\ndid encode NSString\nwill encode NSString\ndid encode NSString\nwill encode NSString\nreplace NSString with nil\ndid encode NSArray\nwill finish\ndid finish\n(null)\nwill finish\ndid finish", told());
}
TEST(plain_values, "encodeInt:forKey:, decodeIntForKey: and the like") {
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initRequiringSecureCoding:NO] autorelease];
    [archiver encodeInt:3 forKey:@"int"];
    [archiver encodeInt64:1LL << 40 forKey:@"wide"];
    [archiver encodeBool:YES forKey:@"bool"];
    [archiver encodeDouble:1e300 forKey:@"double"];
    [archiver encodeFloat:1.5f forKey:@"float"];
    [archiver encodeBytes:(const uint8_t *)"xy" length:2 forKey:@"bytes"];
    [archiver encodeObject:nil forKey:@"nil"];
    [archiver encodeObject:@7 forKey:@"number"];
    [archiver encodeObject:@"$null" forKey:@"text"];
    [archiver encodePoint:NSMakePoint(1, 2.5) forKey:@"point"];
    [archiver encodeSize:NSMakeSize(1, 2.5) forKey:@"size"];
    [archiver encodeRect:NSMakeRect(1, 2, 3, 4) forKey:@"rect"];
    [archiver encodeInt:1 forKey:@"twice"];
    [archiver encodeInt:2 forKey:@"twice"];
    NSData *data = [archiver encodedData];
    TRY([archiver encodeInt:1 forKey:@"late"]);
    for (NSString *key in @[@"int", @"wide", @"bool", @"double", @"float", @"bytes", @"nil", @"number", @"text", @"point", @"twice", @"none"]) {
#define EACH(WHAT, FORMAT, ...)                                                                     \
    do {                                                                                            \
        NSKeyedUnarchiver *from = reader(data);                                                     \
        say(@"%@ as " WHAT ": " FORMAT ", %@, there %d", key, __VA_ARGS__, wrong([from error]), [from containsValueForKey:key]); \
    } while (0)
        EACH("int", "%d", [from decodeIntForKey:key]);
        EACH("int64", "%lld", (long long)[from decodeInt64ForKey:key]);
        EACH("bool", "%d", [from decodeBoolForKey:key]);
        EACH("double", "%g", [from decodeDoubleForKey:key]);
        EACH("float", "%g", (double)[from decodeFloatForKey:key]);
        EACH("object", "%@", [from decodeObjectForKey:key]);
        NSUInteger length = 9;
        EACH("bytes", "%d %lu", [from decodeBytesForKey:key returnedLength:&length] != NULL, (unsigned long)length);
    }
    NSKeyedUnarchiver *unarchiver = reader(data);
    say(@"%@ %@ %@", NSStringFromPoint([unarchiver decodePointForKey:@"point"]), NSStringFromSize([unarchiver decodeSizeForKey:@"size"]),
        NSStringFromRect([unarchiver decodeRectForKey:@"rect"]));
    [unarchiver finishDecoding];
    TRY([unarchiver decodeIntForKey:@"int"]);
    unarchiver = reader(data);
    [unarchiver setDecodingFailurePolicy:NSDecodingFailurePolicyRaiseException];
    TRY([unarchiver decodeIntForKey:@"wide"]);
    TRY([unarchiver decodeIntForKey:@"text"]);
    say(@"%d %d %u %ld", [archiver allowsKeyedCoding], [archiver requiresSecureCoding], [archiver systemVersion], (long)[archiver outputFormat]);
    SAYS("NSInvalidArchiveOperationException\nint as int: 3, no error, there 1\nint as int64: 3, no error, there 1\nint as bool: 0, NSCocoaErrorDomain 4864, there 1\nint as double: 0, NSCocoaErrorDomain 4864, there 1\nint as float: 0, NSCocoaErrorDomain 4864, there 1\nint as object: (null), no error, there 1\nint as bytes: 0 0, NSCocoaErrorDomain 4864, there 1\nwide as int: 0, NSCocoaErrorDomain 4864, there 1\nwide as int64: 1099511627776, no error, there 1\nwide as bool: 0, NSCocoaErrorDomain 4864, there 1\nwide as double: 0, NSCocoaErrorDomain 4864, there 1\nwide as float: 0, NSCocoaErrorDomain 4864, there 1\nwide as object: (null), no error, there 1\nwide as bytes: 0 0, NSCocoaErrorDomain 4864, there 1\nbool as int: 0, NSCocoaErrorDomain 4864, there 1\nbool as int64: 0, NSCocoaErrorDomain 4864, there 1\nbool as bool: 1, no error, there 1\nbool as double: 0, NSCocoaErrorDomain 4864, there 1\nbool as float: 0, NSCocoaErrorDomain 4864, there 1\nbool as object: (null), no error, there 1\nbool as bytes: 0 0, NSCocoaErrorDomain 4864, there 1\ndouble as int: 0, NSCocoaErrorDomain 4864, there 1\ndouble as int64: 0, NSCocoaErrorDomain 4864, there 1\ndouble as bool: 0, NSCocoaErrorDomain 4864, there 1\ndouble as double: 1e+300, no error, there 1\ndouble as float: inf, NSCocoaErrorDomain 4864, there 1\ndouble as object: (null), no error, there 1\ndouble as bytes: 0 0, NSCocoaErrorDomain 4864, there 1\nfloat as int: 0, NSCocoaErrorDomain 4864, there 1\nfloat as int64: 0, NSCocoaErrorDomain 4864, there 1\nfloat as bool: 0, NSCocoaErrorDomain 4864, there 1\nfloat as double: 1.5, no error, there 1\nfloat as float: 1.5, no error, there 1\nfloat as object: (null), no error, there 1\nfloat as bytes: 0 0, NSCocoaErrorDomain 4864, there 1\nbytes as int: 0, NSCocoaErrorDomain 4864, there 1\nbytes as int64: 0, NSCocoaErrorDomain 4864, there 1\nbytes as bool: 0, NSCocoaErrorDomain 4864, there 1\nbytes as double: 0, NSCocoaErrorDomain 4864, there 1\nbytes as float: 0, NSCocoaErrorDomain 4864, there 1\nbytes as object: (null), no error, there 1\nbytes as bytes: 1 2, no error, there 1\nnil as int: 0, NSCocoaErrorDomain 4864, there 1\nnil as int64: 0, NSCocoaErrorDomain 4864, there 1\nnil as bool: 0, NSCocoaErrorDomain 4864, there 1\nnil as double: 0, NSCocoaErrorDomain 4864, there 1\nnil as float: 0, NSCocoaErrorDomain 4864, there 1\nnil as object: (null), no error, there 1\nnil as bytes: 0 0, NSCocoaErrorDomain 4864, there 1\nnumber as int: 0, NSCocoaErrorDomain 4864, there 1\nnumber as int64: 0, NSCocoaErrorDomain 4864, there 1\nnumber as bool: 0, NSCocoaErrorDomain 4864, there 1\nnumber as double: 0, NSCocoaErrorDomain 4864, there 1\nnumber as float: 0, NSCocoaErrorDomain 4864, there 1\nnumber as object: 7, no error, there 1\nnumber as bytes: 0 0, NSCocoaErrorDomain 4864, there 1\ntext as int: 0, NSCocoaErrorDomain 4864, there 1\ntext as int64: 0, NSCocoaErrorDomain 4864, there 1\ntext as bool: 0, NSCocoaErrorDomain 4864, there 1\ntext as double: 0, NSCocoaErrorDomain 4864, there 1\ntext as float: 0, NSCocoaErrorDomain 4864, there 1\ntext as object: $null, no error, there 1\ntext as bytes: 0 0, NSCocoaErrorDomain 4864, there 1\npoint as int: 0, NSCocoaErrorDomain 4864, there 1\npoint as int64: 0, NSCocoaErrorDomain 4864, there 1\npoint as bool: 0, NSCocoaErrorDomain 4864, there 1\npoint as double: 0, NSCocoaErrorDomain 4864, there 1\npoint as float: 0, NSCocoaErrorDomain 4864, there 1\npoint as object: {1, 2.5}, no error, there 1\npoint as bytes: 0 0, NSCocoaErrorDomain 4864, there 1\ntwice as int: 2, no error, there 1\ntwice as int64: 2, no error, there 1\ntwice as bool: 0, NSCocoaErrorDomain 4864, there 1\ntwice as double: 0, NSCocoaErrorDomain 4864, there 1\ntwice as float: 0, NSCocoaErrorDomain 4864, there 1\ntwice as object: (null), no error, there 1\ntwice as bytes: 0 0, NSCocoaErrorDomain 4864, there 1\nnone as int: 0, no error, there 0\nnone as int64: 0, no error, there 0\nnone as bool: 0, no error, there 0\nnone as double: 0, no error, there 0\nnone as float: 0, no error, there 0\nnone as object: (null), no error, there 0\nnone as bytes: 0 0, no error, there 0\n{1, 2.5} {1, 2.5} {{1, 2}, {3, 4}}\nNSInvalidUnarchiveOperationException\nNSRangeException\nNSInvalidUnarchiveOperationException\n1 0 2000 200", told());
}
TEST(without_keys, "encodeValueOfObjCType:at:, decodeValueOfObjCType:at:size:") {
    struct Pair {
        int a;
        double b;
    } pair = {1, 2};
    signed char c = -1;
    char *text = "text", *read_text = NULL;
    short s = 2;
    unsigned long l = 3;
    long long q = 1LL << 40;
    float f = 1.5f;
    double d = 2.5;
    SEL selector = @selector(foo:);
    Class class = [NSString class];
    id object = @"object";
    int three[] = {7, 8, 9}, read_three[3] = {0};
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initRequiringSecureCoding:NO] autorelease];
#define PUT(TYPE, VALUE) TRY([archiver encodeValueOfObjCType:TYPE at:VALUE])
    PUT("c", &c);
    PUT("s", &s);
    PUT(@encode(unsigned long), &l);
    PUT("q", &q);
    PUT("f", &f);
    PUT("d", &d);
    PUT("*", &text);
    PUT(":", &selector);
    PUT("#", &class);
    PUT("@", &object);
    PUT("[3i]", three);
    PUT(@encode(struct Pair), &pair);
    PUT("^v", &text);
    [archiver encodeObject:@"last"];
    [archiver encodeDataObject:[NSData dataWithBytes:"q" length:1]];
    [archiver encodeBytes:"abc" length:3];
    [archiver encodeObject:nil];
    NSKeyedUnarchiver *unarchiver = reader([archiver encodedData]);
    c = 0, s = 0, l = 0, q = 0, f = 0, d = 0, selector = NULL, class = Nil, object = nil;
#define TAKE(TYPE, VALUE) [unarchiver decodeValueOfObjCType:TYPE at:VALUE size:sizeof *VALUE]
    TAKE("c", &c);
    TAKE("s", &s);
    TAKE(@encode(unsigned long), &l);
    TAKE("q", &q);
    TAKE("f", &f);
    TAKE("d", &d);
    TAKE("*", &read_text);
    TAKE(":", &selector);
    TAKE("#", &class);
    TAKE("@", &object);
    [unarchiver decodeValueOfObjCType:"[3i]" at:read_three size:sizeof read_three];
    NSUInteger length = 0;
    say(@"%d %d %lu %lld %g %g %@ %@ %@ %@ %d", c, s, l, q, (double)f, d, [NSString stringWithUTF8String:read_text ? read_text : "none"], NSStringFromSelector(selector), class, object,
        read_three[2]);
    say(@"%@", [unarchiver decodeObject]);
    say(@"%@", [unarchiver decodeDataObject]);
    const void *bytes = [unarchiver decodeBytesWithReturnedLength:&length];
    say(@"%d %lu", !memcmp(bytes, "abc", 3), (unsigned long)length);
    say(@"%@ %@", [unarchiver decodeObject], wrong([unarchiver error]));
    SAYS("NSInvalidArgumentException\nNSInvalidArgumentException\n-1 2 3 1099511627776 1.5 2.5 text foo: NSString object 9\nlast\n{length = 1, bytes = 0x71}\n1 3\n(null) no error", told());
}
TEST(formats, "outputFormat, initForWritingWithMutableData:, archiveRootObject:toFile:") {
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData:data] autorelease];
    [archiver setOutputFormat:NSPropertyListXMLFormat_v1_0];
    TRY([archiver setOutputFormat:NSPropertyListOpenStepFormat]);
    [archiver encodeObject:@"a" forKey:@"key"];
    [archiver encodeInt:4 forKey:@"int"];
    [archiver finishEncoding];
    [archiver finishEncoding];
    say(@"%@", [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease]);
    say(@"%@", [reader(data) decodeObjectForKey:@"key"]);
    TRY(say(@"%@", [[[NSKeyedUnarchiver alloc] init] autorelease]));
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    say(@"%d", [NSKeyedArchiver archiveRootObject:@[@1] toFile:file]);
    say(@"%@ %@", [NSKeyedUnarchiver unarchiveObjectWithFile:file], [NSKeyedUnarchiver unarchiveObjectWithFile:@"/none/there"]);
    [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
    SAYS("NSInvalidArgumentException\n<?xml version=\"1.0\" encoding=\"UTF-8\"?> <!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\"> <plist version=\"1.0\"> <dict> 	<key>$archiver</key> 	<string>NSKeyedArchiver</string> 	<key>$objects</key> 	<array> 		<string>$null</string> 		<string>a</string> 	</array> 	<key>$top</key> 	<dict> 		<key>int</key> 		<integer>4</integer> 		<key>key</key> 		<dict> 			<key>CF$UID</key> 			<integer>1</integer> 		</dict> 	</dict> 	<key>$version</key> 	<integer>100000</integer> </dict> </plist> \na\nNSInvalidArgumentException\n1\n( 1 ) (null)", told());
}
TEST(secure_writing, "requiringSecureCoding:") {
    NSError *error = nil;
    say(@"%@ %@", [NSKeyedArchiver archivedDataWithRootObject:[Node number:1] requiringSecureCoding:YES error:&error], wrong(error));
    error = nil;
    say(@"%@ %@", [NSKeyedArchiver archivedDataWithRootObject:@[[[[NSObject alloc] init] autorelease]] requiringSecureCoding:NO error:&error], wrong(error));
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initRequiringSecureCoding:YES] autorelease];
    TRY([archiver encodeObject:[Node number:1] forKey:@"x"]);
    SAYS("(null) NSCocoaErrorDomain 4866\n(null) NSCocoaErrorDomain 4866\nNSInvalidUnarchiveOperationException", told());
}
TEST(secure_reading, "unarchivedObjectOfClass:fromData:error: and those of its kind") {
    NSError *error = nil;
#define READ(CLASS, DATA)                                                                           \
    do {                                                                                            \
        error = nil;                                                                                \
        id read = [NSKeyedUnarchiver unarchivedObjectOfClass:[CLASS class] fromData:DATA error:&error]; \
        say(@"%@ of " #DATA ": %@ %@", [CLASS class], kind(read), wrong(error));                    \
    } while (0)
    Safe *safe = [[[Safe alloc] init] autorelease];
    safe->value = @[@"a"];
    wanted = [NSArray class];
    NSData *data = archive(safe);
    READ(Safe, data);
    READ(NSObject, data);
    READ(NSString, data);
    READ(Silent, data);
    wanted = [NSString class];
    READ(Safe, data);
    Silent *silent = [[[Silent alloc] init] autorelease];
    READ(Silent, archive(silent));
    READ(Node, archive([Node number:1]));
    NSData *mixed = archive(@[@1, @"a", [NSDate dateWithTimeIntervalSinceReferenceDate:0]]);
    READ(NSArray, mixed);
    READ(NSMutableArray, archive(@[]));
    READ(NSMutableString, archive(@"a"));
    READ(NSMutableURLRequest, archive([NSURLRequest requestWithURL:[NSURL URLWithString:@"a:b"]]));
    READ(NSArray, archive(@[[NSNull null]]));
    NSSet *classes = [NSSet setWithObjects:[NSArray class], [NSDate class], nil];
    error = nil;
    say(@"%@ %@", kind([NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:mixed error:&error]), wrong(error));
    NSData *flat = archive(@[@1, @2]), *deep = archive(@[@[@1]]), *map = archive(@{@"a": @1});
#define ASK(...) error = nil, say(@"%@ %@", (__VA_ARGS__), wrong(error))
    ASK([NSKeyedUnarchiver unarchivedArrayOfObjectsOfClass:[NSNumber class] fromData:flat error:&error]);
    ASK([NSKeyedUnarchiver unarchivedArrayOfObjectsOfClass:[NSString class] fromData:mixed error:&error]);
    ASK([NSKeyedUnarchiver unarchivedArrayOfObjectsOfClass:[NSNumber class] fromData:deep error:&error]);
    ASK([NSKeyedUnarchiver unarchivedDictionaryWithKeysOfClass:[NSString class] objectsOfClass:[NSNumber class] fromData:map error:&error]);
    ASK([NSKeyedUnarchiver unarchivedDictionaryWithKeysOfClass:[NSNumber class] objectsOfClass:[NSNumber class] fromData:map error:&error]);
    SAYS("Safe of data: Safe no error\nNSObject of data: Safe no error\nNSString of data: nil NSCocoaErrorDomain 4864\nSilent of data: nil NSCocoaErrorDomain 4864\nSafe of data: nil NSCocoaErrorDomain 4864\nSilent of archive(silent): nil NSCocoaErrorDomain 4864\nencode 1\nNode of archive([Node number:1]): nil NSCocoaErrorDomain 4864\nNSArray of mixed: nil NSCocoaErrorDomain 4864\nNSMutableArray of archive(@[]): NSArray no error\nNSMutableString of archive(@\"a\"): NSString no error\nNSMutableURLRequest of archive([NSURLRequest requestWithURL:[NSURL URLWithString:@\"a:b\"]]): nil NSCocoaErrorDomain 4864\nNSArray of archive(@[[NSNull null]]): nil NSCocoaErrorDomain 4864\nNSArray no error\n( 1, 2 ) no error\n(null) NSCocoaErrorDomain 4864\n(null) NSCocoaErrorDomain 4864\n{ a = 1; } no error\n(null) NSCocoaErrorDomain 4864", told());
}
TEST(damaged, "initForReadingFromData:error:, unarchivedObjectOfClass:fromData:error:") {
    NSError *error = nil;
    id root = [[[NSPropertyListSerialization propertyListWithData:archive(@"x") options:0 format:NULL error:NULL] objectForKey:@"$top"] objectForKey:@"root"];
#define LIST(VERSION, NAME, OBJECTS, TOP) @{@"$version": VERSION, @"$archiver": NAME, @"$objects": OBJECTS, @"$top": TOP}
    NSArray *const lists[] = {
        @[@"nothing", @{}],
        @[@"good", LIST(@100000, @"NSKeyedArchiver", (@[@"$null", @"x"]), @{@"root": root})],
        @[@"another archiver", LIST(@100000, @"Other", (@[@"$null", @"x"]), @{@"root": root})],
        @[@"another version", LIST(@1, @"NSKeyedArchiver", (@[@"$null", @"x"]), @{@"root": root})],
        @[@"no root", LIST(@100000, @"NSKeyedArchiver", (@[@"$null", @"x"]), @{})],
        @[@"too few objects", LIST(@100000, @"NSKeyedArchiver", @[@"$null"], @{@"root": root})],
        @[@"objects no array", LIST(@100000, @"NSKeyedArchiver", @"x", @{@"root": root})],
        @[@"an object without a class", LIST(@100000, @"NSKeyedArchiver", (@[@"$null", @{@"a": @1}]), @{@"root": root})],
        @[@"a class that is its object", LIST(@100000, @"NSKeyedArchiver", (@[@"$null", @{@"$class": root}]), @{@"root": root})],
    };
    for (size_t i = 0; i < sizeof lists / sizeof *lists; i++) {
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:[lists[i] objectAtIndex:1] format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        error = nil;
        id read = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSString class] fromData:data error:&error];
        say(@"%@: %@ %@", [lists[i] objectAtIndex:0], read, wrong(error));
    }
    NSData *bad = [@"nonsense" dataUsingEncoding:NSUTF8StringEncoding];
    ASK([[[NSKeyedUnarchiver alloc] initForReadingFromData:bad error:&error] autorelease]);
    ASK([NSKeyedUnarchiver unarchivedObjectOfClass:[NSString class] fromData:[NSData data] error:&error]);
    TRY(say(@"%@", [NSKeyedUnarchiver unarchiveObjectWithData:bad]));
    SAYS("nothing: (null) NSCocoaErrorDomain 4864\ngood: x no error\nanother archiver: x no error\nanother version: (null) NSCocoaErrorDomain 4864\nno root: (null) NSCocoaErrorDomain 4865\ntoo few objects: (null) NSCocoaErrorDomain 4864\nobjects no array: (null) NSCocoaErrorDomain 4864\nan object without a class: (null) NSCocoaErrorDomain 4864\na class that is its object: (null) NSCocoaErrorDomain 4864\n(null) NSCocoaErrorDomain 4864\n(null) NSCocoaErrorDomain 4864\n(null)", told());
}
TEST(not_archived, "encodeWithCoder: of what cannot be") {
    TRY(archive([NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *variables) { return object != variables; }]));
    NSError *error = nil;
    ASK([NSKeyedArchiver archivedDataWithRootObject:[NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *variables) { return object != variables; }]
                              requiringSecureCoding:NO error:&error]);
    ASK([NSKeyedArchiver archivedDataWithRootObject:[NSSortDescriptor sortDescriptorWithKey:@"a" ascending:YES comparator:^(id a, id b) { return [a compare:b]; }]
                              requiringSecureCoding:NO error:&error]);
    struct Pair {
        int a, b;
    } pair = {1, 2};
    ASK([NSKeyedArchiver archivedDataWithRootObject:[NSValue valueWithBytes:&pair objCType:@encode(struct Pair)] requiringSecureCoding:NO error:&error]);
    SAYS("(null) NSCocoaErrorDomain 4866\n(null) NSCocoaErrorDomain 4866\n(null) NSCocoaErrorDomain 4866", told());
}
TEST(evaluation, "allowEvaluation") {
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"a == 1 AND b == 2"];
    NSData *data = archive(predicate);
    NSPredicate *read = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSPredicate class] fromData:data error:NULL];
    NSDictionary *object = @{@"a": @1, @"b": @2};
    say(@"%d", [read isEqual:predicate]);
    TRY(say(@"%d", [read evaluateWithObject:object]));
    [read allowEvaluation];
    TRY(say(@"%d", [read evaluateWithObject:object]));
    say(@"%d", [unarchive(data) evaluateWithObject:object]);
    NSSortDescriptor *order = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSSortDescriptor class] fromData:archive([NSSortDescriptor sortDescriptorWithKey:@"a" ascending:YES])
                                                                   error:NULL];
    TRY(say(@"%ld", (long)[order compareObject:object toObject:@{@"a": @2}]));
    [order allowEvaluation];
    TRY(say(@"%ld", (long)[order compareObject:object toObject:@{@"a": @2}]));
    SAYS("1\nNSInternalInconsistencyException\n1\n1\nNSInternalInconsistencyException\n-1", told());
}
TEST(transformers, "NSSecureUnarchiveFromDataTransformer") {
    for (NSString *name in @[NSKeyedUnarchiveFromDataTransformerName, NSSecureUnarchiveFromDataTransformerName]) {
        NSValueTransformer *transformer = [NSValueTransformer valueTransformerForName:name];
        say(@"%d %@", [[transformer class] allowsReverseTransformation], [transformer transformedValue:[transformer reverseTransformedValue:@[@1, @"a"]]]);
        TRY(say(@"%@", [transformer transformedValue:[NSData dataWithBytes:"a" length:1]]));
        TRY(say(@"%@", [transformer transformedValue:archive([NSIndexSet indexSetWithIndex:1])]));
    }
    SAYS("1 ( 1, a )\n(null)\n<NSIndexSet: PTR>[number of indexes: 1 (in 1 ranges), indexes: (1)]\n1 ( 1, a )\nNSInvalidUnarchiveOperationException\nNSInvalidUnarchiveOperationException", told());
}
