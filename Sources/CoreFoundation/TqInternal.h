/* SPDX-License-Identifier: BSD-2-Clause */
/* What the files of the CoreFoundation library use of each other. */
#ifndef TQ_INTERNAL_H
#define TQ_INTERNAL_H

#include <CoreFoundation/CoreFoundation.h>
#ifdef __OBJC__
#import <Foundation/NSObject.h>
#endif

enum {
    TqTypeObject = 1, /* an object whose class stands for no CoreFoundation type */
    TqTypeString,
    TqTypeAllocator,
    TqTypeNull,
    TqTypeBoolean,
    TqTypeNumber,
    TqTypeData,
    TqTypeDate,
    TqTypeCharacterSet,
    TqTypeUUID,
    TqTypeArray,
    TqTypeDictionary,
    TqTypeSet,
    TqTypeBag,
    TqTypeError,
    TqTypeAttributedString,
    TqTypeNotificationCenter,
    TqTypeRunLoop,
    TqTypeRunLoopSource,
    TqTypeRunLoopObserver,
    TqTypeRunLoopTimer,
    TqTypeFileDescriptor,
    TqTypeReadStream,
    TqTypeWriteStream,
    TqTypeURL,
    TqTypeArchiveReference,
    TqTypeBundle,
    TqTypePlugIn,
    TqTypeLocale,
    TqTypeTimeZone,
    TqTypeCalendar,
    TqTypeStringTokenizer,
    TqTypeMessagePort,
    TqTypeMachPort,
    TqTypeUserNotification,
    TqTypeDateFormatter,
    TqTypeEndOfOurs,
    TqTypeFirstOfKits = 256,
    TqTypeEnd = 1 << 16,
};

/* What the Foundation library may use too. */
#define TQ_SHARED __attribute__((visibility("default")))

/* The center of other processes' notices (docs/lld/by-name.md §2): 0 is Darwin's, 1 the distributed one. What is posted stays
   in this process. */
CFNotificationCenterRef TqCenterOfItsOwn(int which);
CFNotificationCenterRef CFNotificationCenterGetDistributedCenter(void);
#ifdef __OBJC__
/* The one object of a class of notification centers that stands for a center. */
TQ_SHARED id TqCenterOver(Class class, CFNotificationCenterRef center);
#endif

/* How each object that we make begins (docs/lld/instances.md §1). */
typedef struct {
    void *isa;
    uint64_t info; /* bits 0-15 the type, bit 16 as below, 32-63 the type's own */
} TqInstance;

enum { TqInstanceHasAllocator = 1 << 16 };

/* Zeroed memory of size bytes, TqInstance included, with a count of one. NULL if there is none. */
void *TqCreate(CFAllocatorRef allocator, void *class, CFTypeID type, size_t size);
/* The end of dealloc in a concrete class, in the place of [super dealloc]. */
void TqDestroy(void *object);

/* What an object holds. NULL is the default allocator. */
void *TqAllocate(CFAllocatorRef allocator, size_t size);
void TqDeallocate(CFAllocatorRef allocator, void *memory);
/* Of an object that TqCreate may have made. */
CFAllocatorRef TqAllocatorOf(const void *object);
/* One of ours, which need not be remembered. */
bool TqAllocatorIsStatic(CFAllocatorRef allocator);

void *TqAllocatorInfo(CFAllocatorRef allocator);

/* The name of a type, such as CFString, or NULL. */
const char *TqTypeName(CFTypeID type);
const char *TqKitTypeName(CFTypeID type);

/* Raises an NSException of this name. The text is ASCII. */
TQ_SHARED _Noreturn void TqRaise(CFStringRef name, const char *format, ...) __attribute__((format(printf, 2, 3)));
TQ_SHARED extern const CFStringRef TqInvalidArgument; /* NSInvalidArgumentException */
TQ_SHARED extern const CFStringRef TqRangeException;  /* NSRangeException */

/* A string of ASCII characters. The caller releases it. */
CFStringRef TqStringCreateASCII(const char *characters, size_t length);

/* The characters of a string that is an instance of one of our concrete classes. */
typedef struct {
    CFIndex length;
    const uint8_t *bytes;  /* ASCII, or NULL if the string is in units */
    const UniChar *units;
    uint8_t unpacked[8];   /* where bytes points for a packed string */
} TqCharacters;

/* The bytes of data, and a zero after them, in an object that the caller releases. */
CFTypeRef TqBytesCreate(CFAllocatorRef allocator, const void *bytes, CFIndex length);
/* The same in an autoreleased object. It returns the bytes, which malloc allocated and which it takes. */
void *TqAutoreleasedBytes(void *bytes);

/* False if the string's class is not one of ours; then it is reached by its methods
   (docs/designs/libraries.md §4). The result points into characters: do not copy it. */
bool TqStringGetCharacters(CFTypeRef string, TqCharacters *characters);

static inline UniChar TqCharacterAt(const TqCharacters *characters, CFIndex index) {
    return characters->bytes ? characters->bytes[index] : characters->units[index];
}

/* The messages that stand for functions, for an object whose class is not ours. */
CFTypeID TqSendTypeID(CFTypeRef object);
bool TqSendIsEqual(CFTypeRef a, CFTypeRef b);
CFHashCode TqSendHash(CFTypeRef object);
CFIndex TqSendRetainCount(CFTypeRef object);
CFIndex TqSendLength(CFTypeRef string);
UniChar TqSendCharacterAtIndex(CFTypeRef string, CFIndex index);

/* The hooks of the runtime (docs/lld/nsobject.md §5). Called before any code of a program can run. */
void TqSetRuntimeHooks(void);
void TqSetExceptionHooks(void);
void TqSetForwarding(void);
void TqCompleteBlocks(void);

#ifdef __OBJC__
/* The type that an object's class stands for. */
@interface NSObject (TqBridge)
- (CFTypeID)tq_typeID;
@end
#endif

/* 0 to 9 for a decimal digit of any script, or -1. */
TQ_SHARED int TqDigitOf(uint32_t character);
/* What strtod gives in the C locale. */
TQ_SHARED double TqRealFrom(const char *text);

/* Ends the process with a message. For what cannot be reported in another way. */
TQ_SHARED _Noreturn void TqFail(const char *format, ...) __attribute__((format(printf, 1, 2)));

#endif
