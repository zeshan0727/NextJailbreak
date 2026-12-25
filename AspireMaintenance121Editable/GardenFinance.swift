import SwiftUI

// MARK: - Finance

struct GardenFinanceView: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav

    var body: some View {
        let income = store.invoicedIncome(in: nav.month)
        let costs = store.expensesTotal(in: nav.month)
        let net = income - costs
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                GardenMonthSwitch(month: $nav.month).padding(.horizontal, -10)
                Text(net < 0 ? "Net loss" : "Net profit").font(G.text(15)).foregroundStyle(G.mut).padding(.top, 8)
                Text(store.money(net)).font(G.display(44)).monospacedDigit().foregroundStyle(net < 0 ? G.lateT : G.ink)
                    .lineLimit(1).minimumScaleFactor(0.55)
                GardenProfitBar(income: income, costs: costs).padding(.top, 14)
                HStack {
                    pair("Invoiced", income)
                    Spacer()
                    pair("Spent", costs)
                }
                .padding(.top, 10)

                GardenBillingCard(month: nav.month).padding(.top, 28)
                unpaid.padding(.top, 30)
                expenses.padding(.top, 30)
            }
            .padding(.horizontal, 20).padding(.bottom, 12)
        }
        .gardenRootPage()
        .navigationTitle("Finance")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink(value: GardenRoute.invoices(.all)) { GardenCapsuleLabel(title: "Invoices", filled: false) }
            }
        }
    }

    private func pair(_ label: String, _ amount: Double) -> some View {
        HStack(spacing: 5) {
            Text(label).foregroundStyle(G.mut)
            Text(store.money(amount)).font(G.text(14.5, .bold)).monospacedDigit().foregroundStyle(G.ink)
        }
        .font(G.text(14.5))
    }

    private var unpaid: some View {
        let parts = GardenAging.segments(store.agingSummary())
        return NavigationLink(value: GardenRoute.receivables(.outstanding)) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    GardenTitle("Unpaid")
                    Spacer()
                    Text(store.money(store.outstandingTotal())).font(G.text(17, .bold)).monospacedDigit().foregroundStyle(G.ink)
                }
                GardenStackedBar(segments: parts).padding(.top, 12)
                ForEach(parts.filter { $0.amount > 0 || $0.id == parts.first?.id }) { GardenLegendLine(segment: $0).padding(.top, 11) }
            }
        }
        .buttonStyle(GardenPress())
    }

    private var expenses: some View {
        let totals = GardenExpenseMath.byCategory(store: store, month: nav.month)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                GardenTitle("Expenses")
                Spacer()
                Button { nav.sheet = .expense } label: { GardenCapsuleLabel(title: "Add") }.buttonStyle(GardenPress())
            }
            .padding(.bottom, 4)
            if totals.isEmpty {
                Text("No expenses recorded for this month.").font(G.text(15)).foregroundStyle(G.mut).padding(.vertical, 12)
            }
            ForEach(totals, id: \.0) { item in
                NavigationLink(value: GardenRoute.expenses(nav.month)) {
                    VStack(spacing: 0) {
                        HStack {
                            Text(item.0.rawValue).font(G.text(16, .medium)).foregroundStyle(G.ink)
                            Spacer()
                            Text(store.money(item.1)).font(G.text(16, .semibold)).monospacedDigit().foregroundStyle(G.ink)
                        }
                        .frame(minHeight: 59)
                        GardenLine()
                    }
                }
                .buttonStyle(GardenPress())
            }
        }
    }
}

/// How much of the month's income is kept and how much is spent.
struct GardenProfitBar: View {
    let income: Double
    let costs: Double

    var body: some View {
        let net = income - costs
        let first = net >= 0 ? net : income
        let second = net >= 0 ? costs : -net
        let total = max(first + second, 0.01)
        let base = max(net >= 0 ? income : costs, 0.01)
        GeometryReader { geo in
            let room = geo.size.width - (first > 0 && second > 0 ? 4 : 0)
            HStack(spacing: 4) {
                if first > 0 {
                    block(net >= 0 ? "Profit kept" : "Covered", first / base, G.leaf, G.onLeaf, room * CGFloat(first / total))
                }
                if second > 0 {
                    block(net >= 0 ? "Expenses" : "Over income", second / base, net >= 0 ? G.soft : G.late, net >= 0 ? G.ink : G.onLate, room * CGFloat(second / total))
                }
                if first <= 0 && second <= 0 {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(G.soft)
                        .overlay { Text("Nothing invoiced or spent yet").font(G.text(14.5)).foregroundStyle(G.mut) }
                }
            }
        }
        .frame(height: 64)
        .accessibilityElement(children: .combine)
    }

    private func block(_ label: String, _ share: Double, _ fill: Color, _ text: Color, _ width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(fill)
            .frame(width: max(8, width))
            .overlay(alignment: .leading) {
                if width > 92 {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(label).font(G.text(13.5))
                        Text(share.formatted(.percent.precision(.fractionLength(0)))).font(G.text(17, .bold)).monospacedDigit()
                    }
                    .foregroundStyle(text)
                    .lineLimit(1)
                    .padding(.leading, 16)
                }
            }
            .accessibilityLabel("\(label) \(share.formatted(.percent.precision(.fractionLength(0))))")
    }
}

struct GardenBillingCard: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav
    let month: Date

    var body: some View {
        let all = store.monthlyMaintenanceCustomers.count
        let missing = GardenBilling.missing(store: store, month: month)
        let name = GardenHomeView.monthName.string(from: month)
        VStack(alignment: .leading, spacing: 0) {
            Text("Month-end billing").font(G.display(20)).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
            Text(all == 0 ? "Add monthly customers to bill them all in one tap."
                 : (missing == 0 ? "All \(all) monthly customers are invoiced for \(name)."
                    : "\(missing) of \(all) monthly customers still need\(missing == 1 ? "s" : "") a \(name) invoice."))
                .font(G.text(15.5)).foregroundStyle(Color(red: 0.83, green: 0.9, blue: 0.835))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            Button {
                let made = withAnimation(G.spring()) { store.generateMonthlyInvoices(for: month) }
                G.success()
                nav.say("\(made.count) invoice\(made.count == 1 ? "" : "s") created")
            } label: {
                Text(missing == 0 ? "Up to date" : "Generate \(missing) invoice\(missing == 1 ? "" : "s")")
                    .font(G.text(16.5, .bold))
                    .foregroundStyle(missing == 0 ? .white : G.onBlade)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(missing == 0 ? Color.white.opacity(0.14) : G.blade, in: Capsule())
            }
            .buttonStyle(GardenPress())
            .disabled(missing == 0)
            .padding(.top, 16)
            NavigationLink(value: GardenRoute.invoices(.unpaid)) {
                Text("View and send invoices").font(G.text(15.5, .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(GardenPress())
            .padding(.top, 4)
        }
        .padding(20).padding(.bottom, -10)
        .background(G.pine, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

enum GardenAging {
    static func segments(_ s: AgingSummary) -> [GardenSegment] {
        [
            .init(label: "Not due yet", amount: s.current, color: G.leaf),
            .init(label: "1 to 30 days late", amount: s.days1To30, color: G.l1),
            .init(label: "31 to 60 days", amount: s.days31To60, color: G.l2),
            .init(label: "61 to 90 days", amount: s.days61To90, color: G.l3),
            .init(label: "Over 90 days", amount: s.over90, color: G.l4)
        ]
    }
}

enum GardenExpenseMath {
    @MainActor
    static func byCategory(store: AspireStore, month: Date) -> [(ExpenseCategory, Double)] {
        Dictionary(grouping: store.expensesForMonth(month), by: \.category)
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.amount }) }
            .sorted { $0.1 == $1.1 ? $0.0.rawValue < $1.0.rawValue : $0.1 > $1.1 }
    }
    static func color(_ index: Int) -> Color { [G.leaf, G.b2, G.b3, G.b4, G.mut][min(index, 4)] }
}

struct GardenLegendLine: View {
    @EnvironmentObject private var store: AspireStore
    let segment: GardenSegment
    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3).fill(segment.color).frame(width: 11, height: 11)
            Text(segment.label).font(G.text(15)).foregroundStyle(G.mut)
            Spacer()
            Text(store.money(segment.amount)).font(G.text(15, .semibold)).monospacedDigit().foregroundStyle(G.ink)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Invoices

enum GardenInvoiceFilter: Hashable { case all, unpaid, overdue, draft, paid }

struct GardenInvoiceRow: View {
    @EnvironmentObject private var store: AspireStore
    let invoice: Invoice
    let title: String
    var first = false

    var body: some View {
        GardenRow(title: title, detail: invoice.number, value: store.money(invoice.total), note: note.0, tone: note.1, first: first)
    }

    private var note: (String, GardenRow.Tone) {
        if invoice.isOverdue() {
            let days = invoice.overdueDays()
            return ("\(days) day\(days == 1 ? "" : "s") late", .late)
        }
        switch invoice.status {
        case .paid: return ("Paid", .good)
        case .void: return ("Void", .plain)
        case .draft: return ("Not sent", .plain)
        case .partial: return ("\(store.money(invoice.outstanding)) left", .plain)
        case .sent: return ("Due \(GardenDates.day.string(from: invoice.dueDate))", .plain)
        }
    }
}

struct GardenInvoicesView: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav
    @State private var filter: GardenInvoiceFilter
    @State private var searchText = ""

    init(filter: GardenInvoiceFilter = .all) { _filter = State(initialValue: filter) }

    private func shown(names: [UUID: String]) -> [Invoice] {
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.invoices.filter { invoice in
            switch filter {
            case .all: break
            case .unpaid: guard invoice.status != .void, invoice.outstanding > 0 else { return false }
            case .overdue: guard invoice.isOverdue() else { return false }
            case .draft: guard invoice.status == .draft else { return false }
            case .paid: guard invoice.status == .paid else { return false }
            }
            return term.isEmpty || invoice.number.localizedCaseInsensitiveContains(term) || (names[invoice.customerID] ?? "").localizedCaseInsensitiveContains(term)
        }
    }

    var body: some View {
        let names = Dictionary(store.data.customers.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let list = shown(names: names)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GardenSegments(options: [(.all, "All"), (.unpaid, "Unpaid"), (.overdue, "Late"), (.draft, "Not sent"), (.paid, "Paid")], selection: $filter)
                if list.isEmpty {
                    GardenEmpty(title: searchText.isEmpty ? "No invoices here" : "No match", message: searchText.isEmpty ? "Create one, or generate all monthly invoices together." : "Try another invoice number or customer.")
                } else {
                    GardenCard(lazy: true) {
                        ForEach(list) { invoice in
                            NavigationLink(value: GardenRoute.invoice(invoice.id)) {
                                GardenInvoiceRow(invoice: invoice, title: names[invoice.customerID] ?? "Unknown customer", first: invoice.id == list.first?.id)
                            }
                            .buttonStyle(GardenPress())
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .gardenPage("Invoices")
        .searchable(text: $searchText, prompt: "Invoice number or customer")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { nav.sheet = .invoice } label: { Label("New invoice", systemImage: "doc.badge.plus") }
                    Button { nav.sheet = .monthlyInvoices } label: { Label("Generate monthly invoices", systemImage: "doc.on.doc") }
                } label: { GardenCapsuleLabel(title: "New") }
            }
        }
    }
}

/// An invoice or quotation drawn as the sheet of paper it becomes.
struct GardenPaper: View {
    struct Line: Identifiable {
        let id: UUID
        let title: String
        let detail: String
        let amount: String
    }
    @EnvironmentObject private var store: AspireStore
    let status: String
    let tone: GardenRow.Tone
    let recipientLabel: String
    let recipient: String
    let issued: Date
    let secondDateLabel: String
    let secondDate: Date
    let lines: [Line]
    let totals: [(String, String)]
    let dueLabel: String
    let due: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                StoredLogoView(data: store.appLogoData).frame(width: 112, height: 76, alignment: .leading)
                Spacer()
                Text(status).font(G.text(14.5, .bold))
                    .foregroundStyle(tone == .late ? Color.white : (tone == .good ? Color(red: 0.14, green: 0.4, blue: 0.165) : G.paperInk))
                    .padding(.horizontal, 13).padding(.vertical, 7)
                    .background(tone == .late ? Color(red: 0.702, green: 0.098, blue: 0.369) : (tone == .good ? Color(red: 0.875, green: 0.922, blue: 0.851) : Color(red: 0.914, green: 0.933, blue: 0.902)), in: Capsule())
            }
            Text(recipientLabel).font(G.text(13.5)).foregroundStyle(G.paperMut).padding(.top, 12)
            Text(recipient).font(G.text(17.5, .bold)).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 32) {
                date("Issued", issued)
                date(secondDateLabel, secondDate)
            }
            .padding(.top, 12)
            Rectangle().fill(G.paperInk).frame(height: 2).padding(.top, 16)
            ForEach(lines) { line in
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.title).font(G.text(15.5, .semibold)).fixedSize(horizontal: false, vertical: true)
                        Text(line.detail).font(G.text(13.5)).foregroundStyle(G.paperMut).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Text(line.amount).font(G.text(15.5, .semibold)).monospacedDigit()
                }
                .padding(.vertical, 12)
                Rectangle().fill(G.paperLine).frame(height: 1)
            }
            ForEach(totals, id: \.0) { item in
                HStack {
                    Text(item.0).foregroundStyle(G.paperMut)
                    Spacer()
                    Text(item.1).monospacedDigit()
                }
                .font(G.text(14.5)).padding(.top, 9)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(dueLabel).font(G.text(16.5, .bold))
                Spacer()
                Text(due).font(G.display(27)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.top, 12)
        }
        .foregroundStyle(G.paperInk)
        .padding(20)
        .background(Color.white, in: GardenSheetShape())
        .environment(\.colorScheme, .light)
    }

    private func date(_ label: String, _ value: Date) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(G.text(13.5)).foregroundStyle(G.paperMut)
            Text(GardenDates.long.string(from: value)).font(G.text(14.5))
        }
    }
}

/// Square top like paper, soft bottom like the rest of the app.
struct GardenSheetShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let t: CGFloat = 8, b: CGFloat = 26
        p.move(to: CGPoint(x: r.minX, y: r.minY + t))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.midX, y: r.minY), radius: t)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.midY), radius: t)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.midX, y: r.maxY), radius: b)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.midY), radius: b)
        p.closeSubpath()
        return p
    }
}

// MARK: - Unpaid, expenses and advances

struct GardenReceivablesView: View {
    @EnvironmentObject private var store: AspireStore
    @State private var kind: ReceivableDashboardKind

    init(kind: ReceivableDashboardKind = .outstanding) { _kind = State(initialValue: kind) }

    private var invoices: [Invoice] {
        switch kind {
        case .overdue: return store.overdueInvoices().sorted { $0.dueDate < $1.dueDate }
        case .longOverdue: return store.longOverdueInvoices().sorted { $0.dueDate < $1.dueDate }
        default: return store.invoices.filter { $0.status != .void && $0.outstanding > 0 }.sorted { $0.dueDate < $1.dueDate }
        }
    }

    var body: some View {
        let list = invoices
        let names = Dictionary(store.data.customers.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(list.count) invoice\(list.count == 1 ? "" : "s")").font(G.text(15)).foregroundStyle(G.mut)
                Text(store.money(list.reduce(0) { $0 + $1.outstanding })).font(G.display(40)).monospacedDigit().foregroundStyle(G.ink)
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.top, 8)
                GardenStackedBar(segments: GardenAging.segments(store.agingSummary())).padding(.top, 12)
                ForEach(GardenAging.segments(store.agingSummary()).filter { $0.amount > 0 }) { GardenLegendLine(segment: $0).padding(.top, 10) }
                GardenSegments(options: [(.outstanding, "Outstanding"), (.overdue, "Overdue"), (.longOverdue, "\(store.company.longOverdueDays)+ days")], selection: $kind)
                    .padding(.vertical, 18)
                if list.isEmpty {
                    GardenEmpty(title: "Nothing here", message: "No unpaid invoices match this view.")
                } else {
                    GardenCard(lazy: true) {
                        ForEach(list) { invoice in
                            NavigationLink(value: GardenRoute.invoice(invoice.id)) {
                                GardenInvoiceRow(invoice: invoice, title: names[invoice.customerID] ?? "Unknown customer", first: invoice.id == list.first?.id)
                            }
                            .buttonStyle(GardenPress())
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .gardenPage("Receivables")
    }
}

struct GardenExpensesView: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav
    @State private var month: Date

    init(month: Date) { _month = State(initialValue: month) }

    var body: some View {
        let list = store.expensesForMonth(month)
        let refunds = store.refundsForMonth(month)
        let totals = GardenExpenseMath.byCategory(store: store, month: month)
        let parts = totals.enumerated().map { GardenSegment(label: $1.0.rawValue, amount: $1.1, color: GardenExpenseMath.color($0)) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                GardenMonthSwitch(month: $month).padding(.horizontal, -10)
                Text(store.money(store.expensesTotal(in: month))).font(G.display(40)).monospacedDigit().foregroundStyle(G.ink)
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.top, 6)
                if store.refundsTotal(in: month) > 0 {
                    Text("After \(store.money(store.refundsTotal(in: month))) in refunds").font(G.text(14.5)).foregroundStyle(G.mut)
                }
                GardenStackedBar(segments: parts).padding(.top, 12)
                ForEach(parts) { GardenLegendLine(segment: $0).padding(.top, 10) }

                if list.isEmpty {
                    GardenEmpty(title: "No expenses yet", message: "Tap Add to record fuel, plants, labour or other costs.")
                } else {
                    GardenCard(lazy: true) {
                        ForEach(list) { expense in
                            NavigationLink(value: GardenRoute.expense(expense.id)) {
                                GardenRow(
                                    title: expense.vendor.isEmpty ? expense.category.rawValue : expense.vendor,
                                    detail: expense.category.rawValue,
                                    value: store.money(store.netAmount(for: expense)),
                                    note: GardenDates.day.string(from: expense.date),
                                    first: expense.id == list.first?.id
                                )
                            }
                            .buttonStyle(GardenPress())
                        }
                    }
                    .padding(.top, 22)
                }
                if !refunds.isEmpty {
                    GardenTitle("Refunds").padding(.top, 28).padding(.bottom, 10)
                    GardenCard {
                        ForEach(refunds) { refund in
                            let expense = store.expense(id: refund.expenseID)
                            GardenRow(
                                title: expense.map { $0.vendor.isEmpty ? $0.category.rawValue : $0.vendor } ?? "Refund",
                                detail: refund.notes,
                                value: store.money(refund.amount),
                                note: GardenDates.day.string(from: refund.date),
                                tone: .good,
                                first: refund.id == refunds.first?.id
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .gardenPage("Expenses")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { nav.sheet = .expense } label: { GardenCapsuleLabel(title: "Add") }.buttonStyle(GardenPress())
            }
        }
    }
}

struct GardenAdvancesView: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav
    @State private var deleting: AdvancePayment?

    var body: some View {
        let list = store.advancePayments
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Money received before invoicing").font(G.text(15)).foregroundStyle(G.mut)
                Text(store.money(store.advanceTotal())).font(G.display(40)).monospacedDigit().foregroundStyle(G.ink)
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.top, 8)
                if list.isEmpty {
                    GardenEmpty(title: "No advances yet", message: "Tap Collect when a customer pays before an invoice.")
                } else {
                    GardenCard(lazy: true) {
                        ForEach(list) { item in
                            Menu {
                                Button(role: .destructive) { deleting = item } label: { Label("Delete advance", systemImage: "trash") }
                            } label: {
                                GardenRow(
                                    title: store.customer(id: item.customerID)?.name ?? "Unknown customer",
                                    detail: detail(item),
                                    value: store.money(item.amount),
                                    note: GardenDates.day.string(from: item.date),
                                    first: item.id == list.first?.id
                                )
                            }
                            .buttonStyle(GardenPress())
                        }
                    }
                    .padding(.top, 20)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .gardenPage("Advances")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { nav.sheet = .advance } label: { GardenCapsuleLabel(title: "Collect") }.buttonStyle(GardenPress())
            }
        }
        .confirmationDialog("Delete this advance?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete advance", role: .destructive) {
                if let deleting { store.deleteAdvancePayment(deleting.id) }
                deleting = nil
            }
        }
    }

    private func detail(_ item: AdvancePayment) -> String {
        if let name = store.employee(id: item.employeeID)?.name { return "Collected by \(name)" }
        return [item.paymentAccount, item.reference].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
