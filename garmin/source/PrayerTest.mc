import Toybox.Application;
import Toybox.Graphics;
import Toybox.System;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Test;
import Toybox.Time;

// Expected epochs come from api.aladhan.com (ISNA, Shafi Asr), which this math matched to the minute.
// The June case: an 18 degree Fajr never happens at 49 N, so Fajr and Isha must fall back to mid-night, not vanish.
(:test)
function prayerTimesMatchReference(logger as Test.Logger) as Boolean {
    var cases = [
        [21.4225d, 39.8262d, 1797552000, 15, 15, 1, [1797561986, 1797585433, 1797596477, 1797604932, 1797608877]],
        [51.5074d, -0.1278d, 1797552000, 15, 15, 1, [1797574665, 1797595025, 1797600977, 1797609134, 1797615379]],
        [49.28d, -123.12d, 1782000000, 18, 17, 2, [1782029662, 1782072862, 1782092805, 1782102112, 1782114327]]
    ];
    for (var c = 0; c < cases.size(); c++) {
        var k = cases[c];
        var t = Prayer.times(k[0], k[1], k[2], k[3], k[4], k[5]);
        for (var i = 0; i < 5; i++) {
            var diff = t[i] - k[6][i];
            Test.assertMessage(diff < 90 && diff > -90, "case " + c + " " + Prayer.NAMES[i] + " off by " + diff + "s");
        }
    }
    return true;
}

// Each prayer's time runs until the next one starts; Fajr's ends at sunrise, Isha's at the next Fajr. Mecca, same day as above.
(:test)
function windowsEndAtTheRightTime(logger as Test.Logger) as Boolean {
    Application.Storage.setValue("loc", [21.4225d, 39.8262d]);
    var cases = [
        [1797561986 + 600, 0, 1797561986, 1797565932], // Fajr, until sunrise
        [1797585433 + 600, 1, 1797585433, 1797596477], // Dhuhr, until Asr
        [1797608877 + 600, 4, 1797608877, 1797648417]  // Isha, until the next day's Fajr
    ];
    for (var c = 0; c < cases.size(); c++) {
        var k = cases[c];
        var w = Prayer.window(k[0]);
        Test.assertEqualMessage(w[0], k[1], "case " + c + " picked " + Prayer.NAMES[w[0]]);
        var d1 = w[1] - k[2];
        var d2 = w[2] - k[3];
        Test.assertMessage(d1 < 90 && d1 > -90 && d2 < 90 && d2 > -90, "case " + c + " start off by " + d1 + "s, end by " + d2 + "s");
    }
    return true;
}

// The canvas's example: Dhuhr 12:15 to 3:40, with 1h 48m, 52m, 24m and 8m left.
(:test)
function urgencyLevels(logger as Test.Logger) as Boolean {
    var end = 12300;
    Test.assertEqual(Looks.level(0, end, end - 6480), 0);
    Test.assertEqual(Looks.level(0, end, end - 3120), 1);
    Test.assertEqual(Looks.level(0, end, end - 1440), 2);
    Test.assertEqual(Looks.level(0, end, end - 480), 3);
    Test.assertEqual(Looks.level(0, end, end), Looks.MISSED);
    return true;
}

// GPS drifting 12 m while you lie still (no steps) must not stop the alarm; a real walk must, after FAR_FIXES fixes in a row.
(:test)
function onlyWalkingStopsTheAlarm(logger as Test.Logger) as Boolean {
    var lat = 0.7d;
    var m = 1 / 6371000.0d; // one metre north, in radians
    var w = new Walk();
    for (var i = 0; i < SETTLE_FIXES + ANCHOR_FIXES; i++) {
        Test.assert(!w.fix([lat, 0.1d], 0));
    }
    for (var i = 0; i < 10; i++) {
        Test.assertMessage(!w.fix([lat + 12 * m, 0.1d], 0), "stopped by drift alone");
    }
    Test.assert(!w.fix(null, 20));                  // a poor fix breaks the run
    Test.assert(!w.fix([lat + 12 * m, 0.1d], 20));
    Test.assert(!w.fix([lat + 9 * m, 0.1d], 20));   // so does stepping back inside 10 m
    Test.assert(!w.fix([lat + 12 * m, 0.1d], 20));
    Test.assert(!w.fix([lat + 12 * m, 0.1d], 20));
    Test.assertMessage(w.fix([lat + 12 * m, 0.1d], 20), "a 12 m walk didn't stop it");
    Test.assertMessage(w.dist > 11.9 && w.dist < 12.1, "distance was " + w.dist);
    return true;
}

// Every screen draws without an error, and no reminder line is cut short, at every stage, for every prayer and style.
(:test)
function everyScreenDraws(logger as Test.Logger) as Boolean {
    var w = System.getDeviceSettings().screenWidth;
    var dc = Graphics.createBufferedBitmap({:width => w, :height => w}).get().getDc();
    for (var look = 0; look < 4; look++) {
        for (var st = 0; st <= Looks.MISSED; st++) {
            for (var k = 0; k < 5; k++) {
                for (var style = 0; style < 3; style++) {
                    Looks.draw(dc, look, st, k, 0.4, "1h 48m", Looks.line(k, st, style), "MAGHRIB AT 12:15", "12:58");
                    Test.assertMessage(!Looks.cut, "cut short: look " + look + " stage " + st + " " + Prayer.NAMES[k] + " style " + style);
                }
            }
        }
    }
    Looks.draw(dc, 2, 0, 3, 0.4, "1h 48m", ["Do Not Disturb is on. The alarm may stay silent.", "DND IS ON"], "ISHA AT 7:05", "5:30");
    Looks.alarm(dc, "MAGHRIB", null, 10, "M", 0, 7, "12:58");
    Looks.alarm(dc, "MAGHRIB", 6.4d, 10, "M", 2, 8, "12:58");
    Looks.alarm(dc, "MAGHRIB", 3.2d, 10, "M", 1, 8, "12:58");
    Looks.alarm(dc, "MAGHRIB", 12.0d, 10, "M", 2, 9, "12:58");
    Looks.alarm(dc, "MAGHRIB", 12, 30, "STEPS", 0, 95, "12:58");
    var row = ["Maghrib", "12:58", 1, false];
    Looks.day(dc, [["Fajr", "12:58", 2, true], ["Sunrise", "12:58", null, true], ["Dhuhr", "12:58", 3, true], ["Asr", "12:58", 0, true], row, row], 4, "Muslim World League", "12:58");
    Test.assertMessage(dc.getTextWidthInPixels("Maghrib", Graphics.FONT_TINY) + dc.getTextWidthInPixels("12:58", Graphics.FONT_TINY) < w * 150 / 260, "a row of the day's times is too wide");
    Looks.week(dc, [1, 1, 2, 1, 1, 1, 1, 1, 1, 1, 2, 1, 1, 1, 1, 1, 1, 1, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 3, 0, 0], 20808, 9999);
    Looks.alarm(dc, "MAGHRIB", 42.0d, 50, "M", 2, 9, "12:58");
    Looks.alarm(dc, "MAGHRIB", 120, 150, "STEPS", 0, 95, "12:58");
    Looks.locating(dc, "12:58", 11);
    Test.assertMessage(!Looks.cut, "cut short on the alarm or warning screens");
    return true;
}

// The alarm itself starts, sounds, draws and stops without an error, and a stopped alarm stays stopped.
(:test)
function alarmRuns(logger as Test.Logger) as Boolean {
    Application.Storage.setValue("loc", [21.4225d, 39.8262d]);
    var v = new AlarmView();
    var now = Time.now().value();
    v.ring([0, now]);
    Test.assertMessage(v.toneUntil > now, "the alarm should open with the athan phrase");
    v.tick();
    var w = System.getDeviceSettings().screenWidth;
    v.onUpdate(Graphics.createBufferedBitmap({:width => w, :height => w}).get().getDc());
    Test.assert(v.ringing != null);
    v.stop(true);
    v.timer.stop();
    Test.assert(v.ringing == null || v.ringing[1] != now); // a real prayer from the last hour may start ringing instead
    // A new location moves the prayer's time a few seconds: still the same, finished alarm. The next prayer is not.
    Test.assert(Prayer.isDone([0, now + 5]) && !Prayer.isDone([1, now + 4000]));
    return true;
}

// Closed with an alarm still owed, the backup asks again in 5 minutes; walked off or an hour on, it waits for the next prayer.
// Mecca, Dhuhr and Asr from the reference day above.
(:test)
function backupKeepsAskingWhileOwed(logger as Test.Logger) as Boolean {
    Application.Storage.setValue("loc", [21.4225d, 39.8262d]);
    var dhuhr = 1797585433;
    var asr = 1797596477;
    Application.Storage.deleteValue("done");
    Test.assertEqual(Prayer.backupAt(dhuhr + 100, 0), dhuhr + 400);
    var late = Prayer.backupAt(dhuhr + 3500, 0) - asr;
    Test.assertMessage(late < 90 && late > -90, "an hour on it should wait for Asr, off by " + late);
    Application.Storage.setValue("done", dhuhr + 3);
    var after = Prayer.backupAt(dhuhr + 100, 0) - asr;
    Test.assertMessage(after < 90 && after > -90, "once walked off it should wait for Asr, off by " + after);
    return true;
}

// Battery: idle, the app wakes once a minute and 45 s before the next prayer, not every second; and a ringing alarm
// nobody walks to for 15 min rests its GPS until steps start again.
(:test)
function sleepsBetweenEvents(logger as Test.Logger) as Boolean {
    Application.Storage.setValue("loc", [21.4225d, 39.8262d]);
    var v = new AlarmView();
    var now = Time.now().value();
    v.ring([0, now]);
    v.tick();
    Test.assert(v.gpsOn && v.pace(now) == 1);
    v.movedAt = now - LOUD_SECS - 1;
    v.tick();
    Test.assertMessage(!v.gpsOn && v.ringing != null, "GPS should rest, the alarm should not");
    v.steps0 -= WALK_STEPS; // as if you took 5 steps
    v.tick();
    Test.assertMessage(v.gpsOn, "steps should wake GPS");
    v.stop(true);
    v.ringing = null;
    v.next = [0, now + 1000];
    Test.assertEqual(v.pace(now), 60 - now % 60);
    v.next = [0, now + 47];
    Test.assertEqual(v.pace(now), 60 - now % 60 < 2 ? 60 - now % 60 : 2);
    v.next = [0, now + 30];
    Test.assertEqual(v.pace(now), 1);
    v.timer.stop();
    return true;
}

// Indoors: with no GPS start point, 30 steps stop the alarm straight away. With one and a live signal, steps alone don't.
(:test)
function stepsStopItWithoutGps(logger as Test.Logger) as Boolean {
    Application.Storage.setValue("loc", [21.4225d, 39.8262d]);
    Application.Properties.setValue("Stop", 1); // "Walk 10 m": GPS decides
    var v = new AlarmView();
    var now = Time.now().value();
    v.ring([0, now]);
    Application.Properties.setValue("Stop", 0); // the rule is fixed once it rings; back to the default for the other tests
    v.steps0 -= NO_GPS_STEPS - 1;
    v.tick();
    Test.assertMessage(v.ringing != null && v.ringing[1] == now, "29 steps stopped it");
    v.steps0 -= 1;
    v.tick();
    Test.assertMessage(v.ringing == null || v.ringing[1] != now, "30 steps with no GPS didn't stop it");
    Application.Properties.setValue("Stop", 1);
    v.ring([0, now]);
    Application.Properties.setValue("Stop", 0);
    v.walk.dist = 0.0; // GPS knows where you started and still has a signal
    v.steps0 -= NO_GPS_STEPS;
    v.tick();
    Test.assertMessage(v.ringing != null && v.ringing[1] == now, "steps stopped it while GPS was measuring");
    v.fixAt = now - NO_GPS_SECS; // the signal went
    v.tick();
    Test.assertMessage(v.ringing == null || v.ringing[1] != now, "30 steps after the signal went didn't stop it");
    v.timer.stop();
    return true;
}

// The settings change the alarm: the walk gets longer, "30 steps" never turns GPS on, "vibrate only" plays no tone.
(:test)
function settingsChangeTheAlarm(logger as Test.Logger) as Boolean {
    Application.Storage.setValue("loc", [21.4225d, 39.8262d]);
    var v = new AlarmView();
    var now = Time.now().value();
    v.ring([0, now]); // the default, "10 m or 30 steps"
    v.walk.dist = 0.0; // GPS is measuring, and says you haven't moved
    v.steps0 -= NO_GPS_STEPS;
    v.tick();
    var both = v.ringing == null || v.ringing[1] != now;
    Application.Properties.setValue("Stop", 2);
    v.ring([0, now]);
    var far = v.walk.need == 20 && v.stepGoal == 60 && v.gpsOn;
    v.stop(false);
    Application.Properties.setValue("Stop", 4);
    Application.Properties.setValue("Sound", VIBE_ONLY);
    v.ring([0, now]);
    var noGps = !v.gpsOn;
    var silent = v.toneUntil == 0;
    v.steps0 -= WALK_STEPS; // steps must not wake GPS
    v.tick();
    noGps = noGps && !v.gpsOn && v.ringing != null && v.ringing[1] == now;
    v.steps0 -= NO_GPS_STEPS;
    v.tick();
    var stopped = v.ringing == null || v.ringing[1] != now;
    v.timer.stop();
    Application.Properties.setValue("Stop", 0); // back to the defaults before any assert: the simulator keeps settings between runs
    Application.Properties.setValue("Sound", 0);
    Test.assertMessage(both, "10 m or 30 steps: 30 steps didn't stop it");
    Test.assertMessage(far, "Walk 20 m didn't set a 20 m walk");
    Test.assertMessage(noGps, "30 steps, no GPS turned GPS on");
    Test.assertMessage(silent, "Vibrate only played a tone");
    Test.assertMessage(stopped, "30 steps didn't stop a steps-only alarm");
    Test.assertEqual(settings().size(), 6);
    Test.assertMessage(SOUND_NAMES.size() == TONES.size() + 1 && TUNES.size() == TONES.size() - 2 && SOUND_NAMES[VIBE_ONLY].equals("Vibrate only"), "sound lists out of step");
    // Not played here one after another: tunes started back to back crash the simulator.
    return true;
}

// The week screen: logged prayers show as prayed, gaps since the first log as missed, the time before it as nothing,
// and the prayer whose time it is as due. A week on, old days have slid off.
(:test)
function weekRemembersPrayers(logger as Test.Logger) as Boolean {
    Application.Storage.setValue("loc", [21.4225d, 39.8262d]);
    var keys = ["log", "logDay", "since"];
    for (var i = 0; i < 3; i++) {
        Application.Storage.deleteValue(keys[i]);
    }
    var v = new AlarmView();
    v.timer.stop();
    var now = Time.now().value();
    v.mark(100, 3); // Maghrib, two days ago
    v.mark(101, 0); // Fajr, yesterday
    v.mark(102, 1); // Dhuhr, today
    v.win = [2, now - 60, now + 3600]; // it is Asr
    v.prayed = null;
    var c = v.cells(now, 102);
    var got = [c[4 * 5 + 2], c[4 * 5 + 3], c[4 * 5 + 4], c[5 * 5 + 0], c[5 * 5 + 1], c[6 * 5 + 0], c[6 * 5 + 1], c[6 * 5 + 2], c[6 * 5 + 3], c[0]];
    var want = [0, 1, 2, 1, 2, 2, 1, 3, 0, 0];
    v.mark(108, 4);
    var later = v.cells(now, 108);
    for (var i = 0; i < 3; i++) {
        Application.Storage.deleteValue(keys[i]); // before any assert: the simulator keeps storage between runs
    }
    for (var i = 0; i < want.size(); i++) {
        Test.assertMessage(got[i] == want[i], "dot " + i + " was " + got[i] + ", not " + want[i]);
    }
    Test.assertMessage(later[0 * 5 + 1] == 1 && later[6 * 5 + 4] == 1 && later[3 * 5 + 0] == 2, "a week on, the log didn't slide");
    return true;
}

// Fajr and Isha of each method in Mecca on 2026-12-19, from api.aladhan.com.
(:test)
function methodsMatchReference(logger as Test.Logger) as Boolean {
    var want = [[1797648420, 1797695280], [1797647580, 1797695880], [1797647220, 1797696000], [1797647580, 1797696120], [1797647460, 1797696780],
        [1797647220, 1797696780], [1797647580, 1797696000], [1797647580, 1797696780], [1797647040, 1797696120], [1797649260, 1797694500]];
    Test.assert(Prayer.METHODS.size() == want.size() && Prayer.METHOD_NAMES.size() == want.size());
    for (var i = 0; i < want.size(); i++) {
        var t = Prayer.times(21.4225d, 39.8262d, 1797638400, Prayer.METHODS[i][0], Prayer.METHODS[i][1], 1);
        var a = t[0] - want[i][0];
        var b = t[4] - want[i][1];
        Test.assertMessage(a < 90 && a > -90 && b < 90 && b > -90, Prayer.METHOD_NAMES[i] + " off by " + a + "s, " + b + "s");
    }
    return true;
}

// Corrections move a prayer without losing that it was logged or walked off, and a switched-off prayer doesn't ring.
(:test)
function eachPrayerItsOwnWay(logger as Test.Logger) as Boolean {
    Application.Storage.setValue("loc", [21.4225d, 39.8262d]);
    Application.Storage.deleteValue("adjust");
    Application.Storage.deleteValue("off");
    var v = new AlarmView();
    v.timer.stop();
    var k = v.win[0];
    var start = v.win[1];
    Application.Storage.setValue("prayed", start);
    Application.Storage.setValue("done", start);
    var d = new PrayerDelegate(v, k, null, null);
    d.by = -40;
    v.retime(d.method(:shift));
    var kept = Prayer.same(v.prayed, start - 2400) && v.win[0] == k && v.win[1] == start - 2400;
    var walked = Prayer.isDone([k, start - 2400]);
    v.retime(d.method(:shift));
    var most = Prayer.adjust()[k];
    var rows = v.dayRows(Time.now().value(), v.dayOf(start));
    Application.Storage.deleteValue("done");
    Application.Storage.setValue("off", 1 << k);
    var off = !Prayer.rings(k) && Prayer.rings((k + 1) % 5) && Prayer.isDone([k, start]);
    var keys = ["adjust", "off", "prayed"];
    for (var i = 0; i < 3; i++) {
        Application.Storage.deleteValue(keys[i]); // before any assert: the simulator keeps storage between runs
    }
    if (v.ringing != null) {
        v.stop(false);
    }
    v.timer.stop();
    Test.assertMessage(kept, "a correction lost the logged prayer");
    Test.assertMessage(walked, "a correction would ring a finished alarm again");
    Test.assertEqual(most, -60);
    Test.assert(rows.size() == 6 && rows[1][0].equals("Sunrise"));
    Test.assertMessage(off, "switching one prayer off");
    return true;
}

// Live steps: a walk is counted step by step, lying still, one arm move and a fast buzz are not, and the live count alone
// can't stop the alarm until the watch's own count agrees.
(:test)
function everyStepCounts(logger as Test.Logger) as Boolean {
    var s = new Stepper();
    var half = 0;
    for (var i = 0; i < 250; i++) { // 10 s of walking, 2 steps a second
        s.add(1000 + 250 * Math.sin(i * 2 * Math.PI / 12.5), i * 40);
        if (i == 124) {
            half = s.count;
        }
    }
    Test.assertMessage(s.count >= 18 && s.count <= 21, "20 steps counted as " + s.count);
    Test.assertMessage(half >= 8 && half <= 11, "10 steps counted as " + half);
    s = new Stepper();
    for (var i = 0; i < 250; i++) {
        s.add(1000 + (i % 2 == 0 ? 120 : -120) + (i == 100 ? 900 : 0), i * 40); // fast shaking, and one knock
    }
    Test.assertMessage(s.count == 0, "shaking counted as " + s.count + " steps");
    // The alarm: a strong pulse every half second for 1.6 s, every 4 s, reaching the sensor 0.3 s late. Lying still, then walking.
    s = new Stepper();
    var still = 0;
    for (var i = 0; i < 1000; i++) {
        var at = i * 40;
        if (i % 100 == 0 && !s.walking()) {
            s.buzzAt = at;
        }
        var t = at - s.buzzAt - 300;
        var pulse = t >= 0 && t < 1600 && t % 500 < 400 ? 600 : 0;
        s.add(1000 + pulse + (i < 500 ? 0 : 250 * Math.sin(i * 2 * Math.PI / 12.5)), at);
        if (i == 499) {
            still = s.count;
        }
    }
    Test.assertMessage(still == 0, "the buzz counted as " + still + " steps");
    Test.assertMessage(s.count >= 32 && s.count <= 41, "40 steps under the alarm counted as " + s.count);
    Application.Storage.setValue("loc", [21.4225d, 39.8262d]);
    var v = new AlarmView();
    v.timer.stop();
    v.stepGoal = 30;
    v.stepper.count = 40;
    Test.assertEqual(v.liveSteps(0), 29);
    Test.assertEqual(v.liveSteps(5), 40);
    v.stepper.count = 3;
    Test.assertEqual(v.liveSteps(20), 20);
    if (v.ringing != null) {
        v.stop(false);
        v.timer.stop();
    }
    return true;
}

// A streak grows when the prayer before was logged too (even if a new location nudged its time) and restarts after a miss.
(:test)
function streakCountsPrayersInARow(logger as Test.Logger) as Boolean {
    Application.Storage.setValue("loc", [21.4225d, 39.8262d]);
    var v = new AlarmView();
    v.timer.stop();
    var asr = Prayer.find(1797590000, true);
    var dhuhr = Prayer.find(asr[1] - 1, false);
    v.streak = 4;
    v.prayed = dhuhr[1] + 20;
    Test.assertEqual(v.streakAfter(asr[1]), 5);
    v.prayed = dhuhr[1] - 20000; // Dhuhr was missed
    Test.assertEqual(v.streakAfter(asr[1]), 1);
    v.prayed = null;
    Test.assertEqual(v.streakAfter(asr[1]), 1);
    // Shown on the week screen: alive while the last prayer or this one is logged, gone once one passed unlogged.
    v.win = [2, asr[1], asr[1] + 9000];
    v.prayed = dhuhr[1];
    Test.assertEqual(v.liveStreak(), 4);
    v.prayed = asr[1];
    Test.assertEqual(v.liveStreak(), 4);
    v.prayed = dhuhr[1] - 20000;
    Test.assertMessage(v.liveStreak() == 0, "a missed prayer should end the streak on screen");
    // The widest heading still fits every look.
    Looks.streak = 9999;
    Looks.cut = false;
    var w = System.getDeviceSettings().screenWidth;
    var dc = Graphics.createBufferedBitmap({:width => w, :height => w}).get().getDc();
    for (var look = 0; look < 4; look++) {
        Looks.draw(dc, look, Looks.PRAYED, 2, 0.5, "52m", Looks.line(2, Looks.PRAYED, 0), "MAGHRIB AT 12:40", "12:40");
        var font = look == 0 ? Graphics.FONT_MEDIUM : Graphics.FONT_TINY;
        var head = dc.getTextWidthInPixels("9999", font) + Graphics.getFontHeight(font); // the number, and room for its flame
        Test.assertMessage(head <= w * (look == 0 ? 180 : 184) / 260, "streak heading too wide in look " + look);
    }
    Test.assertMessage(!Looks.cut, "a line was cut short");
    Looks.streak = 0;
    if (v.ringing != null) {
        v.stop(false);
        v.timer.stop();
    }
    return true;
}

// The glance draws at its real size, with and without a location, and the longest wait clears the streak.
(:test)
function glanceFits(logger as Test.Logger) as Boolean {
    var w = System.getDeviceSettings().screenWidth * 66 / 100; // the strip both watches give it
    var dc = Graphics.createBufferedBitmap({:width => w, :height => w * 43 / 100}).get().getDc();
    Application.Storage.deleteValue("loc");
    new PrayerGlance().onUpdate(dc);
    Application.Storage.setValue("loc", [21.4225d, 39.8262d]);
    new PrayerGlance().onUpdate(dc);
    Test.assertEqual(Prayer.short(86340), "23h 59m");
    Test.assertEqual(Prayer.short(61), "2m");
    var wide = dc.getTextWidthInPixels("in 23h 59m", Graphics.FONT_GLANCE);
    var flame = Graphics.getFontHeight(Graphics.FONT_GLANCE) * 0.72 * 0.84 + Looks.px(4) + dc.getTextWidthInPixels("999", Graphics.FONT_GLANCE);
    Test.assertMessage(wide < w * 0.82 - flame / 2 && w * 0.82 + flame / 2 <= w, "text " + wide + " px, streak " + flame + " px");
    return true;
}
