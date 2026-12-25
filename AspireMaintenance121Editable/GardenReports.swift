import SwiftUI

struct GardenReportsView: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav

    var body: some View {
        let month = GardenMonth(store: store, month: nav.month)
        ScrollView {
            VStack(spacing: 12) {
                GardenMonthSwitch(month: $nav.month).padding(.horizontal, -10)
                NavigationLink(value: GardenRoute.visitsReport(nav.month)) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Visits done").font(G.text(16.5, .semibold))
                            Spacer()
                            Text("\(month.done)").font(G.display(32)).monospacedDigit()
                        }
                        ZStack(alignment: .bottom) {
                            GardenBlades(days: month.days).frame(height: 62)
                            Rectangle().fill(G.ground).frame(height: 1.5)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(20)
                    .background(G.pine, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                }
                .buttonStyle(GardenPress())

                HStack(spacing: 12) {
                    tile("Expenses", store.money(store.expensesTotal(in: nav.month)), "fuelpump", .expenses(nav.month))
                    tile("Receivables", store.money(store.outstandingTotal()), "banknote", .receivables(.outstanding))
                }
                HStack(spacing: 12) {
                    tile("Advances this month", store.money(store.advanceTotal(in: nav.month)), "tray.and.arrow.down", .advances)
                    tile("Contracts and quotes", "\(store.quotations.count) quote\(store.quotations.count == 1 ? "" : "s")", "text.badge.checkmark", .contracts)
                }
                tile("Items and price list", "\(store.activeCatalogItems.count) item\(store.activeCatalogItems.count == 1 ? "" : "s")", "tag", .prices)
            }
            .padding(.horizontal, 20).padding(.bottom, 12)
        }
        .gardenRootPage()
        .navigationTitle("Reports")
    }

    private func tile(_ title: String, _ value: String, _ icon: String, _ route: GardenRoute) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: icon).font(.system(size: 20, weight: .regular)).foregroundStyle(G.leafT).frame(height: 26)
                Spacer(minLength: 20)
                Text(value).font(G.display(22)).monospacedDigit().foregroundStyle(G.ink).lineLimit(1).minimumScaleFactor(0.6)
                Text(title).font(G.text(14.5)).foregroundStyle(G.mut).lineLimit(1).minimumScaleFactor(0.85).padding(.top, 2)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 126, alignment: .leading)
            .background(G.surf, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(GardenPress())
    }
}

struct GardenVisitsReportView: View {
    @EnvironmentObject private var store: AspireStore
    @State private var month: Date
    @State private var byCustomer = true

    init(month: Date) { _month = State(initialValue: month) }

    var body: some View {
        let data = GardenMonth(store: store, month: month)
        let visits = store.monthlyMaintenanceVisits(in: month)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                GardenMonthSwitch(month: $month).padding(.horizontal, -10)
                Text("\(data.done)").font(G.display(44)).monospacedDigit().foregroundStyle(G.ink).padding(.top, 6)
                Text("of \(data.planned) planned, \(data.rows.count) monthly customers").font(G.text(15)).foregroundStyle(G.mut)
                GardenSegments(options: [(true, "By customer"), (false, "By date")], selection: $byCustomer).padding(.vertical, 18)
                if byCustomer {
                    if data.rows.isEmpty { GardenEmpty(title: "No monthly customers", message: "Add a monthly customer to track visits.") } else {
                        GardenCard(lazy: true) {
                            ForEach(data.rows) { row in
                                NavigationLink(value: GardenRoute.schedule(row.id, month)) {
                                    GardenRow(title: row.customer.name, detail: row.customer.address, value: "\(row.done) of \(row.planned)", note: row.left == 0 ? "All done" : "\(row.left) left", tone: row.left == 0 ? .good : .plain, first: row.id == data.rows.first?.id)
                                }
                                .buttonStyle(GardenPress())
                            }
                        }
                    }
                } else if visits.isEmpty {
                    GardenEmpty(title: "No visits this month", message: "Logged visits appear here with their date and employee.")
                } else {
                    GardenCard(lazy: true) {
                        ForEach(visits) { visit in
                            GardenRow(
                                title: store.customer(id: visit.customerID)?.name ?? "Unknown customer",
                                detail: visit.notes.isEmpty ? visit.workDone : visit.notes,
                                value: GardenDates.day.string(from: visit.date),
                                note: store.employee(id: visit.employeeID)?.name ?? visit.staffName,
                                first: visit.id == visits.first?.id
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .gardenPage("Visits report")
    }
}

struct GardenContractsView: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav

    var body: some View {
        let quotes = store.quotations
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                GardenTitle("Customers by type").padding(.top, 10).padding(.bottom, 10)
                GardenCard {
                    ForEach(CustomerType.allCases) { type in
                        NavigationLink(value: GardenRoute.customers(type)) {
                            GardenRow(
                                title: type.rawValue,
                                detail: type == .monthlyMaintenance ? "Scheduled visits" : (type == .oneTimeJob ? "Single visits and repairs" : "Larger works"),
                                value: "\(store.customers.filter { $0.resolvedType == type }.count)",
                                first: type == CustomerType.allCases.first
                            )
                        }
                        .buttonStyle(GardenPress())
                    }
                }
                GardenTitle("Quotations").padding(.top, 28).padding(.bottom, 10)
                if quotes.isEmpty {
                    GardenEmpty(title: "No quotations yet", message: "Tap New quote to price a job and send it as a PDF.")
                } else {
                    GardenCard(lazy: true) {
                        ForEach(quotes) { quote in
                            NavigationLink(value: GardenRoute.quote(quote.id)) {
                                GardenRow(
                                    title: store.customer(id: quote.customerID)?.name ?? "Unknown customer",
                                    detail: [quote.lineItems.first?.description ?? "", quote.number].filter { !$0.isEmpty }.joined(separator: ", "),
                                    value: store.money(quote.total),
                                    note: quote.convertedInvoiceID != nil ? "Invoiced" : quote.status.rawValue,
                                    tone: quote.status == .accepted ? .good : ((quote.status == .rejected || quote.status == .expired) ? .late : .plain),
                                    first: quote.id == quotes.first?.id
                                )
                            }
                            .buttonStyle(GardenPress())
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 40)
        }
        .gardenPage("Contracts & quotes")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { nav.sheet = .quote } label: { GardenCapsuleLabel(title: "New quote") }.buttonStyle(GardenPress())
            }
        }
    }
}
