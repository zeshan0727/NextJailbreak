import SwiftUI
import UIKit

struct ServerSetupView: View {
    @EnvironmentObject private var vpn: VPNController
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var sharedSecret = ""
    @State private var saving = false
    @State private var confirmRemove = false
    @State private var copied = false

    static let setupCommand = "wget https://get.vpnsetup.net -O vpn.sh && sudo sh vpn.sh"

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Server IP or hostname", text: $server)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("VPN username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(vpn.hasPassword ? "VPN password (saved)" : "VPN password", text: $password)
                    SecureField(vpn.hasSharedSecret ? "IPsec PSK (saved)" : "IPsec PSK", text: $sharedSecret)
                } header: {
                    Text("Your Turkey server")
                } footer: {
                    Text("Uses the iPhone's built-in IPsec client. Leave a saved field empty to keep it. The password and PSK stay in this iPhone's keychain.")
                }

                Section {
                    Button {
                        save()
                    } label: {
                        HStack {
                            Spacer()
                            if saving { ProgressView() } else { Text("Save and install VPN profile").bold() }
                            Spacer()
                        }
                    }
                    .disabled(saving || server.trimmingCharacters(in: .whitespaces).isEmpty || username.trimmingCharacters(in: .whitespaces).isEmpty)
                } footer: {
                    Text("The first time, iOS asks to add a VPN configuration. Tap Allow and enter your passcode.")
                }

                Section {
                    Text("1. Rent a small Ubuntu or Debian VPS located in Turkey (Istanbul is common).")
                    Text("2. Connect to it over SSH and run:")
                    HStack(alignment: .top) {
                        Text(Self.setupCommand)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer(minLength: 8)
                        Button {
                            UIPasteboard.general.string = Self.setupCommand
                            Haptics.success()
                            copied = true
                        } label: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Copy command")
                    }
                    Text("3. When it finishes it prints your server IP, IPsec PSK, username and password. Enter them above.")
                    Text("4. Allow UDP ports 500 and 4500 in the provider's firewall if it has one.")
                } header: {
                    Text("Set up a server")
                } footer: {
                    Text("This uses the open-source hwdsl2/setup-ipsec-vpn script.")
                }

                if vpn.isInstalled {
                    Section {
                        Button("Remove VPN profile", role: .destructive) {
                            confirmRemove = true
                        }
                    }
                }
            }
            .navigationTitle("Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .confirmationDialog("Remove the VPN profile and saved password?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    vpn.removeProfile { dismiss() }
                }
            }
            .onAppear {
                name = vpn.config.name
                server = vpn.config.server
                username = vpn.config.username
            }
        }
    }

    private func save() {
        saving = true
        var config = vpn.config
        config.name = name
        config.server = server
        config.username = username
        vpn.save(config, password: password, sharedSecret: sharedSecret) { ok in
            saving = false
            if ok {
                Haptics.success()
                dismiss()
            } else {
                Haptics.error()
            }
        }
    }
}
