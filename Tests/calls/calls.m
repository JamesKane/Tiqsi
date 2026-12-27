/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/forwarding.md. */
#include "../Fixtures/story.h"

#include <objc/runtime.h>

typedef struct { double x, y, z, w; } Four;
typedef struct { float a, b, c; } Floats;
typedef struct { int i; double d; } Mixed;
typedef struct { char c[3]; } Chars;
typedef struct { long long a, b, c; } Longs;

@interface Callee : NSObject
@end
@implementation Callee
- (Four)four:(Four)four times:(int)n and:(float)f { return (Four){four.x * n, four.y * f, four.z, four.w}; }
- (Floats)floats:(Floats)v { return (Floats){v.c, v.b, v.a}; }
- (Mixed)mixed:(Mixed)m plus:(float)f { return (Mixed){m.i + 1, m.d + (double)f}; }
- (Chars)chars:(Chars)c { return (Chars){{c.c[2], c.c[1], c.c[0]}}; }
- (Longs)longs:(Longs)v and:(double)d { return (Longs){v.a + 1, v.b + (long long)d, v.c}; }
- (signed char)small:(signed char)c short:(short)s flag:(BOOL)b { return b ? (signed char)(c + s) : 0; }
- (unsigned char)byte { return 200; }
- (float)single:(float)f { return f / 2; }
- (long double)wide:(long double)d { return d * 2; }
- (long long)many:(int)a b:(int)b c:(int)c d:(int)d e:(int)e f:(int)f g:(char)g h:(short)h i:(double)i j:(double)j k:(double)k l:(double)l m:(double)m n:(double)n o:(double)o p:(double)p q:(double)q r:(float)r s:(long long)s {
    return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7 + h * 8 + (long long)(i + j + k + l + m + n + o + p * 2 + q * 3 + (double)r * 4) + s;
}
- (NSString *)join:(NSString *)a with:(NSString *)b { return [a stringByAppendingString:b]; }
- (const char *)text:(const char *)text { return text + 1; }
- (NSString *)class:(Class)class selector:(SEL)selector { return [NSString stringWithFormat:@"%@ %@", class, NSStringFromSelector(selector)]; }
- (void)raises { [NSException raise:@"Mine" format:@"on purpose"]; }
- (void)nothing {}
@end

/* Sends on every message that it does not know. */
@interface Forwarder : NSObject {
@public
    Callee *callee;
    NSMutableArray *seen;
}
@end
@implementation Forwarder
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    NSMethodSignature *own = [super methodSignatureForSelector:selector];
    return own ? own : [callee methodSignatureForSelector:selector];
}
- (void)forwardInvocation:(NSInvocation *)invocation {
    [seen addObject:NSStringFromSelector([invocation selector])];
    [invocation invokeWithTarget:callee];
}
- (void)dealloc {
    [callee release];
    [seen release];
    [super dealloc];
}
@end

static void use_all(Callee *callee) {
    Four four = [callee four:(Four){1, 2, 3, 4} times:3 and:0.5f];
    say(@"%g %g %g %g", four.x, four.y, four.z, four.w);
    Floats floats = [callee floats:(Floats){1, 2, 3}];
    say(@"%g %g %g", (double)floats.a, (double)floats.b, (double)floats.c);
    Mixed mixed = [callee mixed:(Mixed){4, 2.5} plus:0.25f];
    say(@"%d %g", mixed.i, mixed.d);
    Chars chars = [callee chars:(Chars){{'a', 'b', 'c'}}];
    say(@"%.3s", chars.c);
    Longs longs = [callee longs:(Longs){1, 2, 3} and:7];
    say(@"%lld %lld %lld", longs.a, longs.b, longs.c);
    say(@"%d %d %d", [callee small:-5 short:-32 flag:YES], [callee byte], [callee single:5] == 2.5f);
    say(@"%d", [callee wide:1.25L] == 2.5L);
    say(@"%lld", [callee many:1 b:2 c:3 d:4 e:5 f:6 g:7 h:8 i:1 j:2 k:3 l:4 m:5 n:6 o:7 p:8 q:9 r:1.5f s:1LL << 40]);
    say(@"%@ %s %@", [callee join:@"a" with:@"b"], [callee text:"xyz"], [callee class:[NSString class] selector:@selector(count)]);
    [callee nothing];
    TRY([callee raises]);
}

TEST(forwarded, "-[NSObject forwardInvocation:]") {
    Callee *callee = [[[Callee alloc] init] autorelease];
    use_all(callee);
    NSString *direct = told();
    Forwarder *forwarder = [[[Forwarder alloc] init] autorelease];
    forwarder->callee = [callee retain];
    forwarder->seen = [[NSMutableArray alloc] init];
    use_all((Callee *)forwarder);
    EXPECT_CSTR([told() UTF8String], [direct UTF8String]);
    EXPECT_UINT([forwarder->seen count], 15);
    SAYS("3 1 3 4\n3 2 1\n5 2.75\ncba\n2 9 3\n-37 200 1\n1\n1099511628057\nab yz NSString count\nMine: on purpose", direct);
    TRY([(id)forwarder count]);
    SAYS("NSInvalidArgumentException: -[Forwarder count]: unrecognized selector sent to instance PTR", told());
}

static NSInvocation *invocation_of(id target, SEL selector) {
    NSInvocation *made = [NSInvocation invocationWithMethodSignature:[target methodSignatureForSelector:selector]];
    [made setTarget:target];
    [made setSelector:selector];
    return made;
}

TEST(invoked, "-[NSInvocation invoke]") {
    Callee *callee = [[[Callee alloc] init] autorelease];
    NSInvocation *call = invocation_of(callee, @selector(four:times:and:));
    Four four = {1, 2, 3, 4}, answer = {0};
    int times = 2;
    float by = 0.25f;
    [call setArgument:&four atIndex:2];
    [call setArgument:&times atIndex:3];
    [call setArgument:&by atIndex:4];
    [call invoke];
    [call getReturnValue:&answer];
    say(@"%g %g %g %g", answer.x, answer.y, answer.z, answer.w);
    int read = 0;
    void *volatile nowhere = NULL;
    NSMethodSignature *volatile nothing = nil;
    [call getArgument:&read atIndex:3];
    id target = nil;
    [call getArgument:&target atIndex:0];
    say(@"%d %d %@", read, target == callee, NSStringFromSelector([call selector]));
    TRY([call getArgument:&read atIndex:5]);
    TRY([call setArgument:nowhere atIndex:2]);
    TRY([NSInvocation invocationWithMethodSignature:nothing]);

    call = invocation_of(callee, @selector(floats:));
    Floats floats = {5, 6, 7};
    [call setArgument:&floats atIndex:2];
    [call invoke];
    [call getReturnValue:&floats];
    say(@"%g %g %g", (double)floats.a, (double)floats.b, (double)floats.c);

    call = invocation_of(callee, @selector(byte));
    [call invoke];
    unsigned char byte = 0;
    [call getReturnValue:&byte];
    byte = (unsigned char)(byte + 1);
    unsigned char other = 7;
    [call setReturnValue:&other];
    [call setTarget:nil];
    [call invoke];
    [call getReturnValue:&other];
    say(@"%d %d", byte, other);

    call = invocation_of(callee, @selector(raises));
    TRY([call invoke]);
    SAYS("2 0.5 3 4\n2 1 four:times:and:\nNSInvalidArgumentException: -[NSInvocation getArgument:atIndex:]: index (5) out of bounds [-1, 4]\nNSInvalidArgumentException: -[NSInvocation setArgument:atIndex:]: NULL address argument\nNSInvalidArgumentException: +[NSInvocation _invocationWithMethodSignature:frame:]: method signature argument cannot be nil\n7 6 5\n201 7\nMine: on purpose", told());
}

TEST(retained, "-[NSInvocation retainArguments]") {
    Callee *callee = [[[Callee alloc] init] autorelease];
    NSInvocation *call = invocation_of(callee, @selector(join:with:));
    NSMutableString *text = [NSMutableString stringWithString:@"before"];
    NSObject *later = [[[NSObject alloc] init] autorelease];
    [call setArgument:&text atIndex:2];
    EXPECT(![call argumentsRetained]);
    [call retainArguments];
    EXPECT([call argumentsRetained]);
    [call setArgument:&later atIndex:3];
    EXPECT_UINT([later retainCount], 2);
    [text setString:@"after"];
    id held = nil;
    [call getArgument:&held atIndex:2];
    call = invocation_of(callee, @selector(text:));
    char bytes[] = "abc";
    const char *pointer = bytes;
    [call setArgument:&pointer atIndex:2];
    [call retainArguments];
    bytes[0] = bytes[1] = 'z';
    [call invoke];
    const char *answer = NULL;
    [call getReturnValue:&answer];
    say(@"%s", answer);
    SAYS("bc", told());
}

TEST(signatures, "+[NSMethodSignature signatureWithObjCTypes:]") {
    static const char *const types[] = {"v@:", "@24@0:8@16", "{Four=dddd}@:{Four=dddd}if", "Vv@:r*n^i", "v@:cCsSiIqQfdB", "q@:@?", "v", "v@:[4i]^{Node=i}#"};
    for (size_t i = 0; i < sizeof types / sizeof *types; i++) {
        NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:types[i]];
        NSMutableString *all = [NSMutableString string];
        for (NSUInteger k = 0; k < [signature numberOfArguments]; k++)
            [all appendFormat:@" %s", [signature getArgumentTypeAtIndex:k]];
        say(@"%lu%@ > %s %lu %d", (unsigned long)[signature numberOfArguments], all, [signature methodReturnType], (unsigned long)[signature methodReturnLength],
            [signature isOneway]);
    }
    EXPECT_PTR([NSMethodSignature signatureWithObjCTypes:""], NULL);
    EXPECT([[NSMethodSignature signatureWithObjCTypes:"v@:"] isEqual:[NSMethodSignature signatureWithObjCTypes:"v16@0:8"]]);
    TRY([[NSMethodSignature signatureWithObjCTypes:"v@:"] getArgumentTypeAtIndex:3]);
    EXPECT_PTR([Callee instanceMethodSignatureForSelector:@selector(count)], NULL);
    EXPECT_UINT([[Callee instanceMethodSignatureForSelector:@selector(join:with:)] numberOfArguments], 4);
    EXPECT_UINT([[Callee methodSignatureForSelector:@selector(alloc)] numberOfArguments], 2);
    SAYS("2 @ : > v 0 0\n3 @ : @ > @ 8 0\n5 @ : {Four=dddd} i f > {Four=dddd} 32 0\n4 @ : r* n^i > Vv 0 1\n13 @ : c C s S i I q Q f d B > v 0 0\n3 @ : @? > q 8 0\n0 > v 0 0\n5 @ : [4i] ^{Node=i} # > v 0 0\nNSInvalidArgumentException: -[NSMethodSignature getArgumentTypeAtIndex:]: index (3) out of bounds [0, 1]", told());
}

@interface Elsewhere : NSObject {
@public
    id other;
}
@end
@implementation Elsewhere
- (id)forwardingTargetForSelector:(SEL)selector { return sel_isEqual(selector, @selector(nothing)) ? nil : other; }
@end

TEST(targets, "-[NSObject forwardingTargetForSelector:]") {
    Elsewhere *object = [[[Elsewhere alloc] init] autorelease];
    object->other = [[[Callee alloc] init] autorelease];
    Four four = [(Callee *)object four:(Four){1, 2, 3, 4} times:3 and:0.5f];
    say(@"%g %g %g %g %lld", four.x, four.y, four.z, four.w,
        [(Callee *)object many:1 b:2 c:3 d:4 e:5 f:6 g:7 h:8 i:1 j:2 k:3 l:4 m:5 n:6 o:7 p:8 q:9 r:1.5f s:10]);
    TRY([(Callee *)object nothing]);
    object->other = object;
    TRY([(Callee *)object byte]);
    TRY([(id)[Elsewhere class] performSelector:@selector(count)]);
    TRY([object doesNotRecognizeSelector:@selector(byte)]);
    SAYS("3 1 3 4 291\nNSInvalidArgumentException: -[Elsewhere nothing]: unrecognized selector sent to instance PTR\nNSInvalidArgumentException: -[Elsewhere byte]: unrecognized selector sent to instance PTR\nNSInvalidArgumentException: +[Elsewhere count]: unrecognized selector sent to class PTR\nNSInvalidArgumentException: -[Elsewhere byte]: unrecognized selector sent to instance PTR", told());
}

@interface Stand : NSProxy {
@public
    id other;
}
@end
@implementation Stand
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector { return [other methodSignatureForSelector:selector]; }
- (void)forwardInvocation:(NSInvocation *)invocation { [invocation invokeWithTarget:other]; }
@end
@interface Bare : NSProxy
@end
@implementation Bare
@end

TEST(proxies, "NSProxy") {
    Stand *stand = [Stand alloc];
    stand->other = @"hello";
    NSString *text = (NSString *)stand;
    say(@"%lu %@ %@", (unsigned long)[text length], [text stringByAppendingString:@"!"], NSStringFromClass([stand class]));
    say(@"%d %d %d %d", [stand isProxy], [text isKindOfClass:[NSString class]], [text respondsToSelector:@selector(length)], [stand isEqual:@"hello"]);
    say(@"%@", [stand description]);
    [stand release];
    Bare *bare = [Bare alloc];
    NSInvocation *volatile nothing = nil;
    TRY([(id)bare count]);
    TRY([bare forwardInvocation:nothing]);
    [bare release];
    SAYS("5 hello! Stand\n1 1 1 0\n<Stand: PTR>\nNSInvalidArgumentException: *** -[NSProxy methodSignatureForSelector:] called!\nNSInvalidArgumentException: *** -[NSProxy forwardInvocation:] called!", told());
}

TEST(timers, "+[NSTimer timerWithTimeInterval:invocation:repeats:]") {
    NSMutableArray *list = [NSMutableArray array];
    NSInvocation *call = invocation_of(list, @selector(addObject:));
    id one = @1;
    [call setArgument:&one atIndex:2];
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0 invocation:call repeats:NO];
    EXPECT([call argumentsRetained]);
    EXPECT_PTR([timer userInfo], NULL);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, false);
    EXPECT_UINT([list count], 1);
    EXPECT(![timer isValid]);
}
