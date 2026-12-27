/* SPDX-License-Identifier: BSD-2-Clause */
/* NSIndexSet, NSMutableIndexSet, NSIndexPath, and what arrays do with them. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <string.h>

#define NAME_OF(...) ([[(NSException *)CAUGHT(__VA_ARGS__) name] UTF8String])

/* "(3-4 8)" and so on. */
static const char *ranges_of(NSIndexSet *set) {
    NSMutableString *text = [NSMutableString string];
    [set enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
        (void)stop;
        [text appendFormat:@"%s%lu+%lu", [text length] ? " " : "", (unsigned long)range.location, (unsigned long)range.length];
    }];
    return [text UTF8String];
}

TEST(indexes_changing, "-[NSMutableIndexSet addIndexesInRange:]") {
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    [set addIndex:5];
    [set addIndex:3];
    EXPECT_CSTR(ranges_of(set), "3+1 5+1");
    [set addIndex:4];
    EXPECT_CSTR(ranges_of(set), "3+3");
    [set addIndexesInRange:NSMakeRange(10, 5)];
    [set addIndexesInRange:NSMakeRange(20, 5)];
    [set addIndexesInRange:NSMakeRange(6, 1)];
    EXPECT_CSTR(ranges_of(set), "3+4 10+5 20+5");
    [set addIndexesInRange:NSMakeRange(5, 16)];
    EXPECT_CSTR(ranges_of(set), "3+22");
    [set removeIndexesInRange:NSMakeRange(10, 5)];
    EXPECT_CSTR(ranges_of(set), "3+7 15+10");
    [set removeIndexesInRange:NSMakeRange(0, 5)];
    [set removeIndex:24];
    [set removeIndex:17];
    EXPECT_CSTR(ranges_of(set), "5+5 15+2 18+6");
    [set removeIndexesInRange:NSMakeRange(6, 13)];
    EXPECT_CSTR(ranges_of(set), "5+1 19+5");
    [set addIndexes:[NSIndexSet indexSetWithIndex:0]];
    [set removeIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(20, 9)]];
    EXPECT_CSTR(ranges_of(set), "0+1 5+1 19+1");
    EXPECT_CSTR(NAME_OF([set addIndex:NSNotFound]), "NSRangeException");
    [set removeAllIndexes];
    EXPECT_UINT([set count], 0);
}

TEST(indexes_shifting, "-[NSMutableIndexSet shiftIndexesStartingAtIndex:by:]") {
    NSMutableIndexSet *set = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(3, 2)];
    [set addIndexesInRange:NSMakeRange(6, 2)];
    [set shiftIndexesStartingAtIndex:6 by:2];
    EXPECT_CSTR(ranges_of(set), "3+2 8+2");
    [set shiftIndexesStartingAtIndex:4 by:1];
    EXPECT_CSTR(ranges_of(set), "3+1 5+1 9+2");
    [set shiftIndexesStartingAtIndex:9 by:-5];
    EXPECT_CSTR(ranges_of(set), "3+3");
}

TEST(indexes_asking, "-[NSIndexSet indexGreaterThanIndex:]") {
    NSMutableIndexSet *made = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(3, 4)];
    [made addIndex:9];
    NSIndexSet *set = [[made copy] autorelease];
    EXPECT([set isEqual:made]);
    EXPECT(![set isEqual:[NSIndexSet indexSetWithIndex:9]]);
    EXPECT_UINT([set count], 5);
    EXPECT_UINT([set firstIndex], 3);
    EXPECT_UINT([set lastIndex], 9);
    EXPECT_UINT([set indexGreaterThanIndex:3], 4);
    EXPECT_UINT([set indexGreaterThanIndex:6], 9);
    EXPECT_UINT([set indexGreaterThanIndex:9], NSNotFound);
    EXPECT_UINT([set indexGreaterThanOrEqualToIndex:7], 9);
    EXPECT_UINT([set indexLessThanIndex:9], 6);
    EXPECT_UINT([set indexLessThanIndex:3], NSNotFound);
    EXPECT_UINT([set indexLessThanOrEqualToIndex:8], 6);
    EXPECT([set containsIndex:9]);
    EXPECT(![set containsIndex:7]);
    EXPECT([set containsIndexesInRange:NSMakeRange(4, 3)]);
    EXPECT(![set containsIndexesInRange:NSMakeRange(4, 4)]);
    EXPECT(![set containsIndexesInRange:NSMakeRange(4, 0)]);
    EXPECT([set containsIndexes:[NSIndexSet indexSetWithIndex:4]]);
    EXPECT([set intersectsIndexesInRange:NSMakeRange(6, 2)]);
    EXPECT(![set intersectsIndexesInRange:NSMakeRange(7, 2)]);
    EXPECT_UINT([set countOfIndexesInRange:NSMakeRange(5, 5)], 3);
    NSUInteger buffer[2] = {0, 0};
    NSRange range = NSMakeRange(0, 100);
    EXPECT_UINT([set getIndexes:buffer maxCount:2 inIndexRange:&range], 2);
    EXPECT_UINT(buffer[1], 4);
    EXPECT_UINT(range.location, 5);
    EXPECT_UINT(range.length, 95);
    __block NSUInteger last = 0;
    [set enumerateIndexesWithOptions:NSEnumerationReverse usingBlock:^(NSUInteger index, BOOL *stop) {
        last = index;
        *stop = index == 5;
    }];
    EXPECT_UINT(last, 5);
    EXPECT_CSTR(ranges_of([set indexesPassingTest:^BOOL(NSUInteger index, BOOL *stop) {
        (void)stop;
        return index % 3 == 0;
    }]), "3+1 6+1 9+1");
    EXPECT([[set description] hasSuffix:@">[number of indexes: 5 (in 2 ranges), indexes: (3-6 9)]"]);
    NSIndexSet *none = [NSIndexSet indexSet];
    EXPECT_UINT([none firstIndex], NSNotFound);
    EXPECT_UINT([none lastIndex], NSNotFound);
    EXPECT([[none description] hasSuffix:@">(no indexes)"]);
}

TEST(indexes_arrays, "-[NSArray objectsAtIndexes:]") {
    NSMutableIndexSet *at = [NSMutableIndexSet indexSetWithIndex:0];
    [at addIndex:2];
    NSMutableArray *array = [NSMutableArray arrayWithArray:(@[@"a", @"b", @"c", @"d"])];
    EXPECT([[array objectsAtIndexes:at] isEqual:(@[@"a", @"c"])]);
    [array removeObjectsAtIndexes:at];
    EXPECT([array isEqual:(@[@"b", @"d"])]);
    [array insertObjects:(@[@"x", @"y"]) atIndexes:at];
    EXPECT([array isEqual:(@[@"x", @"b", @"y", @"d"])]);
    [array replaceObjectsAtIndexes:at withObjects:(@[@"1", @"2"])];
    EXPECT([array isEqual:(@[@"1", @"b", @"2", @"d"])]);
    EXPECT_CSTR(ranges_of([array indexesOfObjectsPassingTest:^BOOL(id object, NSUInteger index, BOOL *stop) {
        (void)index, (void)stop;
        return [object intValue] > 0;
    }]), "0+1 2+1");
    __block NSUInteger sum = 0;
    [array enumerateObjectsAtIndexes:at options:0 usingBlock:^(id object, NSUInteger index, BOOL *stop) {
        (void)stop;
        sum += index + (NSUInteger)[object intValue];
    }];
    EXPECT_UINT(sum, 5);
    EXPECT_CSTR(NAME_OF([array insertObjects:@[@1] atIndexes:at]), "NSInvalidArgumentException");
    [at addIndex:9];
    EXPECT_CSTR(NAME_OF([array objectsAtIndexes:at]), "NSRangeException");
}

TEST(indexes_paths, "-[NSIndexPath indexPathByAddingIndex:]") {
    const NSUInteger indexes[] = {1, 2, 3};
    NSIndexPath *path = [NSIndexPath indexPathWithIndexes:indexes length:3];
    EXPECT_UINT([path length], 3);
    EXPECT_UINT([path indexAtPosition:2], 3);
    EXPECT_UINT([path indexAtPosition:3], NSNotFound);
    NSIndexPath *shorter = [path indexPathByRemovingLastIndex];
    EXPECT([[shorter indexPathByAddingIndex:3] isEqual:path]);
    EXPECT_UINT([[shorter indexPathByAddingIndex:3] hash], [path hash]);
    EXPECT_INT([shorter compare:path], NSOrderedAscending);
    EXPECT_INT([path compare:shorter], NSOrderedDescending);
    EXPECT_INT([[NSIndexPath indexPathWithIndex:2] compare:path], NSOrderedDescending);
    NSUInteger copy[2];
    [path getIndexes:copy range:NSMakeRange(1, 2)];
    EXPECT_BYTES(copy, sizeof copy, indexes + 1, sizeof copy);
    EXPECT([[path description] hasSuffix:@"> {length = 3, path = 1 - 2 - 3}"]);
}
