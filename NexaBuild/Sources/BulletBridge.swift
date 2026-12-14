import Foundation
import CoreFoundation

@MainActor enum BulletBridge {
    struct Event: Codable {
        let id: String
        let state: String
        let name: String
        let number: Int
        let timestamp: Double
    }
    static func emit(state: String,name: String,number: Int) {
        guard let base = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first else { return }
        let url = base.appendingPathComponent("NexaBuildBulletEvents.json")
        var events = (try? Data(contentsOf:url)).flatMap { try? JSONDecoder().decode([Event].self,from:$0) } ?? []
        let now = Date().timeIntervalSince1970
        events = Array(events.filter{ now-$0.timestamp<120 }.suffix(19))
        events.append(Event(id:UUID().uuidString,state:state,name:String(name.prefix(160)),number:number,timestamp:now))
        do {
            try JSONEncoder().encode(events).write(to:url,options:.atomic)
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),CFNotificationName(rawValue:"com.nextsolution.nexabuildbullet.event" as CFString),nil,nil,true)
        } catch {
            NSLog("NexaBuild Bullet bridge write failed")
        }
    }
}
