#!/bin/bash
# Tlania PBX
# Open Source IP Telephony and Unified Communications
# https://github.com/tlaniapbx
# Based on Issabel 5
#
# Copyright (C) 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# SPDX-FileCopyrightText: 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
# SPDX-License-Identifier: GPL-2.0-or-later
# shellcheck disable=SC2034,SC2016  # FSTAB/SPOOL/... are read by the sourced helper; eval checks
# Pin of the SELinux calls of the storage helper (Phase 14, T14.6): on a host without the
# SELinux tools (Debian: no restorecon, semanage, getenforce, selinuxenabled, matchpathcon)
# every action ends with the same exit code as on a host that has them, prints nothing on
# stderr and writes the same fstab line, minus the SELinux mount context.
# The helper runs with a PATH made only of argv-recording stubs (disk tools, mount, rsync,
# systemctl, id) and links to the few real text tools it needs, so no SELinux tool of the
# test host can be found. fstab, the spool and the staging directory live in a temporary
# directory (the helper is sourced and FSTAB, SPOOL, STAGE_PARENT are pointed there).
#
# Usage: bash tests/storage_noselinux_test.sh   (exit 1 on any FAIL)
#        STORAGE_REPO=<other copy> bash tests/storage_noselinux_test.sh
set -u

REPO=${STORAGE_REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
HELPER=$REPO/setup/usr/share/tlania/privileged/storage
SELINUX_TOOLS=(restorecon semanage getenforce selinuxenabled matchpathcon chcon)

fails=0
pass() { echo "PASS: $*"; }
fail() { echo "FAIL: $*"; fails=$((fails + 1)); }
ok() { local d=$1; shift; if "$@"; then pass "$d"; else fail "$d"; fi; }

[ -f "$HELPER" ] || { echo "FAIL: helper exists ($HELPER)"; exit 1; }
BASH_BIN=$(command -v bash)

SCRATCH=$(mktemp -d)
trap 'rm -rf -- "$SCRATCH"' EXIT
STUBS=$SCRATCH/stubs   # recording stubs, always on PATH
SEL=$SCRATCH/selinux   # stubs of the SELinux tools, on PATH only for the "with" runs
TOOLS=$SCRATCH/tools   # real text tools
mkdir -p "$STUBS" "$SEL" "$TOOLS"
export STUB_LOG=$SCRATCH/calls.log
export STUB_TABLE=$SCRATCH/table.tsv

# Stub: records "name args" and prints the answer of the last table row whose first column
# equals "name args" (columns: key, exit code, printf %b text); no row: exit 0, no output.
cat >"$STUBS/_stub" <<EOF
#!$BASH_BIN
name=\${0##*/}
printf '%s\n' "\$name \$*" >>"\$STUB_LOG"
key="\$name \$*"
found=0
if [ -f "\$STUB_TABLE" ]; then
    while IFS=\$'\t' read -r k r o; do
        [ "\$k" = "\$key" ] && { found=1; rc=\$r; out=\$o; }
    done <"\$STUB_TABLE"
fi
[ "\$found" = 1 ] || exit 0
printf '%b' "\$out"
exit "\$rc"
EOF
chmod 0755 "$STUBS/_stub"
for c in udevadm lsblk blkid findmnt mount umount parted wipefs mkfs.vfat mkfs.ext4 \
    rsync chown id systemctl partprobe rmdir; do
    ln -s _stub "$STUBS/$c"
done
for c in "${SELINUX_TOOLS[@]}"; do
    ln -s ../stubs/_stub "$SEL/$c"
done
for c in bash awk cp mktemp chmod mv rm mkdir head tr cat; do
    p=$(command -v "$c") || { echo "FAIL: test host has $c"; exit 1; }
    ln -s "$p" "$TOOLS/$c"
done
for c in "${SELINUX_TOOLS[@]}"; do
    [ -e "$TOOLS/$c" ] && { echo "FAIL: tools directory must not hold $c"; exit 1; }
done

reset() {
    : >"$STUB_LOG"
    : >"$STUB_TABLE"
    rm -rf "$SCRATCH/spool" "$SCRATCH/run"
    mkdir -p "$SCRATCH/spool" "$SCRATCH/run"
    printf '# /etc/fstab\nUUID=aaaa / ext4 defaults 0 0\n' >"$SCRATCH/fstab"
}
answer() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >>"$STUB_TABLE"; }
usb_disk() {
    answer "lsblk -ndo TYPE /dev/sdb" 0 'disk\n'
    answer "lsblk -ndo TYPE /dev/sdb1" 0 'part\n'
    answer "lsblk -ndo PKNAME /dev/sdb1" 0 'sdb\n'
    answer "udevadm info --query=property --name=/dev/sdb" 0 'DEVNAME=/dev/sdb\nID_BUS=usb\n'
    answer "findmnt -rnvo SOURCE /" 0 '/dev/sda2\n'
    answer "lsblk -nsro NAME,TYPE /dev/sda2" 0 'sda2 part\nsda disk\n'
    answer "id -u asterisk" 0 '990\n'
    answer "id -g asterisk" 0 '991\n'
    answer "matchpathcon -n $SCRATCH/spool" 0 'system_u:object_r:asterisk_spool_t:s0\n'
}

# run <with|without> <case> args...: the helper, sourced, with the PATH of the mode; sets RC,
# ERR (stderr text) and FSTAB_OUT
run() {
    local mode=$1 setup=$2 path
    shift 2
    reset
    usb_disk
    $setup
    path=$STUBS:$TOOLS
    [ "$mode" = with ] && path=$STUBS:$SEL:$TOOLS
    (
        cd "$SCRATCH" || exit 1
        export PATH=$path
        # shellcheck disable=SC1090
        source "$HELPER"
        FSTAB=$SCRATCH/fstab
        FSTAB_BACKUP=$SCRATCH/fstab.bak
        SPOOL=$SCRATCH/spool
        STAGE_PARENT=$SCRATCH/run
        main "$@"
    ) >/dev/null 2>"$SCRATCH/stderr"
    RC=$?
    ERR=$(cat "$SCRATCH/stderr")
    FSTAB_OUT=$(grep -F " $SCRATCH/spool " "$SCRATCH/fstab" || true)
    CALLS=$(cat "$STUB_LOG")
}
vfat() { answer "blkid -o export /dev/sdb1" 0 'UUID=1234-ABCD\nTYPE=vfat\n'; }
ext4() { answer "blkid -o export /dev/sdb1" 0 'UUID=0b1c2d3e-aaaa-bbbb-cccc-0123456789ab\nTYPE=ext4\n'; }
mounted() { answer "findmnt -rno SOURCE $SCRATCH/spool" 0 '/dev/sdb1\n'; }
none() { :; }

check_case() { # name setup args...
    local name=$1 setup=$2 rc_with err_with fstab_with calls_with
    shift 2
    run with "$setup" "$@"
    rc_with=$RC err_with=$ERR fstab_with=$FSTAB_OUT calls_with=$CALLS
    run without "$setup" "$@"
    ok "$name: same exit code without SELinux tools ($rc_with)" [ "$RC" = "$rc_with" ]
    ok "$name: nothing on stderr without SELinux tools" [ -z "$ERR" ]
    ok "$name: no stderr with the tools either (reference run)" [ -z "$err_with" ]
    # the only expected difference: the vfat mount context, which needs matchpathcon
    ok "$name: same fstab line, minus the SELinux context" \
        [ "$FSTAB_OUT" = "${fstab_with//,context=system_u:object_r:asterisk_spool_t:s0/}" ]
    local sel_calls
    sel_calls=$(grep -Ec "^($(IFS='|'; echo "${SELINUX_TOOLS[*]}")) " <<<"$calls_with")
    ok "$name: reference run reached the SELinux tools ($sel_calls calls)" [ "$sel_calls" -gt 0 ]
    # (the staging directory has a random mktemp name; the system-disk probes run in a
    # pipeline, so their order varies: compare sorted lists)
    local norm='s/,context=[^ ]*//; s/tlania-storage\.[A-Za-z0-9]*/tlania-storage.X/g'
    ok "$name: same disk commands with and without the tools" \
        [ "$(grep -Ev "^($(IFS='|'; echo "${SELINUX_TOOLS[*]}")) " <<<"$calls_with" | sed "$norm" | sort)" = \
          "$(sed "$norm" <<<"$CALLS" | sort)" ]
}

check_case "mount vfat" vfat -a mount -d sdb1
ok "mount vfat without SELinux: mounted without a context" \
    grep -Fxq "mount -t vfat -o rw,relatime,nosuid,nodev,uid=990,gid=991,umask=0022,shortname=mixed,utf8=1,flush /dev/sdb1 $SCRATCH/spool" <<<"$CALLS"
ok "mount vfat without SELinux: exit 0" [ "$RC" -eq 0 ]
check_case "mount ext4" ext4 -a mount -d sdb1
ok "mount ext4 without SELinux: exit 0, spool chowned" eval '[ "$RC" -eq 0 ] && grep -q "^chown -R asterisk:asterisk -- " <<<"$CALLS"'
check_case "umount" mounted -a umount -d sdb1
ok "umount without SELinux: exit 0, spool unmounted" eval '[ "$RC" -eq 0 ] && grep -Fxq "umount -- $SCRATCH/spool" <<<"$CALLS"'

# refused input: same exit code (1), still no command and no SELinux tool reached
run without none -a mount -d 'sdb1;id'
ok "hostile device without SELinux tools: exit 1, no command" eval '[ "$RC" -eq 1 ] && [ -z "$CALLS" ]'

if [ "$fails" -eq 0 ]; then echo "ALL PASS"; else echo "$fails FAILED"; fi
[ "$fails" -eq 0 ]
