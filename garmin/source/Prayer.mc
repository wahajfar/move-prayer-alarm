import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Time;
import Toybox.Time.Gregorian;

// Prayer times worked out on the watch (praytimes.org formulas), no phone or internet needed.
// When Fajr's or Isha's angle never happens (high latitude in summer) it falls back to the middle of the night.
(:background, :glance)
module Prayer {
    const NAMES = ["Fajr", "Dhuhr", "Asr", "Maghrib", "Isha"];
    // Calculation methods: [Fajr angle, Isha angle], checked against api.aladhan.com. An Isha over 30 is minutes after Maghrib.
    // Umm al-Qura's Isha is 120 minutes in Ramadan: use the minute correction then.
    const METHOD_NAMES = ["ISNA", "Muslim World League", "Egypt", "Karachi", "Umm al-Qura", "Gulf", "Kuwait", "Qatar", "Singapore", "France (UOIF)"];
    const METHODS = [[15, 15], [18, 17], [19.5, 17.5], [18, 18], [18.5, 90], [19.5, 90], [18, 17.5], [18, 90], [20, 18], [12, 12]];
    const DEG = 0.017453292519943295d;
    const RING_WINDOW = 3600; // an alarm you haven't walked off keeps going, and rings again when the app is reopened, for an hour

    function fix(a, b) {
        return a - b * Math.floor(a / b);
    }

    // [declination in radians, equation of time in hours], d days after J2000.
    function sun(d) {
        var g = fix(357.529d + 0.98560028d * d, 360) * DEG;
        var q = fix(280.459d + 0.98564736d * d, 360);
        var l = (q + 1.915d * Math.sin(g) + 0.020d * Math.sin(2 * g)) * DEG;
        var e = (23.439d - 0.00000036d * d) * DEG;
        var ra = Math.atan2(Math.cos(e) * Math.sin(l), Math.cos(l)) / DEG / 15;
        return [Math.asin(Math.sin(e) * Math.sin(l)), q / 15 - fix(ra, 24)];
    }

    // Solar hour when the sun is `angle` degrees below the horizon, or null if it never gets there.
    function angleTime(d0, lat, angle, t, before) {
        var s = sun(d0 + t);
        var noon = fix(12 - s[1], 24);
        var c = (-Math.sin(angle * DEG) - Math.sin(s[0]) * Math.sin(lat)) / (Math.cos(s[0]) * Math.cos(lat));
        if (c < -1 || c > 1) {
            return null;
        }
        var h = Math.acos(c) / DEG / 15;
        return before ? noon - h : noon + h;
    }

    // Epoch seconds of [Fajr, Dhuhr, Asr, Maghrib, Isha, sunrise] for the calendar day starting at `midnight` (UTC epoch).
    function times(lat, lon, midnight, fajrAngle, ishaAngle, asrFactor) {
        var d0 = midnight / 86400.0d - 10957.5d - lon / 360.0d;
        var r = lat * DEG;
        var sunrise = angleTime(d0, r, 0.833d, 6 / 24.0d, true);
        var sunset = angleTime(d0, r, 0.833d, 18 / 24.0d, false);
        var fajr = angleTime(d0, r, fajrAngle, 5 / 24.0d, true);
        var isha = ishaAngle <= 30 ? angleTime(d0, r, ishaAngle, 18 / 24.0d, false) : sunset == null ? null : sunset + ishaAngle / 60.0d;
        var dhuhr = fix(12 - sun(d0 + 0.5d)[1], 24);
        var s = sun(d0 + 13 / 24.0d);
        var z = r > s[0] ? r - s[0] : s[0] - r;
        var asr = angleTime(d0, r, -Math.atan(1 / (asrFactor + Math.tan(z))) / DEG, 13 / 24.0d, false);
        if (sunrise != null && sunset != null) {
            var half = (24 - sunset + sunrise) / 2;
            if (fajr == null || sunrise - fajr > half) {
                fajr = sunrise - half;
            }
            if (isha == null || isha - sunset > half) {
                isha = sunset + half;
            }
        }
        var out = [fajr, dhuhr, asr, sunset, isha, sunrise];
        for (var i = 0; i < 6; i++) {
            if (out[i] != null) {
                out[i] = midnight + ((out[i] - lon / 15) * 3600).toNumber();
            }
        }
        return out;
    }

    // [index, epoch] of the first prayer after `now` (next = true) or the last one at or before it.
    function find(now, next) {
        return scan(now, next, 0, 5);
    }

    // [index, start, end] of the prayer whose time it is: it ends when the next prayer starts, Fajr at sunrise.
    function window(now) {
        var last = find(now, false);
        var nxt = find(now, true);
        if (last == null || nxt == null) {
            return null;
        }
        var end = nxt[1];
        if (last[0] == 0) {
            var rise = scan(last[1], true, 5, 6);
            if (rise != null && rise[1] < end) {
                end = rise[1];
            }
        }
        return [last[0], last[1], end];
    }

    // times() for the calendar day starting at `midnight`, with your method and minute corrections. Null before the first location.
    function on(midnight) {
        var loc = Application.Storage.getValue("loc") as Array?;
        if (loc == null) {
            return null;
        }
        var m = METHODS[Application.Properties.getValue("Method")];
        var t = times(loc[0], loc[1], midnight, m[0], m[1], Application.Properties.getValue("Asr") + 1);
        for (var k = 0; k < 5; k++) {
            if (t[k] != null) {
                t[k] += adjust()[k] * 60;
            }
        }
        return t;
    }

    // Two start times of the same prayer. A new location moves a prayer's time a little, so they are compared loosely.
    function same(a, b) {
        return a != null && b != null && a - b < 600 && b - a < 600;
    }

    // The streak to show now: it is over as soon as a prayer's time passed without being logged, not only at the next log.
    // win: from window(). prayed: start of the last prayer logged. streak: prayers logged in a row, up to that one.
    function liveStreak(win, prayed, streak) {
        var prev = win == null ? null : find(win[1] - 1, false);
        return win != null && (same(prayed, win[1]) || (prev != null && same(prayed, prev[1]))) ? streak : 0;
    }

    // "1h 40m". Rounds up, so it never shows 0m while time is left.
    function short(secs) {
        var m = (secs + 59) / 60;
        return m >= 60 ? Lang.format("$1$h $2$m", [m / 60, m % 60]) : m + "m";
    }

    // Minutes added to each prayer, to match your mosque.
    function adjust() {
        var a = Application.Storage.getValue("adjust") as Array?;
        return a == null ? [0, 0, 0, 0, 0] : a;
    }

    // Whether prayer k rings. "off" has a bit for each prayer switched off.
    function rings(k) {
        var off = Application.Storage.getValue("off");
        return off == null || ((off >> k) & 1) == 0;
    }

    // Same as find, over entries from..to-1 of times() only (5..6 is sunrise).
    function scan(now, next, from, to) {
        var d = Gregorian.info(new Time.Moment(now), Time.FORMAT_SHORT);
        var midnight = Gregorian.moment({:year => d.year, :month => d.month, :day => d.day, :hour => 0, :minute => 0, :second => 0}).value();
        var best = null;
        for (var o = -1; o <= 1; o++) {
            var t = on(midnight + o * 86400);
            if (t == null) {
                return null;
            }
            for (var k = from; k < to; k++) {
                var x = t[k];
                if (x != null && (next ? x > now : x <= now) && (best == null || (next ? x < best[1] : x > best[1]))) {
                    best = [k, x];
                }
            }
        }
        return best;
    }

    // True once the alarm for prayer p = [index, epoch] is over, or if that prayer is switched off. A new location moves a prayer's time by a few seconds, so near counts.
    function isDone(p) {
        var done = Application.Storage.getValue("done");
        return !rings(p[0]) || done != null && p[1] - done < 600 && done - p[1] < 600;
    }

    // When the backup for a closed app should next wake up: at the next prayer, or, while an alarm is still owed
    // (the prayer started within the hour and wasn't walked off), in 5 minutes, the soonest Garmin allows.
    // skip: seconds to look ahead, so a wake-up that fires a moment early counts its own prayer as started.
    function backupAt(now, skip) {
        var last = find(now + skip, false);
        if (last != null && now + 300 < last[1] + RING_WINDOW && !isDone(last)) {
            return now + 300;
        }
        var n = find(now + skip, true);
        return n == null ? null : n[1];
    }

    // Backup for when the app is closed. A closed app can't vibrate or beep (Garmin's rule), so it asks to be opened:
    // at each prayer and every 5 min until that alarm is walked off, at bedtime, and after a workout (starting one closes the app).
    function scheduleNext(skip) {
        var at = backupAt(Time.now().value(), skip);
        try {
            if (at != null) {
                Background.registerForTemporalEvent(new Time.Moment(at));
            }
        } catch (e) {
            // Garmin refuses a wake-up under 5 min after the last one
        }
        if (Background has :registerForSleepEvent) {
            Background.registerForSleepEvent();
        }
        if (Background has :registerForActivityCompletedEvent) {
            Background.registerForActivityCompletedEvent();
        }
    }
}
