/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSDATEFORMATTER_H
#define FOUNDATION_NSDATEFORMATTER_H

#include <CoreFoundation/CFDateFormatter.h>
#import <Foundation/NSFormatter.h>

@class NSArray<ObjectType>, NSCalendar, NSDate, NSError, NSLocale, NSString, NSTimeZone;

typedef NS_ENUM(NSUInteger, NSDateFormatterStyle) {
    NSDateFormatterNoStyle = kCFDateFormatterNoStyle,
    NSDateFormatterShortStyle = kCFDateFormatterShortStyle,
    NSDateFormatterMediumStyle = kCFDateFormatterMediumStyle,
    NSDateFormatterLongStyle = kCFDateFormatterLongStyle,
    NSDateFormatterFullStyle = kCFDateFormatterFullStyle
};

typedef NS_ENUM(NSUInteger, NSDateFormatterBehavior) {
    NSDateFormatterBehaviorDefault = 0,
    NSDateFormatterBehavior10_0 = 1000,
    NSDateFormatterBehavior10_4 = 1040
};

TQ_PUBLIC_CLASS
@interface NSDateFormatter : NSFormatter {
  @package
    CFDateFormatterRef _tq_date;
    NSUInteger _tq_behavior;
    NSFormattingContext _tq_context;
    BOOL _tq_calendar_dates;
}
@property NSFormattingContext formattingContext;
- (BOOL)getObjectValue:(out id *)obj forString:(NSString *)string range:(inout NSRange *)rangep error:(out NSError **)error;
- (NSString *)stringFromDate:(NSDate *)date;
- (NSDate *)dateFromString:(NSString *)string;
+ (NSString *)localizedStringFromDate:(NSDate *)date dateStyle:(NSDateFormatterStyle)dstyle timeStyle:(NSDateFormatterStyle)tstyle;
+ (NSString *)dateFormatFromTemplate:(NSString *)tmplate options:(NSUInteger)opts locale:(NSLocale *)locale;
@property (class) NSDateFormatterBehavior defaultFormatterBehavior;
- (void)setLocalizedDateFormatFromTemplate:(NSString *)dateFormatTemplate;
@property (copy) NSString *dateFormat;
@property NSDateFormatterStyle dateStyle;
@property NSDateFormatterStyle timeStyle;
@property (copy) NSLocale *locale;
@property BOOL generatesCalendarDates;
@property NSDateFormatterBehavior formatterBehavior;
@property (copy) NSTimeZone *timeZone;
@property (copy) NSCalendar *calendar;
@property (getter=isLenient) BOOL lenient;
@property (copy) NSDate *twoDigitStartDate;
@property (copy) NSDate *defaultDate;
@property (copy) NSArray<NSString *> *eraSymbols;
@property (copy) NSArray<NSString *> *monthSymbols;
@property (copy) NSArray<NSString *> *shortMonthSymbols;
@property (copy) NSArray<NSString *> *weekdaySymbols;
@property (copy) NSArray<NSString *> *shortWeekdaySymbols;
@property (copy) NSString *AMSymbol;
@property (copy) NSString *PMSymbol;
@property (copy) NSArray<NSString *> *longEraSymbols;
@property (copy) NSArray<NSString *> *veryShortMonthSymbols;
@property (copy) NSArray<NSString *> *standaloneMonthSymbols;
@property (copy) NSArray<NSString *> *shortStandaloneMonthSymbols;
@property (copy) NSArray<NSString *> *veryShortStandaloneMonthSymbols;
@property (copy) NSArray<NSString *> *veryShortWeekdaySymbols;
@property (copy) NSArray<NSString *> *standaloneWeekdaySymbols;
@property (copy) NSArray<NSString *> *shortStandaloneWeekdaySymbols;
@property (copy) NSArray<NSString *> *veryShortStandaloneWeekdaySymbols;
@property (copy) NSArray<NSString *> *quarterSymbols;
@property (copy) NSArray<NSString *> *shortQuarterSymbols;
@property (copy) NSArray<NSString *> *standaloneQuarterSymbols;
@property (copy) NSArray<NSString *> *shortStandaloneQuarterSymbols;
@property (copy) NSDate *gregorianStartDate;
@property BOOL doesRelativeDateFormatting;
@end

#endif
