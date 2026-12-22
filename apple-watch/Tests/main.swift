import Foundation

// Checks for Core.swift that need no Xcode: run ../test.sh
func check(_ ok: Bool, _ what: String) {
    if !ok { print("FAILED: \(what)"); exit(1) }
}

// Reference times from api.aladhan.com (ISNA, Shafi Asr). In the June case an 18 degree Fajr never happens at 49 N.
let cases: [(PrayerTimes, Double, [Double])] = [
    (PrayerTimes(lat: 21.4225, lon: 39.8262, utcOffset: 10800), 1797552000, [1797561986, 1797585433, 1797596477, 1797604932, 1797608877]),
    (PrayerTimes(lat: 51.5074, lon: -0.1278, utcOffset: 0), 1797552000, [1797574665, 1797595025, 1797600977, 1797609134, 1797615379]),
    (PrayerTimes(lat: 49.28, lon: -123.12, fajrAngle: 18, ishaAngle: 17, hanafiAsr: true, utcOffset: -25200), 1782000000,
     [1782029662, 1782072862, 1782092805, 1782102112, 1782114327]),
]
for (n, c) in cases.enumerated() {
    let t = c.0.times(day: Int(c.1 / 86400))
    for i in 0..<5 { check(abs(t[i]! - c.2[i]) < 90, "case \(n) \(Prayer.names[i]) off by \(t[i]! - c.2[i]) s") }
}

let mecca = cases[0].0
let day = 1797552000 / 86400
let fajr = mecca.window(at: 1797561986 + 600)!
check(fajr.current.index == 0 && abs(fajr.end - 1797565932) < 90 && fajr.next.index == 1, "Fajr ends at sunrise")
let isha = mecca.window(at: 1797608877 + 7 * 3600)! // after midnight, still yesterday's Isha
check(isha.current.key == day * 5 + 4 && abs(isha.end - 1797648417) < 90, "Isha runs to the next Fajr")

for (left, want) in [(6480.0, Stage.calm), (3120, .nudge), (1440, .warning), (480, .lastCall), (0, .missed)] {
    check(Stage.of(start: 0, end: 12300, now: 12300 - left) == want, "urgency with \(left) s left")
}

// A walk of `m` metres north, after GPS has settled where you started.
func walk(_ rule: StopRule, _ m: Double, steps: Int?, fixes: Int = 3) -> Walk {
    var w = Walk(rule: rule, start: 0)
    w.steps = steps
    for _ in 0..<8 { w.fix(lat: 40, lon: 10, now: 1) }
    for _ in 0..<fixes { w.fix(lat: 40 + m / 6371000 * 180 / .pi, lon: 10, now: 1) }
    return w
}
check(walk(.walk10, 12, steps: 20).done(now: 2), "a 12 m walk stops it")
check(!walk(.walk10, 12, steps: 0).done(now: 2), "GPS drift without steps doesn't")
check(!walk(.walk10, 12, steps: 20, fixes: 2).done(now: 2), "two far fixes are not enough")
check(!walk(.walk20, 12, steps: 20).done(now: 2), "12 m doesn't stop a 20 m alarm")
check(!walk(.walk10, 0, steps: 40).done(now: 2), "steps alone don't stop it while GPS is measuring")
check(walk(.walk10, 0, steps: 40).done(now: 100), "they do once the signal has gone")
check(walk(.either, 0, steps: 30).done(now: 2), "either: 30 steps stop it even with GPS")
var indoors = Walk(rule: .walk10, start: 0)
check(!indoors.done(now: 500), "no GPS and no step count: keeps ringing")
indoors.steps = 29
check(!indoors.done(now: 2), "29 steps are not enough")
indoors.steps = 30
check(indoors.done(now: 2), "30 steps with no GPS start point stop it straight away")

let asr = Prayer(index: 2, day: 100, time: 0)
var log = PrayerLog(keys: [98 * 5 + 3, 99 * 5, 100 * 5, 100 * 5 + 1])
check(log.streak(current: asr.key) == 2, "the open prayer doesn't end a streak")
log.keys.insert(asr.key)
check(log.streak(current: asr.key) == 3 && log.streak(current: asr.key + 2) == 0, "a prayer passed unlogged ends it")
log.keys.remove(asr.key)
let week = log.week(current: asr, missed: false)
check(week.count == 7 && week[4] == [.none, .none, .none, .prayed, .missed], "nothing before the first log is missed")
check(week[5] == [.prayed, .missed, .missed, .missed, .missed] && week[6] == [.prayed, .prayed, .due, .none, .none], "the week's dots")
for style in ReminderStyle.allCases { for p in 0..<5 { for s in 0..<6 { _ = style.line(p, Stage(rawValue: s)!) } } }
print("All checks passed")
