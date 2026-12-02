#!/bin/bash
# shellcheck disable=SC2016,SC2034,SC2317  # check() evalúa el texto de su condición (y las variables y funciones que nombra) más tarde, con eval
# .deb construido de tlania-storage: campos de control, contenido, unidades, modos y
# scripts de mantenedor leídos con dpkg-deb desde el propio paquete (sin analizar el spec), el postrm
# purge ejecutado sobre una raíz simulada (seguridad como root: no se sigue ningún enlace dentro del directorio de solicitudes),
# y luego las comprobaciones estáticas de las fuentes del módulo, el ayudante y las unidades.
# Paquetes: $TLANIA_DEB_DIR (exportado por .github/ci/deb13.sh). Falla, nunca omite, cuando no está definido.
#   TLANIA_DEB_DIR=<directorio con el .deb> bash tests/packaging_test.sh
set -u
top=$(cd "$(dirname "$0")/.." && pwd)
pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "PASS: $*"; }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else bad "$1"; fi; }
finish() { echo "tests: pass=$pass fail=$fail"; [ "$fail" -eq 0 ]; exit $?; }

P=tlania-storage
MOD=$top/modules/storage
UNITS=$top/setup/usr/lib/systemd/system
[ -n "${TLANIA_DEB_DIR:-}" ] || { bad "TLANIA_DEB_DIR names the directory of the built packages"; finish; }
ver=$(dpkg-parsechangelog -l "$top/debian/changelog" -S Version 2>/dev/null)
deb=$TLANIA_DEB_DIR/${P}_${ver}_all.deb
[ -f "$deb" ] || { bad "built package $(basename "$deb") in $TLANIA_DEB_DIR"; finish; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
dpkg-deb -c "$deb" | awk '{ print $1, $2, $6 }' | sed 's| \./| /|' > "$T/list"
dpkg-deb -e "$deb" "$T/ctl"
dpkg-deb -x "$deb" "$T/root"
has()   { awk '{ print $3 }' "$T/list" | grep -qx "$1"; }
mode()  { awk -v p="$1" '$3 == p { print $1 }' "$T/list"; }
field() { dpkg-deb -f "$deb" "$1"; }
inst=/usr/share/tlania/module_installer/$P

# --- campos de control ---
check "version continues the RPM line (4.0.0-7 -> 4.0.0.8 or later)" 'dpkg --compare-versions "$ver" ge 4.0.0.8'
check "changelog distribution trixie" '[ "$(dpkg-parsechangelog -l "$top/debian/changelog" -S Distribution)" = trixie ]'
check "source format 3.0 (native)" '[ "$(cat "$top/debian/source/format")" = "3.0 (native)" ]'
check "Architecture: all" '[ "$(field Architecture)" = all ]'
check "Section: admin" '[ "$(field Section)" = admin ]'
dep=$(field Depends)
for p in tlania-framework tlania-config-helpers tlania-system parted dosfstools e2fsprogs rsync gawk udev; do
    check "Depends names $p" 'tr "," "\n" <<< "$dep" | grep -qE "^ *$p( |\$)"'
done
check "no systemd-udev (not in Debian) and no coreutils/util-linux (essential)" \
    '! tr "," "\n" <<< "$dep" | grep -qE "^ *(systemd-udev|coreutils|util-linux)( |\$)"'
check "R3: no Provides/Replaces/Breaks/Conflicts" '[ -z "$(for f in Provides Replaces Breaks Conflicts; do field $f; done)" ]'
check "R3: no relation names issabel or elastix" '! { field Depends; field Recommends; field Suggests; } | grep -qiE "issabel|elastix"'

# --- contenido ---
check "ships the storage module" 'has /var/www/html/modules/storage/index.php'
check "installer directory without version: menu.xml and module.conf" 'has "$inst/menu.xml" && has "$inst/module.conf"'
mc=$T/root$inst/module.conf
check "module.conf: menu_remove=storage" 'grep -qx "menu_remove=storage" "$mc"'
check "module.conf: installer=none, no database" 'grep -qx "installer=none" "$mc" && grep -qx "db=" "$mc"'
check "root helper 0755" '[ "$(mode /usr/share/tlania/privileged/storage)" = -rwxr-xr-x ]'
check "request handler /usr/libexec/tlania-storage/storage.sh 0755" '[ "$(mode /usr/libexec/tlania-storage/storage.sh)" = -rwxr-xr-x ]'
check "units storage.path and storage.service in /usr/lib/systemd/system" \
    'has /usr/lib/systemd/system/storage.path && has /usr/lib/systemd/system/storage.service'
check "R8: no preset file" '! awk "{print \$3}" "$T/list" | grep -q "system-preset"'
check "request directory not in the archive (tmpfiles.d creates it)" '! has /usr/share/tlania/storage/'
check "tmpfiles.d: /usr/share/tlania/storage 1770 root:asterisk" \
    'grep -Eq "^d /usr/share/tlania/storage 1770 root asterisk" "$T/root/usr/lib/tmpfiles.d/$P.conf"'
check "R9: nothing under /usr/local, /tftpboot or /etc/init.d" '! awk "{print \$3}" "$T/list" | grep -qE "^/(usr/local|tftpboot|etc/init\.d)(/|$)"'
check "every file root:root in the archive (R7)" '! awk "\$2 != \"root/root\"" "$T/list" | grep -q .'
check "no world-writable file" '! awk "\$1 ~ /^-.......w/" "$T/list" | grep -q .'
check "module files are not executable" '! awk "\$1 ~ /^-..x/ && \$3 ~ /^\/var\/www\//" "$T/list" | grep -q .'
check "copyright: DEP-5 with the bundled Facebox" \
    'grep -q "^Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/" "$T/root/usr/share/doc/$P/copyright" && grep -q jquery1.facebox.js "$T/root/usr/share/doc/$P/copyright"'

# --- scripts de mantenedor ---
for s in postinst prerm postrm; do
    [ -f "$T/ctl/$s" ] || { bad "$s present"; continue; }
    check "$s: shellcheck -s sh clean" 'shellcheck -s sh "$T/ctl/$s"'
    check "$s: never runs the menu/DB tools (R5)" '! grep -qE "tlania-(menumerge|menuremove|dbprocess)|installer\.php" "$T/ctl/$s"'
done
check "postinst: enables storage.path (dh_installsystemd)" 'grep -q "deb-systemd-helper enable .storage.path" "$T/ctl/postinst"'
check "postinst: starts storage.path on install, restarts it on upgrade" \
    'grep -q "_dh_action=restart" "$T/ctl/postinst" && grep -q "_dh_action=start" "$T/ctl/postinst" && grep -q "deb-systemd-invoke \$_dh_action .storage.path" "$T/ctl/postinst"'
check "postinst: storage.service is never started by dpkg" '! grep -qE "deb-systemd-invoke .*storage.service" "$T/ctl/postinst"'
check "prerm: stops storage.path on remove" 'grep -qE "deb-systemd-invoke stop .*storage.path" "$T/ctl/prerm"'
check "postrm: disables storage.path on remove/purge" 'grep -q "deb-systemd-helper.*storage.path" "$T/ctl/postrm"'
check "no hand-written systemctl enable (R8)" '! grep -qE "systemctl (enable|preset)" "$T/ctl/postinst" "$T/ctl/postrm" "$T/ctl/prerm"'
check "postrm handles every case of \$1 (R4)" \
    'grep -q "remove|upgrade|failed-upgrade|abort-install|abort-upgrade|disappear)" "$T/ctl/postrm"'
check "postrm purge files the purge request and activates the trigger" \
    'grep -q "$P.purge" "$T/ctl/postrm" && grep -q "dpkg-trigger --no-await /usr/share/tlania/module_installer" "$T/ctl/postrm"'
check "postrm never names the spool" '! grep -q /var/spool/asterisk <(sed "/^#/d" "$T/ctl/postrm")'
# postrm purge sobre una raíz simulada: el directorio de solicitudes desaparece, un enlace plantado dentro por asterisk
# no se sigue (su destino sobrevive), el spool no se toca; remove/upgrade no cambian nada
fake() { # <action>
    local r=$T/fake-$1; mkdir -p "$r/usr/share/tlania/storage" "$r/var/lib/tlania/modules" "$r/victim" "$r/spool"
    : > "$r/victim/keep"; : > "$r/spool/recording.wav"; : > "$r/usr/share/tlania/storage/mount"
    ln -s "$r/victim" "$r/usr/share/tlania/storage/evil"
    sed -n '1,/^#DEBHELPER#/p' "$T/ctl/postrm" | sed -e "s|/usr/share/tlania/storage|$r/usr/share/tlania/storage|g" \
        -e "s|/var/lib/tlania/modules|$r/var/lib/tlania/modules|g" -e 's|command -v dpkg-trigger|false|' > "$r/postrm"
    sh "$r/postrm" "$1" || echo error
    echo "dir=$([ -e "$r/usr/share/tlania/storage" ] && echo kept || echo gone)" \
        "victim=$([ -f "$r/victim/keep" ] && echo kept || echo gone)" \
        "spool=$([ -f "$r/spool/recording.wav" ] && echo kept || echo gone)" \
        "request=$([ -f "$r/var/lib/tlania/modules/$P.purge" ] && echo yes || echo no)"
}
check "postrm purge: request directory deleted, planted link not followed, spool untouched" \
    '[ "$(fake purge)" = "dir=gone victim=kept spool=kept request=yes" ]'
for a in remove upgrade; do
    check "postrm $a: nothing deleted" '[ "$(fake $a)" = "dir=kept victim=kept spool=kept request=no" ]'
done

# --- units ---
check "storage.service: runs the libexec handler" 'grep -Fxq "ExecStart=/usr/libexec/tlania-storage/storage.sh" "$UNITS/storage.service"'
check "storage.service: no shell wrapper" '! grep -q "/bin/sh -c" "$UNITS/storage.service"'
check "storage.service: static (no [Install], started by storage.path)" '! grep -q "^\[Install\]" "$UNITS/storage.service"'
check "storage.path: watches the request directory" 'grep -Fxq "PathChanged=/usr/share/tlania/storage/" "$UNITS/storage.path"'
check "storage.path: WantedBy=multi-user.target" 'grep -Fxq "WantedBy=multi-user.target" "$UNITS/storage.path"'

# --- menu.xml ---
check "menu.xml: well-formed" 'php -r "exit(simplexml_load_file(\$argv[1]) === false ? 1 : 0);" "$top/menu.xml"'

# --- shell scripts ---
for f in "$top/setup/usr/share/tlania/privileged/storage" "$top/setup/usr/libexec/tlania-storage/storage.sh"; do
    n=${f#"$top"/}
    check "bash -n $n" 'bash -n "$f"'
    check "$n: no eval" '! grep -Eq "(^|[^a-z_])eval[[:space:]]" "$f"'
    check "$n: no sed -i" '! grep -Eq "sed[[:space:]]+-i" "$f"'
    check "$n: no chown user.group syntax" '! grep -Eq "chown[[:space:]]+(-R[[:space:]]+)?asterisk\.asterisk" "$f"'
done

# --- fuentes de los módulos ---
check "module: no shell execution (exec, system, passthru, shell_exec, popen)" \
    '! grep -rEq "(^|[^a-zA-Z_>:])(exec|system|passthru|shell_exec|popen)[[:space:]]*\(" --include=*.php "$MOD"'
check "module: no -list helper option" '! grep -rq -- -list --include=*.php "$MOD"'
while IFS= read -r f; do
    check "php -l ${f#"$top"/}" 'php -l "$f"'
done < <(find "$MOD" "$top/tests" \( -name '*.php' -o -name '*.lang' \) 2>/dev/null | sort)
if command -v node >/dev/null 2>&1; then
    check "node --check jquery2.javascript.js" 'node --check "$MOD/themes/default/js/jquery2.javascript.js"'
fi
finish
