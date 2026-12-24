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
// Fajr and Isha in Mecca for each method, from api.aladhan.com: the same values as the Garmin test.
let methodTimes: [(Double, Double)] = [(1797648420, 1797695280), (1797647580, 1797695880), (1797647220, 1797696000), (1797647580, 1797696120),
    (1797647460, 1797696780), (1797647220, 1797696780), (1797647580, 1797696000), (1797647580, 1797696780), (1797647040, 1797696120), (1797649260, 1797694500)]
check(methodTimes.count == Method.allCases.count, "a reference for every method")
for (m, want) in zip(Method.allCases, methodTimes) {
    var p = mecca
    (p.fajrAngle, p.ishaAngle) = m.angles
    let t = p.times(day: 1797638400 / 86400)
    check(abs(t[0]! - want.0) < 90 && abs(t[4]! - want.1) < 90, "\(m.title) times")
}
var moved = mecca
moved.adjust = [-40, 0, 0, 0, 5]
let plain = mecca.times(day: 20805), shifted = moved.times(day: 20805)
check(zip(plain, shifted).map { $1! - $0! } == [-2400, 0, 0, 0, 300, 0], "a correction moves only its own prayer")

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

// Two steps a second for 10 s, 25 samples a second, after lying still with the alarm's fast shaking.
var counter = StepCounter()
for i in 0..<250 { counter.add(1 + (i % 2 == 0 ? 0.1 : -0.1)) }
check(counter.count == 0, "shaking from the alarm is not a step")
var climb: [Int] = []
for i in 0..<250 { counter.add(1 + 0.25 * sin(2 * .pi * 2 * Double(i) / 25)); climb.append(counter.count) }
check(abs(counter.count - 20) <= 1 && zip(climb, climb.dropFirst()).allSatisfy { $1 - $0 <= 3 }, "steps count one by one, got \(counter.count)")
// The alarm's taps, three strong bumps at walking pace every 3 s, first lying still and then walking.
var tappedCounter = StepCounter()
var sinceTap = 0, still = 0
for i in 0..<750 {
    if i % 75 == 0, !tappedCounter.walking { tappedCounter.tapped(); sinceTap = 0 }
    let tap = sinceTap < 28 && sinceTap % 10 < 6 ? 0.6 : 0
    sinceTap += 1
    tappedCounter.add(1 + tap + (i < 375 ? 0 : 0.25 * sin(2 * .pi * 2 * Double(i) / 25)))
    if i == 374 { still = tappedCounter.count }
}
check(still == 0, "the alarm's taps counted as \(still) steps")
check((24...31).contains(tappedCounter.count), "30 steps under the alarm counted as \(tappedCounter.count)")
var ahead = Walk(rule: .steps, start: 0)
ahead.live = 40
check(ahead.count == 29 && !ahead.done(now: 2), "the live count alone can't stop it")
ahead.steps = 5
check(ahead.count == 40 && ahead.done(now: 2), "it can once the watch agrees you are walking")

let asr = Prayer(index: 2, day: 100, time: 0)
var log = PrayerLog(keys: [98 * 5 + 3, 99 * 5, 100 * 5, 100 * 5 + 1])
check(log.streak(current: asr.key) == 2, "the open prayer doesn't end a streak")
log.keys.insert(asr.key)
check(log.streak(current: asr.key) == 3 && log.streak(current: asr.key + 2) == 0, "a prayer passed unlogged ends it")
log.keys.remove(asr.key)
let week = log.week(current: asr, missed: false)
check(log.dot(asr.key + 1, current: asr.key, missed: false) == .none, "a later prayer has no dot yet")
check(week.count == 7 && week[4] == [.none, .none, .none, .prayed, .missed], "nothing before the first log is missed")
check(week[5] == [.prayed, .missed, .missed, .missed, .missed] && week[6] == [.prayed, .prayed, .due, .none, .none], "the week's dots")
for style in ReminderStyle.allCases { for p in 0..<5 { for s in 0..<6 { _ = style.line(p, Stage(rawValue: s)!) } } }
print("All checks passed")
