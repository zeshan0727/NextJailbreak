import SwiftUI

private enum TransferAccountRole: String, Identifiable {
    case source
    case destination

    var id: String { rawValue }
}

/// Moves money between two accounts, shown as cards with the balance after.
struct TransferView: View {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var sourceAccountID: UUID?
    @State private var destinationAccountID: UUID?
    @State private var sourceCurrencySelection = ""
    @State private var destinationCurrencySelection = ""
    @State private var amountText = ""
    @State private var exchangeRateText = ""
    @State private var useCustomRate = false
    @State private var date = Date()
    @State private var details = ""
    @State private var erpDimensions: [String: String] = [:]
    @State private var pickingAccount: TransferAccountRole?
    @State private var showingDetails = false
    @State private var showingRate = false
    @State private var convertingTo: TransactionType?
    @State private var deletingTransaction: LedgerTransaction?
    @State private var errorText: String?
    @State private var quickTargets: [LedgerAccount] = []
    private let editingTransaction: LedgerTransaction?
    private let onSaved: (() -> Void)?
    private let onSwitchType: ((TransactionType) -> Void)?

    init(
        sourceAccountID: UUID? = nil,
        onSwitchType: ((TransactionType) -> Void)? = nil,
        onSaved: (() -> Void)? = nil
    ) {
        editingTransaction = nil
        self.onSaved = onSaved
        self.onSwitchType = onSwitchType
        _sourceAccountID = State(initialValue: sourceAccountID)
    }

    init(transaction: LedgerTransaction, onSaved: (() -> Void)? = nil) {
        editingTransaction = transaction
        self.onSaved = onSaved
        onSwitchType = nil
        _sourceAccountID = State(initialValue: transaction.accountID)
        _destinationAccountID = State(initialValue: transaction.destinationAccountID)
        _amountText = State(initialValue: NSDecimalNumber(decimal: transaction.amount).stringValue)
        _date = State(initialValue: transaction.date)
        _details = State(initialValue: transaction.details)
        _erpDimensions = State(initialValue: ERPAccountingEngine.dimensionDictionary(transaction))
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 12) {
                topBar
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        cards(height: proxy.size.height < 720 ? 104 : 126)
                        targets
                    }
                    .padding(.top, 4)
                }
                NLKeypad(
                    text: $amountText,
                    accent: NLMood.transfer.accent,
                    keyHeight: keyHeight(in: proxy.size.height)
                )
                SlideToConfirm(
                    title: saveValidationMessage ?? (editingTransaction == nil ? "Slide to transfer" : "Slide to update"),
                    isEnabled: canSave,
                    accent: NLMood.transfer.accent,
                    action: save
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 8)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(NLSky(mood: .transfer))
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .onAppear {
            chooseDefaults()
            configureConversion(preserveEditingRate: true)
            refreshQuickTargets()
        }
        .onChange(of: sourceAccountID) { _ in refreshQuickTargets() }
        .onChange(of: destinationAccountID) { id in
            if !quickTargets.contains(where: { $0.id == id }) { refreshQuickTargets() }
        }
        .sheet(item: $pickingAccount) { role in
            NLAccountPicker(
                title: role == .source ? "From" : "To",
                selectedID: role == .source ? sourceAccountID : destinationAccountID
            ) { chooseAccount($0, for: role) }
            .environmentObject(store)
            .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showingRate) { rateSheet.preferredColorScheme(.dark) }
        .sheet(isPresented: $showingDetails) {
            detailsSheet
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
        .sheet(item: $convertingTo) { newType in
            if let editingTransaction, newType != .transfer {
                AddTransactionView(transaction: editingTransaction, convertTo: newType, onSaved: {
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
        .environment(\.nlMood, .transfer)
        .tint(NLStyle.tint)
    }

    // MARK: - Main screen

    private func keyHeight(in height: CGFloat) -> CGFloat {
        let available: CGFloat = (height - 560) / 4
        return min(56, max(42, available))
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: { NLCircleIcon(systemName: "xmark") }
                .accessibilityLabel("Close")
            Spacer(minLength: 4)
            NLTypeSwitch(selection: .transfer) { choice in
                guard choice != .transfer else { return }
                if let onSwitchType { onSwitchType(choice) } else { convertingTo = choice }
            }
            Spacer(minLength: 4)
            Button { showingDetails = true } label: { NLCircleIcon(systemName: "calendar") }
                .accessibilityLabel("Date and note")
        }
        .buttonStyle(NLPressStyle())
    }

    private func cards(height: CGFloat) -> some View {
        let from = sourceAccountID.map(NLStyle.cardIndex(for:)) ?? 0
        let to = destinationAccountID.map(NLStyle.cardIndex(for:)) ?? 1
        return VStack(spacing: 8) {
            card("From", .source, account: sourceAccount, amount: sourceAmount, sign: -1, colour: from, height: height)
            card("To", .destination, account: destinationAccount, amount: receivedAmount, sign: 1,
                 colour: to == from ? to + 1 : to, height: height)
        }
        .overlay {
            Button {
                NLHaptics.tap()
                swapAccounts()
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(NLStyle.hex(0x17123A))
                    .frame(width: 46, height: 46)
                    .background(.white, in: Circle())
                    .padding(5)
                    .background(NLStyle.hex(0x10142E), in: Circle())
            }
            .buttonStyle(NLPressStyle())
            .disabled(sourceAccountID == nil || destinationAccountID == nil)
            .offset(x: 44)
            .accessibilityLabel("Swap accounts")
        }
    }

    private func card(
        _ label: String,
        _ role: TransferAccountRole,
        account: LedgerAccount?,
        amount: Decimal?,
        sign: Decimal,
        colour: Int,
        height: CGFloat
    ) -> some View {
        Button { pickingAccount = role } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text("\(label) \(account?.name ?? "account")").lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold, design: .rounded))
                    Spacer(minLength: 8)
                    Text(account?.currencyCode.uppercased() ?? "")
                }
                .font(NLStyle.font(15))
                Spacer(minLength: 0)
                HStack(alignment: .bottom) {
                    Text(amount.map(NLFormat.plain) ?? (role == .source ? NLFormat.typed(amountText) : "0"))
                        .font(NLStyle.font(38))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.trailing, 46)
                    Spacer(minLength: 0)
                    if let account {
                        let balance = balanceBefore(account)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(NLFormat.plain(balance))
                            Text("→ " + NLFormat.plain(balance + sign * (amount ?? 0))).fontWeight(.bold)
                        }
                        .font(NLStyle.font(13, .medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(NLStyle.cardGradient(colour), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
        }
        .buttonStyle(NLPressStyle())
        .accessibilityHint("Choose another account")
    }

    private var targets: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Send to").font(NLStyle.font(15))
                Spacer()
                if isCrossCurrency {
                    Button { showingRate = true } label: {
                        Text(rateTitle)
                            .font(NLStyle.font(14))
                            .foregroundStyle(selectedRate == nil ? NLStyle.hex(0xFFC861) : Color.primary)
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .nlGlass(Capsule())
                    }
                    .buttonStyle(NLPressStyle())
                    .accessibilityHint("Change the conversion rate")
                }
            }
            .frame(minHeight: 36)
            HStack(alignment: .top, spacing: 0) {
                ForEach(quickTargets) { account in
                    let isSelected = account.id == destinationAccountID
                    Button {
                        NLHaptics.tap()
                        chooseAccount(account, for: .destination)
                    } label: {
                        VStack(spacing: 7) {
                            NLAccountBadge(account: account)
                                .padding(3)
                                .overlay(Circle().strokeBorder(.white, lineWidth: isSelected ? 2 : 0))
                            targetLabel(account.name, isSelected: isSelected)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
                Button { pickingAccount = .destination } label: {
                    VStack(spacing: 7) {
                        Image(systemName: "square.grid.2x2.fill")
                            .font(.system(size: 19, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.primary)
                            .frame(width: 54, height: 54)
                            .nlGlass(Circle())
                            .padding(3)
                        targetLabel("All", isSelected: false)
                    }
                    .frame(maxWidth: .infinity)
                }
                .accessibilityLabel("All accounts")
            }
            .buttonStyle(NLPressStyle())
        }
    }

    private func targetLabel(_ text: String, isSelected: Bool) -> some View {
        Text(text)
            .font(NLStyle.font(13))
            .foregroundStyle(isSelected ? Color.primary : NLStyle.soft)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    // MARK: - Sheets

    private var rateSheet: some View {
        NavigationStack {
            NLForm {
                Section {
                    if let fixedRate {
                        Toggle("Use custom rate", isOn: $useCustomRate)
                        if !useCustomRate {
                            LabeledContent("Rate", value: "1 \(sourceCurrency) = \(rateString(fixedRate)) \(destinationCurrency)")
                        }
                    }
                    if useCustomRate || fixedRate == nil {
                        HStack {
                            Text("1 \(sourceCurrency) =").foregroundStyle(.secondary)
                            TextField("Rate", text: $exchangeRateText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                            Text(destinationCurrency).foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Received", value: receivedAmount.map {
                        DisplayFormat.currency($0, code: destinationCurrency)
                    } ?? "Enter an amount and a rate")
                } footer: {
                    Text(conversionFooter)
                }
            }
            .navigationTitle("Conversion rate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingRate = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var detailsSheet: some View {
        NavigationStack {
            NLForm {
                Section {
                    DatePicker("Date", selection: $date, displayedComponents: [.date])
                    DatePicker("Time", selection: $date, displayedComponents: [.hourAndMinute])
                }
                Section("Note") {
                    TextField("Optional", text: $details, axis: .vertical)
                        .lineLimit(2...5)
                        .textInputAutocapitalization(.sentences)
                }
                ERPTransactionDimensionsEditor(values: $erpDimensions, type: .transfer)
                if let editingTransaction {
                    Section {
                        Button(role: .destructive) {
                            deletingTransaction = editingTransaction
                        } label: {
                            Label("Delete transfer", systemImage: "trash")
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Date and note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingDetails = false }
                }
            }
            .confirmsDeletion(of: $deletingTransaction) {
                onSaved?()
                dismiss()
            }
        }
    }

    // MARK: - Data

    private var rateTitle: String {
        guard let selectedRate else { return "Set the rate" }
        // Show the readable direction: 1 QAR = 77 PKR rather than 1 PKR = 0.012987 QAR.
        if selectedRate < 1, selectedRate > 0 {
            return "1 \(destinationCurrency) = \(NSDecimalNumber(decimal: rounded(1 / selectedRate, scale: 4)).stringValue) \(sourceCurrency)"
        }
        return "1 \(sourceCurrency) = \(NSDecimalNumber(decimal: rounded(selectedRate, scale: 4)).stringValue) \(destinationCurrency)"
    }

    /// Accounts this source pays most often, then the remaining ones by name.
    private func refreshQuickTargets() {
        var usage: [UUID: Int] = [:]
        for transaction in store.transactions where transaction.type == .transfer {
            guard let id = transaction.destinationAccountID else { continue }
            usage[id, default: 0] += transaction.accountID == sourceAccountID ? 3 : 1
        }
        let ranked = store.activeAccounts.filter { $0.id != sourceAccountID }.sorted {
            let left = usage[$0.id] ?? 0
            let right = usage[$1.id] ?? 0
            return left == right
                ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                : left > right
        }
        var result = Array(ranked.prefix(4))
        if let destinationAccount, destinationAccount.id != sourceAccountID, !result.contains(destinationAccount) {
            if result.count == 4 { result.removeLast() }
            result.append(destinationAccount)
        }
        quickTargets = result
    }

    /// Current balance without the transfer being edited.
    private func balanceBefore(_ account: LedgerAccount) -> Decimal {
        var balance = store.balance(for: account)
        if let original = editingTransaction, original.type == .transfer {
            if original.accountID == account.id { balance += original.amount }
            if original.destinationAccountID == account.id { balance -= store.effectiveDestinationAmount(original) }
        }
        return balance
    }

    /// All mutations are explicit and atomic from the user's action.
    /// Never let an account-selection onChange rewrite the opposite field.
    private func chooseAccount(_ account: LedgerAccount, for role: TransferAccountRole) {
        let currency = account.currencyCode.uppercased()
        if role == .source {
            let oldSource = sourceAccountID
            sourceAccountID = account.id
            sourceCurrencySelection = currency
            if destinationAccountID == account.id {
                // Selecting the destination as the source swaps the two
                // accounts where possible; never silently use the same account.
                destinationAccountID = oldSource != account.id ? oldSource :
                    store.activeAccounts.first(where: { $0.id != account.id })?.id
                destinationCurrencySelection = destinationAccount?.currencyCode.uppercased() ?? ""
            }
        } else {
            let oldDestination = destinationAccountID
            destinationAccountID = account.id
            destinationCurrencySelection = currency
            if sourceAccountID == account.id {
                sourceAccountID = oldDestination != account.id ? oldDestination :
                    store.activeAccounts.first(where: { $0.id != account.id })?.id
                sourceCurrencySelection = sourceAccount?.currencyCode.uppercased() ?? ""
            }
        }
        configureConversion(preserveEditingRate: false)
    }

    private func swapAccounts() {
        guard let from = sourceAccountID, let to = destinationAccountID,
              from != to else { return }
        let fromCurrency = sourceCurrencySelection
        let toCurrency = destinationCurrencySelection
        sourceAccountID = to
        destinationAccountID = from
        sourceCurrencySelection = toCurrency
        destinationCurrencySelection = fromCurrency
        configureConversion(preserveEditingRate: false)
    }

    private var availableCurrencies: [String] {
        let standard = ["QAR", "PKR", "USD", "GBP", "EUR", "AED", "SAR", "INR"]
        return Array(Set(standard + store.activeAccounts.map { $0.currencyCode.uppercased() })).sorted()
    }

    private func filteredAccounts(currency: String) -> [LedgerAccount] {
        store.activeAccounts
            .filter { currency.isEmpty || $0.currencyCode.caseInsensitiveCompare(currency) == .orderedSame }
            .sorted {
                if $0.group != $1.group { return $0.group.title < $1.group.title }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
    }

    private var sourceAccount: LedgerAccount? {
        store.account(withID: sourceAccountID)
    }

    private var destinationAccount: LedgerAccount? {
        store.account(withID: destinationAccountID)
    }

    private var sourceCurrency: String {
        if let sourceAccount { return sourceAccount.currencyCode.uppercased() }
        return sourceCurrencySelection.isEmpty ? "—" : sourceCurrencySelection.uppercased()
    }

    private var destinationCurrency: String {
        if let destinationAccount { return destinationAccount.currencyCode.uppercased() }
        return destinationCurrencySelection.isEmpty ? "—" : destinationCurrencySelection.uppercased()
    }

    private var isCrossCurrency: Bool {
        guard sourceAccount != nil, destinationAccount != nil else { return false }
        return sourceCurrency != destinationCurrency
    }

    private var sourceAmount: Decimal? {
        positiveDecimal(AmountExpression.completed(amountText))
    }

    private var fixedRate: Decimal? {
        guard isCrossCurrency else { return Decimal(1) }
        return defaultRate(from: sourceCurrency, to: destinationCurrency)
    }

    private var selectedRate: Decimal? {
        guard isCrossCurrency else { return Decimal(1) }
        if useCustomRate || fixedRate == nil {
            return positiveDecimal(exchangeRateText)
        }
        return fixedRate
    }

    private var receivedAmount: Decimal? {
        guard let sourceAmount else { return nil }
        guard isCrossCurrency else { return sourceAmount }
        guard let selectedRate else { return nil }
        return rounded(sourceAmount * selectedRate, scale: 2)
    }

    private var canSave: Bool {
        guard let sourceAccountID,
              let destinationAccountID,
              sourceAccountID != destinationAccountID,
              sourceAccount != nil,
              destinationAccount != nil,
              sourceAmount != nil else { return false }
        return receivedAmount != nil
    }

    private var saveValidationMessage: String? {
        if sourceAccountID == nil { return "Choose the account to send from" }
        if destinationAccountID == nil { return "Choose the account to send to" }
        if sourceAccountID == destinationAccountID { return "Choose two different accounts" }
        if sourceAmount == nil { return "Enter an amount" }
        if isCrossCurrency && receivedAmount == nil {
            return "Set the conversion rate"
        }
        return nil
    }

    private var conversionFooter: String {
        if fixedRate == nil {
            return "Enter how much \(destinationCurrency) equals 1 \(sourceCurrency). The source account is reduced in \(sourceCurrency), and the destination account is increased in \(destinationCurrency)."
        }
        return "Fixed rates: 1 QAR = 77 PKR and 1 USD = 3.65 QAR. Reverse and USD↔PKR rates are calculated automatically. Enable Custom Rate to override the fixed rate for this transfer."
    }

    private func positiveDecimal(_ text: String) -> Decimal? {
        guard let value = AmountExpression.evaluate(text), value > 0 else { return nil }
        return value
    }

    private func chooseDefaults() {
        if sourceAccountID == nil {
            sourceAccountID = store.defaultAccountID ?? store.activeAccounts.first?.id
        }
        if let sourceAccount {
            sourceCurrencySelection = sourceAccount.currencyCode.uppercased()
        } else if let first = availableCurrencies.first {
            sourceCurrencySelection = first
            sourceAccountID = filteredAccounts(currency: first).first?.id
        }

        if destinationAccountID == nil || destinationAccountID == sourceAccountID {
            destinationAccountID = store.activeAccounts.first(where: { $0.id != sourceAccountID })?.id
        }
        if let destinationAccount {
            destinationCurrencySelection = destinationAccount.currencyCode.uppercased()
        } else if let first = availableCurrencies.first {
            destinationCurrencySelection = first
            destinationAccountID = filteredAccounts(currency: first)
                .first(where: { $0.id != sourceAccountID })?.id
        }
    }

    private func configureConversion(preserveEditingRate: Bool) {
        guard let sourceAccount, let destinationAccount else { return }
        guard sourceAccount.currencyCode.caseInsensitiveCompare(destinationAccount.currencyCode) != .orderedSame else {
            useCustomRate = false
            exchangeRateText = "1"
            return
        }

        if preserveEditingRate,
           let transaction = editingTransaction,
           transaction.accountID == sourceAccount.id,
           transaction.destinationAccountID == destinationAccount.id,
           transaction.amount > 0,
           let destinationAmount = transaction.destinationAmount,
           destinationAmount > 0 {
            let storedRate = destinationAmount / transaction.amount
            if let fixedRate, approximatelyEqual(storedRate, fixedRate) {
                useCustomRate = false
                exchangeRateText = rateString(fixedRate)
            } else {
                useCustomRate = true
                exchangeRateText = rateString(storedRate)
            }
            return
        }

        if let fixedRate {
            useCustomRate = false
            exchangeRateText = rateString(fixedRate)
        } else {
            useCustomRate = true
            exchangeRateText = ""
        }
    }

    private func defaultRate(from source: String, to destination: String) -> Decimal? {
        if ERPAccountingEngine.isEnabled && ERPStorage.bool(ERPKey.transferUseConfiguredRate, true) {
            return ERPAccountingEngine.rate(from: source, to: destination, on: date)
        }
        return store.fixedReportConversionRate(from: source, to: destination)
    }

    private func rounded(_ value: Decimal, scale: Int) -> Decimal {
        var input = value
        var output = Decimal.zero
        NSDecimalRound(&output, &input, scale, .plain)
        return output
    }

    private func rateString(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: rounded(value, scale: 6)).stringValue
    }

    private func approximatelyEqual(_ lhs: Decimal, _ rhs: Decimal) -> Bool {
        let tolerance = Decimal(string: "0.000001")!
        let difference = lhs >= rhs ? lhs - rhs : rhs - lhs
        return difference <= tolerance
    }

    private func save() -> Bool {
        guard let sourceAccountID,
              let destinationAccountID,
              let sourceAmount,
              let receivedAmount else { return false }
        let dimensions = ERPAccountingEngine.dimensions(from: erpDimensions)
        let saved: Bool
        if var transaction = editingTransaction {
            transaction.type = .transfer
            transaction.amount = sourceAmount
            transaction.destinationAmount = receivedAmount
            transaction.accountID = sourceAccountID
            transaction.destinationAccountID = destinationAccountID
            transaction.category = "Transfer"
            transaction.vendor = nil
            transaction.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
            transaction.date = date
            transaction.dimensions = dimensions
            saved = store.update(transaction)
        } else {
            saved = store.addTransfer(
                from: sourceAccountID,
                to: destinationAccountID,
                amount: sourceAmount,
                destinationAmount: receivedAmount,
                date: date,
                details: details,
                dimensions: dimensions
            )
        }
        guard saved else {
            // The app-wide alert cannot appear over this sheet.
            errorText = store.errorMessage ?? "The transfer could not be saved."
            store.errorMessage = nil
            NLHaptics.failure()
            return false
        }
        NLHaptics.success()
        onSaved?()
        dismiss()
        return true
    }
}
