from pathlib import Path
import sys
root=Path(sys.argv[1])
def edit(path,changes):
 p=root/path;s=p.read_text()
 for old,new in changes:
  assert s.count(old)==1,(path,old,s.count(old))
  s=s.replace(old,new,1)
 p.write_text(s)
edit("MedTrack/Models.swift",[('    var form: MedicationForm = .tablet','    var form: MedicationForm = .tablet\n    var floatingColor: String? = nil')])
edit("MedTrack/EditMedicationView.swift",[('            Picker("Form", selection: $medicine.form) {','''            Picker("Floating pill colour", selection: Binding(
                get: { medicine.floatingColor ?? "Blue" },
                set: { medicine.floatingColor = $0 })) {
                ForEach(["Blue", "White", "Pink", "Yellow", "Green", "Purple"], id: \.self) { Text($0) }
            }
            Text("Choose the appearance yourself. A reminder illustration is not a pill-identification tool.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Form", selection: $medicine.form) {''')])
edit("MedTrack/MoreView.swift",[
 ('import UIKit', 'import UIKit\nimport CoreFoundation'),
 ('    @State private var shareURL: URL?','''    @AppStorage("medtrack.floatingEnabled") private var floatingEnabled = false
    @AppStorage("medtrack.floatingMotion") private var floatingMotion = "Sensor"
    @AppStorage("medtrack.floatingSize") private var floatingSize = 58.0
    @State private var shareURL: URL?'''),
 ('                Section("Notification sounds") {','''                Section("Floating medication reminders") {
                    Toggle("Floating pills", isOn: $floatingEnabled)
                    if floatingEnabled {
                        Picker("Movement", selection: $floatingMotion) {
                            Text("Tilt sensors").tag("Sensor")
                            Text("Continuous float").tag("Drift")
                        }
                        VStack(alignment: .leading) {
                            Text("Pill size: \(Int(floatingSize)) pt")
                            Slider(value: $floatingSize, in: 44...78, step: 2)
                        }
                        Button {
                            ReminderService.shared.previewFloatingPill { result in message = result }
                        } label: {
                            Label("Test floating pill in 5 seconds", systemImage: "pills")
                        }
                    }
                    Text("Requires the separate MedTrack Floating Pills companion tweak on a supported jailbroken device. Pills appear only while unlocked; native reminders remain enabled. Test pills never log a dose.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .onChange(of: floatingEnabled) { enabled in
                    if !enabled { CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(rawValue: "com.nextsolution.medtrack.float.disable" as CFString), nil, nil, true) }
                    store.rebuildReminders()
                }
                .onChange(of: floatingMotion) { _ in store.rebuildReminders() }
                .onChange(of: floatingSize) { _ in store.rebuildReminders() }

                Section("Notification sounds") {'''),
 ('1.3.2 • Test 11','1.3.3 • Test 12')])
edit("MedTrack/ReminderService.swift",[
 ('        case "TAKEN":','''        case UNNotificationDefaultActionIdentifier:
            guard medicine.confirmed, !medicine.archived, !medicine.paused,
                  medicine.schedule == .daily, let day = item.scheduledDay,
                  store.status(for: medicine, on: day) == nil else { return }
            store.floatingLogRequest = FloatingLogRequest(medicine: medicine, day: day)
        case "TAKEN":
            guard medicine.canNotify, let day = item.scheduledDay,
                  store.status(for: medicine, on: day) == nil else { return }'''),
 ('        case "SKIP":','''        case "SKIP":
            guard medicine.canNotify, let day = item.scheduledDay,
                  store.status(for: medicine, on: day) == nil else { return }'''),
 ('        return content\n    }','''        if UserDefaults.standard.bool(forKey: "medtrack.floatingEnabled") {
            let defaults = UserDefaults.standard
            let mode = defaults.string(forKey: "medtrack.floatingMotion") == "Drift" ? "Drift" : "Sensor"
            let size = min(78, max(44, defaults.object(forKey: "medtrack.floatingSize") as? Double ?? 58))
            let color = medicine.floatingColor ?? "Blue"
            // Native notification remains available even when tweak is not installed.
            content.subtitle = "Floating • \(medicine.form.rawValue) • \(color) • \(mode) • \(Int(size))"
            content.threadIdentifier = "medtrack.float.\(medicine.id.uuidString).\(Int(scheduledDay.timeIntervalSince1970))"
            content.userInfo["floatingEnabled"] = true
            content.userInfo["floatingForm"] = medicine.form.rawValue
            content.userInfo["floatingColor"] = color
            content.userInfo["floatingMotion"] = mode
            content.userInfo["floatingSize"] = size
        }
        return content
    }

    func previewFloatingPill(completion: @escaping (String) -> Void) {
        let c = UNMutableNotificationContent()
        c.title = "MedTrack test pill"
        c.body = "Preview only — no medication dose will be recorded."
        c.subtitle = "Floating • Capsule • Blue • Sensor • 58"
        c.threadIdentifier = "medtrack.float.preview"
        c.userInfo = ["floatingEnabled": true, "floatingPreview": true]
        c.sound = .default
        let req = UNNotificationRequest(identifier: "medtrack.float.preview", content: c,
                  trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))
        center.add(req) { error in
            DispatchQueue.main.async { completion(error.map { $0.localizedDescription } ?? "Test scheduled. Return to the Home Screen.") }
        }
    }''')])
edit("MedTrack/MedicationStore.swift",[
 ('    @Published var notificationsAuthorized = false','''    @Published var notificationsAuthorized = false
    @Published var floatingLogRequest: FloatingLogRequest?'''),
 ('@MainActor\nfinal class MedicationStore','''struct FloatingLogRequest: Identifiable {
    let id = UUID()
    let medicine: Medication
    let day: Date
}

@MainActor
final class MedicationStore''')])
edit("MedTrack/TodayView.swift",[('private struct MedicationLogSheet: View','struct MedicationLogSheet: View')])
edit("MedTrack/MedTrackApp.swift",[('                .sheet(isPresented: $showingSetup) { SetupReviewView() .environmentObject(store) }','''                .sheet(isPresented: $showingSetup) { SetupReviewView() .environmentObject(store) }
                .sheet(item: $store.floatingLogRequest) { route in
                    MedicationLogSheet(medicine: route.medicine, scheduledDate: route.day)
                        .environmentObject(store)
                }''')])
edit("MedTrack/CloudBackup.swift",[
 ('    var notificationToneOverrides: [String: String]? = nil','''    var notificationToneOverrides: [String: String]? = nil
    var floatingEnabled: Bool? = nil
    var floatingMotion: String? = nil
    var floatingSize: Double? = nil'''),
 ('        snapshot.notificationTone = MedTrackNotificationTones.selectedGlobal','''        snapshot.floatingEnabled = values.object(forKey: "medtrack.floatingEnabled") as? Bool
        snapshot.floatingMotion = values.string(forKey: "medtrack.floatingMotion")
        snapshot.floatingSize = values.object(forKey: "medtrack.floatingSize") as? Double
        snapshot.notificationTone = MedTrackNotificationTones.selectedGlobal'''),
 ('        values.set(theme, forKey: "medtrack.theme")','''        if let floatingEnabled { values.set(floatingEnabled, forKey: "medtrack.floatingEnabled") }
        if let floatingMotion { values.set(floatingMotion == "Drift" ? "Drift" : "Sensor", forKey: "medtrack.floatingMotion") }
        if let floatingSize { values.set(min(78, max(44, floatingSize)), forKey: "medtrack.floatingSize") }
        values.set(theme, forKey: "medtrack.theme")''')])
edit("generate_project.py",[("'CURRENT_PROJECT_VERSION':'11'","'CURRENT_PROJECT_VERSION':'12'"),("'MARKETING_VERSION':'1.3.2'","'MARKETING_VERSION':'1.3.3'")])
print("Build 12 patch: opt-in floating reminder metadata, appearance, safe native actions, preview, backup. Widget untouched.")
