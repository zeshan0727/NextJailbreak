// Rotor for SpringBoard: covers Apple's home screen with the dial and feeds it notifications.
#import "RTLicense.h"
#import <Security/Security.h>
#import <objc/message.h>

extern void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result);
extern void MSHookFunction(void *symbol, void *replace, void **result);

static RTHome *gHome;
static __weak UIViewController *gHost;
static BOOL gActive, gShowing, gDirty, gLicensed;
static BOOL gSeenHome;                          // the home has shown this boot (device unlocked since boot)
static BOOL gCaptureNext;                       // direct unlock is on but we have not stored the owner's passcode yet
static NSString *gLook;
static dispatch_source_t gTimer;

static BOOL RTHook(Class cls, NSString *name, IMP imp, IMP *original) {
    SEL sel = NSSelectorFromString(name); Method m = cls ? class_getInstanceMethod(cls, sel) : NULL; if (!m) { RTLog(@"no %@ %@", cls, name); return NO; }
    class_addMethod(cls, sel, method_getImplementation(m), method_getTypeEncoding(m));     // only when inherited
    MSHookMessageEx(cls, sel, imp, original); return YES;
}

#pragma mark - On screen

static BOOL RTVisible(void) {
    if (!gActive || !gHome.view.window) return NO;
    if (RTYes(RTGet(NSClassFromString(@"SBLockScreenManager"), @"sharedInstance"), @"isUILocked")) return NO;
    return RTGet(UIApplication.sharedApplication, @"_accessibilityFrontMostApplication") == nil;
}
@interface RTBottom : UIGestureRecognizer <UIGestureRecognizerDelegate>      // sees a swipe up from the bottom, further down
@end
static void RTAttach(UIViewController *host);
static void RTDress(NSTimeInterval look) {      // the wallpaper or the time of day may bring other colors; they come in while nothing is open
    if (!gHost || !gHome || (gShowing && !gHome.resting)) return; if (look > 0 && [RTPref(@"themeAuto") isEqual:@"wallpaper"]) RTReadPaper(look, ^{ RTDress(0); }); if (![gLook isEqualToString:RTLook()]) RTAttach(gHost);
}
static void RTPulse(void) {      // every 2 s; does nothing but this check while an app or the lock screen is in front
    static NSUInteger beat; BOOL showing = RTVisible();
    if (showing != gShowing) { gShowing = showing; if (showing) gSeenHome = YES; RTHideStatusBar(gHost.view.window, showing && [RTData.shared on:@"hideStatusBar"]); if (showing) { beat = 0; gDirty = YES; RTDress(30); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (gShowing) [gHome tick]; });  } }      // speeds need a second reading soon
    if (!showing) return;
    if (gDirty) { gDirty = NO; [gHome refresh]; }
    if (beat == 4) RTDress(5);      // iOS renews its picture a little after the wallpaper changed
    if (beat++ % 30 == 0) { if (beat > 1) RTDress(0); [RTData.shared reloadReminders]; if ([RTData.shared on:@"hideStatusBar"]) RTHideStatusBar(gHost.view.window, YES); }
    [gHome tick];
}
static void RTSoon(NSTimeInterval wait) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ RTPulse(); }); }

static void RTAttach(UIViewController *host) {
    if (!host.isViewLoaded) return;
    gHost = host; UIView *view = host.view; if (!gActive) return;
    UIView *old = nil; if (gHome && ![gLook isEqualToString:RTLook()]) { [gHome.view endEditing:YES]; if (gShowing) old = [gHome.view snapshotViewAfterScreenUpdates:NO]; [gHome.view removeFromSuperview]; gHome = nil; RTLoadTheme(); }      // new colors: draw it again
    if (!gHome) { gHome = [RTHome new]; gLook = RTLook(); RTLog(@"attached to %@ (%@), window %@", host.class, view.class, view.window.class); [RTData.shared reloadApps]; [gHome.view addGestureRecognizer:[RTBottom new]]; }
    UIView *rotor = gHome.view; if (rotor.superview != view) [view addSubview:rotor]; else if (view.subviews.lastObject != rotor) [view bringSubviewToFront:rotor];
    if (!CGRectEqualToRect(rotor.frame, view.bounds)) rotor.frame = view.bounds; rotor.hidden = NO; RTHideStock(view, rotor, YES);
    if (old) { old.frame = rotor.bounds; old.userInteractionEnabled = NO; [rotor addSubview:old]; [UIView animateWithDuration:.45 delay:.08 options:UIViewAnimationOptionAllowUserInteraction animations:^{ old.alpha = 0; } completion:^(BOOL done) { [old removeFromSuperview]; }]; }
}
static void RTApply(void) {      // settings changed
    [RTData.shared loadPrefs]; if (!RTData.shared.sections && RTData.shared.apps.count) [RTData.shared resetSections]; BOOL was = gActive; gActive = RTData.shared.enabled && gLicensed; UIViewController *host = gHost;
    if (gActive) { if (host) RTAttach(host); [gHome refresh]; if ([RTPref(@"themeAuto") isEqual:@"wallpaper"]) RTReadPaper(0, ^{ if (gHost && ![gLook isEqualToString:RTLook()]) RTAttach(gHost); }); }
    else { gHome.view.hidden = YES; [gHome.view endEditing:YES]; if (host) RTHideStock(host.view, gHome.view, NO); RTHideStatusBar(host.view.window, NO); }
    if (was != gActive) RTLog(@"turned %@", gActive ? @"on" : @"off"); gShowing = NO; RTPulse();
}

static void (*oLoad)(id, SEL), (*oLayout)(id, SEL), (*oAppear)(id, SEL, BOOL), (*oGone)(id, SEL, BOOL);
static void hLoad(UIViewController *self, SEL _cmd) { oLoad(self, _cmd); RTAttach(self); }
static void hLayout(UIViewController *self, SEL _cmd) { oLayout(self, _cmd); RTAttach(self); }
static void hAppear(UIViewController *self, SEL _cmd, BOOL animated) { oAppear(self, _cmd, animated); RTAttach(self); RTSoon(.3); }
static void hGone(UIViewController *self, SEL _cmd, BOOL animated) { oGone(self, _cmd, animated); RTSoon(0); }

#pragma mark - Swipe up from the bottom
// On the home screen iOS first closes what is open, and the next swipe goes to the first page. Rotor does the same with its shelves.
// The two calls below are iOS's own. In case neither comes on some version, RTBottom sees that iOS took a touch away at the bottom edge.
static CFTimeInterval gHomed;
static void RTHomeward(NSString *how) {
    CFTimeInterval now = CACurrentMediaTime(); if (now - gHomed < .5 || !RTVisible() || gHost.presentedViewController) return; gHomed = now; static int left = 8; if (left-- > 0) RTLog(@"home swipe: %@, %@", how, gHome.resting ? @"to the first shelf" : @"closing"); [gHome homeSwipe];
}
@implementation RTBottom { BOOL _low; CFTimeInterval _since; }
- (instancetype)init { if ((self = [super initWithTarget:nil action:NULL])) { self.cancelsTouchesInView = self.delaysTouchesBegan = self.delaysTouchesEnded = NO; self.delegate = self; } return self; }
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)g { return NO; }
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)g { return NO; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b { return YES; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { UIView *v = self.view; _since = CACurrentMediaTime(); _low = v.window.safeAreaInsets.bottom > 0 && [touches.anyObject locationInView:v].y > v.bounds.size.height - 24; if (!_low) self.state = UIGestureRecognizerStateFailed; }      // an iPhone with a Home button has Control Center there
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { _low = NO; self.state = UIGestureRecognizerStateFailed; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    self.state = UIGestureRecognizerStateFailed; if (!_low) return; _low = NO; CFTimeInterval since = _since;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        BOOL cards = RTYes(RTGet(NSClassFromString(@"SBMainSwitcherControllerCoordinator"), @"sharedInstance"), @"isAnySwitcherVisible") || RTYes(RTGet(NSClassFromString(@"SBMainSwitcherViewController"), @"sharedInstance"), @"isMainSwitcherVisible");
        if (gHomed < since && !cards) RTHomeward(@"bottom edge");
    });
}
@end
static BOOL (*oHomeTap)(id, SEL);

#pragma mark - Lock-screen codes
// A code you set for a person, typed at the real lock screen, opens that person. The real passcode and Face ID are never touched: a guest code is caught
// before iOS evaluates it, so it never reaches the Secure Enclave and never counts as a failed attempt. Guest codes work only after the first real unlock since boot.
@interface SBLockScreenManager : NSObject
+ (id)sharedInstance;
- (BOOL)isUILocked;
- (BOOL)attemptUnlockWithPasscode:(id)passcode;
- (BOOL)attemptUnlockWithPasscode:(id)passcode finishUIUnlock:(BOOL)finish completion:(id)completion;
@end
// Limited-profile lockdown: while a guest/limited person is active, the ways out to apps they were not given are closed, but going Home and locking still work.
@interface SBControlCenterController : NSObject
+ (id)sharedInstance;
- (void)presentAnimated:(BOOL)animated;
@end
@interface SBMainSwitcherViewController : NSObject
+ (id)sharedInstance;
@end

static BOOL RTAfu(void) {                       // has the device been unlocked since boot? guest codes are off before that
    static int (*unlocked)(void); static dispatch_once_t once; dispatch_once(&once, ^{ void *h = dlopen("/usr/lib/libMobileKeyBag.dylib", RTLD_LAZY); unlocked = h ? (int (*)(void))dlsym(h, "MKBDeviceUnlockedSinceBoot") : NULL; });
    return (unlocked && unlocked() == 1) || gSeenHome;
}
static RTPerson *gGuest; static CFTimeInterval gGuestAt;
// The owner's real passcode, kept in the keychain (this device only, readable after first unlock). Never logged, never sent off the device.
// A guest code opens the lock by replaying this through iOS's own unlock, so the lock drops exactly as it would for the owner's passcode.
static NSDictionary *RTPwQuery(void) { return @{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrService: @"com.nextsolution.rotor.gp", (__bridge id)kSecAttrAccount: @"owner" }; }
static NSString *RTLoadPass(void) {
    NSMutableDictionary *q = [RTPwQuery() mutableCopy]; q[(__bridge id)kSecReturnData] = @YES; q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef out = NULL; NSString *s = nil;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &out) == errSecSuccess && out) s = [[NSString alloc] initWithData:(__bridge_transfer NSData *)out encoding:NSUTF8StringEncoding];
    return s;
}
static BOOL RTHasPass(void) { return RTLoadPass().length > 0; }
static void RTStorePass(NSString *code) {
    if (!code.length) return; SecItemDelete((__bridge CFDictionaryRef)RTPwQuery());
    NSMutableDictionary *add = [RTPwQuery() mutableCopy]; add[(__bridge id)kSecValueData] = [code dataUsingEncoding:NSUTF8StringEncoding]; add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    SecItemAdd((__bridge CFDictionaryRef)add, NULL); RTSetPref(@"pcReady", @YES);
}
static void RTClearPass(void) { SecItemDelete((__bridge CFDictionaryRef)RTPwQuery()); RTSetPref(@"pcReady", @NO); }
// Check a candidate is really the device passcode, using iOS's own passcode manager, only while the device is already unlocked. If it cannot be checked
// here, the candidate is trusted (a wrong one simply clears itself the first time a guest code is used). The real passcode is never logged.
@interface MCPasscodeManager : NSObject
+ (id)sharedManager;
- (BOOL)unlockDeviceWithPasscode:(id)passcode outError:(id *)error;
@end
static BOOL RTVerifyPass(NSString *code) {
    Class cls = NSClassFromString(@"MCPasscodeManager"); if (!cls || !RTAfu()) return YES;
    @try {
        id mgr = ((id (*)(id, SEL))objc_msgSend)(cls, @selector(sharedManager)); if (!mgr) return YES;
        id err = nil; return ((BOOL (*)(id, SEL, id, id *))objc_msgSend)(mgr, @selector(unlockDeviceWithPasscode:outError:), code, &err);
    } @catch (NSException *e) { RTLog(@"verify: %@", e.name); }
    return YES;
}
static void RTSyncDirect(void) { CFPreferencesAppSynchronize(CFSTR(RT_DOMAIN)); gCaptureNext = RTData.shared.codesLock && !RTHasPass(); }   // read prefs fresh across processes; also learn the passcode from a real unlock as a bonus

static void RTGuestEnter(id mgr, RTPerson *p) {      // open this person by replaying the owner's stored passcode — a genuine unlock, so the lock drops cleanly
    CFTimeInterval now = CACurrentMediaTime(); if (p == gGuest && now - gGuestAt < 2) return;
    NSString *real = RTLoadPass();
    if (!real.length) { RTLog(@"guest code matched but no passcode is stored yet — turn on Open codes directly and unlock once with your passcode"); return; }
    gGuest = p; gGuestAt = now; RTData.shared.activePerson = p; RTLog(@"guest code: opening %@", p.name);
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if ([mgr respondsToSelector:@selector(attemptUnlockWithPasscode:finishUIUnlock:completion:)]) [mgr attemptUnlockWithPasscode:real finishUIUnlock:YES completion:^{}];
            else [mgr attemptUnlockWithPasscode:real];
        } @catch (NSException *e) { RTLog(@"guest unlock: %@", e.name); }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if ([mgr isUILocked]) { RTClearPass(); RTSyncDirect(); RTData.shared.activePerson = nil; gGuest = nil; RTLog(@"the stored passcode no longer opens the lock (you may have changed it); it has been cleared — unlock once with your passcode to set it again"); [gHome refresh]; }
            else if (RTData.shared.activePerson == p) [gHome enter:p];
        });
    });
}
static RTPerson *RTGuestFor(NSString *code, NSString **why) {      // the person whose code this is, or nil with a reason for the log
    if (why) *why = nil; if (!(gActive && RTData.shared.codesLock && code.length)) return nil;
    if (!RTAfu()) { if (why) *why = @"a code was typed but it is ignored until you unlock once since the last reboot"; return nil; }
    RTPerson *p = [RTData.shared personForCode:code]; if (!p && why) *why = @"code did not match anyone; passed through to iOS"; return p;
}

// The keypad, the moment a full code is entered and BEFORE it is handed to the delegate for authentication. A guest code is caught here, so iOS
// never starts an authentication for it: nothing is evaluated against the Secure Enclave, nothing counts as a failed attempt, and no authentication
// assertion is ever created (that assertion's clean-up was what crashed SpringBoard when an earlier design short-circuited the evaluation instead).
@interface SBUIPasscodeLockViewWithKeypad : UIView
- (id)passcode;
- (void)reset;
@end
static void (*oEntered)(id, SEL);
static void hEntered(id self, SEL _cmd) {
    @try {
        NSString *code = RTString([(SBUIPasscodeLockViewWithKeypad *)self passcode]), *why = nil; RTPerson *p = RTGuestFor(code, &why);
        if (p) { RTGuestEnter(RTGet(NSClassFromString(@"SBLockScreenManager"), @"sharedInstance"), p); @try { [(SBUIPasscodeLockViewWithKeypad *)self reset]; } @catch (NSException *e) { } return; }      // a guest code never reaches the delegate; it replays the stored passcode instead
        if (why) RTLog(@"lock-screen code: %@", why);
        if (gCaptureNext && code.length) {      // the owner is entering their real passcode; keep it only once iOS confirms it opened the lock
            NSString *cand = code; id mgr = RTGet(NSClassFromString(@"SBLockScreenManager"), @"sharedInstance"); oEntered(self, _cmd);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ @try { if (![mgr isUILocked]) { RTStorePass(cand); gCaptureNext = NO; RTLog(@"direct unlock is set up: your passcode is kept for this device only"); } } @catch (NSException *e) { } });
            return;
        }
    } @catch (NSException *e) { RTLog(@"entered: %@", e.name); }
    oEntered(self, _cmd);
}
// On lock, the next unlock starts as the owner again.
static void (*oLockPresent)(id, SEL);
static void hLockPresent(id self, SEL _cmd) { oLockPresent(self, _cmd); gGuest = nil; if (RTData.shared.activePerson) { RTData.shared.activePerson = nil; dispatch_async(dispatch_get_main_queue(), ^{ [gHome refresh]; }); } }
static BOOL hHomeTap(id self, SEL _cmd) { RTHomeward(@"home tap"); return oHomeTap(self, _cmd); }
static void (*oFirstPage)(id, SEL, id);
static void hFirstPage(id self, SEL _cmd, id done) { RTHomeward(@"first page"); oFirstPage(self, _cmd, done); }

static void (*oBar)(id, SEL);
static void hBar(UIView *self, SEL _cmd) { oBar(self, _cmd); if (self.window) RTBarSeen(self); }      // a status bar appeared somewhere
static void (*oIsland)(id, SEL);
static void hIsland(UIView *self, SEL _cmd) {      // the Dynamic Island grows and shrinks
    oIsland(self, _cmd); RTIslandSeen(self); static BOOL soon; if (soon || !gShowing) return; soon = YES; dispatch_async(dispatch_get_main_queue(), ^{ soon = NO; if (gShowing) [gHome island]; });
}

#pragma mark - Notifications

static void RTMain(dispatch_block_t work) { if (NSThread.isMainThread) work(); else dispatch_async(dispatch_get_main_queue(), work); }
static void (*oPost)(id, SEL, id), (*oRemove)(id, SEL, id), (*oWithdraw)(id, SEL, id), (*oClear)(id, SEL, id, id), (*oClearFrom)(id, SEL, id, id, id);
static void RTGone(id requests) { if ([requests conformsToProtocol:@protocol(NSFastEnumeration)]) for (id r in requests) [RTData.shared removeRequest:r]; }
static void hPost(id self, SEL _cmd, id request) { oPost(self, _cmd, request); RTMain(^{ [RTData.shared postRequest:request]; }); }
static void hRemove(id self, SEL _cmd, id request) { oRemove(self, _cmd, request); RTMain(^{ [RTData.shared removeRequest:request]; }); }
static void hWithdraw(id self, SEL _cmd, id request) { oWithdraw(self, _cmd, request); RTMain(^{ [RTData.shared removeRequest:request]; }); }
static void hClear(id self, SEL _cmd, id destination, id requests) { oClear(self, _cmd, destination, requests); RTMain(^{ RTGone(requests); }); }
static void hClearFrom(id self, SEL _cmd, id destination, id requests, id from) { oClearFrom(self, _cmd, destination, requests, from); RTMain(^{ RTGone(requests); }); }

#pragma mark - Fade
// SpringBoard already has a cross-fade for apps: the one it uses with Reduce Motion. Rotor asks for that one,
// because zooming into an icon that isn't on screen looks wrong. Only SpringBoard is told, not your apps.
static BOOL (*oCalm)(void), (*oFade)(void);
static BOOL RTFades(void) { return gActive && [RTData.shared on:@"fade"]; }
static BOOL hCalm(void) { return RTFades() || oCalm(); }
static BOOL hFade(void) { return RTFades() || oFade(); }

// Face ID needs a reason text from the app that asks. SpringBoard has none of its own.
static id (*oInfo)(id, SEL, NSString *);
static id hInfo(NSBundle *self, SEL _cmd, NSString *key) { id v = oInfo(self, _cmd, key); return !v && [key isEqualToString:@"NSFaceIDUsageDescription"] && self == NSBundle.mainBundle ? @"Opens the apps you locked in Rotor." : v; }

#pragma mark - License

static void RTLicenseChanged(void) { BOOL now = RTLStoredActive(); if (now == gLicensed) return; gLicensed = now; RTLog(@"license: %@", now ? @"active" : @"not active"); RTApply(); }
static void RTLicenseCheck(void) {
    static BOOL checking; if (checking) return; checking = YES;
    RTLCheck(^(BOOL active, NSError *e) { checking = NO; if (e) RTLog(@"license check: %@", e.localizedDescription); RTLicenseChanged(); });
}
static void RTLicenseWatch(void) {      // activated: once a day; not activated: every half hour, so a purchase unlocks by itself
    RTLRememberDeviceID(); int token;
    notify_register_dispatch(RTLChangedNotification, &token, dispatch_get_main_queue(), ^(int t) { RTLicenseChanged(); }); notify_register_dispatch(RTLCheckNotification, &token, dispatch_get_main_queue(), ^(int t) { RTLicenseCheck(); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (!gLicensed) RTLicenseCheck(); });
    NSTimer *timer = [NSTimer timerWithTimeInterval:1800 repeats:YES block:^(NSTimer *t) { if (!gLicensed || fabs(NSDate.date.timeIntervalSince1970 - RTLLastCheck()) > 86400) RTLicenseCheck(); }]; timer.tolerance = 300; [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}

#pragma mark - Start

static BOOL RTLimited(void) { RTPerson *p = RTData.shared.activePerson; return p && !p.admin; }      // a non-owner profile is on

// Control Center: do not present it for a limited person.
static void (*oCCPresent)(id, SEL, BOOL);
static void hCCPresent(id self, SEL _cmd, BOOL animated) { if (RTLimited()) { RTLog(@"lockdown: Control Center blocked"); return; } oCCPresent(self, _cmd, animated); }

// App Switcher: refuse the non-interactive toggle, and show only the allowed apps in the interactive one, so a limited person cannot reach the others.
static BOOL (*oSwToggleSrc)(id, SEL, id);
static BOOL hSwToggleSrc(id self, SEL _cmd, id src) { if (RTLimited()) { RTLog(@"lockdown: App Switcher blocked"); return NO; } return oSwToggleSrc(self, _cmd, src); }
static char (*oSwToggle)(id, SEL);
static char hSwToggle(id self, SEL _cmd) { if (RTLimited()) { RTLog(@"lockdown: App Switcher blocked"); return 0; } return oSwToggle(self, _cmd); }
static NSString *RTLayoutBID(id layout) {
    @try { id map = [layout valueForKey:@"_rolesToLayoutItemsMap"]; id item = [map objectForKey:@1] ?: [[map allValues] firstObject]; return RTString([item valueForKey:@"bundleIdentifier"]); } @catch (NSException *e) { return nil; }
}
static NSArray *RTFilterLayouts(NSArray *all) {      // keep allowed apps; keep anything we cannot read rather than break the switcher
    if (!RTLimited() || ![all isKindOfClass:NSArray.class]) return all;
    NSMutableArray *keep = [NSMutableArray new]; for (id layout in all) { NSString *bid = RTLayoutBID(layout); if (!bid || [RTData.shared visible:bid]) [keep addObject:layout]; } return keep;
}
static NSArray *(*oAppLayouts)(id, SEL); static NSArray *hAppLayouts(id self, SEL _cmd) { return RTFilterLayouts(oAppLayouts(self, _cmd)); }
static NSArray *(*oRecentLayouts)(id, SEL); static NSArray *hRecentLayouts(id self, SEL _cmd) { return RTFilterLayouts(oRecentLayouts(self, _cmd)); }

static void RTSignal(CFNotificationCenterRef c, void *o, CFStringRef name, const void *object, CFDictionaryRef info) {
    NSString *n = [(__bridge NSString *)name lastPathComponent];
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([n isEqualToString:@"reload"]) RTApply(); else if ([n isEqualToString:@"respring"]) [RTSystem respring]; else if ([n isEqualToString:@"reset"]) [RTData.shared resetSections];
        else if ([n isEqualToString:@"log"]) UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"Rotor %s, iOS %@\n%@", RT_VERSION, UIDevice.currentDevice.systemVersion, RTLogText()];
        else if ([n isEqualToString:@"preview"]) { NSString *pid = RTString(RTPref(@"previewPid")) ?: @"owner"; RTPerson *who = nil; for (RTPerson *p in RTData.shared.people) if ([p.pid isEqual:pid]) who = p; [gHome enter:who ?: RTData.shared.owner]; }
        else if ([n isEqualToString:@"directunlock"]) {
            CFPreferencesAppSynchronize(CFSTR(RT_DOMAIN)); NSString *cand = RTString(RTPref(@"pcCandidate"));
            if (cand.length) { RTSetPref(@"pcCandidate", nil);      // never leave the passcode sitting in preferences
                if (RTVerifyPass(cand)) { RTStorePass(cand); RTLog(@"direct unlock is set up: your passcode is kept in the keychain for this device only"); }
                else { RTSetPref(@"pcReady", @NO); RTLog(@"that passcode did not match — direct unlock is not set up; set it up again"); } }
            RTSyncDirect();
        }
        else if ([n isEqualToString:@"forgetpass"]) { RTClearPass(); RTSyncDirect(); RTLog(@"stored passcode forgotten"); }
    });
}
// Two starts in a row that never reached 25 quiet seconds mean Rotor may be crashing SpringBoard: stay off.
static BOOL RTGuard(void) {
    NSInteger starts = [RTPref(@"starts") integerValue];
    if (starts >= 2) { RTSetPref(@"starts", @0); RTSetPref(@"enabled", @NO); RTLog(@"crash guard: Rotor turned itself off"); return NO; }
    RTSetPref(@"starts", @(starts + 1));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ RTSetPref(@"starts", @0); });
    return YES;
}

__attribute__((constructor)) static void RTStart(void) { @autoreleasepool {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"] || [RTLMachine() hasPrefix:@"iPad"]) return;      // the dial is made for iPhone
    gLicensed = RTLStoredActive();
    RTLog(@"%s on iOS %@, %@, license %@", RT_VERSION, NSProcessInfo.processInfo.operatingSystemVersionString, RTLMachine(), gLicensed ? @"active" : @"not active");
    gActive = RTData.shared.enabled && gLicensed && RTGuard(); if (!gActive) [RTData.shared loadPrefs];
    RTSyncDirect();
    RTData.shared.denied = ^{ [gHome toast:@"Unauthorized"]; };
    MSHookFunction((void *)UIAccessibilityIsReduceMotionEnabled, (void *)hCalm, (void **)&oCalm); MSHookFunction((void *)UIAccessibilityPrefersCrossFadeTransitions, (void *)hFade, (void **)&oFade);
    RTHook(NSBundle.class, @"objectForInfoDictionaryKey:", (IMP)hInfo, (IMP *)&oInfo);
    RTData.shared.changed = ^{ if (gDirty) return; gDirty = YES; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (gShowing && gDirty) { gDirty = NO; [gHome refresh]; } }); };

    Class home = NSClassFromString(@"SBHomeScreenViewController");
    RTHook(home, @"viewDidLoad", (IMP)hLoad, (IMP *)&oLoad); RTHook(home, @"viewDidLayoutSubviews", (IMP)hLayout, (IMP *)&oLayout); RTHook(home, @"viewWillAppear:", (IMP)hAppear, (IMP *)&oAppear); RTHook(home, @"viewDidDisappear:", (IMP)hGone, (IMP *)&oGone);
    RTHook(NSClassFromString(@"SBIconController"), @"handleHomeButtonTap", (IMP)hHomeTap, (IMP *)&oHomeTap); RTHook(NSClassFromString(@"SBHIconManager"), @"animateToDefaultStateWithCompletionHandler:", (IMP)hFirstPage, (IMP *)&oFirstPage);
    RTHook(NSClassFromString(@"SBUIPasscodeLockViewWithKeypad"), @"_notifyDelegatePasscodeEntered", (IMP)hEntered, (IMP *)&oEntered);
    RTHook(NSClassFromString(@"SBLockScreenManager"), @"lockScreenViewControllerDidPresent", (IMP)hLockPresent, (IMP *)&oLockPresent);
    RTHook(NSClassFromString(@"SBControlCenterController"), @"presentAnimated:", (IMP)hCCPresent, (IMP *)&oCCPresent);
    { Class sw = NSClassFromString(@"SBMainSwitcherViewController");
      RTHook(sw, @"toggleSwitcherNoninteractivelyWithSource:", (IMP)hSwToggleSrc, (IMP *)&oSwToggleSrc);
      RTHook(sw, @"toggleSwitcherNoninteractively", (IMP)hSwToggle, (IMP *)&oSwToggle);
      RTHook(sw, @"appLayouts", (IMP)hAppLayouts, (IMP *)&oAppLayouts);
      RTHook(sw, @"recentAppLayouts", (IMP)hRecentLayouts, (IMP *)&oRecentLayouts); }
    RTHook(NSClassFromString(@"UIStatusBar_Base") ?: NSClassFromString(@"UIStatusBar"), @"didMoveToWindow", (IMP)hBar, (IMP *)&oBar);
    Class island = NSClassFromString(@"SBSystemApertureContainerView"); if (island) RTHook(island, @"layoutSubviews", (IMP)hIsland, (IMP *)&oIsland);
    Class feed = NSClassFromString(@"NCNotificationDispatcher");
    if (!RTHook(feed, @"_didPostNotificationRequest:", (IMP)hPost, (IMP *)&oPost)) RTHook(feed, @"postNotificationWithRequest:", (IMP)hPost, (IMP *)&oPost);
    RTHook(feed, @"_didRemoveNotificationRequest:", (IMP)hRemove, (IMP *)&oRemove); RTHook(feed, @"withdrawNotificationWithRequest:", (IMP)hWithdraw, (IMP *)&oWithdraw);
    RTHook(feed, @"destination:requestsClearingNotificationRequests:", (IMP)hClear, (IMP *)&oClear); RTHook(feed, @"destination:requestsClearingNotificationRequests:fromDestinations:", (IMP)hClearFrom, (IMP *)&oClearFrom);

    for (NSString *n in @[@"reload", @"respring", @"reset", @"log", @"preview", @"directunlock", @"forgetpass"]) CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, RTSignal, (__bridge CFStringRef)[@RT_DOMAIN "/" stringByAppendingString:n], NULL, CFNotificationSuspensionBehaviorCoalesce);
    gTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue()); dispatch_source_set_timer(gTimer, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), 2 * NSEC_PER_SEC, NSEC_PER_SEC / 4); dispatch_source_set_event_handler(gTimer, ^{ RTPulse(); }); dispatch_resume(gTimer);
    dispatch_async(dispatch_get_main_queue(), ^{ RTLicenseWatch(); });
    [NSNotificationCenter.defaultCenter addObserverForName:@"SBFrontmostDisplayChangedNotification" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { RTPulse(); }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{      // if the usual controller never showed up, find the home screen's window
        if (gHost) return;
        for (UIWindow *w in UIApplication.sharedApplication.windows) if ([NSStringFromClass(w.class) containsString:@"HomeScreen"] && w.rootViewController) { RTLog(@"fallback attach"); RTAttach(w.rootViewController); return; }
        RTLog(@"no home screen found in: %@", [[UIApplication.sharedApplication.windows valueForKey:@"class"] componentsJoinedByString:@", "]);
    });
} }
