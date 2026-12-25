import Foundation

/// One month of visits, worked out once and shared by Home, Visits and Reports.
/// Follows the same slot rules as AspireStore.visitAssignments, without sorting every visit for each customer.
struct GardenMonth {
    struct Row: Identifiable {
        let customer: Customer
        let planned: Int
        let slots: [Int: MaintenanceVisit]
        let schedules: [Int: ScheduledMaintenanceVisit]
        var id: UUID { customer.id }
        var done: Int { min(slots.count, planned) }
        var left: Int { max(0, planned - slots.count) }
        /// The next dated visit that is still to do.
        var next: ScheduledMaintenanceVisit? {
            schedules.values.filter { slots[$0.slot] == nil }.min { $0.scheduledAt < $1.scheduledAt }
        }
        var firstOpenSlot: Int? { planned > 0 ? (1...planned).first { slots[$0] == nil } : nil }
    }

    let rows: [Row]
    let days: [GardenDay]
    let undated: Int
    var planned: Int { rows.reduce(0) { $0 + $1.planned } }
    var done: Int { rows.reduce(0) { $0 + $1.done } }
    var left: Int { rows.reduce(0) { $0 + $1.left } }

    @MainActor
    init(store: AspireStore, month: Date) {
        let calendar = Calendar.current
        let interval = calendar.dateInterval(of: .month, for: month) ?? DateInterval(start: month, duration: 1)
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        func inside(_ d: Date) -> Bool { d >= interval.start && d < interval.end }

        let visits = Dictionary(grouping: store.data.visits.filter { inside($0.date) }, by: \.customerID)
        let dated = Dictionary(grouping: (store.data.visitSchedules ?? []).filter { inside($0.scheduledAt) }, by: \.customerID)

        var rows: [Row] = []
        var days = Array(repeating: GardenDay(), count: count)
        var undated = 0

        for customer in store.monthlyMaintenanceCustomers {
            let planned = max(0, customer.plannedVisitsPerMonth)
            var slots: [Int: MaintenanceVisit] = [:]
            var loose: [MaintenanceVisit] = []
            for visit in (visits[customer.id] ?? []).sorted(by: { $0.date < $1.date }) {
                if let n = visit.visitNumber, n >= 1, n <= max(1, planned), slots[n] == nil { slots[n] = visit } else { loose.append(visit) }
            }
            for visit in loose {
                guard let slot = (1...max(1, planned)).first(where: { slots[$0] == nil }) else { break }
                slots[slot] = visit
            }
            var schedules: [Int: ScheduledMaintenanceVisit] = [:]
            for s in dated[customer.id] ?? [] where s.slot >= 1 && s.slot <= max(1, planned) { schedules[s.slot] = s }

            let row = Row(customer: customer, planned: planned, slots: slots, schedules: schedules)
            rows.append(row)

            for visit in slots.values { days[min(count, calendar.component(.day, from: visit.date)) - 1].done += 1 }
            var open = row.left
            for s in schedules.values where slots[s.slot] == nil && open > 0 {
                days[min(count, calendar.component(.day, from: s.scheduledAt)) - 1].dated += 1
                open -= 1
            }
            undated += open
        }

        // Visits without a date are spread lightly over the days that are left, so the month still shows its size.
        if undated > 0, interval.end > Date() {
            let from = inside(Date()) ? calendar.component(.day, from: Date()) - 1 : 0
            let span = Double(count - from)
            for k in 0..<undated {
                days[min(count - 1, from + Int((Double(k) + 0.5) * span / Double(undated)))].undated += 1
            }
        }
        self.rows = rows
        self.days = days
        self.undated = undated
    }
}
