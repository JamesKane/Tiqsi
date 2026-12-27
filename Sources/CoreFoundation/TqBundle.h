/* SPDX-License-Identifier: BSD-2-Clause */
/* What CFBundle and NSBundle share (docs/lld/bundles.md). */
#ifndef TQ_BUNDLE_H
#define TQ_BUNDLE_H

#include <CoreFoundation/CFBundle.h>
#include <limits.h>

#include "TqInternal.h"

/* ---- Languages (TqLanguages.c). The caller releases each list. */

/* Those that exist, in the order in which they serve. assumed is one to take before English, or NULL. */
TQ_SHARED CFArrayRef TqLanguagesMatch(CFArrayRef existing, CFArrayRef preferred, CFStringRef assumed);
/* What the person prefers. Never empty. */
TQ_SHARED CFArrayRef TqLanguagesCopyPreferred(void);

/* ---- Images: files of code (TqImages.c) */

bool TqImageIsLoaded(const char *path);
/* The real path of the image that holds the address. */
bool TqImageOf(const void *address, char path[PATH_MAX]);
/* The architectures of a file as Mach-O numbers them. The count, or -1 if it is no file of code. */
int TqImageArchitectures(const char *path, int32_t list[], int room);
int32_t TqOwnArchitecture(void);
void TqImagesEach(void (*visit)(const char *path, void *context), void *context);

/* ---- The record */

#ifdef __OBJC__
@class NSArray, NSBundle, NSDictionary, NSError, NSString, NSURL;

typedef enum { TqLayoutNew, TqLayoutOld, TqLayoutFlat } TqLayout;
typedef enum { TqObjectCF, TqObjectNS } TqBundleObject;

typedef struct TqBundle TqBundle;

/* Of a folder, or NULL. The caller has a share of it, which it gives to an object or gives back. */
TQ_SHARED TqBundle *TqBundleOpen(NSString *path);
TQ_SHARED TqBundle *TqBundleOpenMain(void);
TQ_SHARED TqBundle *TqBundleOpenForClass(Class class);
TQ_SHARED TqBundle *TqBundleOpenNamed(NSString *identifier);
/* Lists of NSValue with a pointer, one share each. */
TQ_SHARED NSArray *TqBundlesOpenAll(bool frameworks);
TQ_SHARED void TqBundleClose(TqBundle *bundle);
/* The object of that kind if there is one, or else fresh. The caller releases the result. The share goes to it. */
TQ_SHARED id TqBundleClaim(TqBundle *bundle, TqBundleObject kind, id fresh);

/* What follows is autoreleased. */
TQ_SHARED NSString *TqBundlePath(TqBundle *bundle);
TQ_SHARED NSURL *TqBundleURL(TqBundle *bundle);
typedef enum { TqSupport, TqResources, TqExecutables, TqFrameworks, TqSharedFrameworks, TqSharedSupport, TqPlugIns } TqPlace;
TQ_SHARED NSURL *TqBundlePlace(TqBundle *bundle, TqPlace place);
TQ_SHARED NSString *TqBundleReceipt(TqBundle *bundle);
TQ_SHARED NSString *TqBundleExecutable(TqBundle *bundle);
TQ_SHARED NSString *TqBundleAuxiliary(TqBundle *bundle, NSString *name);
TQ_SHARED NSDictionary *TqBundleInfo(TqBundle *bundle);
TQ_SHARED NSDictionary *TqBundleLocalInfo(TqBundle *bundle);
TQ_SHARED NSArray *TqBundleLocalizations(TqBundle *bundle);
TQ_SHARED NSArray *TqBundleLanguages(TqBundle *bundle);
TQ_SHARED uint32_t TqVersionNumber(NSString *version);

/* language is nil for the bundle's own; first is for one path alone. */
TQ_SHARED NSArray *TqBundleFind(TqBundle *bundle, NSString *name, NSString *extension, NSString *folder, NSString *language, bool first);
TQ_SHARED NSString *TqBundleString(TqBundle *bundle, NSString *key, NSString *value, NSString *table);

TQ_SHARED bool TqBundleIsLoaded(TqBundle *bundle);
TQ_SHARED bool TqBundleCheck(TqBundle *bundle, NSError **error);
TQ_SHARED bool TqBundleLoad(TqBundle *bundle, NSError **error);
TQ_SHARED void TqBundleUnload(TqBundle *bundle);
TQ_SHARED void *TqBundleSymbol(TqBundle *bundle, NSString *name);
/* The names of the classes that its image defines, in the order of the image. */
TQ_SHARED NSArray *TqBundleClasses(TqBundle *bundle);
/* The notice of a load is NSBundle's: this is called with the record. */
TQ_SHARED extern void (*TqBundleDidLoad)(TqBundle *bundle);
#endif

#endif
