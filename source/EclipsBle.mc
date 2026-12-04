import Toybox.BluetoothLowEnergy;
import Toybox.Lang;
import Toybox.StringUtil;
import Toybox.System;
import Toybox.Time;

// BLE-Ablauf (Machbarkeitstest), angelehnt an ble/EclipsBle.kt der Karoo-Extension:
// Profil registrieren → Scan nach "Canyon Power Supply" → pairDevice →
// (Bonding je nach Variante) → CCCD auf TX → alle 5 s 0x0E auf RX → Blöcke parsen.
// Jeder Schritt wird geloggt, damit der Test am fremden Edge auswertbar ist.
class EclipsBle extends BluetoothLowEnergy.BleDelegate {

    private const DEVICE_NAME = "Canyon Power Supply";
    private const POLL_SECONDS = 5;
    private const STALE_SECONDS = 15;
    private const BOND_TIMEOUT_SECONDS = 20;

    // Nordic UART Service
    private var SERVICE as BluetoothLowEnergy.Uuid;
    private var RX as BluetoothLowEnergy.Uuid;   // Write: App → Lampe
    private var TX as BluetoothLowEnergy.Uuid;   // Notify: Lampe → App

    private var _state as String = "Start";
    private var _device as BluetoothLowEnergy.Device?;
    private var _parser as StatusParser = new StatusParser();
    private var _status as Dictionary<String, String or Number>?;
    private var _lastBlockAt as Number = 0;
    private var _lastPollAt as Number = 0;
    private var _bondRequestedAt as Number = 0;
    private var _subscribed as Boolean = false;
    private var _writeBusy as Boolean = false;
    private var _chunks as Number = 0;

    function initialize() {
        BleDelegate.initialize();
        SERVICE = BluetoothLowEnergy.stringToUuid("6E400001-B5A3-F393-E0A9-E50E24DCCA9E");
        RX = BluetoothLowEnergy.stringToUuid("6E400002-B5A3-F393-E0A9-E50E24DCCA9E");
        TX = BluetoothLowEnergy.stringToUuid("6E400003-B5A3-F393-E0A9-E50E24DCCA9E");
    }

    // ---- Steuerung ------------------------------------------------------

    function start() as Void {
        log("Start, Gerät " + System.getDeviceSettings().partNumber
            + ", FW " + System.getDeviceSettings().firmwareVersion.toString()
            + ", CIQ " + System.getDeviceSettings().monkeyVersion.toString());
        applyStrategy();
        try {
            BluetoothLowEnergy.registerProfile({
                :uuid => SERVICE,
                :characteristics => [
                    { :uuid => RX },
                    { :uuid => TX, :descriptors => [BluetoothLowEnergy.cccdUuid()] }
                ]
            });
            setState("Profil");
        } catch (e) {
            // "Too Many Profiles": Profil einer früheren Instanz ist meist noch registriert
            // (im Simulator bei jedem Neustart) → trotzdem scannen.
            log("registerProfile fehlgeschlagen: " + e.getErrorMessage() + " – scanne trotzdem");
            startScan();
        }
    }

    function stop() as Void {
        BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_OFF);
        if (_device != null) {
            BluetoothLowEnergy.unpairDevice(_device as BluetoothLowEnergy.Device);
        }
        log("Stopp");
    }

    // Variante A: Standard-Verbindung, Bonding danach per requestBond().
    (:strategyDefault)
    private function applyStrategy() as Void {
        log("Variante A (requestBond nach Verbindung)");
    }

    // Variante B: Firmware koppelt + bondet selbst (API 5.1.0).
    (:strategySecure)
    private function applyStrategy() as Void {
        if (BluetoothLowEnergy has :setConnectionStrategy) {
            BluetoothLowEnergy.setConnectionStrategy(BluetoothLowEnergy.CONNECTION_STRATEGY_SECURE_PAIR_BOND);
            log("Variante B (SECURE_PAIR_BOND)");
        } else {
            log("Variante B nicht verfügbar (CIQ < 5.1), weiter wie A");
        }
    }

    // Kommt aus EclipsView.compute() ca. 1×/s.
    function tick() as Void {
        var now = Time.now().value();

        if (_device != null && !_subscribed && _bondRequestedAt > 0
                && now - _bondRequestedAt > BOND_TIMEOUT_SECONDS) {
            log("Keine Antwort auf requestBond nach " + BOND_TIMEOUT_SECONDS + " s, versuche Abo trotzdem");
            _bondRequestedAt = 0;
            subscribe();
        }

        if (_subscribed && !_writeBusy && now - _lastPollAt >= POLL_SECONDS) {
            _lastPollAt = now;
            write(0x0E);
        }
    }

    function lastStatus() as Dictionary<String, String or Number>? {
        return _status;
    }

    function hasFreshData() as Boolean {
        return _lastBlockAt > 0 && Time.now().value() - _lastBlockAt <= STALE_SECONDS;
    }

    function stateText() as String {
        return _state;
    }

    // ---- BleDelegate ----------------------------------------------------

    function onProfileRegister(uuid as BluetoothLowEnergy.Uuid, status as BluetoothLowEnergy.Status) as Void {
        log("Profil registriert, Status " + status);
        if (status == BluetoothLowEnergy.STATUS_SUCCESS) {
            startScan();
        } else {
            setState("Profilfehler");
        }
    }

    function onScanStateChange(scanState as BluetoothLowEnergy.ScanState, status as BluetoothLowEnergy.Status) as Void {
        log("Scan-Status " + scanState + " / " + status);
    }

    function onScanResults(scanResults as Iterator) as Void {
        for (var r = scanResults.next(); r != null; r = scanResults.next()) {
            var result = r as BluetoothLowEnergy.ScanResult;
            var name = result.getDeviceName();
            if (name != null && name.equals(DEVICE_NAME)) {
                log("Lampe gefunden, RSSI " + result.getRssi());
                BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_OFF);
                try {
                    _device = BluetoothLowEnergy.pairDevice(result);
                    setState("Verbinde");
                } catch (e) {
                    log("pairDevice fehlgeschlagen: " + e.getErrorMessage());
                    startScan();
                }
                return;
            }
        }
    }

    function onConnectedStateChanged(device as BluetoothLowEnergy.Device, state as BluetoothLowEnergy.ConnectionState) as Void {
        log("Verbindungsstatus " + state);
        if (state == BluetoothLowEnergy.CONNECTION_STATE_CONNECTED) {
            _device = device;
            _subscribed = false;
            _writeBusy = false;
            var bonded = (device has :isBonded) ? device.isBonded() : false;
            log("Verbunden, gebondet: " + bonded);
            if (bonded) {
                subscribe();
            } else if (device has :requestBond) {
                setState("Kopplung");
                try {
                    _bondRequestedAt = Time.now().value();
                    device.requestBond();
                    log("requestBond gesendet");
                } catch (e) {
                    log("requestBond fehlgeschlagen: " + e.getErrorMessage());
                    _bondRequestedAt = 0;
                    subscribe();
                }
            } else {
                log("requestBond nicht verfügbar (CIQ < 4.2.5)");
                subscribe();
            }
        } else {
            _subscribed = false;
            _bondRequestedAt = 0;
            // Variante B: 2 = REJECTED (unzureichende Sicherheit)
            setState(state == 2 ? "Abgelehnt" : "Getrennt");
            // pairDevice-Objekt bleibt bestehen, Firmware verbindet von selbst neu.
        }
    }

    function onEncryptionStatus(device as BluetoothLowEnergy.Device, status as BluetoothLowEnergy.Status) as Void {
        log("Verschlüsselung/Bonding Status " + status
            + ((device has :isBonded) ? ", gebondet: " + device.isBonded() : ""));
        _bondRequestedAt = 0;
        if (status == BluetoothLowEnergy.STATUS_SUCCESS) {
            subscribe();
        } else {
            setState("Bondfehler " + status);
        }
    }

    function onDescriptorWrite(descriptor as BluetoothLowEnergy.Descriptor, status as BluetoothLowEnergy.Status) as Void {
        log("CCCD geschrieben, Status " + status);
        if (status == BluetoothLowEnergy.STATUS_SUCCESS) {
            _subscribed = true;
            _lastPollAt = 0;
            setState("Warte");
        } else {
            // 18/19 = Authentifizierung/Verschlüsselung fehlt → Bonding hat nicht gegriffen
            setState("Abo " + status);
        }
    }

    function onCharacteristicWrite(characteristic as BluetoothLowEnergy.Characteristic, status as BluetoothLowEnergy.Status) as Void {
        _writeBusy = false;
        if (status != BluetoothLowEnergy.STATUS_SUCCESS) {
            log("Schreiben fehlgeschlagen, Status " + status);
        }
    }

    function onCharacteristicChanged(characteristic as BluetoothLowEnergy.Characteristic, value as ByteArray) as Void {
        _chunks++;
        var text = StringUtil.convertEncodedString(value, {
            :fromRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT
        }) as String;
        var block = _parser.feed(text);
        if (block != null) {
            _status = block;
            _lastBlockAt = Time.now().value();
            log("Block (" + _chunks + " Pakete): SOC " + block.get("SOC") + " iBat " + block.get("iBat")
                + " VBat " + block.get("VBat") + " FL " + block.get("FL") + " RL " + block.get("RL")
                + " USB " + block.get("USB"));
            _chunks = 0;
        }
    }

    // ---- intern ---------------------------------------------------------

    private function startScan() as Void {
        setState("Suche");
        BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_SCANNING);
    }

    private function subscribe() as Void {
        var tx = characteristic(TX);
        if (tx == null) {
            log("TX-Characteristic nicht gefunden");
            setState("Kein NUS");
            return;
        }
        var cccd = tx.getDescriptor(BluetoothLowEnergy.cccdUuid());
        if (cccd == null) {
            log("CCCD nicht gefunden");
            setState("Kein CCCD");
            return;
        }
        try {
            cccd.requestWrite([0x01, 0x00]b);
            setState("Abo");
        } catch (e) {
            log("CCCD-Schreiben fehlgeschlagen: " + e.getErrorMessage());
            setState("Abofehler");
        }
    }

    private function write(cmd as Number) as Void {
        var rx = characteristic(RX);
        if (rx == null) {
            return;
        }
        try {
            _writeBusy = true;
            rx.requestWrite([cmd]b, { :writeType => BluetoothLowEnergy.WRITE_TYPE_WITH_RESPONSE });
        } catch (e) {
            _writeBusy = false;
            log("Befehl 0x" + cmd.format("%02X") + " fehlgeschlagen: " + e.getErrorMessage());
        }
    }

    private function characteristic(uuid as BluetoothLowEnergy.Uuid) as BluetoothLowEnergy.Characteristic? {
        if (_device == null) {
            return null;
        }
        var service = (_device as BluetoothLowEnergy.Device).getService(SERVICE);
        return (service != null) ? service.getCharacteristic(uuid) : null;
    }

    private function setState(s as String) as Void {
        if (!s.equals(_state)) {
            _state = s;
            log("Zustand: " + s);
        }
    }

    private function log(msg as String) as Void {
        var t = System.getClockTime();
        System.println(t.hour.format("%02d") + ":" + t.min.format("%02d") + ":" + t.sec.format("%02d") + " " + msg);
    }
}
