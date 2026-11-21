%define modname storage

Summary: Tlania Storage
Name: tlania-storage
Version: 4.0.0
Release: 7
License: GPL-2.0-only AND GPL-3.0-or-later
Group:   Applications/System
Source0: tlania-%{modname}-%{version}.tar.gz
BuildArch: noarch

BuildRequires: systemd-rpm-macros

# %%post: tlania-menumerge; %%preun: tlania-menuremove
Requires(post): tlania-framework >= 5.0.0-11
Requires(preun): tlania-framework >= 5.0.0-11
# tlania-helper (sudo), framework PHP 8.5, Smarty 5
Requires: tlania-framework >= 5.0.0-11
# padre del menú "system"
Requires: tlania-system
# helper de root: lsblk, blkid, findmnt, wipefs, mount (util-linux), parted,
# mkfs.vfat (dosfstools), mkfs.ext4 (e2fsprogs), rsync, awk, udevadm
Requires: util-linux
Requires: parted
Requires: dosfstools
Requires: e2fsprogs
Requires: rsync
Requires: gawk
Requires: coreutils
Requires: systemd
Requires: systemd-udev
%{?systemd_requires}
# D5: upgrade path from the package of the old name (same version line)
Obsoletes: issabel-storage < 4.0.0-7
Provides: issabel-storage = %{version}-%{release}

%description
Tlania Storage: formats USB disks and SD cards and mounts one of them as
the Asterisk spool (/var/spool/asterisk), so recordings and voicemail are
stored on it.

%prep
%setup -n %{name}-%{version}

%install
rm -rf %{buildroot}

# Módulo web
mkdir -p %{buildroot}/var/www/html/modules/
mv modules/storage %{buildroot}/var/www/html/modules/

# Helper de root (tlania-helper storage ...), manejador de solicitudes y sus unidades
install -D -m 0755 setup/usr/share/tlania/privileged/storage %{buildroot}%{_datadir}/tlania/privileged/storage
install -D -m 0755 setup/usr/libexec/tlania-storage/storage.sh %{buildroot}%{_libexecdir}/tlania-storage/storage.sh
install -D -m 0644 setup/usr/lib/systemd/system/storage.path %{buildroot}%{_unitdir}/storage.path
install -D -m 0644 setup/usr/lib/systemd/system/storage.service %{buildroot}%{_unitdir}/storage.service
install -D -m 0644 setup/usr/lib/systemd/system-preset/90-tlania-storage.preset %{buildroot}%{_presetdir}/90-tlania-storage.preset

# Solicitudes de montaje/desmontaje escritas por el servidor web (usuario asterisk)
mkdir -p %{buildroot}%{_datadir}/tlania/storage

# Datos que necesita el scriptlet %%post (menu.xml)
mkdir -p    %{buildroot}/usr/share/tlania/module_installer/%{name}-%{version}-%{release}/
mv menu.xml %{buildroot}/usr/share/tlania/module_installer/%{name}-%{version}-%{release}/

%post
pathModule="/usr/share/tlania/module_installer/%{name}-%{version}-%{release}"

# Agregar el módulo a los menús de Tlania.
tlania-menumerge "$pathModule/menu.xml"

# Habilitado mediante 90-tlania-storage.preset; iniciado en la primera instalación.
%systemd_post storage.path storage.service
if [ $1 -eq 1 ] && [ -d /run/systemd/system ]; then
    systemctl start storage.path >/dev/null 2>&1 || :
fi

%preun
if [ $1 -eq 0 ] ; then # Validation for desinstall this rpm
  echo "Delete Storage menus"
  tlania-menuremove "%{modname}"
fi
%systemd_preun storage.path storage.service

%postun
%systemd_postun storage.path storage.service

%files
%defattr(-, root, root, -)
%license LICENSE
%doc README.md
/var/www/html/modules/storage
%attr(0755, root, root) %{_datadir}/tlania/privileged/storage
%dir %{_libexecdir}/tlania-storage
%attr(0755, root, root) %{_libexecdir}/tlania-storage/storage.sh
%{_unitdir}/storage.path
%{_unitdir}/storage.service
%{_presetdir}/90-tlania-storage.preset
%dir %attr(1770, root, asterisk) %{_datadir}/tlania/storage
/usr/share/tlania/module_installer/%{name}-%{version}-%{release}

%changelog
* Sat Nov 21 2026 Evert Daniel Romero Garrido <taniapbx@gmail.com> - 4.0.0-7
- Renamed from issabel-storage; part of Tlania 0.1.0 alpha.

* Sat Nov 21 2026 Evert Daniel Romero Garrido <taniapbx@gmail.com> - 4.0.0-6
- License tag in SPDX form (GPL-2.0-only AND GPL-3.0-or-later), matching the license texts and source headers.

* Thu Nov 19 2026 Evert Daniel Romero Garrido <taniapbx@gmail.com> - 4.0.0-5
- FAT spool mounts get the SELinux label of the spool (context=), not dosfs_t.

* Wed Nov 18 2026 Evert Daniel Romero Garrido <taniapbx@gmail.com> - 4.0.0-4
- jQuery 3: facebox patched for jQuery 3.
- Requires issabel-framework >= 5.0.0-11 (jQuery 3.7.1, jQuery UI 1.14.2).

* Mon Nov 16 2026 Evert Daniel Romero Garrido <taniapbx@gmail.com> - 4.0.0-3
- Request directory 1770 (sticky): the root request handler's error file
  cannot be redirected through asterisk-planted symlinks; requests read
  without following links or blocking on FIFOs.

* Mon Nov 16 2026 Evert Daniel Romero Garrido <taniapbx@gmail.com> - 4.0.0-2
- Port to AlmaLinux 10 and PHP 8.5: units in %%{_unitdir} enabled through
  a preset and handled with the systemd scriptlet macros, request handler
  in %%{_libexecdir}, EL10 requirements (parted, dosfstools, e2fsprogs,
  rsync, util-linux, systemd-udev), %%files owns only the package's files
  and the request directory (root:asterisk 1770).
- Security: device names allowlisted (sdX[N], mmcblkN[pM]) in the web
  module, the request handler and the root helper; commands run with
  argument vectors (proc_open, no shell, no backticks); only USB/SD disks
  that do not hold the system are touched; blkid output parsed, never
  evaluated; /etc/fstab rewritten by exact mount point field with a
  backup and UUID= entries (no sed with the device name); error report
  written through a fresh file; CSRF token on format, mount and unmount
  (POST only); escaped output.
- Fixes: the web module asked the helper for "-list" (now "-l"); the
  first partition of an SD card is mmcblkNp1; vfat mounts keep the
  asterisk uid/gid after a reboot.
