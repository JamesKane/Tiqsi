/* SPDX-License-Identifier: BSD-2-Clause */
/* One of each class that archives hold (docs/lld/keyed-archives.md §7): what the fixtures were written from, and what is read from them is
   compared with. */
#ifndef THINGS_H
#define THINGS_H
#import <Foundation/Foundation.h>

/* A program's own class, with a ring of references, a conditional one, and each kind of value. */
@interface TestNode : NSObject <NSSecureCoding>
@property (nonatomic, copy) NSString *name;
@property (nonatomic, retain) NSArray *children;
@property (nonatomic, assign) TestNode *parent;
@property (nonatomic) int number;
@property (nonatomic) double real;
@property (nonatomic) NSRect place;
@end
@implementation TestNode
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:_name forKey:@"name"];
    [coder encodeObject:_children forKey:@"children"];
    [coder encodeConditionalObject:_parent forKey:@"parent"];
    [coder encodeInt:_number forKey:@"number"];
    [coder encodeDouble:_real forKey:@"real"];
    [coder encodeBool:_number > 0 forKey:@"positive"];
    [coder encodeInt64:(int64_t)_number << 33 forKey:@"wide"];
    [coder encodeFloat:0.1f forKey:@"tenth"];
    [coder encodeRect:_place forKey:@"place"];
    [coder encodeBytes:(const uint8_t *)"\0\1\2" length:3 forKey:@"bytes"];
    [coder encodeValueOfObjCType:@encode(int) at:&_number];
    [coder encodeObject:@"without a key"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super init]))
        return nil;
    int again = 0;
    NSUInteger length = 0;
    _name = [[coder decodeObjectOfClass:[NSString class] forKey:@"name"] copy];
    _children = [[coder decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [TestNode class], nil] forKey:@"children"] retain];
    _parent = [coder decodeObjectOfClass:[TestNode class] forKey:@"parent"];
    _number = [coder decodeIntForKey:@"number"];
    _real = [coder decodeDoubleForKey:@"real"];
    _place = [coder decodeRectForKey:@"place"];
    [coder decodeValueOfObjCType:@encode(int) at:&again size:sizeof again];
    const uint8_t *bytes = [coder decodeBytesForKey:@"bytes" returnedLength:&length];
    if (again != _number || ![[coder decodeObject] isEqual:@"without a key"] || [coder decodeBoolForKey:@"positive"] != (_number > 0) ||
        [coder decodeInt64ForKey:@"wide"] != (int64_t)_number << 33 || [coder decodeFloatForKey:@"tenth"] != 0.1f || length != 3 || bytes[2] != 2)
        self.name = @"wrong";
    return self;
}
- (void)dealloc {
    [_name release];
    [_children release];
    [super dealloc];
}
@end

static inline NSURLRequest *thing_request(void) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://example.org/a?b=c"] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:7];
    [request setHTTPMethod:@"POST"];
    [request setValue:@"text/plain" forHTTPHeaderField:@"Content-Type"];
    [request setHTTPBody:[NSData dataWithBytes:"body" length:4]];
    [request setMainDocumentURL:[NSURL URLWithString:@"https://example.org/"]];
    [request setHTTPShouldHandleCookies:NO];
    [request setAllowsCellularAccess:NO];
    [request setAllowsConstrainedNetworkAccess:NO];
    return [[request copy] autorelease];
}
static inline NSDictionary *things(void) {
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
#define THING(NAME, ...) [all setObject:(__VA_ARGS__) forKey:NAME]
    THING(@"string", @"text");
    THING(@"string that is $null", @"$null");
    THING(@"string wide", @"\u00e4\u4e2d\U0001f600");
    THING(@"string mutable", [NSMutableString stringWithString:@"changes"]);
    THING(@"int", @-5);
    THING(@"unsigned", [NSNumber numberWithUnsignedLongLong:1ULL << 62]);
    THING(@"double", @0.1);
    THING(@"float", @0.1f);
    THING(@"bool", @YES);
    THING(@"data", [NSData dataWithBytes:"\0\1\2\377" length:4]);
    THING(@"data mutable", [NSMutableData dataWithBytes:"ab" length:2]);
    THING(@"date", [NSDate dateWithTimeIntervalSinceReferenceDate:123456789.25]);
    THING(@"null", [NSNull null]);
    THING(@"uuid", [[[NSUUID alloc] initWithUUIDString:@"68753A44-4D6F-1226-9C60-0050E4C00067"] autorelease]);
    THING(@"url", [NSURL URLWithString:@"b?c#d" relativeToURL:[NSURL URLWithString:@"http://example.org/a/"]]);
    THING(@"array", @[@1, @"two", @[@3.5]]);
    THING(@"array empty", @[]);
    THING(@"array mutable", [NSMutableArray arrayWithObjects:@"a", @"b", nil]);
    THING(@"dictionary", @{@"a": @1, @2: @"b"});
    THING(@"dictionary mutable", [NSMutableDictionary dictionaryWithObject:@"v" forKey:@"k"]);
    THING(@"set", [NSSet setWithObjects:@"a", @1, nil]);
    THING(@"set mutable", [NSMutableSet setWithObject:@"a"]);
    THING(@"counted set", [NSCountedSet setWithArray:@[@"a", @"b", @"a"]]);
    THING(@"ordered set", [NSOrderedSet orderedSetWithArray:@[@"z", @"a", @5]]);
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(3, 4)];
    THING(@"index set of one range", [[indexes copy] autorelease]);
    [indexes addIndexesInRange:NSMakeRange(1000, 300)];
    THING(@"index set", [[indexes copy] autorelease]);
    THING(@"index set empty", [NSIndexSet indexSet]);
    NSUInteger path[] = {1, 200, 70000};
    THING(@"index path", [NSIndexPath indexPathWithIndexes:path length:3]);
    THING(@"index path of one", [NSIndexPath indexPathWithIndex:9]);
    THING(@"value of a range", [NSValue valueWithRange:NSMakeRange(5, 6)]);
    THING(@"value of a point", [NSValue valueWithPoint:NSMakePoint(1.5, -2)]);
    THING(@"value of a size", [NSValue valueWithSize:NSMakeSize(1.5, 2)]);
    THING(@"value of a rectangle", [NSValue valueWithRect:NSMakeRect(1, 2, 3, 4)]);
    THING(@"value of insets", [NSValue valueWithEdgeInsets:NSEdgeInsetsMake(1, 2, 3, 4)]);
    int plain = 77;
    THING(@"value of an int", [NSValue valueWithBytes:&plain objCType:@encode(int)]);
    THING(@"characters of a string", [NSCharacterSet characterSetWithCharactersInString:@"axz"]);
    THING(@"characters of a range", [NSCharacterSet characterSetWithRange:NSMakeRange('a', 5)]);
    THING(@"characters of a kind", [NSCharacterSet decimalDigitCharacterSet]);
    THING(@"characters turned round", [[NSCharacterSet characterSetWithCharactersInString:@"axz"] invertedSet]);
    THING(@"locale", [NSLocale localeWithLocaleIdentifier:@"de_DE"]);
    THING(@"zone", [NSTimeZone timeZoneWithName:@"Europe/Berlin"]);
    THING(@"zone of an offset", [NSTimeZone timeZoneForSecondsFromGMT:3600]);
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    [calendar setLocale:[NSLocale localeWithLocaleIdentifier:@"de_DE"]];
    [calendar setTimeZone:[NSTimeZone timeZoneWithName:@"Europe/Berlin"]];
    [calendar setFirstWeekday:3];
    THING(@"calendar", calendar);
    NSDateComponents *parts = [[[NSDateComponents alloc] init] autorelease];
    [parts setYear:2024];
    [parts setMonth:2];
    [parts setDay:29];
    [parts setWeekday:5];
    [parts setTimeZone:[NSTimeZone timeZoneWithName:@"Europe/Berlin"]];
    THING(@"components", parts);
    NSError *under = [NSError errorWithDomain:@"Under" code:2 userInfo:nil];
    THING(@"error", [NSError errorWithDomain:@"Domain" code:-7 userInfo:@{NSLocalizedDescriptionKey: @"what", NSUnderlyingErrorKey: under}]);
    THING(@"exception", [NSException exceptionWithName:@"Name" reason:@"why" userInfo:@{@"a": @1}]);
    THING(@"notification", [NSNotification notificationWithName:@"Note" object:@"from" userInfo:@{@"a": @1}]);
    NSMutableAttributedString *styled = [[[NSMutableAttributedString alloc] initWithString:@"one two three" attributes:@{@"plain": @1}] autorelease];
    THING(@"attributed string of one run", [[styled copy] autorelease]);
    [styled addAttribute:@"bold" value:@YES range:NSMakeRange(4, 3)];
    [styled addAttribute:@"link" value:[NSURL URLWithString:@"http://example.org"] range:NSMakeRange(0, 2)];
    THING(@"attributed string", [[styled copy] autorelease]);
    THING(@"attributed string empty", [[[NSAttributedString alloc] init] autorelease]);
    THING(@"sort descriptor", [NSSortDescriptor sortDescriptorWithKey:@"a.b" ascending:NO selector:@selector(localizedCompare:)]);
    THING(@"expression of a pattern", [NSRegularExpression regularExpressionWithPattern:@"(a)(b)?" options:NSRegularExpressionCaseInsensitive error:NULL]);
    THING(@"result of a pattern", [[NSRegularExpression regularExpressionWithPattern:@"(a)(x)?" options:0 error:NULL] firstMatchInString:@"bab" options:0
                                                                                                                                     range:NSMakeRange(0, 3)]);
    NSHashTable *hash = [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory];
    [hash addObject:@"only"];
    THING(@"hash table", hash);
    NSMapTable *map = [NSMapTable strongToStrongObjectsMapTable];
    [map setObject:@"value" forKey:@"key"];
    THING(@"map table", map);
    int i = 0;
    for (NSString *format in @[@"a == 1", @"a.b != 'x' AND NOT (c < 2.5 OR d >= 4)", @"name BEGINSWITH[cd] 'x' OR name ENDSWITH 'y'", @"name LIKE 'a*'",
                               @"name MATCHES[c] 'a+'", @"name CONTAINS 'q'", @"a IN {1, 2, 3}", @"a BETWEEN {1, 5}", @"ANY kids.age > 3", @"ALL kids.age > 3",
                               @"SUBQUERY(kids, $k, $k.age > 3).@count > 1", @"SELF == $value", @"a + 2 * b == 7", @"max:({1, 2, a}) > 1", @"a[0] == 1 AND a[LAST] == 2",
                               @"now() > d", @"TERNARY(a == 1, 'x', 'y') == 'x'", @"TRUEPREDICATE", @"FALSEPREDICATE", @"a UNION b == nil"])
        THING(([NSString stringWithFormat:@"predicate %02d", i++]), [NSPredicate predicateWithFormat:format]);
    NSURL *site = [NSURL URLWithString:@"https://example.org/a"];
    THING(@"request", thing_request());
    THING(@"request plain", [NSURLRequest requestWithURL:site]);
    THING(@"response", [[[NSURLResponse alloc] initWithURL:site MIMEType:@"text/html" expectedContentLength:12 textEncodingName:@"utf-8"] autorelease]);
    THING(@"response of HTTP", [[[NSHTTPURLResponse alloc] initWithURL:site statusCode:404 HTTPVersion:@"HTTP/1.1"
                                                          headerFields:@{@"Content-Length": @"33", @"X-Name": @"value"}] autorelease]);
    THING(@"credential", [NSURLCredential credentialWithUser:@"who" password:@"secret" persistence:NSURLCredentialPersistenceForSession]);
    THING(@"protection space", [[[NSURLProtectionSpace alloc] initWithHost:@"example.org" port:8080 protocol:@"https" realm:@"here"
                                                      authenticationMethod:NSURLAuthenticationMethodHTTPDigest] autorelease]);
    THING(@"cookie", [NSHTTPCookie cookieWithProperties:@{NSHTTPCookieName: @"n", NSHTTPCookieValue: @"v", NSHTTPCookieDomain: @"example.org", NSHTTPCookiePath: @"/"}]);
    THING(@"query item", [NSURLQueryItem queryItemWithName:@"n" value:@"v"]);
    THING(@"unit", [NSUnitTemperature fahrenheit]);
    THING(@"unit of its own", [[[NSUnit alloc] initWithSymbol:@"q"] autorelease]);
    THING(@"measurement", [[[NSMeasurement alloc] initWithDoubleValue:3 unit:[NSUnitLength kilometers]] autorelease]);
    THING(@"measurement of fuel", [[[NSMeasurement alloc] initWithDoubleValue:30 unit:[NSUnitFuelEfficiency milesPerGallon]] autorelease]);
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform translateXBy:3.25 yBy:4];
    [transform scaleXBy:2 yBy:0.5];
    THING(@"transform", [[transform copy] autorelease]);
    [transform rotateByDegrees:90];
    THING(@"transform that turns", transform);
    THING(@"transform of nothing", [NSAffineTransform transform]);
    transform = [NSAffineTransform transform];
    [transform translateXBy:-1 yBy:7];
    THING(@"transform that moves", transform);
    transform = [NSAffineTransform transform];
    [transform scaleXBy:3 yBy:-2];
    THING(@"transform that scales", transform);
    NSNumberFormatter *numbers = [[[NSNumberFormatter alloc] init] autorelease];
    [numbers setLocale:[NSLocale localeWithLocaleIdentifier:@"de_DE"]];
    [numbers setNumberStyle:NSNumberFormatterDecimalStyle];
    [numbers setMinimumFractionDigits:2];
    [numbers setZeroSymbol:@"none"];
    [numbers setPositiveSuffix:@" kg"];
    THING(@"number formatter", numbers);
    NSDateFormatter *dates = [[[NSDateFormatter alloc] init] autorelease];
    [dates setLocale:[NSLocale localeWithLocaleIdentifier:@"de_DE"]];
    [dates setTimeZone:[NSTimeZone timeZoneWithName:@"GMT"]];
    [dates setDateStyle:NSDateFormatterLongStyle];
    THING(@"date formatter of styles", [[dates copy] autorelease]);
    [dates setDateFormat:@"yyyy MMMM a"];
    [dates setPMSymbol:@"later"];
    THING(@"date formatter", dates);
    NSISO8601DateFormatter *plain_dates = [[[NSISO8601DateFormatter alloc] init] autorelease];
    [plain_dates setTimeZone:[NSTimeZone timeZoneWithName:@"Asia/Kolkata"]];
    [plain_dates setFormatOptions:NSISO8601DateFormatWithInternetDateTime & ~NSISO8601DateFormatWithDashSeparatorInDate];
    THING(@"date formatter of ISO 8601", plain_dates);
    NSMeasurementFormatter *measures = [[[NSMeasurementFormatter alloc] init] autorelease];
    [measures setLocale:[NSLocale localeWithLocaleIdentifier:@"de_DE"]];
    [measures setUnitOptions:NSMeasurementFormatterUnitOptionsProvidedUnit];
    THING(@"measurement formatter", measures);
    TestNode *top = [[[TestNode alloc] init] autorelease], *child = [[[TestNode alloc] init] autorelease];
    [top setName:@"top"];
    [top setNumber:3];
    [top setReal:2.5];
    [top setPlace:NSMakeRect(1, 2, 3.5, 4)];
    [child setName:@"child"];
    [child setParent:top];
    [top setChildren:@[child, child]];
    THING(@"node", top);
    return all;
}

/* All that is to be the same, as a text. */
static inline NSString *tell(id thing) {
#define TELL(...) return [NSString stringWithFormat:__VA_ARGS__]
#define IS(CLASS) for (CLASS *it = [thing isKindOfClass:[CLASS class]] ? thing : nil; it; it = nil)
    IS(TestNode) {
        TestNode *kid = [[it children] lastObject];
        TELL(@"%@ %d %g %@ kids %lu same %d parent %d", [it name], [it number], [it real], NSStringFromRect([it place]), (unsigned long)[[it children] count],
             kid == [[it children] objectAtIndex:0], [kid parent] == it);
    }
    IS(NSException) TELL(@"%@ %@ %@", [it name], [it reason], [it userInfo]);
    IS(NSNotification) TELL(@"%@ %@ %@", [it name], [it object], [it userInfo]);
    IS(NSError) TELL(@"%@ %ld %@ under %@", [it domain], (long)[it code], [it localizedDescription], [[[it userInfo] objectForKey:NSUnderlyingErrorKey] domain]);
    IS(NSCalendar) TELL(@"%@ %@ %@ %lu %lu", [it calendarIdentifier], [[it locale] localeIdentifier], [[it timeZone] name], (unsigned long)[it firstWeekday],
                        (unsigned long)[it minimumDaysInFirstWeek]);
    IS(NSDateComponents) TELL(@"%ld %ld %ld %ld %d %@", (long)[it year], (long)[it month], (long)[it day], (long)[it weekday], [it hour] == NSDateComponentUndefined,
                              [[it timeZone] name]);
    IS(NSPredicate) return [it predicateFormat];
    IS(NSSortDescriptor) TELL(@"%@ %d %@", [it key], [it ascending], NSStringFromSelector([it selector]));
    IS(NSRegularExpression) TELL(@"%@ %lu", [it pattern], (unsigned long)[it options]);
    IS(NSTextCheckingResult) TELL(@"%lu %@ %@ %@ %@", (unsigned long)[it numberOfRanges], NSStringFromRange([it range]), NSStringFromRange([it rangeAtIndex:1]),
                                  NSStringFromRange([it rangeAtIndex:2]), [[it regularExpression] pattern]);
    IS(NSHashTable) TELL(@"%@", [it allObjects]);
    IS(NSMapTable) TELL(@"%@ %@", [[it keyEnumerator] allObjects], [[it objectEnumerator] allObjects]);
    IS(NSURLRequest) TELL(@"%@ %@ %@ %@ %@ %g %lu %d %d %d %d", [it URL], [it HTTPMethod], [it valueForHTTPHeaderField:@"Content-Type"], [it HTTPBody], [it mainDocumentURL],
                          [it timeoutInterval], (unsigned long)[it cachePolicy], [it HTTPShouldHandleCookies], [it allowsCellularAccess],
                          [it allowsConstrainedNetworkAccess], [it allowsExpensiveNetworkAccess]);
    IS(NSHTTPURLResponse) TELL(@"%@ %ld %@ %lld", [it URL], (long)[it statusCode], [[it allHeaderFields] objectForKey:@"X-Name"], [it expectedContentLength]);
    IS(NSURLResponse) TELL(@"%@ %@ %@ %lld", [it URL], [it MIMEType], [it textEncodingName], [it expectedContentLength]);
    IS(NSURLCredential) TELL(@"%@ %@ %lu", [it user], [it password], (unsigned long)[it persistence]);
    IS(NSURLProtectionSpace) TELL(@"%@ %ld %@ %@ %@", [it host], (long)[it port], [it protocol], [it realm], [it authenticationMethod]);
    IS(NSHTTPCookie) TELL(@"%@ %@ %@ %@", [it name], [it value], [it domain], [it path]);
    NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate:612345678];
    IS(NSNumberFormatter) TELL(@"%@ %@ %@ %@", [it stringFromNumber:@1234.5], [it stringFromNumber:@0], [it positiveSuffix], [[it locale] localeIdentifier]);
    IS(NSDateFormatter) TELL(@"%@ %@ %@", [it stringFromDate:date], [it dateFormat], [[it locale] localeIdentifier]);
    IS(NSISO8601DateFormatter) TELL(@"%@", [it stringFromDate:date]);
    IS(NSMeasurementFormatter) TELL(@"%@", [it stringFromMeasurement:[[[NSMeasurement alloc] initWithDoubleValue:2 unit:[NSUnitLength miles]] autorelease]]);
    IS(NSAffineTransform) TELL(@"%g %g %g %g %g %g", it.transformStruct.m11, it.transformStruct.m12 + 0, it.transformStruct.m21 + 0, it.transformStruct.m22, it.transformStruct.tX,
                               it.transformStruct.tY);
    IS(NSURLQueryItem) TELL(@"%@ %@", [it name], [it value]);
    return nil; /* -isEqual: says it */
}
#endif
