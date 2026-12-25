// Hides Apple's home screen items while Rotor is on. An empty layer mask hides a view without changing
// its hidden, alpha or frame, so SpringBoard's own animations and layout never notice.
#import "Rotor.h"

static NSHashTable<UIView *> *gStock, *gBars;

static void RTMask(UIView *view, BOOL hide) {
    CALayer *mask = view.layer.mask; BOOL ours = [mask.name isEqualToString:@"Rotor"];
    if (hide && !mask) { CALayer *m = [CALayer layer]; m.name = @"Rotor"; view.layer.mask = m; } else if (!hide && ours) view.layer.mask = nil;
}
static NSString *RTOption(NSString *name) {
    if ([name containsString:@"Dock"]) return @"hideDock";
    for (NSString *w in @[@"ScrollAccessory", @"PageControl", @"SearchPill", @"SearchAffordance"]) if ([name containsString:w]) return @"hideDots";
    if ([name containsString:@"IconScrollView"] || [name containsString:@"IconListView"]) return @"hideIcons";
    return nil;
}
static void RTWalk(UIView *root, UIView *skip, int depth, NSUInteger *left, void (^visit)(UIView *view, NSString *name, BOOL *stop)) {
    if (depth <= 0) return;
    for (UIView *v in root.subviews) { if (v == skip || !*left) continue; (*left)--; BOOL stop = NO; visit(v, NSStringFromClass(v.class), &stop); if (!stop) RTWalk(v, skip, depth - 1, left, visit); }
}

void RTHideStock(UIView *host, UIView *rotor, BOOL active) {
    if (!gStock) gStock = [NSHashTable weakObjectsHashTable];
    NSCountedSet *found = [NSCountedSet new]; NSUInteger left = 600;
    RTWalk(host, rotor, 14, &left, ^(UIView *v, NSString *name, BOOL *stop) {
        NSString *option = RTOption(name); if (!option) return;
        *stop = YES; [gStock addObject:v]; [found addObject:name]; RTMask(v, active && [RTData.shared on:option]);
    });
    if (!active) for (UIView *v in gStock) RTMask(v, NO);
    static NSString *last; NSString *text = [[found.allObjects sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "];
    if (![text isEqualToString:last]) { last = text; RTLog(@"stock items: %@", text.length ? text : @"none found"); }
}

// Apple's status bar sits in a window that the public lists leave out, and SpringBoard trades one bar for another.
// So every bar reports itself when it appears (RTBarSeen, hooked in Tweak.m), and one search finds those that were there before.
static BOOL gHiding;
static NSString *RTPlaceIn(UIView *v) { NSMutableArray *up = [NSMutableArray new]; for (UIView *s = v; s && up.count < 5; s = s.superview) [up addObject:NSStringFromClass(s.class)]; if (v.window && ![up containsObject:NSStringFromClass(v.window.class)]) [up addObject:NSStringFromClass(v.window.class)]; return [up componentsJoinedByString:@" < "]; }
static void RTHideBar(UIView *v, BOOL hide) {
    if (hide) for (UIView *s = v; s; s = s.superview) { NSString *n = NSStringFromClass(s.class); if ([n containsString:@"ControlCenter"] || [n hasPrefix:@"CCUI"] || [n containsString:@"CoverSheet"] || [n hasPrefix:@"CSC"]) { hide = NO; break; } }      // Control Center and the lock screen keep theirs
    CALayer *mask = v.layer.mask; if (mask && ![mask.name isEqualToString:@"Rotor"]) { for (UIView *s in v.subviews) RTMask(s, hide); return; }      // it has a mask of its own: hide what is in it
    RTMask(v, hide); if (!hide) for (UIView *s in v.subviews) RTMask(s, NO);
}
void RTBarSeen(UIView *v) {
    if (!gBars) gBars = [NSHashTable weakObjectsHashTable]; if (![gBars containsObject:v]) { [gBars addObject:v]; static int left = 14; if (left-- > 0) RTLog(@"status bar: %@", RTPlaceIn(v)); } if (gHiding && v.window) RTHideBar(v, YES);
}
void RTHideStatusBar(UIWindow *home, BOOL hide) {
    gHiding = hide; if (!gBars) gBars = [NSHashTable weakObjectsHashTable];
    static BOOL looked; if (hide && !looked) {
        looked = YES; Class base = NSClassFromString(@"UIStatusBar_Base") ?: NSClassFromString(@"UIStatusBar"); NSMutableSet<UIWindow *> *windows = [NSMutableSet setWithArray:UIApplication.sharedApplication.windows]; if (home) [windows addObject:home]; SEL s = NSSelectorFromString(@"allWindowsIncludingInternalWindows:onlyVisibleWindows:");
        if ([UIWindow respondsToSelector:s]) { NSArray *all = ((id (*)(id, SEL, BOOL, BOOL))objc_msgSend)(UIWindow.class, s, YES, NO); if ([all isKindOfClass:NSArray.class]) [windows addObjectsFromArray:all]; } else RTLog(@"status bar: no list of internal windows");
        NSUInteger left = 6000; for (UIWindow *w in windows) RTWalk(w, nil, 24, &left, ^(UIView *v, NSString *name, BOOL *stop) { if (base && [v isKindOfClass:base]) { *stop = YES; RTBarSeen(v); } }); RTLog(@"status bar: %lu found in %lu windows", (unsigned long)gBars.count, (unsigned long)windows.count);
    }
    for (UIView *v in gBars) RTHideBar(v, hide);
}

#pragma mark - What Rotor's own status bar needs

static NSInteger RTBars(id entry) { NSInteger v = 0; if (!entry || ([entry respondsToSelector:NSSelectorFromString(@"isEnabled")] && !RTYes(entry, @"isEnabled")) || !RTInt(entry, @"displayValue", &v)) return -1; return MAX(0, MIN(4, v)); }
static id RTSims(void) { id keeper = RTGet(NSClassFromString(@"SBStatusBarStateAggregator"), @"sharedInstance"); Ivar at = keeper ? class_getInstanceVariable([keeper class], "_telephonyDomain") : NULL; return RTGet(at ? object_getIvar(keeper, at) : nil, @"data"); }      // SpringBoard's own record of both SIMs
NSString *RTNetworkName(void) {
#ifdef RT_SIM
    return RTSystem.onWiFi ? @"Home WiFi" : @"Ooredoo";
#endif
    if (RTSystem.onWiFi) return RTString(RTGet(RTGet(NSClassFromString(@"SBWiFiManager"), @"sharedInstance"), @"currentNetworkName")) ?: @"Wi-Fi"; if (!RTSystem.onMobile) return @"No internet";
    id sims = RTSims(), one = RTGet(sims, @"SIMOneInfo"), two = RTGet(sims, @"SIMTwoInfo"), sim = RTYes(two, @"isProvidingDataConnection") || (!RTYes(one, @"isProvidingDataConnection") && RTSystem.dataSIM == 1) ? two : one; for (NSString *k in @[@"serviceDescription", @"secondaryServiceDescription", @"label"]) { NSString *t = RTString(RTGet(sim, k)); if (t) return t; } return @"Mobile data";
}
RTAir RTReadAir(void) {
#ifdef RT_SIM
    return (RTAir){ 3, 2, 0, NO };
#endif
    // SpringBoard's own record of both SIMs first; Apple's status bar if that is missing
    NSString *from = @"nothing"; RTAir a = { -1, -1, RTSystem.dataSIM, NO }; id sims = RTSims();
    if (sims) {
        from = @"SpringBoard"; NSInteger bars[2] = { -1, -1 }; for (int i = 0; i < 2; i++) { id one = RTGet(sims, i ? @"SIMTwoInfo" : @"SIMOneInfo"); NSInteger now = 0, most = 4; if (!one || !RTInt(one, @"signalStrengthBars", &now) || ([one respondsToSelector:NSSelectorFromString(@"isSIMPresent")] && !RTYes(one, @"isSIMPresent"))) continue; RTInt(one, @"maxSignalStrengthBars", &most); bars[i] = MAX(0, MIN(4, most > 0 ? lround(4.0 * now / most) : now)); if (RTYes(one, @"isProvidingDataConnection") || RTYes(one, @"isPreferredForDataConnections")) a.data = i; }
        a.one = bars[0]; a.two = bars[1];
    }
    id data = nil; for (UIView *v in gBars) { id bar = RTGet(v, @"statusBar") ?: v; for (NSString *k in @[@"currentAggregatedData", @"currentData"]) if (!data) data = RTGet(bar, k); } id plane = RTGet(data, @"airplaneModeEntry"); a.airplane = plane && RTYes(plane, @"isEnabled");
    if (a.one < 0 && a.two < 0 && data) { from = @"the status bar"; a.one = RTBars(RTGet(data, @"cellularEntry")); a.two = RTBars(RTGet(data, @"secondaryCellularEntry")); }
    if (a.one < 0 && a.two >= 0) { a.one = a.two; a.two = -1; a.data = 0; }
    static NSString *said; NSString *line = [NSString stringWithFormat:@"signal from %@: SIM 1 %ld, SIM 2 %ld, data on %ld, airplane %d", from, (long)a.one, (long)a.two, (long)a.data + 1, a.airplane]; if (![line isEqual:said]) { said = line; static int left = 12; if (left-- > 0) RTLog(@"%@", line); } return a;
}

static NSHashTable<UIView *> *gIslands;
void RTIslandSeen(UIView *v) { if (!gIslands) gIslands = [NSHashTable weakObjectsHashTable]; if ([gIslands containsObject:v]) return; [gIslands addObject:v]; RTLog(@"island: %@ in %@", v.class, v.window.class); }
BOOL RTIslandFrame(CGRect *core, CGRect *all) {
    CGFloat middle = UIScreen.mainScreen.bounds.size.width / 2, best = 1000; BOOL found = NO; CGRect sum = CGRectNull;
    for (UIView *v in gIslands) {
        if (!v.window || v.hidden || v.alpha < .02) continue; CGRect r = [v convertRect:v.bounds toView:nil]; if (r.size.width < 20 || r.size.height < 12 || r.origin.y > 70 || r.size.width > middle * 2) continue;
        sum = CGRectUnion(sum, r); CGFloat off = fabs(CGRectGetMidX(r) - middle); if (r.size.width > 80 && off < best) { best = off; *core = r; found = YES; }
    }
    *all = sum; static NSString *said; NSString *line = found ? [NSString stringWithFormat:@"island %.0f x %.0f at %.0f, %.0f; all %.0f to %.0f", core->size.width, core->size.height, core->origin.x, core->origin.y, CGRectGetMinX(sum), CGRectGetMaxX(sum)] : @"island at rest"; if (![line isEqual:said]) { said = line; static int left = 20; if (left-- > 0) RTLog(@"%@", line); } return found;
}
