/* SPDX-License-Identifier: BSD-2-Clause */
/* Numbers, dates, sizes and measures as texts, and back (docs/lld/formatters.md). */
#include "../Fixtures/story.h"


/* The wording is each library's own. */
#undef TRY
#define TRY(...)                                                                                    \
    do {                                                                                            \
        @try {                                                                                      \
            __VA_ARGS__;                                                                            \
        } @catch (NSException * raised) {                                                           \
            say(@"%@", [raised name]);                                                              \
        }                                                                                           \
    } while (0)

static NSLocale *locale_of(NSString *name) { return [NSLocale localeWithLocaleIdentifier:name]; }
/* Spaces as one kind: which of them a locale has is a matter of CLDR's edition. */
static NSString *plain(NSString *text) {
    for (NSString *space in @[@"\u00a0", @"\u202f", @"\u2009"])
        text = [text stringByReplacingOccurrencesOfString:space withString:@" "];
    return text;
}

/* ---- Numbers */

static NSNumberFormatter *numbers(NSString *name, NSNumberFormatterStyle style) {
    NSNumberFormatter *made = [[[NSNumberFormatter alloc] init] autorelease];
    [made setLocale:locale_of(name)];
    [made setNumberStyle:style];
    return made;
}

TEST(number_styles, "-[NSNumberFormatter stringFromNumber:]") {
    for (NSString *name in @[@"en_US", @"de_DE", @"ar_EG"])
        for (int style = 0; style <= 10; style++) {
            if (style == 7 || (style > 4 && ![name isEqual:@"en_US"]))
                continue;
            NSNumberFormatter *made = numbers(name, (NSNumberFormatterStyle)style);
            NSMutableArray *all = [NSMutableArray array];
            for (NSNumber *number in @[@0, @1, @-1, @0.5, @1.5, @2.5, @1234.567, @-1234567.891, @1000000])
                [all addObject:plain([made stringFromNumber:number])];
            say(@"%@ %d %@", name, style, [all componentsJoinedByString:@"|"]);
        }
    NSNumberFormatter *made = numbers(@"en_US", NSNumberFormatterDecimalStyle);
    say(@"%@ %@", [made stringFromNumber:@(LLONG_MIN)], [made stringFromNumber:@(NAN)]);
    say(@"%@ %@ [%@] %@", [made stringFromNumber:@(INFINITY)], [made stringFromNumber:@(-INFINITY)], [made stringForObjectValue:nil], [made stringFromNumber:(id _Nonnull)nil]);
    say(@"%@ %@", [made stringForObjectValue:@"text"], [made stringForObjectValue:@12]);
    SAYS("en_US 0 0|1|-1|0|2|2|1235|-1234568|1000000\nen_US 1 0|1|-1|0.5|1.5|2.5|1,234.567|-1,234,567.891|1,000,000\nen_US 2 $0.00|$1.00|-$1.00|$0.50|$1.50|$2.50|$1,234.57|-$1,234,567.89|$1,000,000.00\nen_US 3 0%|100%|-100%|50%|150%|250%|123,457%|-123,456,789%|100,000,000%\nen_US 4 0E0|1E0|-1E0|5E-1|1.5E0|2.5E0|1.234567E3|-1.234567891E6|1E6\nen_US 5 zero|one|minus one|zero point five|one point five|two point five|one thousand two hundred thirty-four point five six seven|minus one million two hundred thirty-four thousand five hundred sixty-seven point eight nine one|one million\nen_US 6 0th|1st|−1st|0st|2st|2nd|1,235th|−1,234,568th|1,000,000th\nen_US 8 USD 0.00|USD 1.00|-USD 1.00|USD 0.50|USD 1.50|USD 2.50|USD 1,234.57|-USD 1,234,567.89|USD 1,000,000.00\nen_US 9 0.00 US dollars|1.00 US dollars|-1.00 US dollars|0.50 US dollars|1.50 US dollars|2.50 US dollars|1,234.57 US dollars|-1,234,567.89 US dollars|1,000,000.00 US dollars\nen_US 10 $0.00|$1.00|($1.00)|$0.50|$1.50|$2.50|$1,234.57|($1,234,567.89)|$1,000,000.00\nde_DE 0 0|1|-1|0|2|2|1235|-1234568|1000000\nde_DE 1 0|1|-1|0,5|1,5|2,5|1.234,567|-1.234.567,891|1.000.000\nde_DE 2 0,00 €|1,00 €|-1,00 €|0,50 €|1,50 €|2,50 €|1.234,57 €|-1.234.567,89 €|1.000.000,00 €\nde_DE 3 0 %|100 %|-100 %|50 %|150 %|250 %|123.457 %|-123.456.789 %|100.000.000 %\nde_DE 4 0E0|1E0|-1E0|5E-1|1,5E0|2,5E0|1,234567E3|-1,234567891E6|1E6\nar_EG 0 ٠|١|؜-١|٠|٢|٢|١٢٣٥|؜-١٢٣٤٥٦٨|١٠٠٠٠٠٠\nar_EG 1 ٠|١|؜-١|٠٫٥|١٫٥|٢٫٥|١٬٢٣٤٫٥٦٧|؜-١٬٢٣٤٬٥٦٧٫٨٩١|١٬٠٠٠٬٠٠٠\nar_EG 2 ‏٠٫٠٠ ج.م.‏|‏١٫٠٠ ج.م.‏|؜-‏١٫٠٠ ج.م.‏|‏٠٫٥٠ ج.م.‏|‏١٫٥٠ ج.م.‏|‏٢٫٥٠ ج.م.‏|‏١٬٢٣٤٫٥٧ ج.م.‏|؜-‏١٬٢٣٤٬٥٦٧٫٨٩ ج.م.‏|‏١٬٠٠٠٬٠٠٠٫٠٠ ج.م.‏\nar_EG 3 ٠٪؜|١٠٠٪؜|؜-١٠٠٪؜|٥٠٪؜|١٥٠٪؜|٢٥٠٪؜|١٢٣٬٤٥٧٪؜|؜-١٢٣٬٤٥٦٬٧٨٩٪؜|١٠٠٬٠٠٠٬٠٠٠٪؜\nar_EG 4 ٠أس٠|١أس٠|؜-١أس٠|٥أس؜-١|١٫٥أس٠|٢٫٥أس٠|١٫٢٣٤٥٦٧أس٣|؜-١٫٢٣٤٥٦٧٨٩١أس٦|١أس٦\n-9,223,372,036,854,775,808 NaN\n+∞ -∞ [] (null)\n(null) 12", told());
}

static void tell_numbers(NSString *what, NSNumberFormatter *made) {
    say(@"%@: %@|%@|%@|%@|%@", what, plain([made stringFromNumber:@0]), plain([made stringFromNumber:@1.5]), plain([made stringFromNumber:@-1234567.891]),
        plain([made stringFromNumber:@0.126]), plain([made stringFromNumber:@12]));
}
TEST(number_settings, "The setters of NSNumberFormatter") {
#define SET(STYLE, ...)                                          \
    do {                                                         \
        NSNumberFormatter *f = numbers(@"en_US", STYLE);         \
        __VA_ARGS__;                                             \
        tell_numbers(@ #__VA_ARGS__, f);                         \
    } while (0)
    SET(1, [f setMinimumFractionDigits:2]);
    SET(1, [f setMaximumFractionDigits:0]);
    SET(1, [f setMaximumFractionDigits:1]; [f setMinimumFractionDigits:3]);
    SET(1, [f setMinimumFractionDigits:3]; [f setMaximumFractionDigits:1]);
    SET(1, [f setMinimumIntegerDigits:4]);
    SET(1, [f setMaximumIntegerDigits:3]);
    SET(1, [f setUsesGroupingSeparator:NO]);
    SET(0, [f setUsesGroupingSeparator:YES]);
    SET(1, [f setGroupingSize:2]);
    SET(1, [f setGroupingSeparator:@"'"]; [f setDecimalSeparator:@";"]);
    SET(2, [f setDecimalSeparator:@";"]);
    SET(2, [f setCurrencyDecimalSeparator:@";"]; [f setCurrencyGroupingSeparator:@"'"]);
    SET(2, [f setCurrencyCode:@"JPY"]);
    SET(2, [f setCurrencyCode:@"EUR"]; [f setMaximumFractionDigits:0]);
    SET(2, [f setCurrencySymbol:@"#"]);
    SET(1, [f setPositivePrefix:@"+"]; [f setNegativeSuffix:@" less"]);
    SET(1, [f setPositiveSuffix:@" kg"]; [f setNumberStyle:NSNumberFormatterCurrencyStyle]);
    SET(1, [f setMinusSign:@"~"]);
    SET(1, [f setZeroSymbol:@"none"]);
    SET(1, [f setMultiplier:@2]);
    SET(1, [f setMultiplier:@0.5]);
    SET(1, [f setMaximumSignificantDigits:3]);
    SET(1, [f setAlwaysShowsDecimalSeparator:YES]);
    SET(1, [f setFormatWidth:12]; [f setPaddingCharacter:@"*"]);
    SET(1, [f setFormatWidth:12]; [f setPaddingCharacter:@"*"]; [f setPaddingPosition:NSNumberFormatterPadAfterPrefix]);
    SET(0, [f setPositiveFormat:@"#,##0.00"]);
    SET(0, [f setPositiveFormat:@"0.0"]; [f setNegativeFormat:@"(0.0)"]);
    SET(0, [f setFormat:@"0.0"]);
    SET(0, [f setFormat:@"0.0;(0.0)"]);
    SET(0, [f setFormat:@"0.0;zero;(0.0)"]);
    SET(1, [f setLocale:locale_of(@"de_DE")]);
    SET(1, [f setMaximumFractionDigits:1]; [f setLocale:locale_of(@"de_DE")]);
    for (NSUInteger mode = 0; mode <= 6; mode++) {
        NSNumberFormatter *f = numbers(@"en_US", NSNumberFormatterDecimalStyle);
        [f setMaximumFractionDigits:0];
        [f setRoundingMode:(NSNumberFormatterRoundingMode)mode];
        say(@"mode %lu: %@ %@ %@ %@ %@", (unsigned long)mode, [f stringFromNumber:@0.5], [f stringFromNumber:@1.5], [f stringFromNumber:@-0.5], [f stringFromNumber:@-1.5],
            [f stringFromNumber:@1.2]);
    }
    SAYS("[f setMinimumFractionDigits:2]: 0.00|1.50|-1,234,567.891|0.126|12.00\n[f setMaximumFractionDigits:0]: 0|2|-1,234,568|0|12\n[f setMaximumFractionDigits:1]; [f setMinimumFractionDigits:3]: 0.000|1.500|-1,234,567.891|0.126|12.000\n[f setMinimumFractionDigits:3]; [f setMaximumFractionDigits:1]: 0.0|1.5|-1,234,567.9|0.1|12.0\n[f setMinimumIntegerDigits:4]: 0,000|0,001.5|-1,234,567.891|0,000.126|0,012\n[f setMaximumIntegerDigits:3]: 0|1.5|-567.891|0.126|12\n[f setUsesGroupingSeparator:NO]: 0|1.5|-1234567.891|0.126|12\n[f setUsesGroupingSeparator:YES]: 0|2|-1,234,568|0|12\n[f setGroupingSize:2]: 0|1.5|-1,23,45,67.891|0.126|12\n[f setGroupingSeparator:@\"'\"]; [f setDecimalSeparator:@\";\"]: 0|1;5|-1'234'567;891|0;126|12\n[f setDecimalSeparator:@\";\"]: $0.00|$1.50|-$1,234,567.89|$0.13|$12.00\n[f setCurrencyDecimalSeparator:@\";\"]; [f setCurrencyGroupingSeparator:@\"'\"]: $0;00|$1;50|-$1'234'567;89|$0;13|$12;00\n[f setCurrencyCode:@\"JPY\"]: ¥0|¥2|-¥1,234,568|¥0|¥12\n[f setCurrencyCode:@\"EUR\"]; [f setMaximumFractionDigits:0]: €0|€2|-€1,234,568|€0|€12\n[f setCurrencySymbol:@\"#\"]: # 0.00|# 1.50|-# 1,234,567.89|# 0.13|# 12.00\n[f setPositivePrefix:@\"+\"]; [f setNegativeSuffix:@\" less\"]: +0|+1.5|-1,234,567.891 less|+0.126|+12\n[f setPositiveSuffix:@\" kg\"]; [f setNumberStyle:NSNumberFormatterCurrencyStyle]: $0.00 kg|$1.50 kg|-$1,234,567.89|$0.13 kg|$12.00 kg\n[f setMinusSign:@\"~\"]: 0|1.5|~1,234,567.891|0.126|12\n[f setZeroSymbol:@\"none\"]: none|1.5|-1,234,567.891|0.126|12\n[f setMultiplier:@2]: 0|3|-2,469,135.782|0.252|24\n[f setMultiplier:@0.5]: 0|0.75|-617,283.946|0.063|6\n[f setMaximumSignificantDigits:3]: 0|1.5|-1,230,000|0.126|12\n[f setAlwaysShowsDecimalSeparator:YES]: 0.|1.5|-1,234,567.891|0.126|12.\n[f setFormatWidth:12]; [f setPaddingCharacter:@\"*\"]: ***********0|*********1.5|-1,234,567.891|*******0.126|**********12\n[f setFormatWidth:12]; [f setPaddingCharacter:@\"*\"]; [f setPaddingPosition:NSNumberFormatterPadAfterPrefix]: ***********0|*********1.5|-1,234,567.891|*******0.126|**********12\n[f setPositiveFormat:@\"#,##0.00\"]: 0.00|1.50|-1,234,567.89|0.13|12.00\n[f setPositiveFormat:@\"0.0\"]; [f setNegativeFormat:@\"(0.0)\"]: 0.0|1.5|(1234567.9)|0.1|12.0\n[f setFormat:@\"0.0\"]: 0.0|1.5|-1234567.9|0.1|12.0\n[f setFormat:@\"0.0;(0.0)\"]: 0.0|1.5|(1234567.9)|0.1|12.0\n[f setFormat:@\"0.0;zero;(0.0)\"]: zero|1.5|(1234567.9)|0.1|12.0\n[f setLocale:locale_of(@\"de_DE\")]: 0|1,5|-1.234.567,891|0,126|12\n[f setMaximumFractionDigits:1]; [f setLocale:locale_of(@\"de_DE\")]: 0|1,5|-1.234.567,9|0,1|12\nmode 0: 1 2 -0 -1 2\nmode 1: 0 1 -1 -2 1\nmode 2: 0 1 -0 -1 1\nmode 3: 1 2 -1 -2 2\nmode 4: 0 2 -0 -2 1\nmode 5: 0 1 -0 -1 1\nmode 6: 1 2 -1 -2 1", told());
}

TEST(number_getters, "The getters of NSNumberFormatter") {
    for (NSString *name in @[@"en_US", @"de_DE"])
        for (int style = 1; style <= 3; style++) {
            NSNumberFormatter *f = numbers(name, (NSNumberFormatterStyle)style);
            say(@"%@ %d %@ [%@|%@|%@|%@] %@%@ %@ %@ %@", name, style, plain([f positiveFormat]), plain([f positivePrefix]), plain([f positiveSuffix]), plain([f negativePrefix]),
                plain([f negativeSuffix]), [f decimalSeparator], [f groupingSeparator], [f currencyCode], [f currencySymbol], [f multiplier]);
            say(@"%lu-%lu %lu-%lu %lu %d %lu", (unsigned long)[f minimumIntegerDigits], (unsigned long)[f maximumIntegerDigits], (unsigned long)[f minimumFractionDigits],
                (unsigned long)[f maximumFractionDigits], (unsigned long)[f groupingSize], [f usesGroupingSeparator], (unsigned long)[f roundingMode]);
        }
    NSNumberFormatter *f = [[[NSNumberFormatter alloc] init] autorelease];
    say(@"%lu %lu %lu %d %d %@ %@ [%@] %@ %@", (unsigned long)[f numberStyle], (unsigned long)[f formatterBehavior], (unsigned long)[NSNumberFormatter defaultFormatterBehavior],
        [f allowsFloats], [f isLenient], [f minimum], [f zeroSymbol], [f nilSymbol], [f positiveInfinitySymbol], [f negativeInfinitySymbol]);
    [f setMaximumFractionDigits:3];
    NSNumberFormatter *copy = [[f copy] autorelease];
    [copy setMaximumFractionDigits:1];
    say(@"%lu %lu %d", (unsigned long)[f maximumFractionDigits], (unsigned long)[copy maximumFractionDigits], [f isEqual:copy]);
    SAYS("en_US 1 #,##0.### [||-|] ., USD $ (null)\n1-2000000000 0-3 3 1 4\nen_US 2 ¤#,##0.00 [$||-$|] ., USD $ (null)\n1-2000000000 2-2 3 1 4\nen_US 3 #,##0% [|%|-|%] ., USD $ 100\n1-2000000000 0-0 3 1 4\nde_DE 1 #,##0.### [||-|] ,. EUR € (null)\n1-2000000000 0-3 3 1 4\nde_DE 2 #,##0.00 ¤ [| €|-| €] ,. EUR € (null)\n1-2000000000 2-2 3 1 4\nde_DE 3 #,##0 % [| %|-| %] ,. EUR € 100\n1-2000000000 0-0 3 1 4\n0 0 1040 1 0 (null) (null) [] +∞ -∞\n3 1 0", told());
}

TEST(numbers_read, "-[NSNumberFormatter numberFromString:]") {
    for (NSString *name in @[@"en_US", @"de_DE"])
        for (int style = 0; style <= 4; style++)
            for (int lenient = 0; lenient < 2; lenient++) {
                NSNumberFormatter *f = numbers(name, (NSNumberFormatterStyle)style);
                [f setLenient:lenient];
                NSMutableArray *all = [NSMutableArray array];
                for (NSString *text in @[@"1", @"1,234.5", @"1.234,5", @"-5", @"x", @"", @"1x", @"1e3", @"1234", @" 1", @"--1"]) {
                    NSNumber *number = [f numberFromString:text];
                    [all addObject:number ? [NSString stringWithFormat:@"%@%s", number, strchr("fd", *[number objCType]) ? "d" : ""] : @"nil"];
                }
                say(@"%@ %d %d %@", name, style, lenient, [all componentsJoinedByString:@"|"]);
            }
    NSNumberFormatter *f = numbers(@"en_US", NSNumberFormatterDecimalStyle);
    say(@"%@", [f numberFromString:@"9,223,372,036,854,775,807"]);
    [f setMinimum:@2];
    [f setMaximum:@10];
    [f setZeroSymbol:@"none"];
    say(@"%@ %@ %@ %@ %@", [f numberFromString:@"1"], [f numberFromString:@"2"], [f numberFromString:@"10"], [f numberFromString:@"11"], [f numberFromString:@"none"]);
    say(@"%@ %@", [f stringFromNumber:@11], [f stringFromNumber:@1]);
    f = numbers(@"en_US", NSNumberFormatterDecimalStyle);
    [f setAllowsFloats:NO];
    say(@"%@ %@", [f numberFromString:@"1.5"], [f numberFromString:@"2"]);
    f = numbers(@"en_US", NSNumberFormatterDecimalStyle);
    id value = @"before";
    NSString *why = nil;
    say(@"%d %@ %d", [f getObjectValue:&value forString:@"1,234x" errorDescription:&why], value, why != nil);
    say(@"%d %@", [f getObjectValue:&value forString:@"" errorDescription:NULL], value);
    NSRange range = NSMakeRange(1, 6);
    NSError *error = nil;
    say(@"%d %@ %@", [f getObjectValue:&value forString:@"a1,234x" range:&range error:&error], value, NSStringFromRange(range));
    range = NSMakeRange(0, 2);
    say(@"%d %@ %ld %@", [f getObjectValue:&value forString:@"zz" range:&range error:&error], [error domain], (long)[error code], [[error userInfo] objectForKey:@"NSInvalidValue"]);
    SAYS("en_US 0 0 1|nil|nil|-5|nil|nil|nil|1000|1234|1|nil\nen_US 0 1 1|nil|nil|-5|nil|nil|nil|1000|1234|1|-1\nen_US 1 0 1|1234.5d|nil|-5|nil|nil|nil|1000|1234|1|nil\nen_US 1 1 1|1234.5d|nil|-5|nil|nil|nil|1000|1234|1|-1\nen_US 2 0 nil|nil|nil|nil|nil|nil|nil|nil|nil|nil|nil\nen_US 2 1 1|1234.5d|nil|-5|nil|nil|nil|1000|1234|1|-1\nen_US 3 0 nil|nil|nil|nil|nil|nil|nil|nil|nil|nil|nil\nen_US 3 1 0.01d|12.345d|nil|-0.05d|nil|nil|nil|10|12.34d|0.01d|-0.01d\nen_US 4 0 1|nil|nil|-5|nil|nil|nil|1000|1234|1|nil\nen_US 4 1 1|nil|nil|-5|nil|nil|nil|1000|1234|1|-1\nde_DE 0 0 1|nil|nil|-5|nil|nil|nil|1000|1234|1|nil\nde_DE 0 1 1|nil|nil|-5|nil|nil|nil|1000|1234|1|-1\nde_DE 1 0 1|nil|1234.5d|-5|nil|nil|nil|1000|1234|1|nil\nde_DE 1 1 1|nil|1234.5d|-5|nil|nil|nil|1000|1234|1|-1\nde_DE 2 0 nil|nil|nil|nil|nil|nil|nil|nil|nil|nil|nil\nde_DE 2 1 1|nil|1234.5d|-5|nil|nil|nil|1000|1234|1|-1\nde_DE 3 0 nil|nil|nil|nil|nil|nil|nil|nil|nil|nil|nil\nde_DE 3 1 0.01d|nil|12.345d|-0.05d|nil|nil|nil|10|12.34d|0.01d|-0.01d\nde_DE 4 0 1|nil|nil|-5|nil|nil|nil|1000|1234|1|nil\nde_DE 4 1 1|nil|nil|-5|nil|nil|nil|1000|1234|1|-1\n9223372036854775807\n(null) 2 10 (null) (null)\n11 1\n(null) 2\n0 before 1\n1 (null)\n1 1234 {1, 5}\n0 NSCocoaErrorDomain 2048 zz", told());
}

/* ---- Dates */

static NSDate *moment(void) { return [NSDate dateWithTimeIntervalSinceReferenceDate:612345678.987]; }
static NSDateFormatter *dates(NSString *name, NSDateFormatterStyle date, NSDateFormatterStyle time) {
    NSDateFormatter *made = [[[NSDateFormatter alloc] init] autorelease];
    [made setLocale:locale_of(name)];
    [made setTimeZone:[NSTimeZone timeZoneWithName:@"America/New_York"]];
    [made setDateStyle:date];
    [made setTimeStyle:time];
    return made;
}

TEST(date_styles, "-[NSDateFormatter stringFromDate:]") {
    for (NSString *name in @[@"en_US", @"en_GB", @"de_DE", @"ja_JP"])
        for (int date = 0; date <= 4; date++)
            for (int time = 0; time <= 2; time++) {
                if ([name isEqual:@"ja_JP"] && date == 4)
                    continue;
                NSDateFormatter *f = dates(name, (NSDateFormatterStyle)date, (NSDateFormatterStyle)time);
                say(@"%@ %d %d %@ = %@", name, date, time, plain([f dateFormat]), plain([f stringFromDate:moment()]));
            }
    say(@"%@", plain([dates(@"en_US", 4, 4) stringFromDate:moment()]));
    NSDateFormatter *f = dates(@"en_US", 1, 0);
    [f setDateFormat:@"yyyy"];
    say(@"%lu %@", (unsigned long)[f dateStyle], [f dateFormat]);
    [f setDateStyle:NSDateFormatterMediumStyle];
    say(@"%@", [f dateFormat]);
    say(@"%@ %@ %@", [f stringForObjectValue:@"a"], [f stringForObjectValue:nil], [f stringFromDate:(id _Nonnull)nil]);
    SAYS("en_US 0 0  = \nen_US 0 1 h:mm a = 4:01 AM\nen_US 0 2 h:mm:ss a = 4:01:18 AM\nen_US 1 0 M/d/yy = 5/28/20\nen_US 1 1 M/d/yy, h:mm a = 5/28/20, 4:01 AM\nen_US 1 2 M/d/yy, h:mm:ss a = 5/28/20, 4:01:18 AM\nen_US 2 0 MMM d, y = May 28, 2020\nen_US 2 1 MMM d, y 'at' h:mm a = May 28, 2020 at 4:01 AM\nen_US 2 2 MMM d, y 'at' h:mm:ss a = May 28, 2020 at 4:01:18 AM\nen_US 3 0 MMMM d, y = May 28, 2020\nen_US 3 1 MMMM d, y 'at' h:mm a = May 28, 2020 at 4:01 AM\nen_US 3 2 MMMM d, y 'at' h:mm:ss a = May 28, 2020 at 4:01:18 AM\nen_US 4 0 EEEE, MMMM d, y = Thursday, May 28, 2020\nen_US 4 1 EEEE, MMMM d, y 'at' h:mm a = Thursday, May 28, 2020 at 4:01 AM\nen_US 4 2 EEEE, MMMM d, y 'at' h:mm:ss a = Thursday, May 28, 2020 at 4:01:18 AM\nen_GB 0 0  = \nen_GB 0 1 HH:mm = 04:01\nen_GB 0 2 HH:mm:ss = 04:01:18\nen_GB 1 0 dd/MM/y = 28/05/2020\nen_GB 1 1 dd/MM/y, HH:mm = 28/05/2020, 04:01\nen_GB 1 2 dd/MM/y, HH:mm:ss = 28/05/2020, 04:01:18\nen_GB 2 0 d MMM y = 28 May 2020\nen_GB 2 1 d MMM y 'at' HH:mm = 28 May 2020 at 04:01\nen_GB 2 2 d MMM y 'at' HH:mm:ss = 28 May 2020 at 04:01:18\nen_GB 3 0 d MMMM y = 28 May 2020\nen_GB 3 1 d MMMM y 'at' HH:mm = 28 May 2020 at 04:01\nen_GB 3 2 d MMMM y 'at' HH:mm:ss = 28 May 2020 at 04:01:18\nen_GB 4 0 EEEE, d MMMM y = Thursday, 28 May 2020\nen_GB 4 1 EEEE, d MMMM y 'at' HH:mm = Thursday, 28 May 2020 at 04:01\nen_GB 4 2 EEEE, d MMMM y 'at' HH:mm:ss = Thursday, 28 May 2020 at 04:01:18\nde_DE 0 0  = \nde_DE 0 1 HH:mm = 04:01\nde_DE 0 2 HH:mm:ss = 04:01:18\nde_DE 1 0 dd.MM.yy = 28.05.20\nde_DE 1 1 dd.MM.yy, HH:mm = 28.05.20, 04:01\nde_DE 1 2 dd.MM.yy, HH:mm:ss = 28.05.20, 04:01:18\nde_DE 2 0 dd.MM.y = 28.05.2020\nde_DE 2 1 dd.MM.y, HH:mm = 28.05.2020, 04:01\nde_DE 2 2 dd.MM.y, HH:mm:ss = 28.05.2020, 04:01:18\nde_DE 3 0 d. MMMM y = 28. Mai 2020\nde_DE 3 1 d. MMMM y 'um' HH:mm = 28. Mai 2020 um 04:01\nde_DE 3 2 d. MMMM y 'um' HH:mm:ss = 28. Mai 2020 um 04:01:18\nde_DE 4 0 EEEE, d. MMMM y = Donnerstag, 28. Mai 2020\nde_DE 4 1 EEEE, d. MMMM y 'um' HH:mm = Donnerstag, 28. Mai 2020 um 04:01\nde_DE 4 2 EEEE, d. MMMM y 'um' HH:mm:ss = Donnerstag, 28. Mai 2020 um 04:01:18\nja_JP 0 0  = \nja_JP 0 1 H:mm = 4:01\nja_JP 0 2 H:mm:ss = 4:01:18\nja_JP 1 0 y/MM/dd = 2020/05/28\nja_JP 1 1 y/MM/dd H:mm = 2020/05/28 4:01\nja_JP 1 2 y/MM/dd H:mm:ss = 2020/05/28 4:01:18\nja_JP 2 0 y/MM/dd = 2020/05/28\nja_JP 2 1 y/MM/dd H:mm = 2020/05/28 4:01\nja_JP 2 2 y/MM/dd H:mm:ss = 2020/05/28 4:01:18\nja_JP 3 0 y年M月d日 = 2020年5月28日\nja_JP 3 1 y年M月d日 H:mm = 2020年5月28日 4:01\nja_JP 3 2 y年M月d日 H:mm:ss = 2020年5月28日 4:01:18\nThursday, May 28, 2020 at 4:01:18 AM Eastern Daylight Time\n1 yyyy\nMMM d, y\n(null) (null) (null)", told());
}

TEST(date_patterns, "-[NSDateFormatter setDateFormat:]") {
    NSDateFormatter *f = dates(@"en_US", 0, 0);
    for (NSString *pattern in @[@"G GGGG", @"y yy yyy yyyy yyyyy", @"Y YY YYYY u", @"Q QQ QQQ QQQQ", @"M MM MMM MMMM MMMMM", @"L LLL LLLL", @"w ww W", @"d dd D DDD F",
                                @"E EEE EEEE EEEEE EEEEEE", @"e ee eee c ccc cccc", @"h hh H HH K k", @"m mm s ss S SSS SSSSSS", @"A a", @"z zzzz", @"Z ZZZZ ZZZZZ", @"VV",
                                @"X XX XXX x xx xxx", @"O OOOO", @"'quoted' '' yyyy'T'HH", @"", @"yyyy-MM-dd HH:mm:ss Z", @"EEE, dd MMM yyyy HH:mm:ss zzz"]) {
        [f setDateFormat:pattern];
        say(@"%@ = %@", pattern, [f stringFromDate:moment()]);
    }
    [f setDateFormat:@"a MMM EEEE"];
    [f setAMSymbol:@"early"];
    [f setShortMonthSymbols:@[@"1", @"2", @"3", @"4", @"5th", @"6", @"7", @"8", @"9", @"10", @"11", @"12"]];
    say(@"%@ %@ %@", [f stringFromDate:moment()], [f AMSymbol], [f PMSymbol]);
    [f setLocale:locale_of(@"de_DE")];
    say(@"%@ %@", [f stringFromDate:moment()], [f dateFormat]);
    f = dates(@"en_US", 0, 0);
    [f setDateFormat:@"yyyy"];
    NSDateFormatter *copy = [[f copy] autorelease];
    [copy setDateFormat:@"MM"];
    say(@"%@ %@ %@", [f dateFormat], [copy dateFormat], [[copy timeZone] name]);
    [f setCalendar:[NSCalendar calendarWithIdentifier:NSCalendarIdentifierBuddhist]];
    say(@"%@", [f stringFromDate:moment()]);
    SAYS("G GGGG = AD Anno Domini\ny yy yyy yyyy yyyyy = 2020 20 2020 2020 02020\nY YY YYYY u = 2020 20 2020 2020\nQ QQ QQQ QQQQ = 2 02 Q2 2nd quarter\nM MM MMM MMMM MMMMM = 5 05 May May M\nL LLL LLLL = 5 May May\nw ww W = 22 22 5\nd dd D DDD F = 28 28 149 149 4\nE EEE EEEE EEEEE EEEEEE = Thu Thu Thursday T Th\ne ee eee c ccc cccc = 5 05 Thu 5 Thu Thursday\nh hh H HH K k = 4 04 4 04 4 4\nm mm s ss S SSS SSSSSS = 1 01 18 18 9 987 987000\nA a = 14478987 AM\nz zzzz = EDT Eastern Daylight Time\nZ ZZZZ ZZZZZ = -0400 GMT-04:00 -04:00\nVV = America/New_York\nX XX XXX x xx xxx = -04 -0400 -04:00 -04 -0400 -04:00\nO OOOO = GMT-4 GMT-04:00\n'quoted' '' yyyy'T'HH = quoted ' 2020T04\n = \nyyyy-MM-dd HH:mm:ss Z = 2020-05-28 04:01:18 -0400\nEEE, dd MMM yyyy HH:mm:ss zzz = Thu, 28 May 2020 04:01:18 EDT\nearly 5th Thursday early PM\nearly 5th Donnerstag a MMM EEEE\nyyyy MM America/New_York\n2563", told());
}

TEST(date_symbols, "The symbols of NSDateFormatter") {
    NSDateFormatter *f = dates(@"en_US", 0, 0);
#define LIST(NAME) say(@ #NAME " %@", [[f NAME] componentsJoinedByString:@" "])
    LIST(eraSymbols);
    LIST(longEraSymbols);
    LIST(monthSymbols);
    LIST(shortMonthSymbols);
    LIST(standaloneMonthSymbols);
    LIST(shortStandaloneMonthSymbols);
    LIST(veryShortMonthSymbols);
    LIST(weekdaySymbols);
    LIST(shortWeekdaySymbols);
    LIST(veryShortWeekdaySymbols);
    LIST(quarterSymbols);
    LIST(shortQuarterSymbols);
    say(@"%lu %d %d %@ %@ %@", (unsigned long)[f formatterBehavior], [f isLenient], [f doesRelativeDateFormatting], [f twoDigitStartDate], [f defaultDate],
        [[f calendar] calendarIdentifier]);
    SAYS("eraSymbols BC AD\nlongEraSymbols Before Christ Anno Domini\nmonthSymbols January February March April May June July August September October November December\nshortMonthSymbols Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec\nstandaloneMonthSymbols January February March April May June July August September October November December\nshortStandaloneMonthSymbols Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec\nveryShortMonthSymbols J F M A M J J A S O N D\nweekdaySymbols Sunday Monday Tuesday Wednesday Thursday Friday Saturday\nshortWeekdaySymbols Sun Mon Tue Wed Thu Fri Sat\nveryShortWeekdaySymbols S M T W T F S\nquarterSymbols 1st quarter 2nd quarter 3rd quarter 4th quarter\nshortQuarterSymbols Q1 Q2 Q3 Q4\n0 0 0 1950-01-01 00:00:00 +0000 (null) gregorian", told());
}

static void read_dates(NSDateFormatter *f, const char *const pairs[][2], int count) {
    for (int i = 0; i < count; i++) {
        [f setDateFormat:[NSString stringWithUTF8String:pairs[i][0]]];
        NSDate *date = [f dateFromString:[NSString stringWithUTF8String:pairs[i][1]]];
        say(@"%d %@ <- %@ = %@", [f isLenient], [f dateFormat], [NSString stringWithUTF8String:pairs[i][1]],
            date ? [NSString stringWithFormat:@"%.3f", [date timeIntervalSinceReferenceDate]] : @"nil");
    }
}
TEST(dates_read, "-[NSDateFormatter dateFromString:]") {
    static const char *const strict[][2] = {
        {"yyyy-MM-dd", "2020-02-30"}, {"yyyy-MM-dd", "2020-2-3"}, {"yyyy-MM-dd", "2020-02-03x"}, {"yyyy-MM-dd", "2020/02/03"}, {"yyyy-MM-dd", "2020-02"},
        {"yyyy-MM-dd", ""}, {"yy-MM-dd", "20-02-03"}, {"yy", "90"}, {"yy", "49"}, {"HH:mm", "13:45"}, {"HH:mm", "13.45"}, {"MM-dd", "02-29"},
        {"yyyy-MM-dd'T'HH:mm:ssZ", "2020-02-03T04:05:06+0100"}, {"yyyy-MM-dd'T'HH:mm:ssZZZZZ", "2020-02-03T04:05:06Z"}, {"yyyy-MM-dd HH:mm:ss.SSS", "2020-02-03 04:05:06.789"},
        {"MMM d, yyyy", "feb 3, 2020"}, {"MMM d, yyyy", "February 3, 2020"}, {"MMMM d, yyyy", "Feb 3, 2020"}, {"h:mm a", "3:04 PM"}, {"h:mm a", "13:04 PM"}, {"HH", "25"},
        {"yyyy-MM-dd HH:mm z", "2020-02-03 04:05 PST"}, {"EEE, dd MMM yyyy HH:mm:ss zzz", "Mon, 03 Feb 2020 04:05:06 GMT"}, {"D yyyy", "40 2020"}, {"yyyyMMddHHmmss", "20200203040506"},
        {"dd-MMM-yyyy", "3 Feb 2020"}, {"yyyy-MM-dd", "2020:02:03"}};
    read_dates(dates(@"en_US", 0, 0), strict, sizeof strict / sizeof *strict);
    static const char *const lenient[][2] = {{"yyyy-MM-dd", "2020-02-30"}, {"yyyy-MM-dd", "2020-13-01"}, {"yyyy-MM-dd", "2020-02-03x"}, {"h:mm a", "13:04 PM"}, {"yyyy-MM-dd", "tomorrow"}};
    NSDateFormatter *f = dates(@"en_US", 0, 0);
    [f setLenient:YES];
    read_dates(f, lenient, sizeof lenient / sizeof *lenient);
    f = dates(@"en_US", 0, 0);
    [f setDefaultDate:[NSDate dateWithTimeIntervalSinceReferenceDate:0]];
    static const char *const partial[][2] = {{"HH:mm", "13:45"}, {"MM-dd", "02-28"}};
    read_dates(f, partial, 2);
    f = dates(@"en_US", 0, 0);
    [f setTwoDigitStartDate:[NSDate dateWithTimeIntervalSince1970:0]];
    static const char *const years[][2] = {{"yy", "69"}, {"yy", "70"}};
    read_dates(f, years, 2);
    static const char *const german[][2] = {{"d. MMMM yyyy", "3. M\xc3\xa4rz 2020"}};
    read_dates(dates(@"de_DE", 0, 0), german, 1);
    f = dates(@"en_US", 0, 0);
    [f setDateFormat:@"yyyy-MM-dd"];
    NSRange range = NSMakeRange(1, 12);
    NSError *error = nil;
    id value = nil;
    say(@"%d %@ %@", [f getObjectValue:&value forString:@"x2020-02-03xx" range:&range error:&error], value, NSStringFromRange(range));
    say(@"%d %@", [f getObjectValue:&value forString:@"zz" errorDescription:NULL], [f dateFromString:(id _Nonnull)nil]);
    SAYS("0 yyyy-MM-dd <- 2020-02-30 = nil\n0 yyyy-MM-dd <- 2020-2-3 = 602398800.000\n0 yyyy-MM-dd <- 2020-02-03x = nil\n0 yyyy-MM-dd <- 2020/02/03 = 602398800.000\n0 yyyy-MM-dd <- 2020-02 = nil\n0 yyyy-MM-dd <-  = nil\n0 yy-MM-dd <- 20-02-03 = 602398800.000\n0 yy <- 90 = -347137200.000\n0 yy <- 49 = 1514782800.000\n0 HH:mm <- 13:45 = -31554900.000\n0 HH:mm <- 13.45 = -31554900.000\n0 MM-dd <- 02-29 = -26506800.000\n0 yyyy-MM-dd'T'HH:mm:ssZ <- 2020-02-03T04:05:06+0100 = 602391906.000\n0 yyyy-MM-dd'T'HH:mm:ssZZZZZ <- 2020-02-03T04:05:06Z = 602395506.000\n0 yyyy-MM-dd HH:mm:ss.SSS <- 2020-02-03 04:05:06.789 = 602413506.789\n0 MMM d, yyyy <- feb 3, 2020 = 602398800.000\n0 MMM d, yyyy <- February 3, 2020 = 602398800.000\n0 MMMM d, yyyy <- Feb 3, 2020 = 602398800.000\n0 h:mm a <- 3:04 PM = -31550160.000\n0 h:mm a <- 13:04 PM = nil\n0 HH <- 25 = nil\n0 yyyy-MM-dd HH:mm z <- 2020-02-03 04:05 PST = 602424300.000\n0 EEE, dd MMM yyyy HH:mm:ss zzz <- Mon, 03 Feb 2020 04:05:06 GMT = 602395506.000\n0 D yyyy <- 40 2020 = 602917200.000\n0 yyyyMMddHHmmss <- 20200203040506 = 602413506.000\n0 dd-MMM-yyyy <- 3 Feb 2020 = 602398800.000\n0 yyyy-MM-dd <- 2020:02:03 = nil\n1 yyyy-MM-dd <- 2020-02-30 = 604731600.000\n1 yyyy-MM-dd <- 2020-13-01 = 631170000.000\n1 yyyy-MM-dd <- 2020-02-03x = nil\n1 h:mm a <- 13:04 PM = -31514160.000\n1 yyyy-MM-dd <- tomorrow = nil\n0 HH:mm <- 13:45 = -18900.000\n0 MM-dd <- 02-28 = -26524800.000\n0 yy <- 69 = 2145934800.000\n0 yy <- 70 = -978289200.000\n0 d. MMMM yyyy <- 3. März 2020 = 604904400.000\n1 2020-02-03 05:00:00 +0000 {1, 10}\n0 (null)", told());
}

TEST(date_templates, "+[NSDateFormatter dateFormatFromTemplate:options:locale:]") {
    for (NSString *name in @[@"en_US", @"en_GB", @"de_DE", @"ja_JP"]) {
        NSMutableArray *all = [NSMutableArray array];
        for (NSString *template in @[@"yMd", @"yMMMd", @"MMMM", @"MMMMd", @"jm", @"j", @"Hm", @"yMMMdjm", @"yQQQ", @"d", @"", @"jms"])
            [all addObject:plain([NSDateFormatter dateFormatFromTemplate:template options:0 locale:locale_of(name)])];
        say(@"%@ %@", name, [all componentsJoinedByString:@" | "]);
    }
    NSDateFormatter *f = dates(@"en_US", 0, 0);
    [f setLocalizedDateFormatFromTemplate:@"yMMMd"];
    say(@"%@", [f stringFromDate:moment()]);
    SAYS("en_US M/d/y | MMM d, y | LLLL | MMMM d | h:mm a | h a | HH:mm | MMM d, y 'at' h:mm a | QQQ y | d |  | h:mm:ss a\nen_GB dd/MM/y | d MMM y | LLLL | d MMMM | HH:mm | HH | HH:mm | d MMM y 'at' HH:mm | QQQ y | d |  | HH:mm:ss\nde_DE d.M.y | d. MMM y | LLLL | d. MMMM | HH:mm | HH 'Uhr' | HH:mm | d. MMM y, HH:mm | QQQ y | d |  | HH:mm:ss\nja_JP y/M/d | y年M月d日 | M月 | M月d日 | H:mm | H時 | H:mm | y年M月d日 H:mm | y/QQQ | d日 |  | H:mm:ss\nMay 28, 2020", told());
}

TEST(relative_dates, "-[NSDateFormatter setDoesRelativeDateFormatting:]") {
    NSDateFormatter *f = dates(@"en_US", NSDateFormatterShortStyle, NSDateFormatterNoStyle);
    [f setDoesRelativeDateFormatting:YES];
    /* Noon of the days, so that the clock does not matter; midnight may still pass between the lines. */
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    [calendar setTimeZone:[f timeZone]];
    NSDate *noon = [[calendar startOfDayForDate:[NSDate date]] dateByAddingTimeInterval:43200];
    say(@"%@ %@ %@", [f stringFromDate:noon], [f stringFromDate:[noon dateByAddingTimeInterval:-86400]], [f stringFromDate:[noon dateByAddingTimeInterval:86400]]);
    say(@"%@ %@", [f stringFromDate:moment()], [f dateFormat]);
    SAYS("Today Yesterday Tomorrow\n5/28/20 M/d/yy", told());
}

TEST(core_formatter, "CFDateFormatter") {
    CFDateFormatterRef f = CFDateFormatterCreate(NULL, (CFLocaleRef)locale_of(@"en_US"), kCFDateFormatterMediumStyle, kCFDateFormatterNoStyle);
    CFDateFormatterSetProperty(f, kCFDateFormatterTimeZone, (CFTypeRef)[NSTimeZone timeZoneWithName:@"GMT"]);
    say(@"%@ %ld %ld", (id)CFDateFormatterGetFormat(f), (long)CFDateFormatterGetDateStyle(f), (long)CFDateFormatterGetTimeStyle(f));
    say(@"%@", [(id)CFDateFormatterCreateStringWithAbsoluteTime(NULL, f, 0) autorelease]);
    CFDateFormatterSetFormat(f, CFSTR("yyyy"));
    say(@"%@", [(id)CFDateFormatterCreateStringWithDate(NULL, f, (CFDateRef)moment()) autorelease]);
    CFRange range = CFRangeMake(1, 5);
    CFAbsoluteTime time = 5;
    say(@"%d %g", CFDateFormatterGetAbsoluteTimeFromString(f, CFSTR("zz"), NULL, &time), time);
    say(@"%@ %ld %ld", [(id)CFDateFormatterCreateDateFromString(NULL, f, CFSTR("x2001x"), &range) autorelease], (long)range.location, (long)range.length);
    say(@"%@", [(id)CFDateFormatterCopyProperty(f, kCFDateFormatterCalendarName) autorelease]);
    say(@"%@", [[(id)CFDateFormatterCopyProperty(f, kCFDateFormatterShortWeekdaySymbols) autorelease] componentsJoinedByString:@" "]);
    say(@"%@", [(id)CFDateFormatterCreateDateFormatFromTemplate(NULL, CFSTR("yMMMd"), 0, (CFLocaleRef)locale_of(@"de_DE")) autorelease]);
    EXPECT(CFGetTypeID(f) == CFDateFormatterGetTypeID());
    CFRelease(f);
    SAYS("MMM d, y 2 0\nJan 1, 2001\n2020\n0 5\n2001-01-01 00:00:00 +0000 1 4\ngregorian\nSun Mon Tue Wed Thu Fri Sat\nd. MMM y", told());
}

/* ---- ISO 8601 */

TEST(iso_8601, "NSISO8601DateFormatter") {
    NSISO8601DateFormatter *f = [[[NSISO8601DateFormatter alloc] init] autorelease];
    say(@"%lu %@ %@", (unsigned long)[f formatOptions], [[f timeZone] name], [f stringFromDate:moment()]);
    [f setTimeZone:[NSTimeZone timeZoneWithName:@"Asia/Kolkata"]];
    static const NSUInteger options[] = {1, 32, 64, 115, 1907, 3955, 2035, 275, 1843, 1651, 883, 1395, 1906, 0, 2592, 17, 21, 277, 273, 1911, 6, 288};
    for (size_t i = 0; i < sizeof options / sizeof *options; i++) {
        [f setFormatOptions:options[i]];
        NSString *text = [f stringFromDate:moment()];
        NSDate *back = [f dateFromString:text];
        say(@"%lu %@ %@", (unsigned long)options[i], text, back ? [NSString stringWithFormat:@"%.3f", [back timeIntervalSinceReferenceDate]] : @"nil");
    }
    TRY([f setFormatOptions:8]);
    [f setFormatOptions:NSISO8601DateFormatWithInternetDateTime];
    for (NSString *text in @[@"2020-02-03T04:05:06Z", @"2020-02-03T04:05:06+01:00", @"2020-02-03T04:05:06-0130", @"2020-02-03T04:05:06", @"2020-02-03 04:05:06Z", @"20200203T040506Z",
                             @"2020-02-03T04:05:06.123Z", @"2020-02-30T04:05:06Z", @"2020-02-03T04:05:06Zx", @"", @"2020-2-3T4:5:6Z", @"1583-01-01T00:00:00Z"])
        say(@"%@ = %@", text, [f dateFromString:text]);
    [f setFormatOptions:NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds];
    say(@"%@ %.3f", [f dateFromString:@"2020-02-03T04:05:06Z"], [[f dateFromString:@"2020-02-03T04:05:06.123456Z"] timeIntervalSinceReferenceDate]);
    say(@"%@", [NSISO8601DateFormatter stringFromDate:[NSDate dateWithTimeIntervalSinceReferenceDate:-1e10] timeZone:[NSTimeZone timeZoneForSecondsFromGMT:-3600]
                                        formatOptions:NSISO8601DateFormatWithInternetDateTime]);
    [f setTimeZone:nil];
    say(@"%@ %@ %@", [[f timeZone] name], [f stringForObjectValue:@"a"], [f stringFromDate:(id _Nonnull)nil]);
    SAYS("1907 GMT 2020-05-28T08:01:18Z\n1  nil\n32  nil\n64  nil\n115 20200528T133118+0530 612345678.000\n1907 2020-05-28T13:31:18+05:30 612345678.000\n3955 2020-05-28T13:31:18.987+05:30 612345678.987\n2035 2020-05-28 13:31:18+05:30 612345678.000\n275 2020-05-28 612297000.000\n1843 2020-05-28T13:31:18 612345678.000\n1651 20200528T13:31:18+05:30 612345678.000\n883 2020-05-28T13:31:18+0530 612345678.000\n1395 2020-05-28T133118+05:30 612345678.000\n1906 05-28T13:31:18+05:30 -18806322.000\n0  nil\n2592 13:31:18.987 -31593521.013\n17 2020149 612297000.000\n21 2020W2204 612297000.000\n277 2020-W22-04 612297000.000\n273 2020-149 612297000.000\n1911 2020-05-28T13:31:18+05:30 612345678.000\n6 05W22 -18768600.000\n288 133118 -31593522.000\nNSInternalInconsistencyException\n2020-02-03T04:05:06Z = 2020-02-03 04:05:06 +0000\n2020-02-03T04:05:06+01:00 = 2020-02-03 03:05:06 +0000\n2020-02-03T04:05:06-0130 = 2020-02-03 05:35:06 +0000\n2020-02-03T04:05:06 = (null)\n2020-02-03 04:05:06Z = (null)\n20200203T040506Z = (null)\n2020-02-03T04:05:06.123Z = (null)\n2020-02-30T04:05:06Z = 2020-03-01 04:05:06 +0000\n2020-02-03T04:05:06Zx = 2020-02-03 04:05:06 +0000\n = (null)\n2020-2-3T4:5:6Z = 2020-02-03 04:05:06 +0000\n1583-01-01T00:00:00Z = 1583-01-01 00:00:00 +0000\n(null) 602395506.123\n1684-02-11T05:13:20-01:00\nGMT (null) (null)", told());
}

/* ---- Bytes and units */

TEST(byte_counts, "NSByteCountFormatter") {
    static const long long counts[] = {0, 1, -1, 512, 999, 1000, 1023, 1024, 1500, 2500, 12345, 999499, 999500, 1000000, 1048575, 1234567, 12345678901LL, 1234567890123LL, LLONG_MAX, -1500};
#define COUNTS(...)                                                                        \
    do {                                                                                   \
        NSByteCountFormatter *b = [[[NSByteCountFormatter alloc] init] autorelease];       \
        __VA_ARGS__;                                                                       \
        NSMutableArray *all = [NSMutableArray array];                                      \
        for (size_t i = 0; i < sizeof counts / sizeof *counts; i++)                        \
            [all addObject:[b stringFromByteCount:counts[i]]];                             \
        say(@"%@: %@", @ #__VA_ARGS__, [all componentsJoinedByString:@"|"]);               \
    } while (0)
    COUNTS([b setCountStyle:NSByteCountFormatterCountStyleFile]);
    COUNTS([b setCountStyle:NSByteCountFormatterCountStyleMemory]);
    COUNTS([b setAllowsNonnumericFormatting:NO]);
    COUNTS([b setIncludesUnit:NO]);
    COUNTS([b setIncludesCount:NO]);
    COUNTS([b setIncludesActualByteCount:YES]);
    COUNTS([b setAdaptive:NO]);
    COUNTS([b setZeroPadsFractionDigits:YES]);
    COUNTS([b setAllowedUnits:NSByteCountFormatterUseBytes]);
    COUNTS([b setAllowedUnits:NSByteCountFormatterUseKB]);
    COUNTS([b setAllowedUnits:NSByteCountFormatterUseMB]);
    COUNTS([b setAllowedUnits:NSByteCountFormatterUseKB | NSByteCountFormatterUseGB]);
    say(@"%@", [NSByteCountFormatter stringFromByteCount:1234567 countStyle:NSByteCountFormatterCountStyleBinary]);
    NSByteCountFormatter *b = [[[NSByteCountFormatter alloc] init] autorelease];
    say(@"%@ %@", [b stringForObjectValue:@1000], [b stringForObjectValue:@"a"]);
    say(@"%@", [b stringFromMeasurement:[[[NSMeasurement alloc] initWithDoubleValue:3 unit:[NSUnitInformationStorage megabytes]] autorelease]]);
    SAYS("[b setCountStyle:NSByteCountFormatterCountStyleFile]: Zero KB|1 byte|-1 byte|512 bytes|999 bytes|1 KB|1 KB|1 KB|2 KB|3 KB|12 KB|999 KB|1 MB|1 MB|1 MB|1.2 MB|12.35 GB|1.23 TB|9.22 EB|-2 KB\n[b setCountStyle:NSByteCountFormatterCountStyleMemory]: Zero KB|1 byte|-1 byte|512 bytes|999 bytes|1,000 bytes|1,023 bytes|1 KB|1 KB|2 KB|12 KB|976 KB|976 KB|977 KB|1 MB|1.2 MB|11.5 GB|1.12 TB|8 EB|-1 KB\n[b setAllowsNonnumericFormatting:NO]: 0 bytes|1 byte|-1 byte|512 bytes|999 bytes|1 KB|1 KB|1 KB|2 KB|3 KB|12 KB|999 KB|1 MB|1 MB|1 MB|1.2 MB|12.35 GB|1.23 TB|9.22 EB|-2 KB\n[b setIncludesUnit:NO]: 0|1|-1|512|999|1|1|1|2|3|12|999|1|1|1|1.2|12.35|1.23|9.22|-2\n[b setIncludesCount:NO]: bytes|byte|byte|bytes|bytes|KB|KB|KB|KB|KB|KB|KB|MB|MB|MB|MB|GB|TB|EB|KB\n[b setIncludesActualByteCount:YES]: Zero KB|1 byte|-1 byte|512 bytes|999 bytes|1 KB (1,000 bytes)|1 KB (1,023 bytes)|1 KB (1,024 bytes)|2 KB (1,500 bytes)|3 KB (2,500 bytes)|12 KB (12,345 bytes)|999 KB (999,499 bytes)|1 MB (999,500 bytes)|1 MB (1,000,000 bytes)|1 MB (1,048,575 bytes)|1.2 MB (1,234,567 bytes)|12.35 GB (12,345,678,901 bytes)|1.23 TB (1,234,567,890,123 bytes)|9.22 EB (9,223,372,036,854,775,807 bytes)|-2 KB (-1,500 bytes)\n[b setAdaptive:NO]: Zero KB|1 byte|-1 byte|512 bytes|999 bytes|1 KB|1.02 KB|1.02 KB|1.5 KB|2.5 KB|12.3 KB|999 KB|1 MB|1 MB|1.05 MB|1.23 MB|12.3 GB|1.23 TB|9.22 EB|-1.5 KB\n[b setZeroPadsFractionDigits:YES]: Zero KB|1 byte|-1 byte|512 bytes|999 bytes|1 KB|1 KB|1 KB|2 KB|3 KB|12 KB|999 KB|1.0 MB|1.0 MB|1.0 MB|1.2 MB|12.35 GB|1.23 TB|9.22 EB|-2 KB\n[b setAllowedUnits:NSByteCountFormatterUseBytes]: Zero bytes|1 byte|-1 byte|512 bytes|999 bytes|1,000 bytes|1,023 bytes|1,024 bytes|1,500 bytes|2,500 bytes|12,345 bytes|999,499 bytes|999,500 bytes|1,000,000 bytes|1,048,575 bytes|1,234,567 bytes|12,345,678,901 bytes|1,234,567,890,123 bytes|9,223,372,036,854,775,807 bytes|-1,500 bytes\n[b setAllowedUnits:NSByteCountFormatterUseKB]: Zero KB|0 KB|-0 KB|1 KB|1 KB|1 KB|1 KB|1 KB|2 KB|3 KB|12 KB|999 KB|1,000 KB|1,000 KB|1,049 KB|1,235 KB|12,345,679 KB|1,234,567,890 KB|9,223,372,036,854,776 KB|-2 KB\n[b setAllowedUnits:NSByteCountFormatterUseMB]: Zero KB|0 MB|-0 MB|0 MB|0 MB|0 MB|0 MB|0 MB|0 MB|0 MB|0 MB|1 MB|1 MB|1 MB|1 MB|1.2 MB|12,345.7 MB|1,234,567.9 MB|9,223,372,036,854.8 MB|-0 MB\n[b setAllowedUnits:NSByteCountFormatterUseKB | NSByteCountFormatterUseGB]: Zero KB|0 KB|-0 KB|1 KB|1 KB|1 KB|1 KB|1 KB|2 KB|3 KB|12 KB|999 KB|1,000 KB|1,000 KB|1,049 KB|1,235 KB|12.35 GB|1,234.57 GB|9,223,372,036.85 GB|-2 KB\n1.2 MB\n1 KB (null)\n3 MB", told());
}

static NSMeasurement *measure(double value, NSUnit *unit) { return [[[NSMeasurement alloc] initWithDoubleValue:value unit:unit] autorelease]; }
#define AMOUNT(MEASUREMENT)                                       \
    do {                                                          \
        NSMeasurement *it = (MEASUREMENT);                        \
        say(@"%.10g %@", [it doubleValue], [[it unit] symbol]);   \
    } while (0)

TEST(measurements, "NSMeasurement") {
    NSMeasurement *two = measure(2, [NSUnitLength kilometers]), *same = measure(2000, [NSUnitLength meters]);
    say(@"%d %d %d", [two isEqual:same], [two isEqual:measure(2, [NSUnitLength kilometers])], [two canBeConvertedToUnit:[NSUnitMass kilograms]]);
    AMOUNT([two measurementByAddingMeasurement:same]);
    AMOUNT([two measurementByAddingMeasurement:two]);
    AMOUNT([two measurementBySubtractingMeasurement:same]);
    AMOUNT([two measurementByConvertingToUnit:[NSUnitLength miles]]);
    AMOUNT([measure(100, [NSUnitTemperature celsius]) measurementByConvertingToUnit:[NSUnitTemperature fahrenheit]]);
    AMOUNT([measure(30, [NSUnitFuelEfficiency milesPerGallon]) measurementByConvertingToUnit:[NSUnitFuelEfficiency litersPer100Kilometers]]);
    AMOUNT([measure(5, [NSUnitDuration milliseconds]) measurementByConvertingToUnit:[NSUnitDuration seconds]]);
    AMOUNT([measure(2, [NSUnitAcceleration gravity]) measurementByConvertingToUnit:[NSUnitAcceleration metersPerSecondSquared]]);
    AMOUNT([measure(1, [NSUnitInformationStorage mebibytes]) measurementByConvertingToUnit:[NSUnitInformationStorage bits]]);
    TRY([two measurementByConvertingToUnit:[NSUnitMass kilograms]]);
    TRY([two measurementByAddingMeasurement:measure(1, [NSUnitMass grams])]);
    TRY([NSDimension baseUnit]);
    NSUnitLength *own = [[[NSUnitLength alloc] initWithSymbol:@"m" converter:[[[NSUnitConverterLinear alloc] initWithCoefficient:1] autorelease]] autorelease];
    say(@"%d %d %d %@", [own isEqual:[NSUnitLength meters]], [NSUnitLength meters] == [NSUnitLength meters], [own isEqual:[NSUnitLength feet]], [[NSUnitLength baseUnit] symbol]);
    say(@"%g %g", [[own converter] baseUnitValueFromValue:3], [[[[NSUnitConverter alloc] init] autorelease] baseUnitValueFromValue:3]);
    SAYS("0 1 0\n4000 m\n4 km\n0 m\n1.242742384 mi\n212 °F\n7.8405 L/100km\n0.005 s\n19.62 m/s²\n8388608 bit\nNSInvalidArgumentException\nNSInvalidArgumentException\nNSInvalidArgumentException\n1 1 0 m\n3 3", told());
}

TEST(measurement_texts, "NSMeasurementFormatter") {
    NSArray *all = @[measure(1500, [NSUnitLength meters]), measure(1, [NSUnitLength miles]), measure(250, [NSUnitDuration milliseconds]), measure(90, [NSUnitDuration seconds]),
                     measure(20, [NSUnitTemperature celsius]), measure(1.5, [NSUnitMass kilograms]), measure(1234.5678, [NSUnitInformationStorage megabytes]),
                     measure(3, [[[NSUnit alloc] initWithSymbol:@"zz"] autorelease]), measure(50, [NSUnitSpeed kilometersPerHour]), measure(2, [NSUnitDuration hours]),
                     measure(0, [NSUnitAngle degrees]), measure(-1, [NSUnitVolume liters])];
    for (NSString *name in @[@"en_US", @"de_DE"])
        for (NSUInteger options = 0; options < 8; options++)
            for (int style = 2; style <= 3; style++) {
                NSMeasurementFormatter *f = [[[NSMeasurementFormatter alloc] init] autorelease];
                [f setLocale:locale_of(name)];
                [f setUnitOptions:options];
                [f setUnitStyle:(NSFormattingUnitStyle)style];
                NSMutableArray *texts = [NSMutableArray array];
                for (NSMeasurement *each in all)
                    [texts addObject:plain([f stringFromMeasurement:each])];
                say(@"%@ %lu %d %@", name, (unsigned long)options, style, [texts componentsJoinedByString:@"|"]);
            }
    NSMeasurementFormatter *f = [[[NSMeasurementFormatter alloc] init] autorelease];
    [f setLocale:locale_of(@"en_US")];
    say(@"%lu %ld %@ %@", (unsigned long)[f unitOptions], (long)[f unitStyle], [f stringFromUnit:[NSUnitLength meters]], [f stringForObjectValue:@"a"]);
    f = [[[NSMeasurementFormatter alloc] init] autorelease];
    [f setLocale:locale_of(@"en_US")];
    [[f numberFormatter] setMaximumFractionDigits:0];
    say(@"%@", [f stringFromMeasurement:measure(1.7, [NSUnitDuration seconds])]);
    SAYS("en_US 0 2 0.932 mi|1 mi|0.25 sec|90 sec|68°F|3.307 lb|1,234.568 MB|3 zz|31.069 mph|7,200 sec|0 deg|-0.264 gal\nen_US 0 3 0.932 miles|1 mile|0.25 seconds|90 seconds|68 degrees Fahrenheit|3.307 pounds|1,234.568 megabytes|3 zz|31.069 miles per hour|7,200 seconds|0 degrees|-0.264 gallons\nen_US 1 2 1,500 m|1 mi|250 ms|90 sec|20°C|1.5 kg|1,234.568 MB|3 zz|50 km/h|2 hr|0 deg|-1 L\nen_US 1 3 1,500 meters|1 mile|250 milliseconds|90 seconds|20 degrees Celsius|1.5 kilograms|1,234.568 megabytes|3 zz|50 kilometers per hour|2 hours|0 degrees|-1 liter\nen_US 2 2 0.932 mi|1 mi|0.25 sec|1.5 min|68°F|3.307 lb|1.235 GB|3 zz|31.069 mph|2 hr|0 deg|-33.814 fl oz\nen_US 2 3 0.932 miles|1 mile|0.25 seconds|1.5 minutes|68 degrees Fahrenheit|3.307 pounds|1.235 gigabytes|3 zz|31.069 miles per hour|2 hours|0 degrees|-33.814 fluid ounces\nen_US 3 2 1.5 km|1 mi|0.25 sec|1.5 min|20°C|1.5 kg|1.235 GB|3 zz|50 km/h|2 hr|0 deg|-100 cL\nen_US 3 3 1.5 kilometers|1 mile|0.25 seconds|1.5 minutes|20 degrees Celsius|1.5 kilograms|1.235 gigabytes|3 zz|50 kilometers per hour|2 hours|0 degrees|-100 centiliters\nen_US 4 2 0.932 mi|1 mi|0.25 sec|90 sec|20°|3.307 lb|1,234.568 MB|3 zz|31.069 mph|7,200 sec|0 deg|-0.264 gal\nen_US 4 3 0.932 miles|1 mile|0.25 seconds|90 seconds|20 degrees|3.307 pounds|1,234.568 megabytes|3 zz|31.069 miles per hour|7,200 seconds|0 degrees|-0.264 gallons\nen_US 5 2 1,500 m|1 mi|250 ms|90 sec|20°|1.5 kg|1,234.568 MB|3 zz|50 km/h|2 hr|0 deg|-1 L\nen_US 5 3 1,500 meters|1 mile|250 milliseconds|90 seconds|20 degrees|1.5 kilograms|1,234.568 megabytes|3 zz|50 kilometers per hour|2 hours|0 degrees|-1 liter\nen_US 6 2 0.932 mi|1 mi|0.25 sec|1.5 min|20°|3.307 lb|1.235 GB|3 zz|31.069 mph|2 hr|0 deg|-33.814 fl oz\nen_US 6 3 0.932 miles|1 mile|0.25 seconds|1.5 minutes|20 degrees|3.307 pounds|1.235 gigabytes|3 zz|31.069 miles per hour|2 hours|0 degrees|-33.814 fluid ounces\nen_US 7 2 1.5 km|1 mi|0.25 sec|1.5 min|20°|1.5 kg|1.235 GB|3 zz|50 km/h|2 hr|0 deg|-100 cL\nen_US 7 3 1.5 kilometers|1 mile|0.25 seconds|1.5 minutes|20 degrees|1.5 kilograms|1.235 gigabytes|3 zz|50 kilometers per hour|2 hours|0 degrees|-100 centiliters\nde_DE 0 2 1,5 km|1,609 km|0,25 Sek.|90 Sek.|20 °C|1,5 kg|1.234,568 MB|3 zz|50 km/h|7.200 Sek.|0°|-1 l\nde_DE 0 3 1,5 Kilometer|1,609 Kilometer|0,25 Sekunden|90 Sekunden|20 Grad Celsius|1,5 Kilogramm|1.234,568 Megabyte|3 zz|50 Kilometer pro Stunde|7.200 Sekunden|0 Grad|-1 Liter\nde_DE 1 2 1.500 m|1 mi|250 ms|90 Sek.|20 °C|1,5 kg|1.234,568 MB|3 zz|50 km/h|2 Std.|0°|-1 l\nde_DE 1 3 1.500 Meter|1 Meile|250 Millisekunden|90 Sekunden|20 Grad Celsius|1,5 Kilogramm|1.234,568 Megabyte|3 zz|50 Kilometer pro Stunde|2 Stunden|0 Grad|-1 Liter\nde_DE 2 2 1,5 km|1,609 km|0,25 Sek.|1,5 Min.|20 °C|1,5 kg|1,235 GB|3 zz|50 km/h|2 Std.|0°|-100 cl\nde_DE 2 3 1,5 Kilometer|1,609 Kilometer|0,25 Sekunden|1,5 Minuten|20 Grad Celsius|1,5 Kilogramm|1,235 Gigabyte|3 zz|50 Kilometer pro Stunde|2 Stunden|0 Grad|-100 Zentiliter\nde_DE 3 2 1,5 km|1 mi|0,25 Sek.|1,5 Min.|20 °C|1,5 kg|1,235 GB|3 zz|50 km/h|2 Std.|0°|-100 cl\nde_DE 3 3 1,5 Kilometer|1 Meile|0,25 Sekunden|1,5 Minuten|20 Grad Celsius|1,5 Kilogramm|1,235 Gigabyte|3 zz|50 Kilometer pro Stunde|2 Stunden|0 Grad|-100 Zentiliter\nde_DE 4 2 1,5 km|1,609 km|0,25 Sek.|90 Sek.|20°|1,5 kg|1.234,568 MB|3 zz|50 km/h|7.200 Sek.|0°|-1 l\nde_DE 4 3 1,5 Kilometer|1,609 Kilometer|0,25 Sekunden|90 Sekunden|20 Grad|1,5 Kilogramm|1.234,568 Megabyte|3 zz|50 Kilometer pro Stunde|7.200 Sekunden|0 Grad|-1 Liter\nde_DE 5 2 1.500 m|1 mi|250 ms|90 Sek.|20°|1,5 kg|1.234,568 MB|3 zz|50 km/h|2 Std.|0°|-1 l\nde_DE 5 3 1.500 Meter|1 Meile|250 Millisekunden|90 Sekunden|20 Grad|1,5 Kilogramm|1.234,568 Megabyte|3 zz|50 Kilometer pro Stunde|2 Stunden|0 Grad|-1 Liter\nde_DE 6 2 1,5 km|1,609 km|0,25 Sek.|1,5 Min.|20°|1,5 kg|1,235 GB|3 zz|50 km/h|2 Std.|0°|-100 cl\nde_DE 6 3 1,5 Kilometer|1,609 Kilometer|0,25 Sekunden|1,5 Minuten|20 Grad|1,5 Kilogramm|1,235 Gigabyte|3 zz|50 Kilometer pro Stunde|2 Stunden|0 Grad|-100 Zentiliter\nde_DE 7 2 1,5 km|1 mi|0,25 Sek.|1,5 Min.|20°|1,5 kg|1,235 GB|3 zz|50 km/h|2 Std.|0°|-100 cl\nde_DE 7 3 1,5 Kilometer|1 Meile|0,25 Sekunden|1,5 Minuten|20 Grad|1,5 Kilogramm|1,235 Gigabyte|3 zz|50 Kilometer pro Stunde|2 Stunden|0 Grad|-100 Zentiliter\n0 2 meters (null)\n2 sec", told());
}

/* ---- Others */

@interface Reversed : NSFormatter
@end
@implementation Reversed
- (NSString *)stringForObjectValue:(id)object { return [object description]; }
- (BOOL)getObjectValue:(id *)object forString:(NSString *)string errorDescription:(NSString **)error {
    if (![string length]) {
        *error = @"nothing";
        return NO;
    }
    *object = string;
    return YES;
}
@end

TEST(own_formatters, "NSFormatter") {
    NSFormatter *bare = [[[NSFormatter alloc] init] autorelease];
    id value = nil;
    NSString *why = nil;
    TRY([bare stringForObjectValue:@1]);
    TRY([bare editingStringForObjectValue:@1]);
    TRY([bare getObjectValue:&value forString:@"a" errorDescription:&why]);
    say(@"%@", [bare attributedStringForObjectValue:@1 withDefaultAttributes:@{}]);
    Reversed *own = [[[Reversed alloc] init] autorelease];
    say(@"%@", [own editingStringForObjectValue:@7]);
    NSString *partial = @"ab";
    NSRange range = NSMakeRange(2, 0);
    say(@"%d %@", [own isPartialStringValid:&partial proposedSelectedRange:&range originalString:@"a" originalSelectedRange:NSMakeRange(1, 0) errorDescription:&why], partial);
    NSNumberFormatter *f = numbers(@"en_US", NSNumberFormatterDecimalStyle);
    [f setTextAttributesForNegativeValues:@{@"red": @1}];
    say(@"%@", [f attributedStringForObjectValue:@-3 withDefaultAttributes:@{@"all": @2}]);
    say(@"%@", [f attributedStringForObjectValue:@3 withDefaultAttributes:@{@"all": @2}]);
    SAYS("NSInvalidArgumentException\nNSInvalidArgumentException\nNSInvalidArgumentException\n(null)\n7\n1 ab\n-3{ all = 2; red = 1; }\n3{ all = 2; }", told());
}

static void tell_transform(NSAffineTransform *transform) {
    NSAffineTransformStruct t = [transform transformStruct];
    double all[] = {t.m11, t.m12, t.m21, t.m22, t.tX, t.tY};
    NSMutableArray *texts = [NSMutableArray array];
    for (int i = 0; i < 6; i++)
        [texts addObject:[NSString stringWithFormat:@"%.6g", fabs(all[i]) < 1e-9 ? 0 : all[i]]];
    say(@"%@", [texts componentsJoinedByString:@" "]);
}
TEST(transforms, "NSAffineTransform") {
    NSAffineTransform *t = [NSAffineTransform transform];
    tell_transform(t);
    [t translateXBy:3 yBy:4];
    [t scaleBy:2];
    tell_transform(t);
    [t rotateByDegrees:90];
    tell_transform(t);
    [t scaleXBy:2 yBy:3];
    [t rotateByRadians:1];
    tell_transform(t);
    NSPoint point = [t transformPoint:NSMakePoint(1, 2)];
    NSSize size = [t transformSize:NSMakeSize(1, 2)];
    say(@"%.6g %.6g %.6g %.6g", point.x, point.y, size.width, size.height);
    NSAffineTransform *back = [[t copy] autorelease];
    say(@"%d", [back isEqual:t]);
    [back invert];
    tell_transform(back);
    [back appendTransform:t];
    tell_transform(back);
    NSAffineTransform *move = [NSAffineTransform transform], *grow = [NSAffineTransform transform];
    [move translateXBy:1 yBy:2];
    [grow scaleBy:3];
    NSAffineTransform *first = [[[NSAffineTransform alloc] initWithTransform:move] autorelease];
    [first prependTransform:grow];
    tell_transform(first);
    [move appendTransform:grow];
    tell_transform(move);
    [grow scaleBy:0];
    TRY([grow invert]);
    SAYS("1 0 0 1 0 0\n2 0 0 2 3 4\n0 2 -2 0 3 4\n-5.04883 2.16121 -3.24181 -3.36588 3 4\n-8.53245 -0.570559 -11.5325 -4.57056\n1\n-0.140245 -0.0900504 0.135076 -0.210368 -0.119567 1.11162\n1 0 0 1 0 0\n3 0 0 3 1 2\n3 0 0 3 3 6\nNSGenericException", told());
}
