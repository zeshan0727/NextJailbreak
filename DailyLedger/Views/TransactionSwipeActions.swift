import SwiftUI

/// What a row's swipe or long-press asked for. One per list, so the rows
/// themselves stay light while scrolling.
final class TransactionRowActions: ObservableObject {
    enum RowSheet: Identifiable {
        case edit(LedgerTransaction), refund(LedgerTransaction)

        var id: String {
            switch self {
            case .edit(let transaction): return "edit-\(transaction.id)"
            case .refund(let transaction): return "refund-\(transaction.id)"
            }
        }
    }

    @Published var sheet: RowSheet?
    @Published var deleting: LedgerTransaction?
}

private struct TransactionRowActionsKey: EnvironmentKey {
    static let defaultValue: TransactionRowActions? = nil
}

extension EnvironmentValues {
    var transactionRowActions: TransactionRowActions? {
        get { self[TransactionRowActionsKey.self] }
        set { self[TransactionRowActionsKey.self] = newValue }
    }
}

/// Shows the edit, refund and delete screens for every row inside a list.
private struct TransactionActionHostModifier: ViewModifier {
    @EnvironmentObject private var store: LedgerStore
    @StateObject private var actions = TransactionRowActions()

    func body(content: Content) -> some View {
        content
            .environment(\.transactionRowActions, actions)
            .confirmsDeletion(of: $actions.deleting)
            .sheet(item: $actions.sheet) { sheet in
                Group {
                    switch sheet {
                    case .refund(let transaction):
                        RefundTransactionView(transaction: transaction)
                    case .edit(let transaction):
                        if transaction.type == .transfer {
                            TransferView(transaction: transaction)
                        } else {
                            AddTransactionView(transaction: transaction)
                        }
                    }
                }
                .environmentObject(store)
            }
    }
}

/// Swipe and long-press actions for a transaction row. Swiping needs a List;
/// the long-press menu works everywhere.
private struct TransactionSwipeActionsModifier: ViewModifier {
    @EnvironmentObject private var store: LedgerStore
    @Environment(\.transactionRowActions) private var actions
    let transaction: LedgerTransaction

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                // No destructive role: List would remove the row before the
                // confirmation is answered.
                Button { actions?.deleting = transaction } label: {
                    Label("Delete", systemImage: "trash")
                }
                .tint(AppTheme.Solid.red)

                if canRefund {
                    Button { actions?.sheet = .refund(transaction) } label: {
                        Label("Refund", systemImage: "arrow.uturn.backward.circle")
                    }
                    .tint(AppTheme.Solid.green)
                }

                Button { actions?.sheet = .edit(transaction) } label: {
                    Label("Edit", systemImage: "pencil")
                }
                .tint(AppTheme.Solid.blue)
            }
            .contextMenu {
                Button { actions?.sheet = .edit(transaction) } label: {
                    Label("Edit", systemImage: "pencil")
                }
                if canRefund {
                    Button { actions?.sheet = .refund(transaction) } label: {
                        Label("Refund", systemImage: "arrow.uturn.backward.circle")
                    }
                }
                Button(role: .destructive) { actions?.deleting = transaction } label: {
                    Label("Delete", systemImage: "trash")
                }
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
    /// Needed once around any container that uses `transactionSwipeActions`.
    /// NLList already includes it.
    func transactionActionHost() -> some View {
        modifier(TransactionActionHostModifier())
    }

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
