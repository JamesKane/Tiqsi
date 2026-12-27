#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
#
# Builds the libcurl that the macho configuration uses on a Mac (docs/designs/url-loading.md §3), and the OpenSSL that
# stands behind it and behind the tests' own server, for both instruction sets. tools/dev calls it if the result is
# missing, and it prints its folder. Nothing of it is in the repository.
#
# It has no IPv6, because curl's then loads Apple's CoreFoundation, which a macho process may not hold.
#
# Settings: TQ_CURL_DIR [~/.cache/tiqsi-ci/curl-VERSION]
set -eu

CURL=8.24.0
CURL_SHA256=fc2186817a3966cc99567da5d7284bcd5ed0538d654a634f666ebeeeebe4b174
SSL=3.5.10
SSL_SHA256=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
DIR=${TQ_CURL_DIR:-$HOME/.cache/tiqsi-ci/curl-$CURL}

die() { echo "curl-mac: $*" >&2; exit 1; }
if [ -f "$DIR/done" ]; then echo "$DIR"; exit; fi

fetch() { # URL CHECKSUM
    file=$DIR/$(basename "$1")
    if [ ! -f "$file" ]; then
        curl -fsSL -o "$file.part" "$1"
        mv "$file.part" "$file"
    fi
    got=$(shasum -a 256 "$file" | cut -d' ' -f1)
    [ "$got" = "$2" ] || die "$file has the checksum $got"
}
mkdir -p "$DIR"
fetch "https://github.com/openssl/openssl/releases/download/openssl-$SSL/openssl-$SSL.tar.gz" $SSL_SHA256
fetch "https://github.com/curl/curl/releases/download/curl-$(echo $CURL | tr . _)/curl-$CURL.tar.xz" $CURL_SHA256

for arch in arm64 x86_64; do
    work=$(mktemp -d "${TMPDIR:?}/tiqsi-curl.XXXXXX")
    tar -xzf "$DIR/openssl-$SSL.tar.gz" -C "$work"
    tar -xJf "$DIR/curl-$CURL.tar.xz" -C "$work"
    flags="-arch $arch -mmacosx-version-min=15.0"
    # One place for both, since the libraries name each other by it, and curl's configure runs what it linked.
    rm -rf "${DIR:?}/lib" "${DIR:?}/include" "${DIR:?}/$arch"
    (cd "$work/openssl-$SSL" &&
        ./Configure "darwin64-$arch-cc" --prefix="$DIR" --openssldir=/etc/ssl --libdir=lib shared no-tests no-docs no-apps \
            no-legacy no-engine -mmacosx-version-min=15.0 >"$DIR/$arch.log" 2>&1 &&
        make -j"$(sysctl -n hw.ncpu)" >>"$DIR/$arch.log" 2>&1 &&
        make install_dev >>"$DIR/$arch.log" 2>&1) || die "see $DIR/$arch.log"
    (cd "$work/curl-$CURL" &&
        ./configure --prefix="$DIR" --host="$([ $arch = arm64 ] && echo aarch64 || echo x86_64)-apple-darwin" \
            CC=clang CFLAGS="$flags -O2" CPPFLAGS="-I$DIR/include" LDFLAGS="$flags -L$DIR/lib" \
            --with-openssl --with-ca-bundle=/etc/ssl/cert.pem --with-zlib --disable-ipv6 --disable-static --disable-ldap \
            --disable-manual --disable-docs --without-libpsl --without-libidn2 --without-nghttp2 --without-brotli --without-zstd \
            --without-librtmp --without-libssh2 --without-apple-idn >>"$DIR/$arch.log" 2>&1 &&
        make -C lib -j"$(sysctl -n hw.ncpu)" >>"$DIR/$arch.log" 2>&1 &&
        make -C lib install >>"$DIR/$arch.log" 2>&1 &&
        make -C include install >>"$DIR/$arch.log" 2>&1) || die "see $DIR/$arch.log"
    mkdir "$DIR/$arch"
    mv "$DIR/lib" "$DIR/include" "$DIR/$arch/"
    rm -rf "$work"
done

mkdir "$DIR/lib"
cp -R "$DIR/arm64/include" "$DIR/include"
for library in curl.4 ssl.3 crypto.3; do
    lipo -create "$DIR/arm64/lib/lib$library.dylib" "$DIR/x86_64/lib/lib$library.dylib" -output "$DIR/lib/lib$library.dylib"
    ln -s "lib$library.dylib" "$DIR/lib/lib${library%.*}.dylib"
    if otool -L "$DIR/lib/lib$library.dylib" | grep -q "\.framework"; then die "$library loads a framework"; fi
done
rm -rf "${DIR:?}/arm64" "${DIR:?}/x86_64"
touch "$DIR/done"
echo "$DIR"
