<?php
/* vim: set expandtab tabstop=4 softtabstop=4 shiftwidth=4:
  Codificación: UTF-8
  +----------------------------------------------------------------------+
  | Issabel version 5.0                                                  |
  | http://www.issabel.org                                               |
  +----------------------------------------------------------------------+
  | The contents of this file are subject to the General Public License  |
  | (GPL) Version 2 (the "License"); you may not use this file except in |
  | compliance with the License. You may obtain a copy of the License at |
  | http://www.opensource.org/licenses/gpl-license.php                   |
  +----------------------------------------------------------------------+
*/

/*
 * Helpers of the storage module: device validation, CSRF token, argument
 * vectors for udevadm and the root helper (run through proc_open without a
 * shell), parsing of the helper's device list and the mount/unmount requests
 * handed to storage.service.
 */

if (!defined('STORAGE_CSRF_KEY')) define('STORAGE_CSRF_KEY', 'storage_csrf');
if (!defined('STORAGE_HELPER')) define('STORAGE_HELPER', '/usr/bin/issabel-helper');
if (!defined('STORAGE_UDEVADM')) define('STORAGE_UDEVADM', '/usr/bin/udevadm');
if (!defined('STORAGE_REQUEST_DIR')) define('STORAGE_REQUEST_DIR', '/usr/share/issabel/storage');
if (!defined('STORAGE_SPOOL')) define('STORAGE_SPOOL', '/var/spool/asterisk');

/* USB disk or SD card name (sdb, sdb1, mmcblk0, mmcblk0p1), nothing else. */
function storageValidDevice($s)
{
    return is_string($s) && preg_match('/^(sd[a-z]+[0-9]*|mmcblk[0-9]+(p[0-9]+)?)$/D', $s) === 1;
}

function storageValidFormat($s)
{
    return is_string($s) && in_array($s, array('vfat', 'ext4'), TRUE);
}

/* Per-session token that format, mount and unmount must send back. */
function storageCsrfToken()
{
    if (!isset($_SESSION[STORAGE_CSRF_KEY]) || !is_string($_SESSION[STORAGE_CSRF_KEY])
        || strlen($_SESSION[STORAGE_CSRF_KEY]) < 32) {
        $_SESSION[STORAGE_CSRF_KEY] = bin2hex(random_bytes(32));
    }
    return $_SESSION[STORAGE_CSRF_KEY];
}

function storageCsrfValid($token)
{
    return is_string($token) && $token !== ''
        && isset($_SESSION[STORAGE_CSRF_KEY]) && is_string($_SESSION[STORAGE_CSRF_KEY])
        && $_SESSION[STORAGE_CSRF_KEY] !== ''
        && hash_equals($_SESSION[STORAGE_CSRF_KEY], $token);
}

/* TRUE for a POST request carrying the session token. */
function storageCsrfRequestValid()
{
    if (!isset($_SERVER['REQUEST_METHOD']) || $_SERVER['REQUEST_METHOD'] !== 'POST') return FALSE;
    return isset($_POST[STORAGE_CSRF_KEY]) && storageCsrfValid($_POST[STORAGE_CSRF_KEY]);
}

function storageCsrfInput()
{
    return "<input type='hidden' name='".STORAGE_CSRF_KEY."' value='".
        storageHtml(storageCsrfToken())."' />";
}

function storageHtml($s)
{
    return htmlspecialchars((string)$s, ENT_QUOTES, 'UTF-8');
}

/* Action requested by the form: format, mount, umount or NULL (listing). */
function storageRequestedAction(array $post)
{
    if (!isset($post['targetaction']) || !is_string($post['targetaction'])) return NULL;
    switch ($post['targetaction']) {
    case 'format':  return 'format';
    case 'mount':   return 'mount';
    case 'unmount':
    case 'umount':  return 'umount';
    }
    return NULL;
}

/* Root helper argument vector, or NULL when an argument is not acceptable. */
function storageHelperArgv($action, $device = NULL, $format = NULL)
{
    if ($action === 'list') return array(STORAGE_HELPER, 'storage', '-l');
    if (!storageValidDevice($device)) return NULL;
    if ($action === 'format') {
        if (!storageValidFormat($format)) return NULL;
        return array(STORAGE_HELPER, 'storage', '-a', 'format', '-d', $device, '-f', $format);
    }
    if ($action === 'mount' || $action === 'umount')
        return array(STORAGE_HELPER, 'storage', '-a', $action, '-d', $device);
    return NULL;
}

function storageUdevArgv($device)
{
    if (!storageValidDevice($device)) return NULL;
    return array(STORAGE_UDEVADM, 'info', '--query=property', '--name=/dev/'.$device);
}

/* Runs an argument vector without a shell: array(exit code, stdout, stderr). */
function storageRun(array $argv)
{
    $pipes = array();
    $proc = proc_open($argv, array(
        0 => array('file', '/dev/null', 'r'),
        1 => array('pipe', 'w'),
        2 => array('pipe', 'w'),
    ), $pipes);
    if (!is_resource($proc)) return array(-1, '', 'Could not run '.$argv[0]);
    $out = stream_get_contents($pipes[1]);
    $err = stream_get_contents($pipes[2]);
    fclose($pipes[1]);
    fclose($pipes[2]);
    $rc = proc_close($proc);
    return array($rc, ($out === FALSE) ? '' : $out, ($err === FALSE) ? '' : $err);
}

/* USB disk or SD card according to `udevadm info --query=property`. */
function storageIsRemovableProps($props)
{
    foreach (preg_split('/\R/', (string)$props) as $line) {
        $kv = explode('=', $line, 2);
        if (count($kv) != 2) continue;
        if ($kv[0] === 'ID_BUS' && $kv[1] === 'usb') return TRUE;
        if ($kv[0] === 'ID_PATH_TAG' && strpos($kv[1], '_sd') !== FALSE) return TRUE;
        if ($kv[0] === 'ID_DRIVE_FLASH_SD' && $kv[1] === '1') return TRUE;
    }
    return FALSE;
}

function storageIsRemovable($device, callable $runner)
{
    $argv = storageUdevArgv($device);
    if (is_null($argv)) return FALSE;
    list($rc, $out) = $runner($argv);
    return $rc == 0 && storageIsRemovableProps($out);
}

/*
 * Parses `storage -l` (NAME TYPE DISK SIZE FSTYPES MOUNTPOINT, "-" when
 * empty) into array(disks: name => size, partitions: disk => part =>
 * array(size, mountpoint, fstype)). Lines that do not validate are dropped.
 */
function storageParseList($output)
{
    $disks = array();
    $parts = array();
    foreach (preg_split('/\R/', (string)$output) as $line) {
        $f = preg_split('/\s+/', trim($line));
        if (count($f) != 6) continue;
        list($name, $type, $disk, $size, $fstype, $mpoint) = $f;
        if (!storageValidDevice($name) || !storageValidDevice($disk)) continue;
        if ($size === '-') $size = '';
        if ($fstype === '-') $fstype = '';
        if ($mpoint === '-') $mpoint = '';
        if ($type === 'disk' && $disk === $name) {
            $disks[$name] = $size;
        } elseif ($type === 'part') {
            $parts[$disk][$name] = array('size' => $size, 'mpoint' => $mpoint, 'fstype' => $fstype);
        }
    }
    foreach (array_keys($parts) as $disk) {
        if (!isset($disks[$disk])) unset($parts[$disk]);
    }
    return array($disks, $parts);
}

/*
 * Hands a mount/umount request to storage.service: the device name is
 * written to a fresh file in $dir that is then renamed to "mount" or
 * "umount" (storage.path fires on the rename). FALSE when not queued.
 */
function storageQueueRequest($action, $device, $dir = STORAGE_REQUEST_DIR)
{
    if (!in_array($action, array('mount', 'umount'), TRUE) || !storageValidDevice($device)) return FALSE;
    if (!is_dir($dir) || !is_writable($dir)) return FALSE;
    $tmp = @tempnam($dir, '.request');
    if ($tmp === FALSE) return FALSE;
    if (dirname($tmp) !== rtrim($dir, '/')) {
        @unlink($tmp);
        return FALSE;
    }
    if (file_put_contents($tmp, $device."\n") === FALSE || !rename($tmp, "$dir/$action")) {
        @unlink($tmp);
        return FALSE;
    }
    return TRUE;
}

/*
 * Validates and runs one action. Returns '' on success or array(message,
 * detail) with an untranslated message; the runner is storageRun() outside
 * the tests.
 */
function storageDoAction($action, $device, $format, callable $runner, $dir = STORAGE_REQUEST_DIR)
{
    if (!storageValidDevice($device)) return array('Invalid device', '');
    if ($action === 'format' && !storageValidFormat($format)) return array('Invalid format', '');
    if (!storageIsRemovable($device, $runner)) return array('Permission denied', '');

    if ($action === 'format') {
        list($rc, , $err) = $runner(storageHelperArgv('format', $device, $format));
        return ($rc == 0) ? '' : array('Could not format', trim($err));
    }
    if ($action === 'mount' || $action === 'umount') {
        return storageQueueRequest($action, $device, $dir) ? '' : array('Could not queue the request', '');
    }
    return array('Invalid action', '');
}

/* Bytes used on the filesystem mounted on $mpoint, -1 when unknown. */
function storageUsedBytes($mpoint)
{
    if (!is_string($mpoint) || $mpoint === '' || $mpoint[0] !== '/' || !is_dir($mpoint)) return -1;
    $total = @disk_total_space($mpoint);
    $free = @disk_free_space($mpoint);
    if ($total === FALSE || $free === FALSE) return -1;
    return (int)($total - $free);
}
?>
