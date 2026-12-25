import SwiftUI

/// Records or edits an expense or income: amount first, everything else one tap away.
struct AddTransactionView: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var type: TransactionType
    @State private var amountText = ""
    @State private var date = Date()
    @State private var category: String
    @State private var vendor = ""
    @State private var details = ""
    @State private var accountID: UUID?
    @State private var erpDimensions: [String: String] = [:]
    @State private var budgetAssignment: BudgetSpendAssignment?
    @State private var loadedBudget = false
    @State private var quickCategories: [String] = []
    @State private var activeSheet: RecordSheet?
    @State private var showingTransferConversion = false
    @State private var deletingTransaction: LedgerTransaction?
    @State private var errorText: String?
    private let editingTransaction: LedgerTransaction?
    private let onSaved: (() -> Void)?
    private let onSwitchToTransfer: (() -> Void)?

    private enum RecordSheet: String, Identifiable {
        case account, category, details, date
        var id: String { rawValue }
    }

    init(
        initialType: TransactionType,
        accountID: UUID? = nil,
        onSwitchToTransfer: (() -> Void)? = nil,
        onSaved: (() -> Void)? = nil
    ) {
        editingTransaction = nil
        self.onSaved = onSaved
        self.onSwitchToTransfer = onSwitchToTransfer
        _type = State(initialValue: initialType)
        _category = State(initialValue: initialType == .expense ? "Food" : "Salary")
        _accountID = State(initialValue: accountID)
    }

    init(transaction: LedgerTransaction, convertTo: TransactionType? = nil, onSaved: (() -> Void)? = nil) {
        editingTransaction = transaction
        self.onSaved = onSaved
        onSwitchToTransfer = nil
        let initialType = convertTo ?? (transaction.type == .transfer ? .expense : transaction.type)
        _type = State(initialValue: initialType)
        _amountText = State(initialValue: NSDecimalNumber(decimal: transaction.amount).stringValue)
        _date = State(initialValue: transaction.date)
        _category = State(initialValue: transaction.type == .transfer ? (initialType == .income ? "Salary" : "Other") : transaction.category)
        _vendor = State(initialValue: transaction.vendor ?? "")
        _details = State(initialValue: transaction.details)
        _accountID = State(initialValue: transaction.accountID)
        _erpDimensions = State(initialValue: ERPAccountingEngine.dimensionDictionary(transaction))
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 6)
                amountArea
                Spacer(minLength: 8)
                categoryStrip
                Spacer(minLength: 8)
                NLKeypad(
                    text: $amountText,
                    accent: mood.accent,
                    keyHeight: keyHeight(in: proxy.size.height)
                )
                Spacer(minLength: 8)
                actionRow
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 8)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(NLSky(mood: mood))
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .onAppear(perform: prepare)
        .onChange(of: type) { newType in
            let available = store.categories(for: newType)
            if !available.contains(category) {
                category = newType == .expense ? "Food" : "Salary"
            }
            if newType != .expense { budgetAssignment = nil }
            refreshQuickCategories()
        }
        .sheet(item: $activeSheet) { sheet in
            sheetContent(sheet)
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showingTransferConversion) {
            if let editingTransaction {
                TransferView(transaction: editingTransaction, onSaved: {
                    onSaved?()
                    dismiss()
                })
                .environmentObject(store)
            }
        }
        .alert("Not saved", isPresented: Binding(
            get: { errorText != nil },
            set: { if !$0 { errorText = nil } }
        )) {
            Button("OK", role: .cancel) { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
        .environment(\.nlMood, mood)
        .tint(NLStyle.tint)
    }

    // MARK: - Main screen

    private var mood: NLMood { type == .income ? .income : .expense }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: { NLCircleIcon(systemName: "xmark") }
                .accessibilityLabel("Close")
            Spacer(minLength: 4)
            NLTypeSwitch(selection: type) { choice in
                if choice != .transfer {
                    type = choice
                } else if let onSwitchToTransfer {
                    onSwitchToTransfer()
                } else {
                    showingTransferConversion = true
                }
            }
            Spacer(minLength: 4)
            Button { activeSheet = .date } label: { NLCircleIcon(systemName: "calendar") }
                .accessibilityLabel("Date, \(date.formatted(date: .abbreviated, time: .shortened))")
        }
        .buttonStyle(NLPressStyle())
    }

    private var amountArea: some View {
        VStack(spacing: 8) {
            Text(amountCaption)
                .font(NLStyle.font(16, .medium))
                .foregroundStyle(NLStyle.soft)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(selectedAccount?.currencyCode ?? store.currencyCode)
                    .font(NLStyle.font(20))
                    .foregroundStyle(NLStyle.soft)
                Text(NLFormat.typed(amountText))
                    .font(NLStyle.font(76))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.34)
            }
            .frame(height: 84)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Amount")
            HStack(spacing: 8) {
                Button { activeSheet = .account } label: {
                    HStack(spacing: 9) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(NLStyle.cardGradient(selectedAccount.map { NLStyle.cardIndex(for: $0.id) } ?? 0))
                            .frame(width: 30, height: 21)
                        Text(selectedAccount?.name ?? "Choose account").lineLimit(1)
                    }
                    .chip()
                }
                .accessibilityLabel("Account, \(selectedAccount?.name ?? "none")")
                Button { activeSheet = .details } label: {
                    Text(vendor.isEmpty ? (type == .income ? "Received from" : "Paid to") : vendor)
                        .lineLimit(1)
                        .chip()
                }
                .accessibilityLabel(vendor.isEmpty ? "Add vendor" : "Vendor, \(vendor)")
            }
            .buttonStyle(NLPressStyle())
        }
    }

    /// The calculation being typed, or the date when it is not today.
    private var amountCaption: String {
        if AmountExpression.hasOperator(amountText) { return amountText }
        if Calendar.current.isDateInToday(date) { return " " }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func keyHeight(in height: CGFloat) -> CGFloat {
        let available: CGFloat = (height - 424) / 4
        return min(58, max(42, available))
    }

    private var categoryStrip: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(quickCategories, id: \.self) { item in
                categoryButton(
                    title: item,
                    icon: AppTheme.categoryIcon(item),
                    tint: NLStyle.categoryTint(item),
                    isSelected: item == category
                ) { category = item }
            }
            categoryButton(title: "All", icon: "square.grid.2x2.fill", tint: .white, isSelected: false) {
                activeSheet = .category
            }
        }
    }

    private func categoryButton(
        title: String,
        icon: String,
        tint: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            NLHaptics.tap()
            action()
        } label: {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .foregroundStyle(isSelected ? NLStyle.hex(0x0B0D12) : tint)
                    .frame(width: 58, height: 58)
                    .background(isSelected ? tint : NLStyle.glass, in: Circle())
                    .overlay(Circle().strokeBorder(NLStyle.glassEdge, lineWidth: isSelected ? 0 : 0.8))
                    .shadow(color: isSelected ? tint.opacity(0.4) : .clear, radius: 12, y: 4)
                Text(title)
                    .font(NLStyle.font(13))
                    .foregroundStyle(isSelected ? Color.primary : NLStyle.soft)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(NLPressStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button { activeSheet = .details } label: {
                Text("Details")
                    .font(NLStyle.font(16))
                    .foregroundStyle(Color.primary)
                    .padding(.horizontal, 20)
                    .frame(height: 60)
                    .nlGlass(Capsule())
            }
            Button(action: save) {
                Text(editingTransaction == nil ? (type == .income ? "Save income" : "Save expense") : "Update")
                    .font(NLStyle.font(18, .bold))
                    .foregroundStyle(NLStyle.hex(0x12080A))
                    .frame(maxWidth: .infinity)
                    .frame(height: 60)
                    .background(mood.accent, in: Capsule())
                    .shadow(color: mood.accent.opacity(parsedAmount == nil ? 0 : 0.35), radius: 16, y: 6)
            }
            .disabled(parsedAmount == nil)
            .opacity(parsedAmount == nil ? 0.5 : 1)
        }
        .buttonStyle(NLPressStyle())
    }

    // MARK: - Sheets

    @ViewBuilder
    private func sheetContent(_ sheet: RecordSheet) -> some View {
        switch sheet {
        case .account:
            NLAccountPicker(title: "Account", selectedID: accountID) { accountID = $0.id }
        case .category:
            NLCategoryPicker(categories: sortedCategories, selected: category) { choice in
                category = choice
                refreshQuickCategories()
            }
        case .date:
            NavigationStack {
                NLForm {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                    DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
                }
                .navigationTitle("Date and time")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { doneButton }
            }
            .presentationDetents([.large])
        case .details:
            detailsSheet
        }
    }

    private var doneButton: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Done") { activeSheet = nil }
        }
    }

    private var detailsSheet: some View {
        NavigationStack {
            NLForm {
                Section(type == .income ? "Received from" : "Paid to") {
                    TextField("Vendor or person", text: $vendor)
                        .textInputAutocapitalization(.words)
                    if !suggestedVendors.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(suggestedVendors, id: \.self) { suggestion in
                                    Button(suggestion) { vendor = suggestion }
                                        .buttonStyle(NLSoftButtonStyle())
                                        .controlSize(.small)
                                }
                            }
                        }
                    }
                }
                Section("Note") {
                    TextField("Lunch, petrol, client payment", text: $details, axis: .vertical)
                        .lineLimit(3...6)
                        .textInputAutocapitalization(.sentences)
                }
                Section {
                    DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
                }
                if type == .expense {
                    Section {
                        budgetAssignmentMenu
                    } header: {
                        Text("Budget")
                    } footer: {
                        Text("An expense recorded under Gadgets can still pay an installment under your fixed budget.")
                    }
                }
                ERPTransactionDimensionsEditor(values: $erpDimensions, type: type)
                if let editingTransaction {
                    Section {
                        Button(role: .destructive) {
                            deletingTransaction = editingTransaction
                        } label: {
                            Label("Delete transaction", systemImage: "trash")
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { doneButton }
            .confirmsDeletion(of: $deletingTransaction) {
                onSaved?()
                dismiss()
            }
        }
    }

    private var budgetAssignmentMenu: some View {
        Menu {
            Button("Automatic matching") { budgetAssignment = nil }
            Button("Unassigned — Review in Budget") {
                budgetAssignment = BudgetSpendAssignment(kind: .unassigned)
            }
            let fixed = store.fixedBudget.activeItems(.expense, in: BudgetCycle.start(containing: date))
            if !fixed.isEmpty {
                Section("Fixed budget installments") {
                    ForEach(fixed) { item in
                        Button("\(item.title) · \(item.amount.formatted())") {
                            budgetAssignment = BudgetSpendAssignment(kind: .fixed, fixedItemID: item.id)
                        }
                    }
                }
            }
            Section("Planned variable allocations") {
                Button("Grocery") { budgetAssignment = BudgetSpendAssignment(kind: .grocery) }
                Button("Fuel") { budgetAssignment = BudgetSpendAssignment(kind: .fuel) }
                Button("Eat Out") { budgetAssignment = BudgetSpendAssignment(kind: .eatOut) }
                Button("Other Planned Expenses") { budgetAssignment = BudgetSpendAssignment(kind: .other) }
            }
            Button("Outside Budget") { budgetAssignment = BudgetSpendAssignment(kind: .outside) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "square.stack.3d.up")
                VStack(alignment: .leading, spacing: 3) {
                    Text(budgetAssignmentTitle)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    Text("Independent of the recorded category")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
        }
    }

    private var budgetAssignmentTitle: String {
        guard let assignment = budgetAssignment else { return "Automatic matching" }
        switch assignment.kind {
        case .unassigned: return "Unassigned — Review in Budget"
        case .fixed:
            let item = store.fixedBudget.items.first { $0.id == assignment.fixedItemID }
            return "Fixed · " + (item?.title ?? "Unlinked installment")
        case .grocery: return "Grocery"
        case .fuel: return "Fuel"
        case .eatOut: return "Eat Out"
        case .other: return "Other Planned Expenses"
        case .outside: return "Outside Budget"
        }
    }

    // MARK: - Data

    private func prepare() {
        if accountID == nil { accountID = store.defaultAccountID }
        if quickCategories.isEmpty {
            // Start on the category used most, not on a default that may be unused.
            if editingTransaction == nil, let favourite = mostUsedCategory { category = favourite }
            refreshQuickCategories()
        }
        guard !loadedBudget else { return }
        loadedBudget = true
        if let transaction = editingTransaction {
            budgetAssignment = store.fixedBudget.spendAssignments[transaction.id]
        }
    }

    private var sortedCategories: [String] {
        store.categories(for: type).sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }

    private var categoryUsage: [String: Int] {
        var usage: [String: Int] = [:]
        for transaction in store.transactions where transaction.type == type {
            usage[transaction.category, default: 0] += 1
        }
        return usage
    }

    private var mostUsedCategory: String? {
        let available = Set(store.categories(for: type))
        return categoryUsage.filter { available.contains($0.key) }.max { $0.value < $1.value }?.key
    }

    /// The four categories used most, always including the selected one.
    private func refreshQuickCategories() {
        let usage = categoryUsage
        let ranked = sortedCategories.enumerated().sorted {
            let left = usage[$0.element] ?? 0
            let right = usage[$1.element] ?? 0
            return left == right ? $0.offset < $1.offset : left > right
        }
        var result = ranked.prefix(4).map(\.element)
        if !result.contains(category) {
            if result.count == 4 { result.removeLast() }
            result.append(category)
        }
        quickCategories = result
    }

    private var parsedAmount: Decimal? {
        guard let amount = AmountExpression.evaluate(AmountExpression.completed(amountText)), amount > 0 else { return nil }
        return amount
    }

    private var selectedAccount: LedgerAccount? {
        store.account(withID: accountID)
    }

    private var suggestedVendors: [String] {
        if let extracted = extractedVendor { return [extracted] }
        let words = Set(details.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 })
        guard !words.isEmpty else { return [] }
        var scores: [String: Int] = [:]
        for transaction in store.transactions {
            guard let candidate = transaction.vendor, !candidate.isEmpty else { continue }
            let searchable = (transaction.details + " " + transaction.category).lowercased()
            let score = words.reduce(0) { $0 + (searchable.contains($1) ? 1 : 0) }
            if score > 0 { scores[candidate, default: 0] += score }
        }
        return scores.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(3).map(\.key)
    }

    private var extractedVendor: String? {
        let patterns = [
            #"(?i)\b(?:at|to|merchant)\s+([A-Z0-9][A-Z0-9 '&.-]{1,30}?)(?=\s+(?:on|at|for|using|card|amount)\b|[,.;]|$)"#,
            #"(?i)\b(?:from)\s+([A-Z0-9][A-Z0-9 '&.-]{1,30}?)(?=\s+(?:on|at|for|using|card|amount)\b|[,.;]|$)"#
        ]
        for pattern in patterns {
            guard let expression = try? NSRegularExpression(pattern: pattern),
                  let match = expression.firstMatch(in: details, range: NSRange(details.startIndex..., in: details)),
                  let range = Range(match.range(at: 1), in: details) else { continue }
            let value = details[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if value.count >= 2 { return value }
        }
        return nil
    }

    private func save() {
        guard let amount = parsedAmount else { return }
        let dimensions = ERPAccountingEngine.dimensions(from: erpDimensions)
        let saved: Bool
        if var transaction = editingTransaction {
            transaction.type = type
            transaction.amount = amount
            transaction.date = date
            transaction.category = category
            let cleanedVendor = vendor.trimmingCharacters(in: .whitespacesAndNewlines)
            transaction.vendor = cleanedVendor.isEmpty ? nil : cleanedVendor
            transaction.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
            transaction.accountID = accountID ?? store.defaultAccountID
            transaction.destinationAccountID = nil
            transaction.destinationAmount = nil
            transaction.dimensions = dimensions
            saved = store.update(transaction,
                updatingBudgetAssignment: true,
                budgetAssignment: type == .expense ? budgetAssignment : nil)
        } else {
            saved = store.add(
                type: type,
                amount: amount,
                date: date,
                category: category,
                vendor: vendor,
                details: details,
                accountID: accountID,
                dimensions: dimensions,
                budgetAssignment: type == .expense ? budgetAssignment : nil
            )
        }
        guard saved else {
            // The app-wide alert cannot appear over this sheet.
            errorText = store.errorMessage ?? "The transaction could not be saved."
            store.errorMessage = nil
            NLHaptics.failure()
            return
        }
        NLHaptics.success()
        onSaved?()
        dismiss()
    }
}

private extension View {
    func chip() -> some View {
        font(NLStyle.font(15))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 14)
            .frame(height: 44)
            .nlGlass(Capsule())
    }
}
