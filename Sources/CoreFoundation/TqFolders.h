/* SPDX-License-Identifier: BSD-2-Clause */
/* The person and their folders: a part of the seam between systems (docs/requirements/binary-interface.md §8).
   Each answer is a string that the caller releases, or NULL. */
#include "TqInternal.h"

typedef enum { TqUserName, TqUserFullName, TqUserHome } TqUserField;
/* From the system's list of users. With name NULL, of the user of this process. */
TQ_SHARED CFStringRef TqUserCopy(const char *name, TqUserField field);
TQ_SHARED CFStringRef TqHomeFolderCopy(void);
/* It ends with a slash. */
TQ_SHARED CFStringRef TqTemporaryFolderCopy(void);
/* The folders of one kind, NSSearchPathDirectory, in one domain, NSSearchPathDomainMask, in an array that the caller releases. A person's
   begin with a tilde if they are in the home folder. */
TQ_SHARED CFArrayRef TqFoldersCopy(unsigned long kind, unsigned long domain);
/* Where preferences are kept, of the person or of all. */
TQ_SHARED CFStringRef TqPreferencesFolderCopy(bool of_all);
