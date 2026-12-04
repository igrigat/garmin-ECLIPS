import Toybox.Activity;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

// Einfaches Textfeld für den Test: Akku-% mit Strom-Trend oder der aktuelle
// Verbindungsschritt. compute() kommt ca. 1×/s und treibt auch die Abfrage.
class EclipsView extends WatchUi.SimpleDataField {

    private var _ble as EclipsBle;

    function initialize(ble as EclipsBle) {
        SimpleDataField.initialize();
        label = "ECLIPS";
        _ble = ble;
    }

    function compute(info as Activity.Info) as Numeric or Time.Duration or String or Null {
        _ble.tick();

        var status = _ble.lastStatus();
        if (status != null && _ble.hasFreshData()) {
            var soc = status.get("SOC");
            var iBat = status.get("iBat");
            var text = (soc != null) ? soc.toString() : "?";
            if (iBat instanceof Number) {
                if (iBat < -50) {
                    text += " -";
                } else if (iBat > 50) {
                    text += " +";
                }
            }
            return text;
        }
        return _ble.stateText();
    }
}
