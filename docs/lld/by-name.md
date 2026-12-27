<!-- SPDX-License-Identifier: BSD-2-Clause -->

# What exists by name

Status: built

The classes, functions and constants that programs import and that are not built ([libraries §8](../designs/libraries.md),
[surface §5](../requirements/surface.md)). The loader refuses a program over one missing name, so each must exist before any program starts.

## 1. The table

`tools/by-name/table.tsv` holds one line for each class, method, function, constant and value. `tools/by-name/make` writes `Sources/Foundation/TqByName.m` and
`Sources/CoreFoundation/TqByNameCF.m` from it. The files are in the repository, and `tools/dev test` fails if the table would write others.

| Line | Fields |
|---|---|
| `class` | Library, name with its superclass, nothing |
| `method` | Class, the declaration as in Objective-C, the answer |
| `function` | Library, the declaration as in C, the answer |
| `constant` | Library, name, text |
| `value` | Library, the declaration of a number, the number |

An answer is an expression (`nil`, `NO`, `@[]`), or `missing`, or `missing` and an expression. The parameters are called `a`, `b`, `c` and so on. What an
expression may call is in `Sources/CoreFoundation/TqByName.h`.

## 2. The answers

1. **Where Apple's class answers for a service that is absent, that is the answer.** A metadata query starts, finishes and has found nothing;
   there is no notification center for a program without a bundle; a file is coordinated with nobody, so it is given to the block at once.
2. **`missing`:** the call writes one line to the standard error, once for each method in a process, and returns 0. The line is
   `Tiqsi: -[NSTask launch] is not built`. A parameter of the type `NSError **` gets the error of rule 3, and an initializer releases its object.
3. A method that takes a completion handler calls it with an error of `NSCocoaErrorDomain`, 3328 (the feature is not supported), later on a global queue: a program that waits for it goes on.
4. **The Darwin and the distributed notification centers are centers of this process alone.** They deliver what this process posts, and the first use says so.

A selector that is not in the table is unknown to the class, and raises as any does. That names itself.

## 3. Which methods

Those of `selectors.tsv` that the class declares. `init` is `NSObject`'s, so an object of the class exists. **A class whose superclass is by name too inherits its answers.** A program's subclass works as far as it overrides.

## 4. Headers

None declares what is by name. A program that is built from source must not compile against what does not work, so the header comes with the class.

## 5. Constants

Their texts are the oracle's, since programs compare them and write them to files. A test in `Tests/names` looks each one up with `dlsym` and
compares; it does the same for the classes and their superclasses.

`kCFCoreFoundationVersionNumber` and `NSFoundationVersionNumber` are 3423, which programs built with the last SDK of macOS 15 name in their load commands.

## 6. Leaving the table

A milestone that builds a class deletes its lines. `claims.tsv` has the state `by-name` for every symbol that the table makes, and `built` or `public` for the
others; `tools/check-exports` compares both. A superclass that no surveyed program imports is in the table too.
