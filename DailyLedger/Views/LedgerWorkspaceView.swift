import SwiftUI
import UIKit

/// Keeps Accounts and Transactions accessible while matching the 5-tab
/// reference navigation: Home / Budget / Ledger / Reports / Settings.
struct LedgerWorkspaceView: View {
    private enum Section: String, CaseIterable, Identifiable {
        case accounts = "Accounts"
        case transactions = "Transactions"
        var id: String { rawValue }
    }

    @State private var section: Section = .accounts
    @State private var openedTransactions = false
    let onAdd: (TransactionType) -> Void
    let onTransfer: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Picker("Ledger area", selection: $section) {
                ForEach(Section.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .background(Color(uiColor: .systemBackground))

            // Both areas stay alive, so switching keeps search, filters and scroll.
            ZStack {
                AccountsView()
                    .opacity(section == .accounts ? 1 : 0)
                    .allowsHitTesting(section == .accounts)
                    .accessibilityHidden(section != .accounts)
                if openedTransactions {
                    TransactionsView(onAdd: onAdd, onTransfer: onTransfer)
                        .opacity(section == .transactions ? 1 : 0)
                        .allowsHitTesting(section == .transactions)
                        .accessibilityHidden(section != .transactions)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: section) { value in
                if value == .transactions { openedTransactions = true }
                UIApplication.shared.sendAction(
                    #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
                )
            }
        }
    }
}
