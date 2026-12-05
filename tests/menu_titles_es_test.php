<?php
/*
 * Tlania PBX
 * Open Source IP Telephony and Unified Communications
 * https://github.com/tlaniapbx
 * Based on Issabel 5
 *
 * Copyright (C) 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * SPDX-FileCopyrightText: 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-or-later
 */
/*
 * El título del menú «Storage» se muestra en español: el menú traduce la descripción de menu.xml con el
 * langmenu/es.lang del módulo (la base de menús conserva la descripción en inglés, así que las instalaciones
 * existentes también quedan traducidas).
 *
 * Uso: php tests/menu_titles_es_test.php   (termina con 1 ante cualquier FAIL)
 */
error_reporting(E_ALL);
$root = dirname(__DIR__);
$fail = 0;
function check($cond, $msg) {
    global $fail;
    echo ($cond ? 'PASS: ' : 'FAIL: ') . $msg . "\n";
    if (!$cond) { $fail = 1; }
}

$menu = file_get_contents("$root/menu.xml");
check(preg_match('/menuid="storage"\s+desc="([^"]*)"/', $menu, $m) === 1, 'menu.xml declara el menú storage');
$desc = isset($m[1]) ? $m[1] : '';

$arrLangMenu = array();
$f = "$root/modules/storage/langmenu/es.lang";
if (is_file($f)) { include $f; }
check(isset($arrLangMenu[$desc]) && $arrLangMenu[$desc] === 'Almacenamiento', 'langmenu/es.lang traduce el título del menú a «Almacenamiento»');

exit($fail);
