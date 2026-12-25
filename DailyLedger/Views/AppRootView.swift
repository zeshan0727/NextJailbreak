import SwiftUI

enum AppTab: String, Hashable, CaseIterable {
    case home, budget, ledger, reports, settings

    var title: String {
        switch self {
        case .home: return "Home"
        case .budget: return "Budget"
        case .ledger: return "Ledger"
        case .reports: return "Reports"
        case .settings: return "Settings"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .budget: return "chart.pie.fill"
        case .ledger: return "list.bullet.rectangle"
        case .reports: return "chart.bar.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

private struct AddSheet: Identifiable {
    let id = UUID()
    let type: TransactionType
}

struct AppRootView: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: AppTab = .home
    @State private var addSheet: AddSheet?
    @State private var showingTransfer = false
    @AppStorage("DailyLedgerTabOrder") private var tabOrder = LedgerTabOrder.defaultValue

    var body: some View {
        ZStack(alignment: .bottom) {
            PersistentTabHost(
                selectedTab: $selectedTab,
                store: store,
                onAdd: presentAdd,
                onTransfer: { showingTransfer = true }
            )
            .ignoresSafeArea()
            FloatingTabBar(tabs: LedgerTabOrder.resolve(tabOrder), selection: $selectedTab)
        }
        // The tab bar stays behind the keyboard instead of jumping above it.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .sheet(item: $addSheet) { sheet in
            RecordFlowView(type: sheet.type)
                .environmentObject(store)
        }
        .sheet(isPresented: $showingTransfer) {
            RecordFlowView(type: .transfer)
                .environmentObject(store)
        }
        .onAppear(perform: consumeShortcutRequest)
        .onOpenURL { url in
            guard url.scheme == "dailyledger", url.host == "budget-upcoming" else { return }
            selectedTab = .budget
        }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            consumeShortcutRequest()
        }
        .alert("Next Ledger", isPresented: errorBinding) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "Unknown error")
        }
        .overlay(alignment: .top) { RecordingCardOverlay(recordings: store.recordings) }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )
    }

    private func presentAdd(_ type: TransactionType) {
        addSheet = AddSheet(type: type)
    }

    private func consumeShortcutRequest() {
        guard let type = ShortcutRouter.consumePendingType() else { return }
        selectedTab = .home
        addSheet = AddSheet(type: type)
    }
}

struct FloatingTabBar: View {
    static let reservedHeight: CGFloat = 70

    let tabs: [AppTab]
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                let isSelected = tab == selection
                Button { selection = tab } label: {
                    HStack(spacing: 7) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                        if isSelected {
                            Text(tab.title)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .fixedSize()
                        }
                    }
                    .foregroundStyle(isSelected ? NLStyle.onPill : Color.primary.opacity(0.82))
                    .padding(.horizontal, isSelected ? 17 : 0)
                    .frame(maxWidth: isSelected ? nil : .infinity)
                    .frame(height: 50)
                    .background { if isSelected { Capsule().fill(NLStyle.pill) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(NLStyle.glassEdge, lineWidth: 0.8).allowsHitTesting(false))
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .animation(.spring(response: 0.3, dampingFraction: 0.84), value: selection)
    }
}

private struct RecordingCardOverlay: View {
    @ObservedObject var recordings: RecordingCards

    var body: some View {
        if let transaction = recordings.cards.first {
            RecordingSuccessCard(transaction: transaction) {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    recordings.dismiss(transaction.id)
                }
            }
            .id(transaction.id)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

private struct RecordingSuccessCard: View {
    @EnvironmentObject private var store: LedgerStore
    let transaction: LedgerTransaction
    let onDismiss: () -> Void
    @State private var offset: CGFloat = 0
    @State private var opacity = 1.0
    @State private var dismissing = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(.title2, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(AppTheme.Solid.green, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text("Transaction Recorded")
                    .font(.system(.headline, design: .rounded))
                Text(transaction.vendor ?? transaction.category)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .lineLimit(1)
                Text(
                    DisplayFormat.currency(transaction.amount, code: currencyCode) +
                    " · " + transaction.date.formatted(date: .abbreviated, time: .shortened)
                )
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "hand.draw.fill")
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(AppTheme.green.opacity(0.35), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
        .offset(x: offset)
        .opacity(opacity)
        .rotationEffect(.degrees(Double(offset / 35)))
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { offset = $0.translation.width }
                .onEnded {
                    if abs($0.translation.width) > 80 {
                        dismiss(toward: $0.translation.width)
                    } else {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { offset = 0 }
                    }
                }
        )
        .allowsHitTesting(!dismissing)
        .accessibilityAction(named: "Dismiss") { dismiss(toward: 500) }
    }

    private var currencyCode: String {
        store.account(withID: transaction.accountID)?.currencyCode ?? store.currencyCode
    }

    private func dismiss(toward translation: CGFloat) {
        guard !dismissing else { return }
        dismissing = true
        withAnimation(.easeOut(duration: 0.2)) {
            offset = translation < 0 ? -600 : 600
            opacity = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.21) {
            onDismiss()
        }
    }
}
