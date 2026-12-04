import Toybox.Lang;
import Toybox.Test;

// Unit-Tests (nur mit --unit-test gebaut): tools/test.sh
(:test)
const SAMPLE_BLOCK = "UID: cps_02\nChg: 0, 0\niBat: -797 mA\nVBat: 7537 mV\nSOC: 66%\nUSB: 0\nFL: 1\nRL: 1\nBL: 1\nSpeed: 0 km/h\nFW: 0.1.2\nPower State: 0\nCount: 1046\nTPS_COMM_Fail: 0\nEEPROM_Ver: 0006\nPaired_Conn: 1\nVAC1: 0\nVAC2: 3086\n";

(:test)
function parserReadsBlockIn20ByteChunks(logger as Test.Logger) as Boolean {
    var parser = new StatusParser();
    var block = null;
    var count = 0;
    for (var i = 0; i < SAMPLE_BLOCK.length(); i += 20) {
        var end = (i + 20 < SAMPLE_BLOCK.length()) ? i + 20 : SAMPLE_BLOCK.length();
        var b = parser.feed(SAMPLE_BLOCK.substring(i, end) as String);
        if (b != null) {
            block = b;
            count++;
        }
    }
    Test.assertEqualMessage(count, 1, "genau ein Block");
    var blk = block as Dictionary;
    Test.assertEqual(blk.get("SOC"), 66);
    Test.assertEqual(blk.get("iBat"), -797);
    Test.assertEqual(blk.get("VBat"), 7537);
    Test.assertEqual(blk.get("FL"), 1);
    Test.assertEqual(blk.get("Power State"), 0);
    Test.assertEqual(blk.get("Chg"), "0, 0");
    Test.assertEqual(blk.get("FW"), "0.1.2");
    return true;
}

(:test)
function parserHandlesCrLfAndEventsBetweenBlocks(logger as Test.Logger) as Boolean {
    var parser = new StatusParser();
    var withCr = "Event received: 135\r\n" + SAMPLE_BLOCK;
    var b = parser.feed(withCr);
    Test.assertMessage(b != null, "Block trotz Ereignis davor");
    Test.assertEqual((b as Dictionary).get("SOC"), 66);
    // zweiter Block mit Laden
    var b2 = parser.feed("UID: cps_02\r\niBat: 340 mA\r\nSOC: 67%\r\nVAC2");
    Test.assertMessage(b2 == null, "VAC2 ohne Doppelpunkt noch unvollständig");
    b2 = parser.feed(": 0\r\n");
    Test.assertEqual((b2 as Dictionary).get("iBat"), 340);
    return true;
}

(:test)
function parserStartsNewBlockOnUid(logger as Test.Logger) as Boolean {
    var parser = new StatusParser();
    Test.assertMessage(parser.feed("UID: cps_02\nSOC: 50%\n") == null, "noch offen");
    var b = parser.feed("UID: cps_02\n");
    Test.assertEqual((b as Dictionary).get("SOC"), 50);
    return true;
}
