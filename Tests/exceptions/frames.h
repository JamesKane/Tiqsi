/* SPDX-License-Identifier: BSD-2-Clause */
/* Functions in C, C++ and Objective-C++ that an exception passes. */
#ifndef FRAMES_H
#define FRAMES_H

#ifdef __cplusplus
extern "C" {
#endif

extern int cleaned, destroyed;

void through_c(void (*function)(void));
void through_cpp(void (*function)(void));
void rethrown_by_cpp(void (*function)(void));
/* 0 if nothing was thrown, 1 for a std::exception, 2 for anything else. */
int caught_by_cpp(void (*function)(void));
void throw_cpp(void);
/* The NSException that was thrown, or a null pointer. */
void *caught_by_type(void (*function)(void));

#ifdef __cplusplus
}
#endif

#endif
