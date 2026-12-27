// SPDX-License-Identifier: BSD-2-Clause
#import <Foundation/Foundation.h>

#include "frames.h"

void *caught_by_type(void (*function)(void)) {
    try {
        function();
    } catch (NSException *exception) {
        return exception;
    }
    return nullptr;
}
