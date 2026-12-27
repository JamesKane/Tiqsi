#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
#
# Makes and runs the FreeBSD aarch64 machine, in QEMU on an Apple-silicon Mac
# (docs/requirements/build-and-test.md §1). Nothing of it is in the repository.
#
#   freebsd-vm.sh create     a pinned image, a build user with a key of its own, the packages; starts it
#   freebsd-vm.sh start      starts it, and waits until it answers
#   freebsd-vm.sh stop       shuts it down
#   freebsd-vm.sh ssh [COMMAND...]
#   freebsd-vm.sh destroy    shuts it down and deletes its disk and keys
#   freebsd-vm.sh status
#
# Settings: TQ_VM_DIR [~/.cache/tiqsi-ci/vm]   TQ_VM_PORT [2215], on the loopback interface alone
#           TQ_VM_CPUS [6]   TQ_VM_RAM [4G]
set -eu

RELEASE=15.1-RELEASE
IMAGE=FreeBSD-$RELEASE-arm64-aarch64-BASIC-CLOUDINIT-ufs.qcow2
SHA256=9722aea499610802de9a14bb645707fc4f6df49ff765cd9ce372b783c4693963
DIR=${TQ_VM_DIR:-$HOME/.cache/tiqsi-ci/vm}
PORT=${TQ_VM_PORT:-2215}
HERE=$(cd "$(dirname "$0")" && pwd)

die() { echo "freebsd-vm: $*" >&2; exit 1; }
running() { [ -f "$DIR/pid" ] && kill -0 "$(cat "$DIR/pid")" 2>/dev/null; }

vm_ssh() {
    ssh -q -i "$DIR/key" -p "$PORT" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=5 \
        -o UserKnownHostsFile="$DIR/known_hosts" -o StrictHostKeyChecking=accept-new tiqsi@127.0.0.1 "$@"
}

fetch_image() {
    archive=$DIR/../$IMAGE.xz
    if [ ! -f "$archive" ]; then
        curl -fsSL -o "$archive.part" \
            "https://download.freebsd.org/releases/VM-IMAGES/$RELEASE/aarch64/Latest/$IMAGE.xz"
        mv "$archive.part" "$archive"
    fi
    got=$(shasum -a 256 "$archive" | cut -d' ' -f1)
    [ "$got" = "$SHA256" ] || die "$archive has the checksum $got"
    xz -dc "$archive" >"$DIR/disk.qcow2"
    qemu-img resize -q "$DIR/disk.qcow2" 20G
}

# What the machine runs at its first start, from a disk that nuageinit looks for.
make_seed() {
    mkdir -p "$DIR/seed"
    echo "instance-id: tiqsi" >"$DIR/seed/meta-data"
    packages=$(sed -e 's/#.*//' "$HERE/packages.txt" | tr '\n' ' ')
    cat >"$DIR/seed/user-data" <<SCRIPT
#!/bin/sh
hostname tiqsi-vm
sysrc hostname=tiqsi-vm sshd_enable=YES
pw useradd -n tiqsi -m -s /bin/sh -G wheel -c "Tiqsi builds"
mkdir -p /home/tiqsi/.ssh
echo "$(cat "$DIR/key.pub")" >/home/tiqsi/.ssh/authorized_keys
chown -R tiqsi:tiqsi /home/tiqsi/.ssh
chmod 700 /home/tiqsi/.ssh
export ASSUME_ALWAYS_YES=yes
n=0
until pkg install -y doas $packages; do
    n=\$((n + 1)); [ \$n -lt 5 ] || break
    sleep 5
done
echo "permit nopass tiqsi cmd shutdown" >/usr/local/etc/doas.conf
service sshd onestart
touch /var/db/tiqsi-ready
SCRIPT
    rm -f "$DIR/seed.iso"
    hdiutil makehybrid -quiet -iso -joliet -default-volume-name cidata -o "$DIR/seed.iso" "$DIR/seed"
}

start() {
    [ -f "$DIR/disk.qcow2" ] || die "no machine in $DIR (create it first)"
    if running; then echo "it runs already"; return; fi
    code=$(dirname "$(dirname "$(command -v qemu-system-aarch64)")")/share/qemu/edk2-aarch64-code.fd
    qemu-system-aarch64 -M virt -accel hvf -cpu host -smp "${TQ_VM_CPUS:-6}" -m "${TQ_VM_RAM:-4G}" \
        -bios "$code" -display none -serial "file:$DIR/console.log" -monitor none -daemonize -pidfile "$DIR/pid" \
        -drive "file=$DIR/disk.qcow2,if=virtio,cache=writeback" \
        -drive "file=$DIR/seed.iso,if=virtio,media=cdrom,readonly=on" \
        -device virtio-rng-pci -nic "user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:$PORT-:22"
    n=0
    until vm_ssh test -f /var/db/tiqsi-ready; do
        n=$((n + 1)); [ $n -lt 120 ] || die "it does not answer (see $DIR/console.log)"
        running || die "it has ended (see $DIR/console.log)"
        sleep 5
    done
    echo "it runs: $(vm_ssh uname -srm)"
}

stop() {
    running || return 0
    vm_ssh doas shutdown -p now || true
    n=0
    while running; do
        n=$((n + 1)); [ $n -lt 30 ] || { kill "$(cat "$DIR/pid")"; break; }
        sleep 1
    done
    rm -f "$DIR/pid"
}

create() {
    [ ! -f "$DIR/disk.qcow2" ] || die "there is a machine in $DIR (destroy it first)"
    mkdir -p "$DIR"
    fetch_image
    ssh-keygen -q -t ed25519 -N "" -C tiqsi-vm -f "$DIR/key"
    make_seed
    start
}

command=${1:-}
[ $# -eq 0 ] || shift
case $command in
    create|start|stop) "$command" ;;
    ssh) vm_ssh "$@" ;;
    destroy) stop; [ ! -f "$DIR/disk.qcow2" ] || rm -rf "$DIR" ;;
    status) if running; then echo "it runs, port $PORT"; else echo "it does not run"; fi ;;
    *) sed -n '4,17p' "$0"; exit 2 ;;
esac
