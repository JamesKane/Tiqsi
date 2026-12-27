/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSString.h>
#import <Foundation/NSThread.h>

NSString *const NSAssertionHandlerKey = @"NSAssertionHandler";

@implementation NSAssertionHandler

/* The thread's own. A program puts one of its class into the dictionary. */
+ (NSAssertionHandler *)currentHandler {
    NSMutableDictionary *dictionary = [[NSThread currentThread] threadDictionary];
    NSAssertionHandler *handler = [dictionary objectForKey:NSAssertionHandlerKey];
    if (!handler) {
        handler = [[[NSAssertionHandler alloc] init] autorelease];
        [dictionary setObject:handler forKey:NSAssertionHandlerKey];
    }
    return handler;
}

/* The text is the exception's reason, and where it was goes to the log. */
static _Noreturn void fail(NSString *place, NSString *file, NSInteger line, NSString *format, va_list arguments) {
    NSLog(@"*** Assertion failure in %@, %@:%ld", place, file, (long)line);
    NSString *reason = format ? [[[NSString alloc] initWithFormat:format arguments:arguments] autorelease] : @"";
    [[NSException exceptionWithName:NSInternalInconsistencyException reason:reason userInfo:nil] raise];
    __builtin_unreachable();
}
- (void)handleFailureInMethod:(SEL)selector object:(id)object file:(NSString *)file lineNumber:(NSInteger)line
                  description:(NSString *)format, ... {
    va_list arguments;
    va_start(arguments, format);
    fail([NSString stringWithFormat:@"%c[%s %s]", class_isMetaClass(object_getClass(object)) ? '+' : '-',
             class_isMetaClass(object_getClass(object)) ? class_getName((Class)object) : object_getClassName(object),
             sel_getName(selector)], file, line, format, arguments);
}
- (void)handleFailureInFunction:(NSString *)function file:(NSString *)file lineNumber:(NSInteger)line
                    description:(NSString *)format, ... {
    va_list arguments;
    va_start(arguments, format);
    fail(function, file, line, format, arguments);
}

@end
