#!/bin/bash
# Builds MOVE - Prayer Alarm for the Forerunner 265.
#   ./build.sh        build bin/PrayerAlarm.prg (the file that goes on the watch)
#   ./build.sh run    build, then open it in the simulator
#   ./build.sh test   build the unit tests and run them in the simulator
#   ./build.sh install  build, then replace the app on the watch plugged in over USB (unplug it after)
# key/developer_key.der signs every build. Keep it private, and keep using it for every build of this app.
set -e
cd "$(dirname "$0")"
export JAVA_HOME=/opt/homebrew/opt/openjdk@17
export PATH="$JAVA_HOME/bin:$PATH"
DEVICE=${DEVICE:-fr265}
mkdir -p bin
OUT=bin/PrayerAlarm.prg
[ "$1" = test ] && OUT=bin/PrayerAlarmTest.prg
monkeyc -d "$DEVICE" -f monkey.jungle -y key/developer_key.der -o "$OUT" $([ "$1" = test ] && echo --unit-test)
if [ "$1" = install ]; then
    [ -x bin/mtp-send ] || clang -O1 -o bin/mtp-send tools/mtp-send.c -I/opt/homebrew/include -L/opt/homebrew/lib -lmtp 2>/dev/null
    APPS=$(mtp-folders 2>/dev/null | awk -F'\t' '$2 ~ /^ *Apps$/ {print $1; exit}')
    [ -n "$APPS" ] || { echo "Watch not found: plug it in over USB and try again."; exit 1; }
    for id in $(mtp-files 2>/dev/null | awk '/^File ID:/ {id=$3} /Filename: PrayerAlarm.prg$/ {print id}'); do
        mtp-delfile -n "$id" >/dev/null 2>&1   # the old copy of this app
    done
    bin/mtp-send "$OUT" "$APPS" PrayerAlarm.prg 2>&1 | grep -v "extended association"
    exit
fi
if [ -n "$1" ]; then
    # The simulator; monkeydo needs it running. The SDK's own copy: the one in /Applications pops up a "version.txt" error.
    open -a "$(dirname "$(realpath "$(which monkeyc)")")/ConnectIQ.app"
    sleep 4
    monkeydo "$OUT" "$DEVICE" $([ "$1" = test ] && echo -t)
fi
