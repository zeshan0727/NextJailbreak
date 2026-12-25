import SwiftUI

struct BalanceCard: View {
    let balance: Decimal
    let income: Decimal
    let expense: Decimal
    let loanMovements: [LoanNetMovement]
    let currencyCode: String
    let accountSummary: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 15) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remaining balance").font(NLStyle.font(15, .medium))
                    Text(DisplayFormat.currency(balance, code: currencyCode))
                        .font(NLStyle.font(38))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    Text(accountSummary).font(NLStyle.font(14, .medium)).lineLimit(1).minimumScaleFactor(0.8)
                }
                if income + expense > 0 { flowBar }
                HStack(alignment: .top, spacing: 10) {
                    stat("Income", NLFormat.plain(income))
                    stat("Expenses", NLFormat.plain(expense))
                    if loanMovements.isEmpty {
                        stat("Loans", "No change")
                    } else {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(loanMovements) { movement in
                                stat(movement.title, DisplayFormat.currency(abs(movement.netAmount), code: movement.currencyCode))
                            }
                        }
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [NLStyle.hex(0x4A2FD6), NLStyle.hex(0x7B4BFF)], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 30, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(NLPressStyle())
    }

    private var flowBar: some View {
        let total = NSDecimalNumber(decimal: income + expense).doubleValue
        let share: CGFloat = total > 0 ? CGFloat(NSDecimalNumber(decimal: income).doubleValue / total) : 0
        return GeometryReader { proxy in
            HStack(spacing: 4) {
                Capsule().fill(NLStyle.hex(0x7DF0C8)).frame(width: max(8, (proxy.size.width - 4) * share))
                Capsule().fill(NLStyle.hex(0xFFB3A3))
            }
        }
        .frame(height: 8)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(NLStyle.font(13, .medium))
            Text(value).font(NLStyle.font(16, .bold)).monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TransactionRow: View {
    @EnvironmentObject private var store: LedgerStore
    @DevSetting(DeveloperLabKey.enabled) private var devEnabled = true
    @DevSetting(DeveloperLabKey.density) private var devDensity = DeveloperDensity.standard.rawValue
    @DevSetting(DeveloperLabKey.transactionShowIcon) private var devShowIcon = true
    @DevSetting(DeveloperLabKey.transactionShowDate) private var devShowDate = true
    @DevSetting(DeveloperLabKey.transactionShowSecondary) private var devShowSecondary = true
    @DevSetting(DeveloperLabKey.transactionShowRunningBalance) private var devShowRunningBalance = true
    @DevSetting(DeveloperLabKey.transactionShowTransferSecondary) private var devShowTransferSecondary = true
    @DevSetting(DeveloperLabKey.transactionCompactRows) private var devCompactRows = false
    let transaction: LedgerTransaction
    var accountID: UUID? = nil

    var body: some View {
        HStack(spacing: effectiveCompactRow ? 9 : 13) {
            if !devEnabled || devShowIcon {
                NLDisc(
                    systemName: AppTheme.categoryIcon(transaction.type == .transfer ? "transfer" : transaction.category),
                    color: iconColor,
                    size: 42
                )
            }

            VStack(alignment: .leading, spacing: effectiveCompactRow ? 2 : 4) {
                Text(primaryText)
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !devEnabled || devShowSecondary {
                    Text(secondaryText)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                if !devEnabled || devShowDate {
                    Text(transaction.date.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(.caption2, design: .rounded).weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(amountText)
                    .font(.system(.subheadline, design: .rounded).bold())
                    .foregroundStyle(amountColor)
                if (!devEnabled || devShowTransferSecondary),
                   accountID == nil,
                   transaction.type == .transfer,
                   let destination = destinationAccount {
                    Text("+" + DisplayFormat.currency(
                        store.effectiveDestinationAmount(transaction),
                        code: destination.currencyCode
                    ))
                    .font(.system(.caption2, design: .rounded).weight(.semibold))
                    .foregroundStyle(NLStyle.moneyIn)
                }
                if (!devEnabled || devShowRunningBalance),
                   let runningBalance = store.runningBalance(
                    for: transaction.id,
                    accountID: balanceAccountID
                ) {
                    Text("Balance " + DisplayFormat.currency(
                        runningBalance,
                        code: balanceAccount?.currencyCode ?? store.currencyCode
                    ))
                    .font(.system(.caption2, design: .rounded).weight(.medium))
                    .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.65)
        }
        .padding(.vertical, effectiveCompactRow ? 2 : 5)
        .accessibilityElement(children: .combine)
    }

    private var effectiveCompactRow: Bool {
        guard devEnabled else { return false }
        if devCompactRows { return true }
        return devDensity == DeveloperDensity.compact.rawValue
    }

    private var amountText: String {
        let incoming = transaction.type == .income || isDestinationTransfer
        let prefix = incoming ? "+" : "−"
        let value = isDestinationTransfer
            ? store.effectiveDestinationAmount(transaction)
            : transaction.amount
        let signed = prefix + DisplayFormat.currency(
            value,
            code: balanceAccount?.currencyCode ?? store.currencyCode
        )
        if transaction.type == .transfer {
            return accountID == nil ? DisplayFormat.currency(value, code: balanceAccount?.currencyCode ?? store.currencyCode) : signed
        }
        return signed
    }

    private var isDestinationTransfer: Bool {
        transaction.type == .transfer &&
            accountID != nil &&
            transaction.destinationAccountID == accountID
    }

    private var balanceAccountID: UUID? {
        accountID ?? transaction.accountID
    }

    private var balanceAccount: LedgerAccount? {
        store.account(withID: balanceAccountID)
    }

    private var primaryText: String {
        if transaction.type == .transfer {
            return "\(sourceAccount?.name ?? "Account") → \(destinationAccount?.name ?? "Account")"
        }
        if let vendor = transaction.vendor, !vendor.isEmpty { return vendor }
        return transaction.category
    }

    private var secondaryText: String {
        if transaction.type == .transfer {
            return transaction.details.isEmpty ? "Transfer" : transaction.details
        }
        return [sourceAccount?.name, transaction.category]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private var sourceAccount: LedgerAccount? {
        store.account(withID: transaction.accountID)
    }

    private var destinationAccount: LedgerAccount? {
        store.account(withID: transaction.destinationAccountID)
    }

    private var amountColor: Color {
        transaction.type == .income || isDestinationTransfer ? NLStyle.moneyIn : Color.primary
    }

    private var iconColor: Color {
        transaction.type == .transfer ? NLStyle.segments[4] : NLStyle.categoryTint(transaction.category)
    }
}

struct EmptyLedgerView: View {
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray.fill")
                .font(.system(size: 34))
                .foregroundStyle(NLStyle.tint)
                .frame(width: 72, height: 72)
                .background(NLStyle.glass, in: Circle())
            Text(title)
                .font(.system(.headline, design: .rounded))
            Text(message)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(36)
    }
}
