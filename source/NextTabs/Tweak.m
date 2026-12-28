// Swaps the look of iOS's own tab bar in every app. The app's real bar stays in charge underneath:
// its buttons, badges and rules are used, only what you see and touch is ours.
#import "NT.h"
#import <notify.h>

#ifdef NT_SIM
static void NTSwap(Class c, SEL s, IMP i, IMP *o) { *o = method_setImplementation(class_getInstanceMethod(c, s), i); }
#else
extern void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result);
#define NTSwap MSHookMessageEx
#endif
static void NTHook(Class c, NSString *name, IMP imp, IMP *original) {
    SEL s = NSSelectorFromString(name); Method m = class_getInstanceMethod(c, s); if (!m) return; class_addMethod(c, s, method_getImplementation(m), method_getTypeEncoding(m)); NTSwap(c, s, imp, original);      // the add only matters when it is inherited
}
static char kBar, kBack; static NSHashTable<UITabBar *> *gBars; static BOOL gDead; static Class gButton, gBackground;

static void NTStock(UITabBar *bar, BOOL show) {
    for (UIView *v in bar.subviews) { if ([v isKindOfClass:gBackground]) v.hidden = !show; else if ([v isKindOfClass:gButton]) v.alpha = show ? 1 : 0; }
    UIColor *was = objc_getAssociatedObject(bar, &kBack); if (!show && bar.backgroundColor && ![bar.backgroundColor isEqual:UIColor.clearColor]) { objc_setAssociatedObject(bar, &kBack, bar.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC); bar.backgroundColor = UIColor.clearColor; } else if (show && was) { bar.backgroundColor = was; objc_setAssociatedObject(bar, &kBack, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
static BOOL NTPlace(UITabBar *bar) { if (bar.tag == 0x4e54 || !bar.window) return YES; CGRect r = [bar convertRect:bar.bounds toView:bar.window]; return CGRectGetMidY(r) > bar.window.bounds.size.height * .6; }      // only the ones at the bottom
static void NTDrop(UITabBar *bar) { NTBar *b = objc_getAssociatedObject(bar, &kBar); if (!b) return; [b leave]; objc_setAssociatedObject(bar, &kBar, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); NTStock(bar, YES); }
static void NTApply(UITabBar *bar) {
    if (gDead) return; NTBar *b = objc_getAssociatedObject(bar, &kBar);
    @try {
        if (!NTWants(bar) || !NTPlace(bar)) { NTDrop(bar); return; } if (!b) { b = [[NTBar alloc] initWithBar:bar]; objc_setAssociatedObject(bar, &kBar, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC); if (!gBars) gBars = [NSHashTable weakObjectsHashTable]; [gBars addObject:bar]; }
        if (b.superview != bar) [bar addSubview:b]; [b sync]; NTStock(bar, !b.ready); b.hidden = !b.ready;
    } @catch (NSException *e) { NSLog(@"[NextTabs] %@", e); gDead = YES; NTDrop(bar); }
}
static void NTAll(void) {      // several changes in one go are one update
    static BOOL waiting; if (waiting || !gBars.count) return; waiting = YES; dispatch_async(dispatch_get_main_queue(), ^{ waiting = NO; for (UITabBar *b in gBars.allObjects) NTApply(b); });
}

#pragma mark - Hooks

static void (*oLayout)(id, SEL), (*oSelect)(id, SEL, id), (*oTraits)(id, SEL, id), (*oTint)(id, SEL), (*oBadge)(id, SEL, id), (*oImage)(id, SEL, id), (*oImage2)(id, SEL, id), (*oTitle)(id, SEL, id), (*oIndex)(id, SEL, NSUInteger), (*oShown)(id, SEL, id); static UIView *(*oHit)(id, SEL, CGPoint, UIEvent *);
static void hLayout(UITabBar *b, SEL s) { oLayout(b, s); NTApply(b); }
static void hSelect(UITabBar *b, SEL s, id item) { oSelect(b, s, item); if (objc_getAssociatedObject(b, &kBar)) NTAll(); }
static void hTraits(UITabBar *b, SEL s, id was) { oTraits(b, s, was); [b setNeedsLayout]; }
static void hTint(UITabBar *b, SEL s) { oTint(b, s); [b setNeedsLayout]; }
static void hBadge(id i, SEL s, id v) { oBadge(i, s, v); NTAll(); }
static void hImage(id i, SEL s, id v) { oImage(i, s, v); NTAll(); }
static void hImage2(id i, SEL s, id v) { oImage2(i, s, v); NTAll(); }
static void hTitle(id i, SEL s, id v) { oTitle(i, s, v); NTAll(); }
static void hIndex(id c, SEL s, NSUInteger i) { oIndex(c, s, i); NTAll(); }
static void hShown(id c, SEL s, id v) { oShown(c, s, v); NTAll(); }
static UIView *hHit(UITabBar *b, SEL s, CGPoint p, UIEvent *e) {      // beside the slim bar, touches belong to the page behind it
    UIView *v = oHit(b, s, p, e); NTBar *m = objc_getAssociatedObject(b, &kBar); if (!v || !m || m.hidden || m.superview != b) return v; for (UIView *u = v; u; u = u.superview) { if (u == b || [u isKindOfClass:gButton] || [u isKindOfClass:gBackground]) return nil; if (u.superview == b) return v; } return v;
}

#pragma mark - Settings, which reach every app without it reading any file

static int64_t NTState(const char *name, uint64_t set, BOOL write) {
    static NSMutableDictionary<NSString *, NSNumber *> *tokens; if (!tokens) tokens = [NSMutableDictionary dictionary]; NSString *k = @(name); int t = tokens[k] ? tokens[k].intValue : -1; if (t < 0) { if (notify_register_check(name, &t)) return -1; tokens[k] = @(t); } uint64_t v = 0; if (write) notify_set_state(t, set); else notify_get_state(t, &v); return (int64_t)v;
}
static NSString *NTOff(NSString *app) { return [@"com.nextsolution.nexttabs.off." stringByAppendingString:app]; }
static void NTPublish(void) {      // only SpringBoard, which can read the settings
    static NSMutableSet *ever; if (!ever) ever = [NSMutableSet set]; CFPreferencesAppSynchronize(CFSTR(NT_DOMAIN)); id (^get)(NSString *) = ^(NSString *k) { return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k, CFSTR(NT_DOMAIN))); };
    id on = get(@"enabled"), h = get(@"haptics"), c = get(@"color"), off = get(@"off"); NTState(NT_STATE, 1u << 30 | (on ? [on boolValue] : 1) | (h ? [h boolValue] : 1) << 1 | ([c intValue] & 15) << 8, YES);
    NSArray *apps = [off isKindOfClass:NSArray.class] ? off : @[]; [ever addObjectsFromArray:apps]; for (NSString *a in ever) NTState(NTOff(a).UTF8String, [apps containsObject:a], YES); notify_post(NT_CHANGED);
}
static void NTRead(void) {
    int64_t v = NTState(NT_STATE, 0, NO); if (v > 0 && v & 1 << 30) NTSet = (NTChoice){ v & 1, v >> 1 & 1, v >> 8 & 15 }; NSString *me = NSBundle.mainBundle.bundleIdentifier; if (me && NTState(NTOff(me).UTF8String, 0, NO) > 0) NTSet.on = NO;
}

__attribute__((constructor)) static void NTStart(void) { @autoreleasepool {
    NSBundle *b = NSBundle.mainBundle; int token;
    if ([b.bundleIdentifier isEqual:@"com.apple.springboard"]) { NTPublish(); notify_register_dispatch(NT_DOMAIN "/reload", &token, dispatch_get_main_queue(), ^(__unused int t) { NTPublish(); }); return; }
    if (![b.bundlePath hasSuffix:@".app"] || [b objectForInfoDictionaryKey:@"NSExtension"]) return; NTRead(); gButton = NSClassFromString(@"UITabBarButton"); gBackground = NSClassFromString(@"_UIBarBackground"); if (!gButton || !gBackground) return;
    notify_register_dispatch(NT_CHANGED, &token, dispatch_get_main_queue(), ^(__unused int t) { NTSet.on = YES; NTRead(); for (UIWindow *w in UIApplication.sharedApplication.windows) { NSMutableArray<UIView *> *todo = [NSMutableArray arrayWithObject:w]; for (NSUInteger i = 0; i < todo.count && i < 4000; i++) { if ([todo[i] isKindOfClass:UITabBar.class]) { [todo[i] setNeedsLayout]; continue; } [todo addObjectsFromArray:todo[i].subviews]; } } });
    Class c = UITabBar.class, i = UITabBarItem.class, k = UITabBarController.class; NTHook(c, @"layoutSubviews", (IMP)hLayout, (IMP *)&oLayout); NTHook(c, @"setSelectedItem:", (IMP)hSelect, (IMP *)&oSelect); NTHook(c, @"traitCollectionDidChange:", (IMP)hTraits, (IMP *)&oTraits); NTHook(c, @"tintColorDidChange", (IMP)hTint, (IMP *)&oTint); NTHook(c, @"hitTest:withEvent:", (IMP)hHit, (IMP *)&oHit);
    NTHook(i, @"setBadgeValue:", (IMP)hBadge, (IMP *)&oBadge); NTHook(i, @"setImage:", (IMP)hImage, (IMP *)&oImage); NTHook(i, @"setSelectedImage:", (IMP)hImage2, (IMP *)&oImage2); NTHook(i, @"setTitle:", (IMP)hTitle, (IMP *)&oTitle); NTHook(k, @"setSelectedIndex:", (IMP)hIndex, (IMP *)&oIndex); NTHook(k, @"setSelectedViewController:", (IMP)hShown, (IMP *)&oShown);
} }
