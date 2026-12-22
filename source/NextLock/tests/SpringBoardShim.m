// Loads the engine into the simulator's real SpringBoard, locks the screen and describes what it finds.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "../NLCanvas.h"
void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *old) { Method m = class_getInstanceMethod(cls, sel); IMP o = method_setImplementation(m, imp); if (old) *old = o; }
static void Dump(UIView *v, int depth, int max) {
    if (depth > max) return;
    NSLog(@"NextLockTree %*s%@ %@ hidden=%d alpha=%.2f mask=%d", depth * 2, "", v.class, NSStringFromCGRect(v.frame), v.hidden, v.alpha, v.layer.mask != nil);
    for (UIView *s in v.subviews) Dump(s, depth + 1, max);
}
static UIView *Find(UIView *v, Class c) { if ([v isKindOfClass:c]) return v; for (UIView *s in v.subviews) { UIView *f = Find(s, c); if (f) return f; } return nil; }
__attribute__((constructor)) static void Start(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 9 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        NSLog(@"NextLockTree os %@ classes: %@", UIDevice.currentDevice.systemVersion, @[@(NSClassFromString(@"SBFLockScreenDateView") != nil), @(NSClassFromString(@"CSProminentDisplayView") != nil), @(NSClassFromString(@"CSQuickActionsView") != nil), @(NSClassFromString(@"CSTeachableMomentsContainerView") != nil), @(NSClassFromString(@"SBUICallToActionLabel") != nil), @(NSClassFromString(@"CSFixedFooterView") != nil)]);
        id m = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"SBLockScreenManager"), NSSelectorFromString(@"sharedInstance"));
        for (NSString *name in @[@"lockUIFromSource:withOptions:"]) { SEL s = NSSelectorFromString(name); if ([m respondsToSelector:s]) ((void (*)(id, SEL, int, id))objc_msgSend)(m, s, 1, nil); }
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 13 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        id b = NSClassFromString(@"SBBacklightController"); SEL s = NSSelectorFromString(@"sharedInstance");
        id c = [b respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(b, s) : nil; SEL on = NSSelectorFromString(@"turnOnScreenFullyWithBacklightSource:");
        if ([c respondsToSelector:on]) ((void (*)(id, SEL, long long))objc_msgSend)(c, on, 1);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 18 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        NSArray *windows = ((NSArray *(*)(id, SEL, BOOL, BOOL))objc_msgSend)(UIWindow.class, NSSelectorFromString(@"allWindowsIncludingInternalWindows:onlyVisibleWindows:"), YES, NO);
        for (UIWindow *w in windows) {
            UIView *clock = Find(w, NSClassFromString(@"SBFLockScreenDateView"));
            if (clock) { NSLog(@"NextLockTree window %@", w.class); Dump(clock, 0, 7); }
            for (NSString *n in @[@"CSQuickActionsView", @"CSTeachableMomentsContainerView"]) { UIView *q = Find(w, NSClassFromString(n)); if (q) Dump(q, 0, 2); }
        }
    });
}
