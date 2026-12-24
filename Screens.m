// What a screen is made of, and two repairs of how converted apps look on iOS 16.
//
// 1. A note of the views on the screen (class, place, colours; never text or pictures) when a screenshot is taken and when the app is
//    left. `encore-rhfix report` has the last ones.
// 2. In dark mode a layer that covers much of the window and stayed opaque white gets the dark colour the app uses beside it.
// 3. The photo picker iOS 16 shows within an app's view brings its own bar: it moves below a button that the app has on top of it.
#import <UIKit/UIKit.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include "Screens.h"

static NSString *caches;
static NSMapTable<CALayer *, NSArray *> *mended;                // layer -> the colour it had, the one it got
static NSMutableOrderedSet<NSString *> *repairs;                // for the notes
static UIColor *darkColour;

// ---- colours

static BOOL parts(CGColorRef colour, CGFloat c[4]) {
    if (!colour || CFGetTypeID(colour) != CGColorGetTypeID()) return NO;
    size_t n = CGColorGetNumberOfComponents(colour); const CGFloat *p = CGColorGetComponents(colour);
    if (!p || CGColorGetPattern(colour)) return NO;
    if (n == 2) { c[0] = c[1] = c[2] = p[0]; c[3] = p[1]; return YES; }
    if (n == 4) { memcpy(c, p, 4 * sizeof *c); return YES; }
    return NO;
}
static BOOL isWhite(CGColorRef colour) { CGFloat c[4]; return parts(colour, c) && c[3] > .99 && c[0] > .97 && c[1] > .97 && c[2] > .93; }
static BOOL isDark(CGColorRef colour) { CGFloat c[4]; return parts(colour, c) && c[3] > .99 && c[0] < .25 && c[1] < .25 && c[2] < .25 && c[0] + c[1] + c[2] > .02; }
static NSString *colourText(CGColorRef colour) {
    CGFloat c[4]; if (!colour) return @"-";
    if (!parts(colour, c)) return @"?";
    return [NSString stringWithFormat:@"%02x%02x%02x/%d", (int)lround(MAX(0, MIN(1, c[0])) * 255), (int)lround(MAX(0, MIN(1, c[1])) * 255), (int)lround(MAX(0, MIN(1, c[2])) * 255), (int)lround(c[3] * 100)];
}

// ---- the views on the screen

static NSArray<UIWindow *> *windows(void) {
    NSMutableArray *all = [NSMutableArray array];
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) if ([s isKindOfClass:UIWindowScene.class]) for (UIWindow *w in ((UIWindowScene *)s).windows) if (!w.hidden) [all addObject:w];
    return all;
}
static NSString *className(id object, NSUInteger longest) {
    NSString *n = @(object_getClassName(object)); return n.length > longest ? [[n substringToIndex:longest] stringByAppendingString:@"..."] : n;
}
static NSString *place(CGRect r) { return [NSString stringWithFormat:@"%d,%d %dx%d", (int)r.origin.x, (int)r.origin.y, (int)r.size.width, (int)r.size.height]; }
static UIViewController *controllerOf(UIView *view) { UIResponder *n = view.nextResponder; return [n isKindOfClass:UIViewController.class] ? (id)n : nil; }

static void describe(UIView *view, int depth, UIUserInterfaceStyle outer, NSMutableString *all, int *lines) {
    if (*lines <= 0 || depth > 90) return;
    CALayer *layer = view.layer; CGRect frame = [view convertRect:view.bounds toView:nil]; UIUserInterfaceStyle style = view.traitCollection.userInterfaceStyle;
    UIViewController *controller = controllerOf(view); BOOL painted = layer.backgroundColor && CGColorGetAlpha(layer.backgroundColor) > 0;
    BOOL small = frame.size.width < 60 && frame.size.height < 60;
    if (view.hidden && !controller) { return; }
    if (!small || painted) {
        (*lines)--;
        [all appendFormat:@"%*s%@ [%@]", MIN(depth, 60), "", className(view, 110), place(frame)];
        if (painted) [all appendFormat:@" bg %@%@", colourText(layer.backgroundColor), [mended objectForKey:layer] ? @" MENDED" : @""];
        if (view.hidden) [all appendString:@" hidden"];
        if (view.alpha < .995) [all appendFormat:@" alpha %.2f", view.alpha];
        if (style != outer) [all appendFormat:@" %s", style == UIUserInterfaceStyleDark ? "DARK" : "LIGHT"];
        if (view.overrideUserInterfaceStyle) [all appendFormat:@" override %d", (int)view.overrideUserInterfaceStyle];
        if (object_getClass(layer) != CALayer.class) [all appendFormat:@" layer %@", className(layer, 60)];
        if (layer.contents) [all appendString:@" contents"];
        if (layer.mask || view.maskView) [all appendString:@" mask"];
        if (layer.filters.count) [all appendFormat:@" filters %lu", (unsigned long)layer.filters.count];
        if (layer.zPosition != 0) [all appendFormat:@" z %.0f", layer.zPosition];
        if (view.clipsToBounds) [all appendString:@" clips"];
        if ([layer isKindOfClass:CAGradientLayer.class]) for (id c in ((CAGradientLayer *)layer).colors) [all appendFormat:@" g%@", colourText((__bridge CGColorRef)c)];
        if ([layer isKindOfClass:CAShapeLayer.class]) [all appendFormat:@" fill %@", colourText(((CAShapeLayer *)layer).fillColor)];
        if ([view isKindOfClass:UIScrollView.class]) { UIEdgeInsets i = ((UIScrollView *)view).adjustedContentInset; [all appendFormat:@" insets %d,%d y %d of %d", (int)i.top, (int)i.bottom, (int)((UIScrollView *)view).contentOffset.y, (int)((UIScrollView *)view).contentSize.height]; }
        if (controller) [all appendFormat:@" <- %@ safe %d,%d%@", className(controller, 140), (int)view.safeAreaInsets.top, (int)view.safeAreaInsets.bottom, controller.overrideUserInterfaceStyle ? [NSString stringWithFormat:@" override %d", (int)controller.overrideUserInterfaceStyle] : @""];
        [all appendString:@"\n"];
        int loose = 0;
        for (CALayer *s in layer.sublayers) {
            if ([s.delegate isKindOfClass:UIView.class] || s.hidden || ++loose > 6) continue;
            (*lines)--;
            [all appendFormat:@"%*s~%@ [%@] bg %@%@%@", MIN(depth, 60) + 1, "", className(s, 60), place([layer convertRect:s.frame toLayer:nil]), colourText(s.backgroundColor), s.contents ? @" contents" : @"", s.opacity < .995 ? [NSString stringWithFormat:@" alpha %.2f", s.opacity] : @""];
            if ([s isKindOfClass:CAGradientLayer.class]) for (id c in ((CAGradientLayer *)s).colors) [all appendFormat:@" g%@", colourText((__bridge CGColorRef)c)];
            if ([s isKindOfClass:CAShapeLayer.class]) [all appendFormat:@" fill %@", colourText(((CAShapeLayer *)s).fillColor)];
            [all appendString:@"\n"];
        }
    }
    for (UIView *v in view.subviews) describe(v, depth + 1, style, all, lines);
}
static void properties(NSString *name, NSMutableString *all) {
    unsigned count = 0; Class cls = NSClassFromString(name); objc_property_t *p = cls ? class_copyPropertyList(cls, &count) : NULL;
    [all appendFormat:@"%@:", name];
    for (unsigned i = 0; i < count; i++) [all appendFormat:@" %s", property_getName(p[i])];
    [all appendString:@"\n"]; free(p);
}
static void noteScreen(NSString *why, int slot) {
    if (!caches || !NSThread.isMainThread) return;
    @autoreleasepool {
        NSMutableString *all = [NSMutableString stringWithFormat:@"%@, %@, dark colour %@\n", why, NSDate.date, darkColour ? colourText(darkColour.CGColor) : @"none"]; int lines = 700;
        for (NSString *r in repairs) [all appendFormat:@"repair: %@\n", r];
        for (UIWindow *w in windows()) { [all appendFormat:@"window level %.0f %s\n", w.windowLevel, w.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? "dark" : "light"]; describe(w, 0, w.traitCollection.userInterfaceStyle, all, &lines); }
        if (lines <= 0) [all appendString:@"(more left out)\n"];
        if (NSClassFromString(@"PHPickerConfiguration")) { properties(@"PHPickerConfiguration", all); properties(@"PUPickerConfiguration", all); properties(@"PHPickerViewController", all); }
        [all writeToFile:[caches stringByAppendingFormat:@"/encore-rhfix-screen-%d.txt", slot] atomically:NO encoding:NSUTF8StringEncoding error:nil];
    }
}

// ---- a white layer in dark mode

// Pages, pictures and other programs' views may well be white.
static BOOL foreign(UIView *view) {
    if ([view isKindOfClass:UIImageView.class]) return YES;
    static const char *const names[] = {"WK", "PDF", "QL", "_UIRemote", "_UISceneLayerHost", "AVPlayer", "_UIPortal", "PHLive", "UITextEffects", "UIRemoteKeyboard", "UIInputSet"};
    const char *n = object_getClassName(view);
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) if (!strncmp(n, names[i], strlen(names[i]))) return YES;
    return NO;
}
struct Search { CGSize size; CGFloat darkest; BOOL darkNearby; };
static void look(CALayer *layer, UIView *owner, UIWindow *window, struct Search *s, NSMutableArray *white, UIColor **dark, int depth) {
    if (layer.hidden || layer.opacity < .99 || depth > 90) return;
    CGColorRef c = layer.backgroundColor; CGSize z = layer.bounds.size;
    if (z.width >= s->size.width * .6 && z.height >= 40) {
        if (c && isWhite(c) && z.height >= s->size.height * .35) [white addObject:@[layer, owner ?: (id)NSNull.null]];
        // Only beside something dark: an app may show its light theme on a dark phone.
        if (![mended objectForKey:layer]) {
            if (!c && [layer isKindOfClass:CAShapeLayer.class]) c = ((CAShapeLayer *)layer).fillColor;
            if (c && isDark(c)) {
                s->darkNearby = YES;
                if (z.width >= s->size.width * .98 && z.width * z.height > s->darkest) { s->darkest = z.width * z.height; *dark = [UIColor colorWithCGColor:c]; }
            }
        }
    }
    for (CALayer *l in layer.sublayers) {
        UIView *v = [l.delegate isKindOfClass:UIView.class] ? (UIView *)l.delegate : nil;
        if (v && foreign(v)) continue;
        look(l, v ?: owner, window, s, white, dark, depth + 1);
    }
}
static void putBack(void) {
    for (CALayer *l in mended.keyEnumerator.allObjects) { NSArray *a = [mended objectForKey:l]; if (l.backgroundColor && CGColorEqualToColor(l.backgroundColor, (__bridge CGColorRef)a[1])) l.backgroundColor = (__bridge CGColorRef)a[0]; }
    [mended removeAllObjects];
}
static void mendWhite(void) {
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) return;
    for (UIWindow *w in windows()) {
        if (foreign(w) || w.windowLevel > UIWindowLevelNormal + 1 || w.bounds.size.width < 200) continue;
        if (w.traitCollection.userInterfaceStyle != UIUserInterfaceStyleDark) { if (mended.count) putBack(); continue; }
        struct Search s = {w.bounds.size, 0, NO}; NSMutableArray *white = [NSMutableArray array]; UIColor *dark = nil;
        look(w.layer, w, w, &s, white, &dark, 0);
        if (dark) darkColour = dark;
        if (!white.count || !darkColour || !s.darkNearby) continue;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        CGColorRef ours = darkColour.CGColor;
        for (NSArray *a in white) {
            CALayer *l = a[0]; UIView *v = a[1] == (id)NSNull.null ? nil : a[1]; UIViewController *c = nil;
            for (UIView *u = v; u && !c; u = u.superview) c = controllerOf(u);
            if (repairs.count < 20) [repairs addObject:[NSString stringWithFormat:@"%@ in %@ of %@, was %@, view colour %@", className(l, 60), v ? className(v, 110) : @"-", c ? className(c, 140) : @"-", colourText(l.backgroundColor), v.backgroundColor ? className(v.backgroundColor, 60) : @"none"]];
            [mended setObject:@[(__bridge id)l.backgroundColor, (__bridge id)ours] forKey:l];
            l.backgroundColor = ours;
        }
        [CATransaction commit];
    }
}
static void soon(void) {
    static BOOL waiting; if (waiting) return;
    waiting = YES;
    static const double after[] = {0, .06, .3, 1};
    for (int i = 0; i < 4; i++) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(after[i] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (i == 1) waiting = NO; @autoreleasepool { mendWhite(); } });
}
static void (*setBackground)(CALayer *, SEL, CGColorRef);
static void setBackgroundWatched(CALayer *self, SEL _cmd, CGColorRef colour) {
    setBackground(self, _cmd, colour);
    if (colour && NSThread.isMainThread && isWhite(colour)) soon();
}

// ---- the picker below the app's own button

static const CGFloat kStep = 4, kFarthest = 96;
static void movePicker(UIViewController *picker) {
    UIView *view = picker.viewIfLoaded; UIWindow *window = view.window;
    if (!window || !picker.parentViewController || picker.presentingViewController.presentedViewController == picker || view.bounds.size.height < 300) return;
    static const void *key = &key; NSNumber *before = objc_getAssociatedObject(picker, key); CGFloat top = before.doubleValue;
    // Something of the app's is on top of the picker's upper corner: find where it ends.
    if (!before) for (int corner = 0; corner < 2; corner++) {
        CGFloat x = corner ? view.bounds.size.width - 34 : 34, end = 0; BOOL found = NO;
        for (CGFloat y = 2; y <= kFarthest; y += kStep) {
            UIView *hit = [window hitTest:[view convertPoint:CGPointMake(x, y) toView:window] withEvent:nil];
            BOOL covered = hit && ![hit isDescendantOfView:view];
            if (covered) { found = YES; end = y + kStep; }
        }
        if (found && end < kFarthest) top = MAX(top, end + 6);
    }
    if (!before && top > 0) objc_setAssociatedObject(picker, key, @(top), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGRect inner = view.bounds; inner.origin.y += top; inner.size.height -= top;
    for (UIView *child in view.subviews) if (child.bounds.size.width >= view.bounds.size.width * .9 && !CGRectEqualToRect(child.frame, inner)) child.frame = inner;
    if (top > 0) [repairs addObject:[NSString stringWithFormat:@"picker moved down by %.0f", top]];
}
static void (*pickerLaidOut)(UIViewController *, SEL);
static void pickerLaidOutThen(UIViewController *self, SEL _cmd) {
    struct objc_super up = {self, class_getSuperclass(NSClassFromString(@"PHPickerViewController"))};
    if (pickerLaidOut) pickerLaidOut(self, _cmd); else ((void (*)(struct objc_super *, SEL))objc_msgSendSuper)(&up, _cmd);
    movePicker(self);
    static const void *key = &key;
    if (objc_getAssociatedObject(self, key)) return;
    objc_setAssociatedObject(self, key, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *weak = self;                       // the button may come after the picker
    for (int i = 1; i <= 4; i++) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, i * 400 * (int64_t)NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (weak) movePicker(weak); });
}

static void (*windowTraits)(UIWindow *, SEL, UITraitCollection *);
static void windowTraitsThen(UIWindow *self, SEL _cmd, UITraitCollection *before) {
    struct objc_super up = {self, UIView.class};
    if (windowTraits) windowTraits(self, _cmd, before); else ((void (*)(struct objc_super *, SEL, UITraitCollection *))objc_msgSendSuper)(&up, _cmd, before);
    soon();
}

// The original is NULL if the class only inherits the method: then the superclass's is called, whoever may change it later.
static void replace(Class cls, SEL name, IMP with, IMP *original) {
    Method m = cls ? class_getInstanceMethod(cls, name) : NULL; if (!m) return;
    if (!class_addMethod(cls, name, with, method_getTypeEncoding(m))) *original = method_setImplementation(class_getInstanceMethod(cls, name), with);
}

void encoreScreensStart(const char *folder) {
    if ([NSBundle.mainBundle.bundlePath hasSuffix:@".appex"]) return;
    caches = folder ? @(folder) : nil; mended = [NSMapTable weakToStrongObjectsMapTable]; repairs = [NSMutableOrderedSet orderedSet];
    if ([NSBundle.mainBundle.bundleIdentifier isEqual:@"com.anthropic.claude"]) darkColour = [UIColor colorWithWhite:25 / 255. alpha:1];   // until one is seen
    replace(CALayer.class, @selector(setBackgroundColor:), (IMP)setBackgroundWatched, (IMP *)&setBackground);
    replace(UIWindow.class, @selector(traitCollectionDidChange:), (IMP)windowTraitsThen, (IMP *)&windowTraits);
    replace(NSClassFromString(@"PHPickerViewController"), @selector(viewDidLayoutSubviews), (IMP)pickerLaidOutThen, (IMP *)&pickerLaidOut);
    NSNotificationCenter *c = NSNotificationCenter.defaultCenter; NSOperationQueue *q = NSOperationQueue.mainQueue; static int shot;
    [c addObserverForName:UIApplicationUserDidTakeScreenshotNotification object:nil queue:q usingBlock:^(NSNotification *n) { (void)n; noteScreen(@"screenshot", shot++ % 3); }];
    [c addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:nil usingBlock:^(NSNotification *n) { (void)n; noteScreen(@"left the app", 3); }];
    [c addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:q usingBlock:^(NSNotification *n) { (void)n; soon(); }];
}
