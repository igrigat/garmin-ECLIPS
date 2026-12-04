import Toybox.Application;
import Toybox.BluetoothLowEnergy;
import Toybox.Lang;
import Toybox.WatchUi;

// Machbarkeitstest: Datenfeld verbindet sich mit der ECLIPS-Lampe, koppelt
// und zeigt Akku-% bzw. den Verbindungsstatus. Alles Wichtige geht ins Log
// (GARMIN/APPS/LOGS/<PRG-Name>.TXT, Datei muss vorher leer angelegt werden).
class EclipsApp extends Application.AppBase {

    private var _ble as EclipsBle?;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state as Dictionary?) as Void {
        _ble = new EclipsBle();
        BluetoothLowEnergy.setDelegate(_ble as EclipsBle);
        (_ble as EclipsBle).start();
    }

    function onStop(state as Dictionary?) as Void {
        if (_ble != null) {
            (_ble as EclipsBle).stop();
        }
    }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        return [new EclipsView(_ble as EclipsBle)];
    }
}
