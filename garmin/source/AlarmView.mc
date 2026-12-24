import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Attention;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.Sensor;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.Timer;
import Toybox.WatchUi;

// The choices on the settings menu (hold UP), in the order the "Stop" and "Sound" settings number them.
const STOP_NAMES = ["10 m or 30 steps", "Walk 10 m", "Walk 20 m", "Walk 50 m", "30 steps, no GPS"];
const STOP_M = [10, 10, 20, 50, 0]; // metres you must walk to stop the alarm; 0: steps only, GPS stays off
const SOUND_NAMES = ["Athan + alarm", "Athan only", "Classic", "Alarm", "Loud beep", "Canary", "Vibrate only"];
const TONES = [Attention.TONE_ALARM, Attention.TONE_ALARM, Attention.TONE_ALARM, Attention.TONE_ALARM, Attention.TONE_LOUD_BEEP, Attention.TONE_CANARY];
const VIBE_ONLY = 6;
// Tunes for "Classic" to "Canary", as [pitch, ms, ...], each under the 2 s between beats. Garmin's built-in tones are reported
// silent on some Forerunners while tunes play, so every choice has a tune and takes turns with its built-in tone.
const TUNES = [[3800, 200, 4400, 200, 3800, 200, 4400, 300],
    [2700, 150, 3500, 150, 2700, 150, 3500, 150, 2700, 150, 3500, 150, 2700, 150, 3500, 300],
    [3200, 900],
    [3000, 60, 3500, 60, 4000, 60, 4500, 120, 3000, 60, 3500, 60, 4000, 60, 4500, 120, 3000, 60, 3500, 60, 4000, 60, 4500, 120]];
const SETTLE_FIXES = 5;   // skip the first GPS fixes: a fresh fix jumps around while it settles
const ANCHOR_FIXES = 3;   // the next ones are averaged into where you started, so one bad fix can't set it
const FAR_FIXES = 3;      // fixes in a row past the distance, so one stray fix can't stop it
const WALK_STEPS = 5;     // steps you must also have taken: GPS can drift 10 m while you lie still, your feet can't
const NO_GPS_SECS = 90;   // with no GPS start point yet, or the signal gone for this long (indoors)...
const NO_GPS_STEPS = 30;  // ...this many steps stop a 10 m alarm instead, about twice the distance (3 steps a metre for the longer walks)
// The watch has a beeper, not a speaker, so it can't play a recorded athan. These are the nearest it gets: the rise-and-hold
// shape of the opening "Allahu Akbar" as [pitch in Hz, length in ms], said twice, the second time higher, as the athan does.
// shortcut: pitched by ear on a computer, not on the watch's beeper; double every pitch if it comes out too quiet.
const ATHAN = [[1175, 300, 1760, 1000, 1760, 250, 1865, 250, 1760, 800],
    [1760, 300, 2349, 1100, 2349, 200, 2489, 200, 2349, 200, 2093, 250, 1865, 250, 1760, 900]];
// The buzz shakes the motion sensor at walking pace, so motion is ignored for this long from its start: the 1.6 s it lasts,
// and some for the sensor's delay. It comes every 4 s, which leaves 2 s to notice three steps.
const SHAKE_MS = 2000;
const LOUD_SECS = 900;    // full alarm for 15 min, then one buzz every 30 s, so it can't drain the battery

// Round `beat` of sound choice `snd`: its tune (athan phrase `phrase`, or its own) when it is the tune's turn, else its tone.
// True if it was an athan phrase, which runs for about 4 s. Beat 4 is a tune's turn for every choice that has one.
function playSound(snd, beat, phrase) {
    if (snd == VIBE_ONLY || !(Attention has :playTone)) {
        return false;
    }
    var turn = snd == 1 || (snd == 0 ? beat % 3 == 1 : beat % 2 == 0);
    if (!turn || !(Attention has :ToneProfile)) {
        Attention.playTone(TONES[snd]);
        return false;
    }
    var notes = snd < 2 ? ATHAN[phrase % 2] : TUNES[snd - 2];
    var tones = [];
    for (var i = 0; i < notes.size(); i += 2) {
        tones.add(new Attention.ToneProfile(notes[i], notes[i + 1]));
    }
    Attention.playTone({:toneProfile => tones});
    return snd < 2;
}

// Counts steps from the motion sensor as they happen: the watch's own count reaches apps in lumps of 10 or 20.
class Stepper {
    var count = 0;
    var run = 0;     // steps in the current rhythm
    var gap = 99;    // samples since the last step
    var up = false;  // on the high side of a step
    var slow = null; // average pull, about 1 G
    var fast = 0.0;  // the pull with fast shaking smoothed out
    var buzzAt = -SHAKE_MS; // when the alarm last buzzed, in ms

    // Three steps in rhythm, the last under 1.5 s ago.
    function walking() {
        return run >= 3 && gap <= 38;
    }

    // One sample of total pull in milli-G, 25 a second, taken at `at` ms.
    // shortcut: the 60 milli-G bump that makes a step is not tuned on a real wrist; change it if walks count too low or high.
    function add(g, at) {
        if (at >= buzzAt && at - buzzAt < SHAKE_MS) {
            run = 0;
            gap = 99;
            up = false;
            return;
        }
        if (slow == null) {
            slow = g;
            fast = g;
        }
        slow += (g - slow) * 0.04;
        fast += (g - fast) * 0.35;
        gap++;
        if (up) {
            up = fast > slow;
        } else if (fast > slow + 60 && gap >= 7) { // no two steps within 0.28 s
            up = true;
            run = gap <= 38 ? run + 1 : 1; // 1.5 s without a step ends the rhythm
            gap = 0;
            // One bump is just an arm moving. The third in rhythm is walking, and counts the two before it.
            count += run == 3 ? 3 : (run > 3 ? 1 : 0);
        }
    }
}

// Decides when you have walked off. Apart from the view so the tests can feed it fixes.
class Walk {
    var fixes = 0;
    var far = 0;
    var anchor = null; // where you stood when the alarm started, radians
    var dist = null;   // metres from the anchor, null until the anchor is set
    var need = 10;     // metres to walk

    // p: [lat, lon] in radians, or null for a fix too poor to use. steps: taken since the alarm started, null if unknown.
    // True once you are `need` metres away.
    function fix(p, steps) {
        if (p == null) {
            far = 0;
            return false;
        }
        fixes++;
        if (fixes <= SETTLE_FIXES) {
            return false;
        }
        if (fixes <= SETTLE_FIXES + ANCHOR_FIXES) {
            if (anchor == null) {
                anchor = [0.0d, 0.0d];
            }
            anchor[0] += p[0] / ANCHOR_FIXES;
            anchor[1] += p[1] / ANCHOR_FIXES;
            if (fixes == SETTLE_FIXES + ANCHOR_FIXES) {
                dist = 0.0;
            }
            return false;
        }
        // Flat-earth distance is exact enough over 10 m.
        var x = (p[1] - anchor[1]) * Math.cos((p[0] + anchor[0]) / 2);
        var y = p[0] - anchor[0];
        dist = Math.sqrt(x * x + y * y) * 6371000;
        far = dist >= need ? far + 1 : 0;
        return far >= FAR_FIXES && (steps == null || steps >= WALK_STEPS);
    }
}

class AlarmView extends WatchUi.View {
    var timer;
    var next = null;      // [index, epoch] of the next prayer
    var ringing = null;   // [index, epoch] of the prayer ringing now
    var ringStart = 0;
    var walk = null;      // the walk-off check for the alarm ringing now
    var fixAt = 0;        // when the last usable GPS fix came
    var steps0 = null;    // the watch's step count when the alarm started
    var buzzNext = 0;     // when to sound again
    var beat = 0;
    var litAt = 0;        // when the screen was last lit
    var warm = false;     // GPS already switched on for the coming alarm
    var shownMin = 0;     // minute on screen, so the idle clock redraws once a minute
    var win = null;       // [index, start, end] of the prayer whose time it is
    var prayed = null;    // start of the last prayer logged with START
    var streak = 0;       // prayers logged in a row, up to that one
    var buzzLevel = 0;    // highest urgency already buzzed for this prayer
    var buzzAt = 0;
    var gpsOn = false;
    var movedAt = 0;      // when the step count last changed during this alarm
    var seen = 0;         // the step count then
    var restSteps = 0;    // the step count when GPS went to rest
    var toneUntil = 0;    // when the athan phrase playing now ends
    var phrase = 0;       // athan phrases played, to take the two in turn
    var metres = 10;      // this alarm's rule: metres to walk, 0 for steps only
    var stepper = new Stepper();
    var stepGoal = NO_GPS_STEPS; // steps that stop this alarm when GPS can't
    var either = false;   // "10 m or 30 steps": the steps stop it even while GPS is measuring
    var page = 0;         // DOWN goes round: 0 the main screen, 1 the day's times, 2 the week

    function initialize() {
        View.initialize();
        prayed = Application.Storage.getValue("prayed");
        var s = Application.Storage.getValue("streak");
        streak = s == null ? 0 : s;
        locate();
        refresh();
        timer = new Timer.Timer();
        timer.start(method(:tick), 1000, false);
    }

    // Prayer times only need the city, so the watch's last known position is enough.
    function locate() {
        var info = Position.getInfo();
        if (info.position != null && info.accuracy != Position.QUALITY_NOT_AVAILABLE) {
            Application.Storage.setValue("loc", info.position.toDegrees());
        } else if (Application.Storage.getValue("loc") == null) {
            Position.enableLocationEvents(Position.LOCATION_ONE_SHOT, method(:onFirstFix));
        }
    }

    function onFirstFix(info as Position.Info) as Void {
        if (info.position != null && info.accuracy != Position.QUALITY_NOT_AVAILABLE && ringing == null) {
            Application.Storage.setValue("loc", info.position.toDegrees());
            refresh();
            WatchUi.requestUpdate();
        }
    }

    // Ring for a prayer that started in the last hour and wasn't walked off yet (the app was reopened).
    function refresh() {
        var now = Time.now().value();
        if (ringing == null) {
            var last = Prayer.find(now, false);
            if (last != null && now < last[1] + Prayer.RING_WINDOW && !Prayer.isDone(last)) {
                ring(last);
            }
        }
        next = Prayer.find(now, true);
        win = Prayer.window(now);
    }

    // 0-3 urgency, Looks.PRAYED or Looks.MISSED (Fajr after sunrise, not logged); null before the first location.
    function stage(now) {
        if (win == null) {
            return null;
        }
        return Prayer.same(prayed, win[1]) ? Looks.PRAYED : Looks.level(win[1], win[2], now);
    }

    // The streak once the prayer starting at `start` is logged: one more if the prayer before it was logged too, else 1.
    function streakAfter(start) {
        var prev = Prayer.find(start - 1, false);
        return prev != null && Prayer.same(prayed, prev[1]) ? streak + 1 : 1;
    }

    function liveStreak() {
        return Prayer.liveStreak(win, prayed, streak);
    }

    // A short buzz as each urgency level starts, then every 10 min in the warning and every 2 min in the last call.
    function nudge(now) {
        var st = stage(now);
        if (st == null || st < 1 || st > 3 || !Prayer.rings(win[0])) {
            return;
        }
        if (st > buzzLevel || (st >= 2 && now - buzzAt >= (st == 2 ? 600 : 120))) {
            buzzLevel = st;
            buzzAt = now;
            if (Attention has :vibrate) {
                Attention.vibrate([new Attention.VibeProfile(100, 400), new Attention.VibeProfile(0, 200), new Attention.VibeProfile(100, 400)]);
            }
            if (Attention has :playTone && !quiet()) {
                Attention.playTone(Attention.TONE_ALERT_HI);
            }
        }
    }

    // Runs a change to the prayer times. The last prayer logged and the last alarm walked off are remembered by their time,
    // so both move along with it: otherwise a new method would end the streak or ring again.
    function retime(change) {
        var keys = ["prayed", "done"];
        var was = [null, null];
        for (var i = 0; i < 2; i++) {
            var t = Application.Storage.getValue(keys[i]);
            var p = t == null ? null : Prayer.find(t + 599, false);
            was[i] = p != null && Prayer.same(t, p[1]) ? p : null;
        }
        change.invoke();
        for (var i = 0; i < 2; i++) {
            var p = was[i] == null ? null : Prayer.scan(was[i][1] + 21600, false, was[i][0], was[i][0] + 1);
            if (p != null) {
                Application.Storage.setValue(keys[i], p[1]);
            }
        }
        prayed = Application.Storage.getValue("prayed");
        refresh();
        WatchUi.requestUpdate();
    }

    // Prayer k in the settings: "5:52, +3 min, alarm on".
    function about(k) {
        var t = Prayer.on(dayOf(Time.now().value()) * 86400);
        var a = Prayer.adjust()[k];
        return (t == null || t[k] == null ? "--" : clock(t[k])) + (a == 0 ? "" : (a > 0 ? ", +" : ", ") + a + " min")
            + (Prayer.rings(k) ? ", alarm on" : ", alarm off");
    }

    // The day's times for the list screen: [name, time, dot as in cells() or null, rings], with sunrise after Fajr.
    function dayRows(now, today) {
        var t = Prayer.on(today * 86400);
        var dots = cells(now, today).slice(30, 35);
        var rows = [];
        for (var k = 0; k < 5; k++) {
            rows.add([Prayer.NAMES[k], t[k] == null ? "--" : clock(t[k]), dots[k], Prayer.rings(k)]);
            if (k == 0) {
                rows.add(["Sunrise", t[5] == null ? "--" : clock(t[5]), null, true]);
            }
        }
        return rows;
    }

    // A day number for the week screen: days since 1970 on the watch's clock.
    function dayOf(t) {
        return (t + System.getClockTime().timeZoneOffset) / 86400;
    }

    // Remembers prayer k of `day` as prayed. "log" holds the last 7 days, a bit a prayer, newest last; "logDay" is the newest
    // day; "since" is the first prayer ever logged (day * 5 + k), so the time before the app isn't shown as missed.
    function mark(day, k) {
        var log = Application.Storage.getValue("log") as Array?;
        var last = Application.Storage.getValue("logDay");
        if (log == null || day - last >= 7) {
            log = [0, 0, 0, 0, 0, 0, 0];
            last = day;
        }
        for (; last < day; last++) {
            log = log.slice(1, null);
            log.add(0);
        }
        if (last - day < 7) {
            log[6 - (last - day)] |= 1 << k;
        }
        Application.Storage.setValue("log", log);
        Application.Storage.setValue("logDay", last);
        if (Application.Storage.getValue("since") == null) {
            Application.Storage.setValue("since", day * 5 + k);
        }
    }

    // The week screen's 35 dots, a column a day ending at `today`, Fajr first: 0 nothing to show (not due yet, or before
    // the first prayer ever logged), 1 prayed, 2 missed, 3 due now.
    function cells(now, today) {
        var log = Application.Storage.getValue("log") as Array?;
        var last = Application.Storage.getValue("logDay");
        var since = Application.Storage.getValue("since");
        var missed = stage(now) == Looks.MISSED;
        var out = [];
        for (var c = 0; c < 7; c++) {
            var d = today - 6 + c;
            var i = log == null ? -1 : 6 - (last - d);
            var mask = i >= 0 && i < 7 ? log[i] : 0;
            for (var k = 0; k < 5; k++) {
                if (((mask >> k) & 1) == 1) {
                    out.add(1);
                } else if (d == today && win != null && k == win[0] && !missed) {
                    out.add(3);
                } else if (since != null && d * 5 + k >= since && (d < today || (win != null && k <= win[0]))) {
                    out.add(2);
                } else {
                    out.add(0);
                }
            }
        }
        return out;
    }

    // The prayer START would log: the one whose time it is, or Fajr late after sunrise. Null while ringing: only walking stops the alarm.
    function toLog() {
        var st = stage(Time.now().value());
        return ringing != null || st == null || st == Looks.PRAYED ? null : win;
    }

    // start: the prayer the question was about, so a yes given after its time ran out can't log the next one.
    function logPrayed(start) {
        var w = toLog();
        if (w == null || w[1] != start) {
            return;
        }
        streak = streakAfter(start);
        prayed = start;
        Application.Storage.setValue("prayed", prayed);
        Application.Storage.setValue("streak", streak);
        mark(dayOf(start), w[0]);
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(50, 150)]);
        }
        WatchUi.requestUpdate();
    }

    function tick() as Void {
        var now = Time.now().value();
        if (ringing != null) {
            var w = walked();
            if (now >= ringing[1] + Prayer.RING_WINDOW) {
                stop(false); // an hour in: give up, the reminder buzzes carry on
            } else {
                rest(now, w);
                if (w != null && liveSteps(w) >= stepGoal && (either || bySteps(now, w))) {
                    stop(true);
                } else if (now >= buzzNext) {
                    buzz(now);
                }
            }
        } else if (next != null && now >= next[1]) {
            if (Prayer.rings(next[0])) {
                ring(next);
            }
            refresh();
        } else {
            if (next != null && !warm && next[1] - now <= 45) {
                warm = true;
                if (Prayer.rings(next[0]) && STOP_M[Application.Properties.getValue("Stop")] > 0) {
                    gps(); // a head start, so the fix is ready when the alarm rings
                }
            }
            nudge(now);
        }
        // Idle, the screen only changes once a minute: redraw then, to save battery while it stays open all day.
        if (ringing != null || win == null || now / 60 != shownMin) {
            WatchUi.requestUpdate();
        }
        timer.start(method(:tick), pace(now) * 1000, false);
    }

    // Seconds until the next tick. Idle, nothing changes until the minute turns or GPS warms up 45 s before the next prayer,
    // so the watch can sleep in between instead of waking every second, all day and night.
    function pace(now) {
        if (ringing != null || win == null) {
            return 1;
        }
        var s = 60 - now % 60;
        if (next != null && next[1] - 45 - now < s) {
            s = next[1] - 45 - now;
        }
        return s < 1 ? 1 : s;
    }

    // GPS is the alarm's big battery cost. After 15 min with no steps (asleep, driving, watch on the desk) it rests,
    // and starts again as soon as you walk.
    function rest(now, w) {
        if (w == null || metres == 0) {
            return; // no step count to wake it by: GPS stays on. Steps only: it was never on
        }
        if (w != seen) {
            seen = w;
            movedAt = now;
        }
        if (gpsOn && now - movedAt >= LOUD_SECS) {
            Position.enableLocationEvents(Position.LOCATION_DISABLE, null);
            gpsOn = false;
            restSteps = w;
        } else if (!gpsOn && (w - restSteps >= WALK_STEPS || w < restSteps)) {
            fixAt = now; // GPS gets its 90 s again before steps alone may stop the alarm
            gps();
        }
    }

    // Steps count instead of metres while GPS can't measure the walk: it has no start point yet, or lost the signal.
    // Not "no fix for 90 s" alone: indoors a stray weak fix kept restarting that clock, and the alarm could never be stopped.
    function bySteps(now, w) {
        return w != null && (metres == 0 || (gpsOn && (walk.dist == null || now - fixAt >= NO_GPS_SECS)));
    }

    function quiet() {
        return Application.Properties.getValue("Sound") == VIBE_ONLY;
    }

    function ring(p) {
        var now = Time.now().value();
        ringing = p;
        ringStart = now;
        fixAt = now;
        movedAt = now;
        seen = 0;
        buzzLevel = 0;
        beat = 0;
        toneUntil = 0;
        phrase = 0;
        litAt = 0;
        warm = false;
        walk = new Walk();
        steps0 = ActivityMonitor.getInfo().steps;
        var rule = Application.Properties.getValue("Stop");
        either = rule == 0;
        metres = STOP_M[rule];
        if (metres == 0 && steps0 == null) {
            metres = 10; // the watch isn't counting steps: only GPS can stop it
        }
        walk.need = metres;
        stepGoal = metres == 0 ? NO_GPS_STEPS : metres * 3;
        stepper = new Stepper();
        buzz(now); // sound first: GPS can take its time
        try {
            Sensor.registerSensorDataListener(method(:onMotion), {:period => 1, :accelerometer => {:enabled => true, :sampleRate => 25}});
        } catch (e) {
            // no live steps: the watch's own count still works
        }
        if (metres > 0) {
            gps();
        } else {
            // Steps only. Off, in case it was warming up when the setting was changed.
            Position.enableLocationEvents(Position.LOCATION_DISABLE, null);
            gpsOn = false;
        }
    }

    function gps() {
        var opts = {:acquisitionType => Position.LOCATION_CONTINUOUS};
        // Every satellite system on both bands when the watch has them: steadier indoors and between buildings.
        if (Position has :hasConfigurationSupport && Position.hasConfigurationSupport(Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1_L5)) {
            opts[:configuration] = Position.CONFIGURATION_GPS_GLONASS_GALILEO_BEIDOU_L1_L5;
        }
        Position.enableLocationEvents(opts, method(:onFix));
        gpsOn = true;
    }

    function onMotion(data as Sensor.SensorData) as Void {
        var a = data.accelerometerData;
        if (a == null || a.x == null || a.y == null || a.z == null) {
            return;
        }
        var n = a.x.size();
        var end = System.getTimer();
        for (var i = 0; i < n; i++) {
            stepper.add(Math.sqrt(a.x[i] * a.x[i] + a.y[i] * a.y[i] + a.z[i] * a.z[i]), end - (n - 1 - i) * 40);
        }
    }

    // Steps to show, and to stop the alarm by. w: the watch's own count. The live count runs ahead of it, but can't reach
    // the goal until the watch agrees you are walking.
    function liveSteps(w) {
        var n = stepper.count;
        if (w < WALK_STEPS && n >= stepGoal) {
            n = stepGoal - 1;
        }
        return n > w ? n : w;
    }

    // Steps since the alarm started, or null if the watch isn't counting.
    function walked() {
        var n = ActivityMonitor.getInfo().steps;
        if (n == null || steps0 == null) {
            return null;
        }
        return n >= steps0 ? n - steps0 : n; // the count restarts at midnight
    }

    // One round of the alarm. Each part is tried on its own, so one failing can't silence the others.
    function buzz(now) {
        buzzNext = now + (now - ringStart < LOUD_SECS ? 2 : 30);
        beat++;
        try {
            // Every other round, and not while you walk, so your steps can be felt. The sound goes on.
            if (Attention has :vibrate && (beat % 2 == 1 || now - ringStart >= LOUD_SECS) && !stepper.walking()) {
                stepper.buzzAt = System.getTimer();
                Attention.vibrate([new Attention.VibeProfile(100, 400), new Attention.VibeProfile(0, 100), new Attention.VibeProfile(100, 400),
                    new Attention.VibeProfile(0, 100), new Attention.VibeProfile(100, 600)]);
            }
        } catch (e) {
        }
        try {
            // "Athan + alarm": a phrase, then the watch's own alarm tone, in turn: the tune tells you what it is, the alarm
            // tone is the loud one. No new sound while a phrase is still playing, so it isn't cut short.
            var snd = Application.Properties.getValue("Sound");
            if (now >= toneUntil && playSound(snd, beat, phrase)) {
                phrase++;
                toneUntil = now + 4;
            }
        } catch (e) {
        }
        if (now - litAt >= 10) {
            litAt = now;
            try {
                Attention.backlight(true); // relight every 10 s: the watch refuses a screen held on for over a minute
            } catch (e) {
            }
        }
    }

    function onFix(info as Position.Info) as Void {
        if (ringing == null) {
            return;
        }
        var ok = info.position != null && info.accuracy >= Position.QUALITY_USABLE;
        if (ok) {
            fixAt = Time.now().value();
        }
        if (walk.fix(ok ? info.position.toRadians() : null, walked())) {
            Application.Storage.setValue("loc", info.position.toDegrees()); // a fresh location for the prayer times
            stop(true);
        }
        WatchUi.requestUpdate();
    }

    function stop(walkedOff) {
        Position.enableLocationEvents(Position.LOCATION_DISABLE, null);
        gpsOn = false;
        Sensor.unregisterSensorDataListener();
        Application.Storage.setValue("done", ringing[1]);
        ringing = null;
        walk = null;
        if (walkedOff && Attention has :playTone && !quiet()) {
            Attention.playTone(Attention.TONE_SUCCESS);
        }
        refresh();
        WatchUi.requestUpdate();
    }

    // A warning in place of the reminder line when the watch is set to stay quiet, or null.
    function muted() {
        var d = System.getDeviceSettings();
        if (d has :doNotDisturb && d.doNotDisturb) {
            return ["Do Not Disturb is on. The alarm may stay silent.", "DND IS ON"];
        }
        if (!d.tonesOn && !quiet()) {
            return ["Alert tones are off. The alarm will only vibrate.", "SOUND IS OFF"];
        }
        if (!d.vibrateOn) {
            return ["Vibration is off. The alarm will only beep.", "VIBRATION IS OFF"];
        }
        return null;
    }

    function clock(t) {
        var d = Gregorian.info(new Time.Moment(t), Time.FORMAT_SHORT);
        var h = d.hour;
        if (!System.getDeviceSettings().is24Hour) {
            h = h % 12 == 0 ? 12 : h % 12;
        }
        return Lang.format("$1$:$2$", [h, d.min.format("%02d")]);
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var now = Time.now().value();
        if (ringing != null) {
            var w = walked();
            var noGps = bySteps(now, w);
            Looks.alarm(dc, Prayer.NAMES[ringing[0]].toUpper(), noGps ? liveSteps(w) : walk.dist, noGps ? stepGoal : metres, noGps ? "STEPS" : "M",
                walk.dist == null ? 0 : (now - fixAt > 5 ? 1 : 2), now - ringStart, clock(now));
            return;
        }
        shownMin = now / 60;
        var st = stage(now);
        if (st == null) {
            Looks.locating(dc, clock(now), now % 12);
            return;
        }
        if (page > 0) {
            var today = dayOf(win[1]); // the day of the prayer whose time it is: after midnight, Isha still belongs to yesterday
            if (page == 1) {
                Looks.day(dc, dayRows(now, today), win[0] == 0 ? 0 : win[0] + 1, Prayer.METHOD_NAMES[Application.Properties.getValue("Method")], clock(now));
                return;
            }
            Looks.week(dc, cells(now, today), today, liveStreak());
            return;
        }
        // The alarm can only ring while this app is open, so it doubles as your clock and stays on screen.
        var left = Prayer.short(win[2] - now);
        var frac = st == Looks.MISSED ? 0 : (win[2] - now).toFloat() / (win[2] - win[1]);
        var nextAt = next == null ? null : Prayer.NAMES[next[0]].toUpper() + " AT " + clock(next[1]);
        var ln = muted();
        Looks.streak = streak;
        Looks.draw(dc, Application.Properties.getValue("Look"), st, win[0], frac, left,
            ln != null ? ln : Looks.line(win[0], st, Application.Properties.getValue("Reminders")), nextAt, clock(now));
    }
}

class AlarmDelegate extends WatchUi.BehaviorDelegate {
    var view;

    function initialize(v) {
        BehaviorDelegate.initialize();
        view = v;
    }

    // Back can't silence a ringing alarm (only walking can), and closing the app needs a yes,
    // because a closed app can't ring.
    function onBack() as Boolean {
        if (view.page != 0) {
            return turn(-view.page);
        }
        if (view.ringing == null) {
            WatchUi.pushView(new WatchUi.Confirmation("Alarms only ring while this is open. Close?"),
                new CloseConfirm(view), WatchUi.SLIDE_IMMEDIATE);
        }
        return true;
    }

    // DOWN or UP (or a swipe): the day's times, the week, and round again.
    function onNextPage() as Boolean {
        return turn(1);
    }

    function onPreviousPage() as Boolean {
        return turn(2);
    }

    function turn(by) {
        view.page = (view.page + by) % 3;
        WatchUi.requestUpdate();
        return true;
    }

    // START logs the prayer, after a yes. onKey, not onSelect, so a tap on the touchscreen can't start it by accident.
    function onKey(evt) as Boolean {
        if (evt.getKey() == WatchUi.KEY_ENTER) {
            var w = view.toLog();
            if (w != null) {
                WatchUi.pushView(new WatchUi.Confirmation("Prayed " + Prayer.NAMES[w[0]] + "?"), new PrayedConfirm(view, w[1]), WatchUi.SLIDE_IMMEDIATE);
            }
            return true;
        }
        return BehaviorDelegate.onKey(evt);
    }

    // Hold UP: the settings (also in Garmin Connect on the phone). Not while ringing: the rule can't be eased mid-alarm.
    function onMenu() as Boolean {
        if (view.ringing == null) {
            var m = new WatchUi.Menu2({:title => "Settings"});
            var all = settings();
            for (var i = 0; i < all.size(); i++) {
                m.addItem(new WatchUi.MenuItem(all[i][1], all[i][2][Application.Properties.getValue(all[i][0])], i, null));
            }
            m.addItem(new WatchUi.MenuItem("Each prayer", "Alarm and minutes", -1, null));
            WatchUi.pushView(m, new SettingsDelegate(view), WatchUi.SLIDE_UP);
        }
        return true;
    }
}

// The watch's settings menu: [property, title, choices] for each line.
function settings() {
    return [["Look", "Look", Looks.LOOK_NAMES], ["Reminders", "Reminders", Looks.STYLE_NAMES],
        ["Sound", "Sound", SOUND_NAMES], ["Stop", "To stop it", STOP_NAMES],
        ["Method", "Method", Prayer.METHOD_NAMES], ["Asr", "Asr", ["Standard", "Hanafi (later)"]]];
}

// Each press moves a setting on to its next choice.
class SettingsDelegate extends WatchUi.Menu2InputDelegate {
    var view;
    var id;
    var v;

    function initialize(vw) {
        Menu2InputDelegate.initialize();
        view = vw;
    }

    function save() as Void {
        Application.Properties.setValue(id, v);
    }

    function onSelect(item) as Void {
        if (item.getId() == -1) {
            var m = new WatchUi.Menu2({:title => "Each prayer"});
            for (var k = 0; k < 5; k++) {
                m.addItem(new WatchUi.MenuItem(Prayer.NAMES[k], view.about(k), k, null));
            }
            WatchUi.pushView(m, new PrayersDelegate(view), WatchUi.SLIDE_UP);
            return;
        }
        var s = settings()[item.getId() as Number];
        id = s[0];
        var names = s[2];
        v = (Application.Properties.getValue(id) + 1) % names.size();
        if (id.equals("Method") || id.equals("Asr")) {
            view.retime(method(:save));
        } else {
            save();
        }
        item.setSubLabel(names[v]);
        if (id.equals("Sound")) {
            playSound(v, 4, 0); // hear it as you choose
        }
        WatchUi.requestUpdate();
    }
}

// The five prayers, each with its own menu.
class PrayersDelegate extends WatchUi.Menu2InputDelegate {
    var view;

    function initialize(v) {
        Menu2InputDelegate.initialize();
        view = v;
    }

    function onSelect(item) as Void {
        var k = item.getId() as Number;
        var m = new WatchUi.Menu2({:title => Prayer.NAMES[k]});
        var names = ["Alarm on / off", "1 min later", "1 min earlier", "10 min later", "10 min earlier"];
        for (var i = 0; i < 5; i++) {
            m.addItem(new WatchUi.MenuItem(names[i], view.about(k), i, null));
        }
        WatchUi.pushView(m, new PrayerDelegate(view, k, m, item), WatchUi.SLIDE_UP);
    }
}

// One prayer: its alarm switch and minute correction. Every line shows the result, so you can match your mosque's time.
class PrayerDelegate extends WatchUi.Menu2InputDelegate {
    var view;
    var k;
    var menu;
    var parent; // this prayer's line in the menu before
    var by = 0;

    function initialize(v, prayer, m, item) {
        Menu2InputDelegate.initialize();
        view = v;
        k = prayer;
        menu = m;
        parent = item;
    }

    function shift() as Void {
        var a = Prayer.adjust();
        var n = a[k] + by;
        a[k] = n > 60 ? 60 : n < -60 ? -60 : n;
        Application.Storage.setValue("adjust", a);
    }

    function onSelect(item) as Void {
        var i = item.getId() as Number;
        if (i == 0) {
            var off = Application.Storage.getValue("off");
            Application.Storage.setValue("off", (off == null ? 0 : off) ^ (1 << k));
            view.refresh();
        } else {
            by = [1, -1, 10, -10][i - 1];
            view.retime(method(:shift));
        }
        for (var j = 0; j < 5; j++) {
            menu.getItem(j).setSubLabel(view.about(k));
        }
        parent.setSubLabel(view.about(k));
        WatchUi.requestUpdate();
    }
}

class CloseConfirm extends WatchUi.ConfirmationDelegate {
    var view;

    function initialize(v) {
        ConfirmationDelegate.initialize();
        view = v;
    }

    // Not if the alarm started while this question was up: only walking stops it.
    function onResponse(response) as Boolean {
        if (response == WatchUi.CONFIRM_YES && view.ringing == null) {
            Prayer.scheduleNext(0); // keep the backup prompt; exit() may skip onStop
            System.exit();
        }
        return true;
    }
}

class PrayedConfirm extends WatchUi.ConfirmationDelegate {
    var view;
    var start;

    function initialize(v, s) {
        ConfirmationDelegate.initialize();
        view = v;
        start = s;
    }

    function onResponse(response) as Boolean {
        if (response == WatchUi.CONFIRM_YES) {
            view.logPrayed(start);
        }
        return true;
    }
}
