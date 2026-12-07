import Foundation
import UserNotifications
final class ReceiveNotifications:NSObject,UNUserNotificationCenterDelegate {
    static let shared=ReceiveNotifications()
    private let center=UNUserNotificationCenter.current()
    func prepare(){
        center.delegate=self
        center.getNotificationSettings{settings in
            if settings.authorizationStatus == .notDetermined {
                self.center.requestAuthorization(options:[.alert,.sound,.badge]){_,_ in}
            }
        }
    }
    func received(id:String,name:String){
        let content=UNMutableNotificationContent()
        content.title="File received from Windows"
        content.body=name
        content.sound = .default
        center.add(UNNotificationRequest(identifier:"receive-"+id,content:content,trigger:nil)){_ in}
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping(UNNotificationPresentationOptions)->Void){
        completionHandler([.banner,.list,.sound])
    }
}
