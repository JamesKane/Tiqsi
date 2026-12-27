/* SPDX-License-Identifier: BSD-2-Clause */
#include "../CoreFoundation/TqVersion.h"

extern const char TQ_VERSION_SYMBOL;

/* Ties this library to the CoreFoundation of its own version. */
__attribute__((used)) static const char *const TqVersionNeeded = &TQ_VERSION_SYMBOL;
