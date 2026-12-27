/* SPDX-License-Identifier: BSD-2-Clause */
/* CoreFoundation's collections with callbacks of the program's. */
#include "../Harness/tq.h"

#include <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

/* What the callbacks were called for, in order: +k1 -v2. The elements are texts. */
static char calls[512];
static void call(char what, const void *value) {
    size_t length = strlen(calls);
    snprintf(calls + length, sizeof calls - length, "%s%c%s", length ? " " : "", what, value ? (const char *)value : "0");
}
static const void *keep(CFAllocatorRef allocator, const void *value) {
    (void)allocator;
    call('+', value);
    return value;
}
static void drop(CFAllocatorRef allocator, const void *value) {
    (void)allocator;
    call('-', value);
}
static CFStringRef describe(const void *value) { return CFStringCreateWithCString(NULL, value, kCFStringEncodingUTF8); }
/* The first character alone counts. */
static Boolean equal(const void *a, const void *b) { return a && b && *(const char *)a == *(const char *)b; }
static CFHashCode hash(const void *value) { return value ? (CFHashCode) * (const char *)value : 0; }

#define CALLS(TEXT, ...)                                                                            \
    do {                                                                                            \
        calls[0] = 0;                                                                               \
        __VA_ARGS__;                                                                                \
        EXPECT_CSTR(calls, TEXT);                                                                   \
    } while (0)

TEST(cf_arrays, "CFArrayCreateMutable") {
    const CFArrayCallBacks own = {0, keep, drop, describe, equal};
    CFMutableArrayRef array = CFArrayCreateMutable(NULL, 0, &own);
    CALLS("+a1", CFArrayAppendValue(array, "a1"));
    CALLS("+b1", CFArrayAppendValue(array, "b1"));
    CALLS("+c1 -a1", CFArraySetValueAtIndex(array, 0, "c1"));
    CALLS("", CFArrayExchangeValuesAtIndices(array, 0, 1));
    EXPECT_CSTR(CFArrayGetValueAtIndex(array, 0), "b1");
    EXPECT_INT(CFArrayGetFirstIndexOfValue(array, CFRangeMake(0, 2), "c9"), 1);
    EXPECT_INT(CFArrayGetCountOfValue(array, CFRangeMake(0, 2), "b"), 1);
    EXPECT(CFArrayContainsValue(array, CFRangeMake(0, 1), "bx"));
    CFArrayRef copy = NULL;
    CALLS("+b1 +c1", copy = CFArrayCreateCopy(NULL, array));
    EXPECT(CFEqual(copy, array));
    CALLS("-b1 -c1", CFRelease(copy));
    CALLS("-b1", CFArrayRemoveValueAtIndex(array, 0));
    CFStringRef text = CFCopyDescription(array);
    EXPECT(CFStringHasSuffix(text, CFSTR("{type = mutable-small, count = 1, values = (\n\t0 : c1\n)}")));
    CFRelease(text);
    CALLS("-c1", CFRelease(array));
}

TEST(cf_dictionaries, "CFDictionarySetValue") {
    const CFDictionaryKeyCallBacks keys = {0, keep, drop, describe, equal, hash};
    const CFDictionaryValueCallBacks values = {0, keep, drop, describe, equal};
    CFMutableDictionaryRef dictionary = CFDictionaryCreateMutable(NULL, 0, &keys, &values);
    CFDictionaryAddValue(dictionary, "k1", "v1");
    EXPECT_INT(CFDictionaryGetCount(dictionary), 1);
    CALLS("", CFDictionaryAddValue(dictionary, "k2", "v2"));
    CALLS("+v3 +k3 -v1 -k1", CFDictionarySetValue(dictionary, "k3", "v3"));
    EXPECT_CSTR(CFDictionaryGetValue(dictionary, "k"), "v3");
    CALLS("", CFDictionaryReplaceValue(dictionary, "z1", "v4"));
    const void *found = NULL;
    EXPECT(!CFDictionaryGetValueIfPresent(dictionary, "z", &found));
    EXPECT(CFDictionaryGetValueIfPresent(dictionary, "k", &found));
    EXPECT_CSTR(found, "v3");
    EXPECT(CFDictionaryContainsValue(dictionary, "v"));
    EXPECT_INT(CFDictionaryGetCountOfKey(dictionary, "k"), 1);
    const void *key = NULL, *value = NULL;
    CFDictionaryGetKeysAndValues(dictionary, &key, &value);
    EXPECT_CSTR(key, "k3");
    EXPECT_CSTR(value, "v3");
    CFStringRef text = CFCopyDescription(dictionary);
    EXPECT(CFStringFind(text, CFSTR("{type = mutable dict, count = 1,\nentries =>\n"), 0).length > 0);
    EXPECT(CFStringHasSuffix(text, CFSTR(" : k3 = v3\n}\n")));
    CFRelease(text);
    CALLS("-v3 -k3", CFDictionaryRemoveValue(dictionary, "k"));
    CFRelease(dictionary);
}

TEST(cf_plain, "CFDictionaryCreateMutable") {
    CFMutableDictionaryRef dictionary = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    CFDictionarySetValue(dictionary, NULL, (const void *)5);
    CFDictionarySetValue(dictionary, (const void *)7, NULL);
    const void *value = "x";
    EXPECT(CFDictionaryGetValueIfPresent(dictionary, (const void *)7, &value));
    EXPECT_PTR(value, NULL);
    EXPECT_PTR(CFDictionaryGetValue(dictionary, NULL), (const void *)5);
    CFDictionaryRef copy = CFDictionaryCreateCopy(NULL, dictionary);
    EXPECT(CFEqual(copy, dictionary));
    EXPECT_INT(CFDictionaryGetCount(copy), 2);
    CFRelease(copy);
    CFRelease(dictionary);
}

static void add(const void *value, void *context) { *(size_t *)context += strlen(value); }

TEST(cf_sets, "CFSetReplaceValue") {
    const CFSetCallBacks own = {0, keep, drop, describe, equal, hash};
    CFMutableSetRef set = CFSetCreateMutable(NULL, 0, &own);
    CALLS("+a1", CFSetAddValue(set, "a1"));
    CALLS("", CFSetAddValue(set, "a2"));
    CALLS("+a3 -a1", CFSetReplaceValue(set, "a3"));
    CALLS("", CFSetReplaceValue(set, "b"));
    CALLS("+b1", CFSetSetValue(set, "b1"));
    EXPECT_CSTR(CFSetGetValue(set, "a"), "a3");
    EXPECT(CFSetContainsValue(set, "b"));
    size_t total = 0;
    CFSetApplyFunction(set, add, &total);
    EXPECT_UINT(total, 4);
    CALLS("-b1", CFSetRemoveValue(set, "b"));
    CALLS("-a3", CFSetRemoveAllValues(set));
    CFRelease(set);
}

TEST(cf_bags, "CFBagGetCountOfValue") {
    const void *values[] = {@"a", @"b", @"a"};
    CFBagRef fixed = CFBagCreate(NULL, values, 3, &kCFTypeBagCallBacks);
    CFMutableBagRef bag = CFBagCreateMutableCopy(NULL, 0, fixed);
    EXPECT(CFEqual(fixed, bag));
    EXPECT_INT(CFBagGetCount(bag), 3);
    EXPECT_INT(CFBagGetCountOfValue(bag, @"a"), 2);
    CFBagRemoveValue(bag, @"a");
    EXPECT_INT(CFBagGetCountOfValue(bag, @"a"), 1);
    CFBagRemoveValue(bag, @"a");
    EXPECT(!CFBagContainsValue(bag, @"a"));
    EXPECT_INT(CFBagGetCount(bag), 1);
    EXPECT_UINT(CFGetTypeID(bag), CFBagGetTypeID());
    EXPECT(!CFEqual(fixed, bag));
    CFRelease(bag);
    CFRelease(fixed);
}

/* CoreFoundation's functions on objects of Foundation's, and the other way round. */
TEST(cf_bridged, "CFArrayGetValueAtIndex") {
    NSMutableArray *array = [NSMutableArray arrayWithObject:@"a"];
    CFArrayAppendValue((CFMutableArrayRef)array, @"b");
    CFArrayAppendArray((CFMutableArrayRef)array, (CFArrayRef)(@[@"x", @"c"]), CFRangeMake(1, 1));
    EXPECT([array isEqual:(@[@"a", @"b", @"c"])]);
    EXPECT_INT(CFArrayGetCount((CFArrayRef)@[@1]), 1);
    const void *some[2];
    CFArrayGetValues((CFArrayRef)array, CFRangeMake(1, 2), some);
    EXPECT_PTR(some[1], array[2]);
    CFArrayReplaceValues((CFMutableArrayRef)array, CFRangeMake(0, 2), some + 1, 1);
    EXPECT([array isEqual:(@[@"c", @"c"])]);
    NSMutableDictionary *dictionary = [NSMutableDictionary dictionary];
    CFDictionarySetValue((CFMutableDictionaryRef)dictionary, @"k", @1);
    CFDictionaryReplaceValue((CFMutableDictionaryRef)dictionary, @"k", @2);
    CFDictionaryAddValue((CFMutableDictionaryRef)dictionary, @"k", @3);
    EXPECT([dictionary isEqual:@{@"k": @2}]);
    EXPECT(CFEqual((CFTypeRef)dictionary, (CFTypeRef)@{@"k": @2}));
    NSArray *numbers = @[@1, @3, @5];
    EXPECT_INT(CFArrayBSearchValues((CFArrayRef)numbers, CFRangeMake(0, 3), @3, (CFComparatorFunction)CFNumberCompare, NULL), 1);
    EXPECT_INT(CFArrayBSearchValues((CFArrayRef)numbers, CFRangeMake(0, 3), @4, (CFComparatorFunction)CFNumberCompare, NULL), 2);
}
