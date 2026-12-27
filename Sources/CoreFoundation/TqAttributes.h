/* SPDX-License-Identifier: BSD-2-Clause */
/* Extended attributes of files: a part of the seam between systems (docs/requirements/binary-interface.md §8).
   A link is not followed. An error is -1 and errno. */
#include "TqInternal.h"

#include <sys/types.h>

/* The length of the value, which is written if there is room. */
TQ_SHARED ssize_t TqAttributeGet(const char *path, const char *name, void *value, size_t size);
TQ_SHARED int TqAttributeSet(const char *path, const char *name, const void *value, size_t size);
TQ_SHARED int TqAttributeRemove(const char *path, const char *name);
/* Their names, each with a zero after it, from malloc. */
TQ_SHARED char *TqAttributeNames(const char *path, size_t *size);
