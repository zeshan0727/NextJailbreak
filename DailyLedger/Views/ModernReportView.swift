import SwiftUI

enum ModernReportKind: String, Identifiable {
    case expenses, income, categories, loans
    var id: String { rawValue }

    var title: String {
        switch self {
        case .expenses: return "Expenses"
        case .income: return "Income"
        case .categories: return "Categories"
        case .loans: return "Transfers"
        }
    }

    var mood: NLMood {
        switch self {
        case .expenses: return .expense
        case .income: return .income
        case .categories: return .transfer
        case .loans: return .reports
        }
    }

    var exportType: ProfessionalReportType {
        switch self {
        case .expenses: return .expenseTransactions
        case .income: return .incomeTransactions
        case .categories: return .categorySummary
        case .loans: return .transfers
        }
    }

    /// The same rules the earlier reports used, so totals do not change.
    @MainActor
    func amount(of transaction: LedgerTransaction, in store: LedgerStore) -> Decimal? {
        switch self {
        case .expenses:
            return store.convertedReportExpenseAmount(transaction)
        case .income:
            return store.convertedReportIncomeAmount(transaction)
        case .categories:
            return transaction.type == .expense ? store.convertedReportExpenseAmount(transaction) : nil
        case .loans:
            guard transaction.type == .transfer,
                  store.account(withID: transaction.accountID)?.currencyCode == store.currencyCode,
                  store.account(withID: transaction.destinationAccountID)?.group == .payments else { return nil }
            return transaction.amount
        }
    }

    @MainActor
    func groupName(of transaction: LedgerTransaction, in store: LedgerStore) -> String {
        guard transaction.type == .transfer else { return transaction.category }
        let id = self == .income ? transaction.accountID : transaction.destinationAccountID
        return store.account(withID: id)?.name ?? "Transfer"
    }
}

/// Raw values match the period saved by earlier builds.
enum ModernReportPeriod: String, CaseIterable {
    case day = "Daily"
    case month = "Monthly"
    case year = "Yearly"
    case custom = "Custom"

    var title: String {
        switch self {
        case .day: return "Day"
        case .month: return "Month"
        case .year: return "Year"
        case .custom: return "Custom dates"
        }
    }

    var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .year: return .year
        default: return .month
        }
    }
}

private struct ReportGroup: Identifiable {
    let name: String
    var amount: Decimal
    var transactionIDs: Set<UUID>
    var id: String { name }
}

private struct ReportRing: Identifiable {
    let id: String
    let start: Double
    let end: Double
    let color: Color
}

private struct ReportSnapshot {
    var transactions: [LedgerTransaction] = []
    var total: Decimal = 0
    var previousTotal: Decimal = 0
    var groups: [ReportGroup] = []
    var times: [ReportGroup] = []
}

struct ModernReportView: View {
    private enum Page: Hashable { case groups, times, list }

    @EnvironmentObject private var store: LedgerStore
    let kind: ModernReportKind
    @AppStorage("ReportPeriodSelection") private var storedPeriod = ModernReportPeriod.month.rawValue
    @AppStorage("ReportCustomStart") private var customStart = Date().timeIntervalSince1970
    @AppStorage("ReportCustomEnd") private var customEnd = Date().timeIntervalSince1970
    @State private var anchor: Date
    @State private var page: Page = .groups
    @State private var selectedName: String?
    @State private var listFilter: Set<UUID>?
    @State private var listFilterName = ""
    @State private var searchText = ""
    @State private var snapshot = ReportSnapshot()
    @State private var openedTransaction: LedgerTransaction?
    @State private var editingDates = false
    @State private var builtFor = ""

    init(kind: ModernReportKind, anchor: Date = Date()) {
        self.kind = kind
        _anchor = State(initialValue: anchor)
    }

    var body: some View {
        List {
            Group {
                ringHeader
                pageSwitch
                switch page {
                case .groups: groupRows(snapshot.groups)
                case .times: groupRows(snapshot.times)
                case .list: transactionRows
                }
            }
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .background(NLSky(mood: kind.mood))
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) { periodMenu }
            ToolbarItem(placement: .navigationBarTrailing) {
                ReportDownloadButton(
                    type: kind.exportType,
                    startDate: interval.start,
                    endDate: Calendar.current.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end,
                    transactionIDs: snapshot.transactions.map(\.id),
                    currencyCode: store.currencyCode,
                    reportTitle: kind.title
                )
            }
        }
        .onAppear(perform: rebuild)
        .onChange(of: refreshKey) { _ in rebuild() }
        .sheet(item: $openedTransaction) { transaction in
            TransactionSnapshotView(transaction: transaction).environmentObject(store)
        }
        .sheet(isPresented: $editingDates) { datesSheet }
    }

    // MARK: - Period

    private var period: ModernReportPeriod { ModernReportPeriod(rawValue: storedPeriod) ?? .month }

    private var interval: DateInterval {
        let calendar = Calendar.current
        if period == .custom {
            let first = Date(timeIntervalSince1970: min(customStart, customEnd))
            let last = calendar.startOfDay(for: Date(timeIntervalSince1970: max(customStart, customEnd)))
            return DateInterval(
                start: calendar.startOfDay(for: first),
                end: calendar.date(byAdding: .day, value: 1, to: last) ?? last
            )
        }
        return calendar.dateInterval(of: period.component, for: anchor) ?? DateInterval(start: anchor, duration: 1)
    }

    private var previousInterval: DateInterval {
        if period == .custom {
            return DateInterval(start: interval.start.addingTimeInterval(-interval.duration), end: interval.start)
        }
        let earlier = Calendar.current.date(byAdding: period.component, value: -1, to: interval.start) ?? interval.start
        return DateInterval(start: earlier, end: interval.start)
    }

    private var refreshKey: String {
        [
            String(store.revision),
            String(interval.start.timeIntervalSince1970),
            String(interval.end.timeIntervalSince1970),
            store.currencyCode
        ].joined(separator: "|")
    }

    private func title(for interval: DateInterval) -> String {
        switch period {
        case .day: return interval.start.formatted(.dateTime.day().month(.abbreviated).year())
        case .month: return interval.start.formatted(.dateTime.month(.wide).year())
        case .year: return interval.start.formatted(.dateTime.year())
        case .custom:
            let end = interval.end.addingTimeInterval(-1)
            let first: String = interval.start.formatted(.dateTime.day().month(.abbreviated))
            let last: String = end.formatted(.dateTime.day().month(.abbreviated).year())
            return "\(first) to \(last)"
        }
    }

    private var periodMenu: some View {
        Menu {
            ForEach([ModernReportPeriod.day, .month, .year], id: \.self) { option in
                Button {
                    storedPeriod = option.rawValue
                } label: {
                    if option == period { Label(option.title, systemImage: "checkmark") } else { Text(option.title) }
                }
            }
            Button { editingDates = true } label: {
                Label("Custom dates", systemImage: period == .custom ? "checkmark" : "calendar")
            }
        } label: {
            HStack(spacing: 6) {
                Text(title(for: interval)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
            }
            .font(NLStyle.font(16))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 15)
            .frame(height: 36)
            .nlGlass(Capsule())
        }
        .accessibilityLabel("Period, \(title(for: interval))")
    }

    private var datesSheet: some View {
        NavigationStack {
            Form {
                DatePicker("From", selection: dateBinding($customStart), displayedComponents: .date)
                DatePicker("To", selection: dateBinding($customEnd), displayedComponents: .date)
            }
            .navigationTitle("Custom dates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { editingDates = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Show") {
                        storedPeriod = ModernReportPeriod.custom.rawValue
                        editingDates = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func dateBinding(_ value: Binding<Double>) -> Binding<Date> {
        Binding(
            get: { Date(timeIntervalSince1970: value.wrappedValue) },
            set: { value.wrappedValue = $0.timeIntervalSince1970 }
        )
    }

    // MARK: - Ring

    private var ringHeader: some View {
        HStack(spacing: 0) {
            stepButton("chevron.left", -1, label: "Previous period")
            Spacer(minLength: 0)
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 24)
                ForEach(rings) { ring in
                    let isDimmed = selectedName != nil && selectedName != ring.id
                    Circle()
                        .trim(from: ring.start, to: ring.end)
                        .stroke(ring.color, style: StrokeStyle(lineWidth: selectedName == ring.id ? 31 : 24, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .opacity(isDimmed ? 0.3 : 1)
                }
                VStack(spacing: 2) {
                    Text(centerTitle).font(NLStyle.font(15)).foregroundStyle(NLStyle.soft).lineLimit(1)
                    Text(NLFormat.plain(selectedGroup?.amount ?? snapshot.total))
                        .font(NLStyle.font(33))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(centerNote)
                        .font(NLStyle.font(13, .medium))
                        .foregroundStyle(NLStyle.soft)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 34)
            }
            .frame(width: 236, height: 236)
            .padding(16)
            .animation(.easeOut(duration: 0.2), value: selectedName)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            stepButton("chevron.right", 1, label: "Next period")
        }
    }

    private func stepButton(_ icon: String, _ step: Int, label: String) -> some View {
        let isAvailable = period != .custom && (step < 0 || interval.end <= Date())
        return Button {
            NLHaptics.tap()
            anchor = Calendar.current.date(byAdding: period.component, value: step, to: interval.start) ?? anchor
        } label: {
            NLCircleIcon(systemName: icon)
        }
        .buttonStyle(NLPressStyle())
        .opacity(isAvailable ? 1 : 0.25)
        .disabled(!isAvailable)
        .accessibilityLabel(label)
    }

    private var ringGroups: [ReportGroup] { page == .times ? snapshot.times : snapshot.groups }

    private var selectedGroup: ReportGroup? {
        guard page != .list, let selectedName else { return nil }
        return ringGroups.first { $0.name == selectedName }
    }

    private var rings: [ReportRing] {
        let total = NSDecimalNumber(decimal: snapshot.total).doubleValue
        guard total > 0 else { return [] }
        let groups = ringGroups.filter { $0.amount > 0 }
        let gap: Double = groups.count > 1 ? 0.021 : 0
        var position: Double = 0
        var result: [ReportRing] = []
        for (index, group) in groups.enumerated() {
            // Everything past the seventh colour shares one closing segment.
            let isLast = index == NLStyle.segments.count - 1
            let value: Double = NSDecimalNumber(decimal: group.amount).doubleValue
            let share: Double = isLast ? 1 - position : value / total
            let start: Double = position + gap
            let end: Double = max(start + 0.0015, position + share - gap)
            result.append(ReportRing(
                id: group.name,
                start: start,
                end: end,
                color: color(at: index)
            ))
            position += share
            if isLast { break }
        }
        return result
    }

    private func color(at index: Int) -> Color {
        NLStyle.segments[min(index, NLStyle.segments.count - 1)]
    }

    private var centerTitle: String {
        if let selectedGroup { return selectedGroup.name }
        switch kind {
        case .expenses, .categories: return "Total spent"
        case .income: return "Total received"
        case .loans: return "Total sent"
        }
    }

    private var centerNote: String {
        if let selectedGroup, snapshot.total > 0 {
            let share = NSDecimalNumber(decimal: selectedGroup.amount / snapshot.total * 100).doubleValue
            return "\(Int(share.rounded()))% of the total"
        }
        guard snapshot.previousTotal > 0 else { return "\(snapshot.transactions.count) transactions" }
        let change = snapshot.total - snapshot.previousTotal
        let name: String
        switch period {
        case .month: name = previousInterval.start.formatted(.dateTime.month(.abbreviated))
        case .year: name = previousInterval.start.formatted(.dateTime.year())
        case .day: name = "the day before"
        case .custom: name = "the period before"
        }
        if change == 0 { return "Same as \(name)" }
        return "\(NLFormat.plain(abs(change))) \(change < 0 ? "less" : "more") than \(name)"
    }

    // MARK: - Rows

    private var pageSwitch: some View {
        HStack(spacing: 0) {
            pageButton(kind == .income ? "Sources" : (kind == .loans ? "Accounts" : "Categories"), .groups)
            pageButton(timesTitle, .times)
            pageButton("List", .list)
        }
        .padding(4)
        .nlGlass(Capsule())
    }

    private func pageButton(_ title: String, _ value: Page) -> some View {
        let isSelected = page == value
        return Button {
            NLHaptics.tap()
            selectedName = nil
            listFilter = nil
            page = value
        } label: {
            Text(title)
                .font(NLStyle.font(15))
                .foregroundStyle(isSelected ? NLStyle.onPill : Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background { if isSelected { Capsule().fill(NLStyle.pill) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func groupRows(_ groups: [ReportGroup]) -> some View {
        if groups.isEmpty {
            emptyState
        } else {
            let largest = groups.map(\.amount).max() ?? 1
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                groupRow(group, color: color(at: index), largest: largest)
            }
        }
    }

    private func groupRow(_ group: ReportGroup, color: Color, largest: Decimal) -> some View {
        let isSelected = selectedName == group.name
        let share: Double = largest > 0 ? NSDecimalNumber(decimal: group.amount / largest).doubleValue : 0
        let fill: CGFloat = CGFloat(min(1, max(0, share)))
        return VStack(alignment: .leading, spacing: 9) {
            Button {
                NLHaptics.tap()
                selectedName = isSelected ? nil : group.name
            } label: {
                VStack(spacing: 9) {
                    HStack(spacing: 12) {
                        Circle().fill(color).frame(width: 12, height: 12)
                        Text(group.name).font(NLStyle.font(16)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(NLFormat.plain(group.amount)).font(NLStyle.font(16, .bold)).monospacedDigit()
                    }
                    Capsule()
                        .fill(Color.primary.opacity(0.12))
                        .frame(height: 4)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule().fill(color).frame(width: max(4, proxy.size.width * fill))
                            }
                        }
                }
                .foregroundStyle(Color.primary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            if isSelected {
                Button {
                    listFilter = group.transactionIDs
                    listFilterName = group.name
                    selectedName = nil
                    page = .list
                } label: {
                    Text("Show \(group.transactionIDs.count) transaction\(group.transactionIDs.count == 1 ? "" : "s")")
                        .font(NLStyle.font(14))
                        .foregroundStyle(NLStyle.onPill)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(NLStyle.pill, in: Capsule())
                }
                .buttonStyle(NLPressStyle())
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .nlGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(color, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private var transactionRows: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(NLStyle.soft)
            TextField("Search transactions", text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if listFilter != nil {
                Button { listFilter = nil } label: {
                    HStack(spacing: 5) {
                        Text(listFilterName).lineLimit(1)
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                    }
                    .font(NLStyle.font(13))
                    .foregroundStyle(NLStyle.onPill)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(NLStyle.pill, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear filter, \(listFilterName)")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .nlGlass(Capsule())

        let transactions = visibleTransactions
        if transactions.isEmpty {
            emptyState
        } else {
            ForEach(transactions) { transaction in
                Button { openedTransaction = transaction } label: {
                    TransactionRow(
                        transaction: transaction,
                        accountID: kind == .income ? store.reportIncomeAccountID(transaction) : nil
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .nlGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .transactionSwipeActions(transaction)
            }
        }
    }

    private var visibleTransactions: [LedgerTransaction] {
        guard listFilter != nil || !searchText.isEmpty else { return snapshot.transactions }
        return snapshot.transactions.filter { transaction in
            if let listFilter, !listFilter.contains(transaction.id) { return false }
            guard !searchText.isEmpty else { return true }
            return transaction.category.localizedCaseInsensitiveContains(searchText) ||
                (transaction.vendor?.localizedCaseInsensitiveContains(searchText) ?? false) ||
                transaction.details.localizedCaseInsensitiveContains(searchText) ||
                NSDecimalNumber(decimal: transaction.amount).stringValue.contains(searchText)
        }
    }

    private var emptyState: some View {
        Text("Nothing in this period")
            .font(NLStyle.font(16, .medium))
            .foregroundStyle(NLStyle.soft)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
    }

    // MARK: - Snapshot

    private var timesTitle: String {
        switch period {
        case .day: return "Hours"
        case .month: return "Weeks"
        case .year: return "Months"
        case .custom: return usesMonths ? "Months" : "Weeks"
        }
    }

    private var usesMonths: Bool { period == .year || (period == .custom && interval.duration > 63 * 86_400) }

    /// One pass over the ledger per change, instead of one per row or chart bar.
    private func rebuild() {
        guard refreshKey != builtFor else { return }
        builtFor = refreshKey
        let current = interval
        let previous = previousInterval
        var next = ReportSnapshot()
        var groups: [String: ReportGroup] = [:]
        var times: [Date: ReportGroup] = [:]
        for transaction in store.transactions {
            // Newest first, so nothing after this point can match.
            if transaction.date < previous.start { break }
            let isCurrent = transaction.date >= current.start && transaction.date < current.end
            guard isCurrent || transaction.date < previous.end,
                  let amount = kind.amount(of: transaction, in: store) else { continue }
            guard isCurrent else {
                next.previousTotal += amount
                continue
            }
            next.transactions.append(transaction)
            next.total += amount
            let name = kind.groupName(of: transaction, in: store)
            groups[name, default: ReportGroup(name: name, amount: 0, transactionIDs: [])].amount += amount
            groups[name]?.transactionIDs.insert(transaction.id)
            let bucket = timeBucket(for: transaction.date, in: current)
            times[bucket.start, default: ReportGroup(name: bucket.name, amount: 0, transactionIDs: [])].amount += amount
            times[bucket.start]?.transactionIDs.insert(transaction.id)
        }
        next.groups = groups.values.sorted {
            $0.amount == $1.amount ? $0.name < $1.name : $0.amount > $1.amount
        }
        next.times = times.sorted { $0.key < $1.key }.map(\.value)
        snapshot = next
        if let selectedName, !ringGroups.contains(where: { $0.name == selectedName }) { self.selectedName = nil }
    }

    private func timeBucket(for date: Date, in interval: DateInterval) -> (start: Date, name: String) {
        let calendar = Calendar.current
        if period == .day {
            let hour = calendar.component(.hour, from: date) / 3 * 3
            let start = calendar.date(byAdding: .hour, value: hour, to: interval.start) ?? interval.start
            return (start, String(format: "%02d:00 to %02d:00", hour, hour + 3))
        }
        if usesMonths {
            let start = calendar.dateInterval(of: .month, for: date)?.start ?? date
            return (start, start.formatted(.dateTime.month(.wide).year()))
        }
        let days = calendar.dateComponents([.day], from: interval.start, to: date).day ?? 0
        // A month reads as 1-7, 8-14, 15-21 and 22 to the end.
        let index = period == .month ? min(3, days / 7) : days / 7
        let start = calendar.date(byAdding: .day, value: index * 7, to: interval.start) ?? interval.start
        let weekEnd = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let lastDay = interval.end.addingTimeInterval(-1)
        let end = period == .month && index == 3 ? lastDay : min(weekEnd, lastDay)
        let firstDay: Int = calendar.component(.day, from: start)
        let lastText: String = end.formatted(.dateTime.day().month(.abbreviated))
        return (start, "\(firstDay) to \(lastText)")
    }
}
