/* SPDX-License-Identifier: BSD-2-Clause */
/* Responses, the names of files made from them, and the errors of loading. */
#include <stdlib.h>
#include <string.h>

#include "TqLoading.h"
#include "TqRuntime.h"

/* ---- Types. The first extension is the one that a file gets. */

static const struct {
    const char *type, *extensions;
} types[] = {
    {"text/html", "html htm"}, {"text/plain", "txt text log"}, {"text/css", "css"}, {"text/csv", "csv"}, {"text/xml", "xml"},
    {"text/javascript", "js mjs"}, {"text/markdown", "md markdown"}, {"text/calendar", "ics"}, {"text/rtf", "rtf"},
    {"application/json", "json"}, {"application/xml", "xml"}, {"application/pdf", "pdf"}, {"application/zip", "zip"},
    {"application/gzip", "gz tgz"}, {"application/x-gzip", "gz tgz"}, {"application/x-tar", "tar"}, {"application/x-bzip2", "bz2"},
    {"application/x-7z-compressed", "7z"}, {"application/x-xz", "xz"}, {"application/rtf", "rtf"}, {"application/wasm", "wasm"},
    {"application/javascript", "js mjs"}, {"application/x-javascript", "js mjs"}, {"application/xhtml+xml", "xhtml xht"},
    {"application/rss+xml", "rss"}, {"application/postscript", "ps eps ai"}, {"application/msword", "doc"},
    {"application/epub+zip", "epub"}, {"application/x-sh", "sh"}, {"application/x-apple-diskimage", "dmg"},
    {"application/vnd.ms-excel", "xls"}, {"application/vnd.ms-powerpoint", "ppt"},
    {"application/vnd.openxmlformats-officedocument.wordprocessingml.document", "docx"},
    {"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "xlsx"},
    {"application/vnd.openxmlformats-officedocument.presentationml.presentation", "pptx"},
    {"image/png", "png"}, {"image/jpeg", "jpeg jpg jpe"}, {"image/gif", "gif"}, {"image/tiff", "tiff tif"}, {"image/bmp", "bmp"},
    {"image/webp", "webp"}, {"image/svg+xml", "svg svgz"}, {"image/heic", "heic"}, {"image/avif", "avif"}, {"image/x-icon", "ico"},
    {"audio/mpeg", "mp3 mpga"}, {"audio/mp4", "m4a"}, {"audio/aac", "aac"}, {"audio/wav", "wav"}, {"audio/x-wav", "wav"},
    {"audio/ogg", "ogg oga"}, {"audio/flac", "flac"}, {"audio/aiff", "aiff aif"}, {"audio/midi", "midi mid"}, {"video/mp4", "mp4 m4v"},
    {"video/mpeg", "mpeg mpg"}, {"video/quicktime", "mov qt"}, {"video/webm", "webm"}, {"video/x-msvideo", "avi"}, {"video/ogg", "ogv"},
    {"font/ttf", "ttf"}, {"font/otf", "otf"}, {"font/woff", "woff"}, {"font/woff2", "woff2"}};
enum { TypeCount = sizeof types / sizeof *types };

static bool has_extension(const char *extensions, const char *extension) {
    size_t length = strlen(extension);
    for (const char *at = extensions; length && at; at = strchr(at, ' ') ? strchr(at, ' ') + 1 : NULL)
        if (!strncasecmp(at, extension, length) && (at[length] == ' ' || !at[length]))
            return true;
    return false;
}
NSString *TqTypeOfExtension(NSString *extension) {
    const char *text = [extension UTF8String];
    for (int i = 0; text && i < TypeCount; i++)
        if (has_extension(types[i].extensions, text))
            return [NSString stringWithUTF8String:types[i].type];
    return nil;
}
/* The name with an extension that the type has. */
static NSString *with_extension(NSString *name, NSString *type) {
    const char *text = [type UTF8String], *extension = [[name pathExtension] UTF8String];
    const char *first = NULL;
    for (int i = 0; text && i < TypeCount; i++)
        if (!strcmp(types[i].type, text)) {
            if (extension && has_extension(types[i].extensions, extension))
                return name;
            first = types[i].extensions;
            break;
        }
    return first ? [NSString stringWithFormat:@"%@.%.*s", name, (int)strcspn(first, " "), first] : name;
}

static NSString *unquoted(NSString *text) {
    if ([text length] < 2 || ![text hasPrefix:@"\""] || ![text hasSuffix:@"\""])
        return text;
    text = [text substringWithRange:NSMakeRange(1, [text length] - 2)];
    return [text rangeOfString:@"\\"].length ? [text stringByReplacingOccurrencesOfString:@"\\" withString:@""] : text;
}

@implementation NSURLResponse

- (instancetype)init { return [self initWithURL:nil MIMEType:nil expectedContentLength:0 textEncodingName:nil]; }
- (instancetype)initWithURL:(NSURL *)URL MIMEType:(NSString *)type expectedContentLength:(NSInteger)length textEncodingName:(NSString *)name {
    if ((self = [super init])) {
        _tq_url = [URL copy];
        _tq_type = type ? [type copy] : [@"application/octet-stream" retain];
        _tq_length = length;
        _tq_encoding = [name copy];
    }
    return self;
}
- (void)dealloc {
    [_tq_url release];
    [_tq_type release];
    [_tq_encoding release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (NSURL *)URL { return _tq_url; }
- (NSString *)MIMEType { return _tq_type; }
- (long long)expectedContentLength { return _tq_length; }
- (NSString *)textEncodingName { return _tq_encoding; }
- (BOOL)tq_typed { return [_tq_type length] && ![_tq_type isEqualToString:@"application/octet-stream"]; }
- (NSString *)suggestedFilename {
    NSString *name = [[_tq_url path] lastPathComponent];
    if (![name length] || [name isEqualToString:@"/"])
        name = [self tq_typed] ? [_tq_url host] : nil;
    if (![name length] || (![self tq_typed] && ![[name pathExtension] length]))
        return @"Unknown";
    return with_extension(name, _tq_type);
}
- (NSString *)description {
    return [NSString stringWithFormat:@"<%s: %p> { URL: %@ }", class_getName([self class]), self, _tq_url];
}

@end

@implementation NSHTTPURLResponse

- (instancetype)initWithURL:(NSURL *)url statusCode:(NSInteger)statusCode HTTPVersion:(NSString *)version headerFields:(NSDictionary *)fields {
    NSMutableDictionary *mine = [NSMutableDictionary dictionary];
    for (NSString *key in fields) {
        NSString *before = TqFieldKey(mine, key);
        if (before)
            [mine removeObjectForKey:before];
        [mine setObject:[fields objectForKey:key] forKey:TqFieldName(key)];
    }
    NSString *type = TqField(mine, @"Content-Type"), *length = TqField(mine, @"Content-Length"), *encoding = TqParameter(type, @"charset");
    if ((self = [super initWithURL:url
                              MIMEType:nil
                 expectedContentLength:length ? (NSInteger)[length longLongValue] : -1
                      textEncodingName:[encoding lowercaseString]])) {
        NSRange end = [type rangeOfString:@";"];
        [_tq_type release];
        _tq_type = nil;
        if (type) {
            type = end.length ? [type substringToIndex:end.location] : type;
            _tq_type = [[[type stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] lowercaseString] copy];
        }
        _tq_status = statusCode;
        _tq_fields = [mine copy];
    }
    return self;
}
- (void)dealloc {
    [_tq_fields release];
    [super dealloc];
}
- (NSInteger)statusCode { return _tq_status; }
- (NSDictionary *)allHeaderFields { return _tq_fields; }
- (NSString *)valueForHTTPHeaderField:(NSString *)field { return TqField(_tq_fields, field); }

- (NSString *)suggestedFilename {
    NSString *disposition = TqField(_tq_fields, @"Content-Disposition");
    NSString *name = TqParameter(disposition, @"filename*");
    NSRange mark = [name rangeOfString:@"''"];
    name = mark.length ? [[name substringFromIndex:NSMaxRange(mark)] stringByRemovingPercentEncoding] : nil;
    if (![name length])
        name = unquoted(TqParameter(disposition, @"filename"));
    if ([name length])
        for (; [name hasPrefix:@"."]; name = [name substringFromIndex:1]) {}
    if ([name length])
        return [name stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    return [super suggestedFilename];
}

+ (NSString *)localizedStringForStatusCode:(NSInteger)status {
    static const struct {
        short status;
        const char *text;
    } known[] = {{100, "continue"}, {101, "switching protocols"}, {200, "ok"}, {201, "created"}, {202, "accepted"},
                 {203, "non-authoritative information"}, {204, "no content"}, {205, "reset content"}, {206, "partial content"},
                 {300, "multiple choices"}, {301, "moved permanently"}, {302, "found"}, {303, "see other"}, {304, "not modified"},
                 {305, "use proxy"}, {307, "temporary redirect"}, {308, "permanent redirect"}, {400, "bad request"}, {401, "unauthorized"},
                 {402, "payment required"}, {403, "forbidden"}, {404, "not found"}, {405, "method not allowed"}, {406, "not acceptable"},
                 {407, "proxy authentication required"}, {408, "request timeout"}, {409, "conflict"}, {410, "gone"}, {411, "length required"},
                 {412, "precondition failed"}, {413, "content too large"}, {414, "URI too long"}, {415, "unsupported media type"},
                 {416, "range not satisfiable"}, {417, "expectation failed"}, {421, "misdirected request"}, {422, "unprocessable content"},
                 {426, "upgrade required"}, {429, "too many requests"}, {500, "internal server error"}, {501, "not implemented"},
                 {502, "bad gateway"}, {503, "service unavailable"}, {504, "gateway timeout"}, {505, "HTTP version not supported"}};
    for (size_t i = 0; i < sizeof known / sizeof *known; i++)
        if (known[i].status == status)
            return [NSString stringWithUTF8String:known[i].text];
    return status >= 100 && status < 200   ? @"informational"
           : status >= 200 && status < 300 ? @"success"
           : status >= 300 && status < 400 ? @"redirected"
           : status >= 400 && status < 500 ? @"client error"
                                           : @"server error";
}

@end

/* ---- Errors */

NSString *const NSURLErrorDomain = @"NSURLErrorDomain";
NSString *const NSURLErrorFailingURLErrorKey = @"NSErrorFailingURLKey";
NSString *const NSURLErrorFailingURLStringErrorKey = @"NSErrorFailingURLStringKey";
NSString *const NSErrorFailingURLStringKey = @"NSErrorFailingURLStringKey";
NSString *const NSURLErrorFailingURLPeerTrustErrorKey = @"NSURLErrorFailingURLPeerTrustErrorKey";
NSString *const NSURLErrorBackgroundTaskCancelledReasonKey = @"NSURLErrorBackgroundTaskCancelledReasonKey";
NSString *const NSURLErrorNetworkUnavailableReasonKey = @"NSURLErrorNetworkUnavailableReasonKey";

NSError *TqLoadError(NSInteger code, NSURL *url, NSDictionary *more) {
    static const struct {
        NSInteger code;
        const char *text;
    } known[] = {{NSURLErrorUnknown, "The request failed."}, {NSURLErrorCancelled, "The request was cancelled."},
                 {NSURLErrorBadURL, "The URL is malformed."}, {NSURLErrorTimedOut, "The server did not answer in time."},
                 {NSURLErrorUnsupportedURL, "Nothing here loads URLs of this kind."}, {NSURLErrorCannotFindHost, "No server has this name."},
                 {NSURLErrorCannotConnectToHost, "The server cannot be reached."}, {NSURLErrorNetworkConnectionLost, "The connection to the server ended early."},
                 {NSURLErrorHTTPTooManyRedirects, "The server redirects too many times."},
                 {NSURLErrorResourceUnavailable, "The answer is not in the cache."}, {NSURLErrorNotConnectedToInternet, "There is no way to the network."},
                 {NSURLErrorBadServerResponse, "The server's answer makes no sense."}, {NSURLErrorUserCancelledAuthentication, "The server wants a name and a password."},
                 {NSURLErrorCannotDecodeContentData, "The answer is damaged."}, {NSURLErrorRequestBodyStreamExhausted, "The request has to be sent again, and its body was read already."},
                 {NSURLErrorFileDoesNotExist, "There is no such file."}, {NSURLErrorFileIsDirectory, "This is a folder."},
                 {NSURLErrorNoPermissionsToReadFile, "The file may not be read."}, {NSURLErrorDataLengthExceedsMaximum, "The request has a body that it cannot have."},
                 {NSURLErrorSecureConnectionFailed, "No secure connection could be made."},
                 {NSURLErrorServerCertificateHasBadDate, "The server's certificate has expired."},
                 {NSURLErrorServerCertificateUntrusted, "The server's certificate is not trusted, so the server may be another one."},
                 {NSURLErrorServerCertificateNotYetValid, "The server's certificate is not valid yet."},
                 {NSURLErrorCannotCreateFile, "The file for the download cannot be made."}, {NSURLErrorCannotWriteToFile, "The download cannot be written."}};
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary:more ? more : @{}];
    for (size_t i = 0; i < sizeof known / sizeof *known; i++)
        if (known[i].code == code)
            [info setObject:[NSString stringWithUTF8String:known[i].text] forKey:NSLocalizedDescriptionKey];
    if (url) {
        [info setObject:url forKey:NSURLErrorFailingURLErrorKey];
        [info setObject:[url absoluteString] forKey:NSURLErrorFailingURLStringErrorKey];
    }
    if (code != NSURLErrorCancelled && code != NSURLErrorBadServerResponse)
        [info setObject:[NSError errorWithDomain:@"kCFErrorDomainCFNetwork" code:code userInfo:nil] forKey:NSUnderlyingErrorKey];
    return [NSError errorWithDomain:NSURLErrorDomain code:code userInfo:info];
}
