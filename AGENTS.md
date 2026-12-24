# Installing MOVE - Prayer Alarm for someone

For AI coding assistants that can run commands on the person's computer. If you can't run commands, walk them through these steps instead.

First ask which watch they have, and whether they use a Mac, Windows or Linux. Explain in plain words what you are doing, and ask before installing software.

## Garmin

Supported: Forerunner 265 (`fr265`) and 265S (`fr265s`). For any other model, stop and say it isn't supported yet: the screens and controls haven't been checked on it.

1. **Tools.** Java 17, and Garmin's [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/) with `monkeyc` on the PATH. The person has to sign in to Garmin's SDK Manager themselves to download the SDK and the files for their watch. Never ask for their password. On a Mac also `brew install openjdk@17 libmtp`.
2. **Signing key.** If `garmin/key/developer_key.der` doesn't exist, make one with the commands in the README. Never replace an existing key, commit it, or show it.
3. **USB mode.** On the watch: hold UP, then System > USB Mode > MTP. Then unplug the cable and plug it back in: the change does nothing until then. The cable must carry data, not only charge.
4. **Build and copy.**
   - Mac: `cd garmin && ./build.sh install`, or `DEVICE=fr265s ./build.sh install` for the 265S. Success ends with `sent PrayerAlarm.prg`.
   - Windows or Linux (not tested): in `garmin`, make a `bin` folder and run `monkeyc -d fr265 -f monkey.jungle -y key/developer_key.der -o bin/PrayerAlarm.prg`. Copy that file to `GARMIN/Apps` on the watch with the file manager.
5. **Unplug the watch.** It only loads the app after that. The app is in the list that opens with START, among the activities.

If it fails:

- `Watch not found` or `no MTP device`: the watch is still in Garmin USB mode or wasn't replugged. Repeat step 3. On a Mac, quit anything else using the watch, such as Garmin Express or OpenMTP.
- `PrayerAlarm.prg` missing from the watch's file list later: normal, the watch hides apps it has loaded.

Then tell them:

- The alarm only rings while the app is open. Closed, it can only ask to be opened.
- START logs a prayer, DOWN shows the day's times and the week, hold UP for settings.
- It has a glance too, in the list scrolled from the watch face. If it isn't there, they can add it at the end of that list. START on it opens the app.
- Do Not Disturb or muted alert tones can silence it.

## Apple Watch

This version has not been tested on a real watch. Say so before you start.

It needs a Mac with Xcode 16 or later, an Apple ID added in Xcode, and the iPhone the watch is paired with. The watch is not plugged in: it connects through the iPhone, which can be on a cable.

1. On the watch, turn on Settings > Privacy & Security > Developer Mode. It appears once Xcode has seen the watch.
2. The person opens `apple-watch/PrayerAlarm.xcodeproj`, and under Signing & Capabilities picks their team and a bundle identifier of their own.
3. They choose their watch at the top of the window and press Run. With a free Apple ID the app stops opening after 7 days and has to be run again.
4. Open the app, and allow location, motion and notifications. Open it at least once a day, so it can book the next alarm.

## For everyone

Ask them to compare the prayer times with their mosque's timetable, and not to rely on this as their only alarm.
