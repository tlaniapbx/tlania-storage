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
 * Prueba de regresión del port del módulo storage a PHP 8.5 y EL10.
 *
 * Cubre:
 *  - nombres de dispositivo: solo sdX[N] y mmcblkN[pM] (anclados, sin salto de línea
 *    final); sistemas de archivos para format: vfat y ext4.
 *  - vectores de argumentos para el helper de root ("-l", no "-list") y udevadm;
 *    comandos ejecutados mediante proc_open sin shell.
 *  - CSRF: token de sesión, solo POST.
 *  - storageDoAction(): los dispositivos hostiles nunca llegan a un comando, los dispositivos
 *    que no son USB/SD se rechazan, format ejecuta el argv exacto del helper, las peticiones mount/umount
 *    se escriben atómicamente solo con el nombre del dispositivo.
 *  - análisis de la lista de dispositivos del helper.
 *  - fuentes: sin operador de comillas invertidas, sin funciones de ejecución de shell.
 *
 * Uso: php tests/storage_test.php
 *        STORAGE_REPO=<otra copia> php tests/storage_test.php
 * Imprime una línea PASS/FAIL por aserción; termina con 1 cuando alguna aserción falla.
 * Los archivos temporales viven en un directorio nuevo bajo el directorio temporal del sistema y se
 * eliminan al salir.
 */

error_reporting(E_ALL);
$php_messages = array();
set_error_handler(function ($errno, $errstr, $errfile, $errline) {
    if (!(error_reporting() & $errno)) return true;
    $GLOBALS['php_messages'][] = "$errstr at ".basename($errfile).":$errline";
    return true;
});

$repo = getenv('STORAGE_REPO') ? rtrim(getenv('STORAGE_REPO'), '/') : dirname(__DIR__);
$module = "$repo/modules/storage";
$lib = "$module/libs/storage.lib.php";

$failures = 0;
function check($name, $ok, $detail = '')
{
    global $failures;
    echo ($ok ? 'PASS' : 'FAIL').": $name".((!$ok && $detail !== '') ? "\n  $detail" : '')."\n";
    if (!$ok) $failures++;
}

/* Ejecuta un grupo de verificaciones; un error no capturado hace fallar el grupo, no la ejecución. */
function section($name, callable $fn)
{
    $GLOBALS['php_messages'] = array();
    try {
        $fn();
    } catch (Throwable $e) {
        check("$name: checks ran without errors", FALSE,
            get_class($e).': '.$e->getMessage().' at '.basename($e->getFile()).':'.$e->getLine());
    }
    check("$name: no PHP warnings, notices or deprecations", count($GLOBALS['php_messages']) == 0,
        implode("\n  ", $GLOBALS['php_messages']));
}

$scratch = sys_get_temp_dir().'/storage_test_'.bin2hex(random_bytes(6));
mkdir($scratch, 0700);
register_shutdown_function(function () use ($scratch) {
    foreach (glob("$scratch/{,.}*", GLOB_BRACE) as $f) if (is_file($f)) unlink($f);
    @rmdir($scratch);
});

/* Comprobaciones de fuentes de index.php (y de la biblioteca cuando está presente). */
function scan_sources(array $files)
{
    foreach ($files as $f) {
        $src = file_get_contents($f);
        $backtick = FALSE;
        $shell = array();
        $tokens = token_get_all($src);
        foreach ($tokens as $i => $t) {
            if ($t === '`') $backtick = TRUE;
            if (is_array($t) && $t[0] == T_STRING
                && in_array(strtolower($t[1]), array('exec', 'shell_exec', 'system', 'passthru', 'popen'))) {
                $j = $i + 1;
                while (isset($tokens[$j]) && is_array($tokens[$j]) && $tokens[$j][0] == T_WHITESPACE) $j++;
                if (isset($tokens[$j]) && $tokens[$j] === '(') $shell[] = $t[1];
            }
        }
        check(basename($f).': no backtick operator', !$backtick);
        check(basename($f).': no shell execution functions', count($shell) == 0, implode(', ', $shell));
        check(basename($f).': no "-list" helper option', strpos($src, '-list') === FALSE);
    }
}

scan_sources(is_file($lib) ? array("$module/index.php", $lib) : array("$module/index.php"));
check('index.php uses the module library', strpos(file_get_contents("$module/index.php"), 'libs/storage.lib.php') !== FALSE);

check('module library exists (libs/storage.lib.php)', is_file($lib));
if (!is_file($lib)) {
    echo "$failures FAILED\n";
    exit(1);
}
require_once $lib;

/* Ejecutor simulado: registra cada argv y responde desde una tabla indexada por argv[0]. */
$calls = array();
$answers = array();
$fakeRunner = function (array $argv) use (&$calls, &$answers) {
    $calls[] = $argv;
    return isset($answers[$argv[0]]) ? $answers[$argv[0]] : array(0, '', '');
};
$USB = "DEVNAME=/dev/sdb\nID_BUS=usb\nID_PATH_TAG=pci-0000_00_14_0-usb-0_1_1_0-scsi-0_0_0_0\n";
$SATA = "DEVNAME=/dev/sda\nID_BUS=ata\nID_PATH_TAG=pci-0000_00_17_0-ata-1_0\n";

$hostile = array("sda\n", "sda;id", 'sda$(id)', 'sda`id`', '../sda', 'sda ', ' sda', '-rf',
    'nvme0n1', 'mmcblk1boot0', 'mmcblk0rpmb', 'SDA', 'sd1', 'mmcblk', 'mmcblk0p', 'sda/1', '', 'vda');

section('device validation', function () use ($hostile) {
    foreach (array('sda', 'sdb1', 'sdaa12', 'mmcblk0', 'mmcblk0p1', 'mmcblk12p3') as $d)
        check("valid device: $d", storageValidDevice($d));
    foreach ($hostile as $d)
        check('invalid device: '.json_encode($d), !storageValidDevice($d));
    check('invalid device: array', !storageValidDevice(array('sda')));
    check('invalid device: NULL', !storageValidDevice(NULL));
    check('format vfat accepted', storageValidFormat('vfat'));
    check('format ext4 accepted', storageValidFormat('ext4'));
    foreach (array('ntfs', 'ext4;id', 'EXT4', "vfat\n", '') as $f)
        check('format refused: '.json_encode($f), !storageValidFormat($f));
});

section('argument vectors', function () use ($hostile) {
    check('list asks the helper for -l', storageHelperArgv('list') === array('/usr/bin/tlania-helper', 'storage', '-l'));
    check('format argv', storageHelperArgv('format', 'sdb', 'ext4')
        === array('/usr/bin/tlania-helper', 'storage', '-a', 'format', '-d', 'sdb', '-f', 'ext4'));
    check('mount argv', storageHelperArgv('mount', 'mmcblk0p1')
        === array('/usr/bin/tlania-helper', 'storage', '-a', 'mount', '-d', 'mmcblk0p1'));
    check('umount argv', storageHelperArgv('umount', 'sdb1')
        === array('/usr/bin/tlania-helper', 'storage', '-a', 'umount', '-d', 'sdb1'));
    check('format with unknown filesystem refused', is_null(storageHelperArgv('format', 'sdb', 'ntfs')));
    check('unknown action refused', is_null(storageHelperArgv('wipe', 'sdb')));
    foreach ($hostile as $d) {
        check('helper argv refused for '.json_encode($d), is_null(storageHelperArgv('format', $d, 'vfat')));
        check('udevadm argv refused for '.json_encode($d), is_null(storageUdevArgv($d)));
    }
    check('udevadm argv', storageUdevArgv('sdb') === array('/usr/bin/udevadm', 'info', '--query=property', '--name=/dev/sdb'));
});

section('commands run without a shell', function () {
    list($rc, $out) = storageRun(array(PHP_BINARY, '-r', 'echo $argv[1];', 'a;b $(id) `id` | x'));
    check('argument reaches the program unchanged', $rc == 0 && $out === 'a;b $(id) `id` | x', "rc=$rc out=".json_encode($out));
    list($rc) = storageRun(array(PHP_BINARY, '-r', 'exit(3);'));
    check('exit code reported', $rc == 3, "rc=$rc");
});

section('removable detection', function () use ($USB, $SATA) {
    check('USB disk accepted', storageIsRemovableProps($USB));
    check('SATA disk refused', !storageIsRemovableProps($SATA));
    check('SD card (ID_PATH_TAG _sd) accepted', storageIsRemovableProps("ID_PATH_TAG=platform-fe320000_sdhci\n"));
    check('SD card (ID_DRIVE_FLASH_SD) accepted', storageIsRemovableProps("ID_DRIVE_FLASH_SD=1\n"));
    check('ID_BUS=usbx refused', !storageIsRemovableProps("ID_BUS=usbx\n"));
});

section('CSRF', function () {
    $_SESSION = array();
    $_SERVER['REQUEST_METHOD'] = 'POST';
    $_POST = array('targetaction' => 'format');
    check('no session token: refused', !storageCsrfRequestValid());
    $t = storageCsrfToken();
    check('token is 64 hex chars', preg_match('/^[0-9a-f]{64}$/D', $t) === 1);
    check('token stable within the session', storageCsrfToken() === $t);
    check('hidden input carries the token', strpos(storageCsrfInput(), "name='storage_csrf' value='$t'") !== FALSE);
    $_POST['storage_csrf'] = 'x'.substr($t, 1);
    check('wrong token refused', !storageCsrfRequestValid());
    $_POST['storage_csrf'] = array($t);
    check('array token refused', !storageCsrfRequestValid());
    $_POST['storage_csrf'] = $t;
    check('POST with the token accepted', storageCsrfRequestValid());
    $_SERVER['REQUEST_METHOD'] = 'GET';
    check('GET with the token refused', !storageCsrfRequestValid());
    $_SERVER['REQUEST_METHOD'] = 'POST';
    $_SESSION = array();
    check('token without session refused', !storageCsrfRequestValid());
    check('action format', storageRequestedAction(array('targetaction' => 'format')) === 'format');
    check('action unmount maps to umount', storageRequestedAction(array('targetaction' => 'unmount')) === 'umount');
    check('unknown action is a listing', is_null(storageRequestedAction(array('targetaction' => 'rm'))));
    check('no action is a listing', is_null(storageRequestedAction(array())));
});

section('actions', function () use ($hostile, $fakeRunner, &$calls, &$answers, $USB, $SATA, $scratch) {
    foreach ($hostile as $d) {
        foreach (array('format', 'mount', 'umount') as $a) {
            $calls = array();
            $r = storageDoAction($a, $d, 'vfat', $fakeRunner, $scratch);
            check("$a ".json_encode($d).': refused before any command', is_array($r) && count($calls) == 0);
        }
    }
    check('hostile device: no request file written', count(glob("$scratch/*")) == 0);

    $calls = array();
    $r = storageDoAction('format', 'sdb', 'ntfs', $fakeRunner, $scratch);
    check('format with unknown filesystem refused before any command', is_array($r) && count($calls) == 0);

    $answers = array('/usr/bin/udevadm' => array(0, $SATA, ''));
    $calls = array();
    $r = storageDoAction('format', 'sda', 'ext4', $fakeRunner, $scratch);
    check('SATA disk: format refused', $r === array('Permission denied', ''));
    check('SATA disk: helper not called', count($calls) == 1 && $calls[0][0] === '/usr/bin/udevadm');

    $answers = array('/usr/bin/udevadm' => array(0, $USB, ''), '/usr/bin/tlania-helper' => array(0, '', ''));
    $calls = array();
    $r = storageDoAction('format', 'sdb', 'ext4', $fakeRunner, $scratch);
    check('USB disk: format succeeds', $r === '');
    check('USB disk: udevadm then helper with exact argv', $calls === array(
        array('/usr/bin/udevadm', 'info', '--query=property', '--name=/dev/sdb'),
        array('/usr/bin/tlania-helper', 'storage', '-a', 'format', '-d', 'sdb', '-f', 'ext4')), json_encode($calls));

    $answers['/usr/bin/tlania-helper'] = array(1, '', "Permission denied: sdb holds the system\n");
    $r = storageDoAction('format', 'sdb', 'vfat', $fakeRunner, $scratch);
    check('helper failure reported with its message', $r === array('Could not format', 'Permission denied: sdb holds the system'));

    $calls = array();
    $r = storageDoAction('mount', 'sdb1', '', $fakeRunner, $scratch);
    check('mount queued', $r === '');
    check('mount request holds only the device', @file_get_contents("$scratch/mount") === "sdb1\n");
    check('mount does not call the helper directly', count($calls) == 1);
    $r = storageDoAction('umount', 'mmcblk0p1', '', $fakeRunner, $scratch);
    check('umount request holds only the device', $r === '' && @file_get_contents("$scratch/umount") === "mmcblk0p1\n");
    check('no temporary request files left', count(glob("$scratch/.request*")) == 0);
    check('request refused for a missing directory', !storageQueueRequest('mount', 'sdb1', "$scratch/missing"));
    check('request refused for an unknown action', !storageQueueRequest('format', 'sdb1', $scratch));
});

section('device list', function () {
    $out = "sdb disk sdb 7.5G vfat,ext4 -\n"
        ."sdb1 part sdb 3.7G vfat /var/spool/asterisk\n"
        ."sdb2 part sdb 3.7G ext4 -\n"
        ."mmcblk0 disk mmcblk0 29.7G - -\n"
        ."sdc1;id part sdc 1G vfat -\n"
        ."sdz1 part sdz 1G vfat -\n"
        ."garbage\n";
    list($disks, $parts) = storageParseList($out);
    check('disks parsed', $disks === array('sdb' => '7.5G', 'mmcblk0' => '29.7G'), json_encode($disks));
    check('partitions parsed', $parts === array('sdb' => array(
        'sdb1' => array('size' => '3.7G', 'mpoint' => '/var/spool/asterisk', 'fstype' => 'vfat'),
        'sdb2' => array('size' => '3.7G', 'mpoint' => '', 'fstype' => 'ext4'))), json_encode($parts));
    check('used bytes of a missing path is unknown', storageUsedBytes('/nonexistent/path') === -1);
    check('used bytes of / is known', storageUsedBytes('/') >= 0);
});

section('SIS-008: empty table message', function () use ($module) {
    $own = 'No external drives connected. Only USB and microSD drives are listed.';
    check('storageEmptyGridMessage() exists', function_exists('storageEmptyGridMessage'));
    if (!function_exists('storageEmptyGridMessage')) return;
    $generic = 'Ningún registro coincide con el criterio de filtrado seleccionado';
    $grid = "<table><tr><td>Ningún registro</td></tr><tbody>\n<tr>\n<td class=\"table_data\" colspan=\"5\" align=\"center\">$generic</td>\n</tr></tbody></table>";
    $out = storageEmptyGridMessage($grid, $generic, 'No hay unidades <externas> conectadas');
    check('generic filter message replaced in the empty row', strpos($out, $generic) === FALSE
        && strpos($out, 'align="center">No hay unidades &lt;externas&gt; conectadas</td>') !== FALSE, $out);
    check('rest of the grid untouched', str_replace('No hay unidades &lt;externas&gt; conectadas', $generic, $out) === $grid);
    $rows = "<td class=\"table_data\">sdb</td>";
    check('grid with rows unchanged', storageEmptyGridMessage($rows, $generic, 'x') === $rows);
    $idx = file_get_contents("$module/index.php");
    check('index.php: message used only when there are no drives', preg_match('/if \(\$total == 0\)\s*\$html = storageEmptyGridMessage\(\$html, _tr\(\'No records match the filter criteria\'\), _tr\(\'' . preg_quote($own, '/') . '\'\)\);/', $idx) === 1);
    $arrLangModule = array();
    include "$module/lang/es.lang";
    check('es.lang translates the empty message', isset($arrLangModule[$own]) && $arrLangModule[$own] !== $own);
});

echo ($failures == 0) ? "ALL PASS\n" : "$failures FAILED\n";
exit($failures == 0 ? 0 : 1);
