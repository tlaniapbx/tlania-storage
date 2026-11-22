```
  ___               _          _ 
 |_ _|___ ___  __ _| |__   ___| |
  | |/ __/ __|/ _` | '_ \ / _ \ |
  | |\__ \__ \ (_| | |_) |  __/ |
 |___|___/___/\__,_|_.__/ \___|_|
```

Tlania es una distribución y una interfaz gráfica de código abierto para sistemas de comunicaciones unificadas, basada en [Issabel](https://www.issabel.org/ "Sitio de Issabel").

Usa como núcleo el software de PBX de código abierto [Asterisk©](http://www.asterisk.org/ "Página de Asterisk").

Storage
----

Módulo de almacenamiento: lista los discos USB y tarjetas SD, los particiona y formatea (FAT o
EXT4) y monta uno de ellos como spool de Asterisk (`/var/spool/asterisk`), de modo que las
grabaciones y el correo de voz quedan en ese medio.

Modernización (rama `modernization`)
----

Este fork porta el módulo a **AlmaLinux 10 + PHP 8.5 (Remi) + Asterisk 24**, junto con los forks
`framework`, `firstboot`, `config_helpers`, `tlaniaPBX`, `pbx` y `system`. Funciona con
cualquier disco USB o tarjeta SD, no solo con el hardware de Tlania.

- **Empaquetado:** las unidades `storage.path` y `storage.service` van en `%{_unitdir}`, se
  habilitan con un preset y se manejan con las macros de systemd; el procesador de solicitudes
  queda en `/usr/libexec/tlania-storage/storage.sh` (nada en `/usr/local`). Dependencias de
  EL10: `parted`, `dosfstools`, `e2fsprogs`, `rsync`, `util-linux`, `systemd-udev` e
  `tlania-framework >= 5.0.0-7`. El RPM es dueño del directorio de solicitudes
  `/usr/share/tlania/storage` (`root:asterisk`, 0770) y solo de sus propios archivos.
- **PHP 8.5:** sin el operador de comillas invertidas ni cadenas de shell: `udevadm` e
  `tlania-helper` se ejecutan con `proc_open` y un arreglo de argumentos. La interfaz pedía
  `-list` al helper (ahora `-l`); el uso del disco sale de `disk_total_space()` /
  `disk_free_space()`.
- **Seguridad:** el nombre del dispositivo se valida con
  `^(sd[a-z]+[0-9]*|mmcblk[0-9]+(p[0-9]+)?)$` en la interfaz, en el procesador de solicitudes y
  en el helper de root. El helper solo actúa sobre discos USB o SD que no contienen el sistema
  (`/`, `/boot`, `/usr`, `/var`, `/home` ni swap), formatea solo con `vfat` o `ext4`, lee
  `blkid -o export` sin evaluarlo y reescribe `/etc/fstab` filtrando por el punto de montaje
  exacto, con respaldo en `/etc/fstab.tlania-storage.bak` y entradas `UUID=`. Antes de montar
  copia el spool actual con `rsync` (conserva dueños en ext4/xfs). Formatear, montar y desmontar
  exigen POST con token CSRF, y la salida se escapa. El archivo de error se escribe con un
  archivo nuevo renombrado en su lugar (nunca a través de un enlace simbólico).
- **Correcciones:** la primera partición de una tarjeta SD es `mmcblkNp1`; los montajes FAT
  conservan el uid/gid de `asterisk` tras reiniciar y, con SELinux activo, llevan la etiqueta del
  spool (`context=`, `asterisk_spool_t`) en lugar de `dosfs_t`.

**Pruebas:** `php tests/storage_test.php`, `bash tests/helper_test.sh` (helper y procesador de
solicitudes con comandos simulados en el `PATH`, sin tocar discos ni `/etc/fstab`) y
`bash tests/packaging_test.sh`.


Paquete Debian (rama `debian13`)
----

En Debian 13 el módulo se publica como el paquete `tlania-storage` (`all`, versión `4.0.0.8`,
que continúa la numeración del RPM 4.0.0-7). El directorio `debian/` vive junto al código
(formato `3.0 (native)`).

- **Menú:** el paquete instala `/usr/share/tlania/module_installer/tlania-storage/` (`menu.xml`,
  `module.conf`) y el activador de dpkg de `tlania-framework` añade el menú `storage` bajo
  `system`; al quitar el paquete se borra. El módulo no tiene bases de datos.
- **Unidades:** `dh_installsystemd` habilita e inicia `storage.path` en la instalación, la
  reinicia en cada actualización y la detiene y deshabilita al quitar el paquete (el archivo
  *preset* del RPM ya no existe). `storage.service` es estática: solo la inicia `storage.path`.
- **Peticiones:** `/usr/share/tlania/storage` (1770 `root:asterisk`) lo crea `tmpfiles.d`;
  `purge` lo borra sin seguir enlaces y nunca toca el *spool* montado en `/var/spool/asterisk`.
- **Dependencias:** `tlania-framework`, `tlania-config-helpers`, `tlania-system`, `parted`,
  `dosfstools`, `e2fsprogs`, `rsync`, `gawk` y `udev`.

Construcción e instalación (necesita los paquetes de Tlania de los que depende):

    sudo apt-get build-dep ./
    dpkg-buildpackage -us -uc -b
    sudo apt-get install ../tlania-storage_4.0.0.8_all.deb

**Pruebas de empaquetado:** `TLANIA_DEB_DIR=.. bash tests/packaging_test.sh` (campos de control,
contenido, unidades y scripts del mantenedor del `.deb`; el `postrm purge` se ejecuta sobre una
raíz falsa con un enlace plantado). `tests/deb_lifecycle_test.sh` recorre instalación,
actualización, retirada y purga; necesita systemd como PID 1 (contenedor
`tlania/base:deb13-clean`), por eso la CI lo salta.

License
----

GPLv2 or Later

>This program is free software; you can redistribute it and/or
>modify it under the terms of the GNU General Public License
>as published by the Free Software Foundation; either version 2
>of the License, or (at your option) any later version.

>This program is distributed in the hope that it will be useful,
>but WITHOUT ANY WARRANTY; without even the implied warranty of
>MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
>GNU General Public License for more details.

>You should have received a copy of the GNU General Public License
>along with this program; if not, write to the Free Software
>Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.

### jQuery 3 (noviembre 2026)

Requiere `tlania-framework >= 5.0.0-11` (jQuery 3.7.1, jQuery UI 1.14.2). facebox parchado para funcionar con jQuery 3.

Créditos y licencia
----

Tlania está basada en [Issabel](https://www.issabel.org/) y es software de código abierto. Este repositorio conserva las licencias y los avisos de copyright del software original (ver el archivo `LICENSE`, la etiqueta `License` del paquete y las cabeceras de cada archivo).

La modernización de esta versión (AlmaLinux 10, PHP 8.5, Asterisk 24 y MariaDB 11.8) fue realizada por **Evert Daniel Romero Garrido** ([taniapbx@gmail.com](mailto:taniapbx@gmail.com)).
