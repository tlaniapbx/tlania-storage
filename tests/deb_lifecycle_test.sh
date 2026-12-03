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
# shellcheck disable=SC2016,SC2034,SC2317  # check() evalúa el texto de su condición más tarde, con eval (ahí se leen las variables)
# Instalación, actualización, remove, reinstalación y purga del .deb de tlania-storage en un Debian 13
# iniciado (systemd como PID 1, root, apt con acceso a un espejo de Debian).
#
#   TLANIA_DEB_DIR=<directorio con los archivos .deb> tests/deb_lifecycle_test.sh
#
# Destructiva para el sistema donde se ejecuta: ejecútela solo en un contenedor desechable iniciado desde
# tlania/base:deb13-clean (listada en .github/ci/skip: el contenedor de CI no tiene systemd como PID 1).
# tlania-config-helpers, tlania-framework y tlania-system provienen de $TLANIA_DEB_DIR/siblings
# cuando no están instalados. Verifica:
# - instalación: menú fusionado por el procesamiento de módulos del framework, registro escrito; storage.path habilitado y activo,
#   storage.service estático e inactivo; /usr/share/tlania/storage 1770 root:asterisk
#   (tmpfiles.d); una solicitud que el usuario web deja ahí la atiende storage.service;
# - actualización (el mismo .deb reinstalado): storage.path reiniciado (no se requiere un MainPID nuevo: activo),
#   sigue habilitado;
# - remove: storage.path detenido y deshabilitado, menú retirado, directorio de solicitudes conservado;
# - purge: directorio de solicitudes eliminado (no se sigue un enlace plantado dentro por asterisk),
#   registro eliminado, un archivo del spool intacto.
set -u
pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "PASS: $*"; }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else bad "$1"; return 1; fi; }
finish() { echo "tests: pass=$pass fail=$fail"; [ "$fail" -eq 0 ]; exit $?; }

P=tlania-storage
[ "$(id -u)" = 0 ] || { bad "runs as root"; finish; }
[ -d /run/systemd/system ] || { bad "systemd is PID 1"; finish; }
D=${TLANIA_DEB_DIR:-}
[ -n "$D" ] || { bad "TLANIA_DEB_DIR names the directory of the built packages"; finish; }
deb=""
for f in "$D"/${P}_*_all.deb; do [ -f "$f" ] && deb=$f; done
[ -f "$deb" ] || { bad "built package $P in $D"; finish; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export DEBIAN_FRONTEND=noninteractive
DB=/var/www/db
REQ=/usr/share/tlania/storage
REC=/var/lib/tlania/modules/$P.version
menu() { sqlite3 $DB/menu.db "select count(*) from menu where id='storage'"; }
sibs=""
for f in "$D"/siblings/tlania-config-helpers_*.deb "$D"/siblings/tlania-framework_*.deb "$D"/siblings/tlania-system_*.deb; do
    [ -f "$f" ] && sibs="$sibs $f"
done

# --- instalación ---
apt-get -qq update > "$T/update.log" 2>&1 || true
apt-get -y -q install $sibs "$deb" > "$T/install.log" 2>&1; rc=$?
check "apt-get install resolves every dependency (rc=$rc)" '[ $rc = 0 ]'
[ $rc = 0 ] || { tail -20 "$T/install.log"; finish; }
check "$P installed" '[ "$(dpkg-query -W -f="\${db:Status-Status}" $P)" = installed ]'
check "module record = installed version" '[ "$(cat $REC)" = "$(dpkg-query -W -f="\${Version}" $P)" ]'
check "storage menu merged under system" '[ "$(menu)" = 1 ]'
check "tlania-module-sync --check exits 0" 'tlania-module-sync --check'
check "storage.path enabled" 'systemctl is-enabled -q storage.path'
check "storage.path active" 'systemctl is-active -q storage.path'
check "storage.service static" '[ "$(systemctl is-enabled storage.service)" = static ]'
check "request directory root:asterisk 1770 (tmpfiles.d)" '[ "$(stat -c "%U:%G %a" $REQ)" = "root:asterisk 1770" ]'
check "no preset file installed (R8)" '[ ! -e /usr/lib/systemd/system-preset/90-tlania-storage.preset ]'
# una solicitud inválida del usuario web la consume storage.service y la responde con "error"
runuser -u asterisk -- sh -c "printf 'bogus' > $REQ/mount"
for i in $(seq 1 20); do [ -e $REQ/mount ] || break; sleep 0.5; done
check "storage.path triggers storage.service on a request (request consumed)" '[ ! -e $REQ/mount ]'
check "invalid request answered in $REQ/error, owned by asterisk" '[ "$(stat -c %U $REQ/error)" = asterisk ]'

# --- actualización: el mismo .deb de nuevo toma la ruta de actualización ---
t0=$(systemctl show -p ActiveEnterTimestampMonotonic --value storage.path)
sleep 1
dpkg -i "$deb" > "$T/upgrade.log" 2>&1; rc=$?
t1=$(systemctl show -p ActiveEnterTimestampMonotonic --value storage.path)
check "upgrade succeeds (rc=$rc)" '[ $rc = 0 ]'
check "upgrade: storage.path restarted ($t0 -> $t1)" '[ "$t1" -gt "$t0" ]'
check "upgrade: storage.path enabled and active" 'systemctl is-enabled -q storage.path && systemctl is-active -q storage.path'
check "upgrade: menu kept" '[ "$(menu)" = 1 ]'

# --- remoción ---
dpkg -r $P > "$T/remove.log" 2>&1; rc=$?
check "remove succeeds (rc=$rc)" '[ $rc = 0 ]'
check "remove: storage.path stopped" '! systemctl is-active -q storage.path'
check "remove: storage.path disabled" '! [ -e /etc/systemd/system/multi-user.target.wants/storage.path ]'
check "remove: storage menu gone" '[ "$(menu)" = 0 ]'
check "remove: request directory kept until purge" '[ -d $REQ ]'

# --- purge, con un enlace plantado por asterisk dentro del directorio de solicitudes y un archivo del spool ---
mkdir -p /root/victim /var/spool/asterisk; : > /root/victim/keep; : > /var/spool/asterisk/lifecycle-seed.wav
ln -s /root/victim $REQ/evil
dpkg --purge $P > "$T/purge.log" 2>&1; rc=$?
check "purge succeeds (rc=$rc)" '[ $rc = 0 ]'
check "purge: request directory deleted" '[ ! -e $REQ ]'
check "purge: the planted link was not followed" '[ -f /root/victim/keep ]'
check "purge: spool untouched" '[ -f /var/spool/asterisk/lifecycle-seed.wav ]'
check "purge: module record gone" '[ ! -e $REC ] && [ ! -e /var/lib/tlania/modules/$P.purge ]'
check "purge: tlania-module-sync --check exits 0" 'tlania-module-sync --check'
finish
