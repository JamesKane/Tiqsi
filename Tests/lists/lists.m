/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/property-lists.md */
#include "../Harness/tq.h"

#include <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <string.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations" /* programs still call them */

#define DATA(TEXT) [NSData dataWithBytes:(TEXT) length:sizeof(TEXT) - 1]
static id read_list(NSData *data, NSPropertyListFormat *format, NSError **error) {
    return [NSPropertyListSerialization propertyListWithData:data options:0 format:format error:error];
}
static NSData *write_list(id list, NSPropertyListFormat format) {
    return [NSPropertyListSerialization dataWithPropertyList:list format:format options:0 error:NULL];
}
static const char *kind_of(id object) {
    return !object                                    ? "-"
           : [object isKindOfClass:[NSString class]]     ? "S"
           : [object isKindOfClass:[NSNumber class]]     ? [object objCType]
           : [object isKindOfClass:[NSDictionary class]] ? "D"
           : [object isKindOfClass:[NSArray class]]      ? "A"
           : [object isKindOfClass:[NSData class]]       ? "B"
                                                      : "T";
}

/* The text, its length, the kind of what it says (a number's type, - for an error), and that thing's description. */
typedef struct {
    const char *text;
    int length;
    const char *kind, *description;
} Row;
static void check(const Row *rows, size_t count, NSPropertyListFormat expected) {
    for (size_t i = 0; i < count; i++) {
        NSPropertyListFormat format = 0;
        NSError *error = nil;
        id list = read_list([NSData dataWithBytes:rows[i].text length:(NSUInteger)rows[i].length], &format, &error);
        tq_note("row %zu: %s", i, rows[i].text);
        EXPECT_CSTR(kind_of(list), rows[i].kind);
        if (list) {
            EXPECT_CSTR([[list description] UTF8String], rows[i].description);
            EXPECT_UINT(format, expected);
        } else {
            EXPECT_INT([error code], NSPropertyListReadCorruptError);
        }
    }
}
static const Row old[] = {
    {"abc", 3, "S", "abc"},
    {"\"a b\"", 5, "S", "a b"},
    {"(a,b,)", 6, "A", "(\n    a,\n    b\n)"},
    {"(a,,b)", 6, "-", ""},
    {"{a=b;}", 6, "D", "{\n    a = b;\n}"},
    {"{a=b}", 5, "-", ""},
    {"{a;}", 4, "D", "{\n    a = a;\n}"},
    {"{a;b=c;}", 8, "D", "{\n    a = a;\n    b = c;\n}"},
    {"a=b;", 4, "D", "{\n    a = b;\n}"},
    {"\"a\"=\"b\";\nc=d;", 13, "D", "{\n    a = b;\n    c = d;\n}"},
    {"a;b;", 4, "D", "{\n    a = a;\n    b = b;\n}"},
    {"/* c */ {a=b; // x\n}", 20, "D", "{\n    a = b;\n}"},
    {"<0aff>", 6, "B", "{length = 2, bytes = 0x0aff}"},
    {"<0a ff 1>", 9, "-", ""},
    {"<0a>", 4, "B", "{length = 1, bytes = 0x0a}"},
    {"<0afx>", 6, "-", ""},
    {"{a=1;b=1.5;}", 12, "D", "{\n    a = 1;\n    b = \"1.5\";\n}"},
    {"'x y'", 5, "S", "x y"},
    {"\"\\n\\t\\\"\\\\\\101\\U00e9\\q\"", 22, "S", "\n\t\"\\A\303\251q"},
    {"()", 2, "A", "(\n)"},
    {"{}", 2, "D", "{\n}"},
    {"", 0, "-", ""},
    {"   ", 3, "D", "{\n}"},
    {"a b", 3, "-", ""},
    {"{a=(1,{b=c;});}", 15, "D", "{\n    a =     (\n        1,\n                {\n            b = c;\n        }\n    );\n}"},
    {"a/b.c:d-e_f$g", 13, "S", "a/b.c:d-e_f$g"},
    {"a@b", 3, "-", ""},
    {"{\"a\"=\"b\";};", 11, "-", ""},
    {"(a b)", 5, "-", ""},
    {"{a=b;c=d;a=z;}", 14, "D", "{\n    a = z;\n    c = d;\n}"},
    {"a = b; c", 8, "-", ""},
    {"\"unterminated", 13, "-", ""},
    {"(a", 2, "-", ""},
    {"{(a)=b;}", 8, "-", ""},
    {"<*I5>", 5, "-", ""},
    {"<*D2020-01-02 03:04:05 +0000>", 29, "-", ""},
    {"<*BY>", 5, "-", ""},
    {"<*R1.5>", 7, "-", ""},
    {"\303\251=x;", 5, "-", ""},
    {"\"\303\251\"", 4, "S", "\303\251"},
    {"\377\376a", 3, "-", ""},
    {"\377\376a\000b\000", 6, "S", "ab"},
    {"\357\273\277{a=b;}", 9, "D", "{\n    a = b;\n}"},
    {"//only", 6, "D", "{\n}"},
    {"/*x*/", 5, "D", "{\n}"},
    {"a=b;/*", 6, "D", "{\n    a = b;\n}"},
};
TEST(old_text, "+[NSPropertyListSerialization propertyListWithData:options:format:error:]") {
    check(old, sizeof old / sizeof *old, NSPropertyListOpenStepFormat);
}
static const Row xml[] = {
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string>a&amp;b&lt;&#65;&#x42;&quot;&apos;&gt;</string></plist>", 105, "S", "a&b<AB\"'>"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string>a&bogus;</string></plist>", 75, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string><![CDATA[<x>&]]>y</string></plist>", 84, "S", "<x>&y"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string/></plist>", 59, "S", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string></string></plist>", 67, "S", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><integer>12</integer></plist>", 71, "q", "12"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><integer>-9223372036854775808</integer></plist>", 89, "q", "-9223372036854775808"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><integer>18446744073709551615</integer></plist>", 89, "Q", "18446744073709551615"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><integer>18446744073709551616</integer></plist>", 89, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><integer>0x1F</integer></plist>", 73, "q", "31"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><integer>-0x1</integer></plist>", 73, "q", "-1"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><integer> 5 </integer></plist>", 72, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><integer>5x</integer></plist>", 71, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><integer></integer></plist>", 69, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><integer/></plist>", 60, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><integer>+5</integer></plist>", 71, "q", "5"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><real>1.5</real></plist>", 66, "d", "1.5"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><real>nan</real></plist>", 66, "d", "nan"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><real>inf</real></plist>", 66, "d", "inf"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><real>-infinity</real></plist>", 72, "d", "-inf"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><real>1e400</real></plist>", 68, "d", "inf"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><real>x</real></plist>", 64, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><real></real></plist>", 63, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><true/></plist>", 57, "c", "1"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><true></true></plist>", 63, "c", "1"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><false/></plist>", 58, "c", "0"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><date>2020-01-02T03:04:05Z</date></plist>", 83, "T", "2020-01-02 03:04:05 +0000"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><date>2020-01-02</date></plist>", 73, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><data>SGk=</data></plist>", 67, "B", "{length = 2, bytes = 0x4869}"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><data> S G\nk = </data></plist>", 72, "B", "{length = 2, bytes = 0x4869}"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><data>S!Gk=</data></plist>", 68, "B", "{length = 2, bytes = 0x4869}"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><data/></plist>", 57, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><array><string>a</string><integer>1</integer></array></plist>", 103, "A", "(\n    a,\n    1\n)"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><array/></plist>", 58, "A", "(\n)"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>a</key><string>b</string></dict></plist>", 93, "D", "{\n    a = b;\n}"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>a</key></dict></plist>", 75, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><string>a</string><string>b</string></dict></plist>", 99, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>a</key><string>b</string><key>a</key><string>c</string></dict></plist>", 123, "D", "{\n    a = c;\n}"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><dict/></plist>", 57, "D", "{\n}"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><foo/></plist>", 56, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"></plist>", 50, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string>a</string><string>b</string></plist>", 86, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string>a</array></plist>", 67, "-", ""},
    {"<string>a</string>", 18, "S", "a"},
    {"<dict><key>a</key><integer>1</integer></dict>", 45, "D", "{\n    a = 1;\n}"},
    {"<?xml version=\"1.0\"?><plist><string>a", 37, "-", ""},
    {"<!DOCTYPE plist PUBLIC \"x\" \"y\"><plist><string>a</string></plist>", 64, "S", "a"},
    {"<!-- c --><plist><!-- d --><string>a</string></plist>", 53, "S", "a"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string>a<!-- b -->c</string></plist>", 79, "-", ""},
    {"<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?><plist><string>\351</string></plist>", 76, "S", "\303\251"},
    {"<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist><string>\351</string></plist>", 71, "-", ""},
    {"<?xml version=\"1.0\"?><plist><string>a</string></plist>trailing", 62, "S", "a"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string a=\"b\">c</string></plist>", 74, "S", "c"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><array><string>a</string></plist>", 75, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string>a\r\nb</string></plist>", 71, "S", "a\r\nb"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string>&#0;</string></plist>", 71, "S", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><string>&#x1F600;</string></plist>", 76, "S", "\360\237\230\200"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><date>2020-13-02T03:04:05Z</date></plist>", 83, "T", "2021-01-02 03:04:05 +0000"},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"><date>x</date></plist>", 64, "-", ""},
    {"<?xml version=\"1.0\"?><plist version=\"1.0\"> <string> a </string> </plist>", 72, "S", " a "},
};
TEST(xml_text, "+[NSPropertyListSerialization propertyListWithData:options:format:error:]") {
    check(xml, sizeof xml / sizeof *xml, NSPropertyListXMLFormat_v1_0);
}

#define HEAD                                                                                        \
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"                                                  \
    "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n"
static id everything(void) {
    return @{
        @"b" : @1, @"B" : @[@"x", @YES, @NO], @"c" : @1.5, @"d" : DATA("hello world, this is a longer data that wraps around the line of base sixty-four"),
        @"e" : [NSDate dateWithTimeIntervalSinceReferenceDate:86400], @"\u00E9<&>" : @"\"'", @"f" : @{}, @"g" : @[], @"h" : [NSData data],
        @"i" : @-1, @"j" : @18446744073709551615ULL, @"k" : @"\U0001F600"
    };
}
TEST(xml_written, "+[NSPropertyListSerialization dataWithPropertyList:format:options:error:]") {
    NSString *text = [[[NSString alloc] initWithData:write_list(everything(), NSPropertyListXMLFormat_v1_0) encoding:NSUTF8StringEncoding] autorelease];
    EXPECT_CSTR([text UTF8String], HEAD
        "<dict>\n\t<key>B</key>\n\t<array>\n\t\t<string>x</string>\n\t\t<true/>\n\t\t<false/>\n\t</array>\n\t<key>b</key>\n\t<integer>1</integer>\n"
        "\t<key>c</key>\n\t<real>1.5</real>\n\t<key>d</key>\n\t<data>\n\taGVsbG8gd29ybGQsIHRoaXMgaXMgYSBsb25nZXIgZGF0YSB0aGF0IHdyYXBzIGFyb3Vu\n"
        "\tZCB0aGUgbGluZSBvZiBiYXNlIHNpeHR5LWZvdXI=\n\t</data>\n\t<key>e</key>\n\t<date>2001-01-02T00:00:00Z</date>\n\t<key>f</key>\n\t<dict/>\n"
        "\t<key>g</key>\n\t<array/>\n\t<key>h</key>\n\t<data>\n\t</data>\n\t<key>i</key>\n\t<integer>-1</integer>\n\t<key>j</key>\n"
        "\t<integer>18446744073709551615</integer>\n\t<key>k</key>\n\t<string>\xF0\x9F\x98\x80</string>\n\t<key>\xC3\xA9&lt;&amp;&gt;</key>\n\t<string>\"'</string>\n"
        "</dict>\n</plist>\n");
}

TEST(there_and_back, "+[NSPropertyListSerialization dataWithPropertyList:format:options:error:]") {
    static const NSPropertyListFormat formats[] = {NSPropertyListXMLFormat_v1_0, NSPropertyListBinaryFormat_v1_0};
    for (int i = 0; i < 2; i++) {
        NSPropertyListFormat format = 0;
        id back = read_list(write_list(everything(), formats[i]), &format, NULL);
        tq_note("format %lu", (unsigned long)formats[i]);
        EXPECT([back isEqual:everything()]);
        EXPECT_UINT(format, formats[i]);
        EXPECT_PTR([[back objectForKey:@"B"] objectAtIndex:1], (id)kCFBooleanTrue);
    }
}

/* The object alone, between the header and the table: 8 bytes, and 33 more after it. */
static void expect_object(id object, const char *bytes, size_t length) {
    NSData *data = write_list(object, NSPropertyListBinaryFormat_v1_0);
    EXPECT_UINT([data length], 8 + length + 33);
    EXPECT_BYTES([data bytes], [data length] < 8 + length ? 0 : 8, "bplist00", 8);
    if ([data length] >= 8 + length)
        EXPECT_BYTES((const char *)[data bytes] + 8, length, bytes, length);
}
#define OBJECT(LIST, BYTES) expect_object(LIST, BYTES, sizeof(BYTES) - 1)
TEST(binary_objects, "+[NSPropertyListSerialization dataWithPropertyList:format:options:error:]") {
    OBJECT(@YES, "\x09");
    OBJECT(@1, "\x10\x01");
    OBJECT(@300, "\x11\x01\x2C");
    OBJECT(@70000, "\x12\x00\x01\x11\x70");
    OBJECT(@-1, "\x13\xFF\xFF\xFF\xFF\xFF\xFF\xFF\xFF");
    OBJECT([NSNumber numberWithUnsignedLongLong:18446744073709551615ULL], "\x14\0\0\0\0\0\0\0\0\xFF\xFF\xFF\xFF\xFF\xFF\xFF\xFF");
    OBJECT(@1.5f, "\x22\x3F\xC0\0\0");
    OBJECT(@1.5, "\x23\x3F\xF8\0\0\0\0\0\0");
    OBJECT([NSNumber numberWithFloat:INFINITY], "\x23\x7F\xF0\0\0\0\0\0\0");
    OBJECT([NSDate dateWithTimeIntervalSinceReferenceDate:0.5], "\x33\x3F\xE0\0\0\0\0\0\0");
    OBJECT(@"abc", "\x53" "abc");
    OBJECT(@"\u00E9", "\x61\x00\xE9");
    OBJECT(DATA("abcdefghijklmnop"), "\x4F\x10\x10" "abcdefghijklmnop");
}
TEST(equal_values_once, "+[NSPropertyListSerialization dataWithPropertyList:format:options:error:]") {
    NSString *word = @"zz";
    NSArray *list = @[word, word, @7, @7, word];
    static const char expected[] = "bplist00\xA5\x01\x01\x02\x02\x01\x52zz\x10\x07\x08\x0E\x11";
    NSData *data = write_list(list, NSPropertyListBinaryFormat_v1_0);
    EXPECT_BYTES([data bytes], [data length] - 32, expected, sizeof expected - 1);
}

/* A list of one object, with an end that says it. */
#define END(COUNT, TOP, TABLE) "\0\0\0\0\0\0\x01\x01\0\0\0\0\0\0\0" COUNT "\0\0\0\0\0\0\0" TOP "\0\0\0\0\0\0\0" TABLE
TEST(binary_that_is_read, "+[NSPropertyListSerialization propertyListWithData:options:format:error:]") {
#define READ(BYTES) read_list(DATA(BYTES), NULL, NULL)
    EXPECT([READ("bplist00\x51" "a\x08" END("\x01", "\0", "\x0A")) isEqual:@"a"]);
    EXPECT([READ("bplist01\x51" "a\x08" END("\x01", "\0", "\x0A")) isEqual:@"a"]);
    EXPECT_PTR(READ("bplist00\x51" "a\x08" END("\x01", "\x01", "\x0A")), NULL);  /* no such object */
    EXPECT_PTR(READ("bplist00\x51" "a\x30" END("\x01", "\0", "\x0A")), NULL);    /* outside the file */
    EXPECT_PTR(READ("bplist00\x5F\x10\x40\x08" END("\x01", "\0", "\x0B")), NULL); /* longer than the file */
    EXPECT_PTR(READ("bplist00\xA1\x00\x08" END("\x01", "\0", "\x0A")), NULL);     /* an array in itself */
    EXPECT_PTR(READ("bplist00\x51" "a\x08" END("\x7F", "\0", "\x0A")), NULL);    /* more objects than there are */
    EXPECT([READ("bplist00") isEqual:@"bplist00"]); /* a word */
}

TEST(what_is_no_list, "+[NSPropertyListSerialization propertyList:isValidForFormat:]") {
#define VALID(LIST, FORMAT) [NSPropertyListSerialization propertyList:LIST isValidForFormat:FORMAT]
    EXPECT(VALID((@{@"a" : @[@1]}), NSPropertyListXMLFormat_v1_0) && !VALID((@{@1 : @2}), NSPropertyListXMLFormat_v1_0));
    EXPECT(!VALID(@1, NSPropertyListOpenStepFormat) && VALID(@"a", NSPropertyListOpenStepFormat));
    EXPECT(!VALID([NSNull null], NSPropertyListBinaryFormat_v1_0));
    NSError *error = nil;
    EXPECT_PTR([NSPropertyListSerialization dataWithPropertyList:@[[NSNull null]] format:NSPropertyListXMLFormat_v1_0 options:0 error:&error], NULL);
    EXPECT_INT([error code], NSPropertyListWriteStreamError);
    EXPECT_PTR(write_list(@"a", NSPropertyListOpenStepFormat), NULL);
}

TEST(what_may_be_changed, "+[NSPropertyListSerialization propertyListWithData:options:format:error:]") {
#define WITH(OPTIONS) [NSPropertyListSerialization propertyListWithData:DATA("{a=(b);}") options:OPTIONS format:NULL error:NULL]
    NSMutableDictionary *outer = WITH(NSPropertyListMutableContainers);
    [outer setObject:@"c" forKey:@"d"];
    [[outer objectForKey:@"a"] addObject:@"e"];
    EXPECT([outer isEqual:(@{@"a" : @[@"b", @"e"], @"d" : @"c"})]);
    outer = WITH(NSPropertyListMutableContainersAndLeaves);
    [[[outer objectForKey:@"a"] objectAtIndex:0] appendString:@"f"];
    EXPECT([outer isEqual:(@{@"a" : @[@"bf"]})]);
    id constant = @{@"a" : @[@"b"]};
    NSMutableDictionary *copy = [(id)CFPropertyListCreateDeepCopy(NULL, (CFPropertyListRef)constant, kCFPropertyListMutableContainers) autorelease];
    [[copy objectForKey:@"a"] addObject:@"g"];
    EXPECT([copy isEqual:(@{@"a" : @[@"b", @"g"]})] && [constant isEqual:(@{@"a" : @[@"b"]})]);
}

TEST(streams_of_lists, "+[NSPropertyListSerialization writePropertyList:toStream:format:options:error:]") {
    NSOutputStream *out = [NSOutputStream outputStreamToMemory];
    [out open];
    NSInteger count = [NSPropertyListSerialization writePropertyList:everything() toStream:out format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    NSData *data = [out propertyForKey:NSStreamDataWrittenToMemoryStreamKey];
    EXPECT_INT(count, (NSInteger)[data length]);
    EXPECT([data isEqual:write_list(everything(), NSPropertyListBinaryFormat_v1_0)]);
    NSInputStream *in = [NSInputStream inputStreamWithData:data];
    [in open];
    EXPECT([[NSPropertyListSerialization propertyListWithStream:in options:0 format:NULL error:NULL] isEqual:everything()]);
}

TEST(old_functions, "CFPropertyListCreateFromXMLData") {
    CFStringRef reason = NULL;
    CFDataRef data = CFPropertyListCreateXMLData(NULL, (CFPropertyListRef)@[@1]);
    EXPECT([[(id)CFPropertyListCreateFromXMLData(NULL, data, 0, &reason) autorelease] isEqual:@[@1]]);
    CFRelease(data);
    EXPECT_PTR(CFPropertyListCreateFromXMLData(NULL, (CFDataRef)DATA("(a"), 0, &reason), NULL);
    REQUIRE(reason);
    EXPECT(CFStringGetLength(reason) > 0);
    CFRelease(reason);
}

TEST(lists_in_strings, "-[NSString propertyList]") {
    EXPECT([[@"{a = (b, c);}" propertyList] isEqual:(@{@"a" : @[@"b", @"c"]})]);
    EXPECT([[@"\"a\" = \"b\"; c;" propertyListFromStringsFileFormat] isEqual:(@{@"a" : @"b", @"c" : @"c"})]);
    EXPECT_PTR([@"(a)" propertyListFromStringsFileFormat], NULL);
    EXPECT(CAUGHT([@"{{" propertyList]) && CAUGHT([@"" propertyList]));
    EXPECT_CSTR([[(@{@"a" : @"b\"\n", @"\u00E9" : @"\u00FC\t"}) descriptionInStringsFileFormat] UTF8String],
                "\"a\" = \"b\\\"\\n\";\n\"\\U00e9\" = \"\\U00fc\\t\";\n");
}
