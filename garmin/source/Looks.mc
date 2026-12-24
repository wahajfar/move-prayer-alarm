import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.WatchUi;

// The four looks from the design canvas, plus the alarm screen. Drawn in the canvas's units (a 260 px watch) and scaled to the screen.
module Looks {
    const LOOK_NAMES = ["Sand ring", "Horizon", "Lantern", "Eight-point star"];
    const STYLE_NAMES = ["Quran & hadith", "Gentle", "Time only"];
    const PRAYED = 4;
    const MISSED = 5;
    const ACCENT = [0x3DDC97, 0xF2C14E, 0xF28C28, 0xFF4D4D];

    // By stage: calm, nudge, warning, last call, prayed, missed. Lines from the canvas's "Reminder lines" board, ASCII for the watch fonts.
    const LINES = [
        ["Prayer is a duty on the believers at the appointed times.", "QURAN 4:103"],
        ["The first deed you will be questioned about is your prayer.", "TIRMIDHI 413"],
        ["Woe to those who pray, but are heedless of their prayer.", "QURAN 107:4-5"],
        ["\"What has landed you in Hell?\" \"We were not of those who prayed.\"", "QURAN 74:42-43"],
        ["Successful indeed are the believers: those who humble themselves in prayer.", "QURAN 23:1-2"],
        ["Between a man and disbelief is abandoning the prayer.", "SAHIH MUSLIM 82"]
    ];
    const GENTLE = ["Take your time.", "Half the window is gone.", "Don't let $1$ slip.", "Pray now. $1$ is almost gone.", "May Allah accept it.", null];

    (:glance) var s = 1.0;      // screen pixels per canvas unit
    var small = null; // the three small quote fonts (tools/mkfont.py), loaded on first use
    var cut = false;  // set when a line had to be cut short with "..."; the tests check that none is
    var streak = 0;   // prayers logged in a row, set by the view; heads the prayed screens from 2 up

    // 0 calm (over half the time left), 1 nudge, 2 warning (under a quarter, or 30 min), 3 last call (10 min), MISSED once it ends.
    function level(start, end, now) {
        var left = end - now;
        if (left <= 0) {
            return MISSED;
        }
        if (left <= 600) {
            return 3;
        }
        var frac = left.toFloat() / (end - start);
        if (frac <= 0.25 || left < 1800) {
            return 2;
        }
        return frac <= 0.5 ? 1 : 0;
    }

    // [quote, source] for prayer k at this stage in the chosen reminder style, or null for none.
    function line(k, st, style) {
        if (style == 2) {
            return null;
        }
        if (style == 1) {
            return GENTLE[st] == null ? null : [Lang.format(GENTLE[st], [Prayer.NAMES[k]]), null];
        }
        // A few prayers have a sharper line of their own.
        if (st == 2 && (k == 0 || k == 4)) {
            return ["No prayer is heavier on the hypocrites than Fajr and Isha.", "BUKHARI 657"];
        }
        if (st == 3 && k == 0) {
            return ["A head crushed again and again, for sleeping through the obligatory prayers.", "BUKHARI 7047"];
        }
        if (st == 3 && k == 2) {
            return ["Missing Asr is like losing your family and your wealth.", "BUKHARI 552"];
        }
        return LINES[st];
    }

    // The prayed screens' heading row: "Prayed", or from two in a row a flame and the streak (the 4th entry asks rows() for the flame).
    function prayedHead(font) {
        return streak >= 2 ? [streak.toString(), font, 0xEAF7EF, true] : ["Prayed", font, 0xEAF7EF];
    }

    // The streak's flame, h pixels tall, centred on (x, y) in pixels; grey when there is no streak.
    (:glance) const FLAME = [0.08, -0.5, 0.16, -0.34, 0.3, -0.16, 0.4, 0.04, 0.42, 0.22, 0.34, 0.38, 0.2, 0.47, 0.0, 0.5, -0.2, 0.47, -0.34, 0.38,
        -0.42, 0.22, -0.4, 0.06, -0.32, -0.08, -0.26, -0.2, -0.2, -0.06, -0.12, -0.02, -0.06, -0.2, -0.02, -0.36];
    (:glance) const FLAME_CORE = [0.02, -0.04, 0.14, 0.12, 0.2, 0.28, 0.14, 0.42, 0.0, 0.47, -0.14, 0.42, -0.2, 0.28, -0.12, 0.12];

    (:glance)
    function flame(dc, x, y, h, lit) {
        var shapes = [FLAME, FLAME_CORE];
        for (var j = 0; j < 2; j++) {
            var pts = [];
            for (var i = 0; i < shapes[j].size(); i += 2) {
                pts.add([(x + shapes[j][i] * h + 0.5).toNumber(), (y + shapes[j][i + 1] * h + 0.5).toNumber()]);
            }
            dc.setColor(lit ? [0xFF7A2F, 0xFFD166][j] : [0x2C4037, 0x3F5A4E][j], Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon(pts);
        }
    }

    // A flame and the number n side by side, centred on (x, y) in pixels.
    (:glance)
    function flameCount(dc, x, y, font, n, color) {
        var t = n.toString();
        var h = Graphics.getFontHeight(font) * 0.72;
        var w = dc.getTextWidthInPixels(t, font);
        var left = x - (h * 0.84 + px(4) + w) / 2;
        flame(dc, left + h * 0.42, y, h, n > 0);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(left + h * 0.84 + px(4) + w / 2, y, font, t, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function begin(dc) {
        s = dc.getWidth() / 260.0;
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
    }

    // st: 0-3 urgency, PRAYED or MISSED. frac: share of the prayer's time left. left: "52m". nextAt: "ASR AT 3:40".
    function draw(dc, look, st, k, frac, left, ln, nextAt, time) {
        begin(dc);
        var name = Prayer.NAMES[k].toUpper();
        var q = ln == null ? [null, null] : ln;
        if (st == MISSED) {
            fill(dc, 0x1A1C1F);
            clock(dc, time, 0x8A939C);
            rows(dc, 46, 226, 184, [[name + " HAS PASSED", Graphics.FONT_TINY, 0x8A939C], ["Pray it now.", Graphics.FONT_MEDIUM, 0xF3F5F7],
                [q[0], null, 0xC9D1D9], [q[1], Graphics.FONT_XTINY, 0x8A939C], ["START logs it late", Graphics.FONT_XTINY, 0x8A939C]]);
        } else if (look == 1) {
            horizon(dc, st, name, frac, left, q, nextAt, time);
        } else if (look == 2) {
            lantern(dc, st, name, left, q, nextAt, time);
        } else if (look == 3) {
            star(dc, st, name, frac, left, q, nextAt, time);
        } else {
            ring(dc, st, name, frac, left, q, nextAt, time);
        }
    }

    // The alarm. The ring fills as you walk away and the alarm stops when it closes.
    // have of goal: metres walked, or steps when there is no GPS (unit "M" or "STEPS"); have is null until GPS locks.
    // gps: 0 searching, 1 signal lost, 2 locked. t: seconds it has rung, for the pulse.
    function alarm(dc, name, have, goal, unit, gps, t, time) {
        begin(dc);
        var on = t % 2 == 0; // the screen pulses in step with the buzz
        var there = have != null && have >= goal;
        var c = there ? 0x3DDC97 : [0xF2C14E, 0xF28C28, 0xFF4D4D][gps];
        fill(dc, on ? 0x240808 : 0x140505);
        dc.setPenWidth(px(12));
        dc.setColor(on ? 0x6A1C1C : 0x3A1414, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(px(130), px(130), px(118));
        dc.setColor(have == null ? c : 0x3DDC97, Graphics.COLOR_TRANSPARENT);
        if (have == null) {
            arc(dc, 118, (t * 45) % 360, 60); // a sweep while it looks for GPS
        } else {
            arc(dc, 118, 0, 360.0 * have / goal);
        }
        dc.setPenWidth(1);
        clockAt(dc, time, 0xC9A3A3, 32);
        var sub = have == null ? "GO NEAR A WINDOW" : there ? "KEEP WALKING" : !unit.equals("M") ? "OF " + goal + " · NO GPS" : gps == 1 ? "WEAK GPS" : "OF " + goal + " M";
        rows(dc, 46, 220, 168, [[name, Graphics.FONT_MEDIUM, 0xFFFFFF],
            ["WALK " + goal + " " + unit + (unit.equals("M") ? " TO STOP" : ""), Graphics.FONT_XTINY, 0xFFB4B4],
            have == null ? ["FINDING GPS", Graphics.FONT_SMALL, c]
                : [have.toNumber().toString(), Graphics.FONT_NUMBER_MILD, there ? c : gps == 1 && unit.equals("M") ? 0x8A939C : 0xFFFFFF],
            [sub, Graphics.FONT_XTINY, c]]);
    }

    // Before the first location: prayer times need to know roughly where you are. t counts seconds, for the sweep.
    function locating(dc, time, t) {
        begin(dc);
        fill(dc, 0x0A0D0C);
        dc.setPenWidth(px(6));
        dc.setColor(0x1C2421, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(px(130), px(130), px(121));
        dc.setColor(0x3DDC97, Graphics.COLOR_TRANSPARENT);
        arc(dc, 121, (t * 30) % 360, 70);
        dc.setPenWidth(1);
        rows(dc, 40, 220, 160, [[time, Graphics.FONT_NUMBER_MILD, 0xF3F5F7], ["Finding location", Graphics.FONT_SMALL, 0x3DDC97],
            ["Step outside or stand by a window.", null, 0x9AA4AE]]);
    }

    // 1 · Sand ring: the time left drains out of a ring around the edge.
    function ring(dc, st, name, frac, left, q, nextAt, time) {
        var p = st == PRAYED;
        var i = p ? 4 : st;
        var c = p ? 0x3DDC97 : ACCENT[st];
        fill(dc, [0x0A0D0C, 0x0C0B08, 0x120B06, 0x2A0909, 0x062A1D][i]);
        dc.setPenWidth(px(12));
        dc.setColor([0x1C2421, 0x24221A, 0x2A1E14, 0x3A1414, 0x3DDC97][i], Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(px(130), px(130), px(118));
        dc.setColor(c, Graphics.COLOR_TRANSPARENT);
        if (!p) {
            arc(dc, 118, 0, 360 * frac);
        }
        dc.setPenWidth(1);
        clockAt(dc, time, p ? 0x8CC7A9 : 0x9AA4AE, 32); // lower than in the other looks, clear of the ring
        if (p) {
            rows(dc, 46, 220, 180, [prayedHead(Graphics.FONT_MEDIUM), [q[0], null, 0xCDEBDB],
                [q[1], Graphics.FONT_XTINY, 0x7FD8AA], [nextAt, Graphics.FONT_XTINY, 0x8CC7A9]]);
        } else {
            rows(dc, 46, 220, 180, [[name, Graphics.FONT_TINY, c], [left, Graphics.FONT_LARGE, 0xF3F5F7],
                [q[0], null, st == 3 ? 0xFFFFFF : 0xE6EAEE], [q[1], Graphics.FONT_XTINY, c]]);
        }
    }

    // 2 · Horizon: the sun crosses the sky from the start of the prayer to its end, and the sky reddens as it sinks.
    function horizon(dc, st, name, frac, left, q, nextAt, time) {
        if (st == PRAYED) {
            night(dc, q, nextAt, time);
            return;
        }
        var top = [0x6FB1DE, 0xE2A85E, 0xC9532A, 0x2E0A18][st];
        var bot = [0xD7ECF8, 0xF8E3BF, 0xF3A66B, 0xA62626][st];
        bands(dc, 0, 108, top, bot);
        for (var i = 0; i <= 24; i++) { // the sun's path, dotted
            var a = i * 7.5 * Math.PI / 180;
            var y = 106 - 64 * Math.sin(a);
            dc.setColor(mix(mix(top, bot, y / 108), 0xFFFFFF, 0.55), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(px(130 + 64 * Math.cos(a)), px(y), px(1.3));
        }
        var x = 130 + 64 * Math.cos(Math.PI * frac);
        var y = 106 - 64 * Math.sin(Math.PI * frac);
        if (st >= 2) {
            dc.setColor(mix(mix(top, bot, y / 108), st == 2 ? 0xFFB27A : 0xFF5A3C, st == 2 ? 0.35 : 0.3), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(px(x), px(y), px(16 + st * 2));
        }
        dc.setColor([0xFFD166, 0xFFB547, 0xFF8A3D, 0xFF5A3C][st], Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(px(x), px(y), px(10));
        var ground = [0x10201A, 0x1A170F, 0x1A100B, 0x160607][st];
        dc.setColor(ground, ground);
        dc.fillRectangle(0, px(106), dc.getWidth(), dc.getHeight());
        clock(dc, time, st < 2 ? 0x10201A : 0xFFFFFF);
        under(dc, false, name + " · " + left.toUpper() + " LEFT", q, nextAt, ACCENT[st]);
    }

    // Horizon's prayed screen: a calm green night with a crescent moon.
    function night(dc, q, nextAt, time) {
        bands(dc, 0, 124, 0x08241C, 0x2C7A55);
        stars(dc, [62, 50, 84, 36, 176, 40, 198, 62, 172, 80, 70, 78], 0xF3E9C9);
        // Crescent: the moon's disc (128,60 r18) minus a disc (145,60 r20), one pixel row at a time.
        dc.setColor(0xF3E9C9, Graphics.COLOR_TRANSPARENT);
        var r1 = 18 * s;
        var r2 = 20 * s;
        for (var dy = -r1.toNumber(); dy <= r1; dy++) {
            var a = Math.sqrt(r1 * r1 - dy * dy);
            var x1 = 128 * s + a;
            if (r2 * r2 > dy * dy) {
                var cut = 145 * s - Math.sqrt(r2 * r2 - dy * dy);
                x1 = cut < x1 ? cut : x1;
            }
            if (x1 > 128 * s - a) {
                dc.drawLine((128 * s - a).toNumber(), px(60) + dy, x1.toNumber(), px(60) + dy);
            }
        }
        hill(dc, 0x0D3326, [0, 98], [60, 78], [130, 94], [200, 110], [260, 88]);
        hill(dc, 0x082119, [0, 110], [80, 98], [150, 108], [220, 118], [260, 104]);
        clock(dc, time, 0xB9E0CB);
        under(dc, true, null, q, nextAt, 0xB9E0CB);
    }

    // 4 · Lantern: the flame and its glow shrink to a red ember as the time runs down.
    function lantern(dc, st, name, left, q, nextAt, time) {
        var p = st == PRAYED;
        var i = p ? 4 : st;
        var bg = [0x0A0E1A, 0x0A0D16, 0x0B0908, 0x070304, 0x05201A][i];
        var glow = [0xFFC864, 0xFFB84D, 0xFF8A3D, 0xFF3B30, 0x7FE3B0][i];
        var glowR = [96, 70, 48, 27, 100][i];
        var glowO = [0.55, 0.42, 0.32, 0.3, 0.5][i];
        var glass = [0x3A2C12, 0x2C2210, 0x20160D, 0x160B0B, 0x123A2B][i];
        var frame = [0xC9A34E, 0xB8954A, 0x9C7A40, 0x6E5534, 0xD9C27A][i];
        var fl = [[5.4, 10.9, 75], [4.4, 8.5, 77], [3.4, 5.8, 80], [2.2, 3.3, 83], [5.4, 10.9, 75]][i]; // flame: half width, half height, centre y
        var core = [0xFFF6D6, 0xFFF0C2, 0xFFD7A8, null, 0xF4FFF8][i];
        fill(dc, bg);
        for (var r = 8; r > 0; r--) { // radial glow, faint at the edge, bright in the middle
            dc.setColor(mix(bg, glow, glowO * (8.5 - r) / 8), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(px(130), px(75), px(glowR * r / 8.0));
        }
        if (p) {
            stars(dc, [56, 60, 78, 38, 190, 42, 206, 78, 62, 96, 198, 100], 0xEAF7EF);
        }
        dc.setColor(frame, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(px(1.5));
        dc.drawLine(px(130), px(34), px(130), px(38)); // short hook, so the clock above stays clear
        dc.drawCircle(px(130), px(41), px(3));
        dc.fillPolygon([[px(115), px(53)], [px(130), px(43)], [px(145), px(53)]]);
        dc.setColor(glass, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(px(115), px(53), px(30), px(42), px(5));
        dc.setColor(frame, Graphics.COLOR_TRANSPARENT);
        dc.drawRoundedRectangle(px(115), px(53), px(30), px(42), px(5));
        dc.setColor(mix(glass, frame, 0.5), Graphics.COLOR_TRANSPARENT);
        dc.drawLine(px(125), px(53), px(125), px(95));
        dc.drawLine(px(135), px(53), px(135), px(95));
        dc.setPenWidth(1);
        dc.setColor([0xFFD27A, 0xFFC15C, 0xFF9A3D, 0xFF4D4D, 0xBFF5D8][i], Graphics.COLOR_TRANSPARENT);
        dc.fillEllipse(px(130), px(fl[2]), px(fl[0]), px(fl[1]));
        if (core != null) {
            dc.setColor(core, Graphics.COLOR_TRANSPARENT);
            dc.fillEllipse(px(130), px(fl[2] + fl[1] * 0.25), px(fl[0] * 0.42), px(fl[1] * 0.5));
        }
        dc.setColor(frame, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(px(118), px(95), px(24), px(5), px(2));
        dc.fillPolygon([[px(125), px(100)], [px(130), px(106)], [px(135), px(100)]]);
        clock(dc, time, p ? 0x8FD9B2 : 0x9AA4AE);
        under(dc, p, name + " · " + left.toUpper() + " LEFT", q, nextAt, p ? 0x8FD9B2 : [0xE8C268, 0xF2C14E, 0xF28C28, 0xFF6B6B][i]);
    }

    // Star points, clockwise from the top, and the octagon they sit on, as flat x,y lists around the star's centre.
    const TIPS = [[0, -68, 20, -48, -20, -48], [48, -48, 48, -20, 20, -48], [68, 0, 48, 20, 48, -20], [48, 48, 20, 48, 48, 20],
        [0, 68, -20, 48, 20, 48], [-48, 48, -48, 20, -20, 48], [-68, 0, -48, -20, -48, 20], [-48, -48, -20, -48, -48, -20]];
    const OCT = [20, -48, 48, -20, 48, 20, 20, 48, -20, 48, -48, 20, -48, -20, -20, -48];

    // 5 · Eight-point star: one point per eighth of the prayer's time, going dark one by one.
    function star(dc, st, name, frac, left, q, nextAt, time) {
        var p = st == PRAYED;
        var i = p ? 4 : st;
        var c = p ? 0x3DDC97 : ACCENT[st];
        var lit = p ? 8 : Math.ceil(frac * 8);
        fill(dc, [0x0B1020, 0x0B1020, 0x0E0C16, 0x16060A, 0x06231B][i]);
        for (var k = 0; k < 8; k++) {
            dc.setColor(k >= lit ? [0x1E2540, 0x1E2540, 0x221E2E, 0x2A1218, 0x1E2540][i] : (p && k % 2 == 1 ? 0xE8C268 : c), Graphics.COLOR_TRANSPARENT);
            poly(dc, TIPS[k]);
        }
        dc.setColor([0x111733, 0x111733, 0x15121E, 0x1E0A0E, 0x0B2E22][i], Graphics.COLOR_TRANSPARENT);
        poly(dc, OCT);
        if (p) {
            dc.setColor(0xEAF7EF, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(px(2.5));
            dc.drawLine(px(123.5), px(72), px(128), px(76.5));
            dc.drawLine(px(128), px(76.5), px(136.5), px(67));
            dc.setPenWidth(1);
        } else {
            dc.setColor(st == 3 ? 0xFF6B6B : 0xF3F5F7, Graphics.COLOR_TRANSPARENT);
            // "1h 48m" only fits inside the star in the small font
            dc.drawText(px(130), px(72), left.length() > 3 ? quoteFonts()[0] : Graphics.FONT_MEDIUM, left,
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        clock(dc, time, p ? 0x8FD9B2 : 0x9AA4AE);
        under(dc, p, name, q, nextAt, p ? 0x8FD9B2 : c);
    }

    // The day's prayers. list: [name, time, dot as in week() or null for sunrise, rings]. cur: the row whose time it is.
    function day(dc, list, cur, method, time) {
        begin(dc);
        fill(dc, 0x07120E);
        var mid = dc.getWidth() / 2;
        var v = Graphics.TEXT_JUSTIFY_VCENTER;
        var off = false;
        clockAt(dc, time, 0x9AA4AE, 28);
        for (var i = 0; i < list.size(); i++) {
            var y = px(60 + i * 25);
            var r = list[i];
            if (i == cur) {
                dc.setColor(0x12382A, Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(px(28), y - px(12), px(204), px(24), px(12));
            }
            if (r[2] != null) {
                var full = r[2] == 1;
                dc.setColor([0x2A4438, 0x3DDC97, 0x9A3636, 0xF2C14E][r[2]], Graphics.COLOR_TRANSPARENT);
                if (full || r[2] == 0) {
                    dc.fillCircle(px(44), y, px(full ? 5.5 : 2));
                } else {
                    dc.setPenWidth(px(1.5));
                    dc.drawCircle(px(44), y, px(4.5));
                    dc.setPenWidth(1);
                }
            }
            off = off || !r[3];
            dc.setColor(r[2] == null || !r[3] ? 0x6F8A7D : 0xF3F5F7, Graphics.COLOR_TRANSPARENT);
            dc.drawText(px(58), y, Graphics.FONT_TINY, r[0], Graphics.TEXT_JUSTIFY_LEFT | v);
            dc.drawText(px(218), y, Graphics.FONT_TINY, r[1], Graphics.TEXT_JUSTIFY_RIGHT | v);
        }
        dc.setColor(0x7FB89B, Graphics.COLOR_TRANSPARENT);
        dc.drawText(mid, px(210), quoteFonts()[0], method, Graphics.TEXT_JUSTIFY_CENTER | v);
        if (off) {
            dc.setColor(0x6F8A7D, Graphics.COLOR_TRANSPARENT);
            dc.drawText(mid, px(226), quoteFonts()[1], "Grey: alarm off", Graphics.TEXT_JUSTIFY_CENTER | v);
        }
    }

    // The week (DOWN from the main screen): a column a day ending today, a row a prayer, and the streak above.
    // cells: 35 dots, column by column, Fajr first: 0 nothing to show, 1 prayed, 2 missed, 3 due now.
    // day: today's day number since 1970, for the weekday letters. n: prayers logged in a row.
    function week(dc, cells, day, n) {
        begin(dc);
        fill(dc, 0x07120E);
        var mid = dc.getWidth() / 2;
        var c0 = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var f = quoteFonts()[1];
        flameCount(dc, mid, px(50), Graphics.FONT_LARGE, n, n > 0 ? 0xFFE3A6 : 0x5E7A6C);
        dc.setColor(0x0F241B, Graphics.COLOR_TRANSPARENT); // today's column sits on a soft pill
        dc.fillRoundedRectangle(px(191), px(80), px(22), px(120), px(11));
        var done = 0;
        var due = 0;
        for (var c = 0; c < 7; c++) {
            var x = px(130 + (c - 3) * 24);
            var full = true;
            for (var k = 0; k < 5; k++) {
                full = full && cells[c * 5 + k] == 1;
            }
            dc.setColor(c == 6 ? 0xFFFFFF : 0x5E7A6C, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, px(91), f, ["T", "F", "S", "S", "M", "T", "W"][(day - 6 + c) % 7], c0); // day 0 was a Thursday
            for (var k = 0; k < 5; k++) {
                var y = px(112 + k * 19);
                var st = cells[c * 5 + k];
                done += st == 1 ? 1 : 0;
                due += st == 1 || st == 2 ? 1 : 0;
                if (st == 1) {
                    dc.setColor(full ? 0xE8C268 : 0x3DDC97, Graphics.COLOR_TRANSPARENT); // a day with all five turns gold
                    dc.fillCircle(x, y, px(6.5));
                } else if (st == 0) {
                    dc.setColor(0x1E3329, Graphics.COLOR_TRANSPARENT);
                    dc.fillCircle(x, y, px(1.8));
                } else {
                    dc.setColor(st == 2 ? 0x9A3636 : 0xF2C14E, Graphics.COLOR_TRANSPARENT);
                    dc.setPenWidth(px(1.5));
                    dc.drawCircle(x, y, px(5.5));
                    dc.setPenWidth(1);
                }
            }
        }
        dc.setColor(0x5E7A6C, Graphics.COLOR_TRANSPARENT);
        for (var k = 0; k < 5; k++) {
            dc.drawText(px(36), px(112 + k * 19), f, Prayer.NAMES[k].substring(0, 1), c0);
        }
        dc.setColor(0x7FB89B, Graphics.COLOR_TRANSPARENT);
        dc.drawText(mid, px(213), Graphics.FONT_XTINY, due == 0 ? "START LOGS A PRAYER" : done + " OF " + due + " PRAYED", c0);
    }

    // ---- drawing helpers ----

    (:glance)
    function px(v) {
        return (v * s + 0.5).toNumber();
    }

    function fill(dc, color) {
        dc.setColor(color, color);
        dc.clear();
    }

    // Part of a ring around the screen's centre: `sweep` degrees clockwise, starting `from` degrees clockwise of the top.
    function arc(dc, r, from, sweep) {
        if (sweep >= 359) {
            dc.drawCircle(px(130), px(130), px(r));
        } else if (sweep >= 1) {
            var a = 450 - from.toNumber(); // drawArc counts anticlockwise from 3 o'clock
            dc.drawArc(px(130), px(130), px(r), Graphics.ARC_CLOCKWISE, a % 360, (a - sweep.toNumber() + 720) % 360);
        }
    }

    // Blend two 0xRRGGBB colours, t = 0..1 (the watch has no transparency or gradients, so they are mixed by hand).
    function mix(a, b, t) {
        var out = 0;
        for (var sh = 16; sh >= 0; sh -= 8) {
            var x = (a >> sh) & 0xFF;
            out = (out << 8) | (x + (((b >> sh) & 0xFF) - x) * t).toNumber();
        }
        return out;
    }

    // Vertical gradient from y0 to y1, in 16 bands.
    function bands(dc, y0, y1, top, bot) {
        for (var i = 0; i < 16; i++) {
            var c = mix(top, bot, (i + 0.5) / 16);
            var ya = px(y0 + (y1 - y0) * i / 16.0);
            dc.setColor(c, c);
            dc.fillRectangle(0, ya, dc.getWidth(), px(y0 + (y1 - y0) * (i + 1) / 16.0) - ya);
        }
    }

    function stars(dc, xy, color) {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < xy.size(); i += 2) {
            dc.fillCircle(px(xy[i]), px(xy[i + 1]), px(1.3));
        }
    }

    // A filled hill: two quadratic curves (p0 to m through c1, m to p1 through c2), then down to the bottom edge.
    function hill(dc, color, p0, c1, m, c2, p1) {
        var pts = [[px(p0[0]), px(p0[1])]];
        var curves = [[p0, c1, m], [m, c2, p1]];
        for (var j = 0; j < 2; j++) {
            var a = curves[j][0];
            var c = curves[j][1];
            var b = curves[j][2];
            for (var i = 1; i <= 8; i++) {
                var t = i / 8.0;
                var u = 1 - t;
                pts.add([px(u * u * a[0] + 2 * u * t * c[0] + t * t * b[0]), px(u * u * a[1] + 2 * u * t * c[1] + t * t * b[1])]);
            }
        }
        pts.add([dc.getWidth(), dc.getHeight()]);
        pts.add([0, dc.getHeight()]);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(pts);
    }

    // A star polygon, scaled 0.56 around the star's centre (130, 72).
    function poly(dc, xy) {
        var pts = [];
        for (var i = 0; i < xy.size(); i += 2) {
            pts.add([px(130 + xy[i] * 0.56), px(72 + xy[i + 1] * 0.56)]);
        }
        dc.fillPolygon(pts);
    }

    // The time, small at the top: the app stays open as the watch's main screen.
    function clock(dc, time, color) {
        clockAt(dc, time, color, 22);
    }

    function clockAt(dc, time, color, y) {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, px(y), Graphics.FONT_TINY, time, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // The text under the art in the Horizon, Lantern and Star looks. p: the prayed screen.
    function under(dc, p, head, q, nextAt, c) {
        if (p) {
            // No room for a line of its own here, so the source leads into the quote.
            rows(dc, 110, 230, 184, [prayedHead(Graphics.FONT_TINY),
                [q[0] == null || q[1] == null ? q[0] : q[1] + " - " + q[0], null, 0xCDEBDB], [nextAt, Graphics.FONT_XTINY, c]]);
        } else {
            rows(dc, 110, 230, 184, [[head, Graphics.FONT_TINY, c], [q[0], null, 0xE6EAEE], [q[1], Graphics.FONT_XTINY, c]]);
        }
    }

    // Lines of [text, font, colour] stacked and centred between top and bottom (canvas units); null text is skipped.
    // A 4th entry marks the streak row: the text is the number and a flame goes before it.
    // The row with a null font is the quote: it gets the room the others leave, in the largest font that fits.
    function rows(dc, top, bottom, w, list) {
        var gap = px(3);
        var used = 0;
        for (var i = 0; i < list.size(); i++) {
            if (list[i][0] != null && list[i][1] != null) {
                used += dc.getTextDimensions(list[i][0], list[i][1])[1] + gap;
            }
        }
        var room = px(bottom) - px(top) - used;
        var total = used;
        for (var i = 0; i < list.size(); i++) {
            if (list[i][0] != null && list[i][1] == null) {
                list[i] = fit(list[i][0], px(w), room > 1 ? room : 1, list[i][2]);
                if (list[i][0] != null) {
                    total += dc.getTextDimensions(list[i][0], list[i][1])[1] + gap;
                }
            }
        }
        var y = px(top) + (px(bottom) - px(top) - total + gap) / 2;
        for (var i = 0; i < list.size(); i++) {
            if (list[i][0] != null) {
                var h = dc.getTextDimensions(list[i][0], list[i][1])[1];
                if (list[i].size() > 3) {
                    flameCount(dc, dc.getWidth() / 2, y + h / 2, list[i][1], streak, list[i][2]);
                } else {
                    dc.setColor(list[i][2], Graphics.COLOR_TRANSPARENT);
                    dc.drawText(dc.getWidth() / 2, y, list[i][1], list[i][0], Graphics.TEXT_JUSTIFY_CENTER);
                }
                y += h + gap;
            }
        }
    }

    function quoteFonts() {
        if (small == null) {
            small = [WatchUi.loadResource(Rez.Fonts.Quote22), WatchUi.loadResource(Rez.Fonts.Quote19), WatchUi.loadResource(Rez.Fonts.Quote16)];
        }
        return small;
    }

    function fit(text, w, h, color) {
        var fonts = [Graphics.FONT_SMALL, Graphics.FONT_TINY, Graphics.FONT_XTINY, quoteFonts()[0], quoteFonts()[1], quoteFonts()[2]];
        for (var i = 0; i < fonts.size(); i++) {
            var t = Graphics.fitTextToArea(text, fonts[i], w, h, false);
            if (t != null) {
                return [t, fonts[i], color];
            }
        }
        // shortcut: cuts the line with "..." when even the 16 px font can't fit it; shorten the line if that ever shows
        cut = true;
        return [Graphics.fitTextToArea(text, fonts[5], w, h, true), fonts[5], color];
    }
}
