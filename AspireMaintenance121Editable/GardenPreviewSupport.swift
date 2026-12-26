#if targetEnvironment(simulator)
import SwiftUI
import UserNotifications

/// Sample records and screen shortcuts for automatic screenshots. Never part of a build for a phone.
enum GardenPreviewSupport {
    static func argument(_ name: String) -> String? {
        let all = ProcessInfo.processInfo.arguments
        guard let i = all.firstIndex(of: name), i + 1 < all.count else { return nil }
        return all[i + 1]
    }
    private static var routed = false

    @MainActor
    static func route(_ nav: GardenNav, store: AspireStore) {
        guard !routed, let screen = argument("-gardenScreen") else { return }
        routed = true
        // The sample records arrive just after the first screen does.
        Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            open(screen, nav, store)
        }
    }

    @MainActor
    private static func open(_ screen: String, _ nav: GardenNav, _ store: AspireStore) {
        let c = store.customers
        let villa = c.first { $0.name == "Villa 14" }?.id ?? c.first?.id ?? UUID()
        switch screen {
        case "visits": nav.tab = .visits
        case "finance": nav.tab = .finance
        case "reports": nav.tab = .reports
        case "settings": nav.tab = .settings
        case "new": nav.sheet = .new
        case "customers": nav.push(.customers(nil))
        case "customer": nav.push(.customer(villa))
        case "schedule": nav.push(.schedule(villa, Date()))
        case "invoices": nav.push(.invoices(.all))
        case "invoice": if let i = store.overdueInvoices().first { nav.push(.invoice(i.id)) }
        case "paid": if let i = store.invoices.first(where: { $0.status == .paid }) { nav.push(.invoice(i.id)) }
        case "receivables": nav.push(.receivables(.outstanding))
        case "expenses": nav.push(.expenses(Date()))
        case "expense": if let e = store.expenses.first { nav.push(.expense(e.id)) }
        case "visitsReport": nav.push(.visitsReport(Date()))
        case "advances": nav.push(.advances)
        case "contracts": nav.push(.contracts)
        case "quote": if let q = store.quotations.first(where: { $0.status == .accepted }) { nav.push(.quote(q.id)) }
        case "prices": nav.push(.prices)
        case "look": nav.push(.look)
        case "homeScreen": nav.push(.homeScreen)
        case "company": nav.push(.company)
        case "bank": nav.push(.bank)
        case "employees": nav.push(.employees)
        case "invoiceSettings": nav.push(.invoiceSettings)
        case "print": nav.push(.print)
        case "email": nav.push(.email)
        case "reminders": nav.push(.reminders)
        case "fCustomer": nav.sheet = .customer
        case "fInvoice": nav.sheet = .invoice
        case "fQuote": nav.sheet = .quote
        case "fExpense": nav.sheet = .expense
        case "fAdvance": nav.sheet = .advance
        case "printEditor": nav.push(.printEditor(.invoice))
        case "tour": Task { await tour(nav, villa: villa) }
        default: break
        }
    }

    /// Writes what iOS is really holding to a file, before and after a visit is finished and one is moved.
    @MainActor
    static func checkReminders(_ store: AspireStore) {
        guard argument("-gardenReminders") != nil else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .provisional])
            var out = "now \(Date())\n"
            func dump(_ label: String) async {
                await VisitReminders.shared.refresh()
                out += "== \(label)\n"
                let waiting = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix("aspire.visit.") }.sorted { $0.identifier < $1.identifier }
                for r in waiting {
                    let when = (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
                    out += "\(r.identifier) | \(when.map { "\($0)" } ?? "never") | \(r.content.title) | \(r.content.body.replacingOccurrences(of: "\n", with: " / "))\n"
                }
            }
            let cal = Calendar.current, tomorrow = cal.date(byAdding: .day, value: 1, to: Date())!
            let left = store.visitSchedules.filter { cal.isDate($0.scheduledAt, inSameDayAs: tomorrow) }
            await dump("at start")
            if let v = left.first {
                _ = store.recordVisitSlot(customerID: v.customerID, slot: v.slot, date: Date(), employeeID: nil)
                await dump("after finishing \(store.customer(id: v.customerID)?.name ?? "?") slot \(v.slot)")
            }
            if let v = left.dropFirst().first, let later = cal.date(byAdding: .day, value: 2, to: v.scheduledAt) {
                _ = store.setVisitSchedule(customerID: v.customerID, slot: v.slot, scheduledAt: later)
                await dump("after moving \(store.customer(id: v.customerID)?.name ?? "?") slot \(v.slot) by 2 days")
            }
            UserDefaults.standard.set(false, forKey: VisitReminderKeys.tomorrowOn)
            UserDefaults.standard.set(9 * 60 + 15, forKey: VisitReminderKeys.todayTime)
            await dump("evening off, morning 9:15")
            UserDefaults.standard.removeObject(forKey: VisitReminderKeys.tomorrowOn)
            UserDefaults.standard.removeObject(forKey: VisitReminderKeys.todayTime)
            let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("reminders.txt")
            try? out.write(to: file, atomically: true, encoding: .utf8)
        }
    }

    /// Walks through the app by itself, for the smoothness recording.
    @MainActor
    private static func tour(_ nav: GardenNav, villa: UUID) async {
        func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
        await wait(1.5)
        for _ in 0..<2 {
            nav.go(.visits); await wait(0.8)
            nav.push(.schedule(villa, Date())); await wait(0.8)
            nav.path.removeLast(); await wait(0.8)
            nav.go(.finance); await wait(0.8)
            nav.go(.home); await wait(1.1)
        }
    }

    static func sample() -> AspireData {
        let cal = Calendar.current, now = Date()
        let start = cal.dateInterval(of: .month, for: now)!.start
        let today = cal.component(.day, from: now), length = cal.range(of: .day, in: .month, for: now)!.count
        func day(_ d: Int, _ h: Int = 9, _ m: Int = 0) -> Date { cal.date(bySettingHour: h, minute: m, second: 0, of: cal.date(byAdding: .day, value: min(max(d, 1), length) - 1, to: start)!)! }
        func ago(_ d: Int) -> Date { cal.date(byAdding: .day, value: -d, to: now)! }

        var data = AspireData.empty
        let staff = ["Rashid", "Imran", "Suresh", "Bilal"].enumerated().map { i, n in
            Employee(name: n, role: ["Gardener", "Gardener", "Irrigation", "Driver"][i], phone: "", email: "", monthlySalary: 2100, joiningDate: ago(600), isActive: true, notes: "")
        }
        data.employees = staff
        let names: [(String, String, Double)] = [("Villa 14", "Al Barsha South", 950), ("Villa 32", "Arabian Ranches", 1100), ("Palm Court Strata", "Dubai Marina", 5600), ("Villa 8", "Jumeirah 3", 950), ("Al Noor Clinic", "Karama", 2000), ("Villa 57", "Mirdif", 1200), ("Garden View Tower", "JVC", 4200), ("Villa 21", "The Springs", 1250), ("Villa 5", "Umm Suqeim", 1400), ("Cedar House Office", "Business Bay", 2500), ("Villa 40", "Al Furjan", 950), ("Villa 11", "The Meadows", 950), ("Villa 63", "Damac Hills", 950), ("Lotus Residence", "Al Nahda", 4800)]
        var customers = names.enumerated().map { i, n in
            Customer(name: n.0, address: n.1, email: "office@example.com", phone: "+971 50 000 00\(10 + i)", monthlyRate: n.2, plannedVisitsPerMonth: 4, notes: i == 0 ? "Gate code at reception" : "", isActive: true, customerType: .monthlyMaintenance)
        }
        customers.append(Customer(name: "Villa 19", address: "Al Barari", email: "", phone: "", monthlyRate: 0, plannedVisitsPerMonth: 0, notes: "", isActive: true, customerType: .oneTimeJob))
        customers.append(Customer(name: "Villa 88", address: "Tilal Al Ghaf", email: "", phone: "", monthlyRate: 0, plannedVisitsPerMonth: 0, notes: "", isActive: true, customerType: .project))
        data.customers = customers

        var visits: [MaintenanceVisit] = [], schedules: [ScheduledMaintenanceVisit] = []
        for (i, c) in customers.prefix(14).enumerated() {
            for slot in 1...4 {
                let d = min(length, 1 + (slot - 1) * 7 + (i * 3) % 7)
                if d < today {
                    visits.append(MaintenanceVisit(customerID: c.id, date: day(d, 8 + i % 8), staffName: staff[i % 3].name, workDone: "Garden maintenance visit \(slot) of 4", notes: ["Hedges and lawn", "", "Lawn and feeding"][(i + slot) % 3], employeeID: staff[i % 3].id, visitNumber: slot))
                } else if (i + slot) % 4 != 0 || d == today {
                    schedules.append(ScheduledMaintenanceVisit(customerID: c.id, slot: slot, scheduledAt: day(d, 8 + i % 9, 30)))
                }
            }
        }
        for (k, i) in [0, 3].enumerated() {
            schedules.removeAll { $0.customerID == customers[i].id && $0.slot == 4 }
            visits.removeAll { $0.customerID == customers[i].id && $0.visitNumber == 4 }
            schedules.append(ScheduledMaintenanceVisit(customerID: customers[i].id, slot: 4, scheduledAt: day(today, 10 + k * 5, 30)))
        }
        visits.removeAll { $0.customerID == customers[6].id && $0.visitNumber == 4 }
        schedules.removeAll { $0.customerID == customers[6].id && $0.slot == 4 }
        visits.append(MaintenanceVisit(customerID: customers[6].id, date: day(today, 8), staffName: "Imran", workDone: "Garden maintenance visit 4 of 4", notes: "", employeeID: staff[1].id, visitNumber: 4))
        data.visits = visits
        data.visitSchedules = schedules

        var invoices: [Invoice] = []
        func invoice(_ i: Int, _ n: Int, _ amount: Double, issued: Int, due: Int, paid: Bool, month: Date) {
            invoices.append(Invoice(number: "ASP-\(n)", customerID: customers[i].id, issueDate: ago(issued), dueDate: ago(-due), serviceMonth: month, lineItems: [InvoiceLineItem(description: "Garden Maintenance Charges (Monthly)", quantity: 1, unitPrice: amount)], status: paid ? .paid : .sent, amountPaid: paid ? amount : 0, notes: "", sentAt: ago(issued), paidAt: paid ? ago(1) : nil, jobType: .monthlyMaintenance))
        }
        for i in 0..<14 where ![10, 11, 12].contains(i) { invoice(i, 1043 + i, names[i].2, issued: 4, due: 10, paid: ![2, 3, 4, 13].contains(i), month: now) }
        let last = cal.date(byAdding: .month, value: -1, to: now)!, older = cal.date(byAdding: .month, value: -2, to: now)!
        invoice(9, 1037, 2700, issued: 19, due: -12, paid: false, month: last)
        invoice(10, 1031, 1500, issued: 25, due: -18, paid: false, month: last)
        invoice(12, 1019, 1500, issued: 51, due: -44, paid: false, month: older)
        invoice(11, 1008, 700, issued: 78, due: -71, paid: false, month: older)
        if let k = invoices.firstIndex(where: { $0.number == "ASP-1045" }) {
            invoices[k].lineItems = [InvoiceLineItem(description: "Garden Maintenance Charges (Monthly)", quantity: 1, unitPrice: 4880), InvoiceLineItem(description: "Palm trimming", quantity: 6, unitPrice: 120, details: "Front courtyard")]
        }
        data.invoices = invoices

        let costs: [(Int, ExpenseCategory, String, Double)] = [(24, .salaries, "Monthly wages", 8400), (21, .plants, "Seasonal flowers", 1540), (19, .fuel, "Van fuel", 1120), (16, .equipment, "Hedge trimmer repair", 980), (9, .fuel, "Van fuel", 840), (7, .plants, "Compost", 800), (2, .vehicle, "Van service", 600)]
        data.expenses = costs.map { Expense(date: day(min($0.0, today)), category: $0.1, vendor: $0.2, amount: $0.3, paymentAccount: "Cash", notes: "") }
        data.advancePayments = [AdvancePayment(customerID: customers[8].id, date: day(min(14, today)), amount: 2000, paymentAccount: "Cash", reference: "", notes: "", employeeID: staff[0].id), AdvancePayment(customerID: customers[7].id, date: day(min(6, today)), amount: 1500, paymentAccount: "Bank", reference: "TR-118", notes: "", employeeID: nil)]
        func quote(_ i: Int, _ n: String, _ title: String, _ amount: Double, _ status: QuotationStatus, _ converted: UUID? = nil) -> Quotation {
            Quotation(number: n, customerID: customers[i].id, jobType: .project, issueDate: day(min(16, today)), validUntil: ago(-20), lineItems: [InvoiceLineItem(description: title, quantity: 1, unitPrice: amount)], discountMode: .none, discountValue: 0, notes: "Half on acceptance, half on completion.", status: status, convertedInvoiceID: converted)
        }
        data.quotations = [quote(13, "ASP-QT-005", "Roof garden", 28500, .accepted), quote(5, "ASP-QT-004", "Irrigation renewal", 6800, .sent), quote(14, "ASP-QT-003", "Palm trimming", 1200, .accepted, invoices.first?.id), quote(15, "ASP-QT-002", "Garden lighting", 2700, .sent)]
        let prices: [(String, String, Double)] = [("Garden maintenance visit", "Per visit", 240), ("Palm trimming", "Per tree", 120), ("Irrigation repair", "Per hour", 150), ("Seasonal flowers", "Per tray", 45)]
        data.bankAccounts = [BankAccount(label: "Main account", bankName: "Sample Bank", accountHolderName: "Aspire Garden", accountNumber: "000000", iban: "AE00 SAMPLE", swiftCode: "SAMPLE", currencyCode: "AED", isDefault: true)]
        data.catalogItems = prices.map { CatalogItem(name: $0.0, details: "", unit: $0.1, unitPrice: $0.2, category: "Garden", isActive: true) }
        return data
    }
}

/// Opens one of the smaller windows directly, for screenshots.
struct GardenPreviewWindow: ViewModifier {
    @EnvironmentObject private var store: AspireStore
    @State private var shown = false
    @State private var pdf = InvoicePDFSettings.aspireDefault
    private var name: String? { GardenPreviewSupport.argument("-gardenWindow") }

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard name != nil else { return }
                Task {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    shown = true
                }
            }
            .sheet(isPresented: $shown) { window }
    }

    @ViewBuilder private var window: some View {
        switch name {
        case "pSettings": NavigationStack { SettingsView() }
        case "pCompany": NavigationStack { CompanyInformationSettingsView() }
        case "pInvoice": NavigationStack { InvoiceSettingsView() }
        case "pBank": NavigationStack { BankAccountsSettingsView() }
        case "pEmployees": NavigationStack { EmployeesSettingsView() }
        case "pPrices": NavigationStack { PriceBookView() }
        case "pPrint": NavigationStack { PrintCenterView() }
        case "pReminders": NavigationStack { VisitReminderSettingsView() }
        case "pEmail": NavigationStack { EmailAndDataSettingsView() }
        case "pLayout": DocumentReportCenterView(kind: .invoice)
        case "pCustomer": CustomerEditorView()
        case "pQuote": QuotationEditorView()
        case "bank": BankAccountEditorView(existing: store.bankAccounts.first)
        case "employee": EmployeeEditorView(existing: store.employees.first)
        case "price": CatalogItemEditorView(existing: store.catalogItems.first)
        case "zone": PDFZoneEditorView(documentKind: .invoice, zone: .paymentStatus, settings: $pdf)
        case "logo": PDFLogoEditorView(documentKind: .invoice, settings: $pdf)
        case "payment": if let i = store.overdueInvoices().first { PaymentEntryView(invoice: i) }
        case "edit": if let i = store.overdueInvoices().first { AspireInvoiceEditorView(invoice: i, onSaved: { _ in }) }
        case "refund": if let e = store.expenses.first { ExpenseRefundEditorView(expense: e) }
        case "visit": if let c = store.customers.first { VisitEditorView(customer: c) }
        case "bulk": BulkInvoiceGeneratorView()
        case "convert": if let q = store.quotations.first { QuotationInvoiceConversionView(quotation: q) { _ in } }
        default: Text("No window called that")
        }
    }
}

struct GardenPreviewScroll: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *), GardenPreviewSupport.argument("-gardenEnd") != nil {
            content.defaultScrollAnchor(.bottom)
        } else {
            content
        }
    }
}
#endif
