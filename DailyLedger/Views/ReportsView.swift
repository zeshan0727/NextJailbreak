import Charts
import SwiftUI

private enum ReportPeriod: String, CaseIterable, Identifiable {
    case day = "Daily"
    case month = "Monthly"
    case year = "Yearly"
    case custom = "Custom"
    var id: String { rawValue }
}

private enum ReportKind: String, CaseIterable, Identifiable {
    case summary = "Financial Summary"
    case income = "Income Report"
    case expenses = "Expense Report"
    case loans = "Loans / Transfers"
    case categories = "Category Report"

    var id: String { rawValue }
    var subtitle: String {
        switch self {
        case .summary: return "Income, expenses, transfers and net result"
        case .income: return "All money received in the selected period"
        case .expenses: return "All expenses with transaction snapshots"
        case .loans: return "Amounts transferred out during the selected period"
        case .categories: return "Spending grouped by category"
        }
    }
    var icon: String {
        switch self {
        case .summary: return "chart.bar.xaxis"
        case .income: return "arrow.down.left.circle.fill"
        case .expenses: return "arrow.up.right.circle.fill"
        case .loans: return "arrow.left.arrow.right.circle.fill"
        case .categories: return "square.grid.2x2.fill"
        }
    }

    var exportType: ProfessionalReportType {
        switch self {
        case .summary: return .financialSummary
        case .income: return .incomeTransactions
        case .expenses: return .expenseTransactions
        case .loans: return .transfers
        case .categories: return .categorySummary
        }
    }
}

private struct ReportBucket: Identifiable {
    let id: String
    let label: String
    let income: Double
    let expense: Double
}

private struct CategoryTotal: Identifiable {
    let id: String
    let name: String
    let amount: Decimal
}

private struct NatureCurrencyBalance: Identifiable {
    let currency: String
    let amount: Decimal
    var id: String { currency }
}

private struct FinanceSummaryCustomCard: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var currencyCode: String
    var accountIDs: [UUID]
    var balanceMode: String?
    var balanceDate: Date?

    init(
        id: UUID = UUID(),
        title: String = "",
        currencyCode: String,
        accountIDs: [UUID] = [],
        balanceMode: String? = FinanceSummaryBalanceMode.current.rawValue,
        balanceDate: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.currencyCode = currencyCode
        self.accountIDs = accountIDs
        self.balanceMode = balanceMode
        self.balanceDate = balanceDate
    }
}

private enum FinanceSummaryBalanceMode: String, CaseIterable, Identifiable {
    case current
    case closingDate
    case reportPeriodEnd

    var id: String { rawValue }

    var title: String {
        switch self {
        case .current: return "Current"
        case .closingDate: return "Closing Date"
        case .reportPeriodEnd: return "Report End"
        }
    }
}

private enum FinanceSummaryCardStorage {
    static func decode(_ value: String) -> [FinanceSummaryCustomCard] {
        guard let data = value.data(using: .utf8),
              let cards = try? JSONDecoder().decode([FinanceSummaryCustomCard].self, from: data) else {
            return []
        }
        return cards
    }

    static func encode(_ cards: [FinanceSummaryCustomCard]) -> String {
        guard let data = try? JSONEncoder().encode(cards),
              let value = String(data: data, encoding: .utf8) else { return "[]" }
        return value
    }
}

private enum ClosingBalanceAccountStorage {
    static func decode(_ value: String) -> [UUID] {
        guard let data = value.data(using: .utf8),
              let ids = try? JSONDecoder().decode([UUID].self, from: data) else { return [] }
        return ids
    }

    static func encode(_ ids: [UUID]) -> String {
        guard let data = try? JSONEncoder().encode(ids),
              let value = String(data: data, encoding: .utf8) else { return "[]" }
        return value
    }
}

/// Every report reachable from the Reports tab, used by the hub and its search.
private enum ReportEntry: String, CaseIterable, Identifiable {
    case summary = "Financial summary"
    case expenses = "Expenses"
    case income = "Income"
    case categories = "Categories"
    case loans = "Loans and transfers"
    case compare = "Compare periods"
    case customAccount = "Custom account"
    case loanMovement = "Loan movement"
    case loanComparison = "Loan comparison"
    case accountNature = "Account nature"
    case booksVsMessages = "Books vs messages"
    case chartOfAccounts = "Chart of accounts"
    case insights = "Insights and AI"
    case export = "Export PDF or Excel"

    var id: String { rawValue }

    static let more: [ReportEntry] = [
        .compare, .customAccount, .loanMovement, .loanComparison,
        .accountNature, .booksVsMessages, .chartOfAccounts, .insights
    ]

    var icon: String {
        switch self {
        case .summary: return "chart.bar.xaxis"
        case .expenses: return "arrow.up.right"
        case .income: return "arrow.down.left"
        case .categories: return "chart.pie.fill"
        case .loans: return "arrow.left.arrow.right"
        case .compare: return "chart.xyaxis.line"
        case .customAccount: return "slider.horizontal.3"
        case .loanMovement: return "banknote.fill"
        case .loanComparison: return "chart.bar.doc.horizontal.fill"
        case .accountNature: return "folder.badge.gearshape"
        case .booksVsMessages: return "books.vertical.fill"
        case .chartOfAccounts: return "list.bullet.rectangle.portrait.fill"
        case .insights: return "sparkles"
        case .export: return "square.and.arrow.up"
        }
    }

    var keywords: String {
        switch self {
        case .summary: return "net balance opening refunds overview"
        case .expenses: return "spending money out list weeks"
        case .income: return "salary money in received"
        case .categories: return "spending breakdown"
        case .loans: return "payments sent payable receivable"
        case .compare: return "previous change difference"
        case .customAccount: return "selected accounts dates"
        case .loanMovement, .loanComparison: return "debt currency borrowed repaid"
        case .accountNature: return "bank asset payable receivable"
        case .booksVsMessages: return "sms reconciliation bank balance"
        case .chartOfAccounts: return "codes categories accounts"
        case .insights: return "chat openai deepseek suggestions advice"
        case .export: return "download share print"
        }
    }

    @ViewBuilder
    func destination(anchor: Date) -> some View {
        switch self {
        case .summary: ReportDetailView(kind: .summary, anchorDate: anchor)
        case .expenses: ModernReportView(kind: .expenses, anchor: anchor)
        case .income: ModernReportView(kind: .income, anchor: anchor)
        case .categories: ModernReportView(kind: .categories, anchor: anchor)
        case .loans: ModernReportView(kind: .loans, anchor: anchor)
        case .compare: ReportComparisonView()
        case .customAccount: CustomAccountReportView()
        case .loanMovement: LoanMovementReportView()
        case .loanComparison: LoanSummaryComparisonView()
        case .accountNature: AccountNatureReportView()
        case .booksVsMessages: BalanceReconciliationReportView()
        case .chartOfAccounts: ChartOfAccountsView()
        case .insights: InsightsView()
        case .export: ProfessionalReportExportView()
        }
    }
}

private struct ReportMonth: Identifiable {
    let start: Date
    var income: Decimal = 0
    var expense: Decimal = 0
    var weeks: [Double] = [0, 0, 0, 0, 0]
    var categories: [String: Decimal] = [:]
    var id: Date { start }
}

private struct TrendShape: Shape {
    let values: [Double]
    let isClosed: Bool

    /// Points sit in the middle of each month label below the chart.
    static func point(_ index: Int, _ values: [Double], in rect: CGRect) -> CGPoint {
        let step = rect.width / CGFloat(max(1, values.count))
        return CGPoint(
            x: rect.minX + step * (CGFloat(index) + 0.5),
            y: rect.maxY - 10 - CGFloat(values[index]) * (rect.height - 26)
        )
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard !values.isEmpty else { return path }
        let inner = values.indices.map { Self.point($0, values, in: rect) }
        let points = [CGPoint(x: rect.minX, y: inner[0].y)] + inner +
            [CGPoint(x: rect.maxX, y: inner[inner.count - 1].y)]
        path.move(to: points[0])
        for index in 1..<points.count {
            let middle = (points[index - 1].x + points[index].x) / 2
            path.addCurve(
                to: points[index],
                control1: CGPoint(x: middle, y: points[index - 1].y),
                control2: CGPoint(x: middle, y: points[index].y)
            )
        }
        if isClosed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

struct ReportsView: View {
    @EnvironmentObject private var store: LedgerStore
    @AppStorage("ReportPeriodSelection") private var storedPeriod = ReportPeriod.month.rawValue
    @State private var months: [ReportMonth] = []
    @State private var selectedMonth = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
    @State private var toReceive: Decimal = 0
    @State private var toPay: Decimal = 0
    @State private var isSearching = false
    @State private var builtFor = ""
    @State private var searchText = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if isSearching {
                        searchResults
                    } else {
                        NavigationLink { entryView(.summary) } label: { summary }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens the financial summary")
                            .simultaneousGesture(TapGesture().onEnded { storedPeriod = ReportPeriod.month.rawValue })
                        monthPicker
                        tiles
                        moreReports
                    }
                }
                .padding(.bottom, 20)
            }
            .background(NLSky(mood: .reports))
            .toolbar(.hidden, for: .navigationBar)
            .onAppear(perform: rebuild)
            .onChange(of: store.revision) { _ in rebuild() }
        }
    }

    private var month: ReportMonth {
        months.first { $0.start == selectedMonth } ?? ReportMonth(start: selectedMonth)
    }

    private func entryView(_ entry: ReportEntry) -> some View {
        entry.destination(anchor: selectedMonth)
    }

    private var header: some View {
        HStack(spacing: 8) {
            if isSearching {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").foregroundStyle(NLStyle.soft)
                    TextField("Search all reports", text: $searchText)
                        .focused($searchFocused)
                        .onAppear { searchFocused = true }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 15)
                .frame(height: 44)
                .nlGlass(Capsule())
            } else {
                Text("Reports").font(NLStyle.font(30, .bold))
                Spacer()
            }
            Button {
                isSearching.toggle()
                searchText = ""
            } label: { NLCircleIcon(systemName: isSearching ? "xmark" : "magnifyingglass") }
                .accessibilityLabel(isSearching ? "Close search" : "Search all reports")
            if !isSearching {
                NavigationLink { entryView(.export) } label: { NLCircleIcon(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Export PDF or Excel")
            }
        }
        .buttonStyle(NLPressStyle())
        .padding(.leading, isSearching ? 16 : 20)
        .padding(.trailing, 16)
        .padding(.top, 8)
    }

    private var searchResults: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = ReportEntry.allCases.filter {
            query.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(query) ||
                $0.keywords.localizedCaseInsensitiveContains(query)
        }
        return VStack(spacing: 8) {
            ForEach(results) { entry in
                NavigationLink { entryView(entry) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: entry.icon).frame(width: 26)
                        Text(entry.rawValue)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold, design: .rounded))
                    }
                    .font(NLStyle.font(16))
                    .foregroundStyle(Color.primary)
                    .padding(.horizontal, 18)
                    .frame(height: 56)
                    .nlGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
            if results.isEmpty {
                Text("No report matches \"\(query)\"")
                    .font(NLStyle.font(16, .medium))
                    .foregroundStyle(NLStyle.soft)
                    .padding(.vertical, 30)
            }
        }
        .buttonStyle(NLPressStyle())
        .padding(.horizontal, 16)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Left over in \(selectedMonth.formatted(.dateTime.month(.wide)))")
                        .font(NLStyle.font(15, .medium))
                        .foregroundStyle(NLStyle.soft)
                    Text(NLFormat.plain(month.income - month.expense))
                        .font(NLStyle.font(42))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                Spacer(minLength: 10)
                VStack(alignment: .trailing, spacing: 3) {
                    Text("+" + NLFormat.plain(month.income)).foregroundStyle(NLStyle.moneyIn)
                    Text("−" + NLFormat.plain(month.expense)).foregroundStyle(NLStyle.moneyOut)
                }
                .font(NLStyle.font(15))
                .monospacedDigit()
                .fixedSize()
                .padding(.bottom, 6)
            }
            .padding(.horizontal, 20)
            chart.frame(height: 138)
        }
        .foregroundStyle(Color.primary)
        .contentShape(Rectangle())
    }

    private var chart: some View {
        var scale: Double = 1
        for item in months { scale = max(scale, double(item.income), double(item.expense)) }
        let income: [Double] = months.map { double($0.income) / scale }
        let expense: [Double] = months.map { double($0.expense) / scale }
        return ZStack {
            trend(income, color: NLStyle.moneyIn)
            trend(expense, color: NLStyle.moneyOut)
            GeometryReader { proxy in
                if let index = months.firstIndex(where: { $0.start == selectedMonth }) {
                    let area = CGRect(origin: .zero, size: proxy.size)
                    let top = TrendShape.point(index, income, in: area)
                    let bottom = TrendShape.point(index, expense, in: area)
                    Rectangle()
                        .fill(Color.primary.opacity(0.35))
                        .frame(width: 1.5, height: proxy.size.height)
                        .position(x: top.x, y: proxy.size.height / 2)
                    marker(NLStyle.moneyIn).position(top)
                    marker(NLStyle.moneyOut).position(bottom)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func trend(_ values: [Double], color: Color) -> some View {
        ZStack {
            TrendShape(values: values, isClosed: true)
                .fill(LinearGradient(colors: [color.opacity(0.36), color.opacity(0)], startPoint: .top, endPoint: .bottom))
            TrendShape(values: values, isClosed: false)
                .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }

    private func marker(_ color: Color) -> some View {
        Circle().fill(.white).frame(width: 13, height: 13).overlay(Circle().strokeBorder(color, lineWidth: 3))
    }

    private var monthPicker: some View {
        HStack(spacing: 0) {
            ForEach(months) { item in
                let isSelected = item.start == selectedMonth
                Button {
                    NLHaptics.tap()
                    selectedMonth = item.start
                } label: {
                    Text(item.start.formatted(.dateTime.month(.abbreviated)))
                        .font(NLStyle.font(14))
                        .foregroundStyle(isSelected ? NLStyle.onPill : Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 11)
                        .frame(height: 34)
                        .background { if isSelected { Capsule().fill(NLStyle.pill) } }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private var tiles: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                NavigationLink { entryView(.expenses) } label: { expenseTile }
                VStack(spacing: 10) {
                    NavigationLink { entryView(.income) } label: {
                        tile(colors: [0x0D6B55, 0x0B3F47]) {
                            VStack(alignment: .leading) {
                                Text("Income").font(NLStyle.font(16))
                                Spacer(minLength: 0)
                                tileAmount(month.income, size: 21)
                            }
                        }
                    }
                    NavigationLink { entryView(.categories) } label: {
                        tile(colors: [0x4B35B8, 0x2A2168]) {
                            HStack(alignment: .top) {
                                Text("Categories").font(NLStyle.font(16)).lineLimit(1).minimumScaleFactor(0.8)
                                Spacer(minLength: 4)
                                miniRing.frame(maxHeight: .infinity, alignment: .bottom)
                            }
                        }
                    }
                }
            }
            .frame(height: 212)
            NavigationLink { entryView(.loans) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Loans and transfers").font(NLStyle.font(16))
                        Text("\(NLFormat.plain(toReceive)) to receive, \(NLFormat.plain(toPay)) to pay")
                            .font(NLStyle.font(14, .medium))
                            .foregroundStyle(NLStyle.soft)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold, design: .rounded))
                }
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 18)
                .frame(minHeight: 72)
                .nlGlass(RoundedRectangle(cornerRadius: 28, style: .continuous))
            }
        }
        .buttonStyle(NLPressStyle())
        .padding(.horizontal, 16)
        // Reports opened from a month start on that month.
        .simultaneousGesture(TapGesture().onEnded { storedPeriod = ReportPeriod.month.rawValue })
    }

    private var expenseTile: some View {
        let top: Double = max(1, month.weeks.max() ?? 1)
        return tile(colors: [0xA8403F, 0x5C1F3D]) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Expenses").font(NLStyle.font(16))
                tileAmount(month.expense, size: 24)
                Spacer(minLength: 12)
                HStack(alignment: .bottom, spacing: 7) {
                    ForEach(month.weeks.indices, id: \.self) { index in
                        let share: Double = month.weeks[index] / top
                        let barHeight: CGFloat = max(8, CGFloat(share) * 100)
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.white.opacity(share == 1 ? 1 : 0.34))
                            .frame(height: barHeight)
                    }
                }
                .frame(height: 100, alignment: .bottom)
            }
        }
    }

    private func tileAmount(_ value: Decimal, size: CGFloat) -> some View {
        Text(NLFormat.plain(value))
            .font(NLStyle.font(size, .bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func tile<Content: View>(colors: [UInt32], @ViewBuilder content: () -> Content) -> some View {
        content()
            .foregroundStyle(.white)
            .padding(17)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                LinearGradient(colors: colors.map(NLStyle.hex), startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 28, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.8))
    }

    private var miniRing: some View {
        let values: [Double] = month.categories.values.map { double($0) }.sorted { $0 > $1 }
        var total: Double = 0
        for value in values { total += value }
        var arcs: [(Double, Double)] = []
        var position: Double = 0
        for value in values.prefix(3) where total > 0 {
            let start = position
            position += value / total
            arcs.append((start + 0.03, max(start + 0.035, position - 0.03)))
        }
        return ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: 8)
            ForEach(arcs.indices, id: \.self) { index in
                Circle()
                    .trim(from: arcs[index].0, to: arcs[index].1)
                    .stroke(NLStyle.segments[index], style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: 46, height: 46)
        .padding(4)
    }

    private var moreReports: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("More reports").font(NLStyle.font(18, .bold)).padding(.leading, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                ForEach(ReportEntry.more) { entry in
                    NavigationLink { entryView(entry) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: entry.icon).font(.system(size: 15, weight: .semibold, design: .rounded)).frame(width: 22)
                            Text(entry.rawValue).font(NLStyle.font(15)).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 60)
                        .nlGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .buttonStyle(NLPressStyle())
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    private func double(_ value: Decimal) -> Double { NSDecimalNumber(decimal: value).doubleValue }

    /// One pass over the last six months, using the same rules as the reports.
    private func rebuild() {
        let calendar = Calendar.current
        guard let thisMonth = calendar.dateInterval(of: .month, for: Date()) else { return }
        let key = "\(store.revision)|\(thisMonth.start.timeIntervalSince1970)|\(store.currencyCode)"
        guard key != builtFor else { return }
        builtFor = key
        let starts = (0..<6).reversed().compactMap { calendar.date(byAdding: .month, value: -$0, to: thisMonth.start) }
        var result = starts.map { ReportMonth(start: $0) }
        for transaction in store.transactions {
            guard let first = starts.first, transaction.date >= first else { break }
            guard transaction.date < thisMonth.end,
                  let index = starts.lastIndex(where: { $0 <= transaction.date }) else { continue }
            if let amount = ModernReportKind.income.amount(of: transaction, in: store) {
                result[index].income += amount
            }
            if let amount = ModernReportKind.expenses.amount(of: transaction, in: store) {
                result[index].expense += amount
                let day = calendar.component(.day, from: transaction.date)
                result[index].weeks[min(4, (day - 1) / 7)] += double(amount)
            }
            if let amount = ModernReportKind.categories.amount(of: transaction, in: store) {
                result[index].categories[transaction.category, default: 0] += amount
            }
        }
        months = result
        if !starts.contains(selectedMonth), let latest = starts.last { selectedMonth = latest }

        var receive = Decimal.zero
        var pay = Decimal.zero
        for account in store.activeAccounts where account.group == .payments {
            let balance = store.balance(for: account)
            guard let rate = ERPAccountingEngine.rate(from: account.currencyCode, to: store.currencyCode) else { continue }
            if balance > 0 { receive += balance * rate } else { pay -= balance * rate }
        }
        toReceive = receive
        toPay = pay
    }
}

/// Keeps each figure of a report until the period or the ledger changes.
private final class ReportMemo {
    private var key = ""
    private var values: [String: Any] = [:]

    func value<Value>(_ name: String, key: String, _ make: () -> Value) -> Value {
        if key != self.key {
            self.key = key
            values.removeAll()
        }
        if let stored = values[name] as? Value { return stored }
        let made = make()
        values[name] = made
        return made
    }
}

private struct ReportComparisonView: View {
    @EnvironmentObject private var store: LedgerStore
    @State private var period: ReportPeriod = .month
    @State private var customStart = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var customEnd = Date()

    var body: some View {
        NLList {
            Picker("Period", selection: $period) {
                ForEach(ReportPeriod.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.menu)
            if period == .custom {
                Section("Custom Dates") {
                    DatePicker("From", selection: $customStart, displayedComponents: .date)
                    DatePicker("To", selection: $customEnd, in: customStart..., displayedComponents: .date)
                }
            }
            Section("Current vs Previous") {
                comparisonHeader
                comparisonRow("Current", interval: currentInterval)
                comparisonRow("Previous", interval: previousInterval)
                comparisonValues(
                    title: "Change",
                    income: amount(.income, in: currentInterval) - amount(.income, in: previousInterval),
                    expense: amount(.expense, in: currentInterval) - amount(.expense, in: previousInterval)
                )
            }
        }
        .navigationTitle("Compare Reports")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var calendarUnit: Calendar.Component {
        switch period { case .day: return .day; case .year: return .year; default: return .month }
    }
    private var currentInterval: DateInterval {
        if period == .custom {
            return DateInterval(
                start: Calendar.current.startOfDay(for: customStart),
                end: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: customEnd))!
            )
        }
        return Calendar.current.dateInterval(of: calendarUnit, for: Date())!
    }
    private var previousInterval: DateInterval {
        if period == .custom {
            let duration = currentInterval.duration
            return DateInterval(start: currentInterval.start.addingTimeInterval(-duration), end: currentInterval.start)
        }
        let date = Calendar.current.date(byAdding: calendarUnit, value: -1, to: Date())!
        return Calendar.current.dateInterval(of: calendarUnit, for: date)!
    }
    private func amount(_ type: TransactionType, in interval: DateInterval) -> Decimal {
        store.transactions.lazy.filter {
            guard interval.contains($0.date) else { return false }
            if type == .income {
                return store.convertedReportIncomeAmount($0) != nil
            }
            return store.convertedReportExpenseAmount($0) != nil
        }.reduce(Decimal.zero) {
            $0 + (type == .income
                ? (store.convertedReportIncomeAmount($1) ?? 0)
                : (store.convertedReportExpenseAmount($1) ?? 0))
        }
    }
    private var comparisonHeader: some View {
        HStack {
            Text("Period").frame(maxWidth: .infinity, alignment: .leading)
            Text("Income").frame(width: 100, alignment: .trailing)
            Text("Expense").frame(width: 100, alignment: .trailing)
        }.font(.system(.caption, design: .rounded).bold()).foregroundStyle(.secondary)
    }
    private func comparisonRow(_ title: String, interval: DateInterval) -> some View {
        NavigationLink {
            ComparisonTransactionsView(interval: interval)
        } label: {
            comparisonValues(
                title: "\(title)\n\(transactionCount(in: interval)) trans.",
                income: amount(.income, in: interval),
                expense: amount(.expense, in: interval)
            )
        }
    }
    private func comparisonValues(title: String, income: Decimal, expense: Decimal) -> some View {
        HStack {
            Text(title).font(.system(.subheadline, design: .rounded)).frame(maxWidth: .infinity, alignment: .leading)
            Text(DisplayFormat.currency(income, code: store.currencyCode))
                .font(.system(.caption, design: .rounded).bold())
                .foregroundStyle(NLStyle.moneyIn)
                .frame(width: 100, alignment: .trailing)
            Text(DisplayFormat.currency(expense, code: store.currencyCode))
                .font(.system(.caption, design: .rounded).bold())
                .foregroundStyle(NLStyle.moneyOut)
                .frame(width: 100, alignment: .trailing)
        }.minimumScaleFactor(0.65)
    }
    private func transactionCount(in interval: DateInterval) -> Int {
        store.transactions.lazy.filter {
            guard interval.contains($0.date) else { return false }
            if store.isReportIncome($0) {
                return store.convertedReportIncomeAmount($0) != nil
            }
            return store.convertedReportExpenseAmount($0) != nil
        }.count
    }
}

private struct CustomAccountReportView: View {
    @EnvironmentObject private var store: LedgerStore
    @State private var selected = Set<UUID>()
    @State private var start = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @State private var end = Date()
    @State private var compare = true
    @State private var initialized = false

    var body: some View {
        NLList {
            Section("Accounts") {
                HStack {
                    Button("Select All") { selected = Set(store.activeAccounts.map(\.id)) }
                    Spacer()
                    Button("Deselect All") { selected.removeAll() }
                }
                ForEach(store.activeAccounts) { account in
                    HStack {
                        Label(account.name, systemImage: account.icon)
                        Spacer()
                        Image(systemName: selected.contains(account.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected.contains(account.id) ? NLStyle.tint : .secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        toggle(account.id)
                    }
                    .accessibilityAddTraits(selected.contains(account.id) ? .isSelected : [])
                }
            }
            Section("Dates") {
                DatePicker("From", selection: $start, displayedComponents: .date)
                DatePicker("To", selection: $end, in: start..., displayedComponents: .date)
                Toggle("Compare previous period", isOn: $compare)
            }
            Section("Selected Period") {
                accountMetricRow("Income", type: .income, interval: interval)
                accountMetricRow("Expenses", type: .expense, interval: interval)
            }
            if compare {
                Section("Previous Equal Period") {
                    accountMetricRow("Income", type: .income, interval: previousInterval)
                    accountMetricRow("Expenses", type: .expense, interval: previousInterval)
                    LabeledContent("Income change", value: formatted(
                        total(.income, in: interval) - total(.income, in: previousInterval)
                    ))
                    LabeledContent("Expense change", value: formatted(
                        total(.expense, in: interval) - total(.expense, in: previousInterval)
                    ))
                }
            }
        }
        .navigationTitle("Custom Account Report")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                ReportDownloadButton(
                    type: .financialSummary,
                    startDate: interval.start,
                    endDate: Calendar.current.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end,
                    transactionIDs: exportTransactionIDs,
                    accountIDs: Array(selected),
                    reportTitle: "Custom Account Report"
                )
            }
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            selected = Set(store.activeAccounts.map(\.id))
        }
    }

    private func accountMetricRow(_ title: String, type: TransactionType, interval: DateInterval) -> some View {
        NavigationLink {
            AccountReportTransactionsView(interval: interval, accountIDs: selected, type: type)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text("\(matchingTransactions(type, in: interval).count) transactions")
                        .font(.system(.caption, design: .rounded)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(formatted(total(type, in: interval)))
                    .font(.system(.subheadline, design: .rounded).bold())
                    .foregroundStyle(type == .income ? AppTheme.green : AppTheme.red)
            }
        }
    }

    private var exportTransactionIDs: [UUID] {
        Array(Set(
            matchingTransactions(.income, in: interval).map(\.id) +
            matchingTransactions(.expense, in: interval).map(\.id)
        ))
    }

    private var interval: DateInterval {
        DateInterval(start: Calendar.current.startOfDay(for: start),
                     end: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: end))!)
    }
    private var previousInterval: DateInterval {
        DateInterval(start: interval.start.addingTimeInterval(-interval.duration), end: interval.start)
    }
    private func transactions(in interval: DateInterval) -> [LedgerTransaction] {
        store.transactions.filter { interval.contains($0.date) }
    }
    private func matchingTransactions(_ type: TransactionType, in interval: DateInterval) -> [LedgerTransaction] {
        transactions(in: interval).filter {
            if type == .income {
                return store.isReportIncome($0) &&
                    selected.contains(store.reportIncomeAccountID($0) ?? LedgerAccount.legacyMainID) &&
                    store.convertedReportIncomeAmount($0) != nil
            }
            return $0.type == .expense &&
                selected.contains($0.accountID ?? LedgerAccount.legacyMainID) &&
                store.convertedReportExpenseAmount($0) != nil
        }
    }
    private func total(_ type: TransactionType, in interval: DateInterval) -> Decimal {
        matchingTransactions(type, in: interval).reduce(0) {
            $0 + (type == .income
                ? (store.convertedReportIncomeAmount($1) ?? 0)
                : (store.convertedReportExpenseAmount($1) ?? 0))
        }
    }
    private func formatted(_ value: Decimal) -> String { DisplayFormat.currency(value, code: store.currencyCode) }
    private func toggle(_ id: UUID) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }
}

private struct LoanMovementReportView: View {
    @EnvironmentObject private var store: LedgerStore
    @State private var month = Date()
    @AppStorage("LoanReportCustomDates") private var customDates = false
    @AppStorage("LoanReportStart") private var storedStart = Calendar.current.dateInterval(of: .month, for: Date())!.start.timeIntervalSince1970
    @AppStorage("LoanReportEnd") private var storedEnd = Date().timeIntervalSince1970

    var body: some View {
        NLList {
            Section {
                Toggle("Custom Date Range", isOn: $customDates)
                if customDates {
                    DatePicker("From", selection: startBinding, displayedComponents: .date)
                    DatePicker("To", selection: endBinding, in: Date(timeIntervalSince1970: storedStart)..., displayedComponents: .date)
                } else {
                    DatePicker("Month", selection: $month, displayedComponents: [.date])
                        .datePickerStyle(.compact)
                }
            }
            ForEach(currencies, id: \.self) { currency in
                Section(currency) {
                    NavigationLink {
                        LoanTransactionsView(interval: interval, currency: currency, movement: .increased)
                    } label: {
                        LabeledContent("Loan increased", value: DisplayFormat.currency(increased(currency), code: currency))
                    }
                    NavigationLink {
                        LoanTransactionsView(interval: interval, currency: currency, movement: .paid)
                    } label: {
                        LabeledContent("Loan decrease / paid", value: DisplayFormat.currency(paid(currency), code: currency))
                    }
                    LabeledContent("Net movement", value: DisplayFormat.currency(increased(currency) - paid(currency), code: currency))
                }
            }
        }
        .navigationTitle("Loan Movement")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                ReportDownloadButton(
                    type: .transfers,
                    startDate: interval.start,
                    endDate: Calendar.current.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end,
                    transactionIDs: exportTransactionIDs,
                    accountIDs: loanAccounts.map(\.id),
                    reportTitle: "Loan Movement"
                )
            }
        }
    }

    private var exportTransactionIDs: [UUID] {
        store.transactions.filter { transaction in
            guard interval.contains(transaction.date) else { return false }
            let source = transaction.accountID ?? LedgerAccount.legacyMainID
            let destination = transaction.destinationAccountID ?? LedgerAccount.legacyMainID
            let ids = Set(loanAccounts.map(\.id))
            return ids.contains(source) || ids.contains(destination)
        }.map(\.id)
    }

    private var interval: DateInterval {
        if customDates {
            let start = Date(timeIntervalSince1970: storedStart)
            let end = Date(timeIntervalSince1970: storedEnd)
            return DateInterval(start: Calendar.current.startOfDay(for: start),
                end: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: end))!)
        }
        return Calendar.current.dateInterval(of: .month, for: month)!
    }
    private var startBinding: Binding<Date> {
        Binding(get: { Date(timeIntervalSince1970: storedStart) }, set: { storedStart = $0.timeIntervalSince1970 })
    }
    private var endBinding: Binding<Date> {
        Binding(get: { Date(timeIntervalSince1970: storedEnd) }, set: { storedEnd = $0.timeIntervalSince1970 })
    }
    private var loanAccounts: [LedgerAccount] {
        store.accounts.filter {
            ($0.group == .payments && store.balance(for: $0) < 0) ||
                ($0.group != .payments && $0.nature == .loan)
        }
    }
    private var currencies: [String] {
        let values = Set(loanAccounts.map(\.currencyCode))
        return values.isEmpty ? ["QAR", "PKR"] : values.sorted()
    }
    private func increased(_ currency: String) -> Decimal {
        let ids = Set(loanAccounts.filter { $0.currencyCode == currency }.map(\.id))
        return store.transactions.filter {
            interval.contains($0.date) &&
            ids.contains($0.accountID ?? LedgerAccount.legacyMainID) &&
            ($0.type == .expense || $0.type == .transfer)
        }.reduce(0) { $0 + $1.amount }
    }
    private func paid(_ currency: String) -> Decimal {
        let ids = Set(loanAccounts.filter { $0.currencyCode == currency }.map(\.id))
        return store.transactions.filter {
            $0.type == .transfer && interval.contains($0.date) && ids.contains($0.destinationAccountID ?? LedgerAccount.legacyMainID)
        }.reduce(0) { total, item in
            total + (item.destinationAmount ?? item.amount)
        }
    }
}

private struct ReportDetailView: View {
    @EnvironmentObject private var store: LedgerStore
    let kind: ReportKind
    @AppStorage("ReportPeriodSelection") private var storedPeriod = ReportPeriod.month.rawValue
    @AppStorage("ReportCustomStart") private var storedCustomStart = Date().timeIntervalSince1970
    @AppStorage("ReportCustomEnd") private var storedCustomEnd = Date().timeIntervalSince1970
    @AppStorage("FinanceSummaryCustomCardsV1") private var storedCustomSummaryCards = "[]"
    @AppStorage("FinanceSummaryQatarClosingAccountsV1") private var storedClosingAccountIDs = "[]"
    @State private var anchorDate: Date
    @State private var memo = ReportMemo()
    @State private var selectedTransaction: LedgerTransaction?
    @State private var showingCustomDates = false
    @State private var draftStartDate = Date()
    @State private var draftEndDate = Date()
    @State private var searchText = ""
    @State private var cachedExpenseTransactions: [LedgerTransaction] = []
    @State private var editingSummaryCard: FinanceSummaryCustomCard?
    @State private var editingClosingBalance = false
    @DevSetting(DeveloperLabKey.enabled) private var devEnabled = true
    @DevSetting(DeveloperLabKey.density) private var devDensity = DeveloperDensity.standard.rawValue
    @DevSetting(DeveloperLabKey.reportBlockSpacing) private var devReportBlockSpacing = 18.0
    @DevSetting(DeveloperLabKey.reportPagePadding) private var devReportPagePadding = 16.0
    @DevSetting(DeveloperLabKey.showReportPeriodPicker) private var devShowPeriodPicker = true
    @DevSetting(DeveloperLabKey.showReportPeriodNavigator) private var devShowPeriodNavigator = true
    @DevSetting(DeveloperLabKey.showReportActivityChart) private var devShowActivityChart = true
    @DevSetting(DeveloperLabKey.showReportCategoryBreakdown) private var devShowCategoryBreakdown = true
    @DevSetting(DeveloperLabKey.showReportTransactionList) private var devShowTransactionList = true
    @DevSetting(DeveloperLabKey.showReportDownload) private var devShowReportDownload = true
    @DevSetting(DeveloperLabKey.showReportFooterTotal) private var devShowFooterTotal = true
    @DevSetting(DeveloperLabKey.showReportTransactionCount) private var devShowTransactionCount = true
    @DevSetting(DeveloperLabKey.reportTransactionOrder) private var devTransactionOrder = DeveloperTransactionOrder.newest.rawValue
    @DevSetting(DeveloperLabKey.reportCategoryLimit) private var devCategoryLimit = 20
    @DevSetting(DeveloperLabKey.showCategoryProgress) private var devShowCategoryProgress = true
    @DevSetting(DeveloperLabKey.showSummaryNetBalance) private var devShowSummaryNet = true
    @DevSetting(DeveloperLabKey.showSummaryRateNote) private var devShowSummaryRate = true
    @DevSetting(DeveloperLabKey.showSummaryConnectors) private var devShowSummaryConnectors = true
    @DevSetting(DeveloperLabKey.showSummaryIncomeColumn) private var devShowIncomeColumn = true
    @DevSetting(DeveloperLabKey.showSummaryExpenseColumn) private var devShowExpenseColumn = true
    @DevSetting(DeveloperLabKey.showSummaryPrimaryCards) private var devShowPrimaryCards = true
    @DevSetting(DeveloperLabKey.showSummaryRefunds) private var devShowRefunds = true
    @DevSetting(DeveloperLabKey.showSummaryLoans) private var devShowLoans = true
    @DevSetting(DeveloperLabKey.showSummaryOperators) private var devShowSummaryOperators = true
    @DevSetting(DeveloperLabKey.showSummaryOpeningBalance) private var devShowOpeningBalance = true
    @DevSetting(DeveloperLabKey.showSummaryCustomBalanceCards) private var devShowCustomBalanceCards = true
    @DevSetting(DeveloperLabKey.showSummaryPKRConversion) private var devShowPKRConversion = true
    @DevSetting(DeveloperLabKey.summaryCompactCards) private var devSummaryCompactCards = true
    @DevSetting(DeveloperLabKey.summaryLoanSort) private var devSummaryLoanSort = DeveloperLoanSort.alphabetical.rawValue

    init(kind: ReportKind, anchorDate: Date = Date()) {
        self.kind = kind
        _anchorDate = State(initialValue: anchorDate)
    }

    private var memoKey: String {
        "\(store.revision)|\(selectedInterval.start.timeIntervalSince1970)|\(selectedInterval.end.timeIntervalSince1970)|\(store.currencyCode)"
    }

    var body: some View {
        // Pushed from Reports, which already provides the navigation bar.
        Group {
            ScrollView {
                LazyVStack(spacing: 18) {
                    if !devEnabled || devShowPeriodPicker {
                        Picker("Report period", selection: $storedPeriod) {
                            ForEach(ReportPeriod.allCases) { value in
                                Text(value.rawValue).tag(value.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    if !devEnabled || devShowPeriodNavigator { periodNavigator }
                    if kind == .summary { totalCards }
                    if (kind == .summary || kind == .income) && (!devEnabled || devShowActivityChart) {
                        activityChart
                    }
                    if (kind == .summary || kind == .categories) && (!devEnabled || devShowCategoryBreakdown) {
                        categoryBreakdown
                    }
                    if (kind == .income || kind == .expenses || kind == .loans) && (!devEnabled || devShowTransactionList) {
                        transactionList
                    }
                }
                .padding(effectiveReportPagePadding)
                .padding(.bottom, 24)
            }
            .background(NLSky(mood: .reports))
            .transactionActionHost()
            .navigationTitle(kind.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if kind == .summary {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            editingSummaryCard = FinanceSummaryCustomCard(
                                currencyCode: store.currencyCode
                            )
                        } label: {
                            Image(systemName: "plus.circle.fill")
                        }
                        .accessibilityLabel("Add custom account balance card")
                    }
                }
                if !devEnabled || devShowReportDownload {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        ReportDownloadButton(
                            type: kind.exportType,
                            startDate: selectedInterval.start,
                            endDate: reportExportEndDate,
                            transactionIDs: selectedTransactions.map(\.id),
                            currencyCode: store.currencyCode,
                            reportTitle: kind.rawValue
                        )
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search report transactions")
            .onAppear(perform: refreshExpenseCache)
            .onChange(of: anchorDate) { _ in refreshExpenseCache() }
            .onChange(of: storedCustomStart) { _ in refreshExpenseCache() }
            .onChange(of: storedCustomEnd) { _ in refreshExpenseCache() }
            .onChange(of: searchText) { _ in refreshExpenseCache() }
            .onChange(of: store.revision) { _ in refreshExpenseCache() }
            .onChange(of: storedPeriod) { value in
                anchorDate = Date()
                if value == ReportPeriod.custom.rawValue {
                    draftStartDate = Date(timeIntervalSince1970: storedCustomStart)
                    draftEndDate = Date(timeIntervalSince1970: storedCustomEnd)
                    showingCustomDates = true
                }
                refreshExpenseCache()
            }
            .sheet(item: $selectedTransaction) { transaction in
                TransactionSnapshotView(transaction: transaction)
                    .environmentObject(store)
            }
            .sheet(isPresented: $showingCustomDates) {
                NavigationStack {
                    NLForm {
                        DatePicker("From", selection: $draftStartDate, displayedComponents: .date)
                        DatePicker("To", selection: $draftEndDate, displayedComponents: .date)
                    }
                    .navigationTitle("Custom Report Period")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showingCustomDates = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                storedCustomStart = draftStartDate.timeIntervalSince1970
                                storedCustomEnd = draftEndDate.timeIntervalSince1970
                                storedPeriod = ReportPeriod.custom.rawValue
                                showingCustomDates = false
                            }
                        }
                    }
                }
            }
            .fullScreenCover(item: $editingSummaryCard) { card in
                NavigationStack {
                    FinanceSummaryCardEditor(
                        card: card,
                        reportPeriodEnd: selectedInterval.end
                    )
                        .environmentObject(store)
                }
            }
            .sheet(isPresented: $editingClosingBalance) {
                NavigationStack {
                    QatarClosingBalanceEditor(
                        storedAccountIDs: $storedClosingAccountIDs
                    )
                    .environmentObject(store)
                }
            }
        }
    }

    private var reportExportEndDate: Date {
        Calendar.current.date(byAdding: .day, value: -1, to: selectedInterval.end) ?? selectedInterval.end
    }

    private var transactionList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(kind.rawValue)
                .font(.system(.headline, design: .rounded))
            if selectedTransactions.isEmpty {
                EmptyLedgerView(
                    title: "No transactions",
                    message: "Nothing is available for this report period."
                )
            } else {
                ForEach(orderedReportTransactions) { transaction in
                    Button {
                        selectedTransaction = transaction
                    } label: {
                        TransactionRow(
                            transaction: transaction,
                            accountID: kind == .income ? store.reportIncomeAccountID(transaction) : nil
                        )
                    }
                    .buttonStyle(.plain)
                    .transactionSwipeActions(transaction)
                    if transaction.id != selectedTransactions.last?.id { Divider() }
                }
                if !devEnabled || devShowFooterTotal {
                    Divider()
                    HStack {
                        Text((!devEnabled || devShowTransactionCount) ? "Total · \(selectedTransactions.count) transactions" : "Total")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        Spacer()
                        Text(DisplayFormat.currency(transactionListTotal, code: store.currencyCode))
                            .font(.system(.headline, design: .rounded))
                    }
                    .padding(.top, 4)
                }
            }
        }
        .padding(16)
        .background(NLStyle.glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .developerSurface()
    }

    private var transactionListTotal: Decimal {
        selectedTransactions.reduce(Decimal.zero) {
            switch kind {
            case .income:
                return $0 + (store.convertedReportIncomeAmount($1) ?? 0)
            case .expenses:
                return $0 + (store.convertedReportExpenseAmount($1) ?? 0)
            default:
                return $0 + $1.amount
            }
        }
    }

    private var periodNavigator: some View {
        HStack {
            Button { movePeriod(-1) } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 40, height: 40)
                    .background(NLStyle.glass, in: Circle())
            }
            .disabled(selectedPeriod == .custom)
            .opacity(selectedPeriod == .custom ? 0.35 : 1)
            Spacer()
            VStack(spacing: 2) {
                if selectedPeriod == .custom {
                    Button {
                        draftStartDate = Date(timeIntervalSince1970: storedCustomStart)
                        draftEndDate = Date(timeIntervalSince1970: storedCustomEnd)
                        showingCustomDates = true
                    } label: {
                        Label(periodTitle, systemImage: "calendar")
                            .font(.system(.headline, design: .rounded))
                    }
                    .accessibilityHint("Change the dates")
                } else {
                    Text(periodTitle)
                        .font(.system(.headline, design: .rounded))
                }
                if !devEnabled || devShowTransactionCount {
                    Text("\(selectedTransactions.count) transactions")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { movePeriod(1) } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 40, height: 40)
                    .background(NLStyle.glass, in: Circle())
            }
            .disabled(isCurrentPeriod || selectedPeriod == .custom)
            .opacity(isCurrentPeriod || selectedPeriod == .custom ? 0.35 : 1)
        }
    }

    private var totalCards: some View {
        VStack(spacing: effectiveReportBlockSpacing) {
            if !devEnabled || devShowSummaryNet {
                ReportTotalCard(
                    title: "Net Balance",
                    value: financeSummaryNetBalance,
                    currencyCode: store.currencyCode,
                    icon: "equal.circle.fill",
                    color: financeSummaryNetBalance >= 0 ? AppTheme.purple : AppTheme.red,
                    secondaryText: closingBalanceAccounts.isEmpty
                        ? nil
                        : "Includes opening balance: \(DisplayFormat.currency(qatarClosingBalance, code: "QAR"))"
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 19, style: .continuous)
                        .stroke(financeSummaryNetBalance >= 0 ? AppTheme.purple : AppTheme.red, lineWidth: 1.2)
                }
            }

            if !devEnabled || devShowSummaryRate {
                Text(store.erpRateSummaryText())
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !devEnabled || devShowSummaryConnectors {
                SummaryConnectorLines()
                    .frame(height: 38)
                    .padding(.horizontal, 46)
                    .accessibilityHidden(true)
            }

            if !devEnabled || devShowIncomeColumn || devShowExpenseColumn {
                HStack(alignment: .top, spacing: 12) {
                    if !devEnabled || devShowIncomeColumn {
                        moneyFlowColumn(
                            title: "Total Income",
                            color: AppTheme.green,
                            totalValue: totalMoneyIn,
                            primaryTitle: "Income",
                            primaryValue: financialSummaryDirectIncomeTotal,
                            primaryKind: .income,
                            movementTitle: "Loans Increased",
                            movements: loanIncreaseMovements
                        )
                    }
                    if !devEnabled || devShowExpenseColumn {
                        moneyFlowColumn(
                            title: "Total Money Out",
                            color: AppTheme.red,
                            totalValue: totalMoneyOut,
                            primaryTitle: "Expenses",
                            primaryValue: financialSummaryDirectExpenseTotal,
                            primaryKind: .expenses,
                            movementTitle: "Loans Paid",
                            movements: loanDecreaseMovements
                        )
                    }
                }
            }

            if !devEnabled || devShowCustomBalanceCards {
                ForEach(customSummaryCards) { card in
                    let accountCount = validAccountCount(card)
                    let timingLabel = customSummaryTimingLabel(card)
                    HStack(spacing: 8) {
                        Button {
                            editingSummaryCard = card
                        } label: {
                            FinanceSummaryBalanceCard(
                                title: customSummaryTitle(card),
                                value: customSummaryBalance(card),
                                currencyCode: card.currencyCode,
                                accountCount: accountCount,
                                timingLabel: timingLabel
                            )
                        }
                        .buttonStyle(.plain)

                        Menu {
                            Button {
                                editingSummaryCard = card
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                deleteCustomSummaryCard(card.id)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle.fill")
                                .font(.system(.title2, design: .rounded))
                                .frame(width: 42, height: 42)
                        }
                        .accessibilityLabel("Options for \(customSummaryTitle(card))")
                    }
                }
            }

            if !devEnabled || devShowOpeningBalance {
                HStack {
                    Rectangle().frame(height: 2).foregroundStyle(NLStyle.tint)
                    Text("Opening Balance")
                        .font(.system(.caption, design: .rounded).bold())
                        .foregroundStyle(NLStyle.tint)
                    Rectangle().frame(height: 2).foregroundStyle(NLStyle.tint)
                }
                .padding(.top, 2)

                Button {
                    editingClosingBalance = true
                } label: {
                    ReportTotalCard(
                        title: "Opening Balance as of \(selectedInterval.start.formatted(date: .abbreviated, time: .omitted))",
                        value: qatarClosingBalance,
                        currencyCode: "QAR",
                        icon: "calendar.badge.clock",
                        color: AppTheme.purple,
                        secondaryText: closingBalanceAccounts.isEmpty
                            ? "Select Qatar accounts"
                            : closingBalanceAccounts.map(\.name).joined(separator: " + ")
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 19, style: .continuous)
                            .stroke(AppTheme.purple, lineWidth: 1.2)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit Qatar opening balance accounts")
            }
        }
    }

    private var closingBalanceAccounts: [LedgerAccount] {
        let selected = Set(ClosingBalanceAccountStorage.decode(storedClosingAccountIDs))
        return store.activeAccounts.filter { $0.group == .qatar && selected.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var closingBalanceCutoff: Date {
        selectedInterval.start
    }

    private var qatarClosingBalance: Decimal { memo.value("qatarClosingBalance|\(storedClosingAccountIDs)", key: memoKey) { makeQatarClosingBalance() } }

    private func makeQatarClosingBalance() -> Decimal {
        store.erpSummaryOpeningBalance(existingAccounts: closingBalanceAccounts, interval: selectedInterval)
    }

    private var financialSummaryDirectIncomeTotal: Decimal { memo.value("financialSummaryDirectIncomeTotal", key: memoKey) { makeFinancialSummaryDirectIncomeTotal() } }

    private func makeFinancialSummaryDirectIncomeTotal() -> Decimal {
        store.transactions.lazy
            .filter { selectedInterval.contains($0.date) && store.isFinancialSummaryDirectIncome($0) }
            .reduce(Decimal.zero) { $0 + (store.convertedReportIncomeAmount($1) ?? 0) }
    }

    private var financialSummaryRefundTotal: Decimal { memo.value("financialSummaryRefundTotal", key: memoKey) { makeFinancialSummaryRefundTotal() } }

    private func makeFinancialSummaryRefundTotal() -> Decimal {
        store.transactions.lazy
            .filter { selectedInterval.contains($0.date) && store.isFinancialSummaryRefund($0) }
            .reduce(Decimal.zero) { $0 + (store.convertedReportIncomeAmount($1) ?? 0) }
    }

    private var financialSummaryDirectExpenseTotal: Decimal { memo.value("financialSummaryDirectExpenseTotal", key: memoKey) { makeFinancialSummaryDirectExpenseTotal() } }

    private func makeFinancialSummaryDirectExpenseTotal() -> Decimal {
        store.transactions.lazy
            .filter { selectedInterval.contains($0.date) && store.isFinancialSummaryDirectExpense($0) }
            .reduce(Decimal.zero) { $0 + (store.convertedReportExpenseAmount($1) ?? 0) }
    }

    private var loanIncreaseMovements: [LoanNetMovement] { memo.value("loanIncreaseMovements|\(devSummaryLoanSort)", key: memoKey) { makeLoanIncreaseMovements() } }

    private func makeLoanIncreaseMovements() -> [LoanNetMovement] {
        financialLoanMovements(increase: true)
    }

    private var loanDecreaseMovements: [LoanNetMovement] { memo.value("loanDecreaseMovements|\(devSummaryLoanSort)", key: memoKey) { makeLoanDecreaseMovements() } }

    private func makeLoanDecreaseMovements() -> [LoanNetMovement] {
        financialLoanMovements(increase: false)
    }

    private func financialLoanMovements(increase: Bool) -> [LoanNetMovement] {
        var totalsByCurrency: [String: Decimal] = [:]
        for transaction in store.transactions where selectedInterval.contains(transaction.date) {
            let value = increase
                ? store.financialSummaryLoanIncreaseAmount(transaction)
                : store.financialSummaryLoanPaidAmount(transaction)
            guard value > 0,
                  let source = store.account(withID: transaction.accountID) else { continue }
            totalsByCurrency[source.currencyCode.uppercased(), default: 0] += value
        }
        return movementRows(totalsByCurrency)
    }

    private func movementRows(_ totals: [String: Decimal]) -> [LoanNetMovement] {
        let values = totals.compactMap { currency, amount -> LoanNetMovement? in
            guard amount > 0 else { return nil }
            return LoanNetMovement(currencyCode: currency, netAmount: amount)
        }
        guard devEnabled else {
            return values.sorted { $0.currencyCode < $1.currencyCode }
        }
        switch DeveloperLoanSort(rawValue: devSummaryLoanSort) ?? .alphabetical {
        case .alphabetical:
            return values.sorted { $0.currencyCode < $1.currencyCode }
        case .qarFirst:
            return values.sorted {
                if $0.currencyCode.uppercased() == "QAR" { return true }
                if $1.currencyCode.uppercased() == "QAR" { return false }
                return $0.currencyCode < $1.currencyCode
            }
        case .largestFirst:
            return values.sorted { $0.netAmount > $1.netAmount }
        }
    }

    private func convertedMovementTotal(_ movements: [LoanNetMovement]) -> Decimal {
        movements.reduce(Decimal.zero) { total, movement in
            guard let rate = store.fixedReportConversionRate(
                from: movement.currencyCode,
                to: store.currencyCode
            ) else { return total }
            return total + movement.netAmount * rate
        }
    }

    private var financialSummaryLoanIncreaseConvertedTotal: Decimal { memo.value("financialSummaryLoanIncreaseConvertedTotal", key: memoKey) { makeFinancialSummaryLoanIncreaseConvertedTotal() } }

    private func makeFinancialSummaryLoanIncreaseConvertedTotal() -> Decimal {
        store.transactions.lazy
            .filter { selectedInterval.contains($0.date) }
            .reduce(Decimal.zero) { $0 + (store.convertedFinancialSummaryLoanIncreaseAmount($1) ?? 0) }
    }

    private var financialSummaryLoanPaidConvertedTotal: Decimal { memo.value("financialSummaryLoanPaidConvertedTotal", key: memoKey) { makeFinancialSummaryLoanPaidConvertedTotal() } }

    private func makeFinancialSummaryLoanPaidConvertedTotal() -> Decimal {
        store.transactions.lazy
            .filter { selectedInterval.contains($0.date) }
            .reduce(Decimal.zero) { $0 + (store.convertedFinancialSummaryLoanPaidAmount($1) ?? 0) }
    }

    private var financialSummaryReceivableCollectionTotal: Decimal { memo.value("financialSummaryReceivableCollectionTotal", key: memoKey) { makeFinancialSummaryReceivableCollectionTotal() } }

    private func makeFinancialSummaryReceivableCollectionTotal() -> Decimal {
        guard ERPAccountingEngine.isEnabled, ERPStorage.bool(ERPKey.summaryIncludeReceivableCollections, false) else { return 0 }
        return store.transactions.lazy.filter { selectedInterval.contains($0.date) }.reduce(Decimal.zero) { total, transaction in
            let amount = store.receivableCollectionAmount(transaction)
            guard amount > 0 else { return total }
            return total + (store.convertedReportAmount(amount, accountID: transaction.accountID, to: store.currencyCode, date: transaction.date) ?? 0)
        }
    }

    private var financialSummaryAssetToBankTotal: Decimal { memo.value("financialSummaryAssetToBankTotal", key: memoKey) { makeFinancialSummaryAssetToBankTotal() } }

    private func makeFinancialSummaryAssetToBankTotal() -> Decimal {
        guard ERPAccountingEngine.isEnabled, ERPStorage.bool(ERPKey.summaryIncludeAssetToBank, false) else { return 0 }
        return store.transactions.lazy.filter { selectedInterval.contains($0.date) }.reduce(Decimal.zero) { total, transaction in
            guard transaction.type == .transfer,
                  let source = store.account(withID: transaction.accountID),
                  let destination = store.account(withID: transaction.destinationAccountID),
                  (source.nature == .asset || source.nature == .fixedAsset),
                  destination.nature == .bank else { return total }
            return total + (store.convertedReportAmount(store.effectiveDestinationAmount(transaction), accountID: destination.id, to: store.currencyCode, date: transaction.date) ?? 0)
        }
    }

    private var financialSummaryBankToAssetTotal: Decimal { memo.value("financialSummaryBankToAssetTotal", key: memoKey) { makeFinancialSummaryBankToAssetTotal() } }

    private func makeFinancialSummaryBankToAssetTotal() -> Decimal {
        guard ERPAccountingEngine.isEnabled, ERPStorage.bool(ERPKey.summaryIncludeBankToAsset, false) else { return 0 }
        return store.transactions.lazy.filter { selectedInterval.contains($0.date) }.reduce(Decimal.zero) { total, transaction in
            guard transaction.type == .transfer,
                  let source = store.account(withID: transaction.accountID),
                  let destination = store.account(withID: transaction.destinationAccountID),
                  source.nature == .bank,
                  (destination.nature == .asset || destination.nature == .fixedAsset) else { return total }
            return total + (store.convertedReportAmount(transaction.amount, accountID: source.id, to: store.currencyCode, date: transaction.date) ?? 0)
        }
    }

    private var totalMoneyIn: Decimal {
        financialSummaryDirectIncomeTotal
            + financialSummaryRefundTotal
            + financialSummaryLoanIncreaseConvertedTotal
            + financialSummaryReceivableCollectionTotal
            + financialSummaryAssetToBankTotal
    }

    private var totalMoneyOut: Decimal {
        financialSummaryDirectExpenseTotal
            + financialSummaryLoanPaidConvertedTotal
            + financialSummaryBankToAssetTotal
    }

    private func moneyFlowColumn(
        title: String,
        color: Color,
        totalValue: Decimal,
        primaryTitle: String,
        primaryValue: Decimal,
        primaryKind: PeriodTransactionKind,
        movementTitle: String,
        movements: [LoanNetMovement]
    ) -> some View {
        VStack(spacing: devEnabled && devSummaryCompactCards ? 6 : 8) {
            Text(title.uppercased())
                .font(.system(.caption2, design: .rounded).bold())
                .foregroundStyle(color)
                .frame(maxWidth: .infinity)

            ReportTotalCard(
                title: title,
                value: totalValue,
                currencyCode: store.currencyCode,
                icon: primaryKind == .income
                    ? "arrow.down.to.line.circle.fill"
                    : "arrow.up.to.line.circle.fill",
                color: color,
                compact: !devEnabled || devSummaryCompactCards
            )
            .overlay {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .stroke(color, lineWidth: 1.2)
            }

            if (!devEnabled || devShowSummaryOperators) && (!devEnabled || devShowPrimaryCards) {
                formulaOperator("=", color: color)
            }

            if !devEnabled || devShowPrimaryCards {
                NavigationLink {
                    PeriodTransactionsView(kind: primaryKind, interval: selectedInterval)
                } label: {
                    ReportTotalCard(
                        title: primaryTitle,
                        value: primaryValue,
                        currencyCode: store.currencyCode,
                        icon: primaryKind == .income
                            ? "arrow.down.left.circle.fill"
                            : "arrow.up.right.circle.fill",
                        color: color,
                        compact: !devEnabled || devSummaryCompactCards
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 19, style: .continuous)
                            .stroke(color.opacity(0.65), lineWidth: 2)
                    }
                }
                .buttonStyle(.plain)
            }

            if primaryKind == .income && (!devEnabled || devShowRefunds) {
                if !devEnabled || devShowSummaryOperators { formulaOperator("+", color: color) }
                NavigationLink {
                    PeriodTransactionsView(kind: .refunds, interval: selectedInterval)
                } label: {
                    ReportTotalCard(
                        title: "Refunds",
                        value: financialSummaryRefundTotal,
                        currencyCode: store.currencyCode,
                        icon: "arrow.uturn.backward.circle.fill",
                        color: color,
                        compact: !devEnabled || devSummaryCompactCards
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 19, style: .continuous)
                            .stroke(color.opacity(0.65), lineWidth: 2)
                    }
                }
                .buttonStyle(.plain)
            }

            if !devEnabled || devShowLoans {
                if !devEnabled || devShowSummaryOperators { formulaOperator("+", color: color) }
                if movements.isEmpty {
                    ReportTotalCard(
                        title: movementTitle,
                        value: 0,
                        currencyCode: store.currencyCode,
                        icon: primaryKind == .income
                            ? "arrow.up.right.circle.fill"
                            : "arrow.down.right.circle.fill",
                        color: color,
                        compact: !devEnabled || devSummaryCompactCards
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 19, style: .continuous)
                            .stroke(color.opacity(0.65), lineWidth: 2)
                    }
                } else {
                    ForEach(Array(movements.enumerated()), id: \.element.id) { index, movement in
                        if index > 0 && (!devEnabled || devShowSummaryOperators) {
                            formulaOperator("+", color: color)
                        }
                        NavigationLink {
                            financialSummaryMovementDestination(
                                primaryKind: primaryKind,
                                currencyCode: movement.currencyCode
                            )
                        } label: {
                            movementCard(
                                title: movementTitle,
                                movement: movement,
                                icon: primaryKind == .income
                                    ? "arrow.up.right.circle.fill"
                                    : "arrow.down.right.circle.fill",
                                color: color
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(devEnabled && devSummaryCompactCards ? 7 : 9)
        .frame(maxWidth: .infinity, alignment: .top)
        .background(color.opacity(0.055), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(color.opacity(0.65), lineWidth: 2)
        }
        .developerSurface()
    }

    private func movementCard(
        title: String,
        movement: LoanNetMovement,
        icon: String,
        color: Color
    ) -> some View {
        ReportTotalCard(
            title: title,
            value: abs(movement.netAmount),
            currencyCode: movement.currencyCode,
            icon: icon,
            color: color,
            compact: !devEnabled || devSummaryCompactCards,
            secondaryText: movementSecondaryText(movement)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .stroke(color.opacity(0.65), lineWidth: 2)
        }
    }

    private func movementSecondaryText(_ movement: LoanNetMovement) -> String? {
        guard !devEnabled || devShowPKRConversion,
              movement.currencyCode.caseInsensitiveCompare(store.currencyCode) != .orderedSame,
              let rate = ERPAccountingEngine.rate(from: movement.currencyCode, to: store.currencyCode),
              rate > 0 else { return nil }
        return "\(store.currencyCode): " + DisplayFormat.currency(
            ERPAccountingEngine.round(abs(movement.netAmount) * rate),
            code: store.currencyCode
        )
    }

    private func financialSummaryMovementDestination(
        primaryKind: PeriodTransactionKind,
        currencyCode: String
    ) -> PeriodTransactionsView {
        PeriodTransactionsView(
            kind: primaryKind == .income ? .loanIncreased : .loans,
            interval: selectedInterval,
            currencyCode: currencyCode
        )
    }

    private func formulaOperator(_ symbol: String, color: Color) -> some View {
        Text(symbol)
            .font(.system(.title3, design: .rounded).bold())
            .foregroundStyle(color)
            .frame(width: 28, height: 28)
            .background(color.opacity(0.12), in: Circle())
            .overlay { Circle().stroke(color, lineWidth: 2) }
    }

    private var customSummaryCards: [FinanceSummaryCustomCard] {
        FinanceSummaryCardStorage.decode(storedCustomSummaryCards)
    }

    private func customSummaryTitle(_ card: FinanceSummaryCustomCard) -> String {
        let title = card.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? "Selected Account Balance" : title
    }

    private func validAccounts(_ card: FinanceSummaryCustomCard) -> [LedgerAccount] {
        let ids = Set(card.accountIDs)
        return store.accounts.filter {
            ids.contains($0.id) &&
            $0.currencyCode.caseInsensitiveCompare(card.currencyCode) == .orderedSame
        }
    }

    private func validAccountCount(_ card: FinanceSummaryCustomCard) -> Int {
        validAccounts(card).count
    }

    private func customSummaryBalance(_ card: FinanceSummaryCustomCard) -> Decimal {
        store.combinedBalance(
            for: validAccounts(card),
            before: customSummaryCutoff(card)
        )
    }

    private func customSummaryCutoff(_ card: FinanceSummaryCustomCard) -> Date? {
        switch FinanceSummaryBalanceMode(rawValue: card.balanceMode ?? "") ?? .current {
        case .current:
            return nil
        case .closingDate:
            let date = card.balanceDate ?? Date()
            return Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: date))
        case .reportPeriodEnd:
            return selectedInterval.end
        }
    }

    private func customSummaryTimingLabel(_ card: FinanceSummaryCustomCard) -> String {
        switch FinanceSummaryBalanceMode(rawValue: card.balanceMode ?? "") ?? .current {
        case .current:
            return "Current balance"
        case .closingDate:
            return "Closing · \((card.balanceDate ?? Date()).formatted(date: .abbreviated, time: .omitted))"
        case .reportPeriodEnd:
            let closingDay = Calendar.current.date(byAdding: .day, value: -1, to: selectedInterval.end) ?? selectedInterval.end
            return "Report closing · \(closingDay.formatted(date: .abbreviated, time: .omitted))"
        }
    }

    private func deleteCustomSummaryCard(_ id: UUID) {
        storedCustomSummaryCards = FinanceSummaryCardStorage.encode(
            customSummaryCards.filter { $0.id != id }
        )
    }

    private var financeSummaryNetBalance: Decimal {
        store.erpSummaryNetBalance(
            interval: selectedInterval,
            openingBalance: qatarClosingBalance,
            totalMoneyIn: totalMoneyIn,
            totalMoneyOut: totalMoneyOut
        )
    }

    private var convertedLoanMovement: Decimal {
        store.loanNetMovements(in: selectedInterval).reduce(Decimal.zero) { result, movement in
            guard let rate = ERPAccountingEngine.rate(from: movement.currencyCode, to: store.currencyCode) else { return result }
            return result + ERPAccountingEngine.round(movement.netAmount * rate)
        }
    }

    private var activityChart: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Activity")
                .font(.system(.headline, design: .rounded))
                .frame(maxWidth: .infinity, alignment: .leading)

            if buckets.allSatisfy({ $0.income == 0 && $0.expense == 0 }) {
                EmptyLedgerView(
                    title: "Nothing to chart",
                    message: "Transactions in this period will appear here."
                )
            } else {
                DeveloperActivityChart(
                    points: buckets.map {
                        DeveloperChartPoint(
                            id: $0.id,
                            label: $0.label,
                            income: $0.income,
                            expense: $0.expense
                        )
                    }
                )
            }
        }
        .padding(16)
        .background(NLStyle.glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .developerSurface()
    }

    private var categoryBreakdown: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Spending by category")
                .font(.system(.headline, design: .rounded))

            if categoryTotals.isEmpty {
                Text("No expenses in this period.")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            } else {
                ForEach(Array(categoryTotals.prefix(effectiveCategoryLimit))) { item in
                    NavigationLink {
                        CategoryTransactionsView(
                            category: item.name,
                            interval: selectedInterval
                        )
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: AppTheme.categoryIcon(item.name))
                                .font(.system(.caption, design: .rounded).bold())
                                .foregroundStyle(NLStyle.categoryTint(item.name))
                                .frame(width: 34, height: 34)
                                .background(NLStyle.categoryTint(item.name).opacity(0.12), in: Circle())
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(item.name)
                                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                    Spacer()
                                    Text(DisplayFormat.currency(item.amount, code: store.currencyCode))
                                        .font(.system(.subheadline, design: .rounded).bold())
                                }
                                if !devEnabled || devShowCategoryProgress {
                                    ProgressView(value: categoryRatio(item.amount))
                                        .tint(NLStyle.categoryTint(item.name))
                                }
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(.caption, design: .rounded).bold())
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Divider()
                HStack {
                    Text("Total Expenses").font(.system(.headline, design: .rounded))
                    Spacer()
                    Text(DisplayFormat.currency(totals.expense, code: store.currencyCode))
                        .font(.system(.headline, design: .rounded))
                }
            }
        }
        .padding(16)
        .background(NLStyle.glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .developerSurface()
    }

    private var effectiveReportBlockSpacing: CGFloat {
        guard devEnabled else { return 18 }
        switch DeveloperDensity(rawValue: devDensity) ?? .standard {
        case .compact: return CGFloat(min(devReportBlockSpacing, 12))
        case .standard: return CGFloat(devReportBlockSpacing)
        case .spacious: return CGFloat(max(devReportBlockSpacing, 24))
        }
    }

    private var effectiveReportPagePadding: CGFloat {
        guard devEnabled else { return 16 }
        switch DeveloperDensity(rawValue: devDensity) ?? .standard {
        case .compact: return CGFloat(min(devReportPagePadding, 12))
        case .standard: return CGFloat(devReportPagePadding)
        case .spacious: return CGFloat(max(devReportPagePadding, 20))
        }
    }

    private var effectiveCategoryLimit: Int {
        devEnabled ? max(1, min(50, devCategoryLimit)) : 50
    }

    private var orderedReportTransactions: [LedgerTransaction] {
        let newestFirst = !devEnabled || devTransactionOrder == DeveloperTransactionOrder.newest.rawValue
        return selectedTransactions.sorted { newestFirst ? ($0.date > $1.date) : ($0.date < $1.date) }
    }

    private var selectedInterval: DateInterval {
        let calendar = Calendar.current
        if selectedPeriod == .custom {
            let first = Date(timeIntervalSince1970: storedCustomStart)
            let second = Date(timeIntervalSince1970: storedCustomEnd)
            let start = calendar.startOfDay(for: min(first, second))
            let endDay = calendar.startOfDay(for: max(first, second))
            return DateInterval(
                start: start,
                end: calendar.date(byAdding: .day, value: 1, to: endDay) ?? endDay
            )
        }
        let component: Calendar.Component = selectedPeriod == .day ? .day : (selectedPeriod == .month ? .month : .year)
        return calendar.dateInterval(of: component, for: anchorDate)
            ?? DateInterval(start: anchorDate, duration: 1)
    }

    private var selectedTransactions: [LedgerTransaction] { memo.value("selectedTransactions|\(searchText)|\(cachedExpenseTransactions.count)", key: memoKey) { makeSelectedTransactions() } }

    private func makeSelectedTransactions() -> [LedgerTransaction] {
        if kind == .expenses { return cachedExpenseTransactions }
        return store.transactions.filter {
            guard selectedInterval.contains($0.date) else { return false }
            let kindMatches: Bool
            switch kind {
            case .summary, .categories:
                kindMatches = store.convertedReportIncomeAmount($0) != nil ||
                    store.convertedReportExpenseAmount($0) != nil
            case .income:
                kindMatches = store.convertedReportIncomeAmount($0) != nil
            case .expenses:
                kindMatches = store.convertedReportExpenseAmount($0) != nil
            case .loans:
                kindMatches = $0.type == .transfer &&
                    store.account(withID: $0.accountID)?.currencyCode == store.currencyCode &&
                    store.account(withID: $0.destinationAccountID)?.group == .payments
            }
            guard kindMatches, !searchText.isEmpty else { return kindMatches }
            return $0.category.localizedCaseInsensitiveContains(searchText) ||
                ($0.vendor?.localizedCaseInsensitiveContains(searchText) ?? false) ||
                $0.details.localizedCaseInsensitiveContains(searchText) ||
                NSDecimalNumber(decimal: $0.amount).stringValue.contains(searchText)
        }
    }

    private func refreshExpenseCache() {
        guard kind == .expenses else { return }
        let interval = selectedInterval
        let query = searchText
        cachedExpenseTransactions = store.transactions.filter {
            guard interval.contains($0.date),
                  store.convertedReportExpenseAmount($0) != nil else { return false }
            guard !query.isEmpty else { return true }
            return $0.category.localizedCaseInsensitiveContains(query) ||
                ($0.vendor?.localizedCaseInsensitiveContains(query) ?? false) ||
                $0.details.localizedCaseInsensitiveContains(query) ||
                NSDecimalNumber(decimal: $0.amount).stringValue.contains(query)
        }
    }

    private var totals: LedgerTotals {
        store.totals(in: selectedInterval)
    }

    private var periodTitle: String {
        switch selectedPeriod {
        case .day: return DisplayFormat.day.string(from: anchorDate)
        case .month: return DisplayFormat.monthYear.string(from: anchorDate)
        case .year: return DisplayFormat.year.string(from: anchorDate)
        case .custom:
            return "\(DisplayFormat.day.string(from: selectedInterval.start)) – \(DisplayFormat.day.string(from: selectedInterval.end.addingTimeInterval(-1)))"
        }
    }

    private var isCurrentPeriod: Bool {
        let calendar = Calendar.current
        if selectedPeriod == .day {
            return calendar.isDateInToday(anchorDate)
        }
        if selectedPeriod == .month {
            return calendar.isDate(anchorDate, equalTo: Date(), toGranularity: .month)
        }
        if selectedPeriod == .custom { return true }
        return calendar.isDate(anchorDate, equalTo: Date(), toGranularity: .year)
    }

    private var buckets: [ReportBucket] { memo.value("buckets|\(storedPeriod)|\(searchText)", key: memoKey) { makeBuckets() } }

    private func makeBuckets() -> [ReportBucket] {
        let calendar = Calendar.current
        if selectedPeriod == .day {
            return makeHourlyBuckets()
        }
        if selectedPeriod == .month || selectedPeriod == .custom {
            if selectedPeriod == .custom {
                let grouped = Dictionary(grouping: selectedTransactions) {
                    calendar.startOfDay(for: $0.date)
                }
                return grouped.keys.sorted().map { date in
                    makeBucket(
                        id: "custom-\(date.timeIntervalSince1970)",
                        label: DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .none),
                        items: grouped[date, default: []]
                    )
                }
            }
            let days = calendar.range(of: .day, in: .month, for: anchorDate) ?? 1..<2
            return days.map { day in
                let items = selectedTransactions.filter {
                    calendar.component(.day, from: $0.date) == day
                }
                return makeBucket(id: "day-\(day)", label: "\(day)", items: items)
            }
        }

        let monthSymbols = calendar.shortMonthSymbols
        return (1...12).map { month in
            let items = selectedTransactions.filter {
                calendar.component(.month, from: $0.date) == month
            }
            return makeBucket(
                id: "month-\(month)",
                label: String(monthSymbols[month - 1].prefix(3)),
                items: items
            )
        }
    }

    private var categoryTotals: [CategoryTotal] { memo.value("categoryTotals|\(searchText)", key: memoKey) { makeCategoryTotals() } }

    private func makeCategoryTotals() -> [CategoryTotal] {
        let expenses = selectedTransactions.filter { $0.type == .expense }
        let grouped = Dictionary(grouping: expenses, by: \.category)
        return grouped.map { category, items in
            CategoryTotal(
                id: category,
                name: category,
                amount: items.reduce(Decimal.zero) {
                    $0 + (store.convertedReportExpenseAmount($1) ?? 0)
                }
            )
        }
        .sorted { $0.amount > $1.amount }
    }

    private func makeBucket(id: String, label: String, items: [LedgerTransaction]) -> ReportBucket {
        let income = items.filter(store.isReportIncome).reduce(Decimal.zero) {
            $0 + (store.convertedReportIncomeAmount($1) ?? 0)
        }
        let expense = items.filter { $0.type == .expense }.reduce(Decimal.zero) {
            $0 + (store.convertedReportExpenseAmount($1) ?? 0)
        }
        return ReportBucket(
            id: id,
            label: label,
            income: NSDecimalNumber(decimal: income).doubleValue,
            expense: NSDecimalNumber(decimal: expense).doubleValue
        )
    }

    private func categoryRatio(_ amount: Decimal) -> Double {
        guard totals.expense > 0 else { return 0 }
        return NSDecimalNumber(decimal: amount / totals.expense).doubleValue
    }

    private func movePeriod(_ direction: Int) {
        guard selectedPeriod != .custom, !(direction > 0 && isCurrentPeriod) else { return }
        let component: Calendar.Component = selectedPeriod == .day ? .day : (selectedPeriod == .month ? .month : .year)
        anchorDate = Calendar.current.date(byAdding: component, value: direction, to: anchorDate) ?? anchorDate
    }

    private func makeHourlyBuckets() -> [ReportBucket] {
        let calendar = Calendar.current
        return stride(from: 0, to: 24, by: 3).map { hour in
            let items = selectedTransactions.filter {
                let value = calendar.component(.hour, from: $0.date)
                return value >= hour && value < hour + 3
            }
            return makeBucket(id: "hour-\(hour)", label: String(format: "%02d:00", hour), items: items)
        }
    }

    private var selectedPeriod: ReportPeriod {
        ReportPeriod(rawValue: storedPeriod) ?? .month
    }
}

private struct ReportTotalCard: View {
    let title: String
    let value: Decimal
    let currencyCode: String
    let icon: String
    let color: Color
    var compact = false
    var secondaryText: String? = nil
    @DevSetting(DeveloperLabKey.enabled) private var devEnabled = true
    @DevSetting(DeveloperLabKey.cardCornerRadius) private var devCornerRadius = 20.0

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(compact ? .body : .title3)
                .foregroundStyle(color)
                .frame(width: compact ? 35 : 42, height: compact ? 35 : 42)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                Text(DisplayFormat.currency(value, code: currencyCode))
                    .font(compact ? .subheadline.bold() : .title3.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if let secondaryText {
                    Text(secondaryText)
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(compact ? 13 : 16)
        .frame(maxWidth: .infinity)
        .background(NLStyle.glass, in: RoundedRectangle(cornerRadius: devEnabled ? CGFloat(devCornerRadius) : 19, style: .continuous))
        .developerSurface()
    }
}

private struct FinanceSummaryBalanceCard: View {
    let title: String
    let value: Decimal
    let currencyCode: String
    let accountCount: Int
    let timingLabel: String

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: "wallet.pass.fill")
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(
                    LinearGradient(
                        colors: [AppTheme.Solid.purple, AppTheme.Solid.blue],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(DisplayFormat.currency(value, code: currencyCode))
                    .font(.system(.title3, design: .rounded).bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                HStack(spacing: 5) {
                    Label(timingLabel, systemImage: "calendar")
                    Text("·")
                    Text("\(accountCount) account\(accountCount == 1 ? "" : "s")")
                }
                .font(.system(.caption2, design: .rounded).weight(.semibold))
                .foregroundStyle(NLStyle.tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [NLStyle.glass, AppTheme.purple.opacity(0.16)],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: RoundedRectangle(cornerRadius: 19, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .stroke(AppTheme.purple, lineWidth: 1.2)
        }
    }
}

private struct SummaryConnectorLines: View {
    var body: some View {
        GeometryReader { proxy in
            let center = proxy.size.width / 2
            let splitY = proxy.size.height * 0.42
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: center - 2, y: 0))
                    path.addLine(to: CGPoint(x: center - 2, y: splitY))
                    path.addLine(to: CGPoint(x: proxy.size.width * 0.24, y: splitY))
                    path.addLine(to: CGPoint(x: proxy.size.width * 0.24, y: proxy.size.height))
                }
                .stroke(AppTheme.green, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))

                Path { path in
                    path.move(to: CGPoint(x: center + 2, y: 0))
                    path.addLine(to: CGPoint(x: center + 2, y: splitY))
                    path.addLine(to: CGPoint(x: proxy.size.width * 0.76, y: splitY))
                    path.addLine(to: CGPoint(x: proxy.size.width * 0.76, y: proxy.size.height))
                }
                .stroke(AppTheme.red, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

private struct QatarClosingBalanceEditor: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @Binding private var storedAccountIDs: String
    @State private var selectedIDs: Set<UUID>

    init(storedAccountIDs: Binding<String>) {
        _storedAccountIDs = storedAccountIDs
        _selectedIDs = State(initialValue: Set(ClosingBalanceAccountStorage.decode(storedAccountIDs.wrappedValue)))
    }

    private var qatarAccounts: [LedgerAccount] {
        store.activeAccounts.filter { $0.group == .qatar }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        NLForm {
            Section {
                HStack {
                    Button("Select All") { selectedIDs = Set(qatarAccounts.map(\.id)) }
                    Spacer()
                    Button("Deselect All") { selectedIDs.removeAll() }
                }
                ForEach(qatarAccounts) { account in
                    Button { toggle(account.id) } label: {
                        HStack(spacing: 12) {
                            Label(account.name, systemImage: account.icon)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("QAR")
                                .font(.system(.caption, design: .rounded).weight(.semibold))
                                .foregroundStyle(.secondary)
                            Image(systemName: selectedIDs.contains(account.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selectedIDs.contains(account.id) ? NLStyle.tint : .secondary)
                        }
                    }
                }
            } header: {
                Text("Qatar Accounts (\(selectedIDs.count) Selected)")
            } footer: {
                Text("The card uses the report’s starting date and totals these accounts immediately before that period begins. It is included in Net Balance and does not modify any transaction.")
            }
        }
        .navigationTitle("Opening Balance Card")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    let valid = Set(qatarAccounts.map(\.id))
                    storedAccountIDs = ClosingBalanceAccountStorage.encode(
                        Array(selectedIDs.intersection(valid)).sorted { $0.uuidString < $1.uuidString }
                    )
                    dismiss()
                }
            }
        }
    }

    private func toggle(_ id: UUID) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
    }
}

private struct FinanceSummaryCardEditor: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("FinanceSummaryCustomCardsV1") private var storedCards = "[]"
    @State private var card: FinanceSummaryCustomCard
    let reportPeriodEnd: Date

    init(card: FinanceSummaryCustomCard, reportPeriodEnd: Date) {
        _card = State(initialValue: card)
        self.reportPeriodEnd = reportPeriodEnd
    }

    private var currencies: [String] {
        Array(Set(store.activeAccounts.map { $0.currencyCode.uppercased() })).sorted()
    }

    private var availableAccounts: [LedgerAccount] {
        store.activeAccounts.filter {
            $0.currencyCode.caseInsensitiveCompare(card.currencyCode) == .orderedSame
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var selectedIDs: Set<UUID> {
        Set(card.accountIDs)
    }

    private var balanceMode: FinanceSummaryBalanceMode {
        FinanceSummaryBalanceMode(rawValue: card.balanceMode ?? "") ?? .current
    }

    private var previewCutoff: Date? {
        switch balanceMode {
        case .current:
            return nil
        case .closingDate:
            let date = card.balanceDate ?? Date()
            return Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: date))
        case .reportPeriodEnd:
            return reportPeriodEnd
        }
    }

    private var previewBalance: Decimal {
        store.combinedBalance(
            for: availableAccounts.filter { selectedIDs.contains($0.id) },
            before: previewCutoff
        )
    }

    var body: some View {
        NLForm {
            Section("Card") {
                TextField("Card title", text: $card.title)
                    .textInputAutocapitalization(.words)
                Picker("Currency", selection: $card.currencyCode) {
                    ForEach(currencies, id: \.self) { currency in
                        Text(currency).tag(currency)
                    }
                }
                .onChange(of: card.currencyCode) { _ in
                    let validIDs = Set(availableAccounts.map(\.id))
                    card.accountIDs.removeAll { !validIDs.contains($0) }
                }
            }

            Section {
                HStack {
                    Button("Select All") {
                        card.accountIDs = availableAccounts.map(\.id)
                    }
                    Spacer()
                    Button("Deselect All") {
                        card.accountIDs.removeAll()
                    }
                }

                ForEach(availableAccounts) { account in
                    Button {
                        toggle(account.id)
                    } label: {
                        HStack {
                            Label(account.name, systemImage: account.icon)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(DisplayFormat.currency(store.balance(for: account), code: account.currencyCode))
                                .font(.system(.caption, design: .rounded).bold())
                                .foregroundStyle(.secondary)
                            Image(systemName: selectedIDs.contains(account.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selectedIDs.contains(account.id) ? NLStyle.tint : .secondary)
                        }
                    }
                }
            } header: {
                Text("Accounts (\(card.accountIDs.count) Selected)")
            } footer: {
                Text("Only accounts using the selected currency can be combined on one card.")
            }


            Section {
                Picker("Balance At", selection: Binding(
                    get: { balanceMode },
                    set: { mode in
                        card.balanceMode = mode.rawValue
                        if mode == .closingDate, card.balanceDate == nil {
                            card.balanceDate = Date()
                        }
                    }
                )) {
                    ForEach(FinanceSummaryBalanceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if balanceMode == .closingDate {
                    DatePicker(
                        "Closing Date",
                        selection: Binding(
                            get: { card.balanceDate ?? Date() },
                            set: { card.balanceDate = $0 }
                        ),
                        in: ...Date(),
                        displayedComponents: .date
                    )
                } else if balanceMode == .reportPeriodEnd {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Follows the selected Financial Summary period", systemImage: "calendar.badge.clock")
                        Text("Closing: \((Calendar.current.date(byAdding: .day, value: -1, to: reportPeriodEnd) ?? reportPeriodEnd).formatted(date: .abbreviated, time: .omitted))")
                    }
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                }
            } header: {
                Text("Balance Date or Period")
            } footer: {
                Text("Closing Date includes every transaction recorded through the end of that day.")
            }

            Section("Preview") {
                LabeledContent(
                    card.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "Selected Account Balance"
                        : card.title,
                    value: DisplayFormat.currency(previewBalance, code: card.currencyCode)
                )
            }
        }
        .navigationTitle("Account Balance Card")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    save()
                    dismiss()
                }
                .disabled(card.accountIDs.isEmpty)
            }
        }
        .onAppear {
            if card.balanceMode == nil {
                card.balanceMode = FinanceSummaryBalanceMode.current.rawValue
            }
            if !currencies.contains(card.currencyCode.uppercased()), let first = currencies.first {
                card.currencyCode = first
            }
        }
    }

    private func toggle(_ id: UUID) {
        if let index = card.accountIDs.firstIndex(of: id) {
            card.accountIDs.remove(at: index)
        } else {
            card.accountIDs.append(id)
        }
    }

    private func save() {
        var cards = FinanceSummaryCardStorage.decode(storedCards)
        card.title = card.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index = cards.firstIndex(where: { $0.id == card.id }) {
            cards[index] = card
        } else {
            cards.append(card)
        }
        storedCards = FinanceSummaryCardStorage.encode(cards)
    }
}

private struct ChartLegend: View {
    let color: Color
    let title: String

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).font(.system(.caption2, design: .rounded)).foregroundStyle(.secondary)
        }
    }
}

private struct ComparisonTransactionsView: View {
    @EnvironmentObject private var store: LedgerStore
    @State private var selectedTransaction: LedgerTransaction?
    let interval: DateInterval

    var body: some View {
        NLList {
            Section("Income") { rows(for: .income) }
            Section("Expenses") { rows(for: .expense) }
        }
        .navigationTitle("Compared Transactions")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedTransaction) { transaction in
            TransactionSnapshotView(transaction: transaction)
                .environmentObject(store)
        }
    }

    @ViewBuilder private func rows(for type: TransactionType) -> some View {
        let items = transactions.filter { type == .income ? store.isReportIncome($0) : $0.type == type }
        if items.isEmpty {
            Text("No \(type.title.lowercased()) transactions.").foregroundStyle(.secondary)
        } else {
            ForEach(items) { transaction in
                Button {
                    selectedTransaction = transaction
                } label: {
                    TransactionRow(
                        transaction: transaction,
                        accountID: type == .income ? store.reportIncomeAccountID(transaction) : nil
                    )
                }
                .buttonStyle(.plain)
                .transactionSwipeActions(transaction)
            }
            LabeledContent("Total", value: DisplayFormat.currency(items.reduce(0) {
                $0 + (type == .income
                    ? (store.convertedReportIncomeAmount($1) ?? 0)
                    : (store.convertedReportExpenseAmount($1) ?? 0))
            }, code: store.currencyCode))
        }
    }

    private var transactions: [LedgerTransaction] {
        store.transactions.filter {
            guard interval.contains($0.date) else { return false }
            if store.isReportIncome($0) {
                return store.convertedReportIncomeAmount($0) != nil
            }
            return store.convertedReportExpenseAmount($0) != nil
        }.sorted { $0.date > $1.date }
    }
}

private struct AccountReportTransactionsView: View {
    @EnvironmentObject private var store: LedgerStore
    let interval: DateInterval
    let accountIDs: Set<UUID>
    let type: TransactionType
    @State private var selectedTransaction: LedgerTransaction?

    var body: some View {
        NLList {
            ForEach(transactions) { transaction in
                Button { selectedTransaction = transaction } label: {
                    TransactionRow(
                        transaction: transaction,
                        accountID: type == .income ? store.reportIncomeAccountID(transaction) : nil
                    )
                }
                .buttonStyle(.plain)
                .transactionSwipeActions(transaction)
            }
            Section {
                LabeledContent("\(type.title) Total", value: formatted(total))
                LabeledContent("Transactions", value: "\(transactions.count)")
            }
        }
        .navigationTitle("Account Transactions")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedTransaction) {
            TransactionSnapshotView(transaction: $0).environmentObject(store)
        }
    }
    private var transactions: [LedgerTransaction] {
        store.transactions.filter {
            guard interval.contains($0.date) else { return false }
            if type == .income {
                return store.isReportIncome($0) &&
                    accountIDs.contains(store.reportIncomeAccountID($0) ?? LedgerAccount.legacyMainID) &&
                    store.convertedReportIncomeAmount($0) != nil
            }
            return accountIDs.contains($0.accountID ?? LedgerAccount.legacyMainID) &&
                store.convertedReportExpenseAmount($0) != nil
        }.sorted { $0.date > $1.date }
    }
    private var total: Decimal {
        transactions.reduce(0) {
            $0 + (type == .income
                ? (store.convertedReportIncomeAmount($1) ?? 0)
                : (store.convertedReportExpenseAmount($1) ?? 0))
        }
    }
    private func formatted(_ amount: Decimal) -> String {
        DisplayFormat.currency(amount, code: store.currencyCode)
    }
}

private enum LoanMovementKind {
    case increased, paid
}

private struct LoanTransactionsView: View {
    @EnvironmentObject private var store: LedgerStore
    let interval: DateInterval
    let currency: String
    let movement: LoanMovementKind
    @State private var selectedTransaction: LedgerTransaction?

    var body: some View {
        NLList {
            ForEach(transactions) { transaction in
                Button { selectedTransaction = transaction } label: {
                    TransactionRow(transaction: transaction)
                }
                .buttonStyle(.plain)
                .transactionSwipeActions(transaction)
            }
            LabeledContent("Total", value: DisplayFormat.currency(total, code: currency))
        }
        .navigationTitle(movement == .increased ? "Loan Increased" : "Loan Decreased / Paid")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedTransaction) {
            TransactionSnapshotView(transaction: $0).environmentObject(store)
        }
    }
    private var loanIDs: Set<UUID> {
        Set(store.accounts.filter {
            ($0.group == .payments || $0.nature == .loan) && $0.currencyCode == currency
        }.map(\.id))
    }
    private var transactions: [LedgerTransaction] {
        store.transactions.filter {
            guard interval.contains($0.date) else { return false }
            switch movement {
            case .increased:
                return ($0.type == .expense || $0.type == .transfer) &&
                    loanIDs.contains($0.accountID ?? LedgerAccount.legacyMainID)
            case .paid:
                return $0.type == .transfer && loanIDs.contains($0.destinationAccountID ?? LedgerAccount.legacyMainID)
            }
        }.sorted { $0.date > $1.date }
    }
    private var total: Decimal {
        transactions.reduce(0) {
            $0 + (movement == .paid ? ($1.destinationAmount ?? $1.amount) : $1.amount)
        }
    }
}

private struct AccountNatureReportView: View {
    @EnvironmentObject private var store: LedgerStore
    @State private var start = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @State private var end = Date()

    var body: some View {
        NLList {
            Section("Custom Dates") {
                DatePicker("From", selection: $start, displayedComponents: .date)
                DatePicker("To", selection: $end, in: start..., displayedComponents: .date)
            }
            ForEach(natures, id: \.self) { nature in
                Section(nature.title) {
                    NavigationLink {
                        NatureTransactionsView(nature: nature, interval: interval, type: .income)
                    } label: {
                        metric("Income", type: .income, nature: nature)
                    }
                    NavigationLink {
                        NatureTransactionsView(nature: nature, interval: interval, type: .expense)
                    } label: {
                        metric("Recorded Expenses", type: .expense, nature: nature)
                    }
                    ForEach(currencyBalances(nature)) { item in
                        LabeledContent("\(item.currency) account balance",
                                       value: DisplayFormat.currency(item.amount, code: item.currency))
                    }
                }
            }
        }
        .navigationTitle("Account Nature Report")
        .navigationBarTitleDisplayMode(.inline)
    }
    private var interval: DateInterval {
        let startDay = Calendar.current.startOfDay(for: start)
        let endDay = Calendar.current.startOfDay(for: end)
        let endExclusive = Calendar.current.date(byAdding: .day, value: 1, to: endDay) ?? endDay
        return DateInterval(start: startDay, end: endExclusive)
    }
    private var natures: [AccountNature] {
        let values = Set(store.accounts.map(effectiveNature))
        return AccountNature.allCases.filter { $0 != .unassigned && values.contains($0) }
    }
    private func effectiveNature(_ account: LedgerAccount) -> AccountNature {
        if account.nature == .fixedAsset { return .fixedAsset }
        if account.nature == .fixedLiability { return .fixedLiability }
        if account.group == .payments { return .loan }
        if account.group == .assets { return .asset }
        return account.nature ?? .unassigned
    }
    private func accounts(_ nature: AccountNature) -> [LedgerAccount] {
        store.accounts.filter { effectiveNature($0) == nature }
    }
    private func metric(_ title: String, type: TransactionType, nature: AccountNature) -> some View {
        let ids = Set(accounts(nature).map(\.id))
        let items = store.transactions.filter {
            guard interval.contains($0.date) else { return false }
            if type == .income {
                return store.isReportIncome($0) &&
                    ids.contains(store.reportIncomeAccountID($0) ?? LedgerAccount.legacyMainID)
            }
            return $0.type == type && ids.contains($0.accountID ?? LedgerAccount.legacyMainID)
        }
        return HStack {
            VStack(alignment: .leading) {
                Text(title)
                Text("\(items.count) transactions").font(.system(.caption, design: .rounded)).foregroundStyle(.secondary)
            }
            Spacer()
            Text(currencySummary(items))
                .font(.system(.caption, design: .rounded).bold())
                .foregroundStyle(type == .income ? AppTheme.green : AppTheme.red)
        }
    }
    private func currencySummary(_ items: [LedgerTransaction]) -> String {
        Dictionary(grouping: items) {
            let id = store.isReportIncome($0) ? store.reportIncomeAccountID($0) : $0.accountID
            return store.account(withID: id)?.currencyCode ?? store.currencyCode
        }
            .map { code, values in
                DisplayFormat.currency(values.reduce(0) {
                    $0 + (store.isReportIncome($1) ? store.reportIncomeAmount($1) : $1.amount)
                }, code: code)
            }.sorted().joined(separator: " · ")
    }
    private func currencyBalances(_ nature: AccountNature) -> [NatureCurrencyBalance] {
        Dictionary(grouping: accounts(nature), by: \.currencyCode).map { code, accounts in
            NatureCurrencyBalance(currency: code, amount: accounts.reduce(0) { $0 + store.balance(for: $1) })
        }.sorted { $0.currency < $1.currency }
    }
}

private struct NatureTransactionsView: View {
    @EnvironmentObject private var store: LedgerStore
    let nature: AccountNature
    let interval: DateInterval
    let type: TransactionType
    @State private var selectedTransaction: LedgerTransaction?
    var body: some View {
        NLList {
            ForEach(transactions) { item in
                Button { selectedTransaction = item } label: {
                    TransactionRow(
                        transaction: item,
                        accountID: type == .income ? store.reportIncomeAccountID(item) : nil
                    )
                }
                .buttonStyle(.plain)
                .transactionSwipeActions(item)
            }
        }
        .navigationTitle("\(nature.title) \(type.title)")
        .sheet(item: $selectedTransaction) {
            TransactionSnapshotView(transaction: $0).environmentObject(store)
        }
    }
    private var accountIDs: Set<UUID> {
        Set(store.accounts.filter {
            if $0.group == .payments { return nature == .loan }
            if $0.group == .assets { return nature == .asset }
            return $0.nature == nature
        }.map(\.id))
    }
    private var transactions: [LedgerTransaction] {
        store.transactions.filter {
            guard interval.contains($0.date) else { return false }
            if type == .income {
                return store.isReportIncome($0) &&
                    accountIDs.contains(store.reportIncomeAccountID($0) ?? LedgerAccount.legacyMainID)
            }
            return $0.type == type && accountIDs.contains($0.accountID ?? LedgerAccount.legacyMainID)
        }.sorted { $0.date > $1.date }
    }
}

private struct BalanceReconciliationReportView: View {
    @EnvironmentObject private var store: LedgerStore
    var body: some View {
        NLList {
            ForEach(store.activeAccounts) { account in
                Section(account.name) {
                    LabeledContent("Books balance",
                                   value: DisplayFormat.currency(store.balance(for: account), code: account.currencyCode))
                    if let reported = latestReportedBalance(account) {
                        LabeledContent(reported.label,
                                       value: DisplayFormat.currency(reported.amount, code: reported.currency))
                        LabeledContent("Difference",
                                       value: DisplayFormat.currency(reported.amount - store.balance(for: account), code: reported.currency))
                        Label(
                            reported.amount == store.balance(for: account) ? "Matched" : "Difference found",
                            systemImage: reported.amount == store.balance(for: account)
                                ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(reported.amount == store.balance(for: account) ? AppTheme.green : AppTheme.orange)
                        Text("From \(reported.date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.system(.caption, design: .rounded)).foregroundStyle(.secondary)
                    } else {
                        Text("No balance or available-limit value was found in this account’s imported messages.")
                            .font(.system(.caption, design: .rounded)).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Books vs Messages Balance")
        .navigationBarTitleDisplayMode(.inline)
    }
    private func latestReportedBalance(_ account: LedgerAccount) -> (label: String, amount: Decimal, currency: String, date: Date)? {
        let candidates = store.transactions.filter { $0.accountID == account.id && !$0.details.isEmpty }
            .sorted { $0.date > $1.date }
        let patterns = [
            ("Card Available Balance", #"(?i)Card\s+Available\s+Balance:\s*([A-Z]{3})\s*([\d,]+(?:\.\d{1,2})?)"#),
            ("Available Limit", #"(?i)Available\s+Limit:\s*([A-Z]{3})\s*([\d,]+(?:\.\d{1,2})?)"#),
            ("Message Balance", #"(?i)(?:Current\s+)?Balance:\s*([A-Z]{3})\s*([\d,]+(?:\.\d{1,2})?)"#)
        ]
        for transaction in candidates {
            for (label, pattern) in patterns {
                guard let regex = try? NSRegularExpression(pattern: pattern),
                      let match = regex.firstMatch(in: transaction.details, range: NSRange(transaction.details.startIndex..., in: transaction.details)),
                      let currencyRange = Range(match.range(at: 1), in: transaction.details),
                      let amountRange = Range(match.range(at: 2), in: transaction.details),
                      let amount = Decimal(string: String(transaction.details[amountRange]).replacingOccurrences(of: ",", with: ""))
                else { continue }
                return (label, amount, String(transaction.details[currencyRange]), transaction.date)
            }
        }
        return nil
    }
}

private struct LoanSummaryComparisonView: View {
    @EnvironmentObject private var store: LedgerStore
    @AppStorage("LoanSummaryUseAccountingPeriod") private var useAccountingPeriod = true
    @AppStorage("LoanSummaryCustomStart") private var storedStart = 0.0
    @AppStorage("LoanSummaryCustomEnd") private var storedEnd = 0.0
    @State private var initialized = false

    var body: some View {
        NLList {
            Section("Comparison Period") {
                Toggle("Use Accounting Period by Default", isOn: $useAccountingPeriod)
                    .onChange(of: useAccountingPeriod) { enabled in
                        if enabled {
                            applyCurrentAccountingPeriod()
                        }
                    }

                DatePicker("From", selection: startBinding, displayedComponents: .date)
                DatePicker(
                    "To",
                    selection: endBinding,
                    in: Date(timeIntervalSince1970: storedStart)...,
                    displayedComponents: .date
                )

                Button {
                    useAccountingPeriod = true
                    applyCurrentAccountingPeriod()
                } label: {
                    Label(
                        "Apply Current \(accountingPeriodLabel) Period",
                        systemImage: "calendar.badge.clock"
                    )
                }

                LabeledContent("Selected", value: periodTitle(currentInterval))
                LabeledContent("Previous", value: periodTitle(previousInterval))
            }

            Section {
                consolidatedRow(
                    title: periodTitle(currentInterval),
                    amount: consolidatedNetMovement(in: currentInterval)
                )
                consolidatedRow(
                    title: periodTitle(previousInterval),
                    amount: consolidatedNetMovement(in: previousInterval)
                )
                consolidatedRow(
                    title: "Change",
                    amount: consolidatedNetMovement(in: currentInterval) -
                        consolidatedNetMovement(in: previousInterval)
                )
            } header: {
                Text("Consolidated Net Movement — \(store.currencyCode.uppercased())")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Only this consolidated section is converted. Currency sections below remain in their original currencies.")
                    Text("Conversion uses the fixed report rates configured in Next Ledger.")
                    if !unsupportedCurrencies.isEmpty {
                        Text("No fixed conversion rate: \(unsupportedCurrencies.joined(separator: ", ")). These currencies remain visible below but are excluded from the consolidated total.")
                            .foregroundStyle(AppTheme.orange)
                    }
                }
            }

            ForEach(currencies, id: \.self) { currency in
                Section {
                    comparisonHeader
                    comparisonRow(
                        "Loan Increase",
                        current: loanIncrease(currency: currency, in: currentInterval),
                        previous: loanIncrease(currency: currency, in: previousInterval),
                        currency: currency
                    )
                    comparisonRow(
                        "Loan Payments",
                        current: loanPayments(currency: currency, in: currentInterval),
                        previous: loanPayments(currency: currency, in: previousInterval),
                        currency: currency
                    )
                    comparisonRow(
                        "Net Movement",
                        current: netMovement(currency: currency, in: currentInterval),
                        previous: netMovement(currency: currency, in: previousInterval),
                        currency: currency
                    )
                } header: {
                    HStack {
                        Text(currency)
                        Spacer()
                        Text("Original Currency")
                            .font(.system(.caption2, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Loan Summary Comparison")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !initialized else { return }
            initialized = true
            if useAccountingPeriod || storedStart <= 0 || storedEnd <= 0 {
                applyCurrentAccountingPeriod()
            }
        }

    }

    private var currentInterval: DateInterval {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date(timeIntervalSince1970: storedStart))
        let selectedEnd = calendar.startOfDay(for: Date(timeIntervalSince1970: storedEnd))
        let inclusiveEnd = max(start, selectedEnd)
        let end = calendar.date(byAdding: .day, value: 1, to: inclusiveEnd)!
        return DateInterval(start: start, end: end)
    }

    private var previousInterval: DateInterval {
        let calendar = Calendar.current
        let dayCount = max(
            1,
            calendar.dateComponents(
                [.day],
                from: currentInterval.start,
                to: currentInterval.end
            ).day ?? 1
        )
        let start = calendar.date(
            byAdding: .day,
            value: -dayCount,
            to: currentInterval.start
        ) ?? currentInterval.start.addingTimeInterval(-currentInterval.duration)
        return DateInterval(start: start, end: currentInterval.start)
    }

    private var startBinding: Binding<Date> {
        Binding(
            get: { Date(timeIntervalSince1970: storedStart) },
            set: { value in
                let start = Calendar.current.startOfDay(for: value)
                storedStart = start.timeIntervalSince1970
                if storedEnd < storedStart {
                    storedEnd = storedStart
                }
                useAccountingPeriod = false
            }
        )
    }

    private var endBinding: Binding<Date> {
        Binding(
            get: { Date(timeIntervalSince1970: storedEnd) },
            set: { value in
                storedEnd = Calendar.current.startOfDay(for: value).timeIntervalSince1970
                useAccountingPeriod = false
            }
        )
    }

    private func applyCurrentAccountingPeriod() {
        let interval = currentAccountingPeriod
        storedStart = interval.start.timeIntervalSince1970
        storedEnd = Calendar.current.date(
            byAdding: .day,
            value: -1,
            to: interval.end
        )!.timeIntervalSince1970
    }

    private var currentAccountingPeriod: DateInterval {
        BudgetCycle.interval(start: Date())
    }

    private var accountingPeriodLabel: String { "1st–Month End" }

    private var loanAccounts: [LedgerAccount] {
        store.accounts.filter {
            $0.group == .payments || $0.nature == .loan
        }
    }

    private var currencies: [String] {
        let values = Set(loanAccounts.map { $0.currencyCode.uppercased() })
        return values.isEmpty ? [store.currencyCode.uppercased()] : values.sorted()
    }

    private var unsupportedCurrencies: [String] {
        currencies.filter { conversionRate(from: $0) == nil }
    }

    private var comparisonHeader: some View {
        HStack(spacing: 8) {
            Text("Metric")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Selected")
                .frame(width: 92, alignment: .trailing)
            Text("Previous")
                .frame(width: 92, alignment: .trailing)
        }
        .font(.system(.caption2, design: .rounded).bold())
        .foregroundStyle(.secondary)
    }

    private func comparisonRow(
        _ title: String,
        current: Decimal,
        previous: Decimal,
        currency: String
    ) -> some View {
        let change = current - previous
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.subheadline, design: .rounded).weight(title == "Net Movement" ? .bold : .regular))
                Text("Change: \(DisplayFormat.currency(change, code: currency))")
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(change >= 0 ? AppTheme.green : AppTheme.red)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(DisplayFormat.currency(current, code: currency))
                .font(.system(.caption, design: .rounded).bold().monospacedDigit())
                .frame(width: 92, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.45)

            Text(DisplayFormat.currency(previous, code: currency))
                .font(.system(.caption, design: .rounded).bold().monospacedDigit())
                .frame(width: 92, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
        }
        .padding(.vertical, 2)
    }

    private func consolidatedRow(title: String, amount: Decimal) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(.subheadline, design: .rounded).weight(title == "Change" ? .bold : .regular))
            Spacer(minLength: 8)
            Text(DisplayFormat.currency(amount, code: store.currencyCode))
                .font(.system(.subheadline, design: .rounded).bold().monospacedDigit())
                .foregroundStyle(amount >= 0 ? AppTheme.green : AppTheme.red)
                .multilineTextAlignment(.trailing)
        }
    }

    private func loanIncrease(currency: String, in interval: DateInterval) -> Decimal {
        store.transactions.reduce(Decimal.zero) { total, transaction in
            guard interval.contains(transaction.date),
                  let source = store.account(withID: transaction.accountID),
                  source.currencyCode.caseInsensitiveCompare(currency) == .orderedSame else {
                return total
            }

            if source.group == .payments,
               transaction.type == .expense || transaction.type == .transfer {
                return total + paymentLoanIncreasePortion(transaction, sourceID: source.id)
            }

            if source.group != .payments,
               source.nature == .loan,
               transaction.type == .expense || transaction.type == .transfer {
                return total + transaction.amount
            }

            return total
        }
    }

    private func loanPayments(currency: String, in interval: DateInterval) -> Decimal {
        store.transactions.reduce(Decimal.zero) { total, transaction in
            guard interval.contains(transaction.date),
                  transaction.type == .transfer,
                  let destination = store.account(withID: transaction.destinationAccountID),
                  destination.currencyCode.caseInsensitiveCompare(currency) == .orderedSame else {
                return total
            }

            let destinationAmount = transaction.destinationAmount ?? transaction.amount

            if destination.group == .payments {
                return total + paymentLoanPaymentPortion(
                    transaction,
                    destinationID: destination.id,
                    destinationAmount: destinationAmount
                )
            }

            if destination.group != .payments, destination.nature == .loan {
                return total + destinationAmount
            }

            return total
        }
    }

    private func paymentLoanIncreasePortion(
        _ transaction: LedgerTransaction,
        sourceID: UUID
    ) -> Decimal {
        guard let after = store.runningBalance(
            for: transaction.id,
            accountID: sourceID
        ) else {
            return transaction.amount
        }

        let before = after + transaction.amount
        return max(Decimal.zero, transaction.amount - max(Decimal.zero, before))
    }

    private func paymentLoanPaymentPortion(
        _ transaction: LedgerTransaction,
        destinationID: UUID,
        destinationAmount: Decimal
    ) -> Decimal {
        guard let after = store.runningBalance(
            for: transaction.id,
            accountID: destinationID
        ) else {
            return destinationAmount
        }

        let before = after - destinationAmount
        return min(destinationAmount, max(Decimal.zero, -before))
    }

    private func netMovement(currency: String, in interval: DateInterval) -> Decimal {
        loanIncrease(currency: currency, in: interval) -
            loanPayments(currency: currency, in: interval)
    }

    private func consolidatedNetMovement(in interval: DateInterval) -> Decimal {
        currencies.reduce(Decimal.zero) { total, currency in
            guard let rate = conversionRate(from: currency) else { return total }
            return total + netMovement(currency: currency, in: interval) * rate
        }
    }

    private func conversionRate(from currency: String) -> Decimal? {
        if currency.caseInsensitiveCompare(store.currencyCode) == .orderedSame {
            return 1
        }
        return store.fixedReportConversionRate(
            from: currency,
            to: store.currencyCode
        )
    }

    private func periodTitle(_ interval: DateInterval) -> String {
        let end = Calendar.current.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        return "\(Self.periodFormatter.string(from: interval.start)) – \(Self.periodFormatter.string(from: end))"
    }

    private func ordinalDay(_ day: Int) -> String {
        let suffix: String
        switch day % 100 {
        case 11, 12, 13:
            suffix = "th"
        default:
            switch day % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(day)\(suffix)"
    }

    private static let periodFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd MMM yyyy"
        return formatter
    }()
}
