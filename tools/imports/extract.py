#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""Extracts what the surveyed programs import from Foundation, CoreFoundation and the runtime.

    python3 -I extract.py OUT_DIR imports-x86_64.tsv imports-arm64.tsv

The inputs are the tables of the application survey (docs/requirements/surface.md §1): one
line for each library and symbol, one column for each program, `x` an import, `w` a weak
one, `-` none. One table is written for each library, with a line for each symbol:

    symbol  kind  programs-x86_64  programs-arm64  weak-only  names

`kind` is class, metaclass, ehtype, swift or symbol (a function or a constant: an import
list does not say which). Symbols that a program looks up in the flat namespace (library
`?`) are filed by their prefix.
"""
import sys

LIBRARIES = {"Foundation": "foundation", "CoreFoundation": "corefoundation", "libobjc": "objc-runtime"}
FLAT = (("_CF", "CoreFoundation"), ("_kCF", "CoreFoundation"), ("___CF", "CoreFoundation"),
        ("_NS", "Foundation"), ("_objc_", "libobjc"), ("_class_", "libobjc"), ("_sel_", "libobjc"))
KINDS = (("_OBJC_CLASS_$_", "class"), ("_OBJC_METACLASS_$_", "metaclass"), ("_OBJC_EHTYPE_$_", "ehtype"),
         ("_$s", "swift"), ("_$S", "swift"))


def kind(symbol):
    return next((name for prefix, name in KINDS if symbol.startswith(prefix)), "symbol")


def read(path, arch, found):
    with open(path, encoding="utf-8") as file:
        names = file.readline().rstrip("\n").split("\t")[2:]
        for line in file:
            library, symbol, *marks = line.rstrip("\n").split("\t")
            if library == "?":
                library = next((to for prefix, to in FLAT if symbol.startswith(prefix)), None)
            if library not in LIBRARIES:
                continue
            entry = found.setdefault((library, symbol), {"x86_64": set(), "arm64": set(), "strong": False})
            for name, mark in zip(names, marks):
                if mark in "xw":
                    entry[arch].add(name)
                    entry["strong"] |= mark == "x"


def main(out, x86_64, arm64):
    found = {}
    read(x86_64, "x86_64", found)
    read(arm64, "arm64", found)
    for library, stem in LIBRARIES.items():
        rows = sorted((symbol, entry) for (lib, symbol), entry in found.items() if lib == library)
        with open(f"{out}/{stem}.tsv", "w", encoding="utf-8") as file:
            file.write("symbol\tkind\tprograms-x86_64\tprograms-arm64\tweak-only\tnames\n")
            for symbol, entry in rows:
                names = ",".join(sorted(entry["x86_64"] | entry["arm64"]))
                weak = "-" if entry["strong"] else "w"
                file.write(f"{symbol}\t{kind(symbol)}\t{len(entry['x86_64'])}\t{len(entry['arm64'])}\t{weak}\t{names}\n")
        kinds = {}
        for symbol, _ in rows:
            kinds[kind(symbol)] = kinds.get(kind(symbol), 0) + 1
        print(stem, len(rows), kinds, file=sys.stderr)


if __name__ == "__main__":
    main(*sys.argv[1:4])
