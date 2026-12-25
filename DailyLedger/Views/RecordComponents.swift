import SwiftUI

/// One sheet for recording an expense, income or transfer.
struct RecordFlowView: View {
    @EnvironmentObject private var store: LedgerStore
    @State private var type: TransactionType
    private let accountID: UUID?

    init(type: TransactionType, accountID: UUID? = nil) {
        _type = State(initialValue: type)
        self.accountID = accountID
    }

    var body: some View {
        Group {
            if type == .transfer {
                TransferView(sourceAccountID: accountID, onSwitchType: { type = $0 })
            } else {
                AddTransactionView(
                    initialType: type,
                    accountID: accountID,
                    onSwitchToTransfer: { type = .transfer }
                )
            }
        }
        .environmentObject(store)
    }
}

struct NLTypeSwitch: View {
    let selection: TransactionType
    let onSelect: (TransactionType) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach([TransactionType.expense, .income, .transfer]) { type in
                let isSelected = type == selection
                Button {
                    NLHaptics.tap()
                    onSelect(type)
                } label: {
                    Text(type.title)
                        .font(NLStyle.font(15))
                        .foregroundStyle(isSelected ? NLStyle.onPill : Color.primary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .frame(height: 36)
                        .background { if isSelected { Capsule().fill(NLStyle.pill) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .nlGlass(Capsule())
    }
}

struct NLKeypad: View {
    @Binding var text: String
    let accent: Color
    let keyHeight: CGFloat

    private let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], [".", "0", "⌫"]]
    private let operators = ["÷", "×", "−", "+"]

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 0) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 0) {
                ForEach(row, id: \.self) { key in
                    Button { press(key) } label: {
                        Group {
                            if key == "⌫" {
                                Image(systemName: "delete.left").font(.system(size: 23, weight: .medium))
                            } else {
                                Text(key).font(NLStyle.font(30, .medium))
                            }
                        }
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: keyHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NLPressStyle())
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                        if key == "⌫" { text = "" }
                    })
                    .accessibilityLabel(label(for: key))
                }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                ForEach(operators, id: \.self) { key in
                    Button { press(key) } label: {
                        Text(key)
                            .font(NLStyle.font(25, .medium))
                            .foregroundStyle(accent)
                            .frame(width: 60, height: keyHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(NLPressStyle())
                    .accessibilityLabel(label(for: key))
                }
            }
            .nlGlass(Capsule())
            .fixedSize()
        }
    }

    private func press(_ key: String) {
        NLHaptics.tap()
        text = AmountExpression.pressing(key, in: text)
    }

    private func label(for key: String) -> String {
        switch key {
        case "⌫": return "Delete"
        case ".": return "Decimal point"
        case "÷": return "Divide"
        case "×": return "Multiply"
        case "−": return "Subtract"
        case "+": return "Add"
        default: return key
        }
    }
}

struct SlideToConfirm: View {
    let title: String
    let isEnabled: Bool
    let accent: Color
    let action: () -> Bool

    @State private var offset: CGFloat = 0
    @State private var isDone = false
    private let knobWidth: CGFloat = 74

    var body: some View {
        GeometryReader { proxy in
            let travel = max(1, proxy.size.width - knobWidth - 10)
            ZStack(alignment: .leading) {
                Text(title)
                    .font(NLStyle.font(17))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, knobWidth)
                    .padding(.trailing, 14)
                    .opacity(1 - Double(offset / travel))
                Capsule()
                    .fill(accent)
                    .frame(width: knobWidth, height: 54)
                    .overlay {
                        Image(systemName: isDone ? "checkmark" : "arrow.right")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(NLStyle.hex(0x120A33))
                    }
                    .shadow(color: accent.opacity(isEnabled ? 0.5 : 0), radius: 14, y: 4)
                    .offset(x: 5 + offset)
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { value in
                                guard isEnabled, !isDone else { return }
                                offset = min(max(0, value.translation.width), travel)
                            }
                            .onEnded { _ in
                                guard isEnabled, !isDone else { return }
                                if offset > travel * 0.72 { confirm(travel) } else { reset() }
                            }
                    )
            }
            .frame(height: 64)
        }
        .frame(height: 64)
        .nlGlass(Capsule())
        .opacity(isEnabled ? 1 : 0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if isEnabled, !isDone { confirm(0) } }
    }

    private func confirm(_ travel: CGFloat) {
        withAnimation(.easeOut(duration: 0.15)) { offset = travel }
        isDone = true
        guard !action() else { return }
        isDone = false
        reset()
    }

    private func reset() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { offset = 0 }
    }
}

struct NLAccountBadge: View {
    let account: LedgerAccount
    var size: CGFloat = 54

    var body: some View {
        Text(initials)
            .font(NLStyle.font(size * 0.32, .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(NLStyle.cardGradient(NLStyle.cardIndex(for: account.id)), in: Circle())
            .accessibilityHidden(true)
    }

    private var initials: String {
        let words = account.name.split(separator: " ").filter { $0.first?.isLetter == true }
        if words.count > 1 { return words.prefix(2).compactMap(\.first).map(String.init).joined().uppercased() }
        return account.name.prefix(2).uppercased()
    }
}

/// Searchable list of every account, grouped, with balances.
struct NLAccountPicker: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    let title: String
    let selectedID: UUID?
    let onSelect: (LedgerAccount) -> Void

    @State private var searchText = ""
    @State private var currency = ""
    @State private var addingAccount = false
    @State private var createdAccount: LedgerAccount?

    var body: some View {
        NavigationStack {
            NLList {
                if currencies.count > 1 {
                    Section {
                        Picker("Currency", selection: $currency) {
                            Text("All currencies").tag("")
                            ForEach(currencies, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }
                ForEach(AccountGroup.allCases) { group in
                    let accounts = matching(group)
                    if !accounts.isEmpty {
                        Section(group.title) {
                            ForEach(accounts) { account in row(account) }
                        }
                    }
                }
                Section {
                    Button { addingAccount = true } label: {
                        Label("Add a new account", systemImage: "plus.circle.fill")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, prompt: "Search accounts")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sheet(isPresented: $addingAccount, onDismiss: useCreatedAccount) {
                AccountEditorView(
                    initialGroup: .other,
                    initialCurrency: currency.isEmpty ? store.currencyCode : currency
                ) { account in
                    createdAccount = account
                }
                .environmentObject(store)
            }
        }
    }

    private func row(_ account: LedgerAccount) -> some View {
        Button {
            onSelect(account)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                NLAccountBadge(account: account, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name).font(.body.weight(.semibold))
                    if let parent = store.account(withID: account.parentAccountID) {
                        Text("Part of \(parent.name)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Text(DisplayFormat.currency(store.balance(for: account), code: account.currencyCode))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if account.id == selectedID {
                    Image(systemName: "checkmark").foregroundStyle(NLStyle.tint)
                }
            }
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
        }
    }

    private var currencies: [String] {
        Array(Set(store.activeAccounts.map { $0.currencyCode.uppercased() })).sorted()
    }

    private func matching(_ group: AccountGroup) -> [LedgerAccount] {
        store.activeAccounts
            .filter {
                $0.group == group &&
                    (currency.isEmpty || $0.currencyCode.uppercased() == currency) &&
                    (searchText.isEmpty || $0.name.localizedCaseInsensitiveContains(searchText))
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func useCreatedAccount() {
        guard let account = createdAccount else { return }
        createdAccount = nil
        onSelect(account)
        dismiss()
    }
}

struct NLCategoryPicker: View {
    @Environment(\.dismiss) private var dismiss
    let categories: [String]
    let selected: String
    let onSelect: (String) -> Void
    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            NLList {
                if let newName {
                    Section {
                        Button { choose(newName) } label: {
                            Label("Create \"\(newName)\"", systemImage: "plus.circle.fill")
                        }
                    }
                }
                Section {
                    ForEach(matching, id: \.self) { category in
                        Button { choose(category) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: AppTheme.categoryIcon(category))
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(NLStyle.categoryTint(category))
                                    .frame(width: 30)
                                Text(category).foregroundStyle(Color.primary)
                                Spacer()
                                if category == selected {
                                    Image(systemName: "checkmark").foregroundStyle(NLStyle.tint)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search or create a category")
            .navigationTitle("Category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var matching: [String] {
        query.isEmpty ? categories : categories.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    private var newName: String? {
        guard !query.isEmpty,
              !categories.contains(where: { $0.caseInsensitiveCompare(query) == .orderedSame }) else { return nil }
        return query
    }

    private func choose(_ category: String) {
        onSelect(category)
        dismiss()
    }
}
