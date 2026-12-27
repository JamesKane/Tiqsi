/* SPDX-License-Identifier: BSD-2-Clause */
/* A URL in parts that can be changed (docs/designs/storage.md §2). Each part is kept escaped; the host is kept with its own
   characters escaped, and goes into the text in Punycode. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#import <Foundation/Foundation.h>

#include "TqInternal.h"
#include "TqLocaleData.h"
#include "TqRuntime.h"

enum { Scheme, User, Password, Host, Port, Path, Query, Fragment };

/* What each part may have as it is: letters and digits, and these. */
static const char *const allowed[] = {
    [Scheme] = "+-.", [User] = "-._~!$&'()*+,;=", [Password] = "-._~!$&'()*+,;=", [Host] = "-._~!$&'()*+,;=", [Port] = "",
    [Path] = "-._~!$&'()*+,;=:@/", [Query] = "-._~!$&'()*+,;=:@/?", [Fragment] = "-._~!$&'()*+,;=:@/?"};
static const char item_allowed[] = "-._~!$'()*+,;:@/?"; /* in a name or value: not & and = */

static bool plain(unsigned char c, const char *also) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || (c && strchr(also, c));
}
static bool hex(char c) { return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'); }

/* With keeps, what is an escape already stays one. */
static NSString *escaped(const char *text, size_t length, const char *also, bool keeps) {
    char *made = malloc(length * 3 + 1);
    size_t to = 0;
    for (size_t i = 0; i < length; i++) {
        unsigned char c = (unsigned char)text[i];
        if (plain(c, also) || (keeps && c == '%' && i + 2 < length && hex(text[i + 1]) && hex(text[i + 2])))
            made[to++] = (char)c;
        else
            to += (size_t)snprintf(made + to, 4, "%%%02X", c);
    }
    NSString *string = [[[NSString alloc] initWithBytes:made length:to encoding:NSUTF8StringEncoding] autorelease];
    free(made);
    return string;
}
static NSString *escape(NSString *text, const char *also) {
    const char *bytes = [text UTF8String];
    return bytes ? escaped(bytes, strlen(bytes), also, false) : nil;
}
static bool is_escaped(NSString *text, const char *also) {
    const char *bytes = [text UTF8String];
    size_t length = bytes ? strlen(bytes) : 0;
    for (size_t i = 0; i < length; i++)
        if (!plain((unsigned char)bytes[i], also) && !(bytes[i] == '%' && i + 2 < length && hex(bytes[i + 1]) && hex(bytes[i + 2])))
            return false;
    return bytes != NULL;
}
static NSString *plain_text(NSString *escapes) {
    NSString *text = [escapes stringByRemovingPercentEncoding];
    return text ? text : escapes;
}

/* An address in brackets is no name, and is kept as it is. */
static bool is_address(NSString *host) { return [host hasPrefix:@"["] && [host hasSuffix:@"]"]; }
static bool good_address(NSString *host) {
    NSString *inside = [host substringWithRange:NSMakeRange(1, [host length] - 2)];
    return is_escaped(inside, "-._~!$&'()*+,;=:");
}

@implementation NSURLQueryItem

+ (instancetype)queryItemWithName:(NSString *)name value:(NSString *)value { return [[[self alloc] initWithName:name value:value] autorelease]; }
- (instancetype)init { return [self initWithName:@"" value:nil]; }
- (instancetype)initWithName:(NSString *)name value:(NSString *)value {
    if ((self = [super init]))
        _tq_name = name ? [name copy] : @"", _tq_value = [value copy];
    return self;
}
- (void)dealloc {
    [_tq_name release];
    [_tq_value release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (NSString *)name { return _tq_name; }
- (NSString *)value { return _tq_value; }
- (BOOL)isEqual:(id)other {
    if (![other isKindOfClass:[NSURLQueryItem class]])
        return NO;
    NSString *value = [other value];
    return [_tq_name isEqual:[other name]] && (_tq_value == value || [_tq_value isEqual:value]);
}
- (NSUInteger)hash { return [_tq_name hash] ^ [_tq_value hash]; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<%s %p> {name = %@, value = %@}", class_getName([self class]), self, _tq_name, _tq_value];
}

@end

@implementation NSURLComponents

- (void)tq_put:(NSString *)text at:(int)part {
    text = [text copy];
    [_tq_parts[part] release];
    _tq_parts[part] = text;
}
/* A part as it stands in a text, which is repaired or refused. */
- (BOOL)tq_take:(const char *)text length:(size_t)length at:(int)part repairs:(BOOL)repairs {
    NSString *given = [[[NSString alloc] initWithBytes:text length:length encoding:NSUTF8StringEncoding] autorelease];
    if (!given)
        return NO;
    if (part == Host && is_address(given)) {
        if (!good_address(given))
            return NO;
        [self tq_put:given at:part];
        return YES;
    }
    if (!repairs && !is_escaped(given, allowed[part]))
        return NO;
    [self tq_put:repairs ? escaped(text, length, allowed[part], true) : given at:part];
    return YES;
}
- (BOOL)tq_read:(NSString *)string repairs:(BOOL)repairs {
    const char *text = [string UTF8String];
    if (!text)
        return NO;
    size_t scheme = strcspn(text, ":/?#");
    if (text[scheme] == ':') {
        if (!scheme || !((text[0] | 32) >= 'a' && (text[0] | 32) <= 'z'))
            return NO;
        for (size_t i = 0; i < scheme; i++)
            if (!plain((unsigned char)text[i], allowed[Scheme]))
                return NO;
        [self tq_take:text length:scheme at:Scheme repairs:NO];
        text += scheme + 1;
    }
    if (text[0] == '/' && text[1] == '/') {
        text += 2;
        size_t length = strcspn(text, "/?#");
        const char *end = text + length, *at = NULL;
        for (const char *c = text; c < end; c++)
            if (*c == '@')
                at = c;
        if (at) {
            const char *colon = memchr(text, ':', (size_t)(at - text));
            if (![self tq_take:text length:(size_t)((colon ? colon : at) - text) at:User repairs:repairs] ||
                (colon && ![self tq_take:colon + 1 length:(size_t)(at - colon - 1) at:Password repairs:repairs]))
                return NO;
            text = at + 1;
        }
        const char *port = NULL;
        for (const char *c = text; c < end; c++)
            port = *c == ':' ? c : *c == ']' ? NULL : port;
        if (port) {
            for (const char *c = port + 1; c < end; c++)
                if (*c < '0' || *c > '9')
                    return NO;
            [self tq_take:port + 1 length:(size_t)(end - port - 1) at:Port repairs:NO];
        }
        if (![self tq_take:text length:(size_t)((port ? port : end) - text) at:Host repairs:repairs])
            return NO;
        /* An international name is kept as its own characters. */
        char name[1024];
        const char *host = [_tq_parts[Host] UTF8String];
        long made = strstr(host, "xn--") ? TqDataHostInUnicode(host, (long)strlen(host), name, (int)sizeof name) : 0;
        if (made)
            [self tq_put:escaped(name, (size_t)made, allowed[Host], false) at:Host];
        text = end;
    }
    size_t path = strcspn(text, "?#");
    if (![self tq_take:text length:path at:Path repairs:repairs])
        return NO;
    text += path;
    if (*text == '?') {
        size_t query = strcspn(++text, "#");
        if (![self tq_take:text length:query at:Query repairs:repairs])
            return NO;
        text += query;
    }
    return *text != '#' || [self tq_take:text + 1 length:strlen(text + 1) at:Fragment repairs:repairs];
}

- (instancetype)init {
    if ((self = [super init]))
        [self tq_put:@"" at:Path];
    return self;
}
- (instancetype)initWithString:(NSString *)string { return [self initWithString:string encodingInvalidCharacters:YES]; }
- (instancetype)initWithString:(NSString *)string encodingInvalidCharacters:(BOOL)encoding {
    if ((self = [self init]) && ![self tq_read:string repairs:encoding]) {
        [self release];
        return nil;
    }
    return self;
}
- (instancetype)initWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve {
    return [self initWithString:resolve ? [url absoluteString] : [url relativeString]];
}
+ (instancetype)componentsWithString:(NSString *)string { return [[[self alloc] initWithString:string] autorelease]; }
+ (instancetype)componentsWithString:(NSString *)string encodingInvalidCharacters:(BOOL)encoding {
    return [[[self alloc] initWithString:string encodingInvalidCharacters:encoding] autorelease];
}
+ (instancetype)componentsWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve {
    return [[[self alloc] initWithURL:url resolvingAgainstBaseURL:resolve] autorelease];
}
- (void)dealloc {
    for (int i = 0; i < 8; i++)
        [_tq_parts[i] release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    NSURLComponents *copy = [[[self class] alloc] init];
    for (int i = 0; i < 8; i++)
        [copy tq_put:_tq_parts[i] at:i];
    return copy;
}
- (NSString *)tq_part:(int)part { return _tq_parts[part]; }
- (BOOL)isEqual:(id)other {
    if (![other isKindOfClass:[NSURLComponents class]])
        return NO;
    for (int i = 0; i < 8; i++) {
        NSString *a = _tq_parts[i], *b = [other tq_part:i];
        if (a != b && ![a isEqual:b])
            return NO;
    }
    return YES;
}
- (NSUInteger)hash { return [_tq_parts[Host] hash] ^ [_tq_parts[Path] hash]; }
- (NSString *)description {
    static NSString *const names[] = {@"scheme", @"user", @"password", @"host", @"port", @"path", @"query", @"fragment"};
    NSMutableString *text = [NSMutableString stringWithFormat:@"<%s %p> {", class_getName([self class]), self];
    for (int i = 0; i < 8; i++)
        if (_tq_parts[i])
            [text appendFormat:@"%@%@ = %@", [text hasSuffix:@"{"] ? @"" : @", ", names[i], i == Password ? @"…" : plain_text(_tq_parts[i])];
    [text appendString:@"}"];
    return text;
}

/* ---- The whole */

- (NSString *)encodedHost {
    NSString *host = _tq_parts[Host];
    if (!host || is_address(host) || ![host rangeOfString:@"%"].length)
        return host;
    const char *name = [plain_text(host) UTF8String];
    char made[1024];
    bool foreign = false;
    for (const char *c = name; *c; c++)
        foreign |= *c < 0;
    long length = foreign ? TqDataHostInASCII(name, (long)strlen(name), made, (int)sizeof made) : 0;
    NSString *ascii = length ? [[[NSString alloc] initWithBytes:made length:(NSUInteger)length encoding:NSUTF8StringEncoding] autorelease] : nil;
    return ascii && is_escaped(ascii, allowed[Host]) ? ascii : host;
}

/* The text, and where each part is in it. nil if the parts make no URL. */
- (NSString *)tq_text:(NSRange *)ranges {
    NSString *path = _tq_parts[Path];
    BOOL authority = _tq_parts[User] || _tq_parts[Password] || _tq_parts[Host] || _tq_parts[Port];
    if (authority ? [path length] && ![path hasPrefix:@"/"] : [path hasPrefix:@"//"])
        return nil;
    NSMutableString *text = [NSMutableString string];
    static NSString *const before[] = {@"", @"", @":", @"", @":", @"", @"?", @"#"};
    for (int i = 0; i < 8; i++) {
        NSString *part = i == Host ? [self encodedHost] : _tq_parts[i];
        if (i == User && authority)
            [text appendString:@"//"];
        if (i == Host && (_tq_parts[User] || _tq_parts[Password]))
            [text appendString:@"@"];
        if (part)
            [text appendString:before[i]];
        if (i == Path && !authority && !_tq_parts[Scheme]) {
            /* A colon in the first name would end a scheme. */
            NSUInteger slash = [part rangeOfString:@"/"].location;
            NSUInteger first = slash == NSNotFound ? [part length] : slash;
            part = [[[part substringToIndex:first] stringByReplacingOccurrencesOfString:@":" withString:@"%3A"] stringByAppendingString:[part substringFromIndex:first]];
        }
        if (ranges)
            ranges[i] = part ? NSMakeRange([text length], [part length]) : NSMakeRange(NSNotFound, 0);
        if (part)
            [text appendString:part];
        if (i == Scheme && part)
            [text appendString:@":"];
    }
    return text;
}
- (NSString *)string { return [self tq_text:NULL]; }
- (NSURL *)URL { return [self URLRelativeToURL:nil]; }
- (NSURL *)URLRelativeToURL:(NSURL *)base {
    NSString *text = [self string];
    return text ? [NSURL URLWithString:text relativeToURL:base] : nil;
}
- (NSRange)tq_rangeOf:(int)part {
    NSRange ranges[8];
    return [self tq_text:ranges] ? ranges[part] : NSMakeRange(NSNotFound, 0);
}
- (NSRange)rangeOfScheme { return [self tq_rangeOf:Scheme]; }
- (NSRange)rangeOfUser { return [self tq_rangeOf:User]; }
- (NSRange)rangeOfPassword { return [self tq_rangeOf:Password]; }
- (NSRange)rangeOfHost { return [self tq_rangeOf:Host]; }
- (NSRange)rangeOfPort { return [self tq_rangeOf:Port]; }
- (NSRange)rangeOfPath { return [self tq_rangeOf:Path]; }
- (NSRange)rangeOfQuery { return [self tq_rangeOf:Query]; }
- (NSRange)rangeOfFragment { return [self tq_rangeOf:Fragment]; }

/* ---- The parts */

- (NSString *)scheme { return _tq_parts[Scheme]; }
- (void)setScheme:(NSString *)scheme {
    unichar first = [scheme length] ? [scheme characterAtIndex:0] | 32 : 0;
    if (scheme && (first < 'a' || first > 'z' || !is_escaped(scheme, allowed[Scheme]) || [scheme rangeOfString:@"%"].length))
        TqRaise(TqInvalidArgument, "-[%s setScheme:]: this is no scheme", class_getName([self class]));
    [self tq_put:scheme at:Scheme];
}
- (NSNumber *)port { return [_tq_parts[Port] length] ? [NSNumber numberWithLongLong:[_tq_parts[Port] longLongValue]] : nil; }
- (void)setPort:(NSNumber *)port {
    if (port && [port longLongValue] < 0)
        TqRaise(TqInvalidArgument, "-[%s setPort:]: a port is not negative", class_getName([self class]));
    [self tq_put:port ? [NSString stringWithFormat:@"%lld", [port longLongValue]] : nil at:Port];
}

- (void)tq_put:(NSString *)text escapedAt:(int)part for:(const char *)name {
    if (text && !(part == Host && is_address(text) ? good_address(text) : is_escaped(text, allowed[part])))
        TqRaise(TqInvalidArgument, "-[%s %s]: a character has to be escaped", class_getName([self class]), name);
    [self tq_put:text at:part];
}
#define PART(NAME, SETTER, ESCAPED, ESCAPED_SETTER, INDEX)                                                      \
    -(NSString *)NAME { return plain_text(_tq_parts[INDEX]); }                                                  \
    -(void)SETTER(NSString *)text { [self tq_put:escape(text, allowed[INDEX]) at:INDEX]; }                      \
    -(NSString *)ESCAPED { return _tq_parts[INDEX]; }                                                           \
    -(void)ESCAPED_SETTER(NSString *)text { [self tq_put:text escapedAt:INDEX for:#ESCAPED_SETTER]; }
PART(user, setUser:, percentEncodedUser, setPercentEncodedUser:, User)
PART(password, setPassword:, percentEncodedPassword, setPercentEncodedPassword:, Password)
PART(query, setQuery:, percentEncodedQuery, setPercentEncodedQuery:, Query)
PART(fragment, setFragment:, percentEncodedFragment, setPercentEncodedFragment:, Fragment)

- (NSString *)host { return plain_text(_tq_parts[Host]); }
- (void)setHost:(NSString *)host { [self tq_put:is_address(host) && good_address(host) ? host : escape(host, allowed[Host]) at:Host]; }
- (NSString *)percentEncodedHost { return _tq_parts[Host]; }
- (void)setPercentEncodedHost:(NSString *)host { [self tq_put:host escapedAt:Host for:"setPercentEncodedHost:"]; }
- (void)setEncodedHost:(NSString *)host { [self tq_put:host escapedAt:Host for:"setEncodedHost:"]; }

/* An escaped slash is not one between folders, so it stays escaped. */
- (NSString *)path {
    NSString *path = _tq_parts[Path];
    if (![path rangeOfString:@"%2F" options:NSCaseInsensitiveSearch].length)
        return plain_text(path);
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *part in [[path stringByReplacingOccurrencesOfString:@"%2f" withString:@"%2F"] componentsSeparatedByString:@"%2F"])
        [parts addObject:plain_text(part)];
    return [parts componentsJoinedByString:@"%2F"];
}
- (void)setPath:(NSString *)path { [self tq_put:path ? escape(path, allowed[Path]) : @"" at:Path]; }
- (NSString *)percentEncodedPath { return _tq_parts[Path]; }
- (void)setPercentEncodedPath:(NSString *)path { [self tq_put:path ? path : @"" escapedAt:Path for:"setPercentEncodedPath:"]; }

- (NSArray *)tq_items:(BOOL)escapes {
    NSString *query = _tq_parts[Query];
    if (!query)
        return nil;
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *piece in [query length] ? [query componentsSeparatedByString:@"&"] : @[]) {
        NSUInteger equals = [piece rangeOfString:@"="].location;
        NSString *name = equals == NSNotFound ? piece : [piece substringToIndex:equals];
        NSString *value = equals == NSNotFound ? nil : [piece substringFromIndex:equals + 1];
        [items addObject:[NSURLQueryItem queryItemWithName:escapes ? name : plain_text(name) value:escapes ? value : plain_text(value)]];
    }
    return items;
}
- (NSArray *)queryItems { return [self tq_items:NO]; }
- (NSArray *)percentEncodedQueryItems { return [self tq_items:YES]; }
- (void)tq_setItems:(NSArray *)items escaped:(BOOL)are {
    NSMutableArray *pieces = [NSMutableArray array];
    for (NSURLQueryItem *item in items) {
        NSString *name = [item name], *value = [item value];
        if (are && (!is_escaped(name, item_allowed) || (value && !is_escaped(value, "-._~!$'()*+,;:@/?="))))
            TqRaise(TqInvalidArgument, "-[%s setPercentEncodedQueryItems:]: a character has to be escaped", class_getName([self class]));
        name = are ? name : escape(name, item_allowed);
        value = are ? value : escape(value, item_allowed);
        [pieces addObject:value ? [NSString stringWithFormat:@"%@=%@", name, value] : name];
    }
    [self tq_put:items ? [pieces componentsJoinedByString:@"&"] : nil at:Query];
}
- (void)setQueryItems:(NSArray *)items { [self tq_setItems:items escaped:NO]; }
- (void)setPercentEncodedQueryItems:(NSArray *)items { [self tq_setItems:items escaped:YES]; }

@end
