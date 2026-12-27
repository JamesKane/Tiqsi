#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
#
# Builds the ICU that the macho configuration uses on a Mac (docs/designs/text.md §5), for both instruction sets,
# of the version that FreeBSD and Debian have. tools/dev calls it if the result is missing, and it prints its folder.
# Nothing of it is in the repository.
#
# Settings: TQ_ICU_DIR [~/.cache/tiqsi-ci/icu-VERSION]
set -eu

VERSION=76.1
SHA256=dfacb46bfe4747410472ce3e1144bf28a102feeaa4e3875bac9b4c6cf30f4f3e
DIR=${TQ_ICU_DIR:-$HOME/.cache/tiqsi-ci/icu-$VERSION}

die() { echo "icu-mac: $*" >&2; exit 1; }
if [ -f "$DIR/done" ]; then echo "$DIR"; exit; fi

name=icu4c-$(echo $VERSION | tr . _)-src.tgz
mkdir -p "$DIR"
if [ ! -f "$DIR/$name" ]; then
    curl -fsSL -o "$DIR/$name.part" "https://github.com/unicode-org/icu/releases/download/release-$(echo $VERSION | tr . -)/$name"
    mv "$DIR/$name.part" "$DIR/$name"
fi
got=$(shasum -a 256 "$DIR/$name" | cut -d' ' -f1)
[ "$got" = "$SHA256" ] || die "$DIR/$name has the checksum $got"

for arch in arm64 x86_64; do
    work=$(mktemp -d "${TMPDIR:?}/tiqsi-icu.XXXXXX")
    tar -xzf "$DIR/$name" -C "$work"
    mkdir "$work/build"
    # One prefix for both, since the libraries name each other by it.
    (cd "$work/build" && flags="-arch $arch -mmacosx-version-min=15.0 -O2" &&
        arch -$arch env CFLAGS="$flags" CXXFLAGS="$flags -std=c++17" LDFLAGS="-arch $arch -mmacosx-version-min=15.0" \
            ../icu/source/configure --prefix="$DIR" --enable-rpath --disable-samples --disable-tests --disable-extras \
            --disable-layoutex --disable-icuio >"$DIR/$arch.log" 2>&1 &&
        arch -$arch make -j"$(sysctl -n hw.ncpu)" >>"$DIR/$arch.log" 2>&1 &&
        make install DESTDIR="$work/root" >>"$DIR/$arch.log" 2>&1) || die "see $DIR/$arch.log"
    mkdir -p "$DIR/$arch"
    cp -R "$work/root$DIR/lib" "$work/root$DIR/include" "$DIR/$arch/"
    rm -rf "$work"
done

rm -rf "${DIR:?}/lib" "${DIR:?}/include"
mkdir "$DIR/lib"
cp -R "$DIR/arm64/include" "$DIR/include"
major=${VERSION%%.*}
for library in uc i18n data; do
    lipo -create "$DIR/arm64/lib/libicu$library.$VERSION.dylib" "$DIR/x86_64/lib/libicu$library.$VERSION.dylib" \
        -output "$DIR/lib/libicu$library.$major.dylib"
    ln -s "libicu$library.$major.dylib" "$DIR/lib/libicu$library.dylib"
done
rm -rf "${DIR:?}/arm64" "${DIR:?}/x86_64"
touch "$DIR/done"
echo "$DIR"
