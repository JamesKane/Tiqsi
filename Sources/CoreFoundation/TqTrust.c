/* SPDX-License-Identifier: BSD-2-Clause */
/* The certificates that a server showed, as an object that stands for Security's (docs/lld/url-session.md §5). */
#include <Kit/TiqsiKit.h>
#include <pthread.h>

#include "TqInternal.h"

typedef struct {
    TqKitObject base;
    CFStringRef host;
    CFArrayRef certificates;
} Trust;

static CFTypeID type;
static pthread_once_t once = PTHREAD_ONCE_INIT;
static void finalize(void *object) {
    Trust *trust = object;
    if (trust->host)
        CFRelease(trust->host);
    if (trust->certificates)
        CFRelease(trust->certificates);
}
static void set_up(void) {
    static const TqKitType description = {.size = sizeof description, .name = "TqServerTrust", .instance_size = sizeof(Trust), .finalize = finalize};
    type = TqKitRegister(&description);
}

TQ_SHARED CFTypeRef TqServerTrustCreate(CFStringRef host, CFArrayRef certificates) {
    pthread_once(&once, set_up);
    Trust *trust = TqKitCreate(NULL, type, 0);
    trust->host = CFRetain(host);
    trust->certificates = CFArrayCreateCopy(NULL, certificates);
    return trust;
}
static const Trust *checked(CFTypeRef object) {
    pthread_once(&once, set_up);
    return object && CFGetTypeID(object) == type ? object : NULL;
}
CFArrayRef TqServerTrustCopyCertificates(CFTypeRef object) {
    const Trust *trust = checked(object);
    return trust ? CFRetain(trust->certificates) : NULL;
}
CFStringRef TqServerTrustCopyHost(CFTypeRef object) {
    const Trust *trust = checked(object);
    return trust ? CFRetain(trust->host) : NULL;
}
