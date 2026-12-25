import SwiftUI

struct GardenHomeView: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav
    @Environment(\.colorScheme) private var scheme
    @AppStorage(GardenKeys.showToday) private var showToday = true
    @AppStorage(GardenKeys.showMoney) private var showMoney = true
    @AppStorage(GardenKeys.showNeeds) private var showNeeds = true
    @AppStorage(GardenKeys.showPipeline) private var showPipeline = true

    var body: some View {
        let now = Date()
        let month = GardenMonth(store: store, month: now)
        let today = todayItems(month: month, now: now)
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                GardenHero(
                    title: heroTitle(month: month, today: today),
                    month: month,
                    monthName: Self.monthName.string(from: now),
                    todayIndex: Calendar.current.component(.day, from: now) - 1,
                    firstDay: Calendar.current.dateInterval(of: .month, for: now)?.start ?? now
                )
                VStack(alignment: .leading, spacing: 30) {
                    if showToday { GardenTodayList(items: today, complete: complete, undo: undo) }
                    if showMoney { GardenMoneyCard(month: now) }
                    if showNeeds { GardenNeedsList(month: now) }
                    if showPipeline { GardenPipeline(month: now) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
        }
        .gardenRootPage()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(scheme == .dark ? G.pineDark : G.pineLight, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Text(Self.dayName.string(from: now)).font(G.text(15.5, .medium)).foregroundStyle(G.pineText).fixedSize()
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink(value: GardenRoute.customers(nil)) {
                    Image(systemName: "person.2").font(.system(size: 16, weight: .medium)).foregroundStyle(.white)
                        .frame(width: 40, height: 40).background(.white.opacity(0.12), in: Circle())
                }
                .accessibilityLabel("Customers")
            }
        }
    }

    // MARK: Today

    private func todayItems(month: GardenMonth, now: Date) -> [GardenTodayItem] {
        let calendar = Calendar.current
        var items: [GardenTodayItem] = []
        for row in month.rows {
            for (slot, visit) in row.slots where calendar.isDate(visit.date, inSameDayAs: now) {
                let planned = row.schedules[slot]?.scheduledAt
                items.append(.init(customer: row.customer, slot: slot, time: planned.map { calendar.isDate($0, inSameDayAs: now) ? $0 : visit.date } ?? visit.date, visit: visit, staff: store.employee(id: visit.employeeID)?.name ?? visit.staffName))
            }
            for (slot, schedule) in row.schedules where row.slots[slot] == nil && calendar.isDate(schedule.scheduledAt, inSameDayAs: now) {
                items.append(.init(customer: row.customer, slot: slot, time: schedule.scheduledAt, visit: nil, staff: ""))
            }
        }
        return items.sorted { $0.time == $1.time ? $0.customer.name < $1.customer.name : $0.time < $1.time }
    }

    private func heroTitle(month: GardenMonth, today: [GardenTodayItem]) -> String {
        let open = today.filter { $0.visit == nil }.count
        if open > 0 { return "\(open) visit\(open == 1 ? "" : "s") left today" }
        if !today.isEmpty { return "All visits done today" }
        if month.planned == 0 { return "No visits planned yet" }
        if month.left == 0 { return "Every visit is done" }
        return "\(month.left) visit\(month.left == 1 ? "" : "s") left this month"
    }

    private func complete(_ item: GardenTodayItem) {
        guard store.recordVisitSlot(customerID: item.customer.id, slot: item.slot, date: Date(), employeeID: nil) else { return }
        G.success()
        nav.say("\(item.customer.name) is done") {
            if let visit = store.visitAssignments(for: item.customer.id, in: Date())[item.slot] { store.removeVisit(visit.id) }
        }
    }

    private func undo(_ item: GardenTodayItem) {
        guard let visit = item.visit else { return }
        nav.push(.schedule(item.customer.id, visit.date))
    }

    private static let dayName: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEEE d MMMM"
        return f
    }()
    static let monthName: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMMM"
        return f
    }()
}

struct GardenTodayItem: Identifiable {
    let customer: Customer
    let slot: Int
    let time: Date
    let visit: MaintenanceVisit?
    let staff: String
    var id: String { "\(customer.id)-\(slot)" }
}

// MARK: - The month as grass

struct GardenHero: View {
    let title: String
    let month: GardenMonth
    let monthName: String
    let todayIndex: Int
    let firstDay: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(G.display(35)).foregroundStyle(.white)
                .lineLimit(2).minimumScaleFactor(0.75)
                .accessibilityAddTraits(.isHeader)
                .contentTransition(.opacity)
            GardenBladeStrip(days: month.days, todayIndex: todayIndex, firstDay: firstDay, summary: summary)
                .padding(.top, 18)
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottom) {
            // Taller than the hero, so pulling the page down keeps showing green.
            UnevenBottom(radius: 30).fill(G.pine).padding(.top, -700)
        }
    }

    private var summary: String {
        guard month.planned > 0 else { return "Add monthly customers to see the month grow here." }
        var text = "\(month.done) of \(month.planned) \(monthName) visits done."
        text += month.undated > 0 ? " \(month.undated) need\(month.undated == 1 ? "s" : "") a date." : " One blade is one visit."
        return text
    }
}

/// Only the bottom corners are round.
struct UnevenBottom: Shape {
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.bottomLeft, .bottomRight], cornerRadii: CGSize(width: radius, height: radius)).cgPath)
    }
}

/// Keeps the touched day to itself, so sliding a finger redraws only this strip.
struct GardenBladeStrip: View {
    let days: [GardenDay]
    let todayIndex: Int
    let firstDay: Date
    let summary: String
    @State private var picked: Int?
    @State private var grown = G.calm
    private let height: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { geo in
                let w = geo.size.width / CGFloat(max(1, days.count))
                ZStack(alignment: .bottomLeading) {
                    if let picked {
                        Rectangle().fill(.white.opacity(0.14)).frame(width: w, height: height).offset(x: w * CGFloat(picked))
                    }
                    GardenBlades(days: days)
                        .frame(height: height)
                        .scaleEffect(x: 1, y: grown ? 1 : 0.05, anchor: .bottom)
                        .mask(alignment: .leading) {
                            Rectangle().padding(.vertical, -12).frame(width: grown ? geo.size.width : 0)
                        }
                    Rectangle().fill(G.ground).frame(height: 1.5)
                }
                .frame(height: height, alignment: .bottom)
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { g in
                            guard abs(g.translation.width) > abs(g.translation.height) else { return }
                            pick(Int(g.location.x / w))
                        }
                        .onEnded { _ in picked = nil }
                )
                .simultaneousGesture(SpatialTapGesture().onEnded { g in
                    let i = Int(g.location.x / w)
                    if picked == i { picked = nil } else { pick(i) }
                })

                TodayMark().fill(.white).frame(width: 9, height: 6)
                    .position(x: w * (CGFloat(todayIndex) + 0.5), y: height + 6)
                ForEach(Array(stride(from: 0, to: days.count, by: 7)), id: \.self) { i in
                    Text("\(i + 1)").font(.custom("AspireSans-Regular", fixedSize: 12.5)).monospacedDigit().foregroundStyle(G.pineText)
                        .position(x: w * (CGFloat(i) + 0.5), y: height + 20)
                }
            }
            .frame(height: height + 28)

            Text(picked.map(dayText) ?? summary)
                .font(G.text(14.5)).foregroundStyle(Color(red: 0.863, green: 0.922, blue: 0.867))
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 20, alignment: .top)
                .padding(.top, 8)
        }
        .onAppear {
            guard !grown else { return }
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9)) { grown = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    private func pick(_ i: Int) {
        let next = min(max(0, i), days.count - 1)
        guard next != picked else { return }
        picked = next
        G.tick()
    }

    private func dayText(_ i: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: i, to: firstDay) ?? firstDay
        let name = Self.day.string(from: date), d = days[i]
        if d.done == 0 && d.dated == 0 { return "\(name): nothing dated" }
        var parts: [String] = []
        if d.done > 0 { parts.append("\(d.done) done") }
        if d.dated > 0 { parts.append("\(d.dated) to go") }
        return "\(name): " + parts.joined(separator: ", ")
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE d MMMM"
        return f
    }()
}

private struct TodayMark: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Home sections

struct GardenTodayList: View {
    @EnvironmentObject private var nav: GardenNav
    let items: [GardenTodayItem]
    let complete: (GardenTodayItem) -> Void
    let undo: (GardenTodayItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                GardenTitle("Today")
                Spacer()
                Button { nav.go(.visits) } label: {
                    Text("All visits").font(G.text(15, .semibold)).foregroundStyle(G.leafT).frame(minHeight: 44)
                }
                .buttonStyle(GardenPress())
            }
            if items.isEmpty {
                GardenLine()
                Text("No visits have a date today. Open a customer in Visits to plan one.")
                    .font(G.text(15)).foregroundStyle(G.mut).padding(.vertical, 14)
            }
            ForEach(items) { item in
                VStack(spacing: 0) {
                    GardenLine()
                    HStack(spacing: 14) {
                        Text(DateFormatter.timeOnly.string(from: item.time)).font(G.text(15, .semibold)).monospacedDigit()
                            .foregroundStyle(G.ink).lineLimit(1).minimumScaleFactor(0.8).frame(width: 66, alignment: .leading)
                        NavigationLink(value: GardenRoute.schedule(item.customer.id, item.time)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.customer.name).font(G.text(16, .semibold)).foregroundStyle(G.ink).lineLimit(1)
                                Text(detail(item)).font(G.text(13.5)).foregroundStyle(G.mut).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(GardenPress())
                        if item.visit != nil {
                            Button { undo(item) } label: {
                                HStack(spacing: 5) {
                                    ZStack {
                                        SproutShape(part: .stem).stroke(G.leafT, lineWidth: 2)
                                        SproutShape(part: .leaves).fill(G.leafT)
                                    }
                                    .frame(width: 18, height: 24)
                                    Text("Done").font(G.text(14.5, .bold)).foregroundStyle(G.leafT)
                                }
                                .frame(minHeight: 44)
                            }
                            .buttonStyle(GardenPress())
                            .accessibilityLabel("\(item.customer.name), visit done")
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                        } else {
                            Button { withAnimation(G.spring(0.4, 0.62)) { complete(item) } } label: {
                                Text("Mark done").font(G.text(14.5, .bold)).foregroundStyle(G.ink)
                                    .padding(.horizontal, 14).frame(minHeight: 44)
                                    .background(G.surf, in: Capsule())
                            }
                            .buttonStyle(GardenPress())
                            .accessibilityLabel("Mark \(item.customer.name) done")
                        }
                    }
                    .padding(.vertical, 11)
                }
            }
        }
    }

    private func detail(_ item: GardenTodayItem) -> String {
        let place = item.customer.address.split(separator: ",").first.map(String.init) ?? ""
        let who = item.visit != nil ? item.staff : ""
        let text = [place, who].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: ", ")
        return text.isEmpty ? "\(VisitOrdinal.text(item.slot)) visit this month" : text
    }
}

struct GardenMoneyCard: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav
    let month: Date

    var body: some View {
        let income = store.invoicedIncome(in: month), costs = store.expensesTotal(in: month)
        let net = income - costs, top = max(income, costs, 0.01)
        VStack(alignment: .leading, spacing: 12) {
            GardenTitle("\(GardenHomeView.monthName.string(from: month)) money")
            Button { nav.month = month; nav.go(.finance) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(net < 0 ? "Net loss" : "Net profit").font(G.text(14.5)).foregroundStyle(G.mut)
                    Text(store.money(net)).font(G.display(36)).monospacedDigit().foregroundStyle(net < 0 ? G.lateT : G.ink)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    line("Invoiced", income, income / top, G.leaf).padding(.top, 14)
                    line("Expenses", costs, costs / top, G.b2).padding(.top, 14)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(G.surf, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .buttonStyle(GardenPress())
        }
    }

    private func line(_ title: String, _ amount: Double, _ share: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                Capsule().fill(color).frame(width: max(12, geo.size.width * CGFloat(min(1, max(0, share)))))
            }
            .frame(height: 12)
            HStack {
                Text(title).foregroundStyle(G.mut)
                Spacer()
                Text(store.money(amount)).font(G.text(14.5, .semibold)).monospacedDigit().foregroundStyle(G.ink)
            }
            .font(G.text(14.5))
        }
    }
}

struct GardenNeedsList: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav
    let month: Date

    private struct Need: Identifiable {
        let id: String
        let count: Int
        let title: String
        let value: String
        var late = false
        let action: () -> Void
    }

    private var needs: [Need] {
        var list: [Need] = []
        let overdue = store.overdueInvoices()
        if !overdue.isEmpty {
            list.append(.init(id: "overdue", count: overdue.count, title: overdue.count == 1 ? "Overdue invoice" : "Overdue invoices", value: store.money(overdue.reduce(0) { $0 + $1.outstanding }), late: true) { nav.push(.receivables(.overdue)) })
        }
        let missed = store.overdueScheduledVisits(asOf: Calendar.current.startOfDay(for: Date()), in: month)
        if !missed.isEmpty {
            list.append(.init(id: "missed", count: missed.count, title: missed.count == 1 ? "Visit past its date" : "Visits past their date", value: "", late: true) { nav.go(.visits) })
        }
        let missing = GardenBilling.missing(store: store, month: month)
        if missing > 0 {
            list.append(.init(id: "bill", count: missing, title: missing == 1 ? "Customer to invoice" : "Customers to invoice", value: GardenHomeView.monthName.string(from: month)) { nav.month = month; nav.go(.finance) })
        }
        let waiting = store.quotations.filter { ($0.status == .draft || $0.status == .sent) && $0.validUntil >= Calendar.current.startOfDay(for: Date()) }
        if !waiting.isEmpty {
            list.append(.init(id: "quotes", count: waiting.count, title: waiting.count == 1 ? "Quotation waiting" : "Quotations waiting", value: store.money(waiting.reduce(0) { $0 + $1.total })) { nav.push(.contracts) })
        }
        return list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GardenTitle("Needs you").padding(.bottom, 8)
            let list = needs
            if list.isEmpty {
                GardenLine()
                Text("Nothing is waiting for you.").font(G.text(15)).foregroundStyle(G.mut).padding(.vertical, 14)
            }
            ForEach(list) { need in
                Button(action: need.action) {
                    VStack(spacing: 0) {
                        GardenLine()
                        HStack(spacing: 14) {
                            Text("\(need.count)").font(G.text(15, .bold)).monospacedDigit()
                                .foregroundStyle(need.late ? G.onLate : G.ink)
                                .padding(.horizontal, 6).frame(minWidth: 34, minHeight: 34)
                                .background(need.late ? G.late : G.soft, in: Capsule())
                            Text(need.title).font(G.text(16.5, .medium)).foregroundStyle(G.ink)
                            Spacer()
                            Text(need.value).font(G.text(15, .semibold)).monospacedDigit().foregroundStyle(need.late ? G.lateT : G.mut)
                        }
                        .frame(minHeight: 62)
                    }
                }
                .buttonStyle(GardenPress())
            }
        }
    }
}

struct GardenPipeline: View {
    @EnvironmentObject private var store: AspireStore
    let month: Date

    var body: some View {
        let quotes = store.quotations.filter { Calendar.current.isDate($0.issueDate, equalTo: month, toGranularity: .month) }
        let paid = quotes.filter { q in q.convertedInvoiceID.flatMap { store.invoice(id: $0) }?.status == .paid }.count
        let steps: [(String, Int, Double)] = [
            ("Quotes", quotes.count, 0.35),
            ("Accepted", quotes.filter { $0.status == .accepted }.count, 0.55),
            ("Invoiced", quotes.filter { $0.convertedInvoiceID != nil }.count, 0.78),
            ("Paid", paid, 1)
        ]
        VStack(alignment: .leading, spacing: 14) {
            GardenTitle("Quote to paid")
            NavigationLink(value: GardenRoute.contracts) {
                HStack(spacing: 4) {
                    ForEach(steps, id: \.0) { step in
                        VStack(alignment: .leading, spacing: 0) {
                            RoundedRectangle(cornerRadius: 4).fill(G.leaf.opacity(step.2)).frame(height: 8)
                            Text("\(step.1)").font(G.display(26)).monospacedDigit().foregroundStyle(G.ink).padding(.top, 8)
                            Text(step.0).font(G.text(13.5)).foregroundStyle(G.mut).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .buttonStyle(GardenPress())
        }
    }
}

enum GardenBilling {
    /// Active monthly customers with no invoice for this service month yet: the same rule the generator uses.
    @MainActor
    static func missing(store: AspireStore, month: Date) -> Int {
        let billed = Set(store.invoicesForServiceMonth(month)
            .filter { $0.status != .void }
            .map(\.customerID))
        return store.monthlyMaintenanceCustomers.filter { !billed.contains($0.id) }.count
    }
}
