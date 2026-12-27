#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
#
# Makes and manages Tiqsi's FreeBSD jail (docs/requirements/build-and-test.md §1). Runs on the FreeBSD
# host, as a user who may use doas, with packages.txt beside it.
#
#   make-jail.sh create    a ZFS dataset, a pinned base.txz, the packages, a build user; starts it
#   make-jail.sh start     starts it, for example after the host has restarted
#   make-jail.sh stop      stops it
#   make-jail.sh destroy   stops it and destroys its dataset
#   make-jail.sh status    says whether it runs, and the versions of its packages
#
# Settings, with their defaults: TQ_JAIL [tiqsi-ci]  TQ_JAILS_DS [zroot/jails]  TQ_USER [tiqsi]
#   TQ_RELEASE [15.1-RELEASE]  TQ_BASE_SHA256 [that release's, for amd64]
set -eu

JAIL=${TQ_JAIL:-tiqsi-ci}
JAILS_DS=${TQ_JAILS_DS:-zroot/jails}
BUSER=${TQ_USER:-tiqsi}
RELEASE=${TQ_RELEASE:-15.1-RELEASE}
BASE_SHA256=${TQ_BASE_SHA256:-3768988b151c20f965679062b065c63a977d6bbb9f47fd83695ec2c40790c18f}
ARCH=$(uname -m)
HERE=$(cd "$(dirname "$0")" && pwd)
CACHE=$HOME/.cache/tiqsi-ci
DS=$JAILS_DS/$JAIL

die() { echo "make-jail: $*" >&2; exit 1; }
exists() { zfs list "$DS" >/dev/null 2>&1; }
running() { jls -j "$JAIL" jid >/dev/null 2>&1; }
path() { zfs get -H -o value mountpoint "$DS"; }
packages() { sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$HERE/packages.txt"; }

fetch_base() {
    mkdir -p "$CACHE"
    base=$CACHE/base-$RELEASE-$ARCH.txz
    if [ ! -f "$base" ]; then
        fetch -q -o "$base.part" "https://download.freebsd.org/releases/$ARCH/$RELEASE/base.txz"
        mv "$base.part" "$base"
    fi
    got=$(sha256 -q "$base")
    [ "$got" = "$BASE_SHA256" ] || die "$base has the checksum $got"
}

start() {
    exists || die "no $DS (create it first)"
    if running; then echo "$JAIL runs already"; return; fi
    doas jail -c name="$JAIL" path="$(path)" host.hostname="$JAIL" \
        ip4=inherit ip6=inherit persist mount.devfs devfs_ruleset=4
}

stop() {
    if running; then doas jail -r "$JAIL"; fi
    # A jail made with jail -c leaves its devfs mounted.
    if exists && mount -p | awk '{print $2}' | grep -qx "$(path)/dev"; then doas umount "$(path)/dev"; fi
}

create() {
    if exists; then die "$DS exists (destroy it first)"; fi
    [ -f "$HERE/packages.txt" ] || die "no packages.txt beside this script"
    fetch_base
    doas zfs create -p "$DS"
    root=$(path)
    doas tar -xpf "$base" -C "$root"
    doas cp /etc/resolv.conf "$root/etc/resolv.conf"
    start
    # shellcheck disable=SC2046
    doas jexec "$JAIL" env ASSUME_ALWAYS_YES=yes pkg install -y $(packages)
    doas jexec "$JAIL" pw useradd -n "$BUSER" -u "$(id -u)" -m -s /bin/sh -c "Tiqsi builds"
    status
}

status() {
    running || { echo "$JAIL does not run"; return; }
    echo "$JAIL runs at $(path)"
    # shellcheck disable=SC2046
    doas jexec "$JAIL" pkg query '%n %v' $(packages)
}

case ${1:-} in
    create|start|stop|status) "$1" ;;
    destroy) stop; if exists; then doas zfs destroy -r "$DS"; fi ;;
    *) sed -n '4,16p' "$0"; exit 2 ;;
esac
