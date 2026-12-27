/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/locale-seam.md. Texts of places and languages differ between releases of the data, so few are asked for. */
#include "../Fixtures/says.h"

static NSLocale *place(NSString *name) { return [NSLocale localeWithLocaleIdentifier:name]; }

TEST(parts_of_a_name, "-[NSLocale objectForKey:]") {
    static NSString *const names[] = {@"en_US", @"de_CH", @"zh-Hant-TW", @"fr", @"en_US_POSIX", @"sr_Latn_RS", @"de_DE@collation=phonebook", @"root", @""};
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        NSLocale *l = place(names[i]);
        tq_note("%s", names[i].UTF8String);
        static const char *const parts_say[] = {"en_US|en|US|(null)|(null)|0", "de_CH|de|CH|(null)|(null)|1", "zh-Hant-TW|zh|TW|Hant|(null)|1", "fr|fr|(null)|(null)|(null)|1", "en_US_POSIX|en|US|(null)|POSIX|0", "sr-Latn_RS|sr|RS|Latn|(null)|1", "de_DE@collation=phonebook|de|DE|(null)|(null)|1", "root|root|(null)|(null)|(null)|1", "||(null)|(null)|(null)|0"};
        SAYS(parts_say[i], @[TEXT(@"%@", l.localeIdentifier), TEXT(@"%@", [l objectForKey:NSLocaleLanguageCode]), TEXT(@"%@", [l objectForKey:NSLocaleCountryCode]), TEXT(@"%@", [l objectForKey:NSLocaleScriptCode]), TEXT(@"%@", [l objectForKey:NSLocaleVariantCode]), TEXT(@"%@", [l objectForKey:NSLocaleUsesMetricSystem])]);
    }
}

TEST(names_made_regular, "+[NSLocale canonicalLocaleIdentifierFromString:]") {
    SAYS("en-US", [NSLocale canonicalLocaleIdentifierFromString:@"en-us"]);
    SAYS("zh_TW", [NSLocale canonicalLocaleIdentifierFromString:@"zh_TW"]);
    SAYS("en", [NSLocale canonicalLocaleIdentifierFromString:@"English"]);
    SAYS("zh-Hant", [NSLocale canonicalLanguageIdentifierFromString:@"zh_TW"]);
    SAYS("pt-BR", [NSLocale canonicalLanguageIdentifierFromString:@"pt_BR"]);
    SAYS("de_AT", [NSLocale localeIdentifierFromComponents:@{NSLocaleLanguageCode : @"de", NSLocaleCountryCode : @"AT"}]);
    NSDictionary *parts = [NSLocale componentsFromLocaleIdentifier:@"sr_Latn_RS@currency=EUR"];
    SAYS("currency|kCFLocaleCountryCodeKey|kCFLocaleLanguageCodeKey|kCFLocaleScriptCodeKey", [[parts allKeys] sortedArrayUsingSelector:@selector(compare:)]);
    SAYS("EUR", [parts objectForKey:NSLocaleCurrencyCode]);
    SAYS("en_US", [NSLocale localeIdentifierFromWindowsLocaleCode:0x409]);
    SAYS("1031", TEXT(@"%u", [NSLocale windowsLocaleCodeFromLocaleIdentifier:@"de_DE"]));
    EXPECT_UINT([NSLocale characterDirectionForLanguage:@"ar"], NSLocaleLanguageDirectionRightToLeft);
    EXPECT_UINT([NSLocale characterDirectionForLanguage:@"en"], NSLocaleLanguageDirectionLeftToRight);
}

TEST(answers, "-[NSLocale displayNameForKey:value:]") {
    NSLocale *en = place(@"en_US"), *de = place(@"de_DE"), *fr = place(@"fr_FR");
    SAYS("Germany", [en displayNameForKey:NSLocaleCountryCode value:@"DE"]);
    SAYS("Deutschland", [de displayNameForKey:NSLocaleCountryCode value:@"DE"]);
    SAYS("French", [en displayNameForKey:NSLocaleLanguageCode value:@"fr"]);
    SAYS("français", [fr displayNameForKey:NSLocaleLanguageCode value:@"fr"]);
    SAYS("Euro", [en displayNameForKey:NSLocaleCurrencyCode value:@"EUR"]);
    SAYS("German (Austria)", [en displayNameForKey:NSLocaleIdentifier value:@"de_AT"]);
    SAYS("nil", [en displayNameForKey:NSLocaleCountryCode value:@"nowhere"]);
    SAYS(",", [de objectForKey:NSLocaleDecimalSeparator]);
    SAYS(".", [de objectForKey:NSLocaleGroupingSeparator]);
    SAYS("EUR", [de objectForKey:NSLocaleCurrencyCode]);
    SAYS("€", [de objectForKey:NSLocaleCurrencySymbol]);
    SAYS("$", [en objectForKey:NSLocaleCurrencySymbol]);
    SAYS("„", [de objectForKey:NSLocaleQuotationBeginDelimiterKey]);
    SAYS("«", [fr objectForKey:NSLocaleQuotationBeginDelimiterKey]);
    SAYS("gregorian", [[en objectForKey:NSLocaleCalendar] calendarIdentifier]);
    SAYS("buddhist", [[place(@"th_TH") objectForKey:NSLocaleCalendar] calendarIdentifier]);
    SAYS("hebrew", [[place(@"en_US@calendar=hebrew") objectForKey:NSLocaleCalendar] calendarIdentifier]);
    SAYS("en", en.languageCode);
    EXPECT([[en objectForKey:NSLocaleExemplarCharacterSet] characterIsMember:'a'] && !([[en objectForKey:NSLocaleExemplarCharacterSet] characterIsMember:0x430]));
    EXPECT([[NSLocale availableLocaleIdentifiers] containsObject:@"en_US"] && [[NSLocale ISOCountryCodes] containsObject:@"DE"]);
    EXPECT([[NSLocale ISOLanguageCodes] containsObject:@"en"] && [[NSLocale ISOCurrencyCodes] containsObject:@"EUR"]);
    EXPECT([en isEqual:place(@"en_US")] && ![en isEqual:de] && [NSLocale currentLocale] != nil && [[NSLocale preferredLanguages] count] > 0);
}

static NSString *orders(NSString *name, NSStringCompareOptions options) {
    static NSString *const pairs[][2] = {{@"a", @"B"}, {@"a", @"A"}, {@"cote", @"cot\u00e9"}, {@"cot\u00e9", @"c\u00f4te"}, {@"file2", @"file10"},
                                         {@"\u00e4", @"z"}, {@"stra\u00dfe", @"strasse"}, {@"a-b", @"ab"}, {@"e\u0301", @"\u00e9"}, {@"Zebra", @"\u00f6l"}};
    NSMutableString *text = [NSMutableString string];
    for (size_t i = 0; i < sizeof pairs / sizeof *pairs; i++)
        [text appendFormat:@"%c", "<=>"[1 + [pairs[i][0] compare:pairs[i][1] options:options range:NSMakeRange(0, pairs[i][0].length) locale:place(name)]]];
    return text;
}

TEST(orders_of_places, "-[NSString compare:options:range:locale:]") {
    static NSString *const names[] = {@"en_US", @"fr_FR", @"fr_CA", @"de_DE", @"sv_SE", @"ja_JP"};
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        tq_note("%s", names[i].UTF8String);
        static const char *const plain_say[] = {"<<<<><><=>", "<<<<><><=>", "<<<>><><=>", "<<<<><><=>", "<<<<>>><=<", "<<<<><><=>"};
        SAYS(plain_say[i], orders(names[i], 0));
        static const char *const without_case_say[] = {"<=<<><=<=>", "<=<<><=<=>", "<=<>><=<=>", "<=<<><=<=>", "<=<<>>=<=<", "<=<<><=<=>"};
        SAYS(without_case_say[i], orders(names[i], NSCaseInsensitiveSearch));
        static const char *const by_value_say[] = {"<<==<<=<=>", "<<==<<=<=>", "<<==<<=<=>", "<<==<<=<=>", "<<==<>=<=<", "<<==<<=<=>"};
        SAYS(by_value_say[i], orders(names[i], NSNumericSearch | NSDiacriticInsensitiveSearch));
        static const char *const finder_say[] = {"<<<<<<><<>", "<<<<<<><<>", "<<<><<><<>", "<<<<<<><<>", "<<<<<>><<<", "<<<<<<><<>"};
        SAYS(finder_say[i], orders(names[i], NSCaseInsensitiveSearch | NSNumericSearch | NSWidthInsensitiveSearch | NSForcedOrderingSearch));
    }
}

TEST(sorting, "-[NSString localizedStandardCompare:]") {
    SAYS("a|A|Ä|b2|B2|b10|z", [@[ @"b10", @"B2", @"a", @"\u00c4", @"z", @"A", @"b2" ] sortedArrayUsingSelector:@selector(localizedStandardCompare:)]);
    EXPECT([@"R\u00e9sum\u00e9" localizedStandardContainsString:@"resume"] && [@"ABC" localizedCaseInsensitiveContainsString:@"bc"]);
    SAYS("{4, 6}", NSStringFromRange([@"the R\u00e9sum\u00e9" localizedStandardRangeOfString:@"resume"]));
    EXPECT_INT([@"abc" localizedCaseInsensitiveCompare:@"ABC"], NSOrderedSame);
}

TEST(case_of_places, "-[NSString uppercaseStringWithLocale:]") {
    NSLocale *tr = place(@"tr_TR"), *en = place(@"en_US"), *lt = place(@"lt_LT"), *el = place(@"el_GR"), *nl = place(@"nl_NL");
    SAYS("İSTANBUL I", [@"istanbul \u0131" uppercaseStringWithLocale:tr]);
    SAYS("ıstanbul i", [@"ISTANBUL \u0130" lowercaseStringWithLocale:tr]);
    SAYS("ISTANBUL", [@"istanbul" uppercaseStringWithLocale:en]);
    SAYS("İstanbul İzmir", [@"istanbul izmir" capitalizedStringWithLocale:tr]);
    SAYS("I", [@"i\u0307" uppercaseStringWithLocale:lt]);
    SAYS("ΑΔΕΙΑ", [@"\u03ac\u03b4\u03b5\u03b9\u03b1" uppercaseStringWithLocale:el]);
    SAYS("IJs", [@"ijs" capitalizedStringWithLocale:nl]);
    SAYS("STRASSE", [@"stra\u00dfe" uppercaseStringWithLocale:nil]);
    EXPECT_INT([@"I" compare:@"\u0131" options:NSCaseInsensitiveSearch range:NSMakeRange(0, 1) locale:tr], NSOrderedSame);
    EXPECT_INT([@"I" compare:@"\u0131" options:NSCaseInsensitiveSearch range:NSMakeRange(0, 1) locale:en] == NSOrderedSame, 0);
}

TEST(numbers_of_places, "-[NSString initWithFormat:locale:]") {
    static NSString *const names[] = {@"en_US", @"de_DE", @"it_IT", @"es_ES", @"hi_IN", @"en_US_POSIX"};
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        tq_note("%s", names[i].UTF8String);
        static const char *const forms_say[] = {"-1,234,567 1,234.50 1.500000E+00 2.5", "-1.234.567 1.234,50 1,500000E+00 2,5", "-1.234.567 1234,50 1,500000E+00 2,5", "-1.234.567 1234,50 1,500000E+00 2,5", "-12,34,567 1,234.50 1.500000E+00 2.5", "-1234567 1234.50 1.500000E+00 2.5"};
        SAYS(forms_say[i], [[[NSString alloc] initWithFormat:@"%d %.2f %e %@" locale:place(names[i]), -1234567, 1234.5, 1.5, @2.5] autorelease]);
    }
    SAYS("1.234,5", [@1234.5 descriptionWithLocale:place(@"de_DE")]);
    SAYS("(\n    \"1.5\"\n)", [@[ @1.5 ] descriptionWithLocale:place(@"de_DE")]);
}

TEST(transforms, "-[NSString stringByApplyingTransform:reverse:]") {
    SAYS("Moskva", [@"\u041c\u043e\u0441\u043a\u0432\u0430" stringByApplyingTransform:NSStringTransformToLatin reverse:NO]);
    SAYS("nǐ hǎo", [@"\u4f60\u597d" stringByApplyingTransform:NSStringTransformMandarinToLatin reverse:NO]);
    SAYS("コン", [@"\u3053\u3093" stringByApplyingTransform:NSStringTransformHiraganaToKatakana reverse:NO]);
    SAYS("こん", [@"\u30b3\u30f3" stringByApplyingTransform:NSStringTransformHiraganaToKatakana reverse:YES]);
    SAYS("resume か", [@"r\u00e9sum\u00e9 \u304c" stringByApplyingTransform:NSStringTransformStripCombiningMarks reverse:NO]);
    SAYS("resume", [@"r\u00e9sum\u00e9" stringByApplyingTransform:NSStringTransformStripDiacritics reverse:NO]);
    SAYS("ＡＢＣ", [@"ABC" stringByApplyingTransform:NSStringTransformFullwidthToHalfwidth reverse:YES]);
    SAYS("a&#xE9;", [@"a\u00e9" stringByApplyingTransform:NSStringTransformToXMLHex reverse:NO]);
    SAYS("aé", [@"a&#xE9;" stringByApplyingTransform:NSStringTransformToXMLHex reverse:YES]);
    SAYS("\\N{LATIN SMALL LETTER E WITH ACUTE}", [@"\u00e9" stringByApplyingTransform:NSStringTransformToUnicodeName reverse:NO]);
    SAYS("hello", [@"HELLO" stringByApplyingTransform:@"Any-Lower" reverse:NO]);
    SAYS("nil", [@"x" stringByApplyingTransform:@"no such thing" reverse:NO]);
    NSMutableString *text = [NSMutableString stringWithString:@"abvg"];
    NSRange now;
    EXPECT([text applyTransform:NSStringTransformLatinToCyrillic reverse:NO range:NSMakeRange(1, 2) updatedRange:&now]);
    SAYS("aбвg", text);
    SAYS("{1, 2}", NSStringFromRange(now));
    CFMutableStringRef mutable = CFStringCreateMutableCopy(NULL, 0, CFSTR("\u00fcber"));
    EXPECT(CFStringTransform(mutable, NULL, kCFStringTransformStripCombiningMarks, false));
    SAYS("uber", (id)mutable);
    CFRelease(mutable);
}

static NSString *tokens(CFStringRef text, CFOptionFlags unit) {
    CFStringTokenizerRef tokenizer = CFStringTokenizerCreate(NULL, text, CFRangeMake(0, CFStringGetLength(text)), unit, NULL);
    NSMutableString *line = [NSMutableString string];
    CFStringTokenizerTokenType type;
    while ((type = CFStringTokenizerAdvanceToNextToken(tokenizer))) {
        CFRange range = CFStringTokenizerGetCurrentTokenRange(tokenizer);
        [line appendFormat:@"%ld:%ld+%ld ", (long)type, range.location, range.length];
    }
    CFRange after = CFStringTokenizerGetCurrentTokenRange(tokenizer);
    [line appendFormat:@"%ld+%ld", after.location, after.length];
    CFRelease(tokenizer);
    return line;
}

TEST(words, "CFStringTokenizerCreate") {
    CFStringRef text = CFSTR("Don't stop 3.5 times.\nYes, two");
    SAYS("1:0+5 1:6+4 11:11+3 1:15+5 1:22+3 1:27+3 -1+0", tokens(text, kCFStringTokenizerUnitWord));
    SAYS("1:0+22 1:22+8 -1+0", tokens(text, kCFStringTokenizerUnitSentence));
    SAYS("1:0+22 1:22+8 -1+0", tokens(text, kCFStringTokenizerUnitParagraph));
    SAYS("1:0+5 17:5+1 1:6+4 17:10+1 9:11+3 17:14+1 1:15+5 17:20+1 17:21+1 1:22+3 17:25+1 17:26+1 1:27+3 -1+0", tokens(text, kCFStringTokenizerUnitWordBoundary));
    SAYS("-1+0", tokens(CFSTR(""), kCFStringTokenizerUnitWord));
    CFStringTokenizerRef tokenizer = CFStringTokenizerCreate(NULL, text, CFRangeMake(6, 8), kCFStringTokenizerUnitWord, NULL);
    EXPECT_INT(CFStringTokenizerGoToTokenAtIndex(tokenizer, 7), kCFStringTokenizerTokenNormal);
    SAYS("6", TEXT(@"%ld", (long)CFStringTokenizerGetCurrentTokenRange(tokenizer).location));
    CFStringTokenizerSetString(tokenizer, CFSTR("other words"), CFRangeMake(0, 11));
    EXPECT(CFStringTokenizerAdvanceToNextToken(tokenizer) != 0);
    SAYS("5", TEXT(@"%ld", (long)CFStringTokenizerGetCurrentTokenRange(tokenizer).length));
    CFRelease(tokenizer);
}

TEST(hyphens_need_data, "CFStringIsHyphenationAvailableForLocale") {
    CFLocaleRef nowhere = CFLocaleCreate(NULL, CFSTR("xx_XX"));
    EXPECT(!CFStringIsHyphenationAvailableForLocale(nowhere));
    EXPECT_INT(CFStringGetHyphenationLocationBeforeIndex(CFSTR("hyphenation"), 8, CFRangeMake(0, 11), 0, nowhere, NULL), kCFNotFound);
    CFRelease(nowhere);
}

static NSString *zone(NSTimeZone *zone, double since_1970) {
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:since_1970];
    return TEXT(@"%@ %ld %@ %d %g", zone.name, (long)[zone secondsFromGMTForDate:date], [zone abbreviationForDate:date], [zone isDaylightSavingTimeForDate:date],
                [zone daylightSavingTimeOffsetForDate:date]);
}

TEST(zones, "+[NSTimeZone timeZoneWithName:]") {
    NSTimeZone *ny = [NSTimeZone timeZoneWithName:@"America/New_York"], *london = [NSTimeZone timeZoneWithName:@"Europe/London"];
    SAYS("America/New_York -18000 EST 0 0", zone(ny, 1706745600));
    SAYS("America/New_York -14400 EDT 1 3600", zone(ny, 1719792000));
    SAYS("America/New_York -14400 EDT 1 3600", zone(ny, 4118083200));
    SAYS("America/New_York -18000 EST 0 0", zone(ny, 4102444800));
    SAYS("America/New_York -17762 EST 0 0", zone(ny, -2840140800));
    SAYS("Europe/London 3600 GMT+1 1 3600", zone(london, 1719792000));
    SAYS("Asia/Kolkata 19800 GMT+5:30 0 0", zone([NSTimeZone timeZoneWithName:@"Asia/Kolkata"], 0));
    SAYS("GMT+0530 19800 GMT+5:30 0 0", zone([NSTimeZone timeZoneWithName:@"GMT+0530"], 0));
    SAYS("GMT-0330 -12600 GMT-3:30 0 0", zone([NSTimeZone timeZoneForSecondsFromGMT:-12600], 0));
    SAYS("GMT 0 GMT 0 0", zone([NSTimeZone timeZoneForSecondsFromGMT:0], 0));
    SAYS("America/Los_Angeles -28800 PST 0 0", zone([NSTimeZone timeZoneWithAbbreviation:@"PST"], 0));
    SAYS("nil", [NSTimeZone timeZoneWithName:@"Nowhere/Land"]);
    SAYS("nil", [NSTimeZone timeZoneWithName:@"../../etc/passwd"]);
    SAYS("731746800.000", [ny nextDaylightSavingTimeTransitionAfterDate:[NSDate dateWithTimeIntervalSince1970:1706745600]]);
    SAYS("3130383600.000", [ny nextDaylightSavingTimeTransitionAfterDate:[NSDate dateWithTimeIntervalSince1970:4102444800]]);
    SAYS("nil", [[NSTimeZone timeZoneWithName:@"Asia/Kolkata"] nextDaylightSavingTimeTransitionAfterDate:[NSDate dateWithTimeIntervalSince1970:1706745600]]);
    SAYS("Eastern Standard Time", [ny localizedName:NSTimeZoneNameStyleStandard locale:place(@"en_US")]);
    SAYS("EDT", [ny localizedName:NSTimeZoneNameStyleShortDaylightSaving locale:place(@"en_US")]);
    EXPECT([ny isEqual:[NSTimeZone timeZoneWithName:@"America/New_York"]] && ![ny isEqual:london] && ny.data.length > 100);
    EXPECT([[NSTimeZone knownTimeZoneNames] containsObject:@"Europe/Paris"] && [[NSTimeZone abbreviationDictionary] objectForKey:@"CET"]);
    EXPECT([NSTimeZone localTimeZone] != nil && [NSTimeZone systemTimeZone] != nil);
}

TEST(default_zone, "+[NSTimeZone setDefaultTimeZone:]") {
    NSTimeZone *before = [[[NSTimeZone defaultTimeZone] retain] autorelease];
    [NSTimeZone setDefaultTimeZone:[NSTimeZone timeZoneWithName:@"Asia/Tokyo"]];
    SAYS("Asia/Tokyo", [[NSTimeZone defaultTimeZone] name]);
    EXPECT([[[NSTimeZone localTimeZone] name] isEqual:[[NSTimeZone systemTimeZone] name]]);
    CFTimeZoneRef zone = CFTimeZoneCopyDefault();
    SAYS("Asia/Tokyo", (id)CFTimeZoneGetName(zone));
    CFRelease(zone);
    [NSTimeZone setDefaultTimeZone:before];
}

TEST(plain_c_locale, "CFLocaleCreate") {
    CFLocaleRef de = CFLocaleCreate(NULL, CFSTR("de_DE"));
    SAYS("de_DE", (id)CFLocaleGetIdentifier(de));
    SAYS("DE", (id)CFLocaleGetValue(de, kCFLocaleCountryCode));
    CFStringRef name = CFLocaleCopyDisplayNameForPropertyValue(de, kCFLocaleLanguageCode, CFSTR("en"));
    SAYS("Englisch", (id)name);
    CFRelease(name);
    EXPECT(CFGetTypeID(de) == CFLocaleGetTypeID() && [(id)de isKindOfClass:[NSLocale class]]);
    CFRelease(de);
}
