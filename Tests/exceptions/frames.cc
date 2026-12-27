// SPDX-License-Identifier: BSD-2-Clause
#include "frames.h"

#include <stdexcept>

int destroyed;

namespace {
struct Guard {
    ~Guard() { destroyed++; }
};
}

void through_cpp(void (*function)(void)) {
    Guard guard;
    function();
}

void rethrown_by_cpp(void (*function)(void)) {
    try {
        function();
    } catch (...) {
        throw;
    }
}

int caught_by_cpp(void (*function)(void)) {
    try {
        function();
    } catch (const std::exception &) {
        return 1;
    } catch (...) {
        return 2;
    }
    return 0;
}

void throw_cpp(void) {
    throw std::runtime_error("of C++");
}
