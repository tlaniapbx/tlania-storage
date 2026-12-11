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
# TXT-003: el icono de cierre de Facebox debe llevar el título en español ("Cerrar"), no "close".
set -u
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
JS=$REPO/modules/storage/themes/default/js/jquery1.facebox.js
fails=0
if grep -q 'class="close_image"' "$JS" && grep 'class="close_image"' "$JS" | grep -q 'title="Cerrar"'; then echo 'PASS: close icon title is Cerrar'; else echo 'FAIL: close icon title is Cerrar'; fails=1; fi
if grep -q 'title="close"' "$JS"; then echo 'FAIL: English title removed'; fails=1; else echo 'PASS: English title removed'; fi
# El aviso MIT original debe seguir en el archivo (se modifica una cadena, no el aviso).
if grep -q 'Licensed under the MIT' "$JS" && grep -q 'Chris Wanstrath' "$JS"; then echo 'PASS: upstream MIT notice kept'; else echo 'FAIL: upstream MIT notice kept'; fails=1; fi
exit $fails
