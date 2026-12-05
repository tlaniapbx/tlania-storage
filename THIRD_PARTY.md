# Componentes de terceros

Código escrito por otros e incluido (vendorizado) en este repositorio. Cada componente conserva su
propia licencia; la autoridad es el archivo de licencia o la cabecera que se nombra aquí. Las
versiones y las licencias se leen de los propios archivos; «not stated» significa que el archivo
incluido no la declara.

| Componente | Versión | Licencia | Path |
|---|---|---|---|
| Facebox | 1.2 | MIT (cabecera de `jquery1.facebox.js`; `facebox.css` no lleva aviso y se cubre con el mismo componente) | `modules/storage/themes/default/js/jquery1.facebox.js`, `modules/storage/themes/default/css/facebox.css` |
| Imágenes de facebox | 1.3 (idénticas byte a byte a las del historial de github.com/defunkt/facebox) | MIT (`LICENSE` del origen y cabecera de `facebox.js`) | `modules/storage/images/{b,bl,br,tl,tr}.png`, `modules/storage/images/{closelabel,loading}.gif` |

## Notas

- **Imágenes:** los iconos de la interfaz y las capturas de la ayuda no llevan aviso por archivo; `REUSE.toml` registra su licencia según las decisiones de UL-058. Las imágenes de facebox son de terceros y llevan la licencia MIT de su origen (UL-058, `AUDIT-REPORT.md` 13.8 de tlania-distro).

## Verificación cruzada

El repositorio no tiene ningún archivo `LICENSE*` ni `COPYING*` aparte del `LICENSE` de la raíz.
