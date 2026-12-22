import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    static let mint = Color(hex: 0x3DDC97)
    static let gold = Color(hex: 0xE8C268)
}

extension Stage {
    var accent: Color { Color(hex: [0x3DDC97, 0xF2C14E, 0xF28C28, 0xFF4D4D, 0x3DDC97, 0x9AA4AE][rawValue]) }
    var background: Color { Color(hex: [0x0A1410, 0x14110A, 0x1A0F07, 0x2A0909, 0x062A1D, 0x15171A][rawValue]) }
}

/// The time left drains out of a ring that follows the edge of the screen.
struct EdgeRing: View {
    var share: Double
    var color: Color
    var body: some View {
        ZStack {
            shape.stroke(color.opacity(0.18), lineWidth: 7)
            shape.trim(from: 0, to: min(max(share, 0), 1)).stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
        }
        .padding(5)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
    private var shape: EdgePath { EdgePath() }
}

/// A rounded rectangle drawn clockwise from the top centre, so a trimmed ring starts at 12 o'clock.
struct EdgePath: Shape {
    func path(in r: CGRect) -> Path {
        let c = min(r.width, r.height) * 0.24
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: c)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: c)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: c)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: c)
        p.closeSubpath()
        return p
    }
}

struct Streak: View {
    var count: Int
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "flame.fill").foregroundStyle(count > 0 ? Color(hex: 0xFF8A3D) : .gray)
            Text("\(count)").monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) prayers in a row")
    }
}

/// The main screen: the prayer whose time it is, and how much of it is left.
struct TodayView: View {
    var prayer: Prayer
    var stage: Stage
    var share: Double // of the prayer's time left
    var left: Double  // seconds
    var next: Prayer
    var streak: Int
    var line: (text: String, source: String?)?
    var onPrayed: () -> Void

    var body: some View {
        ZStack {
            stage.background.ignoresSafeArea()
            EdgeRing(share: stage == .prayed ? 1 : share, color: stage.accent)
            VStack(spacing: 3) {
                if stage == .prayed {
                    Streak(count: streak).font(.title2.weight(.semibold))
                    Text("\(prayer.name) prayed").font(.caption).foregroundStyle(stage.accent)
                } else {
                    Text(stage == .missed ? "\(prayer.name) has passed" : prayer.name).font(.headline).foregroundStyle(stage.accent)
                    Text(stage == .missed ? "Pray it now" : Self.short(left)).font(.title2.weight(.semibold)).monospacedDigit()
                }
                if let line {
                    Text(line.text).font(.caption2).multilineTextAlignment(.center).lineLimit(4).minimumScaleFactor(0.7)
                    if let source = line.source { Text(source).font(.system(size: 10)).foregroundStyle(stage.accent) }
                }
                if stage == .prayed {
                    Text("\(next.name) at \(Date(timeIntervalSince1970: next.time), style: .time)").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Button("I prayed", action: onPrayed).buttonStyle(.plain).font(.caption.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 7).background(stage.accent.opacity(0.25), in: Capsule())
                }
            }
            .padding(.horizontal, 20)
        }
        .foregroundStyle(.white)
    }

    static func short(_ secs: Double) -> String {
        let m = Int((secs / 60).rounded(.up)) // up, so it never shows 0m while time is left
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }
}

/// The alarm. The ring fills as you walk, and the alarm stops when it closes.
struct AlarmView: View {
    var prayer: Prayer
    var walk: Walk
    var now: Double

    var body: some View {
        let steps = walk.bySteps(now: now)
        let have = steps ? Double(walk.count ?? 0) : walk.metres
        let goal = steps ? Double(walk.rule.steps) : walk.rule.metres
        ZStack {
            Color(hex: Int(now) % 2 == 0 ? 0x3A0B0B : 0x1C0606).ignoresSafeArea()
            EdgeRing(share: (have ?? 0) / max(goal, 1), color: have == nil ? Color(hex: 0xF2C14E) : .mint)
            VStack(spacing: 2) {
                Text(prayer.name).font(.title3.weight(.semibold))
                Text("Walk to stop").font(.caption).foregroundStyle(Color(hex: 0xFFB4B4))
                if let have {
                    Text("\(Int(have))").font(.system(size: 46, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text("of \(Int(goal)) \(steps ? "steps" : "m")").font(.caption)
                } else {
                    Text("Finding GPS").font(.headline).foregroundStyle(Color(hex: 0xF2C14E)).padding(.top, 8)
                    Text("Go near a window").font(.caption2)
                }
                if walk.rule == .either, !steps, let n = walk.count { Text("or \(n) of \(walk.rule.steps) steps").font(.caption2).opacity(0.8) }
            }
            .padding(.horizontal, 20)
        }
        .foregroundStyle(.white)
    }
}

struct DayRow {
    var name: String
    var time: Double?
    var dot: PrayerLog.Dot? // nil for sunrise
    var rings: Bool
    var current: Bool
}

/// The day's times. Grey: that prayer's alarm is off.
struct DayView: View {
    var rows: [DayRow]
    var method: String

    var body: some View {
        VStack(spacing: 2) {
            ForEach(rows, id: \.name) { r in
                HStack(spacing: 6) {
                    ZStack { if let d = r.dot { DotView(dot: d) } }.frame(width: 13)
                    Text(r.name)
                    Spacer(minLength: 0)
                    if let t = r.time { Text(Date(timeIntervalSince1970: t), style: .time).monospacedDigit() } else { Text("--") }
                }
                .font(.system(size: 13.5, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(r.dot == nil || !r.rings ? Color(hex: 0x8FA79B) : .white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(r.current ? Color(hex: 0x12382A) : .clear, in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityValue(r.rings ? "" : "Alarm off")
            }
            Text(rows.allSatisfy(\.rings) ? method : "Grey: alarm off").font(.system(size: 11)).foregroundStyle(Color(hex: 0x7FB89B))
                .lineLimit(1).minimumScaleFactor(0.7).padding(.top, 2)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x07120E).ignoresSafeArea())
    }
}

/// Seven days ending today, a row a prayer. A day with all five turns gold.
struct WeekView: View {
    var days: [[PrayerLog.Dot]]
    var today: Int // day number, for the weekday letters
    var streak: Int

    var body: some View {
        let dots = days.joined()
        let prayed = dots.filter { $0 == .prayed }.count
        let due = prayed + dots.filter { $0 == .missed }.count
        VStack(spacing: 4) {
            Streak(count: streak).font(.title3.weight(.semibold))
            Grid(horizontalSpacing: 7, verticalSpacing: 5) {
                GridRow {
                    Text("")
                    ForEach(0..<7, id: \.self) { c in
                        Text(["T", "F", "S", "S", "M", "T", "W"][(today - 6 + c) % 7]) // day 0 was a Thursday
                            .foregroundStyle(c == 6 ? .white : .gray)
                    }
                }
                ForEach(0..<5, id: \.self) { k in
                    GridRow {
                        Text(String(Prayer.names[k].prefix(1))).foregroundStyle(.gray)
                        ForEach(0..<7, id: \.self) { c in DotView(dot: days[c][k], full: days[c].allSatisfy { $0 == .prayed }) }
                    }
                }
            }
            .font(.system(size: 10, weight: .medium))
            Text(due == 0 ? "Log a prayer to begin" : "\(prayed) of \(due) prayed").font(.caption2).foregroundStyle(Color(hex: 0x7FB89B))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x07120E).ignoresSafeArea())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(streak) prayers in a row. \(prayed) of \(due) prayed this week.")
    }
}

struct DotView: View {
    var dot: PrayerLog.Dot
    var full = false // all five prayed that day

    var body: some View {
        Group {
            switch dot {
            case .prayed: Circle().fill(full ? Color.gold : .mint)
            case .missed: Circle().strokeBorder(Color(hex: 0xB04040), lineWidth: 1.5)
            case .due: Circle().strokeBorder(Color(hex: 0xF2C14E), lineWidth: 1.5)
            case .none: Circle().fill(Color(hex: 0x2A4438)).frame(width: 4, height: 4)
            }
        }
        .frame(width: 13, height: 13)
    }
}
