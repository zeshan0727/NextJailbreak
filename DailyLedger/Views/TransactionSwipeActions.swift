import SwiftUI

/// Swipe and long-press actions for a transaction row, with one shared delete
/// confirmation. Swiping needs a List; the long-press menu works everywhere.
private struct TransactionSwipeActionsModifier: ViewModifier {
    @EnvironmentObject private var store: LedgerStore
    let transaction: LedgerTransaction

    private enum RowSheet: String, Identifiable {
        case edit, refund
        var id: String { rawValue }
    }

    @State private var sheet: RowSheet?
    @State private var deletingTransaction: LedgerTransaction?

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                // No destructive role: List would remove the row before the
                // confirmation is answered.
                Button {
                    deletingTransaction = transaction
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .tint(AppTheme.Solid.red)

                if canRefund {
                    Button {
                        sheet = .refund
                    } label: {
                        Label("Refund", systemImage: "arrow.uturn.backward.circle")
                    }
                    .tint(AppTheme.Solid.green)
                }

                Button {
                    sheet = .edit
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                .tint(AppTheme.Solid.blue)
            }
            .contextMenu {
                Button {
                    sheet = .edit
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                if canRefund {
                    Button {
                        sheet = .refund
                    } label: {
                        Label("Refund", systemImage: "arrow.uturn.backward.circle")
                    }
                }
                Button(role: .destructive) {
                    deletingTransaction = transaction
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            .confirmsDeletion(of: $deletingTransaction)
            .sheet(item: $sheet) { sheet in
                Group {
                    if sheet == .refund {
                        RefundTransactionView(transaction: transaction)
                    } else if transaction.type == .transfer {
                        TransferView(transaction: transaction)
                    } else {
                        AddTransactionView(transaction: transaction)
                    }
                }
                .environmentObject(store)
            }
    }

    private var canRefund: Bool {
        transaction.type != .transfer &&
            transaction.refundOfTransactionID == nil &&
            store.refundableAmount(for: transaction) > 0
    }
}

private struct DeletionConfirmationModifier: ViewModifier {
    @EnvironmentObject private var store: LedgerStore
    @Binding var transaction: LedgerTransaction?
    let onDeleted: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Delete this transaction?",
            isPresented: Binding(
                get: { transaction != nil },
                set: { if !$0 { transaction = nil } }
            ),
            titleVisibility: .visible,
            presenting: transaction
        ) { item in
            Button("Delete", role: .destructive) {
                store.delete(item)
                onDeleted()
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(message(for: item))
        }
    }

    private func message(for item: LedgerTransaction) -> String {
        let code = store.account(withID: item.accountID)?.currencyCode ?? store.currencyCode
        let name = item.type == .transfer ? "Transfer" : (item.vendor ?? item.category)
        let summary = "\(name), \(DisplayFormat.currency(item.amount, code: code))"
        return store.refundedAmount(for: item) > 0
            ? summary + ". Its linked refunds will be deleted too."
            : summary + ". This can't be undone."
    }
}

extension View {
    func transactionSwipeActions(_ transaction: LedgerTransaction) -> some View {
        modifier(TransactionSwipeActionsModifier(transaction: transaction))
    }

    func confirmsDeletion(
        of transaction: Binding<LedgerTransaction?>,
        onDeleted: @escaping () -> Void = {}
    ) -> some View {
        modifier(DeletionConfirmationModifier(transaction: transaction, onDeleted: onDeleted))
    }
}
