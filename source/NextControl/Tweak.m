// Puts the chosen design in Apple's Control Center window. Apple's own modules stay alive underneath,
// hidden, so their switches keep working and any of them can still open its full panel.
#import "NC.h"
#import <notify.h>

extern void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result);
static BOOL NCHook(Class cls, NSString *name, IMP imp, IMP *original) {
    SEL sel = NSSelectorFromString(name); Method m = cls ? class_getInstanceMethod(cls, sel) : NULL; if (!m) { NCLog(@"no %@", name); return NO; }
    class_addMethod(cls, sel, method_getImplementation(m), method_getTypeEncoding(m)); MSHookMessageEx(cls, sel, imp, original); return YES;      // the add only matters when it is inherited
}

static NCStage *gStage; static BOOL gOn = YES, gUp, gPanel, gResting, gPulled, gCanFollow; static NSInteger gStyle; static __weak UIViewController *gHome;

static void NCReadPrefs(void) {
    CFPreferencesAppSynchronize(CFSTR(NC_DOMAIN)); id on = NCPref(@"enabled"); gOn = on ? [on boolValue] : YES; gStyle = MAX(0, MIN(3, [NCPref(@"style") integerValue])); NCSettings();
}
static BOOL NCWanted(UIViewController *vc) { CGSize s = vc.view.bounds.size; return gOn && !gResting && s.height > s.width; }

// Apple's content is hidden, not removed, and comes back exactly as it was.
static void NCApple(UIViewController *vc, BOOL show) {
    static char ours; for (UIView *v in vc.view.subviews) {
        if (v == gStage) continue; NSNumber *was = objc_getAssociatedObject(v, &ours);
        if (!show) { if (!was) objc_setAssociatedObject(v, &ours, @(v.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC); v.hidden = YES; } else if (was) { v.hidden = was.boolValue; objc_setAssociatedObject(v, &ours, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    }
}
static void NCLeave(void (^then)(void)) {
    id c = NCGet(NSClassFromString(@"SBControlCenterController"), @"sharedInstance"); SEL a = NSSelectorFromString(@"dismissAnimated:completion:"), b = NSSelectorFromString(@"dismissAnimated:withCompletionHandler:"); void (^done)(void) = ^{ if (then) then(); };
    if ([c respondsToSelector:a]) ((void (*)(id, SEL, BOOL, id))objc_msgSend)(c, a, YES, done); else if ([gHome respondsToSelector:b]) ((void (*)(id, SEL, BOOL, id))objc_msgSend)(gHome, b, YES, done); else done();
}
static void NCPanel(NSString *module) {      // one of Apple's own panels, over the design
    UIViewController *vc = gHome; if ([module isEqual:@"focus"]) { SEL f = NSSelectorFromString(@"moduleFor:"); module = ((id (*)(id, SEL, id))objc_msgSend)(NCSystem.shared, f, @"focus"); }
    id grid = NCGet(vc, @"moduleCollectionViewController"); SEL s = NSSelectorFromString(@"expandModuleWithIdentifier:"); id at = [grid respondsToSelector:s] ? grid : [vc respondsToSelector:s] ? vc : nil; if (!module || !at) { [gStage say:@"That panel isn't available"]; return; }
    NCLog(@"panel: %@", module); gPanel = YES; NCApple(vc, YES); [UIView animateWithDuration:.2 animations:^{ gStage.alpha = 0; }]; gStage.userInteractionEnabled = NO; ((void (*)(id, SEL, id))objc_msgSend)(at, s, module);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 900 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ NSInteger n = NCNum(grid, @"expandedModuleCount", 1); if (gPanel && n == 0) { NCLog(@"panel: %@ has none", module); extern void NCPanelGone(void); NCPanelGone(); [gStage say:@"No bigger panel for this one"]; } });
}
void NCPanelGone(void) { if (!gPanel) return; gPanel = NO; UIViewController *vc = gHome; if (!gUp || !vc) return; NCApple(vc, NO); gStage.userInteractionEnabled = YES; [vc.view bringSubviewToFront:gStage]; [NCSystem.shared start]; [gStage.face refresh]; [UIView animateWithDuration:.22 animations:^{ gStage.alpha = 1; }]; }

static NCStage *NCMakeStage(void) {
    if (gStage) { gStage.style = gStyle; return gStage; }
    CFTimeInterval t = CACurrentMediaTime(); gStage = [[NCStage alloc] initWithStyle:gStyle]; gStage.leave = ^{ NCBump(UIImpactFeedbackStyleLight); NCLeave(nil); }; NCSystem *s = NCSystem.shared;
    s.changed = ^{ [gStage checkDay]; [gStage.face refresh]; }; s.ticked = ^{ [gStage.face tick]; }; s.song = ^{ [gStage.face song]; }; s.say = ^(NSString *m) { [gStage say:m]; }; s.close = ^(void (^then)(void)) { NCLeave(then); }; s.expand = ^(NSString *m) { NCPanel(m); };
    NCLog(@"%@ made in %.0f ms", NCFace.names[gStyle], (CACurrentMediaTime() - t) * 1000); return gStage;
}
static void NCShow(UIViewController *vc, BOOL finger) {
    gHome = vc; if (gUp) return; if (!NCWanted(vc)) { NCApple(vc, YES); [gStage removeFromSuperview]; return; }
    @try {
        gUp = YES; gPanel = NO; NCStage *s = NCMakeStage(); NCSystem.shared.overlay = vc; s.userInteractionEnabled = YES; [UIView performWithoutAnimation:^{ s.frame = vc.view.bounds; [vc.view addSubview:s]; NCApple(vc, NO); [s checkDay]; [s.face refresh]; [s follow]; }];
        gPulled = finger && gCanFollow; if (!gPulled) [s appear:0]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (gUp) [NCSystem.shared start]; });      // the first frame goes out before anything is read
    } @catch (NSException *e) { NCLog(@"show: %@", e.reason); gUp = NO; gResting = YES; [gStage removeFromSuperview]; NCApple(vc, YES); }
}
// Both looks of every switch are drawn ahead, a few at a time, so nothing is drawn during a swipe.
static void NCReady(NSArray<NCButton *> *all, NSUInteger from) { for (NSUInteger i = from; i < MIN(all.count, from + 3); i++) { NCButton *b = all[i]; if (!b.dress) continue; BOOL on = b.on; b.dress(b, !on); b.dress(b, on); } if (from + 3 < all.count) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ NCReady(all, from + 3); }); }
static void NCHide(void) { if (!gUp) return; gUp = NO; gPanel = NO; [NCSystem.shared stop]; [gStage vanish]; }

#pragma mark - Hooks

static id (*oBegin)(id, SEL, BOOL, BOOL), (*oEnd)(id, SEL, BOOL, BOOL); static void (*oLayout)(id, SEL), (*oGone)(id, SEL, BOOL), (*oClose)(id, SEL, id, id), (*oPresent)(id, SEL, BOOL, id), (*oDismiss)(id, SEL, BOOL, id);
static id hBegin(UIViewController *vc, SEL s, BOOL animated, BOOL interactive) { id r = oBegin(vc, s, animated, interactive); NCShow(vc, interactive); return r; }
static id hEnd(UIViewController *vc, SEL s, BOOL animated, BOOL interactive) { id r = oEnd(vc, s, animated, interactive); NCHide(); return r; }
static void hPresent(UIViewController *vc, SEL s, BOOL animated, id then) { oPresent(vc, s, animated, then); NCShow(vc, NO); }
static void hDismiss(UIViewController *vc, SEL s, BOOL animated, id then) { NCHide(); oDismiss(vc, s, animated, then); }
// While Control Center is pulled down, the design follows the finger.
typedef void (*NCPull)(id, SEL, CGPoint, CGPoint, CGPoint); static NCPull oMove, oDone;
static void hMove(UIViewController *vc, SEL s, CGPoint at, CGPoint by, CGPoint speed) { oMove(vc, s, at, by, speed); if (gUp && gPulled) [gStage pull:by.y]; }
static void hDone(UIViewController *vc, SEL s, CGPoint at, CGPoint by, CGPoint speed) { oDone(vc, s, at, by, speed); if (gUp && gPulled) { gPulled = NO; NCBump(UIImpactFeedbackStyleSoft); [gStage appear:speed.y]; } }
static void hLayout(UIViewController *vc, SEL s) {
    oLayout(vc, s); if (!gUp || gStage.superview != vc.view) return;
    if (!NCWanted(vc)) { gUp = NO; [NCSystem.shared stop]; [gStage removeFromSuperview]; NCApple(vc, YES); return; }      // turned sideways: Apple's own layout
    gStage.frame = vc.view.bounds; if (!gPanel) { NCApple(vc, NO); [vc.view bringSubviewToFront:gStage]; }
}
static void hGone(UIViewController *vc, SEL s, BOOL animated) { oGone(vc, s, animated); NCHide(); if (gStage.superview == vc.view) [gStage removeFromSuperview]; NCApple(vc, YES); }
static void hClose(UIViewController *vc, SEL s, id grid, id module) { oClose(vc, s, grid, module); NCPanelGone(); }

// Three restarts within seconds of each other: rest this time, so a fault can't loop.
static void NCGuard(void) {
    NSInteger starts = [NCPref(@"starts") integerValue] + 1; NCSetPref(@"starts", @(starts)); if (starts >= 4) { gResting = YES; NCLog(@"too many quick restarts: Apple's Control Center until the next respring"); NCSetPref(@"starts", @0); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ NCSetPref(@"starts", @0); });
}
__attribute__((constructor)) static void NCStart(void) { @autoreleasepool {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return; NCReadPrefs(); NCLog(@"Next Control " NC_VERSION ", iOS %@, design %ld", UIDevice.currentDevice.systemVersion, (long)gStyle);
    dispatch_async(dispatch_get_main_queue(), ^{
        NCGuard(); Class c = NSClassFromString(@"CCUIModularControlCenterOverlayViewController"); if (!c) { [[NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/ControlCenterUI.framework"] load]; c = NSClassFromString(@"CCUIModularControlCenterOverlayViewController"); } if (!c) { NCLog(@"this iOS has another Control Center: nothing changed"); return; }
        BOOL a = NCHook(c, @"_beginPresentationAnimated:interactive:", (IMP)hBegin, (IMP *)&oBegin), b = NCHook(c, @"_beginDismissalAnimated:interactive:", (IMP)hEnd, (IMP *)&oEnd); if (!a) NCHook(c, @"presentAnimated:withCompletionHandler:", (IMP)hPresent, (IMP *)&oPresent); if (!b) NCHook(c, @"dismissAnimated:withCompletionHandler:", (IMP)hDismiss, (IMP *)&oDismiss);
        gCanFollow = NCHook(c, @"updatePresentationWithLocation:translation:velocity:", (IMP)hMove, (IMP *)&oMove) && NCHook(c, @"endPresentationWithLocation:translation:velocity:", (IMP)hDone, (IMP *)&oDone);
        NCHook(c, @"viewWillLayoutSubviews", (IMP)hLayout, (IMP *)&oLayout); NCHook(c, @"viewDidDisappear:", (IMP)hGone, (IMP *)&oGone); NCHook(c, @"moduleCollectionViewController:didCloseExpandedModule:", (IMP)hClose, (IMP *)&oClose); NCLog(@"ready: open %d, close %d, follows the finger %d", a, b, gCanFollow);
        int token; notify_register_dispatch(NC_RELOAD, &token, dispatch_get_main_queue(), ^(__unused int t) { NCReadPrefs(); NCLog(@"settings: %@, %@", gOn ? @"on" : @"off", NCFace.names[gStyle]); gStage.style = gStyle; });
        int again; notify_register_dispatch("com.nextsolution.nextcontrol/respring", &again, dispatch_get_main_queue(), ^(__unused int t) { NCCall(NCSystem.shared, @"respring"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 9 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (!gOn || gResting) return; NCStage *s = NCMakeStage(); [s layoutIfNeeded]; [NCSystem.shared warm]; NCReady(s.face.buttons.copy, 0); });      // drawn ahead, so the first pull is quick
    });
} }
