#!/bin/bash
# Comprobaciones estáticas de empaquetado y fuentes de tlania-storage en EL10 (AlmaLinux 10,
# dnf, systemd, PHP 8.5).
# Uso: bash tests/packaging_test.sh   (desde cualquier lugar; termina con 1 ante cualquier FAIL)
#        STORAGE_REPO=<otra copia> bash tests/packaging_test.sh
set -u

REPO=${STORAGE_REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
SPEC=$REPO/tlania-storage.spec
MOD=$REPO/modules/storage
UNITS=$REPO/setup/usr/lib/systemd/system

fails=0
pass() { echo "PASS: $*"; }
fail() { echo "FAIL: $*"; fails=$((fails + 1)); }
# check "description" command...: PASS cuando el comando tiene éxito
check() { local d=$1; shift; if "$@" >/dev/null 2>&1; then pass "$d"; else fail "$d"; fi; }
# refute "description" command...: PASS cuando el comando falla (patrón ausente)
refute() { local d=$1; shift; if "$@" >/dev/null 2>&1; then fail "$d"; else pass "$d"; fi; }

# Spec sin %changelog (el historial puede mencionar cosas eliminadas).
BODY=$(sed '/^%changelog/,$d' "$SPEC")
# Solo scriptlets (%pre, %post, %preun, %postun), hasta %files.
SCRIPTS=$(sed -n '/^%\(pre\|post\|preun\|postun\)\b/,/^%files/p' "$SPEC")
# Solo la sección %files.
FILES=$(sed -n '/^%files/,/^%changelog/p' "$SPEC")

# --- spec: dependencias ---
for p in parted dosfstools e2fsprogs rsync util-linux systemd; do
    check "spec: requires $p" grep -Eq "^Requires:[[:space:]]*$p([[:space:]]|$)" <<<"$BODY"
done
check "spec: requires systemd-udev (udevadm)" grep -Eq '^Requires:[[:space:]]*systemd-udev' <<<"$BODY"
check "spec: requires tlania-framework >= 5.0.0-11" \
    grep -Eq '^Requires:[[:space:]]*tlania-framework[[:space:]]*>=[[:space:]]*5\.0\.0-11' <<<"$BODY"
check "spec: %post requires tlania-framework (menumerge)" grep -Eq '^Requires\(post\):[[:space:]]*tlania-framework' <<<"$BODY"
check "spec: systemd-rpm-macros at build time" grep -Eq '^BuildRequires:[[:space:]]*systemd-rpm-macros' <<<"$BODY"
check "spec: systemd scriptlet requirements" grep -Fq '%{?systemd_requires}' <<<"$BODY"
refute "spec: no file requires on /bin or /sbin paths" \
    grep -Eq '^(Requires|Requires\([a-z,]+\)):[[:space:]]*/(s?bin)/' <<<"$BODY"
refute "spec: no BuildRoot tag" grep -Eq '^BuildRoot:' <<<"$BODY"

# --- spec: scriptlets ---
refute "spec: no /tmp/ paths" grep -q '/tmp/' <<<"$BODY"
refute "spec: no /tmp/new_module" grep -q 'new_module' <<<"$BODY"
refute "spec: no installer.php run as root" grep -q 'installer\.php' <<<"$SCRIPTS"
refute "spec: no backtick command substitution in scriptlets" grep -q '`' <<<"$SCRIPTS"
refute "spec: no unescaped rpm query tags in scriptlets" grep -Eq "[^%]%\{(VERSION|RELEASE|NAME)\}" <<<"$SCRIPTS"
refute "spec: no chkconfig, service or init.d" grep -Eq 'chkconfig|/sbin/service|init\.d' <<<"$BODY"
refute "spec: no raw systemctl enable/disable/stop in scriptlets" grep -Eq 'systemctl[[:space:]]+(enable|disable|stop)' <<<"$SCRIPTS"
check "spec: %systemd_post for the units" grep -Eq '^%systemd_post storage\.path storage\.service$' <<<"$SCRIPTS"
check "spec: %systemd_preun for the units" grep -Eq '^%systemd_preun storage\.path storage\.service$' <<<"$SCRIPTS"
check "spec: %systemd_postun for the units" grep -Eq '^%systemd_postun(_with_restart)? storage\.path storage\.service$' <<<"$SCRIPTS"
check "spec: %post runs tlania-menumerge on menu.xml" grep -Eq 'tlania-menumerge "\$pathModule/menu.xml"' <<<"$SCRIPTS"
check "spec: %preun removes the menus only on erase" grep -Eq 'tlania-menuremove "%\{modname\}"' <<<"$SCRIPTS"
check "spec: Release 7" grep -Eq '^Release:[[:space:]]*7$' "$SPEC"
# D5: the package continues the version line of its old name, which it obsoletes below
# this Version-Release and provides (a dnf upgrade replaces the old package).
VR="$(sed -n 's/^Version:[[:space:]]*//p' "$SPEC")-$(sed -n 's/^Release:[[:space:]]*//p' "$SPEC")"
SUFFIX=$(sed -n 's/^Name:[[:space:]]*tlania-//p' "$SPEC")
OLDNAME=$(sed -n "s/^Obsoletes:[[:space:]]*\([a-z]*-$SUFFIX\)[[:space:]]*<[[:space:]]*$VR\$/\1/p" "$SPEC")
check "spec: Obsoletes <old>-$SUFFIX < $VR" test -n "$OLDNAME" -a "$OLDNAME" != "tlania-$SUFFIX"
check "spec: Provides $OLDNAME = %{version}-%{release}" grep -qx "Provides: $OLDNAME = %{version}-%{release}" "$SPEC"
check "spec: changelog entry for 4.0.0-2" grep -Eq '^\* .* - 4\.0\.0-2$' "$SPEC"

# --- spec: %files ---
refute "%files: no /etc/systemd/system units" grep -q '/etc/systemd/system' <<<"$BODY"
refute "%files: nothing in /usr/local" grep -q '/usr/local' <<<"$BODY"
refute "%files: does not claim /var/www/html/modules/storage/*" grep -Eq 'modules/storage/\*' <<<"$FILES"
refute "%files: no module_installer/* glob" grep -Eq 'module_installer/\*' <<<"$FILES"
check "%files: path unit in %{_unitdir}" grep -Fxq '%{_unitdir}/storage.path' <<<"$FILES"
check "%files: service unit in %{_unitdir}" grep -Fxq '%{_unitdir}/storage.service' <<<"$FILES"
check "%files: preset enabling storage.path" grep -Fxq '%{_presetdir}/90-tlania-storage.preset' <<<"$FILES"
check "%files: owns the web module" grep -Fxq '/var/www/html/modules/storage' <<<"$FILES"
check "%files: root helper 0755 root" grep -Fxq '%attr(0755, root, root) %{_datadir}/tlania/privileged/storage' <<<"$FILES"
check "%files: request directory owned by the package, writable by asterisk" \
    grep -Fxq '%dir %attr(1770, root, asterisk) %{_datadir}/tlania/storage' <<<"$FILES"
check "%files: owns its module_installer directory only" \
    grep -Fxq '/usr/share/tlania/module_installer/%{name}-%{version}-%{release}' <<<"$FILES"
check "preset: enables storage.path" grep -Fxq 'enable storage.path' "$REPO/setup/usr/lib/systemd/system-preset/90-tlania-storage.preset"

# --- units ---
check "storage.service: runs the libexec handler" \
    grep -Fxq 'ExecStart=/usr/libexec/tlania-storage/storage.sh' "$UNITS/storage.service"
refute "storage.service: no shell wrapper" grep -q '/bin/sh -c' "$UNITS/storage.service"
check "storage.path: watches the request directory" grep -Fxq 'PathChanged=/usr/share/tlania/storage/' "$UNITS/storage.path"

# --- menu.xml ---
check "menu.xml: well-formed" php -r 'exit(simplexml_load_file($argv[1]) === false ? 1 : 0);' "$REPO/menu.xml"

# --- scripts de shell ---
for f in "$REPO/setup/usr/share/tlania/privileged/storage" "$REPO/setup/usr/libexec/tlania-storage/storage.sh"; do
    check "bash -n ${f#"$REPO"/}" bash -n "$f"
    refute "${f#"$REPO"/}: no eval" grep -Eq '(^|[^a-z_])eval[[:space:]]' "$f"
    refute "${f#"$REPO"/}: no sed -i" grep -Eq 'sed[[:space:]]+-i' "$f"
    refute "${f#"$REPO"/}: no chown user.group syntax" grep -Eq 'chown[[:space:]]+(-R[[:space:]]+)?asterisk\.asterisk' "$f"
done

# --- fuentes del módulo ---
refute "module: no shell execution (exec, system, passthru, shell_exec, popen)" \
    grep -rEq '(^|[^a-zA-Z_>:])(exec|system|passthru|shell_exec|popen)[[:space:]]*\(' --include=*.php "$MOD"
refute "module: no -list helper option" grep -rq -- '-list' --include=*.php "$MOD"
for f in $(find "$MOD" "$REPO/tests" -name '*.php' -o -name '*.lang' 2>/dev/null); do
    check "php -l ${f#"$REPO"/}" php -l "$f"
done
if command -v node >/dev/null 2>&1; then
    check "node --check jquery2.javascript.js" node --check "$MOD/themes/default/js/jquery2.javascript.js"
fi

if [ "$fails" -eq 0 ]; then echo "ALL PASS"; else echo "$fails FAILED"; fi
[ "$fails" -eq 0 ]
