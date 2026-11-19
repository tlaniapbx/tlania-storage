#!/bin/bash
# Tests for the root helper (setup/usr/share/issabel/privileged/storage) and
# the request handler run by storage.service (storage.sh). Every external
# command they use (udevadm, lsblk, blkid, findmnt, mount, umount, parted,
# wipefs, mkfs.*, rsync, chown, sed, id, systemctl, restorecon) is replaced
# by a stub on PATH that logs its argv and answers from a table, so nothing
# touches real disks, /etc/fstab or the spool. Flows that write fstab or the
# spool source the scripts and point FSTAB, SPOOL and STAGE_PARENT at a
# scratch directory.
#
# Usage: bash tests/helper_test.sh              (exits 1 on any FAIL)
#        STORAGE_REPO=<other checkout> bash tests/helper_test.sh
set -u

REPO=${STORAGE_REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
HELPER=$REPO/setup/usr/share/issabel/privileged/storage
HANDLER=$REPO/setup/usr/libexec/issabel-storage/storage.sh

fails=0
pass() { echo "PASS: $*"; }
fail() { echo "FAIL: $*"; fails=$((fails + 1)); }
ok() { local d=$1; shift; if "$@"; then pass "$d"; else fail "$d"; fi; }

SCRATCH=$(mktemp -d)
trap 'rm -rf -- "$SCRATCH"' EXIT
STUBS=$SCRATCH/stubs
mkdir -p "$STUBS"
export STUB_LOG=$SCRATCH/calls.log
export STUB_TABLE=$SCRATCH/table.tsv

# Stub: logs "name args" and prints the answer of the last table row whose
# first column equals "name args" (columns: key, exit code, printf %b text).
cat >"$STUBS/_stub" <<'EOF'
#!/bin/bash
name=${0##*/}
printf '%s\n' "$name $*" >>"$STUB_LOG"
key="$name $*"
found=0
if [ -f "$STUB_TABLE" ]; then
    while IFS=$'\t' read -r k r o; do
        [ "$k" = "$key" ] && { found=1; rc=$r; out=$o; }
    done <"$STUB_TABLE"
fi
[ "$found" = 1 ] || exit 0
printf '%b' "$out"
exit "$rc"
EOF
chmod 0755 "$STUBS/_stub"
for c in udevadm lsblk blkid findmnt mount umount parted wipefs mkfs.vfat mkfs.ext4 \
    rsync chown sed id systemctl restorecon partprobe selinuxenabled matchpathcon getopt_unused; do
    ln -s _stub "$STUBS/$c"
done
export PATH="$STUBS:$PATH"

reset() {
    : >"$STUB_LOG"
    : >"$STUB_TABLE"
    rm -f "$SCRATCH/PWNED"
}
answer() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >>"$STUB_TABLE"; }
called() { grep -Fxq -- "$1" "$STUB_LOG"; }
no_calls() { [ ! -s "$STUB_LOG" ]; }
none_of() {
    local c
    for c in "$@"; do grep -q "^$c " "$STUB_LOG" && return 1; done
    return 0
}

# Answers for a USB disk sdb (partition sdb1) next to a SATA system disk sda.
usb_disk() {
    answer "lsblk -ndo TYPE /dev/sdb" 0 'disk\n'
    answer "lsblk -ndo TYPE /dev/sdb1" 0 'part\n'
    answer "lsblk -ndo PKNAME /dev/sdb1" 0 'sdb\n'
    answer "udevadm info --query=property --name=/dev/sdb" 0 'DEVNAME=/dev/sdb\nID_BUS=usb\n'
    answer "udevadm info --query=property --name=/dev/sda" 0 'DEVNAME=/dev/sda\nID_BUS=ata\n'
    answer "findmnt -rnvo SOURCE /" 0 '/dev/sda2\n'
    answer "lsblk -nsro NAME,TYPE /dev/sda2" 0 'sda2 part\nsda disk\n'
}

[ -f "$HELPER" ] || fail "helper exists"

# --- hostile devices never reach a command ---
HOSTILE=('sdb;id' 'sdb$(touch PWNED)' 'sdb`id`' $'sdb\nsdc' 'sdb ' '../sdb' '-rf' 'nvme0n1'
    'mmcblk1boot0' 'sdb/d;e touch PWNED;#' 'sdb|id' '')
for action in format mount umount; do
    for dev in "${HOSTILE[@]}"; do
        reset
        usb_disk
        (cd "$SCRATCH" && bash "$HELPER" -a "$action" -d "$dev" -f vfat) >/dev/null 2>&1
        rc=$?
        ok "$action $(printf %q "$dev"): refused (exit 1)" [ "$rc" -eq 1 ]
        ok "$action $(printf %q "$dev"): no command received it" no_calls
        ok "$action $(printf %q "$dev"): nothing executed" [ ! -e "$SCRATCH/PWNED" ]
    done
done

for fmt in ntfs 'vfat;id' 'ext4 -E x' ''; do
    reset
    usb_disk
    bash "$HELPER" -a format -d sdb -f "$fmt" >/dev/null 2>&1
    rc=$?
    ok "format -f $(printf %q "$fmt"): refused before any command" eval '[ "$rc" -eq 1 ] && no_calls'
done

reset
bash "$HELPER" -list >/dev/null 2>&1
rc=$?
ok "unknown option -list refused" eval '[ $rc -eq 1 ] && no_calls'
reset
bash "$HELPER" -a reboot -d sdb >/dev/null 2>&1
ok "unknown action refused" [ $? -eq 1 ]

# --- device policy ---
reset
usb_disk
answer "udevadm info --query=property --name=/dev/sdb" 0 'ID_BUS=ata\nID_PATH_TAG=pci-0000_00_17_0-ata-2_0\n'
bash "$HELPER" -a format -d sdb -f ext4 >/dev/null 2>&1
rc=$?
ok "non USB/SD disk: format refused" eval '[ $rc -eq 1 ] && none_of wipefs parted mkfs.ext4 mkfs.vfat'

reset
usb_disk
answer "findmnt -rnvo SOURCE /" 0 '/dev/sdb2\n'
answer "lsblk -nsro NAME,TYPE /dev/sdb2" 0 'sdb2 part\nsdb disk\n'
out=$(bash "$HELPER" -a format -d sdb -f ext4 2>&1)
rc=$?
ok "USB disk holding / : format refused" eval '[ $rc -eq 1 ] && none_of wipefs parted mkfs.ext4'
ok "USB disk holding / : reason given" grep -q 'holds the system' <<<"$out"

reset
usb_disk
answer "lsblk -nro MOUNTPOINT /dev/sdb" 0 '\n/run/media/x\n'
bash "$HELPER" -a format -d sdb -f ext4 >/dev/null 2>&1
rc=$?
ok "mounted disk: format refused" eval '[ $rc -eq 1 ] && none_of wipefs parted'

reset
usb_disk
bash "$HELPER" -a format -d sdb1 -f ext4 >/dev/null 2>&1
rc=$?
ok "partition: format refused (whole disks only)" eval '[ $rc -eq 1 ] && none_of wipefs parted'

# --- format ---
reset
usb_disk
bash "$HELPER" -a format -d sdb -f ext4 >/dev/null 2>&1
ok "format sdb ext4: success" [ $? -eq 0 ]
ok "format sdb ext4: wipefs argv" called "wipefs -a /dev/sdb"
ok "format sdb ext4: parted argv" called "parted -s /dev/sdb mklabel gpt mkpart primary ext4 0% 100%"
ok "format sdb ext4: mkfs.ext4 on sdb1" called "mkfs.ext4 -F -q /dev/sdb1"

reset
answer "lsblk -ndo TYPE /dev/mmcblk0" 0 'disk\n'
answer "udevadm info --query=property --name=/dev/mmcblk0" 0 'ID_PATH_TAG=platform-fe320000_sdhci\n'
answer "findmnt -rnvo SOURCE /" 0 '/dev/mmcblk1p2\n'
answer "lsblk -nsro NAME,TYPE /dev/mmcblk1p2" 0 'mmcblk1p2 part\nmmcblk1 disk\n'
bash "$HELPER" -a format -d mmcblk0 >/dev/null 2>&1
ok "format SD card (default vfat): success" [ $? -eq 0 ]
ok "format SD card: msdos label" called "parted -s /dev/mmcblk0 mklabel msdos mkpart primary fat32 0% 100%"
ok "format SD card: mkfs.vfat on mmcblk0p1" called "mkfs.vfat /dev/mmcblk0p1"

# --- list ---
reset
usb_disk
answer "lsblk -nPo NAME,TYPE,PKNAME,SIZE,FSTYPE,MOUNTPOINT" 0 \
'NAME="sda" TYPE="disk" PKNAME="" SIZE="100G" FSTYPE="" MOUNTPOINT=""\nNAME="sda2" TYPE="part" PKNAME="sda" SIZE="99G" FSTYPE="xfs" MOUNTPOINT="/"\nNAME="sdb" TYPE="disk" PKNAME="" SIZE="7.5G" FSTYPE="" MOUNTPOINT=""\nNAME="sdb1" TYPE="part" PKNAME="sdb" SIZE="7.5G" FSTYPE="vfat" MOUNTPOINT="/var/spool/asterisk"\nNAME="sr0" TYPE="rom" PKNAME="" SIZE="1G" FSTYPE="" MOUNTPOINT=""\n'
out=$(bash "$HELPER" -l 2>/dev/null)
expected=$'sdb disk sdb 7.5G vfat -\nsdb1 part sdb 7.5G vfat /var/spool/asterisk'
ok "list: only the USB disk and its partition" [ "$out" = "$expected" ]

# --- mount and umount (sourced; fstab and spool in the scratch directory) ---
run_sourced() {
    (
        cd "$SCRATCH" || exit 1
        # shellcheck disable=SC1090
        source "$HELPER"
        FSTAB=$SCRATCH/fstab
        FSTAB_BACKUP=$SCRATCH/fstab.bak
        SPOOL=$SCRATCH/spool
        STAGE_PARENT=$SCRATCH/run
        main "$@"
    )
}
FSTAB_ORIG=$'# /etc/fstab\nUUID=aaaa / xfs defaults 0 0\n/dev/sdb1 SPOOLDIR auto nosuid,nodev,nofail 0 0\n# SPOOLDIR old comment\n'
FSTAB_ORIG=${FSTAB_ORIG//SPOOLDIR/$SCRATCH/spool}
mkdir -p "$SCRATCH/spool" "$SCRATCH/run"

if grep -q '^main()' "$HELPER"; then
    reset
    usb_disk
    printf '%s' "$FSTAB_ORIG" >"$SCRATCH/fstab"
    answer "blkid -o export /dev/sdb1" 0 'DEVNAME=/dev/sdb1\nLABEL=$(touch PWNED)\nUUID=1234-ABCD\nTYPE=vfat\n'
    answer "id -u asterisk" 0 '990\n'
    answer "id -g asterisk" 0 '991\n'
    run_sourced -a mount -d sdb1 >/dev/null 2>&1
    ok "mount sdb1: success" [ $? -eq 0 ]
    ok "mount sdb1: blkid output not evaluated" [ ! -e "$SCRATCH/PWNED" ]
    opts="rw,relatime,nosuid,nodev,uid=990,gid=991,umask=0022,shortname=mixed,utf8=1,flush"
    ok "mount sdb1: mounted on the spool" called "mount -t vfat -o $opts /dev/sdb1 $SCRATCH/spool"
    ok "mount sdb1: spool copied first" grep -q "^rsync -rt --modify-window=1 $SCRATCH/spool/ $SCRATCH/run/issabel-storage\." "$STUB_LOG"
    ok "mount sdb1: old spool entry removed" eval '! grep -q "^/dev/sdb1 " "$SCRATCH/fstab"'
    ok "mount sdb1: UUID entry added" grep -Fxq "UUID=1234-ABCD $SCRATCH/spool vfat $opts,nofail,x-systemd.device-timeout=1s 0 0" "$SCRATCH/fstab"
    ok "mount sdb1: other entries and comments kept" eval 'grep -Fxq "UUID=aaaa / xfs defaults 0 0" "$SCRATCH/fstab" && grep -Fxq "# $SCRATCH/spool old comment" "$SCRATCH/fstab"'
    ok "mount sdb1: backup of the previous fstab" eval '[ "$(cat "$SCRATCH/fstab.bak")" = "$(printf %s "$FSTAB_ORIG")" ]'
    ok "mount sdb1: no sed on fstab" none_of sed

    # SELinux enabled: the FAT mount gets the label of the spool
    reset
    usb_disk
    printf '%s' "$FSTAB_ORIG" >"$SCRATCH/fstab"
    answer "blkid -o export /dev/sdb1" 0 'DEVNAME=/dev/sdb1\nUUID=1234-ABCD\nTYPE=vfat\n'
    answer "id -u asterisk" 0 '990\n'
    answer "id -g asterisk" 0 '991\n'
    answer "matchpathcon -n $SCRATCH/spool" 0 'system_u:object_r:asterisk_spool_t:s0\n'
    run_sourced -a mount -d sdb1 >/dev/null 2>&1
    ok "mount sdb1 with SELinux: mounted with the spool context" called "mount -t vfat -o $opts,context=system_u:object_r:asterisk_spool_t:s0 /dev/sdb1 $SCRATCH/spool"
    ok "mount sdb1 with SELinux: context kept in fstab" grep -Fq "$opts,context=system_u:object_r:asterisk_spool_t:s0,nofail" "$SCRATCH/fstab"
    # a context with categories (commas) is not passed: it would split the options
    reset
    usb_disk
    answer "blkid -o export /dev/sdb1" 0 'DEVNAME=/dev/sdb1\nUUID=1234-ABCD\nTYPE=vfat\n'
    answer "id -u asterisk" 0 '990\n'
    answer "id -g asterisk" 0 '991\n'
    answer "matchpathcon -n $SCRATCH/spool" 0 'system_u:object_r:asterisk_spool_t:s0:c0,c1\n'
    run_sourced -a mount -d sdb1 >/dev/null 2>&1
    ok "mount sdb1: context with commas not used" called "mount -t vfat -o $opts /dev/sdb1 $SCRATCH/spool"
    # SELinux disabled: no context
    reset
    usb_disk
    answer "blkid -o export /dev/sdb1" 0 'DEVNAME=/dev/sdb1\nUUID=1234-ABCD\nTYPE=vfat\n'
    answer "id -u asterisk" 0 '990\n'
    answer "id -g asterisk" 0 '991\n'
    answer "selinuxenabled " 1 ''
    answer "matchpathcon -n $SCRATCH/spool" 0 'system_u:object_r:asterisk_spool_t:s0\n'
    run_sourced -a mount -d sdb1 >/dev/null 2>&1
    ok "mount sdb1 without SELinux: no context" called "mount -t vfat -o $opts /dev/sdb1 $SCRATCH/spool"

    reset
    usb_disk
    answer "blkid -o export /dev/sdb1" 0 'UUID=1234\nTYPE=vfat;touch PWNED\n'
    run_sourced -a mount -d sdb1 >/dev/null 2>&1
    rc=$?
    ok "mount with a hostile TYPE: refused without mounting" eval '[ $rc -eq 1 ] && none_of mount && [ ! -e "$SCRATCH/PWNED" ]'

    reset
    usb_disk
    answer "findmnt -rno SOURCE $SCRATCH/spool" 0 '/dev/sdb1\n'
    run_sourced -a mount -d sdb1 >/dev/null 2>&1
    rc=$?
    ok "mount while the spool is mounted: refused" eval '[ $rc -eq 1 ] && none_of mount'

    reset
    usb_disk
    printf '%s' "$FSTAB_ORIG" >"$SCRATCH/fstab"
    answer "findmnt -rno SOURCE $SCRATCH/spool" 0 '/dev/sdb1\n'
    run_sourced -a umount -d sdb1 >/dev/null 2>&1
    ok "umount sdb1: success" [ $? -eq 0 ]
    ok "umount sdb1: unmounts the spool" called "umount -- $SCRATCH/spool"
    ok "umount sdb1: spool entry removed, rest kept" eval '! grep -q "^/dev/sdb1 " "$SCRATCH/fstab" && grep -Fxq "UUID=aaaa / xfs defaults 0 0" "$SCRATCH/fstab"'

    reset
    usb_disk
    answer "findmnt -rno SOURCE $SCRATCH/spool" 0 '/dev/sdc1\n'
    run_sourced -a umount -d sdb1 >/dev/null 2>&1
    rc=$?
    ok "umount of a device not on the spool: refused" eval '[ $rc -eq 1 ] && none_of umount'
else
    fail "helper can be sourced for the mount/umount checks (main function)"
fi

# --- request handler (storage.service) ---
if [ -f "$HANDLER" ]; then
    REQ=$SCRATCH/requests
    FAKE=$SCRATCH/fake-helper
    printf '#!/bin/bash\nprintf "%%s\\n" "helper $*" >>"%s"\n[ "$4" = sdb9 ] && { echo "boom" >&2; exit 1; }\nexit 0\n' "$STUB_LOG" >"$FAKE"
    chmod 0755 "$FAKE"
    run_handler() {
        (
            # shellcheck disable=SC1090
            source "$HANDLER"
            REQUEST_DIR=$REQ
            HELPER=$FAKE
            main
        ) >/dev/null 2>&1
    }
    mkdir -p "$REQ"

    reset
    printf 'sdb1\n' >"$REQ/mount"
    run_handler
    ok "handler: valid mount request reaches the helper as one argument" called "helper -a mount -d sdb1"
    ok "handler: request removed" [ ! -e "$REQ/mount" ]

    for bad in 'sdb1;id' 'sdb1 -f x' '$(touch PWNED)' 'sdb1
sdc1'; do
        reset
        printf '%s' "$bad" >"$REQ/umount"
        run_handler
        ok "handler: request $(printf %q "$bad") refused" eval 'none_of helper && [ ! -e "$REQ/umount" ] && [ -f "$REQ/error" ]'
    done

    reset
    printf 'sdb1' >"$SCRATCH/target"
    ln -s "$SCRATCH/target" "$REQ/mount"
    run_handler
    ok "handler: symlinked request refused" eval 'none_of helper && [ ! -e "$REQ/mount" ]'

    reset
    rm -f "$REQ/error"
    printf 'keep\n' >"$SCRATCH/victim"
    ln -s "$SCRATCH/victim" "$REQ/error"
    printf 'sdb9\n' >"$REQ/umount"
    run_handler
    ok "handler: helper error reported" eval '[ -f "$REQ/error" ] && [ ! -L "$REQ/error" ] && grep -q boom "$REQ/error"'
    ok "handler: error written without following a symlink" [ "$(cat "$SCRATCH/victim")" = keep ]

    # "error" planted as a symlink to a directory: mv -T replaces the link
    # instead of dropping the report into the directory (verifier probe A)
    reset
    rm -rf "$REQ/error" "$SCRATCH/outside"
    mkdir "$SCRATCH/outside"
    ln -s "$SCRATCH/outside" "$REQ/error"
    printf 'sdb9\n' >"$REQ/umount"
    run_handler
    ok "handler: error not dropped into a symlinked directory" eval '[ -z "$(ls -A "$SCRATCH/outside")" ] && [ -f "$REQ/error" ] && [ ! -L "$REQ/error" ]'
    # a FIFO request is refused without blocking
    reset
    rm -f "$REQ/mount"; mkfifo "$REQ/mount"
    ok "handler: FIFO request refused without hanging" eval 'timeout 5 bash -c "$(declare -f run_handler); run_handler" >/dev/null 2>&1; [ $? -ne 124 ] && none_of helper'
else
    fail "request handler exists (setup/usr/libexec/issabel-storage/storage.sh)"
fi

if [ "$fails" -eq 0 ]; then echo "ALL PASS"; else echo "$fails FAILED"; fi
[ "$fails" -eq 0 ]
