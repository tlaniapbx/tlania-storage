<?php
/*
 * Tlania PBX
 * Open Source IP Telephony and Unified Communications
 * https://github.com/tlaniapbx
 * Based on Issabel 5
 *
 * Modifications Copyright (C) 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
 * Modified for Tlania: first modification 2026-11-16, last modification 2026-11-21.
 *
 * SPDX-FileCopyrightText: Copyright (c) 2018 Issabel Foundation
 * SPDX-FileCopyrightText: The Initial Developer of the Original Code is Issabel Foundation
 * SPDX-FileCopyrightText: 2026 Evert Daniel Romero Garrido <tlaniapbx@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-only
 */
/* vim: set expandtab tabstop=4 softtabstop=4 shiftwidth=4:
  Codificación: UTF-8
  +----------------------------------------------------------------------+
  | Issabel version 5.0                                                  |
  | http://www.issabel.org                                               |
  +----------------------------------------------------------------------+
  | Copyright (c) 2018 Issabel Foundation                                |
  +----------------------------------------------------------------------+
  | The contents of this file are subject to the General Public License  |
  | (GPL) Version 2 (the "License"); you may not use this file except in |
  | compliance with the License. You may obtain a copy of the License at |
  | http://www.opensource.org/licenses/gpl-license.php                   |
  |                                                                      |
  | Software distributed under the License is distributed on an "AS IS"  |
  | basis, WITHOUT WARRANTY OF ANY KIND, either express or implied. See  |
  | the License for the specific language governing rights and           |
  | limitations under the License.                                       |
  +----------------------------------------------------------------------+
  | The Initial Developer of the Original Code is Issabel Foundation     |
  +----------------------------------------------------------------------+
  $Id: index.php, Sat 01 Dec 2018 04:11:09 PM EST, nicolas@issabel.com
*/

include_once "libs/paloSantoConfig.class.php";
include_once "libs/paloSantoGrid.class.php";

function _moduleContent(&$smarty, $module_name) {
    //incluir el framework de tlania
    include_once "libs/misc.lib.php";

    //incluir los archivos del módulo
    include_once "modules/$module_name/configs/default.conf.php";
    include_once "modules/$module_name/libs/storage.lib.php";

    load_language_module($module_name);

    //variables globales
    global $arrConf;
    global $arrConfModule;
    $arrConf = array_merge($arrConf,$arrConfModule);

    //ruta de la carpeta de plantillas personalizadas
    $base_dir=dirname($_SERVER['SCRIPT_FILENAME']);
    $templates_dir=(isset($arrConf['templates_dir']))?$arrConf['templates_dir']:'themes';
    $local_templates_dir="$base_dir/modules/$module_name/".$templates_dir.'/'.$arrConf['theme'];

    $error = '';
    $action = storageRequestedAction($_POST);
    if (!is_null($action)) {
        if (!storageCsrfRequestValid()) {
            $error = _tr('Invalid request token, reload the page and try again');
        } else {
            $device = (isset($_POST['targetdevice']) && is_string($_POST['targetdevice'])) ? $_POST['targetdevice'] : '';
            $format = (isset($_POST['format']) && is_string($_POST['format'])) ? $_POST['format'] : '';
            $result = storageDoAction($action, $device, $format, 'storageRun');
            if (is_array($result)) {
                $error = _tr($result[0]).(($result[1] !== '') ? ': '.$result[1] : '');
            } else {
                // storage.service toma la petición, darle tiempo para terminar
                if ($action !== 'format') sleep(2);
                if (!headers_sent()) header('Refresh: 0');
            }
        }
    }

    return list_storage_devices($smarty, $module_name, $local_templates_dir, $error);
}

function scan_drives() {

    list($rc, $outdevices) = storageRun(storageHelperArgv('list'));
    list($final_devices, $devpartitions) = storageParseList(($rc == 0) ? $outdevices : '');

    // nombres de dispositivo comunes
    $devname = array();
    $devname['mmcblk0'] = 'Micro SD';
    $devname['mmcblk1'] = 'Internal Storage';
    foreach (range('a', 'z') as $letter) {
       $devname['sd'.$letter]="USB Drive (sd$letter)";
    }

    return array($final_devices, $devpartitions, $devname);
}

function list_storage_devices($smarty, $module_name, $local_templates_dir, $error='')
{

    list ($final_devices, $devpartitions, $devname) = scan_drives();

    // error dejado por storage.service (peticiones mount/umount)
    $errorfile = STORAGE_REQUEST_DIR.'/error';
    if (is_file($errorfile) && is_readable($errorfile)) {
        $svcerror = trim((string)file_get_contents($errorfile, FALSE, NULL, 0, 4096));
        @unlink($errorfile);
        if ($svcerror !== '') $error = ($error === '') ? $svcerror : "$error\n$svcerror";
    }

    // Paginacion
    $limit = 100;
    $total = count($final_devices);
    $oGrid = new paloSantoGrid($smarty);
    $oGrid->setLimit($limit);
    $oGrid->setTotal($total);
    $offset = $oGrid->calculateOffset();
    $end    = $oGrid->getEnd();
    //Fin Paginacion

    // averiguar si ya hay uno montado en /var/spool/asterisk
    $already_mounted = 0;
    foreach ($devpartitions as $parts) {
        foreach ($parts as $data) {
            if ($data['mpoint'] == STORAGE_SPOOL) $already_mounted = 1;
        }
    }

    $arrData = array();
    foreach ($final_devices as $name => $capacity) {
        $parts = isset($devpartitions[$name]) ? $devpartitions[$name] : array();
        $arrTmp = array();
        $arrTmp[0] = storageHtml(isset($devname[$name]) ? _tr($devname[$name]) : $name);
        $arrTmp[1] = storageHtml($capacity);

        $used = -1;
        $mpoint = '';
        $ftype = array();
        $partname = '';
        foreach ($parts as $partname => $data) {
            if ($data['mpoint'] !== '') {
                $mpoint = $data['mpoint'];
                $bytes = storageUsedBytes($mpoint);
                if ($bytes >= 0) $used = max($used, 0) + $bytes;
            }
            if ($data['fstype'] !== '') $ftype[] = $data['fstype'];
        }

        $mounted = ($mpoint !== '');
        $arrTmp[2] = storageHtml($mounted ? (($used >= 0) ? humanFileSize($used) : '') : _tr('not mounted'));
        $arrTmp[3] = storageHtml(join(',', $ftype));

        $arrTmp[4] = '';
        if (!$mounted) {
            $arrTmp[4] = '<a class="btn btn-danger" href="#formatdialog" onclick="showFormat('.storageHtml(json_encode($name)).')">'.storageHtml(_tr('Format')).'</a>';
            if (count($parts) == 1 && $already_mounted == 0) {
                // solo permite montar unidades con una partición
                $arrTmp[4] .= '&nbsp; <a class="btn btn-primary" href="#mountdialog" onclick="showMount('.storageHtml(json_encode($partname)).')">'.storageHtml(_tr('Mount')).'</a>';
            }
        } elseif ($mpoint == STORAGE_SPOOL) {
            $arrTmp[4] = '<a class="btn btn-primary" href="#umountdialog" onclick="showUmount('.storageHtml(json_encode($partname)).')">'.storageHtml(_tr('Unmount')).'</a>';
        } else {
            $arrTmp[4] = '('.storageHtml($mpoint).')';
        }
        $arrData[] = $arrTmp;
    }

    $arrGrid = array("title"    => _tr('Storage Devices'),
            "url"      => array('menu' => $module_name),
            "icon"     => "/modules/$module_name/images/storage.png",
            "width"    => "99%",
            "start"    => ($total==0) ? 0 : $offset + 1,
            "end"      => $end,
            "total"    => $total,
            "columns"  => array(
                0 => array("name"      => _tr('Device')),
                1 => array("name"      => _tr('Capacity')),
                2 => array("name"      => _tr('Used')),
                3 => array("name"      => _tr('Type')),
                4 => array("name"      => _tr('Action')),
                )
            );

    $contenidoModulo = '';

    if ($error !== '') {
        $contenidoModulo .= "<div class='alert alert-danger'>".nl2br(storageHtml($error))."</div>";
    }

    $html = $oGrid->fetchGrid($arrGrid, $arrData);
    // sin unidades la tabla mostraría el aviso de filtro de la rejilla, que parece un error
    if ($total == 0) $html = storageEmptyGridMessage($html, _tr('No records match the filter criteria'), _tr('No external drives connected. Only USB and microSD drives are listed.'));
    $contenidoModulo .= $html;

    $csrf = storageCsrfInput();

    // formatDevice(), mountDevice() y umountDevice() envían todos #formdevice
    $contenidoModulo .= "<div id='formatdialog' style='display:none;'>";
    $contenidoModulo .= "
        <form method='post' id='formdevice'>
        $csrf
        <input type=hidden name='targetdevice' id='targetdevice'>
        <input type=hidden name='targetaction' id='targetaction'>
        <input type=hidden name='fheader' id='fheader' value='".storageHtml(_tr('Format and partition'))."'>
        <h2 class='title'></h2></br>
        ".storageHtml(_tr("Type")).": <select name='format' id='format'><option value='vfat'>FAT</option><option value='ext4'>EXT4</option></select>
        </br></br>
        <button class='btn btn-danger' onclick='formatDevice(event)'>".storageHtml(_tr('FORMAT AND ERASE ALL DATA'))."</button>
        <button class='btn btn-primary' onclick='event.preventDefault();jQuery(document).trigger(\"close.facebox\")'>".storageHtml(_tr('Cancel'))."</button>
        </form>
        ";
    $contenidoModulo .= "</div>";

    $contenidoModulo .= "<div id='umountdialog' style='display:none;'>";
    $contenidoModulo .= "
        <form method='post' id='formdeviceumount'>
        <input type=hidden name='fheader' id='fheader' value='".storageHtml(_tr('Unmount'))."'>
        <h2 class='title'></h2><br/>
        <button class='btn btn-primary' onclick='umountDevice(event)'>".storageHtml(_tr("Safely Remove"))."</button>
        </form>
        ";
    $contenidoModulo .= "</div>";

    $contenidoModulo .= "<div id='mountdialog' style='display:none;'>";
    $contenidoModulo .= "
        <form method='post' id='formdevicemount'>
        <input type=hidden name='fheader' id='fheader' value='".storageHtml(_tr('Mount'))."'>
        <h2 class='title'></h2><br/>
        <button class='btn btn-primary' onclick='mountDevice(event)'>".storageHtml(_tr("Mount as Spool/Recordings"))."</button>
        </form>
        ";
    $contenidoModulo .= "</div>";

    return $contenidoModulo;
}

function humanFileSize($size,$unit="") {
    if( (!$unit && $size >= 1<<30) || $unit == "G")
        return number_format($size/(1<<30),1)."G";
    if( (!$unit && $size >= 1<<20) || $unit == "M")
        return number_format($size/(1<<20),1)."M";
    if( (!$unit && $size >= 1<<10) || $unit == "K")
        return number_format($size/(1<<10),1)."K";
    return number_format($size)." bytes";
}
?>
