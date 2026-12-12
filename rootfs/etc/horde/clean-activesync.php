<?php
/**
 * Administrative management of ActiveSync devices.
 *
 * Copyright 1999-2017 Horde LLC (http://www.horde.org/)
 *
 * See the enclosed file COPYING for license information (LGPL-2). If you
 * did not receive this file, see http://www.horde.org/licenses/lgpl.
 *
 * @author   Michael J. Rubinsky <mrubinsk@horde.org>
 * @category Horde
 * @license  http://www.horde.org/licenses/lgpl LGPL-2
 * @package  Horde
 */

//require_once __DIR__ . '/../lib/Application.php';
require_once '/usr/share/horde/vendor/horde/horde/lib/Application.php';

Horde_Registry::appInit('horde', array('cli' => true, 'user_admin' => true));

try {
    $state = $injector->getInstance('Horde_ActiveSyncState');
} catch (Horde_Exception $e) {
    throw new Horde_Exception_PermissionDenied(_("ActiveSync not activated."));
}

$state->setLogger($injector->getInstance('Horde_Log_Logger'));

/** Check for any actions **/
if ($argc>3) {

    switch ($argv[1]) {
    case 'delete':
        $state->removeState(array(
            'devId' => $argv[2],
            'user' => $argv[3])
        );
        exit();
        break;

    }
}

switch (Horde_Util::getPost('searchBy')) {
case 'username':
    $devices = $state->listDevices(Horde_Util::getPost('searchInput'));
    break;

default:
    $devices = $state->listDevices(null, array(Horde_Util::getPost('searchBy') => Horde_Util::getPost('searchInput')));
}

$devs = array();
$js = array();
$collections = array();
foreach (array_values($devices) as $device) {
    $dev = $state->loadDeviceInfo($device['device_id'], $device['device_user']);
    $syncCache = new Horde_ActiveSync_SyncCache($state, $dev->id, $dev->user, $injector->getInstance('Horde_Log_Logger'));
    $dev->hbinterval = $syncCache->hbinterval
        ? $syncCache->hbinterval
        : ($syncCache->wait ? $syncCache->wait * 60 : _("Unavailable"));
    $js[$dev->id . ':' . $dev->user] = array(
        'id' => $dev->id,
        'user' => $dev->user,
        'timestamp' => $syncCache->timestamp
    );
    $devs[] = $dev;
}
foreach(array_values($js) as $device) {
  if($device['timestamp'] < 1656349736 ) {
//    echo date('Y-m-d',$device['timestamp'])."\t".$device['id']."\t".$device['user']."\n";
    echo "php clean-activesync.php delete '".$device['id']."' '".$device['user']."'\n";
  }
}

