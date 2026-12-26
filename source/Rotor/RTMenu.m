// What Apple's icons can do and Rotor's keys can't by themselves: the menu of a held app, and a swipe up that a tweak such as App Data listens to.
// iOS and the tweaks attach both to SBIconView. So one of those is made for the app, out of sight behind Rotor, and asked.
#import "Rotor.h"
#import <dlfcn.h>

@interface NSObject (RTIconView)
- (instancetype)initWithConfigurationOptions:(NSUInteger)options listLayoutProvider:(id)provider;
@end

@implementation RTAction
+ (instancetype)title:(NSString *)title symbol:(NSString *)symbol group:(NSInteger)group run:(void (^)(void))run {
    RTAction *a = [self new]; a.title = title; a.group = group; a.run = run; a.image = [UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold]]; return a;
}
@end

#pragma mark - Apple's own icon

static UIView *gGhost;                         // kept until the next one, because a panel that was opened from it may still ask it something
static id RTAsk(id o, NSString *name, id with) { SEL s = NSSelectorFromString(name); return [o respondsToSelector:s] ? ((id (*)(id, SEL, id))objc_msgSend)(o, s, with) : nil; }
static void RTTell(id o, NSString *name, id with) { SEL s = NSSelectorFromString(name); if ([o respondsToSelector:s]) ((void (*)(id, SEL, id))objc_msgSend)(o, s, with); }
static id RTKeeper(void) { return RTGet(NSClassFromString(@"SBIconController"), @"sharedInstance"); }
static BOOL RTFew(void) { static int left = 40; return left-- > 0; }      // the log stays short

static UIView *RTGhost(NSString *bid, UIView *host, CGRect at) {
    [gGhost removeFromSuperview]; gGhost = nil; Class cls = NSClassFromString(@"SBIconView"); id keeper = RTKeeper(), manager = RTGet(keeper, @"iconManager"), model = RTGet(manager, @"iconModel") ?: RTGet(keeper, @"model"), icon = nil;
    for (NSString *n in @[@"applicationIconForBundleIdentifier:", @"leafIconForIdentifier:", @"expectedIconForDisplayIdentifier:"]) if (!icon) icon = RTAsk(model, n, bid);
    if (!host || !manager || !icon || ![cls instancesRespondToSelector:@selector(initWithConfigurationOptions:listLayoutProvider:)]) { if (RTFew()) RTLog(@"icon of %@: view class %d, manager %d, model %d, icon %d", bid, cls != nil, manager != nil, model != nil, icon != nil); return nil; }
    UIView *v = [(id)[cls alloc] initWithConfigurationOptions:0 listLayoutProvider:RTGet(manager, @"listLayoutProvider") ?: RTGet(keeper, @"listLayoutProvider")]; if (!v) return nil;
    NSString *const __unsafe_unretained *root = (NSString *const __unsafe_unretained *)dlsym(RTLD_DEFAULT, "SBIconLocationRoot"); RTTell(v, @"setLocation:", root ? *root : @"SBIconLocationRoot");
    RTTell(v, @"setIcon:", icon); RTTell(v, @"setDelegate:", manager); SEL dress = NSSelectorFromString(@"configureIconView:forIcon:"); if ([manager respondsToSelector:dress]) ((void (*)(id, SEL, id, id))objc_msgSend)(manager, dress, v, icon);
    v.frame = at; v.alpha = .011; v.userInteractionEnabled = NO; v.accessibilityElementsHidden = YES; [host insertSubview:v atIndex:0]; [v layoutIfNeeded]; gGhost = v; return v;
}

static UIImage *RTPicture(id item, NSURL *app) {
    __autoreleasing id image = nil, name = nil; SEL s = NSSelectorFromString(@"sb_buildIconImageWithApplicationBundleURL:image:systemImageName:"); id icon = RTGet(item, @"icon");
    if (icon && [item respondsToSelector:s]) ((void (*)(id, SEL, id, __autoreleasing id *, __autoreleasing id *))objc_msgSend)(item, s, app, &image, &name);
    if ([image isKindOfClass:UIImage.class]) return [NSStringFromClass([icon class]) containsString:@"Template"] || RTYes(icon, @"isTemplate") ? [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] : image; NSString *symbol = RTString(name) ?: RTString(RTGet(icon, @"systemImageName")); if (!symbol) return nil;
    UIImage *m = [UIImage systemImageNamed:symbol]; SEL inner = NSSelectorFromString(@"_systemImageNamed:"); if (!m && [UIImage respondsToSelector:inner]) m = RTAsk(UIImage.class, @"_systemImageNamed:", symbol);
    return [m imageWithConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold]];
}

static void RTUse(id item, NSUInteger index, NSString *bid, UIView *view) {      // the same two steps as Apple's menu: the home screen may handle it, otherwise the app gets it
    @try {
        id manager = RTGet(RTKeeper(), @"iconManager"); SEL may = NSSelectorFromString(@"iconView:shouldActivateApplicationShortcutItem:atIndex:"), go = NSSelectorFromString(@"activateShortcut:withBundleIdentifier:forIconView:");
        BOOL yes = ![manager respondsToSelector:may] || ((BOOL (*)(id, SEL, id, id, NSUInteger))objc_msgSend)(manager, may, view, item, index); BOOL can = [view.class respondsToSelector:go]; if (RTFew()) RTLog(@"menu: %@ of %@, for the app %d, possible %d", RTGet(item, @"type"), bid, yes, can);
        if (yes && can) ((void (*)(id, SEL, id, id, id))objc_msgSend)(view.class, go, item, bid, view);
    } @catch (NSException *e) { RTLog(@"menu: %@", e); }
}

NSArray<RTAction *> *RTIconActions(NSString *bid, UIView *host, CGRect at) {
    NSMutableArray<RTAction *> *out = [NSMutableArray new];
#ifdef RT_SIM
    for (NSArray *a in @[@[@"Take selfie", @"camera", @0], @[@"Record video", @"video", @0], @[@"Take portrait", @"person", @0], @[@"App Data", @"folder", @1], @[@"Share app", @"square.and.arrow.up", @2]]) [out addObject:[RTAction title:a[0] symbol:a[1] group:[a[2] integerValue] run:^{ }]];
    return out;
#endif
    @try {
        UIView *v = RTGhost(bid, host, at); if (!v) return out; id keeper = RTKeeper(), manager = RTGet(keeper, @"iconManager"); SEL ask = NSSelectorFromString(@"iconManager:applicationShortcutItemsForIconView:");
        id own = [keeper respondsToSelector:ask] ? ((id (*)(id, SEL, id, id))objc_msgSend)(keeper, ask, manager, v) : nil; if (![own isKindOfClass:NSArray.class]) own = nil;
        RTTell(v, @"setApplicationShortcutItems:", own ?: @[]);      // App Data and others add theirs here
        id all = RTGet(v, @"effectiveApplicationShortcutItems"); if (![all isKindOfClass:NSArray.class] || ![all count]) all = RTGet(v, @"applicationShortcutItems"); if (![all isKindOfClass:NSArray.class]) all = own; NSURL *url = RTGet(v, @"applicationBundleURLForShortcuts");
        if (RTFew()) RTLog(@"menu of %@: %lu from the app; all: %@", bid, (unsigned long)[own count], [[all valueForKey:@"type"] componentsJoinedByString:@", "]);
        NSUInteger i = 0; for (id item in all) {
            NSUInteger index = i++; NSString *title = RTString(RTGet(item, @"localizedTitle")), *type = RTString(RTGet(item, @"type")); BOOL apple = [type hasPrefix:@"com.apple."] && [type containsString:@".application-shortcut-item"];
            if (!title || (apple && ![type hasSuffix:@".share"]) || RTYes(item, @"sbh_isShortcutDeleteOrRemove")) continue;      // Edit Home Screen and Remove App are about Apple's icons; Rotor has its own
            RTAction *a = [RTAction new]; a.title = title; a.detail = RTString(RTGet(item, @"localizedSubtitle")); a.image = RTPicture(item, url); a.group = apple ? 2 : [own containsObject:item] ? 0 : 1; if (a.group == 1) a.image = [a.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]; a.run = ^{ RTUse(item, index, bid, v); }; [out addObject:a];
        }
    } @catch (NSException *e) { RTLog(@"menu: %@", e); }
    [out sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(RTAction *a, RTAction *b) { return [@(a.group) compare:@(b.group)]; }]; return out;
}

#pragma mark - Swipe up

@interface RTSwiped : UISwipeGestureRecognizer // a swipe that has just ended, for a tweak that asks its gesture
@property(nonatomic, strong) UIView *on;
@end
@implementation RTSwiped
- (UIGestureRecognizerState)state { return UIGestureRecognizerStateEnded; }
- (UIView *)view { return self.on; }
@end

static BOOL RTFindUp(UIView *v, int depth, __strong id *who, SEL *what, UIView *__strong *where) {
    for (UIGestureRecognizer *g in v.gestureRecognizers) {
        if (![g isKindOfClass:UISwipeGestureRecognizer.class] || !(((UISwipeGestureRecognizer *)g).direction & UISwipeGestureRecognizerDirectionUp) || !g.enabled) continue;
        Ivar list = class_getInstanceVariable(UIGestureRecognizer.class, "_targets"); id targets = list ? object_getIvar(g, list) : nil; if (![targets isKindOfClass:NSArray.class]) continue;
        for (id t in targets) {
            Ivar a = class_getInstanceVariable([t class], "_target"), b = class_getInstanceVariable([t class], "_action"); if (!a || !b) continue; id one = object_getIvar(t, a); SEL s = *(SEL *)((char *)(__bridge void *)t + ivar_getOffset(b));
            if (one && s && [one respondsToSelector:s]) { *who = one; *what = s; *where = v; return YES; }
        }
    }
    if (depth > 0) for (UIView *s in v.subviews) if (RTFindUp(s, depth - 1, who, what, where)) return YES; return NO;
}
void (^RTIconSwipeUp(NSString *bid, UIView *host, CGRect at))(void) {
    static CFTimeInterval none; if (none && CACurrentMediaTime() - none < 60) return nil;      // no tweak listens; look again later
    @try {
        UIView *v = RTGhost(bid, host, at); if (!v) return nil; id who = nil; SEL what = NULL; UIView *where = nil; UIView *image = RTGet(v, @"_iconImageView");
        if (RTFindUp(v, 4, &who, &what, &where) || ([image isKindOfClass:UIView.class] && RTFindUp(image, 1, &who, &what, &where))) {
            if (RTFew()) RTLog(@"swipe up on %@: %@ %@", bid, [who class], NSStringFromSelector(what));
            return ^{ @try { RTSwiped *g = [[RTSwiped alloc] initWithTarget:nil action:NULL]; g.direction = UISwipeGestureRecognizerDirectionUp; g.on = where; if ([NSStringFromSelector(what) hasSuffix:@":"]) ((void (*)(id, SEL, id))objc_msgSend)(who, what, g); else ((void (*)(id, SEL))objc_msgSend)(who, what); } @catch (NSException *e) { RTLog(@"swipe up: %@", e); } };
        }
        Class panel = NSClassFromString(@"ADDataViewController"), set = NSClassFromString(@"ADSettings"); SEL open = NSSelectorFromString(@"presentControllerFromSBIconView:fromContextMenu:"); BOOL off = [set respondsToSelector:NSSelectorFromString(@"swipeUpEnabled")] && !RTYes(set, @"swipeUpEnabled");      // App Data, asked directly
        if ([panel respondsToSelector:open] && !off) { if (RTFew()) RTLog(@"swipe up on %@: App Data", bid); return ^{ @try { ((void (*)(id, SEL, id, BOOL))objc_msgSend)(panel, open, v, NO); } @catch (NSException *e) { RTLog(@"swipe up: %@", e); } }; }
        RTLog(@"swipe up: no tweak listens on %@ (App Data %@)", v.class, !panel ? @"not found" : off ? @"has it switched off" : @"can't be asked"); none = CACurrentMediaTime();
    } @catch (NSException *e) { RTLog(@"swipe up: %@", e); }
    return nil;
}

#pragma mark - The menu

@interface RTMenuRow : UIControl
@end
@implementation RTMenuRow
- (instancetype)initWithAction:(RTAction *)a frame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        CGFloat w = f.size.width, h = f.size.height; UIColor *ink = a.hot ? RTHot : RTText; UIImageView *i = [[UIImageView alloc] initWithFrame:CGRectMake(w - 40, h / 2 - 12, 24, 24)]; BOOL large = a.image.size.width > 24 || a.image.size.height > 24; i.contentMode = large ? UIViewContentModeScaleAspectFit : UIViewContentModeCenter; i.image = a.image; i.tintColor = a.hot ? RTHot : RTWheel; [self addSubview:i];
        UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(16, a.detail ? 7 : 0, w - 64, a.detail ? 22 : h)]; t.text = a.title; t.font = RTFont(17, UIFontWeightSemibold); t.textColor = ink; t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = .75; [self addSubview:t];
        if (a.detail) { UILabel *d = [[UILabel alloc] initWithFrame:CGRectMake(16, 29, w - 64, 17)]; d.text = a.detail; d.font = RTFont(13, UIFontWeightMedium); d.textColor = RTDim; [self addSubview:d]; }
        self.isAccessibilityElement = YES; self.accessibilityLabel = a.detail ? [NSString stringWithFormat:@"%@, %@", a.title, a.detail] : a.title; self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; self.backgroundColor = h ? RTLine : UIColor.clearColor; }
@end

@implementation RTMenu { UIView *_shade, *_card, *_lift; CGPoint _far; NSArray<RTAction *> *_actions; }
- (instancetype)initWithFrame:(CGRect)f actions:(NSArray<RTAction *> *)actions key:(CGRect)key lift:(UIView *)lift bottom:(CGFloat)bottom {
    if ((self = [super initWithFrame:f])) {
        const CGFloat w = 262, gap = 6; _actions = actions; _shade = [[UIView alloc] initWithFrame:CGRectInset(self.bounds, -60, -60)]; _shade.backgroundColor = RTLightPage() ? [RTHex(0x0a283a) colorWithAlphaComponent:.34] : [UIColor colorWithWhite:0 alpha:.5]; [_shade addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(shut)]]; [self addSubview:_shade];
        UIScrollView *list = [[UIScrollView alloc] initWithFrame:CGRectZero]; list.showsVerticalScrollIndicator = NO; list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever; list.delaysContentTouches = NO; CGFloat y = 0; RTAction *last = nil; NSUInteger n = 0;
        for (RTAction *a in actions) {
            CGFloat h = a.detail ? 54 : 45; if (last) { BOOL next = last.group != a.group; UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, y, w, next ? gap : 1)]; line.backgroundColor = next ? RTBlend(RTSolid, RTWheel, .16) : RTBlend(RTSolid, RTText, .12); [list addSubview:line]; y += next ? gap : 1; }
            RTMenuRow *r = [[RTMenuRow alloc] initWithAction:a frame:CGRectMake(0, y, w, h)]; r.tag = n++; [r addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside]; [list addSubview:r]; y += h; last = a;
        }
        CGFloat top = 58, above = key.origin.y - 14 - top, drop = lift.bounds.size.height > key.size.height + 4 ? 28 : 14, below = bottom - CGRectGetMaxY(key) - drop; BOOL up = above >= y || above >= below; CGFloat h = MIN(y, MAX(120, up ? above : below)), x = CGRectGetMidX(key) < f.size.width / 2 ? key.origin.x - 4 : CGRectGetMaxX(key) + 4 - w; x = MAX(12, MIN(f.size.width - 12 - w, x));
        _card = [[UIView alloc] initWithFrame:CGRectMake(x, up ? key.origin.y - 14 - h : CGRectGetMaxY(key) + drop, w, h)]; _card.layer.shadowOpacity = .4; _card.layer.shadowRadius = 18; _card.layer.shadowOffset = CGSizeMake(0, 9); list.frame = _card.bounds; list.contentSize = CGSizeMake(w, y); list.scrollEnabled = y > h + .5; list.backgroundColor = RTSolid; list.layer.cornerRadius = RTSmooth() ? 22 : 14; list.clipsToBounds = YES; [_card addSubview:list];
        _far = CGPointMake((CGRectGetMidX(key) - CGRectGetMidX(_card.frame)) * .4, (CGRectGetMidY(key) - CGRectGetMidY(_card.frame)) * .4); if (lift) { _lift = lift; lift.userInteractionEnabled = NO; lift.layer.shadowOpacity = .35; lift.layer.shadowRadius = 10; lift.layer.shadowOffset = CGSizeMake(0, 6); [self addSubview:lift]; } [self addSubview:_card];
        self.accessibilityViewIsModal = YES;
    }
    return self;
}
- (CGAffineTransform)small { return CGAffineTransformScale(CGAffineTransformMakeTranslation(_far.x, _far.y), .5, .5); }
- (void)open {
    _shade.alpha = _card.alpha = 0; _card.transform = self.small; UIView *lift = _lift; CGFloat big = lift.bounds.size.width > 200 ? 1.02 : 1.16;
    [UIView animateWithDuration:.18 delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_shade.alpha = self->_card.alpha = 1; } completion:nil];
    [UIView animateWithDuration:.36 delay:0 usingSpringWithDamping:.78 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_card.transform = CGAffineTransformIdentity; lift.transform = CGAffineTransformMakeScale(big, big); } completion:nil];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _card);
}
- (void)close {
    self.userInteractionEnabled = NO; [UIView animateWithDuration:.18 delay:0 options:UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionBeginFromCurrentState animations:^{ self->_shade.alpha = self->_card.alpha = 0; self->_card.transform = self.small; self->_lift.transform = CGAffineTransformIdentity; self->_lift.alpha = 0; } completion:^(BOOL done) { [self removeFromSuperview]; }];
}
- (void)shut { if (self.closed) self.closed(); }
- (BOOL)accessibilityPerformEscape { [self shut]; return YES; }
- (void)tap:(RTMenuRow *)r { if (r.tag >= (NSInteger)_actions.count) return; void (^run)(void) = _actions[r.tag].run; [[UISelectionFeedbackGenerator new] selectionChanged]; [self shut]; if (run) run(); }
@end

// inputNormalizeEdges is only for layers that are filled to the edge: where a layer is see-through it draws black.
void RTSoften(UIView *v, BOOL on) {      // a light blur, so the menu stands out
    @try {
        id f = on ? RTAsk(NSClassFromString(@"CAFilter"), @"filterWithType:", @"gaussianBlur") : nil; if (f) { [f setValue:@4 forKey:@"inputRadius"]; } v.layer.filters = f ? @[f] : nil;
    } @catch (NSException *e) { v.layer.filters = nil; }
}
void RTHaze(UIView *v, BOOL on, NSTimeInterval time) {      // comes and goes with the folder
    static const CGFloat r = 9; static NSString *const key = @"filters.haze.inputRadius"; CALayer *l = v.layer; if (!l || (!on && !l.filters)) return;
    @try {
        [l setValue:@(on) forKey:@"rotorHaze"]; [l removeAnimationForKey:@"haze"];
        if (on) { id f = RTAsk(NSClassFromString(@"CAFilter"), @"filterWithType:", @"gaussianBlur"); if (!f) return; [f setValue:@"haze" forKey:@"name"]; [f setValue:@(r) forKey:@"inputRadius"]; l.filters = @[f]; } else if (time <= 0) { l.filters = nil; return; } if (time <= 0) return;
        [CATransaction begin]; if (!on) { [CATransaction setCompletionBlock:^{ if (![[l valueForKey:@"rotorHaze"] boolValue]) l.filters = nil; }]; [l setValue:@0 forKeyPath:key]; }
        CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:key]; a.fromValue = on ? @0 : @(r); a.toValue = on ? @(r) : @0; a.duration = time; a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]; [l addAnimation:a forKey:@"haze"]; [CATransaction commit];
    } @catch (NSException *e) { l.filters = nil; }
}
