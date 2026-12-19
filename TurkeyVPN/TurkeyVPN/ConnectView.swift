import SwiftUI
import NetworkExtension

struct ConnectView: View {
    @Binding var selectedTab: AppTab

    @EnvironmentObject private var vpn: VPNController
    @EnvironmentObject private var gate: VPNGateStore
    @EnvironmentObject private var ipLookup: IPLookup

    @State private var showSetup = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background
                ScrollView {
                    VStack(spacing: 18) {
                        powerButton
                            .padding(.top, 12)
                        statusBlock
                        ipCard
                        ownServerCard
                        gateCard
                        if let error = vpn.lastError {
                            Card {
                                Label(error, systemImage: "exclamationmark.triangle.fill")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.amber)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("Turkey VPN")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSetup = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("Server settings")
                }
            }
            .sheet(isPresented: $showSetup) {
                ServerSetupView()
            }
            .onAppear {
                if gate.lastUpdated == nil { gate.refresh() }
                if ipLookup.result == nil { ipLookup.check() }
            }
            .onChange(of: vpn.status) { newStatus in
                switch newStatus {
                case .connected:
                    Haptics.success()
                    // Give the tunnel a moment before checking the new IP.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { ipLookup.check() }
                case .disconnected:
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { ipLookup.check() }
                default:
                    break
                }
            }
        }
    }

    // MARK: - Power button

    private var ringColor: Color {
        switch vpn.status {
        case .connected: return Theme.green
        case .connecting, .reasserting, .disconnecting: return Theme.amber
        default: return Color.white.opacity(0.25)
        }
    }

    private var powerButton: some View {
        Button {
            Haptics.tap()
            if vpn.canConnect {
                vpn.toggle()
            } else {
                showSetup = true
            }
        } label: {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Theme.red.opacity(vpn.status == .connected ? 0.55 : 0.25), .clear],
                            center: .center,
                            startRadius: 10,
                            endRadius: 130
                        )
                    )
                    .frame(width: 230, height: 230)
                Circle()
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .frame(width: 170, height: 170)
                    .shadow(color: ringColor.opacity(0.6), radius: vpn.status == .connected ? 18 : 6)
                Circle()
                    .fill(Color.black.opacity(0.35))
                    .frame(width: 150, height: 150)
                VStack(spacing: 8) {
                    Image(systemName: "power")
                        .font(.system(size: 44, weight: .bold))
                    Text(buttonCaption)
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .opacity(0.8)
                }
                .foregroundStyle(.white)
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: vpn.status)
        }
        .buttonStyle(.plain)
        .disabled(vpn.isBusy)
        .accessibilityLabel(vpn.isActive ? "Disconnect" : "Connect")
    }

    private var buttonCaption: String {
        if !vpn.canConnect { return "Set up" }
        return vpn.isActive ? "Tap to stop" : "Tap to connect"
    }

    private var statusBlock: some View {
        VStack(spacing: 4) {
            Text(vpn.statusText)
                .font(.title2.weight(.bold))
            if let since = vpn.connectedSince {
                TimelineView(.periodic(from: since, by: 1)) { context in
                    Text(Self.duration(from: since, to: context.date))
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(vpn.canConnect ? vpn.config.name : "Add your Turkey server to connect with one tap")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: - Cards

    private var ipCard: some View {
        Card {
            HStack {
                Label("Your current IP", systemImage: "location.circle.fill")
                    .font(.headline)
                Spacer()
                Button {
                    Haptics.tap()
                    ipLookup.check()
                } label: {
                    if ipLookup.isChecking {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(ipLookup.isChecking)
                .accessibilityLabel("Check IP again")
            }
            if let result = ipLookup.result {
                Text(result.summary)
                    .font(.subheadline.weight(.medium))
                    .textSelection(.enabled)
                Text(result.isTurkey ? "You're showing a Turkish IP." : "Not a Turkish IP yet.")
                    .font(.footnote)
                    .foregroundStyle(result.isTurkey ? Theme.green : .secondary)
            } else if let error = ipLookup.errorMessage {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Checking…").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var ownServerCard: some View {
        Card {
            HStack {
                Label("My Turkey server", systemImage: "server.rack")
                    .font(.headline)
                Spacer()
                Text(vpn.canConnect ? "One tap" : "Not set up")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((vpn.canConnect ? Theme.green : Color.white).opacity(0.15), in: Capsule())
            }
            if vpn.canConnect {
                Text("\(vpn.config.server) · IPsec")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } else {
                Text("Your own server gives a steady Turkish IP. Rent a small VPS in Turkey, run the setup command, then paste the details here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button(vpn.canConnect ? "Edit server" : "Set up server") {
                showSetup = true
            }
            .font(.subheadline.weight(.semibold))
        }
    }

    private var gateCard: some View {
        Card {
            HStack {
                Label("Free VPN Gate servers", systemImage: "globe.europe.africa.fill")
                    .font(.headline)
                Spacer()
                if gate.isLoading { ProgressView() }
            }
            Group {
                if gate.lastUpdated == nil && gate.isLoading {
                    Text("Looking for Turkey servers…")
                } else if !gate.servers.isEmpty {
                    Text("\(gate.servers.count) Turkey server\(gate.servers.count == 1 ? "" : "s") up right now")
                        .foregroundStyle(Theme.green)
                } else if gate.errorMessage != nil {
                    Text("Couldn't load the VPN Gate list.")
                } else {
                    Text("No Turkey servers right now (\(gate.totalServers) in other countries). They come and go, so check again later.")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            Button(gate.servers.isEmpty ? "View list" : "Open Turkey servers") {
                selectedTab = .gate
            }
            .font(.subheadline.weight(.semibold))
        }
    }

    static func duration(from start: Date, to end: Date) -> String {
        let seconds = max(Int(end.timeIntervalSince(start)), 0)
        return String(format: "%02d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    }
}
