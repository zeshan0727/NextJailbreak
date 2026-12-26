import Combine
import SwiftUI
import UserNotifications

enum VisitReminderKeys {
    static let todayOn = "aspire.reminders.today.on"
    static let todayTime = "aspire.reminders.today.minutes"
    static let tomorrowOn = "aspire.reminders.tomorrow.on"
    static let tomorrowTime = "aspire.reminders.tomorrow.minutes"
    static let defaultToday = 7 * 60
    static let defaultTomorrow = 22 * 60
}

struct VisitReminder: Equatable {
    let id: String
    let fireAt: Date
    let title: String
    let body: String
}

/// Reminds on the morning of each day that has visits, and on the evening before it.
@MainActor
final class VisitReminders: NSObject, ObservableObject {
    static let shared = VisitReminders()

    @Published private(set) var next: VisitReminder?
    @Published private(set) var permission: UNAuthorizationStatus = .notDetermined
    /// Set when a reminder is tapped, so the app can open Visits.
    @Published var openVisits = false

    private static let prefix = "aspire.visit."
    /// iOS keeps 64 waiting notifications for each app. The rest are added the next time the app is used.
    private static let limit = 60

    private weak var store: AspireStore?
    private var watching: AnyCancellable?
    private var running = false
    private var again = false

    private static var isPreview: Bool {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("-gardenDemo")
        #else
        return false
        #endif
    }

    func attach(_ store: AspireStore) {
        guard self.store == nil else { return }
        self.store = store
        // Planning, moving or finishing a visit updates the reminders by itself.
        watching = store.$data
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in Task { @MainActor in await self?.refresh() } }
    }

    // MARK: What to say and when

    static func plan(store: AspireStore, now: Date = Date(), defaults: UserDefaults = .standard, calendar: Calendar = .current) -> [VisitReminder] {
        let todayOn = defaults.object(forKey: VisitReminderKeys.todayOn) as? Bool ?? true
        let tomorrowOn = defaults.object(forKey: VisitReminderKeys.tomorrowOn) as? Bool ?? true
        let todayTime = defaults.object(forKey: VisitReminderKeys.todayTime) as? Int ?? VisitReminderKeys.defaultToday
        let tomorrowTime = defaults.object(forKey: VisitReminderKeys.tomorrowTime) as? Int ?? VisitReminderKeys.defaultTomorrow
        guard todayOn || tomorrowOn else { return [] }

        var finished: [String: Set<Int>] = [:]
        func isDone(_ visit: ScheduledMaintenanceVisit) -> Bool {
            let month = calendar.dateComponents([.year, .month], from: visit.scheduledAt)
            let key = "\(visit.customerID)-\(month.year ?? 0)-\(month.month ?? 0)"
            if finished[key] == nil { finished[key] = Set(store.visitAssignments(for: visit.customerID, in: visit.scheduledAt).keys) }
            return finished[key]?.contains(visit.slot) == true
        }

        var days: [Date: [(time: Date, name: String)]] = [:]
        let start = calendar.startOfDay(for: now)
        for visit in store.visitSchedules where visit.scheduledAt >= start {
            guard let customer = store.customer(id: visit.customerID), customer.isActive,
                  customer.resolvedType == .monthlyMaintenance, !isDone(visit) else { continue }
            days[calendar.startOfDay(for: visit.scheduledAt), default: []].append((visit.scheduledAt, customer.name))
        }

        func at(_ minutes: Int, on day: Date) -> Date? {
            calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
        }
        var reminders: [VisitReminder] = []
        for (day, visits) in days {
            let stamp = calendar.dateComponents([.year, .month, .day], from: day)
            let name = String(format: "%04d-%02d-%02d", stamp.year ?? 0, stamp.month ?? 0, stamp.day ?? 0)
            let count = visits.count == 1 ? "1 visit" : "\(visits.count) visits"
            let body = text(for: visits)
            if todayOn, let fire = at(todayTime, on: day), fire > now {
                reminders.append(VisitReminder(id: "\(prefix)today.\(name)", fireAt: fire, title: "\(count) due today", body: body))
            }
            if tomorrowOn, let before = calendar.date(byAdding: .day, value: -1, to: day), let fire = at(tomorrowTime, on: before), fire > now {
                reminders.append(VisitReminder(id: "\(prefix)tomorrow.\(name)", fireAt: fire, title: "\(count) scheduled tomorrow", body: body))
            }
        }
        return Array(reminders.sorted { $0.fireAt < $1.fireAt }.prefix(limit))
    }

    private static func text(for visits: [(time: Date, name: String)]) -> String {
        let clock = DateFormatter()
        clock.dateStyle = .none
        clock.timeStyle = .short
        let sorted = visits.sorted { $0.time < $1.time }
        var lines = sorted.prefix(8).map { "\(clock.string(from: $0.time))  \($0.name)" }
        if sorted.count > 8 { lines.append("and \(sorted.count - 8) more") }
        return lines.joined(separator: "\n")
    }

    // MARK: Keeping iOS up to date

    func refresh() async {
        guard let store else { return }
        if running { again = true; return }
        running = true
        repeat {
            again = false
            await update(store)
        } while again
        running = false
    }

    private func update(_ store: AspireStore) async {
        let center = UNUserNotificationCenter.current()
        let reminders = Self.plan(store: store)
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined, !reminders.isEmpty, !Self.isPreview {
            _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        permission = status

        let wanted = Set(reminders.map(\.id))
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) && !wanted.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        for reminder in reminders {
            let content = Self.content(title: reminder.title, body: reminder.body)
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireAt)
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
        }
        next = reminders.first
    }

    /// Shows a reminder a few seconds from now, with the next real one's text when there is one.
    func sendTest() async -> Bool {
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .badge, .sound])
        permission = await center.notificationSettings().authorizationStatus
        guard permission != .denied, permission != .notDetermined else { return false }
        let content = Self.content(title: next?.title ?? "Test reminder", body: next?.body ?? "Visit reminders are working.")
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        do { try await center.add(UNNotificationRequest(identifier: "aspire.visit-test", content: content, trigger: trigger)) } catch { return false }
        return true
    }

    private static func content(title: String, body: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = "aspire.visits"
        return content
    }
}

extension VisitReminders: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // Other alerts stay quiet while the app is open, as before.
        completionHandler(notification.request.identifier.hasPrefix("aspire.visit") ? [.banner, .list, .sound] : [])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let isVisit = response.notification.request.identifier.hasPrefix("aspire.visit")
        DispatchQueue.main.async {
            if isVisit { VisitReminders.shared.openVisits = true }
            completionHandler()
        }
    }
}

// MARK: - Settings

struct VisitReminderSettingsView: View {
    @ObservedObject private var reminders = VisitReminders.shared
    @AppStorage(VisitReminderKeys.todayOn) private var todayOn = true
    @AppStorage(VisitReminderKeys.todayTime) private var todayTime = VisitReminderKeys.defaultToday
    @AppStorage(VisitReminderKeys.tomorrowOn) private var tomorrowOn = true
    @AppStorage(VisitReminderKeys.tomorrowTime) private var tomorrowTime = VisitReminderKeys.defaultTomorrow
    @State private var message: String?

    var body: some View {
        AspireForm {
            if reminders.permission == .denied {
                AspireSection(footer: "Aspire is not allowed to send notifications on this iPhone.") {
                    Button { openSettings() } label: { Label(AspireDesign.title("Turn On in iPhone Settings"), systemImage: "bell.slash") }
                }
            }
            AspireSection(AspireDesign.title("Same Day"), footer: "Lists the visits due that day. Finished visits are left out.") {
                Toggle(AspireDesign.title("Visits Due Today"), isOn: $todayOn)
                if todayOn { DatePicker("Time", selection: clock($todayTime), displayedComponents: .hourAndMinute) }
            }
            AspireSection(AspireDesign.title("Evening Before"), footer: "Lists the visits scheduled for the next day.") {
                Toggle(AspireDesign.title("Visits Tomorrow"), isOn: $tomorrowOn)
                if tomorrowOn { DatePicker("Time", selection: clock($tomorrowTime), displayedComponents: .hourAndMinute) }
            }
            AspireSection(footer: "Days without a scheduled visit stay quiet.") {
                LabeledContent(AspireDesign.title("Next Reminder"), value: nextText)
                Button { test() } label: { Label(AspireDesign.title("Send a Test"), systemImage: "bell.badge") }
            }
        }
        .navigationTitle(AspireDesign.title("Visit Reminders"))
        .navigationBarTitleDisplayMode(AspireDesign.titleMode)
        .onAppear(perform: refresh)
        .onChange(of: todayOn) { _ in refresh() }
        .onChange(of: todayTime) { _ in refresh() }
        .onChange(of: tomorrowOn) { _ in refresh() }
        .onChange(of: tomorrowTime) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in refresh() }
        .alert(AspireDesign.title("Visit Reminders"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private var nextText: String {
        guard todayOn || tomorrowOn else { return "Off" }
        guard let next = reminders.next else { return "No visits scheduled" }
        let format = DateFormatter()
        format.dateStyle = .medium
        format.timeStyle = .short
        format.doesRelativeDateFormatting = true
        return format.string(from: next.fireAt)
    }

    private func clock(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: Date()) ?? Date() },
            set: { value in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: value)
                minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }

    private func refresh() { Task { await reminders.refresh() } }

    private func test() {
        Task {
            message = await reminders.sendTest()
                ? "A reminder will appear in 5 seconds. Lock your iPhone to see it on the Lock Screen."
                : "Notifications are off for Aspire. Turn them on in iPhone Settings, Notifications."
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
