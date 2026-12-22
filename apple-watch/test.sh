#!/bin/bash
# Checks the prayer times, walk-off rules and streak on a Mac. Needs Swift, not Xcode.
set -e
cd "$(dirname "$0")"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
swiftc PrayerAlarm/Core.swift Tests/main.swift -o "$out/check"
"$out/check"
