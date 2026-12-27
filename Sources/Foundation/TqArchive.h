/* SPDX-License-Identifier: BSD-2-Clause */
/* What the classes that are archived share with the coders (docs/lld/keyed-archives.md). */
#ifndef TQ_ARCHIVE_H
#define TQ_ARCHIVE_H

#import <Foundation/Foundation.h>
#include <stdbool.h>

#include "TqInternal.h"

@interface NSCoder (Tq)
/* Under the key an array of references, or key.0 and so on for a coder that is not ours. */
- (void)tq_encodeObjects:(NSArray *)objects forKey:(NSString *)key;
/* nil if a part is missing or could not be read. */
- (NSArray *)tq_decodeObjectsForKey:(NSString *)key;
/* The next object without a key, of one of the classes. */
- (id)tq_decodeNextOfClasses:(NSSet *)classes;
/* A text that stands under the key itself, or as the bytes NS.bytes for a coder that is not ours. */
- (void)tq_encodeText:(NSString *)text forKey:(NSString *)key;
- (NSString *)tq_decodeTextForKey:(NSString *)key;
@end

@interface NSObject (TqArchive)
/* The class and those above it, for an object whose name in archives is not that of a class of ours. */
- (NSArray *)tq_archivedNames;
@end
@interface NSCountedSet (Tq)
- (void)tq_addObject:(id)object times:(NSUInteger)times;
@end
/* The parts of a request or a response, in their order: under a key of their own for a secure archiver, and without one for the others. */
void TqPutPart(NSCoder *coder, int place, id value);
id TqTakePart(NSCoder *coder, int place);
/* The class of ours that reads what has such a name, or Nil. */
Class TqClassOfArchivedName(NSString *name);

/* Raises if the coder has no keys. */
void TqNeedKeys(NSCoder *coder, id object);
/* Of this class, or nil; then the coder has an error if there was something else. */
id TqDecode(NSCoder *coder, Class class, NSString *key);
/* One of the classes, whatever the object that is read may hold. */
id TqDecodeAny(NSCoder *coder, NSArray *classes, NSString *key);
/* Without a coder's own words: error 4864. It returns nil. */
id TqDamaged(NSCoder *coder, NSString *text);

/* Numbers of seven bits a byte. */
void TqAppendPacked(NSMutableData *data, uint64_t value);
bool TqReadPacked(const uint8_t *bytes, NSUInteger length, NSUInteger *at, uint64_t *value);

#endif
