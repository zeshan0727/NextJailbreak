import SwiftUI

// MARK: - Visits

struct GardenVisitsView: View {
    enum Filter: Hashable { case all, pending, completed }
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav
    @State private var filter: Filter = .all

    var body: some View {
        let month = GardenMonth(store: store, month: nav.month)
        let rows = month.rows.filter { row in
            switch filter {
            case .all: return true
            case .pending: return row.left > 0
            case .completed: return row.left == 0
            }
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                GardenMonthSwitch(month: $nav.month).padding(.horizontal, -10)
                HStack(spacing: 0) {
                    stat(month.done, "Done", G.leafT)
                    stat(month.left, "Pending", G.ink)
                    stat(month.planned, "Planned", G.ink)
                }
                .padding(.top, 6)
                GardenSegments(options: [(.all, "All"), (.pending, "Pending"), (.completed, "Completed")], selection: $filter)
                    .padding(.top, 16).padding(.bottom, 6)
                if rows.isEmpty {
                    GardenEmpty(
                        title: month.rows.isEmpty ? "No monthly customers" : (filter == .pending ? "Every visit is done" : "None finished yet"),
                        message: month.rows.isEmpty ? "Add a monthly customer to start tracking visits." : (filter == .pending ? "There is nothing left to do this month." : "Customers appear here once all their visits are done.")
                    )
                }
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        NavigationLink(value: GardenRoute.schedule(row.id, nav.month)) { GardenVisitRow(row: row) }
                            .buttonStyle(GardenPress())
                    }
                }
            }
            .padding(.horizontal, 20)
        }
        .gardenRootPage()
        .navigationTitle("Visits")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink(value: GardenRoute.customers(nil)) { GardenCapsuleLabel(title: "Customers", filled: false) }
            }
        }
    }

    private func stat(_ value: Int, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(value)").font(G.display(34)).monospacedDigit().foregroundStyle(color)
            Text(label).font(G.text(14.5)).foregroundStyle(G.mut)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct GardenVisitRow: View {
    let row: GardenMonth.Row
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.customer.name).font(G.text(16, .semibold)).foregroundStyle(G.ink).lineLimit(1)
                    Text(detail).font(G.text(13.5)).foregroundStyle(G.mut).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                SproutRow(done: row.done, total: row.planned)
                Text("\(row.done)/\(row.planned)").font(G.text(15, .semibold)).monospacedDigit().foregroundStyle(G.ink)
                    .frame(minWidth: 30, alignment: .trailing)
            }
            .frame(minHeight: 73)
            GardenLine()
        }
    }
    private var detail: String {
        if let next = row.next { return "Next \(GardenDates.dayTime.string(from: next.scheduledAt))" }
        return row.customer.address.isEmpty ? (row.left == 0 ? "All done" : "No date yet") : row.customer.address
    }
}

enum GardenDates {
    static let day: DateFormatter = make("d MMM")
    static let dayTime: DateFormatter = make("EEE d MMM, HH:mm")
    static let long: DateFormatter = make("d MMM yyyy")
    static let time: DateFormatter = make("HH:mm")
    private static func make(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.dateFormat = format
        return f
    }
}

// MARK: - One customer's month

struct GardenScheduleView: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav
    let customerID: UUID
    let month: Date

    @State private var visitDate = Date()
    @State private var employeeID: UUID?
    @State private var notes = ""
    @State private var planSlot = 1
    @State private var planDate = Date()

    private var planned: Int { max(1, store.customer(id: customerID)?.plannedVisitsPerMonth ?? 1) }

    var body: some View {
        if let customer = store.customer(id: customerID) {
            let slots = store.visitAssignments(for: customerID, in: month)
            let open = (1...planned).filter { slots[$0] == nil }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text([customer.address, DateFormatter.monthAndYear.string(from: month)].filter { !$0.isEmpty }.joined(separator: ", "))
                        .font(G.text(15)).foregroundStyle(G.mut)

                    sproutBed(slots: slots)
                        .padding(.top, 16)
                    Text(helpText(slots: slots, open: open))
                        .font(G.text(14.5)).foregroundStyle(G.mut).padding(.top, 12)

                    if !open.isEmpty {
                        GardenCard {
                            DatePicker("Visit date", selection: $visitDate).frame(minHeight: 56)
                            GardenLine()
                            employeePicker.frame(minHeight: 56)
                            GardenLine()
                            TextField("Notes, for example hedges or feeding", text: $notes, axis: .vertical).lineLimit(1...4)
                                .frame(minHeight: 56)
                        }
                        .font(G.text(16)).foregroundStyle(G.ink)
                        .padding(.top, 20)
                        GardenPrimaryButton(title: "Log visit") { if let slot = open.first { complete(slot) } }
                            .padding(.top, 16)

                        GardenTitle("Plan a visit").padding(.top, 30).padding(.bottom, 10)
                        GardenCard {
                            HStack {
                                Text("Which visit")
                                Spacer()
                                Picker("Which visit", selection: $planSlot) {
                                    ForEach(open, id: \.self) { Text(planLabel($0)).tag($0) }
                                }
                                .labelsHidden()
                            }
                            .frame(minHeight: 56)
                            GardenLine()
                            DatePicker("Date and time", selection: $planDate).frame(minHeight: 56)
                        }
                        .font(G.text(16)).foregroundStyle(G.ink)
                        HStack(spacing: 10) {
                            GardenSoftButton(title: "Save date") { savePlan() }
                            if store.scheduledVisit(for: customerID, slot: planSlot, in: month) != nil {
                                GardenSoftButton(title: "Remove date") {
                                    store.removeVisitSchedule(customerID: customerID, slot: planSlot, in: month)
                                    nav.say("Date removed")
                                }
                            }
                        }
                        .padding(.top, 12)
                    }

                    if !slots.isEmpty {
                        GardenTitle("Done this month").padding(.top, 30).padding(.bottom, 10)
                        GardenCard {
                            ForEach(Array(slots.keys.sorted().enumerated()), id: \.element) { index, slot in
                                if let visit = slots[slot] {
                                    GardenRow(
                                        title: visit.notes.isEmpty ? "\(VisitOrdinal.text(slot)) visit" : visit.notes,
                                        detail: store.employee(id: visit.employeeID)?.name ?? visit.staffName,
                                        value: GardenDates.day.string(from: visit.date),
                                        note: GardenDates.time.string(from: visit.date),
                                        first: index == 0
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .gardenPage(customer.name)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink(value: GardenRoute.customer(customerID)) { GardenCapsuleLabel(title: "Customer", filled: false) }
                }
            }
            .onAppear(perform: start)
            .onChange(of: planSlot) { _ in syncPlan() }
            .onChange(of: open) { list in
                if !list.contains(planSlot), let first = list.first { planSlot = first }
            }
        } else {
            GardenEmpty(title: "Customer not found", message: "This customer is no longer in the app.").gardenPage("Visits")
        }
    }

    private func sproutBed(slots: [Int: MaintenanceVisit]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: min(4, planned))
        return LazyVGrid(columns: columns, spacing: 16) {
            ForEach(1...planned, id: \.self) { slot in
                let visit = slots[slot]
                Button { if visit == nil { complete(slot) } } label: {
                    VStack(spacing: 2) {
                        ZStack(alignment: .bottom) {
                            SproutShape(part: .seed).stroke(Color(red: 0.706, green: 0.812, blue: 0.722), lineWidth: 2)
                                .opacity(visit == nil ? 1 : 0)
                            ZStack {
                                SproutShape(part: .stem).stroke(G.blade, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                SproutShape(part: .leaves).fill(G.blade)
                            }
                            .scaleEffect(visit == nil ? 0.01 : 1, anchor: UnitPoint(x: 0.5, y: 0.913))
                            .opacity(visit == nil ? 0 : 1)
                            Rectangle().fill(G.ground).frame(height: 2).padding(.bottom, 7)
                        }
                        .frame(height: 92)
                        .animation(G.spring(0.62, 0.62), value: visit == nil)
                        Text(slotTitle(slot, visit)).font(G.text(14.5, .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(slotDetail(slot, visit)).font(G.text(12.5)).foregroundStyle(G.pineText).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(GardenPress())
                .accessibilityLabel("\(VisitOrdinal.text(slot)) visit, \(visit == nil ? "still to do" : "done")")
                .accessibilityHint(visit == nil ? "Logs this visit with the date and employee below" : "")
            }
        }
        .padding(.horizontal, 10).padding(.top, 18).padding(.bottom, 16)
        .background(G.pine, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var employeePicker: some View {
        HStack {
            Text("Job done by")
            Spacer()
            Picker("Job done by", selection: $employeeID) {
                Text("Not set").tag(UUID?.none)
                ForEach(store.activeEmployees) { Text($0.name).tag(Optional($0.id)) }
            }
            .labelsHidden()
        }
    }

    private func slotTitle(_ slot: Int, _ visit: MaintenanceVisit?) -> String {
        if let visit { return GardenDates.day.string(from: visit.date) }
        if let date = store.scheduledVisit(for: customerID, slot: slot, in: month)?.scheduledAt { return GardenDates.day.string(from: date) }
        return VisitOrdinal.text(slot)
    }
    private func slotDetail(_ slot: Int, _ visit: MaintenanceVisit?) -> String {
        if let visit {
            let name = store.employee(id: visit.employeeID)?.name ?? visit.staffName
            return name.isEmpty ? "Done" : name
        }
        if let date = store.scheduledVisit(for: customerID, slot: slot, in: month)?.scheduledAt { return GardenDates.time.string(from: date) }
        return "No date"
    }
    private func planLabel(_ slot: Int) -> String {
        if let date = store.scheduledVisit(for: customerID, slot: slot, in: month)?.scheduledAt {
            return "\(VisitOrdinal.text(slot)), \(GardenDates.day.string(from: date))"
        }
        return VisitOrdinal.text(slot)
    }
    private func helpText(slots: [Int: MaintenanceVisit], open: [Int]) -> String {
        open.isEmpty ? "All \(planned) visits are done this month." : "\(min(slots.count, planned)) of \(planned) visits done. Tap a seed to log that visit."
    }

    // MARK: Actions

    private func start() {
        visitDate = VisitDateDefaults.date(in: month)
        let slots = store.visitAssignments(for: customerID, in: month)
        if let first = (1...planned).first(where: { slots[$0] == nil }) { planSlot = first }
        syncPlan()
    }

    private func syncPlan() {
        if let existing = store.scheduledVisit(for: customerID, slot: planSlot, in: month) {
            planDate = existing.scheduledAt
            return
        }
        let calendar = Calendar.current
        if calendar.isDate(month, equalTo: Date(), toGranularity: .month) {
            planDate = calendar.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
        } else {
            let start = calendar.dateInterval(of: .month, for: month)?.start ?? month
            planDate = calendar.date(byAdding: .hour, value: 9, to: start) ?? start
        }
    }

    private func complete(_ slot: Int) {
        let text = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard store.recordVisitSlot(customerID: customerID, slot: slot, date: visitDate, employeeID: employeeID, notes: text) else { return }
        notes = ""
        G.success()
        let id = customerID, date = visitDate
        nav.say("\(VisitOrdinal.text(slot)) visit logged") {
            if let visit = store.visitAssignments(for: id, in: date)[slot] { store.removeVisit(visit.id) }
        }
    }

    private func savePlan() {
        guard store.setVisitSchedule(customerID: customerID, slot: planSlot, scheduledAt: planDate) else { return }
        G.success()
        nav.say("Planned for \(GardenDates.dayTime.string(from: planDate))")
    }
}

struct GardenSoftButton: View {
    let title: String
    var strong = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(G.text(15.5, .bold)).foregroundStyle(strong ? G.onLeaf : G.ink)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(strong ? G.leaf : G.surf, in: Capsule())
        }
        .buttonStyle(GardenPress())
    }
}

// MARK: - Customers

struct GardenCustomersView: View {
    @EnvironmentObject private var store: AspireStore
    @State private var type: CustomerType?
    @State private var searchText = ""
    @State private var adding = false

    init(type: CustomerType? = nil) { _type = State(initialValue: type) }

    private var customers: [Customer] {
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.customers.filter { c in
            (type == nil || c.resolvedType == type) &&
            (term.isEmpty || c.name.localizedCaseInsensitiveContains(term) || c.email.localizedCaseInsensitiveContains(term) ||
             c.phone.localizedCaseInsensitiveContains(term) || c.address.localizedCaseInsensitiveContains(term))
        }
    }

    var body: some View {
        let month = Dictionary(GardenMonth(store: store, month: Date()).rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let list = customers
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(store.activeCustomers.count) active").font(G.text(15)).foregroundStyle(G.mut)
                GardenSegments(options: [(CustomerType?.none, "All"), (.monthlyMaintenance, "Monthly"), (.oneTimeJob, "One-time"), (.project, "Project")], selection: $type)
                    .padding(.vertical, 16)
                if list.isEmpty {
                    GardenEmpty(title: searchText.isEmpty ? "No customers yet" : "No match", message: searchText.isEmpty ? "Tap Add to create your first customer." : "Try another name, phone or address.")
                } else {
                    GardenCard(lazy: true) {
                        ForEach(list) { c in
                            NavigationLink(value: GardenRoute.customer(c.id)) {
                                GardenRow(
                                    title: c.name,
                                    detail: detail(c),
                                    value: month[c.id].map { "\($0.done) of \($0.planned)" } ?? "",
                                    note: note(c, tracked: month[c.id] != nil),
                                    first: c.id == list.first?.id
                                )
                            }
                            .buttonStyle(GardenPress())
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .gardenPage("Customers")
        .searchable(text: $searchText, prompt: "Name, phone, address or email")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { adding = true } label: { GardenCapsuleLabel(title: "Add") }.buttonStyle(GardenPress())
            }
        }
        .sheet(isPresented: $adding) { CustomerEditorView() }
    }

    private func detail(_ c: Customer) -> String {
        let kind = c.resolvedType == .monthlyMaintenance ? "monthly" : (c.resolvedType == .oneTimeJob ? "one-time" : "project")
        return c.address.isEmpty ? kind.capitalized : "\(c.address), \(kind)"
    }
    private func note(_ c: Customer, tracked: Bool) -> String {
        if c.resolvedArchived { return "Archived" }
        if !c.isActive { return "Inactive" }
        return tracked ? "visits" : ""
    }
}

struct GardenCustomerView: View {
    @EnvironmentObject private var store: AspireStore
    @EnvironmentObject private var nav: GardenNav
    @Environment(\.openURL) private var openURL
    let customerID: UUID
    @State private var editing = false
    @State private var logging = false
    @State private var invoicing = false
    @State private var collecting = false
    @State private var confirmArchive = false
    @State private var confirmDelete = false

    var body: some View {
        if let customer = store.customer(id: customerID) {
            let monthly = customer.resolvedType == .monthlyMaintenance
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(summary(customer)).font(G.text(15)).foregroundStyle(G.mut)

                    if monthly && customer.isActive && !customer.resolvedArchived {
                        NavigationLink(value: GardenRoute.schedule(customerID, Date())) {
                            HStack {
                                SproutRow(done: store.completedVisitCount(for: customerID, in: Date()), total: max(1, customer.plannedVisitsPerMonth))
                                Spacer()
                                Text("\(store.completedVisitCount(for: customerID, in: Date())) of \(customer.plannedVisitsPerMonth) this month")
                                    .font(G.text(15, .semibold)).foregroundStyle(G.ink)
                            }
                            .padding(16)
                            .background(G.surf, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(GardenPress())
                        .padding(.top, 16)
                    }

                    HStack(spacing: 8) {
                        if monthly { tile("Log visit", "calendar.badge.plus") { logging = true } }
                        tile("Invoice", "doc.text") { invoicing = true }
                        tile("Advance", "banknote") { collecting = true }
                    }
                    .padding(.top, 16)

                    contact(customer)

                    if monthly {
                        let visits = Array(store.visits(for: customerID).prefix(6))
                        GardenTitle("Recent visits").padding(.top, 28).padding(.bottom, 10)
                        if visits.isEmpty { quiet("No visits recorded yet.") } else {
                            GardenCard {
                                ForEach(visits) { visit in
                                    GardenRow(
                                        title: visit.notes.isEmpty ? visit.workDone : visit.notes,
                                        detail: store.employee(id: visit.employeeID)?.name ?? visit.staffName,
                                        value: GardenDates.day.string(from: visit.date),
                                        note: "Done", tone: .good, first: visit.id == visits.first?.id
                                    )
                                }
                            }
                        }
                    }

                    let invoices = Array(store.invoices(for: customerID).prefix(8))
                    GardenTitle("Invoices").padding(.top, 28).padding(.bottom, 10)
                    if invoices.isEmpty { quiet("No invoices yet.") } else {
                        GardenCard {
                            ForEach(invoices) { invoice in
                                NavigationLink(value: GardenRoute.invoice(invoice.id)) {
                                    GardenInvoiceRow(invoice: invoice, title: DateFormatter.monthAndYear.string(from: invoice.serviceMonth), first: invoice.id == invoices.first?.id)
                                }
                                .buttonStyle(GardenPress())
                            }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 40)
            }
            .gardenPage(customer.name)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Menu {
                        let active = customer.isActive && !customer.resolvedArchived
                        Button {
                            if customer.resolvedArchived { store.setCustomerArchived(customerID, archived: false) }
                            store.setCustomerActive(customerID, active: !active)
                        } label: { Label(active ? "Set inactive" : "Set active", systemImage: active ? "pause.circle" : "checkmark.circle") }
                        Button {
                            if customer.resolvedArchived { store.setCustomerArchived(customerID, archived: false) } else { confirmArchive = true }
                        } label: { Label(customer.resolvedArchived ? "Restore" : "Archive", systemImage: "archivebox") }
                        Divider()
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete customer", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).foregroundStyle(G.ink)
                            .frame(width: 38, height: 38).background(G.surf, in: Circle())
                    }
                    .accessibilityLabel("More")
                    Button { editing = true } label: { GardenCapsuleLabel(title: "Edit") }.buttonStyle(GardenPress())
                }
            }
            .sheet(isPresented: $editing) { CustomerEditorView(existing: customer) }
            .sheet(isPresented: $logging) { VisitEditorView(customer: customer) }
            .sheet(isPresented: $invoicing) {
                if monthly { QuickInvoiceView(customer: customer) } else { ManualInvoiceView(preselectedCustomer: customer) }
            }
            .sheet(isPresented: $collecting) { AdvancePaymentEditorView(preselectedCustomer: customer) }
            .confirmationDialog("Archive \(customer.name)?", isPresented: $confirmArchive, titleVisibility: .visible) {
                Button("Archive", role: .destructive) { store.setCustomerArchived(customerID, archived: true) }
            } message: { Text("The history stays, but the customer leaves your active lists.") }
            .confirmationDialog("Delete \(customer.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete customer, visits and invoices", role: .destructive) {
                    if !nav.path.isEmpty { nav.path.removeLast() }
                    store.deleteCustomers(at: IndexSet(integer: 0), from: [customer])
                }
            } message: { Text("This also deletes all of this customer's visits and invoices. It can't be undone. Archive keeps the history instead.") }
        } else {
            GardenEmpty(title: "Customer not found", message: "This customer is no longer in the app.").gardenPage("Customer")
        }
    }

    private func summary(_ c: Customer) -> String {
        var parts = [String]()
        if c.resolvedType == .monthlyMaintenance {
            parts.append("\(c.plannedVisitsPerMonth) visits a month")
            parts.append(store.money(c.monthlyRate))
        } else { parts.append(c.resolvedType.rawValue) }
        if c.resolvedArchived { parts.append("archived") } else if !c.isActive { parts.append("inactive") }
        let due = store.outstanding(for: c.id)
        if due > 0 { parts.append("\(store.money(due)) unpaid") }
        return parts.joined(separator: ", ")
    }

    private func tile(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium)).frame(height: 24)
                Text(title).font(G.text(14.5, .semibold))
            }
            .foregroundStyle(G.ink)
            .frame(maxWidth: .infinity, minHeight: 76)
            .background(G.soft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(GardenPress())
    }

    @ViewBuilder private func contact(_ c: Customer) -> some View {
        let digits = c.phone.filter { $0.isNumber || $0 == "+" }
        if !(c.phone.isEmpty && c.email.isEmpty && c.address.isEmpty && c.notes.isEmpty) {
            GardenTitle("Contact and site").padding(.top, 28).padding(.bottom, 10)
            GardenCard {
                VStack(spacing: 0) {
                    if !c.phone.isEmpty { line("Phone", c.phone, link: URL(string: "tel:\(digits)")) }
                    if !c.email.isEmpty { line("Email", c.email, link: URL(string: "mailto:\(c.email)")) }
                    if !c.address.isEmpty { line("Address", c.address, link: nil) }
                    if !c.notes.isEmpty { line("Notes", c.notes, link: nil) }
                }
                .padding(.vertical, 8)
            }
        }
    }

    private func line(_ label: String, _ value: String, link: URL?) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(label).font(G.text(14.5)).foregroundStyle(G.mut).frame(width: 66, alignment: .leading)
            if let link {
                Button(value) { openURL(link) }.font(G.text(15.5, .semibold)).foregroundStyle(G.leafT)
            } else {
                Text(value).font(G.text(15.5)).foregroundStyle(G.ink).textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(G.text(15)).foregroundStyle(G.mut)
    }
}
