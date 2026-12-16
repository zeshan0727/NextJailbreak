#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <notify.h>
static NSString *const QFPath = @"/var/mobile/Library/Preferences/com.nextsolution.quickfloatfolders.plist";
static const char *QFNotify = "com.nextsolution.quickfloatfolders.changed";
static inline NSDictionary *QFDefaults(void) {
 return @{@"enabled":@YES,@"haptic":@YES,@"side":@"Nearest",@"sidebarMode":@"Both",@"size":@54,@"opacity":@0.9,@"edge":@0.06,@"autoHide":@5,@"accent":@"Violet",@"theme":@"Glass",@"shape":@"Circle",@"glyph":@"Grid",@"controls":@[@"brightness",@"volume",@"flashlight",@"wifi",@"bluetooth",@"rotation",@"lowpower",@"controlcenter"],@"folders":@[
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

static inline UIColor *QFAccent(NSDictionary *c) {
 NSString *a=c[@"accent"];
 if([a isEqual:@"Blue"])return [UIColor colorWithRed:.12 green:.48 blue:1 alpha:1];
 if([a isEqual:@"Teal"])return [UIColor colorWithRed:0 green:.72 blue:.78 alpha:1];
 if([a isEqual:@"Pink"])return [UIColor colorWithRed:1 green:.28 blue:.60 alpha:1];
 if([a isEqual:@"Orange"])return [UIColor colorWithRed:1 green:.48 blue:.18 alpha:1];
 if([a isEqual:@"Graphite"])return [UIColor colorWithWhite:.45 alpha:1];
 return [UIColor colorWithRed:.48 green:.26 blue:.96 alpha:1];
}
static inline NSDictionary *QFControl(NSString *key, NSString *name, NSString *icon, BOOL direct) {
 return @{@"key":key,@"name":name,@"icon":icon,@"direct":@(direct)};
}
static inline NSArray *QFControlCatalog(void) {
 NSMutableArray *rows=[@[
 QFControl(@"brightness",@"Brightness",@"sun.max.fill",YES),QFControl(@"volume",@"Volume",@"speaker.wave.2.fill",YES),
 QFControl(@"flashlight",@"Flashlight",@"flashlight.on.fill",YES),QFControl(@"wifi",@"Wi-Fi",@"wifi",YES),
 QFControl(@"bluetooth",@"Bluetooth",@"antenna.radiowaves.left.and.right",YES),QFControl(@"rotation",@"Rotation Lock",@"lock.rotation",YES),
 QFControl(@"lowpower",@"Low Power Mode",@"battery.25",YES),QFControl(@"airplane",@"Airplane Mode",@"airplane",YES),
 QFControl(@"nexalens",@"Nexa Lens",@"text.viewfinder",YES),QFControl(@"nexaremote",@"Nexa Remote",@"appletvremote.gen4",YES),
 QFControl(@"controlcenter",@"Open Control Center",@"switch.2",YES)
 ] mutableCopy];
 NSMutableSet *seen=[NSMutableSet set]; NSMutableArray *roots=[@[@"/System/Library/ControlCenter/Bundles",@"/Library/ControlCenter/Bundles",@"/var/jb/Library/ControlCenter/Bundles"] mutableCopy];
 NSString *prefix=[NSBundle.mainBundle.bundlePath stringByDeletingLastPathComponent].stringByDeletingLastPathComponent;
 if(prefix.length>1)[roots addObject:[prefix stringByAppendingPathComponent:@"Library/ControlCenter/Bundles"]];
 NSArray *jbRoots=[[NSFileManager defaultManager] contentsOfDirectoryAtPath:@"/var/containers/Bundle/Application" error:NULL];
 for(NSString *entry in jbRoots)if([entry hasPrefix:@".jbroot-"])[roots addObject:[NSString stringWithFormat:@"/var/containers/Bundle/Application/%@/Library/ControlCenter/Bundles",entry]];
 for(NSString *root in roots) {
 for(NSString *entry in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:root error:NULL]) {
 if(![entry.pathExtension.lowercaseString isEqual:@"bundle"])continue;
 NSBundle *b=[NSBundle bundleWithPath:[root stringByAppendingPathComponent:entry]]; NSString *bid=b.bundleIdentifier;
 if(!bid.length||[seen containsObject:bid])continue; [seen addObject:bid];
 NSString *name=[b objectForInfoDictionaryKey:@"CFBundleDisplayName"]?:[b objectForInfoDictionaryKey:@"CFBundleName"]?:entry.stringByDeletingPathExtension;
 [rows addObject:QFControl(bid,name,@"switch.2",NO)];
 }}
 return rows;
}
