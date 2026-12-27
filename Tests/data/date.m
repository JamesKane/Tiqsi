/* SPDX-License-Identifier: BSD-2-Clause */
/* NSDate and CFDate as points in time. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <math.h>
#include <time.h>

@interface TqtDate : NSDate
@end
@implementation TqtDate
- (NSTimeInterval)timeIntervalSinceReferenceDate { return 100; }
@end

#define AT(seconds) [NSDate dateWithTimeIntervalSinceReferenceDate:(seconds)]

TEST(made, "-[NSDate timeIntervalSinceReferenceDate]") {
    EXPECT_REAL([AT(1.5) timeIntervalSinceReferenceDate], 1.5, 0);
    EXPECT_REAL([[NSDate dateWithTimeIntervalSince1970:0] timeIntervalSinceReferenceDate], -978307200, 0);
    EXPECT_REAL([AT(0) timeIntervalSince1970], 978307200, 0);
    EXPECT_REAL([[AT(1) dateByAddingTimeInterval:2] timeIntervalSinceReferenceDate], 3, 0);
    EXPECT_REAL([[NSDate dateWithTimeInterval:5 sinceDate:AT(1)] timeIntervalSinceReferenceDate], 6, 0);
    EXPECT_REAL([AT(7) timeIntervalSinceDate:AT(2)], 5, 0);
    EXPECT_REAL([[NSDate distantFuture] timeIntervalSinceReferenceDate], 63113904000, 0);
    EXPECT_REAL([[NSDate distantPast] timeIntervalSinceReferenceDate], -63114076800, 0);
    EXPECT_REAL(kCFAbsoluteTimeIntervalSince1970, 978307200, 0);
}

TEST(now, "+[NSDate date]") {
    double now = (double)time(NULL) - 978307200;
    EXPECT_REAL([[NSDate date] timeIntervalSinceReferenceDate], now, 2);
    EXPECT_REAL([NSDate timeIntervalSinceReferenceDate], now, 2);
    EXPECT_REAL(CFAbsoluteTimeGetCurrent(), now, 2);
    EXPECT_REAL([[NSDate dateWithTimeIntervalSinceNow:60] timeIntervalSinceNow], 60, 1);
    CFAbsoluteTime first = CFAbsoluteTimeGetCurrent();
    EXPECT([[[[NSDate alloc] init] autorelease] timeIntervalSinceReferenceDate] >= first);
}

TEST(order, "-[NSDate compare:]") {
    NSDate *one = AT(1), *two = AT(2);
    EXPECT_INT([one compare:two], NSOrderedAscending);
    EXPECT_INT([two compare:one], NSOrderedDescending);
    EXPECT_INT([one compare:AT(1)], NSOrderedSame);
    EXPECT_PTR([one earlierDate:two], one);
    EXPECT_PTR([one laterDate:two], two);
    EXPECT([one isEqualToDate:AT(1)]);
    EXPECT([one isEqual:AT(1)]);
    EXPECT(![one isEqual:@1]);
    EXPECT_UINT([one hash], [AT(1) hash]);
    NSDate *none = nil;
    EXPECT(![one isEqualToDate:none]);
    EXPECT([[[one copy] autorelease] isEqual:one]);
}

TEST(own_class, "-[NSDate timeIntervalSinceReferenceDate]") {
    TqtDate *date = [[[TqtDate alloc] init] autorelease];
    EXPECT([date isEqualToDate:AT(100)]);
    EXPECT_INT([date compare:AT(99)], NSOrderedDescending);
    EXPECT_UINT(CFGetTypeID((CFTypeRef)date), CFDateGetTypeID());
    EXPECT_REAL(CFDateGetAbsoluteTime((CFDateRef)date), 100, 0);
    EXPECT_REAL([date timeIntervalSince1970], 978307300, 0);
}

TEST(described, "-[NSDate description]") {
    static const struct { double time; const char *text; } rows[] = {
        {0, "2001-01-01 00:00:00 +0000"}, {-0.5, "2000-12-31 23:59:59 +0000"}, {98765432.9, "2004-02-18 02:50:32 +0000"},
        {63113904000, "4001-01-01 00:00:00 +0000"}, {-63114076800, "0001-01-01 00:00:00 +0000"},
        {-13197600000, "1582-10-15 00:00:00 +0000"}, {-13197800000, "1582-10-02 16:26:40 +0000"},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++)
        EXPECT_CSTR([[AT(rows[i].time) description] UTF8String], rows[i].text);
}

TEST(core, "CFDateCreate") {
    CFDateRef one = CFDateCreate(NULL, 1), two = CFDateCreate(NULL, 2.5);
    EXPECT_UINT(CFGetTypeID(one), CFDateGetTypeID());
    EXPECT_REAL(CFDateGetAbsoluteTime(two), 2.5, 0);
    EXPECT_REAL(CFDateGetTimeIntervalSinceDate(two, one), 1.5, 0);
    EXPECT_INT(CFDateCompare(one, two, NULL), kCFCompareLessThan);
    EXPECT(!CFEqual(one, two));
    CFRelease(one);
    CFRelease(two);
}
