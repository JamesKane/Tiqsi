/* SPDX-License-Identifier: BSD-2-Clause */
/* The trash: a part of the seam between systems (docs/lld/files.md §5). */
#include <limits.h>

/* Claims a place in the trash for the thing at an absolute path, and says where it is. note is a file that was written beside it, or
   empty: if the thing cannot be moved it is to be removed. 0, or errno. */
int TqTrashClaim(const char *path, char place[PATH_MAX], char note[PATH_MAX]);
