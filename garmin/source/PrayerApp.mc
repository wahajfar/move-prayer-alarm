import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.Notifications;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

(:background, :glance)
class PrayerApp extends Application.AppBase {
    var view = null; // only set in the foreground; the background service runs its own copy of this class

    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() {
        // While the app is open its own timer rings, so the background wake-ups would only double up.
        Background.deleteTemporalEvent();
        if (Background has :deleteSleepEvent) {
            Background.deleteSleepEvent();
        }
        view = new AlarmView();
        return [view, new AlarmDelegate(view)];
    }

    (:glance)
    function getGlanceView() {
        return [new PrayerGlance()];
    }

    function onStop(state) {
        if (view != null) {
            Prayer.scheduleNext(0);
        }
    }

    function onSettingsChanged() {
        if (view != null) {
            view.refresh();
            WatchUi.requestUpdate();
        }
    }

    function getServiceDelegate() {
        return [new WakeService()];
    }
}

// Backup only, while the app is closed. Garmin lets a closed app show these, not vibrate or beep, and may hide them in sleep mode.
(:background)
class WakeService extends System.ServiceDelegate {
    function initialize() {
        ServiceDelegate.initialize();
    }

    // Asks you to open the app, both ways Garmin offers: a notification that stays in your list (opening it starts the app)
    // and a yes/no prompt. An opened app rings straight away if an alarm is owed.
    function ask(title, text) {
        if (Toybox has :Notifications) {
            try {
                Notifications.showNotification(title, text, {:actions => [{:label => "Open", :data => 1}]});
            } catch (e) {
                // no notifications on this firmware: the prompt below still shows
            }
        }
        Background.requestApplicationWake(title + ". " + text);
    }

    function onTemporalEvent() as Void {
        var p = Prayer.find(Time.now().value() + 60, false);
        if (p != null && !Prayer.isDone(p)) {
            ask(Prayer.NAMES[p[0]] + " time", "Start the alarm?");
        }
        Prayer.scheduleNext(60);
        Background.exit(null);
    }

    function onSleepTime() as Void {
        if (Prayer.rings(0)) {
            ask("MOVE is closed", "Open it so Fajr can ring?");
        }
        Background.exit(null);
    }

    function onActivityCompleted(activity) as Void {
        ask("MOVE is closed", "Reopen it so it can ring?");
        Background.exit(null);
    }
}
