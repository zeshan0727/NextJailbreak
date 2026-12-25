import SwiftUI
import UIKit

// Report-only design tokens. The established Monthly Budget screen is unchanged.
// System surfaces and text remain legible in Light, Dark and Black appearances.
private enum PerformanceStyle {
    static let surface = NLStyle.glass
    static let primary = Color(uiColor: .label)
    static let secondary = Color(uiColor: .secondaryLabel)
    static let indigo = Color(red: 0.66, green: 0.60, blue: 1)
    static let mint = Color(red: 0.17, green: 0.75, blue: 0.59)
    static let coral = Color(red: 0.92, green: 0.34, blue: 0.40)
    static let amber = Color(red: 0.92, green: 0.61, blue: 0.22)
}


@MainActor
enum BudgetPerformanceSnapshot {
    static func make(store: LedgerStore, cycleStart: Date) -> BudgetPerformanceResult {
        let currencies = Dictionary(uniqueKeysWithValues: store.accounts.map {
            ($0.id, $0.currencyCode)
        })
        let defaultCurrency = currencies[store.defaultAccountID ?? LedgerAccount.legacyMainID]
            ?? store.currencyCode
        let accountLookup = Dictionary(uniqueKeysWithValues: store.accounts.map {
            ($0.id, $0)
        })
        let interval = store.fixedBudget.reportInterval(for: cycleStart)
        let transactions = store.transactions
            .compactMap { transaction -> BudgetSpendRecord? in
                guard transaction.date >= interval.start, transaction.date < interval.end else { return nil }
                let source = transaction.accountID.flatMap { accountLookup[$0] }
                let destination = transaction.destinationAccountID.flatMap { accountLookup[$0] }
                let sourceIsBank = source?.nature == .bank ||
                    (source?.nature == nil && (source?.group == .qatar || source?.group == .pakistan))
                guard BudgetPerformanceEngine.includesInSpending(
                    isExpense: transaction.type == .expense,
                    isTransfer: transaction.type == .transfer,
                    sourceIsBank: sourceIsBank,
                    sourceIsPayments: source?.group == .payments,
                    destinationIsPayments: destination?.group == .payments
                ) else { return nil }
                let isPaymentTransfer = transaction.type == .transfer
                let paymentName = destination?.name
                return BudgetSpendRecord(
                    id: transaction.id,
                    amount: transaction.amount,
                    date: transaction.date,
                    category: transaction.category,
                    vendor: isPaymentTransfer ? "Bank → Payments · \(paymentName ?? "Payment")" : transaction.vendor,
                    currencyCode: transaction.accountID.flatMap { currencies[$0] } ?? defaultCurrency,
                    fixedMatchHint: isPaymentTransfer ? paymentName : nil
                )
            }
        return BudgetPerformanceEngine.build(
            plan: store.fixedBudget, cycleStart: cycleStart,
            expenses: transactions, currencyCode: store.currencyCode
        )
    }
}

private enum PerformanceMode: String, CaseIterable, Identifiable {
    case actual = "Actual"
    case forecast = "Forecast"
    var id: String { rawValue }
}

private enum PerformancePage: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case breakdown = "Breakdown"
    case review = "Review"
    var id: String { rawValue }
}

/// Budget-tab Budget Performance dashboard. Financial logic,
/// original category snapshots, assignment persistence and transfers remain
/// delegated to the existing BudgetPerformanceEngine and LedgerStore.
struct BudgetPerformanceReportView: View {
    @EnvironmentObject private var store: LedgerStore
    @State private var browsedCycle: Date
    @State private var showPeriodEditor = false
    private var cycleStart: Date { store.fixedBudget.reportPlanMonth(for: browsedCycle) }

    init(initialCycle: Date = BudgetCycle.start(containing: Date())) {
        _browsedCycle = State(initialValue: initialCycle)
    }
    @State private var selectedPage: PerformancePage = .overview
    @State private var performanceMode: PerformanceMode = .actual
    @State private var showAllTransactions = false
    @State private var showAssignedTransactions = false
    @State private var showOtherCategoryBreakdown = true
    @State private var selectedRecordedCategory: BudgetRecordedCategory?

    private var activeExpenses: [FixedPlanItem] {
        store.fixedBudget.reportItems(.expense, for: cycleStart)
    }

    private var result: BudgetPerformanceResult {
        store.performanceSnapshot(for: cycleStart)
    }

    var body: some View {
        let summary = result
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 17) {
                cyclePicker
                if !summary.usesSavedAllocations {
                    Label("Allocations for this cycle are not saved. Current percentages are shown as a preview.", systemImage: "info.circle")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(PerformanceStyle.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(PerformanceStyle.indigo.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }

                if selectedPage == .overview {
                    Picker("Actual or Forecast", selection: $performanceMode) {
                        ForEach(PerformanceMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Actual or estimated Forecast")
                } else {
                    Button {
                        selectedPage = .overview
                    } label: {
                        Label("Back to Performance", systemImage: "chevron.left")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    }
                    .buttonStyle(.plain)
                }

                switch selectedPage {
                case .overview:
                    overview(summary)
                case .breakdown:
                    breakdown(summary)
                case .review:
                    review(summary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .nlPage()
        .navigationTitle("Budget Performance")
        .navigationBarTitleDisplayMode(.inline)
        .tint(PerformanceStyle.indigo)
        .sheet(isPresented: $showPeriodEditor) {
            BudgetPeriodEditor(plan: store.fixedBudget, cycle: browsedCycle) { selected in
                var updated = store.fixedBudget
                updated.customPeriod = selected
                store.saveFixedBudget(updated)
                showAllTransactions = false
                showAssignedTransactions = false
            }
        }
        .sheet(item: $selectedRecordedCategory) { category in
            let ids = Set(result.expenses.filter {
                $0.bucket == .other &&
                $0.record.category.caseInsensitiveCompare(category.name) == .orderedSame
            }.map(\.id))
            BudgetCategoryExpensesView(recordIDs: ids, categoryName: category.name,
                                       cycleStart: cycleStart)
                .environmentObject(store)
        }
    }

    // MARK: - Cycle navigation

    private var cyclePicker: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("YOUR MONTHLY REPORT")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(1.6)
                    .foregroundStyle(PerformanceStyle.indigo)
                Text(store.fixedBudget.reportTitle(for: cycleStart))
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(PerformanceStyle.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("\(store.fixedBudget.customPeriod == nil ? "Calendar month" : "Saved custom period") · \(store.currencyCode)")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(PerformanceStyle.secondary)
            }
            Spacer(minLength: 6)
            HStack(spacing: 8) {
                if store.fixedBudget.customPeriod == nil {
                    cycleButton("chevron.left", offset: -1, label: "Previous budget cycle")
                }
                Button {
                    showPeriodEditor = true
                } label: {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .frame(width: 39, height: 39)
                        .background(PerformanceStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Choose budget start and closing dates")
                if store.fixedBudget.customPeriod == nil {
                    cycleButton("chevron.right", offset: 1, label: "Next budget cycle")
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func cycleButton(_ icon: String, offset: Int, label: String) -> some View {
        Button {
            browsedCycle = BudgetCycle.shifted(browsedCycle, by: offset)
            showAllTransactions = false
            showAssignedTransactions = false
        } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(PerformanceStyle.primary)
                .frame(width: 39, height: 39)
                .background(PerformanceStyle.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Overview

    // MARK: - Approved Actual vs Forecast dashboard

    private func displayAmount(_ line: BudgetPerformanceLine,
                               projection: BudgetPerformanceProjection) -> Decimal {
        if performanceMode == .actual { return line.spent }
        if projection.elapsedDays == 0 { return line.budget }
        if !projection.isEstimated { return line.spent }
        return line.spent * Decimal(projection.totalDays) / Decimal(projection.elapsedDays)
    }

    @ViewBuilder
    private func overview(_ summary: BudgetPerformanceResult) -> some View {
        let projection = BudgetPerformanceEngine.projection(for: summary)
        hero(summary, projection: projection)
        reportCard {
            HStack(spacing: 12) {
                Image(systemName: "chart.xyaxis.line")
                    .foregroundStyle(PerformanceStyle.indigo)
                    .font(.system(size: 23, weight: .semibold, design: .rounded))
                    .frame(width: 39, height: 42)
                    .background(PerformanceStyle.indigo.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Actual vs Forecast")
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                    Text(projection.isEstimated ?
                         "Forecast uses unpaid fixed bills and variable-spending pace." :
                         "Cycle completed · final recorded spending.")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(PerformanceStyle.secondary)
                }
                Spacer(minLength: 0)
            }
            Divider().padding(.vertical, 8)
            comparisonBar("Actual", amount: summary.actualSpent, plan: summary.totalBudget,
                          tint: PerformanceStyle.mint)
            comparisonBar(projection.isEstimated ? "Estimated forecast" : "Final spending",
                          amount: projection.forecast, plan: summary.totalBudget,
                          tint: PerformanceStyle.indigo)
        }

        let fixedLines = summary.lines.filter { $0.id.hasPrefix("fixed:") }
        let fixedPlan = fixedLines.reduce(Decimal.zero) { $0 + $1.budget }
        let fixedSpent = fixedLines.reduce(Decimal.zero) { $0 + $1.spent }
        sectionHeading("Fixed Expenses Performance",
                       subtitle: "Paid against recurring commitments",
                       symbol: "calendar")
        reportCard {
            HStack(alignment: .top, spacing: 10) {
                miniKPI("PLANNED", value: amount(fixedPlan), color: PerformanceStyle.primary)
                Spacer(minLength: 1)
                miniKPI("ACTUAL", value: amount(fixedSpent), color: PerformanceStyle.primary)
                Spacer(minLength: 1)
                miniKPI("REMAINING", value: amount(max(0, fixedPlan - fixedSpent)),
                        color: PerformanceStyle.mint)
            }
            .padding(.bottom, 8)
            ProgressView(value: fixedPlan > 0 ?
                         min(1, max(0, NSDecimalNumber(decimal: fixedSpent / fixedPlan).doubleValue)) : 0)
                .tint(fixedSpent > fixedPlan ? PerformanceStyle.coral : PerformanceStyle.mint)
            Button {
                selectedPage = .breakdown
            } label: {
                Label("View fixed expense details", systemImage: "chevron.right")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 7)
            }
            .buttonStyle(.plain)
        }

        sectionHeading("Variable Categories",
                       subtitle: performanceMode == .actual
                            ? "Recorded spending vs your planned budget"
                            : "Estimated cycle-end spending vs plan",
                       symbol: "basket.fill")
        reportCard {
            let variable = summary.lines.filter { !$0.id.hasPrefix("fixed:") }
            if variable.isEmpty { emptyMessage("No variable categories for this cycle.") }
            ForEach(variable) { line in
                let visible = displayAmount(line, projection: projection)
                HStack(spacing: 9) {
                    Image(systemName: categoryIcon(line.title))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(PerformanceStyle.indigo)
                        .frame(width: 30, height: 30)
                        .background(PerformanceStyle.indigo.opacity(0.08), in: Circle())
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(line.title)
                                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                .lineLimit(1)
                            Spacer(minLength: 5)
                            Text(percent(line.budget > 0
                                ? NSDecimalNumber(decimal: visible / line.budget).doubleValue * 100
                                : (visible > 0 ? 100 : 0)))
                                .font(.system(.caption, design: .rounded).weight(.bold))
                                .foregroundStyle(visible > line.budget ? PerformanceStyle.coral : PerformanceStyle.indigo)
                        }
                        ProgressView(value: line.budget > 0 ?
                                     min(1, max(0, NSDecimalNumber(decimal: visible / line.budget).doubleValue)) : 0)
                            .tint(visible > line.budget ? PerformanceStyle.coral : PerformanceStyle.indigo)
                        Text("Plan \(amount(line.budget)) · \(performanceMode.rawValue) \(amount(visible))")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(PerformanceStyle.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(.vertical, 7)
                if line.id != variable.last?.id { Divider() }
            }
            Button {
                selectedPage = .breakdown
            } label: {
                HStack {
                    Text("View category details")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(PerformanceStyle.indigo)
                .padding(.top, 10)
            }
            .buttonStyle(.plain)
        }

        Button {
            selectedPage = .review
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(PerformanceStyle.coral)
                    .frame(width: 34, height: 34)
                    .background(PerformanceStyle.coral.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Review / Outside Budget")
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .foregroundStyle(PerformanceStyle.primary)
                    Text("Unplanned expenses and assignment corrections")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(PerformanceStyle.secondary)
                }
                Spacer(minLength: 5)
                Text("\(summary.unassignedExpenses.count) to review")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(PerformanceStyle.coral)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(PerformanceStyle.secondary)
            }
            .padding(15)
            .background(PerformanceStyle.surface,
                        in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        }
        .buttonStyle(.plain)

        if summary.totalBudget == 0 {
            reportCard {
                Label("No budget is planned for this cycle. Recorded spending remains visible outside budget.",
                      systemImage: "info.circle")
                    .font(.system(.caption, design: .rounded))
            }
        }
    }

    private func categoryIcon(_ name: String) -> String {
        switch name.lowercased() {
        case "grocery": return "cart.fill"
        case "fuel": return "fuelpump.fill"
        case "eat out": return "fork.knife"
        default: return "ellipsis.circle.fill"
        }
    }

    private func miniKPI(_ title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.5)
                .foregroundStyle(PerformanceStyle.secondary)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    private func comparisonBar(_ title: String, amount value: Decimal, plan: Decimal,
                               tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(title).font(.system(.caption, design: .rounded).weight(.semibold))
                Spacer(minLength: 5)
                Text(amount(value)).font(.system(.caption, design: .rounded).weight(.bold))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            ProgressView(value: plan > 0
                         ? min(1, max(0, NSDecimalNumber(decimal: value / plan).doubleValue))
                         : 0)
                .tint(tint)
        }
        .padding(.vertical, 3)
    }

    private func hero(_ summary: BudgetPerformanceResult,
                      projection: BudgetPerformanceProjection) -> some View {
        let focus = performanceMode == .actual ? summary.actualSpent : projection.forecast
        return VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 11) {
                Image(systemName: "chart.bar.fill")
                    .foregroundStyle(Color(red: 0.26, green: 0.94, blue: 0.66))
                    .font(.system(size: 25, weight: .semibold, design: .rounded))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Budget Performance")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Cycle progress · \(projection.elapsedDays) of \(projection.totalDays) days")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.white.opacity(0.78))
                }
                Spacer(minLength: 1)
                Text(percent(projection.progress * 100))
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
            }
            ProgressView(value: projection.progress)
                .tint(Color(red: 0.26, green: 0.94, blue: 0.66))
            HStack(spacing: 9) {
                heroMetric("Planned", amount(summary.totalBudget))
                Spacer(minLength: 2)
                heroMetric("Actual", amount(summary.actualSpent))
                Spacer(minLength: 2)
                heroMetric("Forecast", amount(projection.forecast))
            }
            Rectangle().fill(Color.white.opacity(0.17)).frame(height: 1)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(performanceMode == .actual ? "Actual vs plan" : "Forecast vs plan")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.77))
                    Text(amount(focus - summary.totalBudget))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.65)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Remaining to plan")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.77))
                    Text(amount(max(0, summary.totalBudget - focus)))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.65)
                }
            }
            Text(projection.isEstimated ? "Forecast is an estimate, not a recorded transaction." :
                 "Final actual spending for this completed cycle.")
                .font(.system(size: 10))
                .foregroundStyle(Color.white.opacity(0.77))
        }
        .padding(19)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(
            colors: [Color(red: 0.12, green: 0.20, blue: 0.51),
                     Color(red: 0.30, green: 0.29, blue: 0.80)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        ), in: RoundedRectangle(cornerRadius: 25, style: .continuous))
    }

    private func heroMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.68))
            Text(value)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    @ViewBuilder
    private func breakdown(_ summary: BudgetPerformanceResult) -> some View {
        let fixedLines = summary.lines.filter { $0.id.hasPrefix("fixed:") }
        sectionHeading("Fixed expenses", subtitle: "Paid against recurring commitments",
                       symbol: "calendar.badge.clock")
        reportCard {
            if fixedLines.isEmpty {
                emptyMessage("No fixed expenses are active in this cycle.")
            } else {
                ForEach(fixedLines) { line in
                    budgetLine(line)
                    if line.id != fixedLines.last?.id { Divider().padding(.vertical, 4) }
                }
            }
        }
        sectionHeading("Essentials & allocations",
                       subtitle: "Your variable spending against the plan",
                       symbol: "chart.pie")
        reportCard {
            let variableLines = summary.lines.filter { !$0.id.hasPrefix("fixed:") }
            ForEach(variableLines) { line in
                budgetLine(line)
                if line.id != variableLines.last?.id { Divider().padding(.vertical, 4) }
            }
        }
        if !summary.otherRecordedCategories.isEmpty {
            sectionHeading("Other planned expenses",
                           subtitle: "Grouped by the category you originally recorded",
                           symbol: "square.grid.2x2")
            reportCard {
                DisclosureGroup(isExpanded: $showOtherCategoryBreakdown) {
                    VStack(spacing: 0) {
                        ForEach(summary.otherRecordedCategories) { category in
                            Button {
                                selectedRecordedCategory = category
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(category.name)
                                            .font(.system(.subheadline, design: .rounded).weight(.medium))
                                            .foregroundStyle(PerformanceStyle.primary)
                                        Text("\(category.transactionCount) transaction\(category.transactionCount == 1 ? "" : "s") · Tap to review and assign")
                                            .font(.system(.caption, design: .rounded))
                                            .foregroundStyle(PerformanceStyle.secondary)
                                    }
                                    Spacer(minLength: 6)
                                    Text(amount(category.spent))
                                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(PerformanceStyle.primary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                    Image(systemName: "chevron.right")
                                        .font(.system(.caption, design: .rounded).weight(.semibold))
                                        .foregroundStyle(PerformanceStyle.indigo)
                                }
                                .contentShape(Rectangle())
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Open \(category.name) transactions to edit categories or assign fixed budget")
                            if category.id != summary.otherRecordedCategories.last?.id {
                                Divider()
                            }
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    HStack {
                        Text("Original category breakdown")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        Spacer(minLength: 6)
                        Text(amount(summary.otherRecordedCategories.reduce(Decimal.zero) { $0 + $1.spent }))
                            .font(.system(.caption, design: .rounded).weight(.semibold))
                            .foregroundStyle(PerformanceStyle.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                }
                .foregroundStyle(PerformanceStyle.primary)
            }
        }
        Text("Original categories remain intact (e.g. Uber recorded as Taxi stays Taxi). Fixed expenses are counted as paid only when a matching transaction exists.")
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(PerformanceStyle.secondary)
            .padding(.horizontal, 4)
    }

    private func budgetLine(_ item: BudgetPerformanceLine) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.title)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(PerformanceStyle.primary)
                Spacer(minLength: 10)
                Text(percent(item.spentPercentage))
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundStyle(item.overBudget > 0 ? PerformanceStyle.coral : PerformanceStyle.indigo)
            }
            ProgressView(value: min(1, max(0, item.spentPercentage / 100)))
                .tint(item.overBudget > 0 ? PerformanceStyle.coral : PerformanceStyle.indigo)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("PAID").font(.system(size: 9, weight: .bold, design: .rounded)).tracking(1)
                        .foregroundStyle(PerformanceStyle.secondary)
                    Text(amount(item.spent)).font(.system(.caption, design: .rounded).weight(.semibold))
                }
                Spacer(minLength: 10)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("PLANNED").font(.system(size: 9, weight: .bold, design: .rounded)).tracking(1)
                        .foregroundStyle(PerformanceStyle.secondary)
                    Text(amount(item.budget)).font(.system(.caption, design: .rounded).weight(.semibold))
                }
            }
            if item.overBudget > 0 {
                Label("Over by \(amount(item.overBudget))", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(PerformanceStyle.coral)
            } else {
                Text("Remaining \(amount(item.remaining))")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(PerformanceStyle.secondary)
            }
        }
        .padding(.vertical, 10)
    }

    // MARK: - Review and recategorization

    @ViewBuilder
    private func review(_ summary: BudgetPerformanceResult) -> some View {
        let pending = summary.unassignedExpenses
        reportCard {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: pending.isEmpty ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 27))
                    .foregroundStyle(pending.isEmpty ? PerformanceStyle.mint : PerformanceStyle.amber)
                VStack(alignment: .leading, spacing: 4) {
                    Text(pending.isEmpty ? "All caught up" : "\(pending.count) expense\(pending.count == 1 ? "" : "s") to review")
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(PerformanceStyle.primary)
                    Text(pending.isEmpty ? "Every expense has an available budget classification." :
                            "Review automatic imports and expenses without a chosen plan.")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(PerformanceStyle.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        sectionHeading("Outside budget", subtitle: "Expenses not covered by a planned allocation",
                       symbol: "exclamationmark.circle")
        reportCard {
            HStack {
                Text("Outside-budget total")
                    .font(.system(.subheadline, design: .rounded))
                Spacer()
                Text(amount(summary.outsideSpent))
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundStyle(summary.outsideSpent > 0 ? PerformanceStyle.coral : PerformanceStyle.mint)
            }
            if !summary.outsideRecordedCategories.isEmpty {
                Divider().padding(.vertical, 6)
                ForEach(summary.outsideRecordedCategories) { category in
                    HStack {
                        Text(category.name).font(.system(.subheadline, design: .rounded))
                        Spacer()
                        Text(amount(category.spent))
                            .font(.system(.caption, design: .rounded).weight(.semibold))
                            .foregroundStyle(PerformanceStyle.secondary)
                    }
                    .padding(.vertical, 5)
                }
            }
        }

        sectionHeading("Needs your review", subtitle: "Automatic imports and expenses without a chosen plan",
                       symbol: "tray.full")
        reportCard {
            let rows = showAllTransactions ? pending : Array(pending.prefix(40))
            if rows.isEmpty {
                emptyMessage("Nothing awaiting budget assignment.")
            } else {
                ForEach(rows) { expense in
                    expenseRow(expense)
                    if expense.id != rows.last?.id { Divider() }
                }
                if !showAllTransactions && pending.count > 40 {
                    Button("Show all \(pending.count) unassigned expenses") {
                        showAllTransactions = true
                    }
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .padding(.top, 10)
                }
            }
        }

        if !summary.assignedExpenses.isEmpty {
            sectionHeading("Categorized transactions",
                           subtitle: "View and correct automatic or manual matching",
                           symbol: "checkmark.circle")
            reportCard {
                DisclosureGroup(isExpanded: $showAssignedTransactions) {
                    LazyVStack(spacing: 0) {
                        ForEach(summary.assignedExpenses) { expense in
                            expenseRow(expense)
                            if expense.id != summary.assignedExpenses.last?.id { Divider() }
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    HStack {
                        Text("Show categorized expenses")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        Spacer()
                        Text("\(summary.assignedExpenses.count)")
                            .font(.system(.caption, design: .rounded).weight(.bold))
                            .foregroundStyle(PerformanceStyle.secondary)
                    }
                }
                .foregroundStyle(PerformanceStyle.primary)
            }
        }

        if !summary.unconvertedByCurrency.isEmpty {
            sectionHeading("Other-currency records",
                           subtitle: "Excluded rather than assuming an exchange rate",
                           symbol: "globe")
            reportCard {
                ForEach(summary.unconvertedByCurrency.keys.sorted(), id: \.self) { currency in
                    HStack {
                        Text(currency).font(.system(.subheadline, design: .rounded))
                        Spacer()
                        Text(summary.unconvertedByCurrency[currency]?.formatted() ?? "0")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    }
                    .padding(.vertical, 5)
                }
            }
        }
        Text("Budget assignments are stored separately from recorded accounting categories. Bank-to-bank transfers are not spending; bank-to-Payments transfers are.")
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(PerformanceStyle.secondary)
            .padding(.horizontal, 4)
    }

    private func expenseRow(_ expense: BudgetPerformanceExpense) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: expense.bucket == .outside ? "questionmark.circle" : "checkmark.circle")
                    .font(.system(size: 18))
                    .foregroundStyle(expense.bucket == .outside ? PerformanceStyle.amber : PerformanceStyle.mint)
                    .frame(width: 24)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(expense.record.vendor?.isEmpty == false
                         ? expense.record.vendor! : expense.record.category)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(PerformanceStyle.primary)
                        .lineLimit(2)
                    Text("\(expense.record.date.formatted(date: .abbreviated, time: .omitted)) · \(expense.record.category)")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(PerformanceStyle.secondary)
                }
                Spacer(minLength: 8)
                Text(amount(expense.record.amount))
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundStyle(PerformanceStyle.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            HStack(spacing: 7) {
                Text(expense.needsReview ? "Unassigned · Review" : bucketTitle(expense.bucket))
                    .font(.system(.caption, design: .rounded).weight(.medium))
                    .foregroundStyle(expense.bucket == .outside ? PerformanceStyle.coral : PerformanceStyle.indigo)
                    .lineLimit(1)
                if expense.matchedManually {
                    Text("Manual")
                        .font(.system(size: 10))
                        .foregroundStyle(PerformanceStyle.secondary)
                }
                Spacer(minLength: 5)
                Menu {
                    Button("Automatic matching") { setAssignment(expense.id, nil) }
                    Button("Unassigned — Review Later") {
                        setAssignment(expense.id, BudgetSpendAssignment(kind: .unassigned))
                    }
                    ForEach(activeExpenses) { fixed in
                        Button("Fixed: \(fixed.title) · \(amount(fixed.amount))") {
                            setAssignment(expense.id, BudgetSpendAssignment(kind: .fixed, fixedItemID: fixed.id))
                        }
                    }
                    Button("Grocery") { setAssignment(expense.id, BudgetSpendAssignment(kind: .grocery)) }
                    Button("Fuel") { setAssignment(expense.id, BudgetSpendAssignment(kind: .fuel)) }
                    Button("Eat Out") { setAssignment(expense.id, BudgetSpendAssignment(kind: .eatOut)) }
                    Button("Other Allocation") { setAssignment(expense.id, BudgetSpendAssignment(kind: .other)) }
                    Button("Outside Budget") { setAssignment(expense.id, BudgetSpendAssignment(kind: .outside)) }
                } label: {
                    HStack(spacing: 4) {
                        Text(expense.matchedManually ? "Change" : "Assign")
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold, design: .rounded))
                    }
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(PerformanceStyle.indigo.opacity(0.09),
                                in: Capsule())
                }
                .accessibilityLabel("Change budget classification")
            }
        }
        .padding(.vertical, 12)
    }

    private func setAssignment(_ id: UUID, _ classification: BudgetSpendAssignment?) {
        var next = store.fixedBudget
        next.spendAssignments[id] = classification
        store.saveFixedBudget(next)
    }

    private func bucketTitle(_ bucket: BudgetPerformanceBucket) -> String {
        switch bucket {
        case .fixed(let id):
            return "Fixed · " + (activeExpenses.first(where: { $0.id == id })?.title ?? "Inactive")
        case .grocery: return "Grocery"
        case .fuel: return "Fuel"
        case .eatOut: return "Eat Out"
        case .other: return "Other / Unassigned"
        case .outside: return "Outside Budget"
        }
    }

    // MARK: - Reusable presentation

    private func sectionHeading(_ title: String, subtitle: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(PerformanceStyle.indigo)
                .frame(width: 34, height: 34)
                .background(PerformanceStyle.indigo.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(PerformanceStyle.primary)
                Text(subtitle)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(PerformanceStyle.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    private func reportCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PerformanceStyle.surface,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(PerformanceStyle.indigo.opacity(0.07), lineWidth: 1)
        }
    }

    private func emptyMessage(_ message: String) -> some View {
        Label(message, systemImage: "checkmark.circle")
            .font(.system(.subheadline, design: .rounded))
            .foregroundStyle(PerformanceStyle.secondary)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func amount(_ value: Decimal) -> String {
        "\(store.currencyCode) \(value.formatted(.number.precision(.fractionLength(2))))"
    }

    private func percent(_ value: Double) -> String { String(format: "%.1f%%", value) }
}
