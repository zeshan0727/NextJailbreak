import SwiftUI
import AVFoundation
import AudioToolbox
import UserNotifications

enum BuildTone: String, CaseIterable, Identifiable {
    case system, silent, pulse, crystal, beacon, orbit, ripple, nova, spark, ascension, triumph, aurora, sonar, alert, descending, radar, digital
    var id: String { rawValue }
    var name: String {
        switch self {
        case .system: return "System default"
        case .silent: return "Silent"
        default: return rawValue.capitalized
        }
    }
    var filename: String { "nexa_"+rawValue+".wav" }
    var notificationSound: UNNotificationSound? {
        switch self {
        case .system: return .default
        case .silent: return nil
        default: return UNNotificationSound(named:UNNotificationSoundName(rawValue:filename))
        }
    }
    static func key(_ state: String) -> String { "nexabuild.tone."+state }
    static func fallback(_ state: String) -> BuildTone {
        switch state {
        case "started": return .pulse
        case "success": return .triumph
        case "failure": return .descending
        default: return .system
        }
    }
    static func selected(for state: String) -> BuildTone {
        if let raw = UserDefaults.standard.string(forKey:key(state)), let value = BuildTone(rawValue:raw) { return value }
        return fallback(state)
    }
}

@MainActor final class TonePreview: ObservableObject {
    private var player: AVAudioPlayer?
    @Published var error = ""
    func play(_ tone: BuildTone) {
        stop()
        error = ""
        guard tone != .silent else { return }
        if tone == .system {
            // The actual system notification sound is controlled by iOS.
            AudioServicesPlaySystemSound(1007)
            return
        }
        guard let url = Bundle.main.url(forResource:"nexa_"+tone.rawValue,withExtension:"wav") else {
            error = "Tone resource unavailable."
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient,mode:.default)
            try AVAudioSession.sharedInstance().setActive(true)
            player = try AVAudioPlayer(contentsOf:url)
            player?.prepareToPlay()
            if player?.play() != true { error = "Unable to preview tone." }
        } catch { self.error = error.localizedDescription }
    }
    func stop() { player?.stop(); player=nil }
}

struct ToneSettingsView: View {
    @AppStorage("nexabuild.tone.started") private var started = BuildTone.pulse.rawValue
    @AppStorage("nexabuild.tone.success") private var success = BuildTone.triumph.rawValue
    @AppStorage("nexabuild.tone.failure") private var failure = BuildTone.descending.rawValue
    @StateObject private var preview = TonePreview()
    @State private var selection = "started"
    private var current: Binding<String> {
        switch selection {
        case "success": return $success
        case "failure": return $failure
        default: return $started
        }
    }
    var body: some View {
        List {
            Section {
                Picker("Build status",selection:$selection) {
                    Text("Started").tag("started")
                    Text("Success").tag("success")
                    Text("Failed").tag("failure")
                }.pickerStyle(.segmented)
                LabeledContent("Selected",value:(BuildTone(rawValue:current.wrappedValue) ?? BuildTone.fallback(selection)).name)
            }
            Section("Custom tones") {
                ForEach(BuildTone.allCases.filter{$0 != .system && $0 != .silent}) { tone in toneRow(tone) }
            }
            Section("Other") {
                toneRow(.system)
                toneRow(.silent)
            }
            Section {
                Button("Reset to recommended tones") {
                    started=BuildTone.pulse.rawValue
                    success=BuildTone.triumph.rawValue
                    failure=BuildTone.descending.rawValue
                    preview.stop()
                }
                if !preview.error.isEmpty { Text(preview.error).font(.caption).foregroundStyle(.red) }
                Text("Tap a tone to select and hear it, or use the play button to preview without changing your selection. System default preview is illustrative; actual sound follows iOS. Silent mode, Focus and notification permissions still apply.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Notification tones")
        .onDisappear { preview.stop() }
        .onChange(of:selection) { _ in preview.stop() }
        .onChange(of:started) { _ in BulletBridge.publishTones() }
        .onChange(of:success) { _ in BulletBridge.publishTones() }
        .onChange(of:failure) { _ in BulletBridge.publishTones() }
    }
    private func toneRow(_ tone: BuildTone) -> some View {
        HStack {
            Button {
                current.wrappedValue=tone.rawValue
                preview.play(tone)
            } label: {
                HStack {
                    Image(systemName:current.wrappedValue == tone.rawValue ? "checkmark.circle.fill" : "circle").foregroundStyle(current.wrappedValue == tone.rawValue ? Color.accentColor : Color.secondary)
                    Text(tone.name).foregroundStyle(.primary)
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if tone != .silent {
                Button { preview.play(tone) } label: {
                    Image(systemName:"play.circle").font(.title2)
                }.buttonStyle(.borderless).accessibilityLabel("Preview "+tone.name)
            }
        }
    }
}
