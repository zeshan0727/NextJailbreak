from pathlib import Path
import sys
root=Path(sys.argv[1])
def edit(path, changes):
 p=root/path;s=p.read_text()
 for old,new in changes:
  assert s.count(old)==1,(path,old,s.count(old))
  s=s.replace(old,new,1)
 p.write_text(s)
edit("MedTrack/Models.swift",[('    var floatingColor: String? = nil','''    var floatingColor: String? = nil
    var floatingShape: String? = nil
    var floatingSecondaryColor: String? = nil
    var floatingScore: Bool? = nil
    var floatingMarking: String? = nil
    var floatingPhoto: Data? = nil''')])
edit("MedTrack/Design.swift",[('import SwiftUI','import SwiftUI\nimport UIKit'),('''        Image(systemName: medicine.form.symbol)
            .font(.system(size: 21, weight: .medium))
            .foregroundStyle(medicine.form == .spray ? Color.indigo : MedDesign.blue)
            .frame(width: 44, height: 44)
            .background((medicine.form == .spray ? Color.indigo : MedDesign.blue).opacity(0.10), in: RoundedRectangle(cornerRadius: 13))''','''        PillArtwork(medicine: medicine)
            .frame(width: 35, height: 35)
            .frame(width: 44, height: 44)
            .background(MedDesign.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))''')])
(root/"MedTrack/PillAppearance.swift").write_text(r'''import SwiftUI
import UIKit
import PhotosUI

enum PillAppearance {
    static let shapes = ["Auto", "Round", "Oval", "Oblong", "Capsule", "Diamond", "Softgel", "Spray", "Liquid", "Other"]
    static let palette = ["Blue":"#3079EF","White":"#F2F3F5","Pink":"#ED8EAB","Yellow":"#FFD36B","Green":"#56BC87","Purple":"#9970DD"]
    static func shape(_ medicine: Medication) -> String {
        let value = medicine.floatingShape ?? "Auto"
        if value != "Auto", shapes.contains(value) { return value }
        return medicine.form == .tablet ? "Round" : medicine.form.rawValue
    }
    static func hex(_ value: String?) -> String {
        let s = value ?? "Blue"
        if let p = palette[s] { return p }
        if s.count == 7, s.hasPrefix("#"), UInt32(s.dropFirst(), radix: 16) != nil { return s.uppercased() }
        return "#3079EF"
    }
    static func color(_ value: String?) -> Color {
        let n = UInt32(hex(value).dropFirst(), radix: 16) ?? 0x3079EF
        return Color(red: Double((n >> 16)&255)/255, green: Double((n >> 8)&255)/255, blue: Double(n&255)/255)
    }
    static func hex(_ color: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return "#3079EF" }
        return String(format: "#%02X%02X%02X", Int(max(0,min(1,r))*255), Int(max(0,min(1,g))*255), Int(max(0,min(1,b))*255))
    }
    static func marking(_ s: String?) -> String {
        String((s ?? "").filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == " ") }.prefix(10))
    }
    static func thumbnail(_ data: Data?, limit: Int = 2400, dimension: CGFloat = 96) -> Data? {
        guard let data, data.count <= 20_000_000, let image = UIImage(data: data),
              image.size.width > 0, image.size.height > 0 else { return nil }
        let ratio = min(dimension / image.size.width, dimension / image.size.height)
        let size = CGSize(width: max(1, image.size.width * ratio), height: max(1, image.size.height * ratio))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        for quality in [0.85,0.65,0.45,0.25,0.12] {
            if let jpeg = resized.jpegData(compressionQuality: quality), jpeg.count <= limit { return jpeg }
        }
        return nil
    }
}
struct PillOutline: Shape {
    let kind: String
    func path(in rect: CGRect) -> Path {
        if kind == "Diamond" {
            var p = Path(); p.move(to: CGPoint(x: rect.midX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.midY)); p.closeSubpath(); return p
        }
        if kind == "Round" || kind == "Oval" || kind == "Softgel" { return Ellipse().path(in: rect) }
        return RoundedRectangle(cornerRadius: kind == "Capsule" ? rect.height/2 : rect.height*0.32).path(in: rect)
    }
}
struct PillArtwork: View {
    let medicine: Medication
    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            let kind = PillAppearance.shape(medicine)
            let color = PillAppearance.color(medicine.floatingColor)
            let outline = PillOutline(kind: kind)
            let w = d * (kind == "Round" ? 0.73 : kind == "Diamond" ? 0.82 : 0.92)
            let h = d * (kind == "Round" ? 0.73 : kind == "Diamond" ? 0.82 : kind == "Oval" || kind == "Softgel" ? 0.57 : 0.42)
            ZStack {
                if let data = medicine.floatingPhoto, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit().frame(width: d, height: d)
                        .clipShape(RoundedRectangle(cornerRadius: d*0.12))
                } else if ["Spray","Liquid","Other"].contains(kind) {
                    Image(systemName: kind == "Spray" ? "spraycan" : kind == "Liquid" ? "drop.fill" : "pills.fill")
                        .font(.system(size: d*0.62, weight: .medium)).foregroundStyle(color)
                } else {
                    ZStack {
                        HStack(spacing: 0) {
                            Rectangle().fill(color)
                            if kind == "Capsule" { Rectangle().fill(PillAppearance.color(medicine.floatingSecondaryColor ?? "White")) }
                        }
                        LinearGradient(colors: [.white.opacity(0.62), .clear, .black.opacity(0.20)], startPoint: .top, endPoint: .bottom)
                        if medicine.floatingScore ?? (kind == "Round") {
                            Rectangle().fill(.black.opacity(0.23)).frame(width: 1, height: h*0.75)
                        }
                        Text(PillAppearance.marking(medicine.floatingMarking))
                            .font(.system(size: max(5,d*0.105),weight: .semibold,design: .rounded))
                            .foregroundStyle(.black.opacity(0.58)).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .clipShape(outline)
                    .overlay(outline.strokeBorderCompat())
                    .frame(width: w, height: h)
                    .rotationEffect(.degrees(kind == "Capsule" ? -28 : 0))
                    .shadow(color: color.opacity(0.28), radius: d*0.065, x: 0, y: 2)
                }
            }.frame(width: geo.size.width, height: geo.size.height)
        }.accessibilityHidden(true)
    }
}
private extension PillOutline {
    func strokeBorderCompat() -> some View { stroke(Color.black.opacity(0.10), lineWidth: 0.6) }
}

struct AppearanceStudio: View {
    @Binding var medicine: Medication
    @State private var picked: PhotosPickerItem?
    @State private var photoError = false
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Spacer()
                PillArtwork(medicine: medicine).frame(width: 124,height: 124)
                    .padding(12).background(.thinMaterial,in: RoundedRectangle(cornerRadius: 24))
                Spacer()
            }
            Picker("Shape", selection: Binding(get: { medicine.floatingShape ?? "Auto" }, set: { medicine.floatingShape = $0 })) {
                ForEach(PillAppearance.shapes, id: \.self) { Text($0).tag($0) }
            }
            ColorPicker("Primary colour", selection: Binding(get: { PillAppearance.color(medicine.floatingColor) }, set: { medicine.floatingColor = PillAppearance.hex($0) }), supportsOpacity: false)
            if PillAppearance.shape(medicine) == "Capsule" {
                ColorPicker("Second colour", selection: Binding(get: { PillAppearance.color(medicine.floatingSecondaryColor ?? "White") }, set: { medicine.floatingSecondaryColor = PillAppearance.hex($0) }), supportsOpacity: false)
            }
            Toggle("Tablet score line", isOn: Binding(get: { medicine.floatingScore ?? (PillAppearance.shape(medicine) == "Round") }, set: { medicine.floatingScore = $0 }))
            TextField("Pill marking (optional)", text: Binding(get: { medicine.floatingMarking ?? "" }, set: { medicine.floatingMarking = PillAppearance.marking($0) }))
                .textInputAutocapitalization(.characters)
            PhotosPicker(selection: $picked, matching: .images) {
                Label("Choose actual medicine photo",systemImage:"photo")
            }
            if medicine.floatingPhoto != nil {
                Button(role: .destructive) { medicine.floatingPhoto = nil; picked = nil } label: { Label("Remove photo",systemImage:"trash") }
            }
            if photoError { Text("Could not load that photo. Choose another image.").font(.caption).foregroundStyle(.orange) }
            Text("Manually match your own medicine. Illustrations and photos are reminders, not a pill-identification service. The photo stays in your medication record and its backups; the floating preview uses a small thumbnail if supported.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: picked) { item in
            guard let item else { return }
            Task { @MainActor in
                do {
                    guard let data = try await item.loadTransferable(type: Data.self),
                          let jpeg = PillAppearance.thumbnail(data, limit: 24000, dimension: 256) else { photoError = true; return }
                    medicine.floatingPhoto = jpeg; photoError = false
                } catch { photoError = true }
            }
        }
    }
}
''')
edit("MedTrack/EditMedicationView.swift",[
 ('''            Picker("Floating pill colour", selection: Binding(
                get: { medicine.floatingColor ?? "Blue" },
                set: { medicine.floatingColor = $0 })) {
                ForEach(["Blue", "White", "Pink", "Yellow", "Green", "Purple"], id: \.self) { Text($0) }
            }
            Text("Choose the appearance yourself. A reminder illustration is not a pill-identification tool.")
                .font(.caption).foregroundStyle(.secondary)
''',''),
 ('                scheduleSection','''                Section("Appearance Studio") {
                    AppearanceStudio(medicine: $medicine)
                    Button {
                        ReminderService.shared.previewFloatingPill(medicine: medicine) { alertMessage = $0 }
                    } label: { Label("Test this appearance in 5 seconds", systemImage: "pills") }
                }
                scheduleSection''')])
settings=[("Speed",1.0,0.25,2.5,"Movement speed"),("Sensitivity",1.0,0.2,2.5,"Sensor sensitivity"),("Smoothness",0.65,0.0,1.0,"Motion smoothness"),("Bounce",0.72,0.0,0.98,"Bounce strength"),("Rotation",0.75,0.0,1.5,"Rotation speed")]
edit("MedTrack/MoreView.swift",[
 ('    @AppStorage("medtrack.floatingSize") private var floatingSize = 58.0','    @AppStorage("medtrack.floatingSize") private var floatingSize = 58.0\n'+'\n'.join(f'    @AppStorage("medtrack.floating{k}") private var floating{k} = {d}' for k,d,lo,hi,l in settings)),
 ('                        Button {\n                            ReminderService.shared.previewFloatingPill', '\n'.join(f'''                        VStack(alignment: .leading, spacing: 4) {{
                            Text("{l}: \\(floating{k}, specifier: "%.2f")")
                            Slider(value: $floating{k}, in: {lo}...{hi}, step: 0.05)
                        }}''' for k,d,lo,hi,l in settings)+'''
                        Button {
                            floatingSpeed = 1.0; floatingSensitivity = 1.0; floatingSmoothness = 0.65
                            floatingBounce = 0.72; floatingRotation = 0.75
                        } label: { Label("Reset movement settings", systemImage: "arrow.counterclockwise") }
                        Button {
                            ReminderService.shared.previewFloatingPill'''),
 ('                .onChange(of: floatingSize) { _ in store.rebuildReminders() }','                .onChange(of: floatingSize) { _ in store.rebuildReminders() }\n'+'\n'.join(f'                .onChange(of: floating{k}) {{ _ in store.rebuildReminders() }}' for k,d,lo,hi,l in settings)),
 ('                Section("About") {','''                Section("Widget") {
                    Button {
                        store.refreshWidget()
                        message = "Widget refresh requested. If the widget remains black after an update, restart the device and re-add it."
                    } label: { Label("Refresh Home Screen widget", systemImage: "arrow.clockwise") }
                }
                Section("About") {'''),
 ('1.3.3 • Test 12','1.3.4 • Test 13')])
edit("MedTrack/ReminderService.swift",[
 ('''            let color = medicine.floatingColor ?? "Blue"
            // Native notification remains available even when tweak is not installed.
            content.subtitle = "Floating • \(medicine.form.rawValue) • \(color) • \(mode) • \(Int(size))"
            content.threadIdentifier = "medtrack.float.\(medicine.id.uuidString).\(Int(scheduledDay.timeIntervalSince1970))"
            content.userInfo["floatingEnabled"] = true
            content.userInfo["floatingForm"] = medicine.form.rawValue
            content.userInfo["floatingColor"] = color
            content.userInfo["floatingMotion"] = mode
            content.userInfo["floatingSize"] = size''','''            applyFloatingAppearance(content, medicine: medicine, mode: mode, size: size)
            content.threadIdentifier = "medtrack.float.\(medicine.id.uuidString).\(Int(scheduledDay.timeIntervalSince1970))"'''),
 ('''    func previewFloatingPill(completion: @escaping (String) -> Void) {''','''    private func applyFloatingAppearance(_ content: UNMutableNotificationContent, medicine: Medication, mode: String, size: Double) {
        let d = UserDefaults.standard
        func setting(_ key: String, _ fallback: Double, _ lower: Double, _ upper: Double) -> Double {
            let value = d.object(forKey: "medtrack.floating" + key) as? Double ?? fallback
            return value.isFinite ? min(upper, max(lower, value)) : fallback
        }
        let shape = PillAppearance.shape(medicine), color = PillAppearance.hex(medicine.floatingColor)
        let secondary = PillAppearance.hex(medicine.floatingSecondaryColor ?? "White")
        let score = (medicine.floatingScore ?? (shape == "Round")) ? "1" : "0"
        let marking = PillAppearance.marking(medicine.floatingMarking)
        let speed = setting("Speed", 1, 0.25, 2.5), sensitivity = setting("Sensitivity", 1, 0.2, 2.5)
        let smoothness = setting("Smoothness", 0.65, 0, 1), bounce = setting("Bounce", 0.72, 0, 0.98)
        let rotation = setting("Rotation", 0.75, 0, 1.5)
        // Versioned, bounded fallback when SpringBoard does not expose userInfo.
        let numbers = [speed,sensitivity,smoothness,bounce,rotation].map { String(format:"%.2f", locale: Locale(identifier:"en_US_POSIX"), $0) }
        content.subtitle = (["Floating2",shape,color,mode,String(Int(size)),secondary,score,marking.isEmpty ? "_" : marking] + numbers).joined(separator:" • ")
        content.userInfo["floatingEnabled"] = true
        content.userInfo["floatingForm"] = shape
        content.userInfo["floatingColor"] = color
        content.userInfo["floatingMotion"] = mode
        content.userInfo["floatingSize"] = size
        content.userInfo["floatingSecondary"] = secondary
        content.userInfo["floatingScore"] = score == "1"
        content.userInfo["floatingMarking"] = marking
        content.userInfo["floatingSpeed"] = speed
        content.userInfo["floatingSensitivity"] = sensitivity
        content.userInfo["floatingSmoothness"] = smoothness
        content.userInfo["floatingBounce"] = bounce
        content.userInfo["floatingRotation"] = rotation
        if let jpeg = PillAppearance.thumbnail(medicine.floatingPhoto) {
            content.userInfo["floatingPhoto"] = jpeg
        }
    }

    func previewFloatingPill(medicine: Medication? = nil, completion: @escaping (String) -> Void) {'''),
 ('''        c.subtitle = "Floating • Capsule • Blue • Sensor • 58"
        c.threadIdentifier = "medtrack.float.preview"
        c.userInfo = ["floatingEnabled": true, "floatingPreview": true]''','''        let d = UserDefaults.standard
        let preview = medicine ?? Medication(brand: "Test pill", generic: "", instruction: "", form: .capsule)
        let mode = d.string(forKey: "medtrack.floatingMotion") == "Drift" ? "Drift" : "Sensor"
        let size = min(78, max(44, d.object(forKey: "medtrack.floatingSize") as? Double ?? 58))
        applyFloatingAppearance(c, medicine: preview, mode: mode, size: size)
        c.threadIdentifier = "medtrack.float.preview"
        c.userInfo["floatingPreview"] = true''')])
edit("MedTrack/CloudBackup.swift",[
 ('    var floatingSize: Double? = nil','    var floatingSize: Double? = nil\n'+'\n'.join(f'    var floating{k}: Double? = nil' for k,d,lo,hi,l in settings)),
 ('        snapshot.floatingSize = values.object(forKey: "medtrack.floatingSize") as? Double','        snapshot.floatingSize = values.object(forKey: "medtrack.floatingSize") as? Double\n'+'\n'.join(f'        snapshot.floating{k} = values.object(forKey: "medtrack.floating{k}") as? Double' for k,d,lo,hi,l in settings)),
 ('        if let floatingSize { values.set(min(78, max(44, floatingSize)), forKey: "medtrack.floatingSize") }','        if let floatingSize { values.set(min(78, max(44, floatingSize)), forKey: "medtrack.floatingSize") }\n'+'\n'.join(f'        if let floating{k}, floating{k}.isFinite {{ values.set(min({hi}, max({lo}, floating{k})), forKey: "medtrack.floating{k}") }}' for k,d,lo,hi,l in settings))])
edit("generate_project.py",[("'CURRENT_PROJECT_VERSION':'12'","'CURRENT_PROJECT_VERSION':'13'"),("'MARKETING_VERSION':'1.3.3'","'MARKETING_VERSION':'1.3.4'"),("'CloudBackup.swift','BackupView.swift','NotificationTone.swift'","'CloudBackup.swift','BackupView.swift','NotificationTone.swift','PillAppearance.swift'")])
print("Build 13: optional Codable appearance, custom colours, local photos, matching glyphs, motion controls, preview, widget refresh.")
