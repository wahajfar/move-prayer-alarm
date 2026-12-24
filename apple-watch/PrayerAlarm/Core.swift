import Foundation

// Everything that needs no watch: prayer times, the walk-off check, the prayer log and the reminder lines.
// The same rules as the Garmin app; Tests/main.swift checks them against the same reference times.

struct Prayer: Equatable {
    static let names = ["Fajr", "Dhuhr", "Asr", "Maghrib", "Isha"]
    let index: Int   // 0 Fajr ... 4 Isha
    let day: Int     // the calendar day it belongs to, in days since 1970
    let time: Double // when it starts, seconds since 1970
    var name: String { Prayer.names[index] }
    var key: Int { day * 5 + index } // stays the same when a new location moves the time a little
}

/// Calculation methods, checked against api.aladhan.com. The raw values are saved in the settings.
/// Umm al-Qura's Isha is 120 minutes in Ramadan: use the minute correction then.
enum Method: Int, CaseIterable {
    case isna, mwl, egypt, karachi, ummAlQura, gulf, kuwait, qatar, singapore, france

    var title: String {
        ["ISNA", "Muslim World League", "Egypt", "Karachi", "Umm al-Qura", "Gulf", "Kuwait", "Qatar", "Singapore", "France (UOIF)"][rawValue]
    }
    /// An Isha over 30 is minutes after Maghrib.
    var angles: (fajr: Double, isha: Double) {
        [(15, 15), (18, 17), (19.5, 17.5), (18, 18), (18.5, 90), (19.5, 90), (18, 17.5), (18, 90), (20, 18), (12, 12)][rawValue]
    }
}

/// Prayer times worked out on the watch (praytimes.org formulas), no phone or internet needed.
struct PrayerTimes {
    var lat: Double
    var lon: Double
    var fajrAngle = 15.0
    var ishaAngle = 15.0 // over 30: minutes after Maghrib
    var hanafiAsr = false
    var adjust = [0, 0, 0, 0, 0] // minutes added to each prayer, to match your mosque
    var utcOffset = Double(TimeZone.current.secondsFromGMT())

    private static let deg = Double.pi / 180
    private static func fix(_ a: Double, _ b: Double) -> Double { a - b * (a / b).rounded(.down) }

    /// Declination in radians and equation of time in hours, d days after J2000.
    private static func sun(_ d: Double) -> (decl: Double, eqt: Double) {
        let g = fix(357.529 + 0.98560028 * d, 360) * deg
        let q = fix(280.459 + 0.98564736 * d, 360)
        let l = (q + 1.915 * sin(g) + 0.020 * sin(2 * g)) * deg
        let e = (23.439 - 0.00000036 * d) * deg
        let ra = atan2(cos(e) * sin(l), cos(l)) / deg / 15
        return (asin(sin(e) * sin(l)), q / 15 - fix(ra, 24))
    }

    /// Solar hour when the sun is `angle` degrees below the horizon, or nil if it never gets there.
    private func angleTime(_ d0: Double, _ angle: Double, _ t: Double, before: Bool) -> Double? {
        let s = Self.sun(d0 + t), r = lat * Self.deg
        let noon = Self.fix(12 - s.eqt, 24)
        let c = (-sin(angle * Self.deg) - sin(s.decl) * sin(r)) / (cos(s.decl) * cos(r))
        guard c >= -1, c <= 1 else { return nil }
        let h = acos(c) / Self.deg / 15
        return before ? noon - h : noon + h
    }

    /// Fajr, Dhuhr, Asr, Maghrib, Isha and sunrise of a calendar day, in seconds since 1970.
    /// When Fajr's or Isha's angle never happens (high latitude in summer) it falls back to the middle of the night.
    func times(day: Int) -> [Double?] {
        let midnight = Double(day) * 86400
        let d0 = Double(day) - 10957.5 - lon / 360
        let sunrise = angleTime(d0, 0.833, 6 / 24, before: true)
        let sunset = angleTime(d0, 0.833, 18 / 24, before: false)
        var fajr = angleTime(d0, fajrAngle, 5 / 24, before: true)
        var isha = ishaAngle <= 30 ? angleTime(d0, ishaAngle, 18 / 24, before: false) : sunset.map { $0 + ishaAngle / 60 }
        let dhuhr = Self.fix(12 - Self.sun(d0 + 0.5).eqt, 24)
        let z = abs(lat * Self.deg - Self.sun(d0 + 13 / 24).decl)
        let asr = angleTime(d0, -atan(1 / ((hanafiAsr ? 2 : 1) + tan(z))) / Self.deg, 13 / 24, before: false)
        if let sunrise, let sunset {
            let half = (24 - sunset + sunrise) / 2
            if fajr == nil || sunrise - fajr! > half { fajr = sunrise - half }
            if isha == nil || isha! - sunset > half { isha = sunset + half }
        }
        return zip([fajr, dhuhr, asr, sunset, isha, sunrise], adjust + [0]).map { h, minutes in
            h.map { midnight + (($0 - lon / 15) * 3600).rounded(.towardZero) + Double(minutes * 60) }
        }
    }

    /// The calendar day at `now`, in days since 1970.
    func day(at now: Double) -> Int { Int(((now + utcOffset) / 86400).rounded(.down)) }

    /// Every prayer from the day before `now` to `days` days after it, in order.
    func prayers(around now: Double, days: Int = 1) -> [Prayer] {
        let today = day(at: now)
        return (today - 1...today + days).flatMap { day in
            times(day: day).prefix(5).enumerated().compactMap { i, t in t.map { Prayer(index: i, day: day, time: $0) } }
        }.sorted { $0.time < $1.time }
    }

    /// The prayer whose time it is, when its time ends (Fajr at sunrise, the others at the next prayer), and the next prayer.
    func window(at now: Double) -> (current: Prayer, end: Double, next: Prayer)? {
        let all = prayers(around: now)
        guard let i = all.lastIndex(where: { $0.time <= now }), i + 1 < all.count else { return nil }
        let p = all[i], next = all[i + 1]
        var end = next.time
        if p.index == 0, let rise = times(day: p.day)[5], rise > p.time { end = min(end, rise) }
        return (p, end, next)
    }
}

enum Stage: Int {
    case calm, nudge, warning, lastCall, prayed, missed

    /// calm: over half the time left. nudge: under half. warning: under a quarter, or 30 min. lastCall: 10 min.
    static func of(start: Double, end: Double, now: Double) -> Stage {
        let left = end - now
        if left <= 0 { return .missed }
        if left <= 600 { return .lastCall }
        let share = left / (end - start)
        if share <= 0.25 || left < 1800 { return .warning }
        return share <= 0.5 ? .nudge : .calm
    }
}

/// What stops the alarm. The raw values are saved in the settings.
enum StopRule: Int, CaseIterable {
    case either, walk10, walk20, walk50, steps

    var title: String { ["10 m or 30 steps", "Walk 10 m", "Walk 20 m", "Walk 50 m", "30 steps, no GPS"][rawValue] }
    var metres: Double { [10, 10, 20, 50, 0][rawValue] } // 0: steps only, GPS stays off
    var steps: Int { [30, 30, 60, 150, 30][rawValue] }   // the fallback when GPS can't measure
}

/// Counts steps as they happen, from the accelerometer: the watch's own count arrives in batches.
struct StepCounter {
    static let rate = 25.0 // samples a second
    private(set) var count = 0
    private var run = 0             // steps in the current rhythm
    private var gap = 99            // samples since the last step
    private var up = false          // on the high side of a step
    private var slow = 1.0          // average pull, about 1 G
    private var fast = 1.0          // the pull with fast shaking, smoothed out
    private var skip = 0            // samples left to ignore

    /// Three steps in rhythm, the last under 1.5 s ago.
    var walking: Bool { run >= 3 && gap <= 38 }

    /// The alarm is tapping the wrist: that shakes the sensor too, so ignore the next 1.2 s.
    mutating func tapped() { skip = 30 }

    /// One sample of total pull in G.
    // shortcut: the 0.06 G bump that makes a step is not tuned on a real wrist; change it if walks count too low or high.
    mutating func add(_ g: Double) {
        if skip > 0 {
            skip -= 1
            (run, gap, up) = (0, 99, false)
            return
        }
        slow += (g - slow) * 0.04
        fast += (g - fast) * 0.35
        gap += 1
        if up {
            up = fast > slow
        } else if fast > slow + 0.06, gap >= 7 { // no two steps within 0.28 s
            up = true
            run = gap <= 38 ? run + 1 : 1 // 1.5 s without a step ends the rhythm
            gap = 0
            // One bump is just an arm moving. The third in rhythm is walking, and counts the two before it.
            count += run == 3 ? 3 : (run > 3 ? 1 : 0)
        }
    }
}

/// Decides when you have walked off.
struct Walk {
    static let settleFixes = 5   // skip the first GPS fixes: a fresh fix jumps around while it settles
    static let anchorFixes = 3   // the next ones are averaged into where you started, so one bad fix can't set it
    static let farFixes = 3      // fixes in a row past the distance, so one stray fix can't stop it
    static let minSteps = 5      // GPS can drift 10 m while you lie still, your feet can't
    static let noGpsSecs = 90.0  // the signal counts as gone after this long without a usable fix

    let rule: StopRule
    let start: Double
    var steps: Int?              // the watch's own count since the alarm started, nil when it isn't counting
    var live = 0                 // StepCounter's count, ahead of the watch's own
    private(set) var metres: Double? // from the start point, nil until there is one
    private var fixes = 0, far = 0
    private var anchor = (lat: 0.0, lon: 0.0)
    private var fixAt: Double

    init(rule: StopRule, start: Double) {
        self.rule = rule
        self.start = start
        fixAt = start
    }

    /// Feed a usable GPS fix, in degrees.
    mutating func fix(lat: Double, lon: Double, now: Double) {
        fixAt = now
        fixes += 1
        guard fixes > Self.settleFixes else { return }
        if fixes <= Self.settleFixes + Self.anchorFixes {
            anchor.lat += lat / Double(Self.anchorFixes)
            anchor.lon += lon / Double(Self.anchorFixes)
            if fixes == Self.settleFixes + Self.anchorFixes { metres = 0 }
            return
        }
        // Flat-earth distance is exact enough over 50 m.
        let rad = Double.pi / 180
        let x = (lon - anchor.lon) * rad * cos((lat + anchor.lat) / 2 * rad)
        let y = (lat - anchor.lat) * rad
        metres = (x * x + y * y).squareRoot() * 6371000
        far = metres! >= rule.metres ? far + 1 : 0
    }

    /// A fix too poor to use breaks a run of far ones.
    mutating func poorFix() { far = 0 }

    /// The steps to show and go by. The live count can't finish the walk until the watch's own count agrees you are walking.
    var count: Int? {
        guard steps != nil || live > 0 else { return nil }
        let own = steps ?? 0
        return max(own, own < Self.minSteps ? min(live, rule.steps - 1) : live)
    }

    /// Steps count instead of metres while GPS can't measure the walk: no start point yet, or the signal went.
    func bySteps(now: Double) -> Bool {
        rule == .steps || count != nil && (metres == nil || now - fixAt >= Self.noGpsSecs)
    }

    func done(now: Double) -> Bool {
        if rule != .steps, far >= Self.farFixes, steps == nil || steps! >= Self.minSteps { return true }
        guard let count, count >= rule.steps else { return false }
        return rule == .either || bySteps(now: now)
    }
}

/// The prayers logged as prayed, by Prayer.key.
struct PrayerLog {
    enum Dot { case none, prayed, missed, due }
    var keys: Set<Int> = []

    /// Prayers logged in a row up to now. The current one may still be open; any earlier gap ends the streak.
    func streak(current: Int) -> Int {
        var k = keys.contains(current) ? current : current - 1
        var n = 0
        while keys.contains(k) { n += 1; k -= 1 }
        return n
    }

    func dot(_ k: Int, current: Int, missed: Bool) -> Dot {
        if keys.contains(k) { return .prayed }
        if k == current && !missed { return .due }
        return k >= keys.min() ?? Int.max && k <= current ? .missed : .none
    }

    /// The week screen: 7 days ending with the current prayer's, 5 dots each, Fajr first.
    /// Time before the first prayer ever logged is left empty, not shown as missed.
    func week(current: Prayer, missed: Bool) -> [[Dot]] {
        (current.day - 6...current.day).map { day in
            (0..<5).map { dot(day * 5 + $0, current: current.key, missed: missed) }
        }
    }
}

enum ReminderStyle: Int, CaseIterable {
    case quran, gentle, timeOnly

    var title: String { ["Quran & hadith", "Gentle", "Time only"][rawValue] }

    func line(_ prayer: Int, _ stage: Stage) -> (text: String, source: String?)? {
        let name = Prayer.names[prayer]
        switch self {
        case .timeOnly:
            return nil
        case .gentle:
            return [("Take your time.", nil), ("Half the window is gone.", nil), ("Don't let \(name) slip.", nil),
                    ("Pray now. \(name) is almost gone.", nil), ("May Allah accept it.", nil), nil][stage.rawValue]
        case .quran:
            // A few prayers have a sharper line of their own.
            if stage == .warning && (prayer == 0 || prayer == 4) {
                return ("No prayer is heavier on the hypocrites than Fajr and Isha.", "Bukhari 657")
            }
            if stage == .lastCall && prayer == 0 {
                return ("A head crushed again and again, for sleeping through the obligatory prayers.", "Bukhari 7047")
            }
            if stage == .lastCall && prayer == 2 {
                return ("Missing Asr is like losing your family and your wealth.", "Bukhari 552")
            }
            return [("Prayer is a duty on the believers at the appointed times.", "Quran 4:103"),
                    ("The first deed you will be questioned about is your prayer.", "Tirmidhi 413"),
                    ("Woe to those who pray, but are heedless of their prayer.", "Quran 107:4-5"),
                    ("\u{201C}What has landed you in Hell?\u{201D} \u{201C}We were not of those who prayed.\u{201D}", "Quran 74:42-43"),
                    ("Successful indeed are the believers: those who humble themselves in prayer.", "Quran 23:1-2"),
                    ("Between a man and disbelief is abandoning the prayer.", "Sahih Muslim 82")][stage.rawValue]
        }
    }
}
