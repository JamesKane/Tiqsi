/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/exceptions.md §6 */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <signal.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#include "frames.h"

@interface TqtException : NSException
@end
@implementation TqtException
@end

/* What the functions below throw. */
static NSException *thrown;

static void prepare(void) {
    thrown = [TqtException exceptionWithName:@"TqtName" reason:@"a reason" userInfo:nil];
    cleaned = destroyed = 0;
}

static void raise_it(void) { [thrown raise]; }
static void throw_it(void) { @throw thrown; }
static void raise_through_c(void) { through_c(raise_it); }

TEST(fields, "+[NSException exceptionWithName:reason:userInfo:]") {
    NSException *exception = [NSException exceptionWithName:@"TqtName" reason:@"a reason" userInfo:nil];
    EXPECT_PTR([exception name], @"TqtName");
    EXPECT_PTR([exception reason], @"a reason");
    EXPECT_PTR([exception userInfo], NULL);
    EXPECT_PTR([exception copy], exception);
}

TEST(raised, "-[NSException raise]") {
    prepare();
    EXPECT_PTR(CAUGHT(raise_it()), thrown);
    EXPECT_PTR(CAUGHT(throw_it()), thrown);
}

TEST(by_type, "@catch (NSException *)") {
    prepare();
    int which = 0;
    @try {
        raise_it();
    } @catch (NSNumber *number) {
        which = 1;
    } @catch (NSException *exception) {
        which = 2;
    }
    EXPECT_INT(which, 2);
}

TEST(any_object, "@throw") {
    NSObject *object = [[[NSObject alloc] init] autorelease];
    EXPECT_PTR(CAUGHT(@throw object), object);
}

TEST(raised_again, "-[NSException raise]") {
    prepare();
    EXPECT_PTR(CAUGHT(@try { raise_it(); } @catch (NSException *exception) { [exception raise]; }), thrown);
    EXPECT_PTR(CAUGHT(@try { raise_it(); } @catch (NSException *exception) { @throw; }), thrown);
}

TEST(through_c_and_cpp, "-[NSException raise]") {
    prepare();
    EXPECT_PTR(CAUGHT(through_cpp(raise_through_c)), thrown);
    EXPECT_INT(cleaned, 1);
    EXPECT_INT(destroyed, 1);
}

TEST(caught_by_cpp_as_anything, "catch (...)") {
    prepare();
    EXPECT_INT(caught_by_cpp(raise_it), 2);
}

TEST(caught_by_cpp_and_rethrown, "catch (...)") {
    prepare();
    EXPECT_PTR(CAUGHT(rethrown_by_cpp(raise_it)), thrown);
}

TEST(caught_by_type_in_cpp, "catch (NSException *)") {
    prepare();
    EXPECT_PTR(caught_by_type(raise_it), thrown);
}

TEST(of_cpp_in_objc, "@catch (...)") {
    bool caught = false;
    @try {
        @try {
            throw_cpp();
        } @catch (NSException *exception) {
            EXPECT(false);
        }
    } @catch (...) {
        caught = true;
    }
    EXPECT(caught);
}

static void of_cpp_past_finally(void) {
    @try {
        throw_cpp();
    } @finally {
        cleaned++;
    }
}

TEST(of_cpp_past_finally, "@finally") {
    cleaned = 0;
    EXPECT_INT(caught_by_cpp(of_cpp_past_finally), 1);
    EXPECT_INT(cleaned, 1);
}

static void handler(NSException *exception) {
    if ([[exception name] length] == 7)
        write(STDOUT_FILENO, "handled", 7);
}

CHILD(ends_uncaught) {
    dup2(STDOUT_FILENO, STDERR_FILENO);
    signal(SIGABRT, SIG_DFL);
    if (argc > 0 && strcmp(argv[0], "handler") == 0)
        NSSetUncaughtExceptionHandler(handler);
    [[NSException exceptionWithName:@"TqtName" reason:@"why \u00e9\U0001F600" userInfo:nil] raise];
    return 0;
}

static void read_all(int descriptor, char *text, size_t size) {
    size_t length = 0;
    ssize_t count;
    while (length < size - 1 && (count = read(descriptor, text + length, size - 1 - length)) > 0)
        length += (size_t)count;
    text[length] = 0;
}

TEST(uncaught, "an exception that nothing catches") {
    char text[16384];
    tq_process child = tq_child("ends_uncaught", "plain", NULL);
    read_all(child.output, text, sizeof text);
    EXPECT_INT(tq_finish(&child), -1);
    tq_note("%s", text);
    EXPECT(strstr(text, "*** Terminating app due to uncaught exception 'TqtName', reason: "
                        "'why \xC3\xA9\xF0\x9F\x98\x80'") != NULL);
}

TEST(uncaught_with_a_handler, "NSSetUncaughtExceptionHandler") {
    char text[16384];
    tq_process child = tq_child("ends_uncaught", "handler", NULL);
    read_all(child.output, text, sizeof text);
    EXPECT_INT(tq_finish(&child), -1);
    tq_note("%s", text);
    const char *message = strstr(text, "*** Terminating app"), *handled = strstr(text, "handled");
    EXPECT(message && handled && message < handled);
}

TEST(call_stack, "-[NSException callStackSymbols]") {
    NSException *exception = [NSException exceptionWithName:@"n" reason:nil userInfo:nil];
    EXPECT_PTR([exception callStackReturnAddresses], NULL);
    EXPECT_PTR(CAUGHT([exception raise]), exception);
    EXPECT([[exception callStackReturnAddresses] count] > 0);
    EXPECT_UINT([[exception callStackSymbols] count], [[exception callStackReturnAddresses] count]);
}
