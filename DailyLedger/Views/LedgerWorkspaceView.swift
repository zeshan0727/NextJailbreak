import SwiftUI
import UIKit

enum LedgerSection: String, CaseIterable, Hashable {
    case accounts = "Accounts"
    case transactions = "Transactions"
}

struct LedgerSectionSwitch: View {
    @Binding var section: LedgerSection

    var body: some View {
        NLSegmented(options: LedgerSection.allCases.map { ($0, $0.rawValue) }, selection: $section, height: 42)
    }
}

/// Accounts and Transactions stay alive together, so switching keeps the
/// search, filters and scroll position of each.
struct LedgerWorkspaceView: View {
    @State private var section: LedgerSection = .accounts
    @State private var openedTransactions = false
    let onAdd: (TransactionType) -> Void
    let onTransfer: () -> Void

    var body: some View {
        ZStack {
            AccountsView(section: $section)
                .opacity(section == .accounts ? 1 : 0)
                .allowsHitTesting(section == .accounts)
                .accessibilityHidden(section != .accounts)
            if openedTransactions {
                TransactionsView(section: $section, onAdd: onAdd, onTransfer: onTransfer)
                    .opacity(section == .transactions ? 1 : 0)
                    .allowsHitTesting(section == .transactions)
                    .accessibilityHidden(section != .transactions)
            }
        }
        .onChange(of: section) { value in
            if value == .transactions { openedTransactions = true }
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
            )
        }
    }
}
