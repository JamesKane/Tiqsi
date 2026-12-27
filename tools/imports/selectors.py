#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""Lists which of Foundation's selectors the surveyed programs name (docs/requirements/surface.md §1).

    python3 -I selectors.py OUT_FILE NAME=PATH...

Each PATH is an application or a folder. Every Mach-O file below it is read as bytes, and nothing of it runs:
the names are those of its __objc_methname sections. A name there is of a method that the program calls or
defines, on a class that the section does not say. So a line means "may need", for each class that declares it.

Which selectors are Foundation's comes from the compiler's reading of the Mac's SDK: names and the classes that
declare them, and nothing else of the headers. The table:

    selector  declared-by  programs-x86_64  programs-arm64  names
"""
import json
import mmap
import os
import struct
import subprocess
import sys

CPUS = {0x01000007: "x86_64", 0x0100000C: "arm64"}
LC_SEGMENT_64 = 0x19


def declared():
    """selector -> the classes and protocols of Foundation that declare it, '+' before a class method's."""
    tree = json.loads(subprocess.run(
        ["/usr/bin/clang", "-x", "objective-c", "-fsyntax-only", "-Xclang", "-ast-dump=json", "-"],
        input=b"#import <Foundation/Foundation.h>\n", stdout=subprocess.PIPE, check=True).stdout)
    found = {}
    for node in tree["inner"]:
        if node["kind"] == "ObjCCategoryDecl":
            owner = node["interface"]["name"]
        elif node["kind"] in ("ObjCInterfaceDecl", "ObjCProtocolDecl"):
            owner = node["name"]
        else:
            continue
        for member in node.get("inner", ()):
            if member["kind"] == "ObjCMethodDecl":
                sign = "" if member.get("instance") else "+"
                found.setdefault(member["name"], set()).add(sign + owner)
    return found


def slices(data):
    """The (offset, cpu) of each 64-bit image in a file."""
    if len(data) < 32:
        return
    magic, = struct.unpack_from(">I", data)
    if magic in (0xCAFEBABE, 0xCAFEBABF):
        count, = struct.unpack_from(">I", data, 4)
        size, form = (20, ">I4xI") if magic == 0xCAFEBABE else (32, ">I4xQ")
        if count > 16 or 8 + count * size > len(data):  # a Java class has the same first bytes
            return
        for i in range(count):
            cpu, offset = struct.unpack_from(form, data, 8 + i * size)
            if cpu in CPUS and offset + 32 <= len(data):
                yield offset, CPUS[cpu]
    elif magic == 0xCFFAEDFE:
        cpu, = struct.unpack_from("<I", data, 4)
        if cpu in CPUS:
            yield 0, CPUS[cpu]


def method_names(data, start):
    if data[start:start + 4] != b"\xcf\xfa\xed\xfe":
        return
    count, size = struct.unpack_from("<II", data, start + 16)
    at, end = start + 32, min(start + 32 + size, len(data))
    for _ in range(count):
        if at + 8 > end:
            return
        command, length = struct.unpack_from("<II", data, at)
        if length < 8 or at + length > end:
            return
        if command == LC_SEGMENT_64 and length >= 72:
            sections, = struct.unpack_from("<I", data, at + 64)
            for i in range(min(sections, (length - 72) // 80)):
                name, _, _, bytes_, offset = struct.unpack_from("<16s16sQQI", data, at + 72 + i * 80)
                if name.rstrip(b"\0") == b"__objc_methname" and start + offset + bytes_ <= len(data):
                    yield from data[start + offset:start + offset + bytes_].split(b"\0")
        at += length


def files(path):
    seen = set()
    for folder, _, names in os.walk(path):
        for name in names:
            file = os.path.join(folder, name)
            status = os.lstat(file)
            if os.path.isfile(file) and not os.path.islink(file) and (status.st_dev, status.st_ino) not in seen:
                seen.add((status.st_dev, status.st_ino))
                yield file


def main(out, *programs):
    ours = declared()
    found, totals = {}, {}
    for program in programs:
        name, path = program.split("=", 1)
        images = 0
        for file in files(path):
            with open(file, "rb") as handle:
                if handle.read(4) not in (b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf", b"\xcf\xfa\xed\xfe"):
                    continue
                with mmap.mmap(handle.fileno(), 0, access=mmap.ACCESS_READ) as data:
                    for offset, isa in slices(data):
                        images += 1
                        for selector in method_names(data, offset):
                            selector = selector.decode("utf-8", "replace")
                            if selector in ours:
                                found.setdefault(selector, {}).setdefault(isa, set()).add(name)
        totals[name] = images, sum(any(name in s for s in e.values()) for e in found.values())
        if not images:
            sys.exit(f"{name}: no Mach-O file below {path}")
    with open(out, "w", encoding="utf-8") as file:
        file.write("selector\tdeclared-by\tprograms-x86_64\tprograms-arm64\tnames\n")
        for selector, by in sorted(found.items()):
            x86, arm = by.get("x86_64", set()), by.get("arm64", set())
            file.write("\t".join([selector, ",".join(sorted(ours[selector])), str(len(x86)), str(len(arm)),
                                  ",".join(sorted(x86 | arm))]) + "\n")
    print(f"{len(ours)} selectors declared, {len(found)} named", file=sys.stderr)
    for name, (images, count) in totals.items():
        print(f"{name}\t{images} images\t{count} selectors", file=sys.stderr)


if __name__ == "__main__":
    main(*sys.argv[1:])
