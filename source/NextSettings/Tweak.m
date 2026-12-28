// Puts our first page over Apple's list in the Settings app, and the glossy look on every page behind it.
#import "NX.h"

void NXLog(NSString *format, ...) {
    va_list a; va_start(a, format); NSString *line = [[NSString alloc] initWithFormat:format arguments:a]; va_end(a); NSLog(@"[NextSettings] %@", line); static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once, ^{ q = dispatch_queue_create("nextsettings.log", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(q, ^{ static NSDateFormatter *f; if (!f) { f = [NSDateFormatter new]; f.dateFormat = @"HH:mm:ss.SSS"; } NSString *path = @"/var/mobile/Library/Logs/NextSettings.log"; NSData *d = [[NSString stringWithFormat:@"%@ %@\n", [f stringFromDate:NSDate.date], line] dataUsingEncoding:NSUTF8StringEncoding]; NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path]; if (!h || [h seekToEndOfFile] > 262144) { [h closeFile]; [d writeToFile:path atomically:NO]; return; } [h writeData:d]; [h closeFile]; });
}
id NXPref(NSString *k) { return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k, CFSTR(NX_DOMAIN))); }
void NXSetPref(NSString *k, id v) { CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)v, CFSTR(NX_DOMAIN)); CFPreferencesAppSynchronize(CFSTR(NX_DOMAIN)); }
void NXBump(void) { id on = NXPref(@"haptics"); if (on && ![on boolValue]) return; static UIImpactFeedbackGenerator *g; if (!g) g = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight]; [g impactOccurred]; [g prepare]; }

#ifdef NX_SIM
static void NXSwap(Class c, SEL s, IMP i, IMP *o) { *o = method_setImplementation(class_getInstanceMethod(c, s), i); }
#else
extern void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result);
#define NXSwap MSHookMessageEx
#endif
static BOOL NXHook(Class c, NSString *name, IMP imp, IMP *original) {
    SEL s = NSSelectorFromString(name); Method m = c ? class_getInstanceMethod(c, s) : NULL; if (!m) { NXLog(@"no %@ on %@", name, c); return NO; } class_addMethod(c, s, method_getImplementation(m), method_getTypeEncoding(m)); NXSwap(c, s, imp, original); return YES;      // the add only matters when it is inherited
}
static BOOL gSkin = YES;
#define NXSafely(x) do { if (gSkin) @try { x; } @catch (NSException *e) { NXLog(@"look: %@", e.reason); gSkin = NO; } } while (0)

#pragma mark - Pages that closed Settings

static NSMutableArray *gBad;
BOOL NXCloses(NSString *i) { return i && [gBad containsObject:i]; }
void NXOpening(NSString *i) {      // written down first: if Settings is gone before it is crossed out, that page did it
    static int turn; int mine = ++turn; NXSetPref(@"opening", i); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (mine != turn) return; NXOpened(); if (NXCloses(i)) { [gBad removeObject:i]; NXSetPref(@"closes", gBad); } });
}
void NXOpened(void) { if (NXPref(@"opening")) NXSetPref(@"opening", nil); }
static void NXRemember(void) {
    NSString *last = NXText(NXPref(@"opening")); id was = NXPref(@"closes"); gBad = [was isKindOfClass:NSArray.class] ? [was mutableCopy] : [NSMutableArray array]; if (!last) return; NXLog(@"%@ was opening when Settings closed", last); if (![gBad containsObject:last]) [gBad addObject:last]; NXSetPref(@"closes", gBad); NXSetPref(@"opening", nil);
}
static NSUncaughtExceptionHandler *gBefore;
static void NXThrown(NSException *e) {      // straight into the file, there is no time left
    NSMutableString *s = [NSMutableString stringWithFormat:@"CLOSED BY %@: %@\n", e.name, e.reason]; NSUInteger n = 0; for (NSString *l in e.callStackSymbols) if (n++ < 26) [s appendFormat:@"  %@\n", l]; NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:@"/var/mobile/Library/Logs/NextSettings.log"]; [h seekToEndOfFile]; [h writeData:[s dataUsingEncoding:NSUTF8StringEncoding]]; [h closeFile]; NSLog(@"[NextSettings] %@", s); if (gBefore) gBefore(e);
}
static void NXReport(void) {      // the newest crash report of Settings, in short
    NSString *dir = @"/var/mobile/Library/Logs/CrashReporter"; NSString *best = nil; for (NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil]) if ([f hasPrefix:@"Preferences-"] && [f hasSuffix:@".ips"] && (!best || [f compare:best] == NSOrderedDescending)) best = f; if (!best || [best isEqual:NXPref(@"report")]) return; NXSetPref(@"report", best);
    NSString *t = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:best] encoding:NSUTF8StringEncoding error:nil]; NSRange r = [t rangeOfString:@"\n"]; NSDictionary *d = r.length ? [NSJSONSerialization JSONObjectWithData:[[t substringFromIndex:r.location] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil; if (![d isKindOfClass:NSDictionary.class]) { NXLog(@"report %@: can't read it", best); return; }
    NSArray *images = d[@"usedImages"], *threads = d[@"threads"]; NSUInteger k = [d[@"faultingThread"] unsignedIntegerValue]; NSArray *frames = d[@"lastExceptionBacktrace"] ?: k < threads.count ? threads[k][@"frames"] : nil; NSMutableString *s = [NSMutableString stringWithFormat:@"report %@: %@ %@ %@ %@", best, d[@"exception"][@"type"], d[@"exception"][@"signal"], d[@"exception"][@"subtype"] ?: @"", [[d[@"asi"] description] stringByReplacingOccurrencesOfString:@"\n" withString:@" "] ?: @""]; NSUInteger n = 0;
    for (NSDictionary *f in frames) { if (n++ > 34) break; NSUInteger m = [f[@"imageIndex"] unsignedIntegerValue]; [s appendFormat:@"\n  %@ +%@ %@ +%@", m < images.count ? images[m][@"name"] : @"?", f[@"imageOffset"], f[@"symbol"] ?: @"-", f[@"symbolLocation"] ?: @"-"]; } NXLog(@"%@", s);
}

static void (*oCell)(id, SEL), (*oLit)(id, SEL, BOOL, BOOL), (*oPicked)(id, SEL, BOOL, BOOL), (*oTable)(id, SEL), (*oSwitch)(id, SEL), (*oFlip)(id, SEL, BOOL, BOOL), (*oAble)(id, SEL, BOOL), (*oSlider)(id, SEL), (*oHead)(id, SEL), (*oBar)(id, SEL), (*oFind)(id, SEL);
static void hCell(UITableViewCell *c, SEL s) { NXSafely(NXSkinCell(c, YES)); oCell(c, s); NXSafely(NXSkinCell(c, NO)); }
static void hLit(UITableViewCell *c, SEL s, BOOL on, BOOL a) { oLit(c, s, on, a); NXSafely(NXLit(c)); }
static void hPicked(UITableViewCell *c, SEL s, BOOL on, BOOL a) { oPicked(c, s, on, a); NXSafely(NXLit(c)); }
static void hTable(UITableView *t, SEL s) { NXSafely(NXSkinTable(t)); oTable(t, s); }
static void hSwitch(UISwitch *v, SEL s) { oSwitch(v, s); NXSafely(NXSkinSwitch(v)); }
static void hFlip(UISwitch *v, SEL s, BOOL on, BOOL a) { oFlip(v, s, on, a); NXSafely(NXSkinSwitch(v)); }
static void hAble(UISwitch *v, SEL s, BOOL on) { oAble(v, s, on); NXSafely(NXSkinSwitch(v)); }
static void hSlider(UISlider *v, SEL s) { NXSafely(NXSkinSlider(v)); oSlider(v, s); NXSafely(NXLevel(v)); }
static void hHead(UITableViewHeaderFooterView *v, SEL s) { oHead(v, s); NXSafely(NXSkinHeader(v)); }
static void hFind(UISearchBar *b, SEL s) { NXSafely(NXSkinSearch(b)); oFind(b, s); }
static void hBar(UINavigationBar *b, SEL s) { NXSafely(NXSkinBar(b)); oBar(b, s); }

#pragma mark - Apple's first page

static void (*oShow)(id, SEL, BOOL), (*oShown)(id, SEL, BOOL), (*oGo)(id, SEL, BOOL), (*oSet)(id, SEL), (*oFound)(id, SEL, id), (*oPush)(id, SEL, id, BOOL), (*oSide)(id, SEL, id, id);
static void hShow(UIViewController *c, SEL s, BOOL a) { NXOpened(); oShow(c, s, a); @try { [NXHost.shared attach:c]; [NXHost.shared appear:a]; } @catch (NSException *e) { NXLog(@"first page: %@", e); } }
static void hShown(UIViewController *c, SEL s, BOOL a) { oShown(c, s, a); [NXHost.shared layout]; }
static void hGo(UIViewController *c, SEL s, BOOL a) { oGo(c, s, a); [NXHost.shared leave]; if (c.navigationController.topViewController != c) [c.navigationController setNavigationBarHidden:NO animated:a]; }
static void hSet(UIViewController *c, SEL s) { oSet(c, s); if (NXHost.shared.list == c) [NXHost.shared layout]; }
static void hFound(UIViewController *c, SEL s, id v) { oFound(c, s, v); [NXHost.shared searchEnded]; }
static BOOL NXCaught(UIViewController *vc) { BOOL (^take)(UIViewController *) = NXHost.shared.catcher; if (!take || ![vc isKindOfClass:UIViewController.class]) return NO; NXHost.shared.catcher = nil; return take(vc); }
static void hPush(UINavigationController *n, SEL s, UIViewController *vc, BOOL a) { if (n == NXHost.shared.list.navigationController && NXCaught(vc)) return; oPush(n, s, vc, a); dispatch_async(dispatch_get_main_queue(), ^{ [NXHost.shared layout]; }); }
static void hSide(id c, SEL s, UIViewController *vc, id from) { if (NXCaught(vc)) return; oSide(c, s, vc, from); }

static void NXFirstPage(void) {
    Class c = NSClassFromString(@"PSUIPrefsListController"); if (!c) { NXLog(@"this iOS builds Settings another way: only the look is on"); return; }
    NXHook(c, @"viewWillAppear:", (IMP)hShow, (IMP *)&oShow); NXHook(c, @"viewDidAppear:", (IMP)hShown, (IMP *)&oShown); NXHook(c, @"viewWillDisappear:", (IMP)hGo, (IMP *)&oGo); NXHook(c, @"viewDidLayoutSubviews", (IMP)hSet, (IMP *)&oSet); NXHook(c, @"didDismissSearchController:", (IMP)hFound, (IMP *)&oFound);
    NXHook(UINavigationController.class, @"pushViewController:animated:", (IMP)hPush, (IMP *)&oPush); NXHook(UISplitViewController.class, @"showDetailViewController:sender:", (IMP)hSide, (IMP *)&oSide);
}
__attribute__((constructor)) static void NXStart(void) { @autoreleasepool {
    if (![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.Preferences"]) return; id on = NXPref(@"enabled"); if (on && ![on boolValue]) return;
    NSInteger starts = [NXPref(@"starts") integerValue] + 1; NXSetPref(@"starts", @(starts)); if (starts >= 4) { NXLog(@"Settings closed too often just after opening: Apple's look this time"); NXSetPref(@"starts", @0); return; }      // a fault can't lock anyone out of Settings
    NXRemember(); gBefore = NSGetUncaughtExceptionHandler(); NSSetUncaughtExceptionHandler(NXThrown); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ @try { NXReport(); } @catch (NSException *e) {} });
    void (^fine)(void) = ^{ NXSetPref(@"starts", @0); NXOpened(); }; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ NXSetPref(@"starts", @0); }); [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(__unused NSNotification *n) { fine(); }];
    NXLog(@"Next Settings " NX_VERSION ", iOS %@, page %@", UIDevice.currentDevice.systemVersion, NXPref(@"style") ?: @0);
    NXHook(UITableViewCell.class, @"layoutSubviews", (IMP)hCell, (IMP *)&oCell); NXHook(UITableViewCell.class, @"setHighlighted:animated:", (IMP)hLit, (IMP *)&oLit); NXHook(UITableViewCell.class, @"setSelected:animated:", (IMP)hPicked, (IMP *)&oPicked); NXHook(UITableView.class, @"layoutSubviews", (IMP)hTable, (IMP *)&oTable);
    NXHook(UISwitch.class, @"layoutSubviews", (IMP)hSwitch, (IMP *)&oSwitch); NXHook(UISwitch.class, @"setOn:animated:", (IMP)hFlip, (IMP *)&oFlip); NXHook(UISwitch.class, @"setEnabled:", (IMP)hAble, (IMP *)&oAble); NXHook(UISlider.class, @"layoutSubviews", (IMP)hSlider, (IMP *)&oSlider); NXHook(UITableViewHeaderFooterView.class, @"layoutSubviews", (IMP)hHead, (IMP *)&oHead); NXHook(UINavigationBar.class, @"layoutSubviews", (IMP)hBar, (IMP *)&oBar); NXHook(UISearchBar.class, @"layoutSubviews", (IMP)hFind, (IMP *)&oFind);
    if (NSClassFromString(@"PSUIPrefsListController")) NXFirstPage(); else dispatch_async(dispatch_get_main_queue(), ^{ [[NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/PreferencesUI.framework"] load]; NXFirstPage(); });
} }
