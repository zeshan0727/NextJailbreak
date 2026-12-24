// Rotor for SpringBoard: covers Apple's home screen with the dial and feeds it notifications.
#import "RTLicense.h"
#include <ctype.h>

extern void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result);
extern void MSHookFunction(void *symbol, void *replace, void **result);

static RTHome *gHome;
static __weak UIViewController *gHost;
static BOOL gActive, gShowing, gDirty, gLicensed;
static BOOL gSeenHome;                          // the home has shown this boot (device unlocked since boot)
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
- (BOOL)unlockUIFromSource:(int)source withOptions:(id)options;
- (BOOL)_finishUIUnlockFromSource:(int)source withOptions:(id)options;
@end

static BOOL RTAfu(void) {                       // has the device been unlocked since boot? guest codes are off before that
    static int (*unlocked)(void); static dispatch_once_t once; dispatch_once(&once, ^{ void *h = dlopen("/usr/lib/libMobileKeyBag.dylib", RTLD_LAZY); unlocked = h ? (int (*)(void))dlsym(h, "MKBDeviceUnlockedSinceBoot") : NULL; });
    return (unlocked && unlocked() == 1) || gSeenHome;
}
static RTPerson *gGuest; static CFTimeInterval gGuestAt;
static void RTGuestEnter(id mgr, RTPerson *p) {      // dismiss the lock into this person; safe to call more than once
    CFTimeInterval now = CACurrentMediaTime(); if (p == gGuest && now - gGuestAt < 2) return; gGuest = p; gGuestAt = now; RTLog(@"guest code: opening %@", p.name);
    RTData.shared.activePerson = p;
    dispatch_async(dispatch_get_main_queue(), ^{ @try { [mgr unlockUIFromSource:13 withOptions:nil]; [mgr _finishUIUnlockFromSource:13 withOptions:nil]; } @catch (NSException *e) { RTLog(@"guest unlock: %@", e.name); }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (RTData.shared.activePerson == p) [gHome enter:p]; }); });
}
static RTPerson *RTGuestFor(NSString *code, NSString **why) {      // the person whose code this is, or nil with a reason for the log
    if (why) *why = nil; if (!(gActive && RTData.shared.codesLock && code.length)) return nil;
    if (!RTAfu()) { if (why) *why = @"a code was typed but it is ignored until you unlock once since the last reboot"; return nil; }
    RTPerson *p = [RTData.shared personForCode:code]; if (!p && why) *why = @"code did not match anyone; passed through to iOS"; return p;
}

// The outer unlock call. Its passcode is the typed code; return without calling through for a guest code, so iOS never evaluates it.
static void (*oAttempt)(id, SEL, id);
static void hAttempt(id self, SEL _cmd, id passcode) {
    @try { RTPerson *p = RTGuestFor(RTString(passcode), NULL); if (p) { RTGuestEnter(self, p); return; } } @catch (NSException *e) { RTLog(@"attempt: %@", e.name); }
    oAttempt(self, _cmd, passcode);
}
// iOS 15 and 16 type the code into this one (CSPasscodeViewController -> cover sheet context -> here); the one-argument call above is older.
// For a guest code, nothing goes on to iOS: open the person, and let the passcode view finish as if it succeeded.
static const char *RTBlockSignature(id block) {          // the block's type string, read from its descriptor, or NULL
    struct RTBlock { void *isa; int flags; int reserved; void *invoke; struct { unsigned long reserved, size; void *rest[3]; } *descriptor; } *b = (__bridge void *)block;
    if (!b || !(b->flags & (1 << 30)) || !b->descriptor) return NULL;
    return (const char *)b->descriptor->rest[(b->flags & (1 << 25)) ? 2 : 0];
}
static void RTFinishPasscode(id completion) {            // call the passcode view's completion only when its type is known: (void) or (BOOL)
    if (!completion) return;
    const char *sig = RTBlockSignature(completion); if (!sig) return;
    NSMutableString *t = [NSMutableString string]; for (const char *c = sig; *c; c++) if (!isdigit(*c)) [t appendFormat:@"%c", *c];
    if ([t isEqualToString:@"v@?B"] || [t isEqualToString:@"v@?c"]) ((void (^)(BOOL))completion)(YES);
    else if ([t isEqualToString:@"v@?"]) ((void (^)(void))completion)();
    else RTLog(@"guest code: passcode view completion has type %s; left alone", sig);
}
static BOOL (*oAttempt3)(id, SEL, id, BOOL, id);
static BOOL hAttempt3(id self, SEL _cmd, id passcode, BOOL finish, id completion) {
    @try {
        NSString *why = nil; RTPerson *p = RTGuestFor(RTString(passcode), &why);
        if (p) { RTGuestEnter(self, p); dispatch_async(dispatch_get_main_queue(), ^{ @try { RTFinishPasscode(completion); } @catch (NSException *e) { RTLog(@"guest finish: %@", e.name); } }); return YES; }
        if (why) RTLog(@"lock-screen code: %@", why);
    } @catch (NSException *e) { RTLog(@"attempt: %@", e.name); }
    return oAttempt3(self, _cmd, passcode, finish, completion);
}
// The inner evaluation, as a last safety net: if a guest code ever reaches here, do not evaluate it (no failed attempt) and open the person instead.
// iOS always reports a refused code with an error; returning without one made SpringBoard crash while building its result (iOS 16, 1.2.3 test 6).
static long long (*oEval)(id, SEL, id, void *);
static long long hEval(id self, SEL _cmd, id attempt, void *err) {
    @try {
        NSString *code = RTString(RTGet(attempt, @"passcode")), *why = nil; RTPerson *p = RTGuestFor(code, &why);
        if (p) {
            if (err) *(NSError * __autoreleasing *)err = [NSError errorWithDomain:@"com.nextsolution.rotor.guest" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Guest code"}];
            RTLog(@"guest code reached the passcode check; opening %@ without evaluating it", p.name);
            RTGuestEnter(RTGet(NSClassFromString(@"SBLockScreenManager"), @"sharedInstance"), p); return 0;
        }
        if (why) RTLog(@"lock-screen code: %@", why);
    } @catch (NSException *e) { RTLog(@"eval: %@", e.name); }
    return oEval(self, _cmd, attempt, err);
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

static void RTSignal(CFNotificationCenterRef c, void *o, CFStringRef name, const void *object, CFDictionaryRef info) {
    NSString *n = [(__bridge NSString *)name lastPathComponent];
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([n isEqualToString:@"reload"]) RTApply(); else if ([n isEqualToString:@"respring"]) [RTSystem respring]; else if ([n isEqualToString:@"reset"]) [RTData.shared resetSections];
        else if ([n isEqualToString:@"log"]) UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"Rotor %s, iOS %@\n%@", RT_VERSION, UIDevice.currentDevice.systemVersion, RTLogText()];
        else if ([n isEqualToString:@"preview"]) { NSString *pid = RTString(RTPref(@"previewPid")) ?: @"owner"; RTPerson *who = nil; for (RTPerson *p in RTData.shared.people) if ([p.pid isEqual:pid]) who = p; [gHome enter:who ?: RTData.shared.owner]; }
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
    RTData.shared.denied = ^{ [gHome toast:@"Unauthorized"]; };
    MSHookFunction((void *)UIAccessibilityIsReduceMotionEnabled, (void *)hCalm, (void **)&oCalm); MSHookFunction((void *)UIAccessibilityPrefersCrossFadeTransitions, (void *)hFade, (void **)&oFade);
    RTHook(NSBundle.class, @"objectForInfoDictionaryKey:", (IMP)hInfo, (IMP *)&oInfo);
    RTData.shared.changed = ^{ if (gDirty) return; gDirty = YES; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (gShowing && gDirty) { gDirty = NO; [gHome refresh]; } }); };

    Class home = NSClassFromString(@"SBHomeScreenViewController");
    RTHook(home, @"viewDidLoad", (IMP)hLoad, (IMP *)&oLoad); RTHook(home, @"viewDidLayoutSubviews", (IMP)hLayout, (IMP *)&oLayout); RTHook(home, @"viewWillAppear:", (IMP)hAppear, (IMP *)&oAppear); RTHook(home, @"viewDidDisappear:", (IMP)hGone, (IMP *)&oGone);
    RTHook(NSClassFromString(@"SBIconController"), @"handleHomeButtonTap", (IMP)hHomeTap, (IMP *)&oHomeTap); RTHook(NSClassFromString(@"SBHIconManager"), @"animateToDefaultStateWithCompletionHandler:", (IMP)hFirstPage, (IMP *)&oFirstPage);
    RTHook(NSClassFromString(@"SBFUserAuthenticationController"), @"_evaluatePasscodeAttempt:outError:", (IMP)hEval, (IMP *)&oEval);
    RTHook(NSClassFromString(@"SBLockScreenManager"), @"attemptUnlockWithPasscode:", (IMP)hAttempt, (IMP *)&oAttempt);
    RTHook(NSClassFromString(@"SBLockScreenManager"), @"attemptUnlockWithPasscode:finishUIUnlock:completion:", (IMP)hAttempt3, (IMP *)&oAttempt3);
    RTHook(NSClassFromString(@"SBLockScreenManager"), @"lockScreenViewControllerDidPresent", (IMP)hLockPresent, (IMP *)&oLockPresent);
    RTHook(NSClassFromString(@"UIStatusBar_Base") ?: NSClassFromString(@"UIStatusBar"), @"didMoveToWindow", (IMP)hBar, (IMP *)&oBar);
    Class island = NSClassFromString(@"SBSystemApertureContainerView"); if (island) RTHook(island, @"layoutSubviews", (IMP)hIsland, (IMP *)&oIsland);
    Class feed = NSClassFromString(@"NCNotificationDispatcher");
    if (!RTHook(feed, @"_didPostNotificationRequest:", (IMP)hPost, (IMP *)&oPost)) RTHook(feed, @"postNotificationWithRequest:", (IMP)hPost, (IMP *)&oPost);
    RTHook(feed, @"_didRemoveNotificationRequest:", (IMP)hRemove, (IMP *)&oRemove); RTHook(feed, @"withdrawNotificationWithRequest:", (IMP)hWithdraw, (IMP *)&oWithdraw);
    RTHook(feed, @"destination:requestsClearingNotificationRequests:", (IMP)hClear, (IMP *)&oClear); RTHook(feed, @"destination:requestsClearingNotificationRequests:fromDestinations:", (IMP)hClearFrom, (IMP *)&oClearFrom);

    for (NSString *n in @[@"reload", @"respring", @"reset", @"log", @"preview"]) CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, RTSignal, (__bridge CFStringRef)[@RT_DOMAIN "/" stringByAppendingString:n], NULL, CFNotificationSuspensionBehaviorCoalesce);
    gTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue()); dispatch_source_set_timer(gTimer, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), 2 * NSEC_PER_SEC, NSEC_PER_SEC / 4); dispatch_source_set_event_handler(gTimer, ^{ RTPulse(); }); dispatch_resume(gTimer);
    dispatch_async(dispatch_get_main_queue(), ^{ RTLicenseWatch(); });
    [NSNotificationCenter.defaultCenter addObserverForName:@"SBFrontmostDisplayChangedNotification" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { RTPulse(); }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{      // if the usual controller never showed up, find the home screen's window
        if (gHost) return;
        for (UIWindow *w in UIApplication.sharedApplication.windows) if ([NSStringFromClass(w.class) containsString:@"HomeScreen"] && w.rootViewController) { RTLog(@"fallback attach"); RTAttach(w.rootViewController); return; }
        RTLog(@"no home screen found in: %@", [[UIApplication.sharedApplication.windows valueForKey:@"class"] componentsJoinedByString:@", "]);
    });
} }
