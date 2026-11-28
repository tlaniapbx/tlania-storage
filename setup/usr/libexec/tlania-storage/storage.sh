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
# Se ejecuta como root desde storage.service cada vez que storage.path detecta un cambio en
# REQUEST_DIR. El módulo web (usuario asterisk) escribe allí un archivo "mount" o "umount"
# que contiene solo el nombre del dispositivo. El directorio es escribible por
# asterisk, por lo que la petición no es confiable: debe ser un archivo regular de como máximo
# 32 bytes cuyo contenido coincida con DEVICE_RE, llega al helper como un único
# argumento y el informe de error se escribe mediante un archivo nuevo renombrado a su
# lugar (nunca mediante una ruta que asterisk pudiera haber convertido en symlink).

REQUEST_DIR=/usr/share/tlania/storage
HELPER=/usr/share/tlania/privileged/storage
DEVICE_RE='^(sd[a-z]+[0-9]*|mmcblk[0-9]+(p[0-9]+)?)$'

write_error() {
    # REQUEST_DIR es 1770 root:asterisk (sticky): asterisk no puede renombrar ni
    # reemplazar allí archivos de root, por lo que el archivo temporal y el
    # "error" renombrado siguen siendo nuestros hasta que el chown -h final entrega "error" a asterisk
    # (el módulo web lo lee y lo elimina). mv -T reemplaza un symlink
    # "error" plantado por asterisk en lugar de seguirlo.
    local tmp
    tmp=$(mktemp "$REQUEST_DIR/.error.XXXXXX") || return 1
    printf '%s\n' "$1" >"$tmp"
    chmod 0640 -- "$tmp"
    mv -fT -- "$tmp" "$REQUEST_DIR/error" || return 1
    chown -h asterisk:asterisk -- "$REQUEST_DIR/error" 2>/dev/null
}

# Imprime el dispositivo del archivo de petición $1, o falla cuando no es aceptable.
read_request() {
    local size device
    [ -f "$1" ] && [ ! -L "$1" ] || return 1
    size=$(stat -c %s -- "$1") || return 1
    [ "$size" -le 32 ] || return 1
    # lectura sin seguir enlaces y sin bloqueo: un symlink o FIFO intercambiado después de las
    # verificaciones anteriores se rechaza en lugar de seguirse o esperarse
    device=$(dd if="$1" bs=32 count=1 iflag=nofollow,nonblock status=none) || return 1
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
