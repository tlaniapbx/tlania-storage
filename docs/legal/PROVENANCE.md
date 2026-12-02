# Procedencia - tlania-storage

Este documento no constituye asesoría legal. Registra de dónde proviene `tlania-storage` para poder
rastrear la cadena de licencias. Los valores desconocidos se escriben `NOASSERTION`; ninguno se
supone.

| Dato | Valor | Evidencia |
|---|---|---|
| Repositorio de Tlania | https://github.com/tlaniapbx/tlania-storage.git | `git remote -v` |
| Proyecto original (upstream) | IssabelFoundation/storage (https://github.com/IssabelFoundation/storage) | `docs/legal/PROVENANCE.md` de tlania-distro, sección 2. El clon no tiene remoto upstream, por lo que el vínculo no se puede comprobar sin conexión; NOASSERTION más allá de ese registro |
| Rama del upstream | NOASSERTION | No se puede obtener sin conexión |
| Commit del punto de bifurcación | NOASSERTION | No se puede obtener sin conexión; el historial se reescribió una vez (filter-repo), por lo que las fechas son orientativas |
| Primer commit local | 2018-12-01 (52 commits en este clon) | `git log --reverse` |
| Licencia original (por evidencia) | Por el texto de las cabeceras: aviso de Elastix/Issabel «subject to the General Public License (GPL) Version 2» (6 archivos, que se leen como GPL-2.0-only); los demás archivos no llevan ninguna declaración | Cabeceras de los archivos; `REUSE.toml` |
| Archivo `LICENSE` del repositorio | GPL versión 3 (29 de junio de 2007), conservado sin cambios | `LICENSE` |

## Cambios de Tlania

Empaquetado de Debian 13 (`debian/`), CI (`.github/`), pruebas de regresión (`tests/`), el cambio de nombre mecánico de Issabel a Tlania, traducciones al español de las páginas de los módulos y correcciones de errores, realizados por
Evert Daniel Romero Garrido <tlaniapbx@gmail.com>; los archivos modificados llevan un bloque `Modifications Copyright (C) 2026`. Los avisos originales se conservan.

## Notas

La cadena de origen es Elastix (PaloSanto Solutions S.A.), luego Issabel y luego Tlania PBX. Las
licencias sin determinar se registran en `reports/license-audit/unresolved-licenses.csv` del
repositorio [tlania-distro](https://github.com/tlaniapbx/tlania-distro); los archivos asignados a
`LicenseRef-Tlania-Unresolved` en `REUSE.toml` forman parte de ese registro. Evidencia y puntos
abiertos: `COPYRIGHT.md`, `REUSE.toml`, `NOTICE` y `THIRD_PARTY.md`.
