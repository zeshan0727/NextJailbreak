import Foundation
import CoreFoundation

@MainActor enum BulletBridge {
    struct Event: Codable {
        let id: String
        let state: String
        let name: String
        let number: Int
        let timestamp: Double
        let tone: String?
    }
    static func publishTones() {
        guard let base = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first else { return }
        let values = Dictionary(uniqueKeysWithValues:["started","success","failure"].map { ($0,BuildTone.selected(for:$0).rawValue) })
        do { try JSONEncoder().encode(values).write(to:base.appendingPathComponent("NexaBuildBulletTones.json"),options:.atomic) }
        catch { NSLog("NexaBuild Bullet tone settings write failed") }
    }
    static func publishMonitor(enabled: Bool,started: Bool,success: Bool,failure: Bool) {
        guard let base = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first else { return }
        let settings = ["enabled":enabled,"started":started,"success":success,"failure":failure]
        do {
            try JSONEncoder().encode(settings).write(to:base.appendingPathComponent("NexaBuildBulletMonitor.json"),options:.atomic)
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),CFNotificationName(rawValue:"com.nextsolution.nexabuildbullet.monitor" as CFString),nil,nil,true)
        } catch { NSLog("NexaBuild Bullet monitor configuration write failed") }
    }
    static func emit(state: String,name: String,number: Int,eventID: String? = nil) {
        guard let base = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first else { return }
        let url = base.appendingPathComponent("NexaBuildBulletEvents.json")
        var events = (try? Data(contentsOf:url)).flatMap { try? JSONDecoder().decode([Event].self,from:$0) } ?? []
        let now = Date().timeIntervalSince1970
        events = Array(events.filter{ now-$0.timestamp<120 }.suffix(19))
        events.append(Event(id:eventID ?? UUID().uuidString,state:state,name:String(name.prefix(160)),number:number,timestamp:now,tone:BuildTone.selected(for:state).rawValue))
        do {
            try JSONEncoder().encode(events).write(to:url,options:.atomic)
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),CFNotificationName(rawValue:"com.nextsolution.nexabuildbullet.event" as CFString),nil,nil,true)
        } catch {
            NSLog("NexaBuild Bullet bridge write failed")
        }
    }
}
