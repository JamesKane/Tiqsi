/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/designs/storage.md. */
#include "../Fixtures/story.h"

#include <math.h>
static NSData *utf8(const char *text) { return [NSData dataWithBytes:text length:strlen(text)]; }
static NSString *tell(id value) {
    if ([value isKindOfClass:[NSNumber class]])
        return [NSString stringWithFormat:@"%@:%s", value, [value objCType]];
    if (![value isKindOfClass:[NSArray class]])
        return [value description];
    NSMutableArray *all = [NSMutableArray array];
    for (id each in value)
        [all addObject:tell(each)];
    return [NSString stringWithFormat:@"[%@]", [all componentsJoinedByString:@" "]];
}
static void reads(const char *text, NSJSONReadingOptions options) {
    NSError *error = nil;
    id value = [NSJSONSerialization JSONObjectWithData:utf8(text) options:options error:&error];
    if (value)
        say(@"%@ = %@", [NSString stringWithUTF8String:text], tell(value));
    else
        say(@"%@ ! %ld %@ %@", [NSString stringWithUTF8String:text], (long)[error code], [[error userInfo] objectForKey:@"NSDebugDescription"], [[error userInfo] objectForKey:@"NSJSONSerializationErrorIndex"]);
}

TEST(values, "+[NSJSONSerialization JSONObjectWithData:options:error:]") {
    const char *const texts[] = {"[]", "[1, -2, 0, -0, 1.0, 1.5e3, 9223372036854775807, 9223372036854775808]", "[true,false,null]", "[\"a\\n\\u00e9\\ud83d\\ude00\\/\"]",
                                 " { \"b\" : [ 1 ] } ", "[1,]", "{\"a\":1,\"a\":2}", "\xEF\xBB\xBF[3]"};
    for (size_t i = 0; i < sizeof texts / sizeof *texts; i++)
        reads(texts[i], 0);
    reads("7", NSJSONReadingFragmentsAllowed);
    reads("\"x\"", NSJSONReadingFragmentsAllowed);
    SAYS("[] = []\n[1, -2, 0, -0, 1.0, 1.5e3, 9223372036854775807, 9223372036854775808] = [1:q -2:q 0:q 0:q 1:d 1500:d 9223372036854775807:q 9223372036854775808:Q]\n[true,false,null] = [1:c 0:c <null>]\n[\"a\\n\\u00e9\\ud83d\\ude00\\/\"] = [a é😀/]\n { \"b\" : [ 1 ] }  = { b =     ( 1 ); }\n[1,] = [1:q]\n{\"a\":1,\"a\":2} = { a = 1; }\n[3] = [3:q]\n7 = 7:q\n\"x\" = x", told());
}
TEST(faults, "+[NSJSONSerialization JSONObjectWithData:options:error:] ") {
    const char *const texts[] = {"", " ", "7", "[1", "[1 2]", "[,1]", "{\"a\"}", "{\"a\" 1}", "{1:2}", "{\"a\":1 \"b\":2}", "[tru]", "[01]", "[-]", "[1.]", "[1e]", "[1e999]",
                                 "[\"a", "[\"\\q\"]", "[\"a\tb\"]", "[1] x", "[\n\n  x]", "[\"\\ud83d\"]", "[\"\\udc00\"]", "[nan]"};
    for (size_t i = 0; i < sizeof texts / sizeof *texts; i++)
        reads(texts[i], 0);
    SAYS(" ! 3840 Unable to parse empty data. (null)\n  ! 3840 JSON text did not have any content around line 1, column 1. 1\n7 ! 3840 JSON text did not start with array or object and option to allow fragments not set. around line 1, column 0. 0\n[1 ! 3840 Unexpected end of file around line 1, column 2. 2\n[1 2] ! 3840 Badly formed array around line 1, column 3. 3\n[,1] ! 3840 Invalid value around line 1, column 1. 1\n{\"a\"} ! 3840 No value for key in object around line 1, column 4. 4\n{\"a\" 1} ! 3840 No value for key in object around line 1, column 5. 5\n{1:2} ! 3840 No string key for value in object around line 1, column 1. 1\n{\"a\":1 \"b\":2} ! 3840 Badly formed object around line 1, column 7. 7\n[tru] ! 3840 Something looked like a 'true' but wasn't around line 1, column 1. 1\n[01] ! 3840 Number with leading zero around line 1, column 2. 2\n[-] ! 3840 Number with minus sign but no digits around line 1, column 2. 2\n[1.] ! 3840 Number with decimal point but no additional digits around line 1, column 3. 3\n[1e] ! 3840 Number with 'e' but no additional digits around line 1, column 3. 3\n[1e999] ! 3840 Number wound up as NaN around line 1, column 1. 1\n[\"a ! 3840 Unterminated string around line 1, column 1. 1\n[\"\\q\"] ! 3840 Invalid escape sequence around line 1, column 2. 2\n[\"a	b\"] ! 3840 Unescaped control character around line 1, column 3. 3\n[1] x ! 3840 Garbage at end around line 1, column 4. 4\n[  x] ! 3840 Invalid value around line 3, column 2. 5\n[\"\\ud83d\"] ! 3840 Unexpected end of file during string parse (expected low-surrogate code point but did not find one). around line 1, column 2. 2\n[\"\\udc00\"] ! 3840 Unable to convert hex escape sequence (no high character) to UTF8-encoded character. around line 1, column 2. 2\n[nan] ! 3840 Something looked like a 'null' but wasn't around line 1, column 1. 1", told());
}
TEST(json5, "NSJSONReadingJSON5Allowed") {
    const char *const texts[] = {"{a: 'it', $b_1: 0x1F}", "[+1, .5, 5., Infinity, -Infinity]", "// c\n[1 /* x */, 2,]", "['\\x41\\v']"};
    for (size_t i = 0; i < 3; i++)
        reads(texts[i], NSJSONReadingJSON5Allowed);
    SAYS("{a: 'it', $b_1: 0x1F} = { \"$b_1\" = 31; a = it; }\n[+1, .5, 5., Infinity, -Infinity] = [1:q 0.5:d 5:q inf:d -inf:d]\n// c [1 /* x */, 2,] = [1:q 2:q]", told());
}
TEST(depth, "+[NSJSONSerialization JSONObjectWithData:options:error:]  ") {
    for (int depth = 512; depth < 516; depth++) {
        NSString *text = [[@"" stringByPaddingToLength:(NSUInteger)depth withString:@"[" startingAtIndex:0] stringByPaddingToLength:2 * (NSUInteger)depth withString:@"]" startingAtIndex:0];
        NSError *error = nil;
        id value = [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:&error];
        say(@"%d %d %@", depth, value != nil, [[error userInfo] objectForKey:@"NSJSONSerializationErrorIndex"]);
    }
    SAYS("512 1 (null)\n513 1 (null)\n514 0 513\n515 0 513", told());
}
TEST(encodings, "+[NSJSONSerialization JSONObjectWithData:options:error:]   ") {
    const NSStringEncoding encodings[] = {NSUTF16LittleEndianStringEncoding, NSUTF16BigEndianStringEncoding, NSUTF32LittleEndianStringEncoding, NSUTF32BigEndianStringEncoding,
                                          NSUTF16StringEncoding};
    for (int i = 0; i < 5; i++)
        say(@"%@", tell([NSJSONSerialization JSONObjectWithData:[@"[\"é\"]" dataUsingEncoding:encodings[i]] options:0 error:NULL]));
    SAYS("[é]\n[é]\n[é]\n[é]\n[é]", told());
}
TEST(mutability, "NSJSONReadingMutableContainers") {
    NSMutableDictionary *table = [NSJSONSerialization JSONObjectWithData:utf8("{\"a\":[1]}") options:NSJSONReadingMutableContainers error:NULL];
    [[table objectForKey:@"a"] addObject:@2];
    [table setObject:@3 forKey:@"b"];
    EXPECT_UINT([[table objectForKey:@"a"] count], 2);
    EXPECT_UINT([table count], 2);
}

static NSString *written(id object, NSJSONWritingOptions options) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:options error:NULL];
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
}
TEST(writing, "+[NSJSONSerialization dataWithJSONObject:options:error:]") {
    say(@"%@", written(@[@1, @1.5, @0.1f, @1e20, @1e-7, @100.0, @YES, @NO, [NSNull null], @18446744073709551615ULL, @-5, @'a'], 0));
    say(@"%@", written(@[@"a\"\\/\b\f\n\r\t\x01é\u2028"], 0));
    say(@"%@", written(@[@"/"], NSJSONWritingWithoutEscapingSlashes));
    say(@"%@", written(@"x", NSJSONWritingFragmentsAllowed));
    say(@"%@", [written(@{@"b": @[@1, @{}], @"a": @[], @"a10": @1, @"a2": @2, @"B": @3}, NSJSONWritingSortedKeys)  description]);
    say(@"%@", [written(@{@"b": @[@1, @{}], @"a": @[]}, NSJSONWritingSortedKeys | NSJSONWritingPrettyPrinted) stringByReplacingOccurrencesOfString:@"\n" withString:@"|"]);
    SAYS("[1,1.5,0.10000000149011612,1e+20,9.9999999999999995e-08,100,true,false,null,18446744073709551615,-5,97]\n[\"a\\\"\\\\\\/\\b\\f\\n\\r\\t\\u0001é \"]\n[\"/\"]\n\"x\"\n{\"a\":[],\"a2\":2,\"a10\":1,\"b\":[1,{}],\"B\":3}\n{|  \"a\" : [||  ],|  \"b\" : [|    1,|    {||    }|  ]|}", told());
}
TEST(not_json, "+[NSJSONSerialization isValidJSONObject:]") {
    id objects[] = {@[], @{}, @"x", @[@(NAN)], @{@1: @2}, @[[NSDate date]], @[@[@(INFINITY)]], @{@"a": @[[NSNull null]]}};
    for (int i = 0; i < 8; i++)
        say(@"%d", [NSJSONSerialization isValidJSONObject:objects[i]]);
    TRY(written(@"x", 0));
    TRY(written(@[@(NAN)], 0));
    TRY(written(@{@1: @2}, 0));
    TRY(written(nil, 0));
    SAYS("1\n1\n0\n0\n0\n0\n0\n1\nNSInvalidArgumentException: *** +[NSJSONSerialization dataWithJSONObject:options:error:]: Invalid top-level type in JSON write\nNSInvalidArgumentException: Invalid number value (NaN) in JSON write\nNSInvalidArgumentException: Invalid (non-string) key in JSON dictionary\nNSInvalidArgumentException: *** +[NSJSONSerialization dataWithJSONObject:options:error:]: value parameter is nil", told());
}
TEST(streams, "+[NSJSONSerialization writeJSONObject:toStream:options:error:]") {
    NSOutputStream *out = [NSOutputStream outputStreamToMemory];
    [out open];
    say(@"%ld", (long)[NSJSONSerialization writeJSONObject:@[@1, @"b"] toStream:out options:0 error:NULL]);
    NSInputStream *in = [NSInputStream inputStreamWithData:[out propertyForKey:NSStreamDataWrittenToMemoryStreamKey]];
    [in open];
    say(@"%@", tell([NSJSONSerialization JSONObjectWithStream:in options:0 error:NULL]));
    SAYS("7\n[1:q b]", told());
}
