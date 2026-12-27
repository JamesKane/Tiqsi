/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSOBJCRUNTIME_H
#define FOUNDATION_NSOBJCRUNTIME_H

#include <limits.h>
#include <stdarg.h>
#include <objc/objc.h>
#include <objc/runtime.h>

#ifdef __APPLE__
#include <objc/NSObjCRuntime.h>
#else
typedef long NSInteger;
typedef unsigned long NSUInteger;
#define NSIntegerMax LONG_MAX
#define NSIntegerMin LONG_MIN
#define NSUIntegerMax ULONG_MAX
#endif

#ifdef __cplusplus
#define FOUNDATION_EXPORT extern "C" __attribute__((visibility("default")))
#else
#define FOUNDATION_EXPORT extern __attribute__((visibility("default")))
#endif

typedef enum __attribute__((enum_extensibility(open))) NSComparisonResult : NSInteger {
    NSOrderedAscending = -1,
    NSOrderedSame,
    NSOrderedDescending
} NSComparisonResult;

/* NS_ENUM(type, name) { … }, or NS_ENUM(type) { … } with no name. */
#if defined(__OBJC__) || defined(__APPLE__)
#define NS_ENUM_NAMED(type, name) enum name : type name; enum name : type
#else /* plain C has no declaration of an enumeration before its values */
#define NS_ENUM_NAMED(type, name) type name; enum : type
#endif
#define NS_ENUM_PLAIN(type) enum : type
#define NS_ENUM_CHOSEN(one, two, chosen, ...) chosen
#define NS_ENUM(...) NS_ENUM_CHOSEN(__VA_ARGS__, NS_ENUM_NAMED, NS_ENUM_PLAIN, )(__VA_ARGS__)
#if defined(__cplusplus) || !(defined(__OBJC__) || defined(__APPLE__))
#define NS_OPTIONS(type, name) type name; enum : type
#else
#define NS_OPTIONS(type, name) enum name : type name; enum name : type
#endif
#define NS_CLOSED_ENUM(type, name) NS_ENUM_NAMED(type, name)
#define NS_UNAVAILABLE __attribute__((unavailable))
#define NS_DESIGNATED_INITIALIZER __attribute__((objc_designated_initializer))

@class NSString, Protocol;

enum { NSNotFound = NSIntegerMax };

FOUNDATION_EXPORT const double NSFoundationVersionNumber;

FOUNDATION_EXPORT NSString *NSStringFromSelector(SEL aSelector);
FOUNDATION_EXPORT SEL NSSelectorFromString(NSString *aSelectorName);
FOUNDATION_EXPORT NSString *NSStringFromClass(Class aClass);
FOUNDATION_EXPORT Class NSClassFromString(NSString *aClassName);
FOUNDATION_EXPORT NSString *NSStringFromProtocol(Protocol *proto);
FOUNDATION_EXPORT Protocol *NSProtocolFromString(NSString *namestr);
FOUNDATION_EXPORT const char *NSGetSizeAndAlignment(const char *typePtr, NSUInteger *sizep, NSUInteger *alignp);

FOUNDATION_EXPORT void NSLog(NSString *format, ...) __attribute__((format(__NSString__, 1, 2)));
FOUNDATION_EXPORT void NSLogv(NSString *format, va_list args) __attribute__((format(__NSString__, 1, 0)));

typedef NSUInteger NSEnumerationOptions;
enum { NSEnumerationConcurrent = 1, NSEnumerationReverse = 2 };
typedef NSUInteger NSSortOptions;
enum { NSSortConcurrent = 1, NSSortStable = 16 };
typedef NSComparisonResult (^NSComparator)(id obj1, id obj2);

/* Before an @interface: the class can be used and subclassed outside its library. */
#define TQ_PUBLIC_CLASS __attribute__((visibility("default")))

/* Each argument is evaluated once. */
#ifndef MIN
#define MIN(A, B) __extension__({ __typeof__(A) tq_a = (A); __typeof__(B) tq_b = (B); tq_a < tq_b ? tq_a : tq_b; })
#endif
#ifndef MAX
#define MAX(A, B) __extension__({ __typeof__(A) tq_a = (A); __typeof__(B) tq_b = (B); tq_a < tq_b ? tq_b : tq_a; })
#endif
#ifndef ABS
#define ABS(A) __extension__({ __typeof__(A) tq_a = (A); tq_a < 0 ? -tq_a : tq_a; })
#endif

#endif
