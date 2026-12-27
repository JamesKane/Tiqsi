/* SPDX-License-Identifier: BSD-2-Clause */
/* What the readers and writers of property lists share (docs/lld/property-lists.md). */
#ifndef TQ_PROPERTY_LIST_H
#define TQ_PROPERTY_LIST_H

#include <CoreFoundation/CFPropertyList.h>

#include "TqInternal.h"

enum { TqDeepest = 512 };

typedef struct {
    const uint8_t *bytes, *at, *end;
    CFOptionFlags options;
    int depth;
    char failure[160]; /* empty while there is none */
} TqListReader;

/* The first failure is kept. It returns nil. */
void *TqListFail(TqListReader *reader, const char *format, ...) __attribute__((format(printf, 2, 3)));

/* Each returns an object that the caller releases, or nil and a failure. */
id TqListReadBinary(TqListReader *reader);
id TqListReadXML(TqListReader *reader);
id TqListReadOld(TqListReader *reader);
TQ_SHARED id TqListRead(NSData *data, CFOptionFlags options, CFPropertyListFormat *format, CFErrorRef *error);

/* Leaves and containers, mutable if the options ask. A container is given what it holds. */
id TqListString(const TqListReader *reader, const void *bytes, CFIndex length, CFStringEncoding encoding);
id TqListData(const TqListReader *reader, const void *bytes, CFIndex length);
id TqListDate(double seconds);
id TqListArray(const TqListReader *reader, NSArray *made);
id TqListDictionary(const TqListReader *reader, NSDictionary *made);

/* A reference of a keyed archive. */
TQ_SHARED id TqArchiveReferenceMake(uint32_t value);
TQ_SHARED bool TqArchiveReferenceIs(id object, uint32_t *value);

/* By the numbers of the characters. */
NSInteger TqListKeyOrder(id a, id b, void *context);
TQ_SHARED NSData *TqListWriteBinary(id list);
NSData *TqListWriteXML(id list);
/* nil, or why the list cannot be written. */
NSString *TqListReason(id list, bool to_text);

/* Seconds since 2001 of a date of the Gregorian calendar, and back. */
TQ_SHARED double TqSecondsOf(int64_t year, int month, int day, int hour, int minute, double second);
TQ_SHARED void TqDateOf(double seconds, int64_t *year, int *month, int *day, int *hour, int *minute, int *second);

#endif
