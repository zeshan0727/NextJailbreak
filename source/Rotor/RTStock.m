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

void RTHideStatusBar(UIWindow *home, BOOL hide) {
    if (!gBars) gBars = [NSHashTable weakObjectsHashTable];
    if (hide) {
        Class bar = NSClassFromString(@"UIStatusBar"), modern = NSClassFromString(@"_UIStatusBar"); NSMutableSet *windows = [NSMutableSet setWithArray:UIApplication.sharedApplication.windows];
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes) if ([s isKindOfClass:UIWindowScene.class]) [windows addObjectsFromArray:((UIWindowScene *)s).windows];
        if (home) [windows addObject:home];
        for (UIWindow *w in windows) {     // only the home screen's bar: apps draw theirs in other windows
            if (w != home && ![NSStringFromClass(w.class) containsString:@"StatusBar"]) continue;
            NSUInteger left = 200; RTWalk(w, nil, 6, &left, ^(UIView *v, NSString *name, BOOL *stop) { if ((bar && [v isKindOfClass:bar]) || (modern && [v isKindOfClass:modern])) { *stop = YES; if (![gBars containsObject:v]) { [gBars addObject:v]; RTLog(@"status bar: %@ in %@", name, NSStringFromClass(w.class)); } } });
        }
        static BOOL said; if (!gBars.count && !said) { said = YES; RTLog(@"status bar: none found"); }
    }
    for (UIView *v in gBars) RTMask(v, hide);
}

#pragma mark - What Rotor's own status bar needs

static NSInteger RTBars(id entry) { NSInteger v = 0; if (!entry || ([entry respondsToSelector:NSSelectorFromString(@"isEnabled")] && !RTYes(entry, @"isEnabled")) || !RTInt(entry, @"displayValue", &v)) return -1; return MAX(0, MIN(4, v)); }
RTAir RTReadAir(void) {
#ifdef RT_SIM
    return (RTAir){ 3, 2, 0, NO };
#endif
    id data = nil; NSString *from = @"nothing"; for (UIView *v in gBars) { id bar = RTGet(v, @"statusBar") ?: v; for (NSString *k in @[@"currentAggregatedData", @"currentData"]) if (!data && (data = RTGet(bar, k))) from = [NSString stringWithFormat:@"%@ %@", [bar class], k]; }
    id one = RTGet(data, @"cellularEntry"), two = RTGet(data, @"secondaryCellularEntry"), plane = RTGet(data, @"airplaneModeEntry"); RTAir a = { RTBars(one), RTBars(two), RTSystem.dataSIM, plane && RTYes(plane, @"isEnabled") }; if (a.one < 0 && a.two >= 0) { a.one = a.two; a.two = -1; }
    static NSString *said; NSString *line = [NSString stringWithFormat:@"signal from %@: SIM 1 %ld, SIM 2 %ld, airplane %d", from, (long)a.one, (long)a.two, a.airplane]; if (![line isEqual:said]) { said = line; static int left = 12; if (left-- > 0) RTLog(@"%@", line); } return a;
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
