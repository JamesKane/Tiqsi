/* SPDX-License-Identifier: BSD-2-Clause */
/* What the files of URL loading know of each other's values (docs/lld/url-session.md). */
#ifndef TQ_LOADING_H
#define TQ_LOADING_H

#import <Foundation/Foundation.h>
#include <stdbool.h>

#include "TqInternal.h"

/* ---- Fields of a head. Their names are compared without case. */

/* As a Mac writes it, if it is one that a Mac rewrites. */
NSString *TqFieldName(NSString *name);
/* The key that the dictionary has for the field, or nil. */
NSString *TqFieldKey(NSDictionary *fields, NSString *name);
static inline NSString *TqField(NSDictionary *fields, NSString *name) {
    NSString *key = TqFieldKey(fields, name);
    return key ? [fields objectForKey:key] : nil;
}
/* The three forms of a date in HTTP. nil if it is none. */
NSDate *TqDateOfHTTP(NSString *text);
/* The value of a parameter, as of charset in a type, without its quotation marks. */
NSString *TqParameter(NSString *field, NSString *name);

NSString *TqTypeOfExtension(NSString *extension);

/* ---- Requests */

@interface NSURLRequest (Tq)
/* What NSURLProtocol keeps by keys. */
- (id)tq_propertyForKey:(NSString *)key;
/* The body, from which a request that is sent again makes a new stream. */
- (NSData *)tq_body;
@end
@interface NSMutableURLRequest (Tq)
- (void)tq_setProperty:(id)value forKey:(NSString *)key;
/* A stream that reads this body, whose length is known. */
- (void)tq_setStreamOfBody:(NSData *)body;
- (void)tq_removeField:(NSString *)name;
@end

/* ---- Certificates that a server showed */

/* The caller releases it. */
TQ_SHARED CFTypeRef TqServerTrustCreate(CFStringRef host, CFArrayRef certificates);

@interface NSURLProtectionSpace (Tq)
- (instancetype)tq_initWithHost:(NSString *)host port:(NSInteger)port trust:(CFTypeRef)trust;
@end
@interface NSURLCredential (Tq)
- (CFTypeRef)tq_trust;
@end

/* ---- Errors */

/* Of NSURLErrorDomain, with an underlying one if the network or the server is the reason. */
NSError *TqLoadError(NSInteger code, NSURL *url, NSDictionary *more);

#endif
