/* SPDX-License-Identifier: BSD-2-Clause */
/* The interface by which a kit defines CoreFoundation types (docs/lld/kit-interface.md). */
#ifndef KIT_TIQSIKIT_H
#define KIT_TIQSIKIT_H

#include <CoreFoundation/CFArray.h>
#include <CoreFoundation/CFBase.h>

/* A kit's structure begins with this, and the kit does not touch it. */
typedef struct {
    void *isa;
    uint64_t info;
} TqKitObject;

/* Fields are added at the end only. */
typedef struct {
    uint32_t size;        /* sizeof(TqKitType) */
    uint32_t flags;       /* 0 */
    const char *name;     /* "CGImage" */
    size_t instance_size; /* the kit's whole structure, TqKitObject included */
    void (*finalize)(void *object);                      /* or NULL */
    Boolean (*equal)(const void *a, const void *b);      /* NULL: only itself */
    CFHashCode (*hash)(const void *object);              /* NULL: from its address */
    CFStringRef (*copy_description)(const void *object); /* NULL: the name and address */
    const char *face;     /* the name of the Objective-C class that the type is bridged to, or NULL */
} TqKitType;

/* The new type, or 0 with a message on standard error. The strings stay the kit's. */
CF_EXPORT CFTypeID TqKitRegister(const TqKitType *type);

/* Zeroed memory of the kit's structure and extra bytes after it, with a count of one. */
CF_EXPORT void *TqKitCreate(CFAllocatorRef allocator, CFTypeID type, size_t extra);

/* Of what -[NSURLProtectionSpace serverTrust] gives (docs/lld/url-session.md §5): the certificates that the server showed, its own
   first, each a CFData in DER, and the name by which it was called. NULL for another object. */
CF_EXPORT CFArrayRef TqServerTrustCopyCertificates(CFTypeRef trust);
CF_EXPORT CFStringRef TqServerTrustCopyHost(CFTypeRef trust);

#endif
