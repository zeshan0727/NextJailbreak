import SwiftUI
import UIKit

/// Fixed income and expenses for a month, and how the rest is shared out.
struct FixedBudgetDashboardView: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var browsedCycle = BudgetCycle.start(containing: Date())
    @State private var showPeriodEditor = false
    private var displayedCycle: Date { plan.reportPlanMonth(for: browsedCycle) }
    @State private var filter = 0 // 0 all, 1 limited, 2 ongoing
    @State private var addingKind: FixedPlanKind = .expense
    @State private var adding = false
    @State private var editing: FixedPlanItem?
    @State private var appliedNotice = false
    @State private var showPerformance = false

    @State private var built = NLMemo<BudgetPage>()

    /// Everything the page shows for one month, worked out once per change.
    private struct BudgetPage {
        let incomes: [FixedPlanItem]
        let shortExpenses: [FixedPlanItem]
        let longExpenses: [FixedPlanItem]
        let income: Decimal
        let expenses: Decimal
        let due: [UUID: [FixedPlanOccurrence]]
        let performance: BudgetPerformanceResult
        let forecast: Decimal
        let isEstimated: Bool
    }

    private var page: BudgetPage {
        let cycle = displayedCycle
        let today = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        let key = "\(store.revision)|\(cycle.timeIntervalSince1970)|\(today)|\(store.currencyCode)"
        return built.value(for: key) {
            let incomeDue = plan.occurrences(.income, for: cycle)
            let expenseDue = plan.occurrences(.expense, for: cycle)
            let expenseItems = plan.reportItems(.expense, for: cycle)
            let performance = store.performanceSnapshot(for: cycle)
            let projection = BudgetPerformanceEngine.projection(for: performance)
            return BudgetPage(
                incomes: plan.reportItems(.income, for: cycle),
                shortExpenses: expenseItems.filter { $0.durationCycles != nil },
                longExpenses: expenseItems.filter { $0.durationCycles == nil },
                income: incomeDue.reduce(Decimal.zero) { $0 + $1.item.amount },
                expenses: expenseDue.reduce(Decimal.zero) { $0 + $1.item.amount },
                due: Dictionary(grouping: incomeDue + expenseDue) { $0.item.id },
                performance: performance,
                forecast: projection.forecast,
                isEstimated: projection.isEstimated
            )
        }
    }

    private var plan: MonthlyFixedBudget { store.fixedBudget }
    private var income: Decimal { page.income }
    private var expenses: Decimal { page.expenses }
    private var available: Decimal { income - expenses }
    private var currency: String { store.currencyCode }
    private var incomes: [FixedPlanItem] { page.incomes }
    private var shortExpenses: [FixedPlanItem] { page.shortExpenses }
    private var longExpenses: [FixedPlanItem] { page.longExpenses }
    private var visibleExpenses: [FixedPlanItem] {
        switch filter {
        case 1: return shortExpenses
        case 2: return longExpenses
        default: return shortExpenses + longExpenses
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                heading
                monthPicker
                freeCard
                performancePreview
                NLSegmented(
                    options: [
                        (0, "All \(shortExpenses.count + longExpenses.count)"),
                        (1, "Short term \(shortExpenses.count)"),
                        (2, "Long term \(longExpenses.count)")
                    ],
                    selection: $filter
                )
                expenseCard
                incomeCard
                BudgetShareCard(plan: plan, cycle: displayedCycle, available: available) { updated in
                    store.saveFixedBudget(updated)
                    NLHaptics.success()
                    appliedNotice = true
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .nlPage()
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $adding) {
            NavigationStack {
                FixedPlanItemEditor(kind: addingKind, item: nil, currency: currency) { value in
                    save(value)
                }
            }
        }
        .sheet(item: $editing) { item in
            NavigationStack {
                FixedPlanItemEditor(kind: item.kind, item: item, currency: currency) { value in
                    save(value)
                }
            }
        }
        .alert("Budget Plan Saved", isPresented: $appliedNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Grocery, Fuel and Eat Out allocations were saved for \(plan.reportTitle(for: displayedCycle)).")
        }
        .fullScreenCover(isPresented: $showPerformance) {
            NavigationStack {
                BudgetPerformanceReportView(initialCycle: displayedCycle)
                    .environmentObject(store)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button {
                                showPerformance = false
                            } label: {
                                Label("Budget", systemImage: "chevron.left")
                            }
                        }
                    }
            }
        }
        .sheet(isPresented: $showPeriodEditor) {
            BudgetPeriodEditor(plan: plan, cycle: browsedCycle) { selected in
                var updated = store.fixedBudget
                updated.customPeriod = selected
                store.saveFixedBudget(updated)
            }
        }
    }

    private var heading: some View {
        HStack(spacing: 8) {
            Text("Budget").font(NLStyle.font(30, .bold))
            Spacer()
            Button { showPerformance = true } label: { NLCircleIcon(systemName: "chart.bar.fill") }
                .accessibilityLabel("Budget performance, actual and forecast")
            Menu {
                Button { add(.expense) } label: { Label("Fixed expense", systemImage: "arrow.up.right") }
                Button { add(.income) } label: { Label("Fixed income", systemImage: "arrow.down.left") }
            } label: {
                NLCircleIcon(systemName: "plus")
            }
            .accessibilityLabel("Add fixed income or expense")
        }
        .buttonStyle(NLPressStyle())
        .padding(.leading, 4)
    }

    private func add(_ kind: FixedPlanKind) {
        addingKind = kind
        adding = true
    }

    private var monthPicker: some View {
        HStack {
            if plan.customPeriod == nil { monthButton("chevron.left", -1, label: "Previous month") }
            Spacer(minLength: 4)
            Button { showPeriodEditor = true } label: {
                HStack(spacing: 7) {
                    Text(plan.reportTitle(for: displayedCycle)).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                }
                .font(NLStyle.font(16))
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .nlGlass(Capsule())
            }
            .accessibilityHint("Choose the budget dates")
            Spacer(minLength: 4)
            if plan.customPeriod == nil { monthButton("chevron.right", 1, label: "Next month") }
        }
        .buttonStyle(NLPressStyle())
    }

    private func monthButton(_ icon: String, _ step: Int, label: String) -> some View {
        Button {
            NLHaptics.tap()
            browsedCycle = BudgetCycle.shifted(browsedCycle, by: step)
        } label: { NLCircleIcon(systemName: icon) }
            .accessibilityLabel(label)
    }

    private var freeCard: some View {
        let incomeValue = double(income)
        let used: CGFloat = incomeValue > 0 ? CGFloat(min(1, double(expenses) / incomeValue)) : 0
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(available < 0 ? "Short after fixed costs" : "Free to plan after fixed costs")
                    .font(NLStyle.font(15, .medium))
                Text(money(available))
                    .font(NLStyle.font(38))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }
            GeometryReader { proxy in
                HStack(spacing: 4) {
                    Capsule().fill(NLStyle.hex(0xFFB3A3)).frame(width: max(8, (proxy.size.width - 4) * used))
                    Capsule().fill(.white)
                }
            }
            .frame(height: 8)
            HStack {
                total("Fixed income", income, alignment: .leading)
                Spacer(minLength: 10)
                total("Fixed expenses", expenses, alignment: .trailing)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [NLStyle.hex(0x07573F), NLStyle.hex(0x0C7F56)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 30, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
        .accessibilityElement(children: .combine)
    }

    private func total(_ title: String, _ value: Decimal, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 1) {
            Text(title).font(NLStyle.font(13, .medium))
            Text(NLFormat.plain(value)).font(NLStyle.font(16, .bold)).monospacedDigit()
        }
    }

    private var performancePreview: some View {
        let page = self.page
        let snapshot = page.performance
        let forecast = double(page.forecast)
        let share: Double = forecast > 0 ? min(1, double(snapshot.actualSpent) / forecast) : 0
        return Button { showPerformance = true } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Actual vs forecast")
                    Spacer()
                    Text("\(Int((share * 100).rounded()))%")
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold))
                }
                .font(NLStyle.font(16))
                bar(share: CGFloat(share), color: NLStyle.hex(0xB9A6FF), height: 8)
                Text("\(NLFormat.plain(snapshot.actualSpent)) spent, \(NLFormat.plain(page.forecast)) \(page.isEstimated ? "expected" : "in total")")
                    .font(NLStyle.font(14, .medium))
                    .foregroundStyle(NLStyle.soft)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(Color.primary)
            .padding(18)
            .nlCard()
        }
        .buttonStyle(NLPressStyle())
        .accessibilityHint("Opens budget performance")
    }

    private func bar(share: CGFloat, color: Color, height: CGFloat) -> some View {
        Capsule()
            .fill(Color.primary.opacity(0.14))
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule().fill(color).frame(width: max(height, proxy.size.width * share))
                }
            }
    }

    private var expenseCard: some View {
        VStack(spacing: 0) {
            if visibleExpenses.isEmpty {
                Button { add(.expense) } label: {
                    Text("Add your first fixed expense")
                        .font(NLStyle.font(16))
                        .frame(maxWidth: .infinity, minHeight: 72)
                }
            }
            ForEach(Array(visibleExpenses.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider() }
                Button { editing = item } label: { expenseRow(item, color: NLStyle.segments[index % NLStyle.segments.count]) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .nlCard()
    }

    private func expenseRow(_ item: FixedPlanItem, color: Color) -> some View {
        let occurrences = page.due[item.id] ?? []
        let amount = occurrences.reduce(Decimal.zero) { $0 + $1.item.amount }
        let elapsed = item.elapsedCycles(through: displayedCycle)
        let caption: String
        let share: CGFloat
        if let count = item.durationCycles {
            caption = "\(elapsed) of \(count) months"
            share = min(1, CGFloat(elapsed) / CGFloat(max(1, count)))
        } else {
            caption = "Every month"
            share = 1
        }
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 11) {
                NLDisc(systemName: expenseSymbol(item.title), color: color, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(NLStyle.font(16)).lineLimit(1)
                    if plan.customPeriod != nil {
                        Text(occurrences.map { $0.dueDate.formatted(.dateTime.day().month(.abbreviated)) }.joined(separator: ", "))
                            .font(NLStyle.font(13, .medium))
                            .foregroundStyle(NLStyle.soft)
                    }
                }
                Spacer(minLength: 8)
                Text(NLFormat.plain(amount)).font(NLStyle.font(16, .bold)).monospacedDigit()
            }
            HStack(spacing: 10) {
                bar(share: share, color: color, height: 4)
                Text(caption).font(NLStyle.font(13, .medium)).foregroundStyle(NLStyle.soft).fixedSize()
            }
        }
        .foregroundStyle(Color.primary)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private var incomeCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Fixed income").font(NLStyle.font(16))
                Spacer()
                Button("Add") { add(.income) }.font(NLStyle.font(15))
            }
            .frame(minHeight: 48)
            ForEach(incomes) { item in
                Divider()
                Button { editing = item } label: {
                    HStack(spacing: 11) {
                        NLDisc(systemName: "arrow.down.left", color: NLStyle.segments[1], size: 34)
                        Text(item.title).font(NLStyle.font(16)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(NLFormat.plain(incomeAmount(item)))
                            .font(NLStyle.font(16, .bold))
                            .monospacedDigit()
                            .foregroundStyle(NLStyle.moneyIn)
                    }
                    .foregroundStyle(Color.primary)
                    .frame(minHeight: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .nlCard()
    }

    private func incomeAmount(_ item: FixedPlanItem) -> Decimal {
        (page.due[item.id] ?? []).reduce(Decimal.zero) { $0 + $1.item.amount }
    }

    private func double(_ value: Decimal) -> Double { NSDecimalNumber(decimal: value).doubleValue }

    private func expenseSymbol(_ title: String) -> String {
        let icon = AppTheme.categoryIcon(title)
        return icon == "square.grid.2x2.fill" ? "calendar" : icon
    }

    private func money(_ amount: Decimal) -> String {
        DisplayFormat.currency(amount, code: currency)
    }

    private func save(_ item: FixedPlanItem) {
        var updated = plan
        if let index = updated.items.firstIndex(where: { $0.id == item.id }) {
            updated.items[index] = item
        } else {
            updated.items.append(item)
        }
        store.saveFixedBudget(updated)
    }
}

/// The sliders keep their own state, so dragging one redraws only this card.
private struct BudgetShareCard: View {
    let plan: MonthlyFixedBudget
    let cycle: Date
    let available: Decimal
    let onApply: (MonthlyFixedBudget) -> Void
    @State private var grocery = 45.0
    @State private var fuel = 25.0
    @State private var eatOut = 15.0

    private var safeAvailable: Decimal { max(Decimal.zero, available) }
    private var allocated: Int { Int(grocery + fuel + eatOut) }
    private var validAllocations: Bool { allocated <= 100 }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Share the free amount").font(NLStyle.font(16))
                Spacer()
                Button("Reset") {
                    grocery = 45
                    fuel = 25
                    eatOut = 15
                }
                .font(NLStyle.font(15))
            }
            shareRow("Grocery", color: NLStyle.segments[1], value: $grocery)
            shareRow("Fuel", color: NLStyle.segments[3], value: $fuel)
            shareRow("Eat out", color: NLStyle.segments[0], value: $eatOut)
            HStack {
                Text("Everything else").foregroundStyle(NLStyle.soft)
                Spacer()
                Text("\(max(0, 100 - allocated))%").foregroundStyle(NLStyle.soft)
                Text(shareAmount(max(0, 100 - allocated))).frame(minWidth: 84, alignment: .trailing)
            }
            .font(NLStyle.font(14))
            .monospacedDigit()
            if !validAllocations {
                Label("The shares add up to more than 100%.", systemImage: "exclamationmark.triangle.fill")
                    .font(NLStyle.font(14))
                    .foregroundStyle(NLStyle.moneyOut)
            }
            Button {
                guard validAllocations, available > 0 else { return }
                var updated = plan
                updated.setAllocation(grocery: Int(grocery), fuel: Int(fuel),
                                      eatOut: Int(eatOut), cycle: cycle)
                onApply(updated)
            } label: {
                Text("Apply Budget Plan")
                    .font(NLStyle.font(17, .bold))
                    .foregroundStyle(NLStyle.onPill)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(NLStyle.pill, in: Capsule())
            }
            .buttonStyle(NLPressStyle())
            .disabled(!validAllocations || available <= 0)
            .opacity(validAllocations && available > 0 ? 1 : 0.5)
        }
        .padding(18)
        .nlCard()
        .onAppear(perform: loadAllocations)
        .onChange(of: plan.customPeriod) { _ in loadAllocations() }
        .onChange(of: cycle) { _ in loadAllocations() }
    }

    private func shareRow(_ title: String, color: Color, value: Binding<Double>) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(value.wrappedValue))%").foregroundStyle(NLStyle.soft)
                Text(shareAmount(Int(value.wrappedValue))).fontWeight(.bold).frame(minWidth: 84, alignment: .trailing)
            }
            .font(NLStyle.font(15))
            .monospacedDigit()
            Slider(value: value, in: 0...100, step: 5)
                .tint(color)
                .accessibilityLabel(title)
        }
    }

    private func shareAmount(_ percent: Int) -> String {
        NLFormat.plain(safeAvailable * Decimal(percent) / 100)
    }

    private func loadAllocations() {
        let saved = plan.savedAllocation(in: cycle)
        grocery = Double(saved?.groceryPercent ?? plan.groceryPercent)
        fuel = Double(saved?.fuelPercent ?? plan.fuelPercent)
        eatOut = Double(saved?.eatOutPercent ?? plan.eatOutPercent)
    }
}

private struct FixedPlanItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    let kind: FixedPlanKind
    let item: FixedPlanItem?
    let currency: String
    let onSave: (FixedPlanItem) -> Void
    @State private var title: String
    @State private var amountText: String
    @State private var firstCycle: Date
    @State private var isLimited: Bool
    @State private var duration: Int
    @State private var hasDueDate: Bool
    @State private var dueDay: Int

    init(kind: FixedPlanKind, item: FixedPlanItem?, currency: String,
         onSave: @escaping (FixedPlanItem) -> Void) {
        self.kind = kind
        self.item = item
        self.currency = currency
        self.onSave = onSave
        _title = State(initialValue: item?.title ?? "")
        _amountText = State(initialValue: item.map {
            NSDecimalNumber(decimal: $0.amount).stringValue
        } ?? "")
        _firstCycle = State(initialValue: item.map { BudgetCycle.storedStart($0.firstCycle) } ?? Date())
        _isLimited = State(initialValue: item?.durationCycles != nil)
        _duration = State(initialValue: item?.durationCycles ?? 1)
        _hasDueDate = State(initialValue: item?.dueDay != nil)
        _dueDay = State(initialValue: item?.dueDay ?? 31)
    }

    private var decimalAmount: Decimal? {
        Decimal(string: amountText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
    }

    var body: some View {
        NLForm {
            Section {
                TextField(kind == .income ? "Salary / income name" : "Expense name", text: $title)
                    .textInputAutocapitalization(.words)
                HStack {
                    Text(currency)
                    TextField("Monthly amount", text: $amountText)
                        .keyboardType(.decimalPad)
                }
                DatePicker("First active month", selection: $firstCycle, displayedComponents: .date)
            }
            Section {
                Toggle("Limited number of months", isOn: $isLimited)
                if isLimited {
                    Stepper("\(duration) monthly cycles", value: $duration, in: 1...120)
                } else {
                    Label("Ongoing each month", systemImage: "repeat")
                }
            } header: {
                Text("Recurrence")
            } footer: {
                Text("Each cycle runs from the 1st through the last day of the month. Limited entries automatically stop when the selected cycles finish.")
            }
            if kind == .expense || kind == .income {
                Section {
                    Toggle("Specify monthly payment due date", isOn: $hasDueDate)
                    if hasDueDate {
                        Picker("Payment due day", selection: $dueDay) {
                            ForEach(1...31, id: \.self) { day in
                                Text("Day \(day)").tag(day)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                } header: {
                    Text("Home Screen Upcoming Payments")
                } footer: {
                    Text(hasDueDate
                         ? "The widget uses this day each month (clamped for shorter months)."
                         : "Without a due date, the widget lists payment as due by the last day of the month.")
                }
            }
        }
        .navigationTitle(item == nil ? "Add \(kind.title)" : "Edit \(kind.title)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    guard let amount = decimalAmount, amount > 0 else { return }
                    onSave(FixedPlanItem(id: item?.id ?? UUID(),
                                         kind: kind,
                                         title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                         amount: amount,
                                         firstCycle: BudgetCycle.start(containing: firstCycle),
                                         durationCycles: isLimited ? duration : nil,
                                         dueDay: hasDueDate ? dueDay : nil))
                    dismiss()
                }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                          || decimalAmount == nil || (decimalAmount ?? 0) <= 0)
            }
        }
    }
}


/// One editor shared by both budget screens. Cancel is non-mutating.
struct BudgetPeriodEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var custom: Bool
    @State private var start: Date
    @State private var end: Date
    let onSave: (CustomBudgetPeriod?) -> Void

    init(plan: MonthlyFixedBudget, cycle: Date, onSave: @escaping (CustomBudgetPeriod?) -> Void) {
        let range = plan.reportInterval(for: cycle)
        _custom = State(initialValue: plan.customPeriod != nil)
        _start = State(initialValue: range.start)
        _end = State(initialValue: Calendar.current.date(byAdding: .day, value: -1, to: range.end) ?? range.start)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            NLForm {
                Section {
                    Picker("Period type", selection: $custom) {
                        Text("Calendar month").tag(false)
                        Text("Custom dates").tag(true)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(custom ? "Your selected dates remain active until you change them." :
                        "Automatically follow the first and last day of each month.")
                }
                if custom {
                    Section("Budget period (inclusive)") {
                        DatePicker("Start date", selection: $start, displayedComponents: .date)
                        DatePicker("Closing date", selection: $end, displayedComponents: .date)
                        if CustomBudgetPeriod(start: start, end: end) == nil {
                            Label("Closing date must not be before the start date.", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.red)
                        }
                    }
                    Section {
                        Text("Transactions are included by their actual dates. Every monthly due date inside the selected period is counted separately. Unspecified due dates use month end. Variable allocation percentages use the closing month.")
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Budget Period")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let period = CustomBudgetPeriod(start: start, end: end)
                        guard !custom || period != nil else { return }
                        onSave(custom ? period : nil)
                        dismiss()
                    }
                    .disabled(custom && CustomBudgetPeriod(start: start, end: end) == nil)
                }
            }
        }
    }
}
