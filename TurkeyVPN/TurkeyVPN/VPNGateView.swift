import SwiftUI
import UIKit

struct VPNGateView: View {
    @EnvironmentObject private var gate: VPNGateStore
    @Environment(\.openURL) private var openURL

    @State private var shareItem: ShareItem?
    @State private var exportError: String?

    private let openVPNStoreURL = URL(string: "https://apps.apple.com/app/id590379981")!

    private var openVPNInstalled: Bool {
        guard let url = URL(string: "openvpn://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    statusRow
                }

                if !gate.servers.isEmpty {
                    Section("Turkey servers") {
                        ForEach(gate.servers) { server in
                            serverRow(server)
                        }
                    }
                }

                Section {
                    Label("Volunteers run these servers, so the operator can see traffic that isn't already encrypted. Don't use them for banking or important logins.", systemImage: "hand.raised.fill")
                    Label("Tapping a server opens its config in OpenVPN Connect. If it asks for a login, use vpn / vpn.", systemImage: "arrow.up.forward.app")
                    if !openVPNInstalled {
                        Button {
                            openURL(openVPNStoreURL)
                        } label: {
                            Label("Get OpenVPN Connect (free)", systemImage: "arrow.down.app.fill")
                        }
                    }
                } header: {
                    Text("About VPN Gate")
                }
                .font(.footnote)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("VPN Gate")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Haptics.tap()
                        gate.refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(gate.isLoading)
                    .accessibilityLabel("Refresh")
                }
            }
            .refreshable {
                await gate.refreshAsync()
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .alert("Couldn't export", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(exportError ?? "")
            }
            .onAppear {
                if gate.lastUpdated == nil { gate.refresh() }
            }
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        if gate.isLoading && gate.lastUpdated == nil {
            HStack(spacing: 12) {
                ProgressView()
                Text("Downloading the VPN Gate list…")
            }
        } else if let error = gate.errorMessage, gate.lastUpdated == nil {
            VStack(alignment: .leading, spacing: 6) {
                Label("Couldn't load the list", systemImage: "wifi.exclamationmark")
                    .font(.headline)
                Text(error).font(.footnote).foregroundStyle(.secondary)
            }
        } else if gate.servers.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label("No Turkey servers right now", systemImage: "moon.zzz.fill")
                    .font(.headline)
                Text("\(gate.totalServers) servers are online in other countries. Turkish relays appear now and then, so pull down to check again, or use your own server on the Connect tab.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let updated = gate.lastUpdated {
                    Text("Checked \(updated.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Label("\(gate.servers.count) in Turkey", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(Theme.green)
                if let updated = gate.lastUpdated {
                    Text("Out of \(gate.totalServers) online · checked \(updated.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func serverRow(_ server: VPNGateServer) -> some View {
        Button {
            export(server)
        } label: {
            HStack(spacing: 12) {
                Text("🇹🇷").font(.title2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(server.hostName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("\(server.ip) · \(server.transportText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(server.speedText) · \(server.pingText) · \(server.sessions) users · up \(server.uptimeText)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(Theme.red)
            }
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = server.ip
            } label: {
                Label("Copy IP", systemImage: "doc.on.doc")
            }
        }
    }

    private func export(_ server: VPNGateServer) {
        Haptics.tap()
        do {
            let url = try server.writeConfigFile()
            AppLog.shared.add("VPN Gate: exported \(server.hostName) (\(server.ip))")
            shareItem = ShareItem(url: url)
        } catch {
            exportError = error.localizedDescription
            AppLog.shared.add("VPN Gate: export failed – \(error.localizedDescription)")
        }
    }
}
