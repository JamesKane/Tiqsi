/* SPDX-License-Identifier: BSD-2-Clause */
/* Names and addresses of hosts, from the system's resolver. */
#import <Foundation/Foundation.h>

#include <ifaddrs.h>
#include <net/if.h>
#include <netdb.h>
#include <netinet/in.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#include "TqInternal.h"
#include "TqRuntime.h"

enum { ByName, ByAddress, Current };

static void add(NSMutableArray *list, const char *text) {
    NSString *string = text && *text ? [NSString stringWithUTF8String:text] : nil;
    if (string && ![list containsObject:string])
        [list addObject:string];
}
static socklen_t length_of(const struct sockaddr *address) {
    return address->sa_family == AF_INET ? sizeof(struct sockaddr_in) : address->sa_family == AF_INET6 ? sizeof(struct sockaddr_in6) : 0;
}
static void add_address(NSMutableArray *list, const struct sockaddr *address) {
    char text[NI_MAXHOST];
    if (address && length_of(address) && !getnameinfo(address, length_of(address), text, sizeof text, NULL, 0, NI_NUMERICHOST))
        add(list, text);
}
static struct addrinfo *look_up(const char *name, int flags) {
    struct addrinfo hints = {.ai_flags = flags, .ai_socktype = SOCK_STREAM}, *found = NULL;
    return getaddrinfo(name, NULL, &hints, &found) ? NULL : found;
}

@implementation NSHost

- (instancetype)tq_initWith:(NSString *)asked kind:(int)kind {
    if ((self = [super init]))
        _tq_asked = [asked copy], _tq_kind = kind;
    return self;
}
+ (instancetype)currentHost {
    char name[256] = "";
    gethostname(name, sizeof name - 1);
    return [[[self alloc] tq_initWith:[NSString stringWithUTF8String:name] kind:Current] autorelease];
}
+ (instancetype)hostWithName:(NSString *)name { return [[[self alloc] tq_initWith:name kind:ByName] autorelease]; }
+ (instancetype)hostWithAddress:(NSString *)address { return [[[self alloc] tq_initWith:address kind:ByAddress] autorelease]; }
- (void)dealloc {
    [_tq_asked release];
    [_tq_names release];
    [_tq_addresses release];
    [super dealloc];
}

/* The one that is asked for: the name of an address may take the network seconds. */
- (NSArray *)tq_find:(NSArray **)kept names:(bool)names {
    @synchronized(self) {
        if (*kept)
            return *kept;
        NSMutableArray *list = [NSMutableArray array];
        const char *asked = [_tq_asked UTF8String];
        if (asked && names && _tq_kind != ByAddress) {
            add(list, asked);
            if (_tq_kind == Current)
                add(list, "localhost");
        } else if (asked && _tq_kind == Current) { /* what its interfaces have, those of the network first */
            struct ifaddrs *all = NULL;
            getifaddrs(&all);
            for (int loop = 0; loop < 2; loop++)
                for (struct ifaddrs *each = all; each; each = each->ifa_next)
                    if (each->ifa_flags & IFF_UP && !(each->ifa_flags & IFF_LOOPBACK) == !loop)
                        add_address(list, each->ifa_addr);
            if (all)
                freeifaddrs(all);
        } else if (asked) {
            struct addrinfo *found = look_up(asked, _tq_kind == ByAddress ? AI_NUMERICHOST : 0);
            char name[NI_MAXHOST];
            for (struct addrinfo *each = found; each; each = each->ai_next)
                if (!names)
                    add_address(list, each->ai_addr);
                else if (!getnameinfo(each->ai_addr, each->ai_addrlen, name, sizeof name, NULL, 0, NI_NAMEREQD))
                    add(list, name);
            if (found)
                freeaddrinfo(found);
        }
        return *kept = [list copy];
    }
}
- (NSArray *)names { return [self tq_find:&_tq_names names:true]; }
- (NSArray *)addresses { return [self tq_find:&_tq_addresses names:false]; }
- (NSString *)name { return [[self names] firstObject]; }
- (NSString *)address { return [[self addresses] firstObject]; }
- (NSString *)localizedName {
    if (_tq_kind != Current)
        return nil;
    NSRange dot = [_tq_asked rangeOfString:@"."];
    return dot.length && dot.location ? [_tq_asked substringToIndex:dot.location] : _tq_asked;
}

- (BOOL)isEqualToHost:(NSHost *)other { return self == other || [[self addresses] firstObjectCommonWithArray:[other addresses]] != nil; }
- (BOOL)isEqual:(id)other { return [other isKindOfClass:[NSHost class]] && [self isEqualToHost:other]; }
- (NSUInteger)hash { return 1; } /* equal ones may have only one address of many in common */
- (NSString *)description { return [NSString stringWithFormat:@"<%s %p> %@ (%@ %@)", class_getName([self class]), (void *)self, [self name], [self names], [self addresses]]; }

@end
