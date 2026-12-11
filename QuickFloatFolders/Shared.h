#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <notify.h>
static NSString *const QFPath = @"/var/mobile/Library/Preferences/com.nextsolution.quickfloatfolders.plist";
static const char *QFNotify = "com.nextsolution.quickfloatfolders.changed";
static inline NSDictionary *QFDefaults(void) {
 return @{@"enabled":@YES,@"haptic":@YES,@"side":@"Nearest",@"size":@54,@"opacity":@0.9,@"edge":@0.06,@"autoHide":@5,@"folders":@[
 @{@"name":@"Favorites",@"apps":@[@"com.apple.mobilesafari",@"com.apple.MobileSMS",@"com.apple.mobileslideshow"]},
 @{@"name":@"Work",@"apps":@[@"com.apple.mobilemail",@"com.apple.mobilenotes",@"com.apple.DocumentsApp"]},
 @{@"name":@"Tools",@"apps":@[@"com.apple.Preferences",@"com.apple.calculator",@"com.apple.camera"]}]};
}
static inline NSMutableDictionary *QFRead(void) {
 NSMutableDictionary *d=[QFDefaults() mutableCopy]; NSDictionary *saved=[NSDictionary dictionaryWithContentsOfFile:QFPath]; if(saved) [d addEntriesFromDictionary:saved]; 
 if(![d[@"folders"] isKindOfClass:NSArray.class] || [d[@"folders"] count]!=3) d[@"folders"]=QFDefaults()[@"folders"];
 return d;
}
static inline BOOL QFWrite(NSDictionary *d) {
 BOOL ok=[d writeToFile:QFPath atomically:YES]; if(ok) notify_post(QFNotify); return ok;
}
static inline id QFGet(id obj, NSString *method) {
 SEL s=NSSelectorFromString(method); return [obj respondsToSelector:s] ? ((id(*)(id,SEL))objc_msgSend)(obj,s) : nil;
}
static inline id QFWorkspace(void) { return QFGet(NSClassFromString(@"LSApplicationWorkspace"),@"defaultWorkspace"); }
static inline NSString *QFName(NSString *bid) {
 Class c=NSClassFromString(@"LSApplicationProxy"); SEL s=NSSelectorFromString(@"applicationProxyForIdentifier:");
 id a=[c respondsToSelector:s]?((id(*)(id,SEL,id))objc_msgSend)(c,s,bid):nil;
 id n=QFGet(a,@"localizedName"); return [n isKindOfClass:NSString.class]&&[n length]?n:bid;
}
static inline UIImage *QFIcon(NSString *bid) {
 SEL s=NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
 if([UIImage respondsToSelector:s]) { UIImage *i=((id(*)(id,SEL,id,NSInteger,CGFloat))objc_msgSend)(UIImage.class,s,bid,2,UIScreen.mainScreen.scale); if(i) return [i imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]; }
 return [[UIImage systemImageNamed:@"app.fill"] imageWithTintColor:UIColor.systemGrayColor renderingMode:UIImageRenderingModeAlwaysOriginal];
}
static inline BOOL QFOpen(NSString *bid) {
 id w=QFWorkspace(); SEL s=NSSelectorFromString(@"openApplicationWithBundleID:");
 return [w respondsToSelector:s] && ((BOOL(*)(id,SEL,id))objc_msgSend)(w,s,bid);
}
