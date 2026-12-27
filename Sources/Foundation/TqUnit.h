/* SPDX-License-Identifier: BSD-2-Clause */
/* A row of the table of units (docs/lld/formatters.md §7). */
#ifndef TQ_UNIT_H
#define TQ_UNIT_H

#import <Foundation/NSUnit.h>

enum { TqNoSpecifier = -1 };
typedef struct {
    const char *kind, *selector, *symbol;
    double factor, constant;
    int specifier;
    const char *name; /* CLDR's, or "" */
} TqUnitRow;

/* NULL if it is a unit that a program has made. */
const TqUnitRow *TqRowOfUnit(NSUnit *unit);
/* By the selector, such as kilometers. */
NSDimension *TqUnitNamed(Class class, const char *selector);

#endif
