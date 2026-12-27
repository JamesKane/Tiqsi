/* SPDX-License-Identifier: BSD-2-Clause */
/* Plug-ins and their factories (docs/lld/bundles.md §6). */
#include <CoreFoundation/CFPlugIn.h>
#include <pthread.h>
#include <stdlib.h>

#include "TqInternal.h"

const CFStringRef kCFPlugInDynamicRegistrationKey = CFSTR("CFPlugInDynamicRegistration");
const CFStringRef kCFPlugInDynamicRegisterFunctionKey = CFSTR("CFPlugInDynamicRegisterFunction");
const CFStringRef kCFPlugInUnloadFunctionKey = CFSTR("CFPlugInUnloadFunction");
const CFStringRef kCFPlugInFactoriesKey = CFSTR("CFPlugInFactories");
const CFStringRef kCFPlugInTypesKey = CFSTR("CFPlugInTypes");

typedef struct Factory {
    struct Factory *next;
    CFUUIDRef number;
    CFPlugInFactoryFunction function; /* found when it is first wanted, if it has a name */
    CFStringRef name;
    CFPlugInRef plug_in; /* held */
    CFMutableArrayRef types;
    CFIndex instances;
} Factory;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static Factory *factories;

/* Under the lock. */
static Factory *find(CFUUIDRef number, bool make) {
    for (Factory *each = factories; each; each = each->next)
        if (CFEqual(each->number, number))
            return each;
    Factory *new = make ? calloc(1, sizeof *new) : NULL;
    if (!new)
        return NULL;
    new->number = CFRetain(number);
    new->types = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    new->next = factories;
    return factories = new;
}

static bool add(CFUUIDRef number, CFPlugInFactoryFunction function, CFPlugInRef plug_in, CFStringRef name) {
    if (!number || (!function && !(plug_in && name)))
        return false;
    pthread_mutex_lock(&lock);
    Factory *factory = find(number, true);
    bool free = factory && !factory->function && !factory->name;
    if (free) {
        factory->function = function;
        factory->plug_in = plug_in ? (CFPlugInRef)CFRetain(plug_in) : NULL;
        factory->name = name ? CFStringCreateCopy(NULL, name) : NULL;
    }
    pthread_mutex_unlock(&lock);
    return free;
}
Boolean CFPlugInRegisterFactoryFunction(CFUUIDRef number, CFPlugInFactoryFunction function) { return add(number, function, NULL, NULL); }
Boolean CFPlugInRegisterFactoryFunctionByName(CFUUIDRef number, CFPlugInRef plug_in, CFStringRef name) { return add(number, NULL, plug_in, name); }

Boolean CFPlugInUnregisterFactory(CFUUIDRef number) {
    pthread_mutex_lock(&lock);
    Factory **at = &factories;
    while (*at && !CFEqual((*at)->number, number))
        at = &(*at)->next;
    Factory *gone = *at;
    if (gone)
        *at = gone->next;
    pthread_mutex_unlock(&lock);
    if (!gone)
        return false;
    CFRelease(gone->number);
    CFRelease(gone->types);
    if (gone->name)
        CFRelease(gone->name);
    if (gone->plug_in)
        CFRelease(gone->plug_in);
    free(gone);
    return true;
}
static bool change_type(CFUUIDRef number, CFUUIDRef type, bool adds) {
    pthread_mutex_lock(&lock);
    Factory *factory = find(number, false);
    CFIndex at = factory ? CFArrayGetFirstIndexOfValue(factory->types, CFRangeMake(0, CFArrayGetCount(factory->types)), type) : kCFNotFound;
    bool changes = factory && (at == kCFNotFound) == adds;
    if (changes && adds)
        CFArrayAppendValue(factory->types, type);
    else if (changes)
        CFArrayRemoveValueAtIndex(factory->types, at);
    pthread_mutex_unlock(&lock);
    return changes;
}
Boolean CFPlugInRegisterPlugInType(CFUUIDRef number, CFUUIDRef type) { return change_type(number, type, true); }
Boolean CFPlugInUnregisterPlugInType(CFUUIDRef number, CFUUIDRef type) { return change_type(number, type, false); }

/* ---- Plug-ins */

CFTypeID CFPlugInGetTypeID(void) { return TqTypePlugIn; }
CFBundleRef CFPlugInGetBundle(CFPlugInRef plug_in) { return plug_in; }

static CFUUIDRef number_from(CFTypeRef text) {
    return text && CFGetTypeID(text) == CFStringGetTypeID() ? CFUUIDCreateFromString(NULL, text) : NULL;
}
static void add_factory(const void *key, const void *value, void *plug_in) {
    CFUUIDRef number = number_from(key);
    if (number && CFGetTypeID(value) == CFStringGetTypeID())
        CFPlugInRegisterFactoryFunctionByName(number, plug_in, value);
    if (number)
        CFRelease(number);
}
static void add_types(const void *key, const void *value, void *plug_in) {
    (void)plug_in;
    CFUUIDRef type = number_from(key);
    for (CFIndex i = 0; type && CFGetTypeID(value) == CFArrayGetTypeID() && i < CFArrayGetCount(value); i++) {
        CFUUIDRef number = number_from(CFArrayGetValueAtIndex(value, i));
        if (number) {
            CFPlugInRegisterPlugInType(number, type);
            CFRelease(number);
        }
    }
    if (type)
        CFRelease(type);
}
static bool says_yes(CFTypeRef value) {
    if (value && CFGetTypeID(value) == CFBooleanGetTypeID())
        return CFBooleanGetValue(value);
    return value && CFGetTypeID(value) == CFStringGetTypeID() && CFStringCompare(value, CFSTR("YES"), kCFCompareCaseInsensitive) == kCFCompareEqualTo;
}
CFPlugInRef CFPlugInCreate(CFAllocatorRef allocator, CFURLRef url) {
    CFBundleRef bundle = CFBundleCreate(allocator, url);
    if (!bundle)
        return NULL;
    CFDictionaryRef info = CFBundleGetInfoDictionary(bundle);
    CFTypeRef table = CFDictionaryGetValue(info, kCFPlugInFactoriesKey);
    if (table && CFGetTypeID(table) == CFDictionaryGetTypeID())
        CFDictionaryApplyFunction(table, add_factory, bundle);
    table = CFDictionaryGetValue(info, kCFPlugInTypesKey);
    if (table && CFGetTypeID(table) == CFDictionaryGetTypeID())
        CFDictionaryApplyFunction(table, add_types, NULL);
    if (says_yes(CFDictionaryGetValue(info, kCFPlugInDynamicRegistrationKey))) {
        CFTypeRef name = CFDictionaryGetValue(info, kCFPlugInDynamicRegisterFunctionKey);
        CFPlugInDynamicRegisterFunction function = (CFPlugInDynamicRegisterFunction)CFBundleGetFunctionPointerForName(
            bundle, name && CFGetTypeID(name) == CFStringGetTypeID() ? name : CFSTR("CFPlugInDynamicRegister"));
        if (function)
            function(bundle);
    }
    return bundle;
}
/* Code stays loaded once it is, so the flag is always as it was made. */
void CFPlugInSetLoadOnDemand(CFPlugInRef plug_in, Boolean flag) {
    if (!flag)
        CFBundleLoadExecutable(plug_in);
}
Boolean CFPlugInIsLoadOnDemand(CFPlugInRef plug_in) { return !CFBundleIsExecutableLoaded(plug_in); }

CFArrayRef CFPlugInFindFactoriesForPlugInTypeInPlugIn(CFUUIDRef type, CFPlugInRef plug_in) {
    CFMutableArrayRef result = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    pthread_mutex_lock(&lock);
    for (Factory *each = factories; each; each = each->next)
        if ((!plug_in || each->plug_in == plug_in) && CFArrayContainsValue(each->types, CFRangeMake(0, CFArrayGetCount(each->types)), type))
            CFArrayAppendValue(result, each->number);
    pthread_mutex_unlock(&lock);
    return result;
}
CFArrayRef CFPlugInFindFactoriesForPlugInType(CFUUIDRef type) { return CFPlugInFindFactoriesForPlugInTypeInPlugIn(type, NULL); }

void *CFPlugInInstanceCreate(CFAllocatorRef allocator, CFUUIDRef number, CFUUIDRef type) {
    pthread_mutex_lock(&lock);
    Factory *factory = find(number, false);
    bool fits = factory && CFArrayContainsValue(factory->types, CFRangeMake(0, CFArrayGetCount(factory->types)), type);
    CFPlugInFactoryFunction function = fits ? factory->function : NULL;
    CFPlugInRef plug_in = fits && !function && factory->plug_in ? (CFPlugInRef)CFRetain(factory->plug_in) : NULL;
    CFStringRef name = plug_in ? CFRetain(factory->name) : NULL;
    pthread_mutex_unlock(&lock);
    if (plug_in) {
        function = (CFPlugInFactoryFunction)CFBundleGetFunctionPointerForName(plug_in, name);
        CFRelease(name);
        CFRelease(plug_in);
    }
    return function ? function(allocator, type) : NULL;
}

static void count(CFUUIDRef number, int change) {
    pthread_mutex_lock(&lock);
    Factory *factory = number ? find(number, false) : NULL;
    if (factory && factory->instances + change >= 0) {
        factory->instances += change;
        if (factory->plug_in && change > 0)
            CFRetain(factory->plug_in);
        else if (factory->plug_in)
            CFRelease(factory->plug_in);
    }
    pthread_mutex_unlock(&lock);
}
void CFPlugInAddInstanceForFactory(CFUUIDRef number) { count(number, 1); }
void CFPlugInRemoveInstanceForFactory(CFUUIDRef number) { count(number, -1); }
