import AVFoundation
import CoreLocation
import CoreMotion
import SwiftUI
import UserNotifications
import WatchKit

/// Runs the alarm: schedules it, rings it, and stops it once you have walked.
///
/// Apple lets a closed watch app ring through one "smart alarm" session at a time, up to 36 hours ahead, 30 minutes long, and
/// only lets the app schedule it while it is open. So each time the app is open it books the next prayer, and plain
/// notifications cover the prayers after that. Apple's alert always has a Stop button; the alarm isn't done until you walk,
/// so it nags 5 and 10 minutes later and rings again when the app is opened within the hour.
final class Model: NSObject, ObservableObject, CLLocationManagerDelegate, WKExtendedRuntimeSessionDelegate {
    static let shared = Model()
    static let ringWindow = 3600.0

    @Published var now = Date().timeIntervalSince1970
    @Published private(set) var window: (current: Prayer, end: Double, next: Prayer)?
    @Published private(set) var ringing: Prayer?
    @Published private(set) var walk: Walk?
    @Published private(set) var log = PrayerLog()
    @Published private(set) var locationDenied = false

    private let store = UserDefaults.standard
    private let location = CLLocationManager()
    private let pedometer = CMPedometer()
    private var session: WKExtendedRuntimeSession?
    private var booked: Prayer?      // the prayer the session is for
    private var timer: Timer?
    private var player: AVAudioPlayer?
    private var beat = 0
    private var active = false

    private override init() {
        super.init()
        store.register(defaults: ["fajrAngle": 15, "ishaAngle": 15])
        log.keys = Set(store.array(forKey: "prayed") as? [Int] ?? [])
        location.delegate = self
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        refresh()
    }

    var stage: Stage? {
        guard let w = window else { return nil }
        return log.keys.contains(w.current.key) ? .prayed : Stage.of(start: w.current.time, end: w.end, now: now)
    }
    var streak: Int { window.map { log.streak(current: $0.current.key) } ?? 0 }
    var sound: Sound { Sound(rawValue: store.integer(forKey: "sound")) ?? .athan }

    private var times: PrayerTimes? {
        guard let loc = store.array(forKey: "loc") as? [Double], loc.count == 2 else { return nil }
        return PrayerTimes(lat: loc[0], lon: loc[1], fajrAngle: Double(store.integer(forKey: "fajrAngle")),
                           ishaAngle: Double(store.integer(forKey: "ishaAngle")), hanafiAsr: store.bool(forKey: "hanafiAsr"))
    }

    // MARK: App life

    func activated() {
        active = true
        if ringing == nil {
            location.requestWhenInUseAuthorization()
            location.requestLocation()
        }
        refresh()
        if ringing == nil, let session, session.state == .running {
            session.invalidate() // walked off while the wrist was down, when Apple doesn't let the app end it
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
            DispatchQueue.main.async { self.book() }
        }
    }

    func deactivated() { active = false }

    /// The settings changed: new times, so a new booking.
    func settingsChanged() {
        refresh()
        book()
    }

    private func tick() {
        now = Date().timeIntervalSince1970
        guard let p = ringing else {
            if let w = window, now >= w.next.time || now >= w.current.time + 86400 { refresh() }
            return
        }
        if now >= p.time + Self.ringWindow {
            stop(walked: false) // an hour in: give up
        } else if walk?.done(now: now) == true {
            stop(walked: true)
        } else {
            beat += 1
            if active, beat % 2 == 0, session?.state != .running { WKInterfaceDevice.current().play(.notification) }
            if active, beat % 5 == 1 { play(sound) }
        }
    }

    /// `ahead`: seconds to look ahead, so a session that starts a moment early finds its own prayer.
    private func refresh(ahead: Double = 0) {
        now = Date().timeIntervalSince1970
        window = times?.window(at: now + ahead)
        if ringing == nil, let p = window?.current, now < p.time + Self.ringWindow, store.object(forKey: "done") as? Int != p.key {
            ring(p)
        }
    }

    // MARK: The alarm

    private func ring(_ p: Prayer) {
        ringing = p
        beat = 0
        let start = Date()
        let rule = StopRule(rawValue: store.integer(forKey: "stop")) ?? .either
        // Steps only, on a watch that can't count them, would never stop: let GPS do it.
        walk = Walk(rule: rule == .steps && !CMPedometer.isStepCountingAvailable() ? .walk10 : rule, start: start.timeIntervalSince1970)
        pedometer.startUpdates(from: start) { [weak self] data, _ in
            guard let n = data?.numberOfSteps.intValue else { return }
            DispatchQueue.main.async { self?.walk?.steps = n }
        }
        if walk!.rule != .steps {
            location.desiredAccuracy = kCLLocationAccuracyBest
            location.startUpdatingLocation()
        }
    }

    private func stop(walked: Bool) {
        guard let p = ringing else { return }
        store.set(p.key, forKey: "done")
        ringing = nil
        walk = nil
        pedometer.stopUpdates()
        location.stopUpdatingLocation()
        player?.stop()
        if session?.state == .running { session?.invalidate() }
        if walked { WKInterfaceDevice.current().play(.success) }
        refresh()
        book()
    }

    func logPrayed(_ p: Prayer) {
        log.keys.insert(p.key)
        store.set(Array(log.keys), forKey: "prayed")
        WKInterfaceDevice.current().play(.success)
    }

    // MARK: Ringing while the app is closed

    private func book() {
        if active, session?.state != .running, let next = window?.next, booked != next {
            session?.invalidate()
            let s = WKExtendedRuntimeSession()
            s.delegate = self
            s.start(at: Date(timeIntervalSince1970: next.time))
            session = s
            booked = next
        }
        notifyLater()
    }

    private func notifyLater() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard let all = times?.prayers(around: now, days: 3) else { return }
        let done = store.object(forKey: "done") as? Int
        var requests: [UNNotificationRequest] = []
        for p in all where p.key != done {
            for wait in [0.0, 300, 600] where p.time + wait > now + 1 && !(wait == 0 && p == booked) {
                let c = UNMutableNotificationContent()
                c.title = "\(p.name) time"
                c.body = wait == 0 ? "Open to start the alarm." : "Still not walked off. Open and walk."
                c.sound = .default
                requests.append(UNNotificationRequest(identifier: "\(p.key)-\(Int(wait))", content: c,
                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: p.time + wait - now, repeats: false)))
            }
        }
        requests.prefix(60).forEach { center.add($0) } // Apple keeps 64 at most
    }

    /// The system reopened the app for a session booked earlier.
    func resume(_ s: WKExtendedRuntimeSession) {
        s.delegate = self
        session = s
        if s.state == .running { extendedRuntimeSessionDidStart(s) }
    }

    func extendedRuntimeSessionDidStart(_ s: WKExtendedRuntimeSession) {
        refresh(ahead: 60)
        // Apple requires a haptic in every alarm session. Once walked off it slows to once a minute, until the app may end it.
        s.notifyUser(hapticType: .notification) { [weak self] _ in self?.ringing == nil ? 60 : 3 }
    }

    func extendedRuntimeSessionWillExpire(_ s: WKExtendedRuntimeSession) {}

    func extendedRuntimeSession(_ s: WKExtendedRuntimeSession, didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: Error?) {
        guard s === session else { return } // replaced by a newer booking
        session = nil
        booked = nil
        if error == nil { book() } else { notifyLater() } // without a session, a plain notification covers that prayer too
    }

    // MARK: GPS

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last, l.horizontalAccuracy >= 0 else { return }
        if ringing != nil {
            guard l.timestamp.timeIntervalSince1970 >= walk?.start ?? 0 else { return } // an old, saved position
            if l.horizontalAccuracy <= 25 {
                walk?.fix(lat: l.coordinate.latitude, lon: l.coordinate.longitude, now: now)
            } else {
                walk?.poorFix()
            }
        } else {
            store.set([l.coordinate.latitude, l.coordinate.longitude], forKey: "loc")
            refresh()
            book()
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        locationDenied = [.denied, .restricted].contains(manager.authorizationStatus)
        if manager.authorizationStatus == .authorizedWhenInUse, ringing == nil { manager.requestLocation() }
    }

    // MARK: Sound

    func play(_ s: Sound) {
        guard let notes = s.notes else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(data: Sound.wav(notes))
        player?.play()
    }
}
