import Toybox.Lang;
import Toybox.System;

// Fragmenttoleranter Parser für den Statusblock der Lampe (siehe CLAUDE.md).
// Ohne MTU-API kommen auf Garmin vermutlich nur ~20 Byte je Notification an,
// der ~200-Byte-Block also in vielen Stücken. Block beginnt mit "UID:" und gilt
// bei "VAC2:" (oder beim nächsten "UID:") als fertig.
class StatusParser {

    private const MAX_BUFFER = 1024;

    private var _buffer as String = "";
    private var _current as Dictionary<String, String or Number> = {};
    private var _inBlock as Boolean = false;

    function initialize() {
    }

    // Liefert einen fertigen Block (Schlüssel → Wert) oder null.
    function feed(chunk as String) as Dictionary<String, String or Number>? {
        _buffer += chunk;
        var done = null;

        var nl = _buffer.find("\n");
        while (nl != null) {
            var line = _buffer.substring(0, nl) as String;
            _buffer = _buffer.substring(nl + 1, _buffer.length()) as String;
            var block = parseLine(trim(line));
            if (block != null) {
                done = block;
            }
            nl = _buffer.find("\n");
        }

        // Letzte Zeile kommt evtl. ohne Zeilenende: VAC2 trotzdem abschließen.
        if (_buffer.find("VAC2:") == 0) {
            var block = parseLine(trim(_buffer));
            _buffer = "";
            if (block != null) {
                done = block;
            }
        }

        if (_buffer.length() > MAX_BUFFER) {
            _buffer = "";
            _inBlock = false;
        }
        return done;
    }

    private function parseLine(line as String) as Dictionary<String, String or Number>? {
        var colon = line.find(":");
        if (colon == null) {
            return null;
        }
        var key = line.substring(0, colon) as String;
        var value = trim(line.substring(colon + 1, line.length()) as String);
        var finished = null;

        if (key.equals("UID")) {
            if (_inBlock && _current.size() > 0) {
                finished = _current;
            }
            _current = {};
            _inBlock = true;
        }
        if (!_inBlock) {
            // z. B. "Event received: 135" außerhalb eines Blocks
            if (key.equals("Event received")) {
                System.println("Ereignis " + value);
            }
            return null;
        }

        _current.put(key, toValue(value));

        if (key.equals("VAC2")) {
            finished = _current;
            _current = {};
            _inBlock = false;
        }
        return finished;
    }

    // "66%" → 66, "-797 mA" → -797, sonst Text
    private function toValue(value as String) as String or Number {
        var space = value.find(" ");
        var head = (space != null) ? value.substring(0, space) as String : value;
        if (head.find("%") != null) {
            head = head.substring(0, head.find("%") as Number) as String;
        }
        if (isInteger(head)) {
            var n = head.toNumber();
            if (n != null) {
                return n;
            }
        }
        return value;
    }

    // Nur "-?[0-9]+" – toNumber() allein macht aus "0.1.2" eine 0.
    private function isInteger(s as String) as Boolean {
        var chars = s.toCharArray();
        if (chars.size() == 0) {
            return false;
        }
        for (var i = 0; i < chars.size(); i++) {
            var c = chars[i];
            if (!((c >= '0' && c <= '9') || (i == 0 && c == '-' && chars.size() > 1))) {
                return false;
            }
        }
        return true;
    }

    private function trim(s as String) as String {
        var start = 0;
        var end = s.length();
        var chars = s.toCharArray();
        while (start < end && (chars[start] == ' ' || chars[start] == '\r' || chars[start] == '\t')) {
            start++;
        }
        while (end > start && (chars[end - 1] == ' ' || chars[end - 1] == '\r' || chars[end - 1] == '\t')) {
            end--;
        }
        return s.substring(start, end) as String;
    }
}
