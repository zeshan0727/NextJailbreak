import SwiftUI

struct GardenTileLabel: View {
    let title: String
    let icon: String
    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 19, weight: .medium)).frame(height: 24)
            Text(title).font(G.text(14.5, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(G.ink)
        .frame(maxWidth: .infinity, minHeight: 76)
        .background(G.soft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Delete, with a question first.
struct GardenDeleteRow: View {
    let title: String
    let question: String
    let note: String
    let action: () -> Void
    @State private var asking = false
    var body: some View {
        Button { asking = true } label: {
            Text(title).font(G.text(16, .bold)).foregroundStyle(G.lateT)
                .frame(maxWidth: .infinity, minHeight: 52).background(G.surf, in: Capsule())
        }
        .buttonStyle(GardenPress())
        .confirmationDialog(question, isPresented: $asking, titleVisibility: .visible) {
            Button(title, role: .destructive, action: action)
        } message: { Text(note) }
    }
}

private struct GardenSettingsList<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14, content: content)
                .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(G.bg.ignoresSafeArea())
    }
}

struct GardenBankList: View {
    @EnvironmentObject private var store: AspireStore
    let open: (BankAccount) -> Void
    var body: some View {
        GardenSettingsList {
            if store.bankAccounts.isEmpty {
                GardenEmpty(title: "No bank account yet", message: "Tap Add. Your default account is printed on new invoices.")
            } else {
                Text("Your default account is printed on new invoices.").font(G.text(15)).foregroundStyle(G.mut)
                GardenCard {
                    ForEach(store.bankAccounts) { account in
                        Button { open(account) } label: {
                            GardenRow(
                                title: account.label.isEmpty ? account.bankName : account.label,
                                detail: [account.bankName, account.iban].filter { !$0.isEmpty }.joined(separator: ", "),
                                value: account.currencyCode,
                                note: account.isDefault ? "Default" : "",
                                tone: .good,
                                first: account.id == store.bankAccounts.first?.id
                            )
                        }
                        .buttonStyle(GardenPress())
                    }
                }
            }
        }
    }
}

struct GardenEmployeeList: View {
    @EnvironmentObject private var store: AspireStore
    let open: (Employee) -> Void
    var body: some View {
        GardenSettingsList {
            if store.employees.isEmpty {
                GardenEmpty(title: "No employees yet", message: "Tap Add. You can then choose who did each visit and invoice.")
            } else {
                GardenCard {
                    ForEach(store.employees) { person in
                        Button { open(person) } label: {
                            GardenRow(
                                title: person.name,
                                detail: person.role,
                                value: person.monthlySalary > 0 ? store.money(person.monthlySalary) : "",
                                note: person.isActive ? "Active" : "Inactive",
                                tone: person.isActive ? .good : .plain,
                                first: person.id == store.employees.first?.id
                            )
                        }
                        .buttonStyle(GardenPress())
                    }
                }
            }
        }
    }
}

struct GardenPriceList: View {
    @EnvironmentObject private var store: AspireStore
    let items: [CatalogItem]
    let searching: Bool
    let open: (CatalogItem) -> Void
    var body: some View {
        GardenSettingsList {
            if items.isEmpty {
                GardenEmpty(title: searching ? "No match" : "No items yet", message: searching ? "Try another item, service or category." : "Tap Add to save the services and products you quote often.")
            } else {
                Text("Used in quotations and manual invoices.").font(G.text(15)).foregroundStyle(G.mut)
                GardenCard(lazy: true) {
                    ForEach(items) { item in
                        Button { open(item) } label: {
                            GardenRow(
                                title: item.name,
                                detail: [item.details, item.category].filter { !$0.isEmpty }.joined(separator: ", "),
                                value: store.money(item.unitPrice),
                                note: item.isActive ? item.unit : "Paused",
                                first: item.id == items.first?.id
                            )
                        }
                        .buttonStyle(GardenPress())
                    }
                }
            }
        }
    }
}

struct GardenPrintList: View {
    var body: some View {
        GardenSettingsList {
            Text("Choose a document to change its text, logo, photos and layout.").font(G.text(15)).foregroundStyle(G.mut)
            GardenCard {
                ForEach(PrintDocumentKind.allCases) { kind in
                    NavigationLink(value: GardenRoute.printEditor(kind)) {
                        HStack(spacing: 14) {
                            Image(systemName: kind.icon).font(.system(size: 18)).foregroundStyle(G.leafT).frame(width: 26)
                            Text(kind.rawValue).font(G.text(16.5, .semibold)).foregroundStyle(G.ink)
                            Spacer()
                            Text("Edit").font(G.text(14.5, .semibold)).foregroundStyle(G.leafT)
                        }
                        .frame(minHeight: 60)
                        .overlay(alignment: .top) { if kind != PrintDocumentKind.allCases.first { GardenLine() } }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(GardenPress())
                }
            }
        }
    }
}
