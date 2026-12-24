import SwiftUI
import WatchKit

@main
struct PrayerAlarmApp: App {
    @WKApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var phase
    @StateObject private var model = Model.shared

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
        .onChange(of: phase) { _, new in
            if new == .active { model.activated() } else { model.deactivated() }
        }
    }
}

final class AppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Model.shared.resume(extendedRuntimeSession)
    }
}

struct RootView: View {
    @ObservedObject var model: Model
    @AppStorage("reminders") private var reminders = 0
    @AppStorage("method") private var method = 0
    @State private var asking: Prayer?

    var body: some View {
        if let p = model.ringing, let walk = model.walk {
            AlarmView(prayer: p, walk: walk, now: model.now) // nothing else to tap: only walking stops it
        } else if let w = model.window, let stage = model.stage {
            TabView {
                TodayView(prayer: w.current, stage: stage, share: (w.end - model.now) / (w.end - w.current.time), left: w.end - model.now,
                          next: w.next, streak: model.streak, line: ReminderStyle(rawValue: reminders)?.line(w.current.index, stage)) {
                    asking = w.current
                }
                DayView(rows: model.dayRows, method: Method(rawValue: method)?.title ?? "")
                WeekView(days: model.log.week(current: w.current, missed: stage == .missed), today: w.current.day, streak: model.streak)
                SettingsView(model: model)
            }
            .tabViewStyle(.verticalPage)
            .confirmationDialog("Prayed \(asking?.name ?? "")?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                                titleVisibility: .visible, presenting: asking) { p in
                Button("Yes") { model.logPrayed(p) }
                Button("Not yet", role: .cancel) {}
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "location.fill").foregroundStyle(Color.mint)
                Text(model.locationDenied ? "Allow location for MOVE - Prayer Alarm in the watch's Settings. Prayer times depend on where you are."
                     : "Finding your location. Go near a window.").font(.caption).multilineTextAlignment(.center)
            }
            .padding()
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: Model
    @AppStorage("steps") private var steps = Walk.goals[0]
    @AppStorage("sound") private var sound = 0
    @AppStorage("reminders") private var reminders = 0
    @AppStorage("method") private var method = 0
    @AppStorage("hanafiAsr") private var hanafiAsr = false

    var body: some View {
        NavigationStack {
            Form {
                Picker("To stop it", selection: $steps) { ForEach(Walk.goals, id: \.self) { Text("\($0) steps") } }
                Picker("Sound", selection: $sound) { ForEach(Sound.allCases, id: \.rawValue) { Text($0.title) } }
                Picker("Reminders", selection: $reminders) { ForEach(ReminderStyle.allCases, id: \.rawValue) { Text($0.title) } }
                Section("Prayer times") {
                    Picker("Method", selection: $method) { ForEach(Method.allCases, id: \.rawValue) { Text($0.title) } }
                    Toggle("Hanafi Asr", isOn: $hanafiAsr)
                }
                ForEach(0..<5, id: \.self) { i in
                    Section(Prayer.names[i]) {
                        Toggle("Alarm", isOn: Binding(get: { !model.off.contains(i) }, set: { model.setRings(i, $0) }))
                        Picker("Move time", selection: Binding(get: { model.adjust[i] }, set: { model.setAdjust(i, $0) })) {
                            ForEach(-60...60, id: \.self) { Text($0 > 0 ? "+\($0) min" : "\($0) min") }
                        }
                    }
                }
            }
            .navigationTitle("Settings")
        }
        .onChange(of: sound) { _, new in Sound(rawValue: new).map(model.play) } // hear it as you choose
        .onChange(of: [method, hanafiAsr ? 1 : 0]) { _, _ in model.settingsChanged() }
    }
}
