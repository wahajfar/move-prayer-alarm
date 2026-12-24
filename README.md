# MOVE - Prayer Alarm

A prayer alarm for your watch that only stops once you get up and walk.

At each of the five prayers it buzzes and sounds until you have walked 30 steps, or up to 200 if you choose. After that it shows how much of the prayer's time is left, reminds you as it runs out, and keeps a streak and a 7-day view of the prayers you logged.

Prayer times are worked out on the watch from its location, which is all it uses location for. No account, no internet, no tracking.

| | Garmin | Apple Watch |
|---|---|---|
| Status | Works on a Forerunner 265 | **New: not yet tested on a real watch** |
| Devices | Forerunner 265, 265S | watchOS 10 or later |
| Rings while the app is closed | No, Garmin doesn't allow it. It asks you to open the app instead | Yes, for the next prayer. Later prayers get a notification until you open the app again |
| Can be silenced without walking | Only by closing the app from the watch's own controls | Apple's alert always has a Stop button. The app reminds you again after 5 and 10 minutes |
| Steps to stop it | 30, 50, 100, 150 or 200 | the same |
| Looks | Sand ring, Horizon, Lantern, Eight-point star | one |

Don't rely on it as your only alarm.

## Install with an AI assistant

Plug in your watch and paste this into an assistant that can run commands on your computer, such as Claude Code or Codex:

```text
Install MOVE - Prayer Alarm on my watch from https://github.com/wahajfar/move-prayer-alarm
Clone it, read AGENTS.md and follow it. Ask me before installing anything, and tell me when I need to do something on the watch.
```

It works best with a Forerunner 265 or 265S and a Mac. You will need a free Garmin account to download Garmin's tools. A chat assistant that can't run commands can still talk you through it.

To do it yourself, follow the steps below.

## Garmin

You need the [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/) with the Forerunner 265 device files, and Java 17. `build.sh` is written for a Mac with Homebrew.

Make your own signing key once, and keep it private:

```sh
cd garmin
mkdir -p key
openssl genrsa -out key/developer_key.pem 4096
openssl pkcs8 -topk8 -inform PEM -outform DER -in key/developer_key.pem -out key/developer_key.der -nocrypt
```

Then:

```sh
./build.sh            # build bin/PrayerAlarm.prg
./build.sh test       # run the tests in the simulator
./build.sh install    # copy it to a watch on USB (needs: brew install libmtp)
```

For `install`, set the watch to System > USB Mode > MTP and replug it. Unplug it afterwards to load the app, which appears in the list under START.

On the watch: START logs a prayer, DOWN shows the day's times and then the week, hold UP for settings. Under Each prayer you can switch off a prayer's alarm and move its time by up to 60 minutes to match your mosque.

The app also has a glance, in the list you scroll from the watch face: the next prayer, how long until it, and your streak. If it isn't there, add it at the end of that list. START on it opens the app.

## Apple Watch

You need a Mac with Xcode 16 or later.

1. Open `apple-watch/PrayerAlarm.xcodeproj`.
2. Under Signing & Capabilities, pick your team and change the bundle identifier to your own.
3. Choose your watch or a simulator and press Run.

Swipe up for the day's times, the week and the settings, where you can switch off a prayer's alarm and move its time.

Open the app at least once a day: Apple only lets it book the next alarm while it is open.

`apple-watch/test.sh` checks the prayer times and walking rules without Xcode.

## Prayer times

The formulas are from [praytimes.org](https://praytimes.org), checked against [aladhan.com](https://aladhan.com/prayer-times-api). The defaults are ISNA (Fajr 15°, Isha 15°) with the standard Asr. The settings offer nine other methods by name, and Hanafi Asr. The Umm al-Qura method doesn't add its extra 30 minutes to Isha in Ramadan. Compare them with your mosque's timetable first.

The Quran and hadith reminders are short English renderings with their references. Corrections are welcome.

## Licence

[MIT](LICENSE). The small quote fonts in `garmin/resources/fonts` are made from [DejaVu Sans](https://dejavu-fonts.github.io/License.html), under its own free licence.

Not affiliated with Garmin or Apple.
