// NextLock for SpringBoard.
//
// Rules that keep it cheap and safe:
//  * Apple's clock is never restyled. When a custom time or date is on, Apple's view gets an
//    empty layer mask, which changes nothing Apple reads back and can't start another layout.
//  * Everything is drawn by one NLCanvas. A layout pass that moved nothing does no work.
//  * Settings and photos are read when they change, not while drawing.
#import "NLCanvas.h"
#import "NLAssets.h"
#import "NLLicense.h"
#import <objc/message.h>
#import <objc/runtime.h>

extern void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result);

static NLConfig *gConfig;
static BOOL gLicensed, gLocked, gScreenOn = YES;
static NSHashTable<UIView *> *gHosts;           // clock views currently alive
static dispatch_source_t gTimer;

#if defined(__x86_64__)   // only the simulator on Intel Macs
#define NLRectSend objc_msgSend_stret
#else
#define NLRectSend objc_msgSend
#endif

static BOOL NLLive(void) { return gLicensed && gConfig.enabled; }

#pragma mark - Helpers

static id NLGet(id object, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    return [object respondsToSelector:sel] ? ((id (*)(id, SEL))objc_msgSend)(object, sel) : nil;
}
static UIView *NLView(id object, NSString *name) { id v = NLGet(object, name); return [v isKindOfClass:UIView.class] ? v : nil; }
static CGFloat NLNumber(id object, NSString *name, CGFloat fallback) {
    SEL sel = NSSelectorFromString(name);
    return [object respondsToSelector:sel] ? ((double (*)(id, SEL))objc_msgSend)(object, sel) : fallback;
}
static void NLHook(Class cls, SEL sel, IMP imp, IMP *original) {
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m) return;
    class_addMethod(cls, sel, method_getImplementation(m), method_getTypeEncoding(m));   // only when inherited
    MSHookMessageEx(cls, sel, imp, original);
}

// Hides a view without touching hidden, alpha, text or frame.
static void NLMask(UIView *view, BOOL hide) {
    static char maskKey, oldKey;
    if (!view) return;
    CALayer *mask = objc_getAssociatedObject(view, &maskKey);
    if (hide) {
        if (!mask) { mask = [CALayer layer]; mask.name = @"NextLock"; objc_setAssociatedObject(view, &maskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        if (view.layer.mask == mask) return;
        objc_setAssociatedObject(view, &oldKey, view.layer.mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.layer.mask = mask;
    } else if (mask && view.layer.mask == mask) {
        view.layer.mask = objc_getAssociatedObject(view, &oldKey);
        objc_setAssociatedObject(view, &oldKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

#pragma mark - Clock

@interface NLHost : NSObject
@property(nonatomic, strong) NLCanvas *canvas;
@property(nonatomic, weak) UIView *time, *date;   // Apple's views we masked
@property(nonatomic) CGPoint rest;
@property(nonatomic) CGSize restSize;
@property(nonatomic) BOOL busy;
@end
@implementation NLHost @end

static NLHost *NLHostFor(UIView *view, BOOL create) {
    static char key;
    NLHost *host = objc_getAssociatedObject(view, &key);
    if (!host && create) { host = [NLHost new]; objc_setAssociatedObject(view, &key, host, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return host;
}

static UIView *NLDisplayView(UIView *host) { return NLView(NLGet(host, @"prominentDisplayViewController"), @"viewIfLoaded"); }

static CGRect NLRectIn(UIView *view, UIView *space) {
    if (!view || !view.superview || CGRectIsEmpty(view.bounds)) return CGRectNull;
    return [view convertRect:view.bounds toView:space];
}

// Top left of the screen in the clock view's coordinates, while the clock is at rest.
// The clock moves with scrolling and swipes, so the position right now can't be trusted.
static CGPoint NLRestOrigin(UIView *view, NLHost *host) {
    CGSize size = view.bounds.size;
    CGRect resting = CGRectZero;
    SEL sel = NSSelectorFromString(@"restingFrame");
    if ([view respondsToSelector:sel]) resting = ((CGRect (*)(id, SEL))NLRectSend)(view, sel);
    if (resting.size.width > 1 && resting.origin.y >= 0) return CGPointMake(-resting.origin.x, -resting.origin.y);
    CGPoint now = [view convertPoint:CGPointZero toView:nil];
    BOOL sane = now.y >= 0 && now.y < view.window.bounds.size.height / 2;
    if (!CGSizeEqualToSize(size, host.restSize)) { host.restSize = size; host.rest = CGPointMake(0, sane ? now.y : 60); }
    else if (sane && now.y > host.rest.y) host.rest = CGPointMake(0, now.y);
    return CGPointMake(-(view.window.bounds.size.width - size.width) / 2, -host.rest.y);
}

static NLAnchors *NLMeasureAnchors(UIView *view, NLHost *host, UIView **timeOut, UIView **dateOut, BOOL *messageOut) {
    UIWindow *window = view.window;
    CGPoint origin = NLRestOrigin(view, host);
    NLAnchors *a = [NLAnchors estimateForScreen:window.bounds.size safeTop:window.safeAreaInsets.top];
    a.time = CGRectOffset(a.time, origin.x, origin.y);
    a.date = CGRectOffset(a.date, origin.x, origin.y);
    a.screen = (CGRect){origin, window.bounds.size};

    UIView *display = NLDisplayView(view), *time, *date, *timeText, *dateText;
    if (display) {   // iOS 16 and later
        time = NLView(display, @"timeView");
        date = NLView(display, @"subtitleView");
        timeText = NLView(time, @"textLabel");
        dateText = NLView(NLView(date, @"dateView") ?: date, @"textLabel");
        if ([display respondsToSelector:NSSelectorFromString(@"complicationRowView")]) {
            UIView *row = NLView(display, @"complicationRowView");
            if (row && !row.hidden && row.alpha > 0.01) a.widgets = NLRectIn(row, view);
        }
        for (NSString *name in @[@"customSubtitleView", @"transientSubtitleView"]) {
            UIView *message = NLView(display, name);
            if (message && message != date && !message.hidden && message.alpha > 0.01) *messageOut = YES;
        }
    } else {         // iOS 15
        time = timeText = NLView(view, @"_timeLabel");
        Ivar ivar = class_getInstanceVariable(view.class, "_dateSubtitleView");
        id found = ivar ? object_getIvar(view, ivar) : nil;
        date = dateText = [found isKindOfClass:UIView.class] ? found : nil;
        UIView *message = NLView(view, @"customSubtitleView");
        if (message && !message.hidden && message.alpha > 0.01) *messageOut = YES;
    }
    CGRect r = NLRectIn(timeText ?: time, view);
    if (!CGRectIsNull(r)) a.time = r;
    r = NLRectIn(date, view);
    if (!CGRectIsNull(r)) a.date = r;
    UIFont *f = NLGet(timeText, @"font"); if ([f isKindOfClass:UIFont.class]) a.timeFont = f;
    f = NLGet(dateText, @"font"); if ([f isKindOfClass:UIFont.class]) a.dateFont = f;
    UIColor *c = NLGet(timeText, @"textColor") ?: NLGet(view, @"textColor"); if ([c isKindOfClass:UIColor.class]) a.timeColor = c;
    c = NLGet(dateText, @"textColor") ?: NLGet(view, @"textColor"); if ([c isKindOfClass:UIColor.class]) a.dateColor = c;
    *timeOut = time; *dateOut = date;
    return a;
}

// Lets the Settings preview use this phone's real clock position.
static void NLShareAnchors(NLAnchors *anchors) {
    static NSDictionary *last;
    static NSUInteger turn;
    NSDictionary *d = anchors.dictionary;
    if ([d isEqualToDictionary:last]) return;
    last = d;
    NSUInteger mine = ++turn;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (mine != turn) return;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            [NSFileManager.defaultManager createDirectoryAtPath:NLStoreFolder() withIntermediateDirectories:YES attributes:nil error:nil];
            if ([d writeToFile:NLStatePath() atomically:YES]) NLNotify(NLStateName);
        });
    });
}

static NSDate *NLDateFor(UIView *view) {
    // On the Always-On display Apple prepares the next minute ahead of time.
    NSDate *now = NSDate.date, *theirs = NLGet(view, @"date");
    return [theirs isKindOfClass:NSDate.class] && theirs.timeIntervalSinceNow > 0 && theirs.timeIntervalSinceNow < 3600 ? theirs : now;
}

static void NLShowBattery(NLCanvas *canvas) {
    UIDevice *device = UIDevice.currentDevice;
    if (!device.batteryMonitoringEnabled) device.batteryMonitoringEnabled = YES;
    UIDeviceBatteryState state = device.batteryState;
    [canvas showBattery:device.batteryLevel < 0 ? 1 : device.batteryLevel charging:state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull];
}

static void NLRefresh(UIView *view) {
    NLHost *host = NLHostFor(view, NO);
    if (!NLLive() || !view.window) {
        if (!host) return;
        NLMask(host.time, NO); NLMask(host.date, NO);
        [host.canvas removeFromSuperview]; host.canvas = nil;
        return;
    }
    host = NLHostFor(view, YES);
    if (host.busy) return;
    host.busy = YES;
    UIView *time = nil, *date = nil; BOOL message = NO;
    NLAnchors *anchors = NLMeasureAnchors(view, host, &time, &date, &message);
    if (host.time != time) { NLMask(host.time, NO); host.time = time; }
    if (host.date != date) { NLMask(host.date, NO); host.date = date; }
    NLMask(time, gConfig.time.enabled || gConfig.hideTime);
    NLMask(date, gConfig.date.enabled || gConfig.hideDate);
    if (gConfig.anythingVisible) {
        if (!host.canvas) { host.canvas = [[NLCanvas alloc] initWithFrame:view.bounds]; host.canvas.dimmed = !gScreenOn; }
        NLCanvas *canvas = host.canvas;
        if (canvas.superview != view) [view addSubview:canvas];
        if (!CGRectEqualToRect(canvas.frame, view.bounds)) canvas.frame = view.bounds;
        [canvas showConfig:gConfig anchors:anchors];
        [canvas showDate:NLDateFor(view)];
        if (gConfig.batteryIcon || gConfig.batteryPercent) NLShowBattery(canvas);
        canvas.timeAlpha = NLNumber(view, @"timeAlpha", 1);
        // Apple shows charging and similar messages in the date's place; step aside for them.
        CGRect mine = [canvas frameOf:NLElementDate];
        BOOL covered = message && !CGRectIsNull(mine) && CGRectIntersectsRect(CGRectInset(mine, 0, 4), anchors.date);
        canvas.dateAlpha = covered ? 0 : NLNumber(view, @"subtitleAlpha", 1);
    } else if (host.canvas) { [host.canvas removeFromSuperview]; host.canvas = nil; }
    NLShareAnchors(anchors);
    host.busy = NO;
}

static void NLSchedule(void);
static void NLTick(void) {
    for (UIView *view in gHosts.allObjects) if (view.window) [NLHostFor(view, NO).canvas showDate:NLDateFor(view)];
    NLSchedule();
}
// One wake-up per minute, or per second only while a clock with seconds is on screen.
static void NLSchedule(void) {
    if (gTimer) { dispatch_source_cancel(gTimer); gTimer = nil; }
    if (!gScreenOn || !NLLive() || !(gConfig.time.enabled || gConfig.date.enabled)) return;
    BOOL visible = NO;
    for (UIView *view in gHosts.allObjects) visible |= view.window != nil;
    if (!visible) return;
    NSTimeInterval step = gConfig.time.enabled && gConfig.showSeconds ? 1 : 60, now = NSDate.date.timeIntervalSince1970;
    NSTimeInterval wait = step - fmod(now, step) + 0.01;
    gTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gTimer, dispatch_walltime(NULL, (int64_t)(wait * NSEC_PER_SEC)), DISPATCH_TIME_FOREVER, 30 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(gTimer, ^{ NLTick(); });
    dispatch_resume(gTimer);
}
static void NLRefreshAll(void) {
    for (UIView *view in gHosts.allObjects) NLRefresh(view);
    NLSchedule();
}

static void (*oLayout)(UIView *, SEL);
static void hLayout(UIView *self, SEL _cmd) { if (oLayout) oLayout(self, _cmd); NLRefresh(self); }
static void (*oMove)(UIView *, SEL);
static void hMove(UIView *self, SEL _cmd) {
    if (oMove) oMove(self, _cmd);
    [gHosts addObject:self];
    NLRefresh(self);
    NLSchedule();
}
static void (*oSetDate)(UIView *, SEL, NSDate *);
static void hSetDate(UIView *self, SEL _cmd, NSDate *date) {
    if (oSetDate) oSetDate(self, _cmd, date);
    if (NLLive()) [NLHostFor(self, NO).canvas showDate:NLDateFor(self)];
}
static void (*oAlpha)(UIView *, SEL, double, double);
static void hAlpha(UIView *self, SEL _cmd, double time, double subtitle) {
    if (oAlpha) oAlpha(self, _cmd, time, subtitle);
    NLCanvas *canvas = NLHostFor(self, NO).canvas;
    canvas.timeAlpha = time; canvas.dateAlpha = subtitle;
}
// iOS 16 rebuilds its time and date inside this view, sometimes without a layout of the clock view.
static void (*oDisplay)(UIView *, SEL);
static void hDisplay(UIView *self, SEL _cmd) {
    if (oDisplay) oDisplay(self, _cmd);
    if (!NLLive()) return;
    Class clock = NSClassFromString(@"SBFLockScreenDateView");
    for (UIView *v = self.superview; v; v = v.superview) if ([v isKindOfClass:clock]) { NLRefresh(v); return; }
}

#pragma mark - Hide options

typedef NS_ENUM(NSInteger, NLHide) { NLHideStatus, NLHideText, NLHideButtons, NLHideBars, NLHideKinds };
static NSMapTable<UIView *, NSNumber *> *gTracked;

static void NLButton(UIView *button, BOOL hide) {
    static char key;
    BOOL ours = [objc_getAssociatedObject(button, &key) boolValue];
    NLMask(button, hide);
    if (hide == ours || !button) return;
    button.userInteractionEnabled = !hide;   // a hidden flashlight must not switch on
    objc_setAssociatedObject(button, &key, hide ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void NLApplyHide(UIView *view, NLHide kind) {
    BOOL live = NLLive();
    switch (kind) {
        case NLHideStatus: NLMask(view, live && gConfig.hideStatusBar && gLocked); break;
        case NLHideText: NLMask(view, live && gConfig.hideOtherText); break;
        case NLHideButtons:
            NLButton(NLView(view, @"flashlightButton"), live && gConfig.hideFlashlight);
            NLButton(NLView(view, @"cameraButton"), live && gConfig.hideCamera);
            break;
        case NLHideBars:
            for (NSString *name in @[@"controlCenterGrabberView", @"homeAffordanceView", @"homeAffordanceContainerView"]) NLMask(NLView(view, name), live && gConfig.hideBars);
            break;
        default: break;
    }
}
static void NLApplyAllHides(void) { for (UIView *view in gTracked.keyEnumerator.allObjects) NLApplyHide(view, [[gTracked objectForKey:view] integerValue]); }

static void NLTrackSelector(Class cls, SEL sel, NLHide kind) {
    IMP *original = calloc(1, sizeof(IMP));
    NLHook(cls, sel, imp_implementationWithBlock(^(UIView *view) {
        if (*original) ((void (*)(id, SEL))*original)(view, sel);
        [gTracked setObject:@(kind) forKey:view];
        NLApplyHide(view, kind);
    }), original);
}
static void NLScan(UIView *view, Class cls, NLHide kind) {
    if ([view isKindOfClass:cls]) { [gTracked setObject:@(kind) forKey:view]; NLApplyHide(view, kind); return; }
    for (UIView *child in view.subviews) NLScan(child, cls, kind);
}
// Hooks for an option go in the first time that option is used, never before.
static void NLInstallHide(NLHide kind) {
    static BOOL done[NLHideKinds];
    if (done[kind]) return;
    done[kind] = YES;
    NSArray *names = @[@[@"_UIStatusBar", @"SBFStatusBarLegibilityView"], @[@"SBUICallToActionLabel", @"CSFocusActivityView", @"CSFixedFooterView"],
                       @[@"CSQuickActionsView"], @[@"CSTeachableMomentsContainerView"]][kind];
    NSMutableSet *windows = [NSMutableSet set];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) if ([scene isKindOfClass:UIWindowScene.class]) [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
    SEL every = NSSelectorFromString(@"allWindowsIncludingInternalWindows:onlyVisibleWindows:");
    if ([UIWindow respondsToSelector:every]) [windows addObjectsFromArray:((NSArray *(*)(id, SEL, BOOL, BOOL))objc_msgSend)(UIWindow.class, every, YES, NO) ?: @[]];
    for (NSString *name in names) {
        Class cls = NSClassFromString(name);
        if (!cls) { NSLog(@"[NextLock] %@ is not on this iOS version", name); continue; }
        NLTrackSelector(cls, @selector(didMoveToWindow), kind);
        if (kind == NLHideButtons || kind == NLHideBars) NLTrackSelector(cls, @selector(layoutSubviews), kind);   // their parts appear later
        for (UIWindow *window in windows) NLScan(window, cls, kind);
    }
}

#pragma mark - Settings, license, system events

static void NLReload(void) {
    NLDrainInbox();
    NLRegisterImportedFonts();
    gConfig = [NLConfig load];
#ifdef NL_SIM
    gLicensed = YES;
#else
    gLicensed = NLLStoredActive();
#endif
    if (NLLive()) {
        if (gConfig.hideStatusBar) NLInstallHide(NLHideStatus);
        if (gConfig.hideOtherText) NLInstallHide(NLHideText);
        if (gConfig.hideCamera || gConfig.hideFlashlight) NLInstallHide(NLHideButtons);
        if (gConfig.hideBars) NLInstallHide(NLHideBars);
    }
    NLRefreshAll();
    NLApplyAllHides();
}
static void NLReloadSoon(void) {   // a dragged slider sends many changes
    static BOOL waiting;
    if (waiting) return;
    waiting = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 40 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ waiting = NO; NLReload(); });
}
static void NLListen(const char *name, void (^block)(int token)) {
    int token = 0;
    notify_register_dispatch(name, &token, dispatch_get_main_queue(), ^(int t) { block(t); });
}
static uint64_t NLState(int token) { uint64_t s = 0; notify_get_state(token, &s); return s; }

static void NLCheckLicense(void) {
    static BOOL checking;
    if (checking) return;
    checking = YES;
    NLLCheck(^(__unused BOOL active, __unused NSError *error) { checking = NO; if (NLLStoredActive() != gLicensed) NLReloadSoon(); });
}

__attribute__((constructor)) static void NLStart(void) {
    @autoreleasepool {
        gHosts = [NSHashTable weakObjectsHashTable];
        gTracked = [NSMapTable weakToStrongObjectsMapTable];
        gConfig = [NLConfig configWithValues:@{@"enabled": @NO}];
        Class clock = NSClassFromString(@"SBFLockScreenDateView");
        NLHook(clock, @selector(layoutSubviews), (IMP)hLayout, (IMP *)&oLayout);
        NLHook(clock, @selector(didMoveToWindow), (IMP)hMove, (IMP *)&oMove);
        NLHook(clock, NSSelectorFromString(@"setDate:"), (IMP)hSetDate, (IMP *)&oSetDate);
        NLHook(clock, NSSelectorFromString(@"setTimeAlpha:subtitleAlpha:"), (IMP)hAlpha, (IMP *)&oAlpha);
        NLHook(NSClassFromString(@"CSProminentDisplayView"), @selector(layoutSubviews), (IMP)hDisplay, (IMP *)&oDisplay);
        NSLog(@"[NextLock] " NL_VERSION " loaded, clock view %@", clock ? @"found" : @"MISSING");

        dispatch_async(dispatch_get_main_queue(), ^{
            NLMigrate();
            NLListen(NLReloadName.UTF8String, ^(__unused int t) { NLReloadSoon(); });
            int token = 0;
            if (notify_register_dispatch("com.apple.springboard.lockstate", &token, dispatch_get_main_queue(), ^(int t) { gLocked = NLState(t) != 0; NLApplyAllHides(); }) == NOTIFY_STATUS_OK) gLocked = NLState(token) != 0;
            NLListen("com.apple.iokit.hid.displayStatus", ^(int t) {
                gScreenOn = NLState(t) != 0;
                for (UIView *view in gHosts.allObjects) NLHostFor(view, NO).canvas.dimmed = !gScreenOn;
                if (gScreenOn) NLTick(); else NLSchedule();
            });
            NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
            for (NSString *name in @[NSCurrentLocaleDidChangeNotification, NSSystemTimeZoneDidChangeNotification, UIApplicationSignificantTimeChangeNotification])
                [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n) { [NSTimeZone resetSystemTimeZone]; NLReloadSoon(); }];
            for (NSString *name in @[UIDeviceBatteryLevelDidChangeNotification, UIDeviceBatteryStateDidChangeNotification])
                [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n) {
                    if (gConfig.batteryIcon || gConfig.batteryPercent) for (UIView *view in gHosts.allObjects) { NLCanvas *canvas = NLHostFor(view, NO).canvas; if (canvas) NLShowBattery(canvas); }
                }];
#ifndef NL_SIM
            NLLRememberDeviceID();
            NLListen(NLLChangedNotification, ^(__unused int t) { NLReloadSoon(); });
            NLListen(NLLCheckNotification, ^(__unused int t) { NLCheckLicense(); });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (!gLicensed) NLCheckLicense(); });
            // Activated: once a day. Not activated: every half hour, so a purchase unlocks by itself.
            NSTimer *timer = [NSTimer timerWithTimeInterval:1800 repeats:YES block:^(__unused NSTimer *t) {
                if (!gLicensed || NSDate.date.timeIntervalSince1970 - NLLLastCheck() > 86400) NLCheckLicense();
            }];
            timer.tolerance = 300;
            [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
#endif
            NLReload();
        });
    }
}
