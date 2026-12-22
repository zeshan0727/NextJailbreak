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
