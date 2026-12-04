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
 * Ayuda en línea en español. El visor de ayuda del framework (help/frameRight.php) carga
 * help/<idioma>.hlp del módulo y, si no existe, help/en.hlp; con el idioma «es» el usuario debe
 * ver una ayuda completa en español. Para cada directorio help/ del repositorio se verifica:
 *   - que existe es.hlp;
 *   - que su texto visible (sin etiquetas, comentarios HTML ni marcadores Smarty) no contiene
 *     frases típicas de la ayuda en inglés ni los nombres de las marcas anteriores;
 *   - que no es un esbozo: tiene al menos la mitad de las palabras del texto de en.hlp;
 *   - que cada imagen que cita existe en images/ del módulo y no es una captura en inglés (hlp_*).
 *
 * Uso: php tests/help_es_test.php   (termina con 1 ante cualquier FAIL)
 */
error_reporting(E_ALL);

$top = dirname(__DIR__);
$fails = 0;
function check($name, $ok, $detail = '')
{
    global $fails;
    echo ($ok ? 'PASS' : 'FAIL').": $name".((!$ok && $detail !== '') ? " -- $detail" : '')."\n";
    if (!$ok) $fails++;
}

/* Texto que el usuario lee: sin comentarios HTML, marcadores Smarty ni etiquetas. */
function help_visible_text($html)
{
    $html = preg_replace('/<!--.*?-->/s', ' ', $html);
    $html = preg_replace('/\{[^{}]*\}/', ' ', $html);
    $html = preg_replace('/<[^>]*>/', ' ', $html);
    return html_entity_decode($html, ENT_QUOTES | ENT_HTML5, 'UTF-8');
}

function help_word_count($text)
{
    return count(preg_split('/[^\p{L}\p{N}]+/u', $text, -1, PREG_SPLIT_NO_EMPTY));
}

/* Palabras y frases frecuentes en la ayuda heredada en inglés, y nombres que no deben aparecer. */
$FORBIDDEN = array('click', 'the', 'this module', 'this option', 'figure', 'allows', 'you', 'your',
    'button', 'select', 'caller', 'which', 'will', 'here', 'Is' . 'sabel', 'Ela' . 'stix', 'Ela' . 'six');

$dirs = glob($top.'/{modules/*,*}/help', GLOB_BRACE | GLOB_ONLYDIR);
check('the repository has help directories', count($dirs) > 0);

foreach ($dirs as $dir) {
    $rel = substr($dir, strlen($top) + 1);
    $es = "$dir/es.hlp";
    if (!is_file($es)) {
        check("$rel/es.hlp exists", FALSE);
        continue;
    }
    $html = file_get_contents($es);
    $text = help_visible_text($html);

    $found = array();
    foreach ($FORBIDDEN as $w) {
        if (preg_match('/(?<![\p{L}\p{N}_])'.preg_quote($w, '/').'(?![\p{L}\p{N}_])/iu', $text))
            $found[] = $w;
    }
    check("$rel/es.hlp has no English help phrases nor previous brand names", count($found) == 0,
        implode(', ', $found));

    if (is_file("$dir/en.hlp")) {
        $nEs = help_word_count($text);
        $nEn = help_word_count(help_visible_text(file_get_contents("$dir/en.hlp")));
        check("$rel/es.hlp is a full translation", $nEs * 2 >= $nEn, "$nEs words vs $nEn in en.hlp");
    }

    preg_match_all('/<img[^>]*\bsrc="[^"]*\/images\/([^"]+)"/i', $html, $m);
    foreach ($m[1] as $img) {
        $path = dirname($dir).'/images/'.$img;
        check("$rel/es.hlp image $img exists", is_file($path));
        check("$rel/es.hlp image $img is not an English screenshot", !preg_match('/^(.*\/)?hlp_/', $img));
    }
}

echo ($fails == 0) ? "OK\n" : "$fails FAIL\n";
exit($fails == 0 ? 0 : 1);
