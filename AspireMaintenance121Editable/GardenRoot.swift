import SwiftUI

// MARK: - Where you can go

enum GardenTab: Int, CaseIterable, Identifiable {
    case home, visits, finance, reports, settings
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .home: return "Home"
        case .visits: return "Visits"
        case .finance: return "Finance"
        case .reports: return "Reports"
        case .settings: return "Settings"
        }
    }
    var icon: String {
        switch self {
        case .home: return "house"
        case .visits: return "calendar"
        case .finance: return "creditcard"
        case .reports: return "chart.bar"
        case .settings: return "slider.horizontal.3"
        }
    }
}

enum GardenRoute: Hashable {
    case customers(CustomerType?)
    case customer(UUID)
    case schedule(UUID, Date)
    case invoices(GardenInvoiceFilter)
    case invoice(UUID)
    case receivables(ReceivableDashboardKind)
    case expenses(Date)
    case expense(UUID)
    case visitsReport(Date)
    case advances
    case contracts
    case quote(UUID)
    case prices
    case printEditor(PrintDocumentKind)
    case look, homeScreen, company, bank, employees, invoiceSettings, print, reminders, email
}

enum GardenSheet: String, Identifiable {
    case new, customer, quote, invoice, expense, advance, monthlyInvoices
    var id: String { rawValue }
}

struct GardenToast: Identifiable {
    let id = UUID()
    let text: String
    var undo: (() -> Void)?
}

@MainActor
final class GardenNav: ObservableObject {
    @Published var tab: GardenTab = .home
    @Published var path: [GardenRoute] = []
    @Published var sheet: GardenSheet?
    @Published var toast: GardenToast?
    @Published var month = Date()
    private(set) var direction: CGFloat = 1
    var afterSheet: (() -> Void)?
    private var toastTask: Task<Void, Never>?

    func go(_ next: GardenTab) {
        guard next != tab else { return }
        direction = next.rawValue > tab.rawValue ? 1 : -1
        G.tick()
        withAnimation(G.calm ? nil : .easeOut(duration: 0.24)) {
            path = []
            tab = next
        }
    }

    func push(_ route: GardenRoute) { path.append(route) }

    func say(_ text: String, undo: (() -> Void)? = nil) {
        toastTask?.cancel()
        withAnimation(G.spring(0.36, 0.78)) { toast = GardenToast(text: text, undo: undo) }
        UIAccessibility.post(notification: .announcement, argument: text)
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: undo == nil ? 2_200_000_000 : 4_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(G.calm ? nil : .easeIn(duration: 0.2)) { self?.toast = nil }
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        withAnimation(G.calm ? nil : .easeIn(duration: 0.18)) { toast = nil }
    }
}

// MARK: - Shell

struct GardenRootView: View {
    @EnvironmentObject private var store: AspireStore
    @StateObject private var nav = GardenNav()

    var body: some View {
        ZStack(alignment: .bottom) {
            G.bg.ignoresSafeArea()

            NavigationStack(path: $nav.path) {
                root
                    .navigationDestination(for: GardenRoute.self) { route in
                        GardenDestination(route: route)
                            .font(G.text(16))
                            .navigationBarBackButtonHidden(true)
                            .toolbar { ToolbarItem(placement: .navigationBarLeading) { GardenBackButton() } }
                    }
            }
            .id(nav.tab)
            .transition(.asymmetric(insertion: .offset(x: 26 * nav.direction).combined(with: .opacity), removal: .opacity))
            .tint(G.leafT)

            GardenTabBar()
                .offset(y: nav.path.isEmpty ? 0 : 150)
                .opacity(nav.path.isEmpty ? 1 : 0)
                .animation(G.spring(0.38, 0.86), value: nav.path.isEmpty)
                .ignoresSafeArea(.keyboard, edges: .bottom)

            toast
        }
        .environmentObject(nav)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sheet(item: $nav.sheet, onDismiss: {
            let next = nav.afterSheet
            nav.afterSheet = nil
            next?()
        }) { sheet in
            GardenSheetHost(sheet: sheet).environmentObject(nav).tint(G.leafT)
        }
        .onReceive(VisitReminders.shared.$openVisits) { open in
            guard open else { return }
            nav.sheet = nil
            nav.path = []
            nav.month = Date()
            nav.go(.visits)
            DispatchQueue.main.async { VisitReminders.shared.openVisits = false }
        }
        #if targetEnvironment(simulator)
        .onAppear { GardenPreviewSupport.route(nav, store: store) }
        .modifier(GardenPreviewWindow())
        #endif
    }

    @ViewBuilder private var root: some View {
        switch nav.tab {
        case .home: GardenHomeView()
        case .visits: GardenVisitsView()
        case .finance: GardenFinanceView()
        case .reports: GardenReportsView()
        case .settings: GardenSettingsView()
        }
    }

    @ViewBuilder private var toast: some View {
        if let toast = nav.toast {
            HStack(spacing: 14) {
                Text(toast.text).font(G.text(15, .semibold)).foregroundStyle(.white).lineLimit(2)
                if let undo = toast.undo {
                    Button("Undo") { undo(); nav.dismissToast() }
                        .font(G.text(15, .bold)).foregroundStyle(G.blade)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 46)
            .background(Color(red: 0.063, green: 0.137, blue: 0.102), in: Capsule())
            .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
            .padding(.bottom, nav.path.isEmpty ? 84 : 14)
            .padding(.horizontal, 20)
            .transition(G.calm ? .opacity : .offset(y: 24).combined(with: .opacity))
            .id(toast.id)
        }
    }
}

struct GardenTabBar: View {
    @EnvironmentObject private var nav: GardenNav

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { geo in
                let w = (geo.size.width - 10) / CGFloat(GardenTab.allCases.count)
                ZStack(alignment: .leading) {
                    Capsule().fill(G.barPick)
                        .frame(width: w, height: 52)
                        .offset(x: 5 + w * CGFloat(nav.tab.rawValue))
                        .animation(G.spring(0.4, 0.74), value: nav.tab)
                    HStack(spacing: 0) {
                        ForEach(GardenTab.allCases) { tab in
                            let on = tab == nav.tab
                            Button { nav.go(tab) } label: {
                                VStack(spacing: 3) {
                                    Image(systemName: tab.icon).font(.system(size: 18, weight: .medium)).frame(height: 23)
                                    Text(tab.title).font(.custom("AspireSans-SemiBold", fixedSize: 11)).lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .foregroundStyle(on ? G.leafT : G.mut)
                                .frame(width: w, height: 62)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(GardenPress())
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 5)
                }
                .frame(height: 62)
            }
            .frame(height: 62)
            .background(G.bar, in: Capsule())
            .shadow(color: .black.opacity(0.14), radius: 14, y: 6)

            Button { nav.sheet = .new } label: {
                Image(systemName: "plus").font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(G.onLeaf)
                    .frame(width: 62, height: 62)
                    .background(G.leaf, in: Circle())
            }
            .buttonStyle(GardenPress())
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            .accessibilityLabel("New")
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
        .accessibilityElement(children: .contain)
    }
}

/// Room for the floating bar at the end of the five main screens.
extension View {
    func gardenRootPage() -> some View {
        self.safeAreaInset(edge: .bottom) { Color.clear.frame(height: 78) }
            .background(G.bg.ignoresSafeArea())
    }
    func gardenPage(_ title: String) -> some View {
        self.background(G.bg.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
    }
}

// MARK: - Screens and sheets

struct GardenDestination: View {
    let route: GardenRoute
    var body: some View {
        switch route {
        case .customers(let type): GardenCustomersView(type: type)
        case .customer(let id): GardenCustomerView(customerID: id)
        case .schedule(let id, let month): GardenScheduleView(customerID: id, month: month)
        case .invoices(let filter): GardenInvoicesView(filter: filter)
        case .invoice(let id): InvoiceDetailView(invoiceID: id)
        case .receivables(let kind): GardenReceivablesView(kind: kind)
        case .expenses(let month): GardenExpensesView(month: month)
        case .expense(let id): ExpenseDetailView(expenseID: id)
        case .visitsReport(let month): GardenVisitsReportView(month: month)
        case .advances: GardenAdvancesView()
        case .contracts: GardenContractsView()
        case .quote(let id): QuotationDetailView(quotationID: id)
        case .prices: PriceBookView()
        case .look: GardenLookView()
        case .homeScreen: GardenHomeSettingsView()
        case .company: CompanyInformationSettingsView()
        case .bank: BankAccountsSettingsView()
        case .employees: EmployeesSettingsView()
        case .invoiceSettings: InvoiceSettingsView()
        case .print: PrintCenterView()
        case .reminders: VisitReminderSettingsView()
        case .printEditor(let kind): DocumentReportCenterView(kind: kind, embedded: true)
        case .email: EmailAndDataSettingsView()
        }
    }
}

struct GardenSheetHost: View {
    let sheet: GardenSheet
    var body: some View {
        switch sheet {
        case .new: GardenNewSheet()
        case .customer: CustomerEditorView()
        case .quote: QuotationEditorView()
        case .invoice: ManualInvoiceView()
        case .expense: ExpenseEditorView()
        case .advance: AdvancePaymentEditorView()
        case .monthlyInvoices: BulkInvoiceGeneratorView()
        }
    }
}

struct GardenNewSheet: View {
    @EnvironmentObject private var nav: GardenNav

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("New").font(G.display(25)).foregroundStyle(G.ink).padding(.top, 30).padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)
            row("Customer", "Name, place, plan", "person.badge.plus") { nav.sheet = .customer }
            row("Quotation", "Items and discount", "text.badge.checkmark") { nav.sheet = .quote }
            row("Invoice", "Manual or from price list", "doc.text") { nav.sheet = .invoice }
            row("Visit", "Log or plan", "calendar.badge.plus") { nav.go(.visits) }
            row("Payment", "Against an invoice", "banknote") { nav.push(.invoices(.unpaid)) }
            row("Expense", "Fuel, plants, labour", "fuelpump") { nav.sheet = .expense }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(G.surf.ignoresSafeArea())
        .presentationDetents([.height(468)])
        .presentationDragIndicator(.visible)
    }

    private func row(_ title: String, _ detail: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button {
            nav.afterSheet = action
            nav.sheet = nil
        } label: {
            VStack(spacing: 0) {
                GardenLine()
                HStack(spacing: 16) {
                    Image(systemName: icon).font(.system(size: 20, weight: .regular)).foregroundStyle(G.leafT).frame(width: 28)
                    Text(title).font(G.text(17, .semibold)).foregroundStyle(G.ink)
                    Spacer()
                    Text(detail).font(G.text(14.5)).foregroundStyle(G.mut)
                }
                .frame(minHeight: 60)
            }
        }
        .buttonStyle(GardenPress())
    }
}
