from pathlib import Path
import re,sys
root=Path(sys.argv[1])
def edit(path, fn):
 p=root/path;s=p.read_text();t=fn(s);assert s!=t,path;p.write_text(t)
def one(s,a,b):
 assert s.count(a)==1,(a,s.count(a));return s.replace(a,b,1)
def more(s):
 s,n=re.subn(r'(?m)^    @AppStorage\("medtrack\.floating[^"]*"\) private var floating[^\n]+\n','',s)
 assert n==8,n
 a=s.index('                Section("Floating medication reminders") {')
 b=s.index('                Section("Notification sounds") {',a)
 s=s[:a]+'''                Section("Floating medication reminders") {
                    Text("Managed by Notify Glow. Enable MedTrack medicine pills in its Floating Icons settings. All motion and glow controls are shared there.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button {
                        ReminderService.shared.previewFloatingPill { result in message = result }
                    } label: { Label("Test pill in 5 seconds", systemImage: "pills") }
                }

'''+s[b:]
 return one(s,'1.3.4 • Test 13','1.3.5 • Test 14')
edit("MedTrack/MoreView.swift",more)
def reminder(s):
 a=s.index('        if UserDefaults.standard.bool(forKey: "medtrack.floatingEnabled") {')
 b=s.index('        return content',a)
 s=s[:a]+'''        // Always supply appearance information for the unified Notify Glow renderer.
        // Notify Glow owns the single opt-in switch and all movement preferences.
        applyFloatingAppearance(content, medicine: medicine, mode: "Sensor", size: 58)
        content.threadIdentifier = "medtrack.float.\\(medicine.id.uuidString).\\(Int(scheduledDay.timeIntervalSince1970))"
'''+s[b:]
 # Remove old duplicated motion reads, retain backwards-compatible metadata layout.
 a=s.index('        let d = UserDefaults.standard',s.index('    private func applyFloatingAppearance('))
 b=s.index('        let shape = PillAppearance.shape',a)
 s=s[:a]+s[b:]
 a=s.index('        let speed = setting("Speed"')
 b=s.index('        // Versioned, bounded fallback',a)
 s=s[:a]+'''        let speed = 1.0, sensitivity = 1.0, smoothness = 0.65, bounce = 0.72, rotation = 0.75
'''+s[b:]
 s=one(s,'        content.userInfo["floatingEnabled"] = true','        content.userInfo["floatingEnabled"] = true\\n        content.userInfo["floatingName"] = medicine.brand'.replace('\\\\n','\\n'))
 a=s.index('        let d = UserDefaults.standard',s.index('    func previewFloatingPill('))
 b=s.index('        c.threadIdentifier = "medtrack.float.preview"',a)
 s=s[:a]+'''        let preview = medicine ?? Medication(brand: "Test pill", generic: "", instruction: "", form: .capsule)
        applyFloatingAppearance(c, medicine: preview, mode: "Sensor", size: 58)
'''+s[b:]
 return s
edit("MedTrack/ReminderService.swift",reminder)
edit("generate_project.py",lambda s:one(one(s,"'CURRENT_PROJECT_VERSION':'13'","'CURRENT_PROJECT_VERSION':'14'"),"'MARKETING_VERSION':'1.3.4'","'MARKETING_VERSION':'1.3.5'"))
assert 'floatingEnabled' not in (root/'MedTrack/MoreView.swift').read_text()
print("Unified Notify Glow handoff; no duplicate floating motion settings. Appearance and existing medicine records retained.")
