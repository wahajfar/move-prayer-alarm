import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

// The strip in the watch's glance list: the next prayer, how long until it, and the streak. START on it opens the app.
// Runs on its own with 64 KB of memory: it can only use what is marked :glance.
(:glance)
class PrayerGlance extends WatchUi.GlanceView {
    function initialize() {
        GlanceView.initialize();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var now = Time.now().value();
        var next = Prayer.find(now, true);
        var mid = dc.getHeight() / 2;
        var line = dc.getFontHeight(Graphics.FONT_GLANCE);
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, mid - line, Graphics.FONT_GLANCE, next == null ? "Prayer times" : Prayer.NAMES[next[0]], Graphics.TEXT_JUSTIFY_LEFT);
        dc.setColor(0x3DDC97, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, mid, Graphics.FONT_GLANCE, next == null ? "Open to begin" : "in " + Prayer.short(next[1] - now), Graphics.TEXT_JUSTIFY_LEFT);
        if (next != null) {
            var n = Application.Storage.getValue("streak");
            Looks.flameCount(dc, dc.getWidth() * 0.82, mid, Graphics.FONT_GLANCE,
                Prayer.liveStreak(Prayer.window(now), Application.Storage.getValue("prayed"), n == null ? 0 : n), Graphics.COLOR_WHITE);
        }
    }
}
