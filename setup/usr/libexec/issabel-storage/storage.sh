#!/bin/bash
# Runs as root from storage.service whenever storage.path sees a change in
# REQUEST_DIR. The web module (user asterisk) writes a "mount" or "umount"
# file there holding only the device name. The directory is writable by
# asterisk, so the request is untrusted: it must be a regular file of at most
# 32 bytes whose content matches DEVICE_RE, it reaches the helper as a single
# argument and the error report is written through a fresh file renamed into
# place (never through a path asterisk could have turned into a symlink).

REQUEST_DIR=/usr/share/issabel/storage
HELPER=/usr/share/issabel/privileged/storage
DEVICE_RE='^(sd[a-z]+[0-9]*|mmcblk[0-9]+(p[0-9]+)?)$'

write_error() {
    local tmp
    tmp=$(mktemp "$REQUEST_DIR/.error.XXXXXX") || return 1
    printf '%s\n' "$1" >"$tmp"
    chown asterisk:asterisk -- "$tmp" 2>/dev/null
    chmod 0640 -- "$tmp"
    mv -f -- "$tmp" "$REQUEST_DIR/error"
}

# Prints the device of request file $1, or fails when it is not acceptable.
read_request() {
    local size device
    [ -f "$1" ] && [ ! -L "$1" ] || return 1
    size=$(stat -c %s -- "$1") || return 1
    [ "$size" -le 32 ] || return 1
    device=$(head -c 32 -- "$1") || return 1
    [[ $device =~ $DEVICE_RE ]] || return 1
    printf '%s' "$device"
}

main() {
    local action request device output
    for action in mount umount; do
        request=$REQUEST_DIR/$action
        [ -e "$request" ] || [ -L "$request" ] || continue
        device=$(read_request "$request")
        local valid=$?
        rm -f -- "$request"
        if [ "$valid" -ne 0 ]; then
            write_error "Invalid $action request"
            continue
        fi
        if output=$("$HELPER" -a "$action" -d "$device" 2>&1 >/dev/null); then
            rm -f -- "$REQUEST_DIR/error"
        else
            write_error "${output:-Could not $action $device}"
        fi
    done
    return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    main
fi
