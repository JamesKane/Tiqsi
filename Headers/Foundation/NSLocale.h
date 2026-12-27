/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSLOCALE_H
#define FOUNDATION_NSLOCALE_H

#include <CoreFoundation/CFLocale.h>

#import <Foundation/NSNotification.h>
#import <Foundation/NSObject.h>

@class NSArray<ObjectType>, NSCharacterSet, NSDictionary<KeyType, ObjectType>, NSString;

typedef NSString *NSLocaleKey;

FOUNDATION_EXPORT NSLocaleKey const NSLocaleIdentifier;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleLanguageCode;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleCountryCode;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleScriptCode;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleVariantCode;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleExemplarCharacterSet;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleCalendar;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleCollationIdentifier;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleUsesMetricSystem;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleMeasurementSystem;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleDecimalSeparator;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleGroupingSeparator;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleCurrencySymbol;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleCurrencyCode;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleCollatorIdentifier;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleQuotationBeginDelimiterKey;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleQuotationEndDelimiterKey;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleAlternateQuotationBeginDelimiterKey;
FOUNDATION_EXPORT NSLocaleKey const NSLocaleAlternateQuotationEndDelimiterKey;

FOUNDATION_EXPORT NSNotificationName const NSCurrentLocaleDidChangeNotification;

/* The names of calendars before they had a type. */
FOUNDATION_EXPORT NSString *const NSGregorianCalendar;
FOUNDATION_EXPORT NSString *const NSBuddhistCalendar;
FOUNDATION_EXPORT NSString *const NSChineseCalendar;
FOUNDATION_EXPORT NSString *const NSHebrewCalendar;
FOUNDATION_EXPORT NSString *const NSIslamicCalendar;
FOUNDATION_EXPORT NSString *const NSIslamicCivilCalendar;
FOUNDATION_EXPORT NSString *const NSJapaneseCalendar;
FOUNDATION_EXPORT NSString *const NSRepublicOfChinaCalendar;
FOUNDATION_EXPORT NSString *const NSPersianCalendar;
FOUNDATION_EXPORT NSString *const NSIndianCalendar;
FOUNDATION_EXPORT NSString *const NSISO8601Calendar;

typedef NS_ENUM(NSUInteger, NSLocaleLanguageDirection) {
    NSLocaleLanguageDirectionUnknown = kCFLocaleLanguageDirectionUnknown,
    NSLocaleLanguageDirectionLeftToRight = kCFLocaleLanguageDirectionLeftToRight,
    NSLocaleLanguageDirectionRightToLeft = kCFLocaleLanguageDirectionRightToLeft,
    NSLocaleLanguageDirectionTopToBottom = kCFLocaleLanguageDirectionTopToBottom,
    NSLocaleLanguageDirectionBottomToTop = kCFLocaleLanguageDirectionBottomToTop
};

TQ_PUBLIC_CLASS
@interface NSLocale : NSObject <NSCopying>
- (id)objectForKey:(NSLocaleKey)key;
- (NSString *)displayNameForKey:(NSLocaleKey)key value:(id)value;
- (instancetype)initWithLocaleIdentifier:(NSString *)string;
@end

@interface NSLocale (NSExtendedLocale)
@property (readonly, copy) NSString *localeIdentifier;
- (NSString *)localizedStringForLocaleIdentifier:(NSString *)localeIdentifier;
@property (readonly, copy) NSString *languageCode;
@property (readonly, copy) NSString *languageIdentifier;
- (NSString *)localizedStringForLanguageCode:(NSString *)languageCode;
@property (readonly, copy) NSString *countryCode;
@property (readonly, copy) NSString *regionCode;
- (NSString *)localizedStringForCountryCode:(NSString *)countryCode;
@property (readonly, copy) NSString *scriptCode;
- (NSString *)localizedStringForScriptCode:(NSString *)scriptCode;
@property (readonly, copy) NSString *variantCode;
- (NSString *)localizedStringForVariantCode:(NSString *)variantCode;
@property (readonly, copy) NSCharacterSet *exemplarCharacterSet;
@property (readonly, copy) NSString *calendarIdentifier;
- (NSString *)localizedStringForCalendarIdentifier:(NSString *)calendarIdentifier;
@property (readonly, copy) NSString *collationIdentifier;
- (NSString *)localizedStringForCollationIdentifier:(NSString *)collationIdentifier;
@property (readonly) BOOL usesMetricSystem;
@property (readonly, copy) NSString *decimalSeparator;
@property (readonly, copy) NSString *groupingSeparator;
@property (readonly, copy) NSString *currencySymbol;
@property (readonly, copy) NSString *currencyCode;
- (NSString *)localizedStringForCurrencyCode:(NSString *)currencyCode;
@property (readonly, copy) NSString *collatorIdentifier;
- (NSString *)localizedStringForCollatorIdentifier:(NSString *)collatorIdentifier;
@property (readonly, copy) NSString *quotationBeginDelimiter;
@property (readonly, copy) NSString *quotationEndDelimiter;
@property (readonly, copy) NSString *alternateQuotationBeginDelimiter;
@property (readonly, copy) NSString *alternateQuotationEndDelimiter;
@end

@interface NSLocale (NSLocaleCreation)
@property (class, readonly, strong) NSLocale *autoupdatingCurrentLocale;
@property (class, readonly, copy) NSLocale *currentLocale;
@property (class, readonly, copy) NSLocale *systemLocale;
+ (instancetype)localeWithLocaleIdentifier:(NSString *)ident;
@end

@interface NSLocale (NSLocaleGeneralInfo)
@property (class, readonly, copy) NSArray<NSString *> *availableLocaleIdentifiers;
@property (class, readonly, copy) NSArray<NSString *> *ISOLanguageCodes;
@property (class, readonly, copy) NSArray<NSString *> *ISOCountryCodes;
@property (class, readonly, copy) NSArray<NSString *> *ISOCurrencyCodes;
@property (class, readonly, copy) NSArray<NSString *> *commonISOCurrencyCodes;
@property (class, readonly, copy) NSArray<NSString *> *preferredLanguages;
+ (NSDictionary<NSString *, NSString *> *)componentsFromLocaleIdentifier:(NSString *)string;
+ (NSString *)localeIdentifierFromComponents:(NSDictionary<NSString *, NSString *> *)dict;
+ (NSString *)canonicalLocaleIdentifierFromString:(NSString *)string;
+ (NSString *)canonicalLanguageIdentifierFromString:(NSString *)string;
+ (NSString *)localeIdentifierFromWindowsLocaleCode:(uint32_t)lcid;
+ (uint32_t)windowsLocaleCodeFromLocaleIdentifier:(NSString *)localeIdentifier;
+ (NSLocaleLanguageDirection)characterDirectionForLanguage:(NSString *)isoLangCode;
+ (NSLocaleLanguageDirection)lineDirectionForLanguage:(NSString *)isoLangCode;
@end

@interface NSLocale (NSCoding) <NSSecureCoding>
@end

#endif
