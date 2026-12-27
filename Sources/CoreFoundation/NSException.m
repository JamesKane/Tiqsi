/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/exceptions.md */
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSValue.h>

#include <dlfcn.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unwind.h>

#include "TqInternal.h"
#include "TqRuntime.h"

NSExceptionName const NSInternalInconsistencyException = @"NSInternalInconsistencyException";
NSExceptionName const NSGenericException = @"NSGenericException";
NSExceptionName const NSRangeException = @"NSRangeException";
NSExceptionName const NSInvalidArgumentException = @"NSInvalidArgumentException";
NSExceptionName const NSMallocException = @"NSMallocException";
NSExceptionName const NSObjectNotAvailableException = @"NSObjectNotAvailableException";
NSExceptionName const NSObjectInaccessibleException = @"NSObjectInaccessibleException";
NSExceptionName const NSParseErrorException = @"NSParseErrorException";
NSExceptionName const NSDestinationInvalidException = @"NSDestinationInvalidException";
const CFStringRef TqInvalidArgument = CFSTR("NSInvalidArgumentException");
const CFStringRef TqRangeException = CFSTR("NSRangeException");

/* The return addresses of a stack. */
enum { TqStackDepth = 128 };

typedef struct {
    int count;
    void *addresses[];
} TqStack;

typedef struct {
    int count, left_out;
    void *addresses[TqStackDepth];
} TqWalk;

static _Unwind_Reason_Code visit(struct _Unwind_Context *context, void *data) {
    TqWalk *walk = data;
    if (walk->left_out-- > 0)
        return _URC_NO_REASON;
    void *address = (void *)_Unwind_GetIP(context);
    if (!address || walk->count == TqStackDepth)
        return _URC_END_OF_STACK;
    walk->addresses[walk->count++] = address;
    return _URC_NO_REASON;
}

/* Without this function's own frame. */
__attribute__((noinline)) static TqStack *copy_stack(void) {
    TqWalk walk = {.count = 0, .left_out = 1};
    _Unwind_Backtrace(visit, &walk);
    size_t size = (size_t)walk.count * sizeof(void *);
    TqStack *stack = malloc(sizeof *stack + size);
    if (stack) {
        stack->count = walk.count;
        memcpy(stack->addresses, walk.addresses, size);
    }
    return stack;
}

static void describe_frame(const TqStack *stack, int i, char *line, size_t size) {
    Dl_info info;
    if (dladdr(stack->addresses[i], &info) && info.dli_sname)
        snprintf(line, size, "%-3d %p %s + %td", i, stack->addresses[i], info.dli_sname,
                 (char *)stack->addresses[i] - (char *)info.dli_saddr);
    else
        snprintf(line, size, "%-3d %p", i, stack->addresses[i]);
}

@implementation NSException {
    NSExceptionName name;
    NSString *reason;
    NSDictionary *userInfo;
    TqStack *stack;
}

@synthesize name, reason, userInfo;

+ (NSException *)exceptionWithName:(NSExceptionName)aName
                            reason:(NSString *)aReason
                          userInfo:(NSDictionary *)aUserInfo {
    return [[[self alloc] initWithName:aName reason:aReason userInfo:aUserInfo] autorelease];
}

- (instancetype)initWithName:(NSExceptionName)aName
                      reason:(NSString *)aReason
                    userInfo:(NSDictionary *)aUserInfo {
    self = [super init];
    if (self) {
        name = [aName copy];
        reason = [aReason copy];
        userInfo = [aUserInfo copy];
    }
    return self;
}

+ (void)raise:(NSExceptionName)aName format:(NSString *)format, ... {
    va_list arguments;
    va_start(arguments, format);
    [self raise:aName format:format arguments:arguments];
    va_end(arguments);
}

+ (void)raise:(NSExceptionName)aName format:(NSString *)format arguments:(va_list)arguments {
    NSString *text = [[[NSString alloc] initWithFormat:format arguments:arguments] autorelease];
    [[self exceptionWithName:aName reason:text userInfo:nil] raise];
}

- (NSString *)description {
    return reason ? reason : name;
}

- (BOOL)isEqual:(id)object {
    if (self == object)
        return YES;
    if (![object isKindOfClass:[NSException class]])
        return NO;
    NSException *other = object;
#define SAME(FIELD) (FIELD == other->FIELD || [(id)FIELD isEqual:(id)other->FIELD])
    return SAME(name) && SAME(reason) && SAME(userInfo);
#undef SAME
}

- (NSUInteger)hash {
    return [name hash];
}

- (void)dealloc {
    [name release];
    [reason release];
    [userInfo release];
    free(stack);
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}

/* The stack is that of the first throw. */
- (void)tq_noteStack {
    if (!stack)
        stack = copy_stack();
}

- (const TqStack *)tq_stack {
    return stack;
}

/* nil before it is thrown. */
- (NSArray *)callStackReturnAddresses {
    NSMutableArray *result = stack ? [NSMutableArray array] : nil;
    for (int i = 0; stack && i < stack->count; i++)
        [result addObject:[NSNumber numberWithUnsignedLong:(uintptr_t)stack->addresses[i]]];
    return result;
}
- (NSArray *)callStackSymbols {
    NSMutableArray *result = stack ? [NSMutableArray array] : nil;
    for (int i = 0; stack && i < stack->count; i++) {
        char line[512];
        describe_frame(stack, i, line, sizeof line);
        NSString *text = [NSString stringWithUTF8String:line];
        [result addObject:text ? text : @"?"];
    }
    return result;
}

- (void)raise {
    [self tq_noteStack];
    @throw self;
}

@end

void TqRaise(CFStringRef name, const char *format, ...) {
    char text[1024];
    va_list arguments;
    va_start(arguments, format);
    int length = vsnprintf(text, sizeof text, format, arguments);
    va_end(arguments);
    if (length < 0)
        length = 0;
    if ((size_t)length >= sizeof text)
        length = sizeof text - 1;
    CFStringRef reason = TqStringCreateASCII(text, (size_t)length);
    NSException *exception = [NSException exceptionWithName:(NSExceptionName)name
                                                     reason:(NSString *)reason
                                                   userInfo:nil];
    CFRelease(reason);
    [exception raise];
    __builtin_unreachable();
}

/* ---- One that nothing catches (docs/lld/exceptions.md §4) */

static bool is_exception(id object) {
    for (Class class = object_getClass(object); class; class = class_getSuperclass(class))
        if (class == [NSException class])
            return true;
    return false;
}

/* In UTF-8. Half of a pair that has no other half is written as U+FFFD. */
static void write_string(NSString *string, FILE *file) {
    if (!string) {
        fputs("(null)", file);
        return;
    }
    NSUInteger length = [string length];
    for (NSUInteger i = 0; i < length; i++) {
        uint32_t c = [string characterAtIndex:i];
        if (c >= 0xD800 && c < 0xE000) {
            uint32_t low = c < 0xDC00 && i + 1 < length ? [string characterAtIndex:i + 1] : 0;
            if (low >= 0xDC00 && low < 0xE000) {
                c = 0x10000 + ((c - 0xD800) << 10) + (low - 0xDC00);
                i++;
            } else {
                c = 0xFFFD;
            }
        }
        if (c < 0x80) {
            fputc((int)c, file);
        } else if (c < 0x800) {
            fprintf(file, "%c%c", 0xC0 | c >> 6, 0x80 | (c & 0x3F));
        } else if (c < 0x10000) {
            fprintf(file, "%c%c%c", 0xE0 | c >> 12, 0x80 | (c >> 6 & 0x3F), 0x80 | (c & 0x3F));
        } else {
            fprintf(file, "%c%c%c%c", 0xF0 | c >> 18, 0x80 | (c >> 12 & 0x3F), 0x80 | (c >> 6 & 0x3F),
                    0x80 | (c & 0x3F));
        }
    }
}

static void write_stack(const TqStack *stack, FILE *file) {
    fputs("*** First throw call stack:\n(\n", file);
    for (int i = 0; i < stack->count; i++) {
        char line[512];
        describe_frame(stack, i, line, sizeof line);
        fprintf(file, "\t%s\n", line);
    }
    fputs(")\n", file);
}

static NSUncaughtExceptionHandler *programs_handler;

NSUncaughtExceptionHandler *NSGetUncaughtExceptionHandler(void) { return __atomic_load_n(&programs_handler, __ATOMIC_ACQUIRE); }

void NSSetUncaughtExceptionHandler(NSUncaughtExceptionHandler *handler) {
    __atomic_store_n(&programs_handler, handler, __ATOMIC_RELEASE);
}

static void uncaught(id object) {
    if (!is_exception(object)) {
        fprintf(stderr, "*** Terminating app due to uncaught exception of class '%s'\n", object_getClassName(object));
        abort();
    }
    NSException *exception = object;
    fputs("*** Terminating app due to uncaught exception '", stderr);
    write_string([exception name], stderr);
    fputs("', reason: '", stderr);
    write_string([exception reason], stderr);
    fputs("'\n", stderr);
    if ([exception tq_stack])
        write_stack([exception tq_stack], stderr);
    NSUncaughtExceptionHandler *handler = __atomic_load_n(&programs_handler, __ATOMIC_ACQUIRE);
    if (handler)
        handler(exception);
    abort();
}

#ifdef __APPLE__
/* For an @throw that is not by raise. The other runtime has no such hook. */
static id before_throw(id object) {
    if (is_exception(object))
        [(NSException *)object tq_noteStack];
    return object;
}
#endif

static _Noreturn void mutated(id collection) {
    TqRaise((CFStringRef)NSGenericException, "*** Collection <%s: %p> was mutated while being enumerated.",
            object_getClassName(collection), (void *)collection);
}
#ifndef __APPLE__
/* The runtime's own is weak and ends the program. */
TQ_SHARED void objc_enumerationMutation(id collection) { mutated(collection); }
#endif

void TqSetExceptionHooks(void) {
    objc_setUncaughtExceptionHandler(uncaught);
#ifdef __APPLE__
    objc_setExceptionPreprocessor(before_throw);
    objc_setEnumerationMutationHandler(mutated);
#endif
}
