// Our own first pages. Everything on them comes from Apple's list underneath, and a tap runs Apple's own row,
// so nothing goes missing and every page opens the way it always did.
#import "NX.h"
#import <dlfcn.h>
#import <notify.h>
#import <spawn.h>

@implementation NXItem @end
@implementation NXScroll - (BOOL)touchesShouldCancelInContentView:(__unused UIView *)v { return YES; } @end      // UIScrollView says no for buttons, and Tiles is all buttons
@implementation NXList - (BOOL)touchesShouldCancelInContentView:(__unused UIView *)v { return YES; } @end

#pragma mark - Button

@implementation NXButton { CAShapeLayer *_line; }
- (instancetype)initWithFrame:(CGRect)r {
    self = [super initWithFrame:r]; _plate = [UIImageView new]; _picture = [UIImageView new]; _picture.contentMode = UIViewContentModeScaleAspectFit; _line = [CAShapeLayer layer]; _line.fillColor = nil; _line.lineCap = kCALineCapRound; _line.lineJoin = kCALineJoinRound; _line.actions = @{ @"path": NSNull.null, @"position": NSNull.null, @"bounds": NSNull.null };
    [self addSubview:_plate]; [self addSubview:_picture]; [self.layer addSublayer:_line]; [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside]; self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton; return self;
}
- (void)icon:(NSString *)key size:(CGFloat)size at:(CGPoint)c color:(UIColor *)color { _line.frame = CGRectMake(c.x - size / 2, c.y - size / 2, size, size); _line.path = NXIcon(key, size).CGPath; _line.lineWidth = size / 12; _line.strokeColor = [color resolvedColorWithTraitCollection:self.window ? self.traitCollection : UIScreen.mainScreen.traitCollection].CGColor; }
- (void)image:(UIImage *)i size:(CGFloat)size at:(CGPoint)c { _picture.image = i; _picture.frame = CGRectMake(c.x - size / 2, c.y - size / 2, size, size); }
- (void)tapped { if (_tap) _tap(); }
- (void)setMore:(void (^)(void))more {      // only where holding does something: it would swallow slow taps elsewhere
    if (more && !_more) { UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]; g.minimumPressDuration = .42; [self addGestureRecognizer:g]; } _more = [more copy];
}
- (void)held:(UILongPressGestureRecognizer *)g { if (g.state != UIGestureRecognizerStateBegan || !_more) return; self.highlighted = NO; [self cancelTrackingWithEvent:nil]; NXBump(); _more(); }
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; [UIView animateWithDuration:h ? .1 : .3 delay:0 usingSpringWithDamping:h ? 1 : .55 initialSpringVelocity:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ self.transform = h ? CGAffineTransformMakeScale(.94, .94) : CGAffineTransformIdentity; } completion:nil]; }
@end
static UILabel *NXWrite(NSString *t, CGFloat size, BOOL bold, CGRect r, NSTextAlignment a, UIView *in, UIColor *c) { UILabel *l = [[UILabel alloc] initWithFrame:r]; l.text = t; l.font = NXFont(size, bold); l.textColor = c; l.textAlignment = a; l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = .7; [in addSubview:l]; return l; }
static UIImageView *NXSheet(CGRect r, CGFloat radius, UIView *in, BOOL day) { UIImageView *v = [UIImageView new]; NXPut(v, NXPanel(radius, day), r); [in addSubview:v]; return v; }

#pragma mark - The slim bar

@implementation NXBar { UIImageView *_glass, *_pill; NSMutableArray<NXButton *> *_tabs; NSArray *_names, *_icons; BOOL _day, _drawn; NSInteger _over; }
- (instancetype)initWithFrame:(CGRect)r {
    self = [super initWithFrame:r]; _names = @[@"Settings", @"Apps", @"Tweaks", @"Search"]; _icons = @[@"gear", @"apps", @"puzzle", @"find"]; _tabs = [NSMutableArray array]; _glass = [UIImageView new]; _pill = [UIImageView new]; [self addSubview:_glass]; [self addSubview:_pill]; __weak NXBar *me = self;
    for (NSInteger i = 0; i < 4; i++) { NXButton *b = [[NXButton alloc] initWithFrame:CGRectMake(0, 5, 50, 50)]; b.clipsToBounds = YES; b.accessibilityLabel = _names[i]; b.name = NXWrite(_names[i], 15, YES, CGRectZero, NSTextAlignmentLeft, b, UIColor.whiteColor); b.name.adjustsFontSizeToFitWidth = NO; b.name.alpha = 0; b.tap = ^{ NXBump(); [me choose:i animated:YES]; if (me.picked) me.picked(i); }; [self addSubview:b]; [_tabs addObject:b]; }
    [self addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(slid:)]]; return self;
}
- (CGFloat)wide:(NSInteger)i { return i == _chosen ? ceil(62 + [_names[i] sizeWithAttributes:@{ NSFontAttributeName: NXFont(15, YES) }].width) : 50; }
- (void)place {
    CGFloat all = 8; for (NSInteger i = 0; i < 4; i++) all += [self wide:i] + 2; CGFloat x = (self.bounds.size.width - all) / 2; _glass.frame = CGRectInset(CGRectMake(x, 0, all, 60), -[self edge:NO], -[self edge:NO]); x += 5;
    for (NSInteger i = 0; i < 4; i++) { CGFloat w = [self wide:i]; BOOL on = i == _chosen; NXButton *b = _tabs[i]; CGAffineTransform t = b.transform; b.transform = CGAffineTransformIdentity; b.frame = CGRectMake(x, 5, w, 50); b.transform = t; b.name.frame = CGRectMake(48, 0, MAX(0, w - 56), 50); b.name.alpha = on; if (on) _pill.frame = CGRectInset(b.frame, -[self edge:YES], -[self edge:YES]); x += w + 2; }
}
- (NXPlate)glass { NXPlate p = _day ? (NXPlate){ .radius = 30, .fill = { 3, { 0xffffff, 0xe2e8f0, 0xf6f8fb }, { .98, .95, .98 }, { 0, .52, 1 } }, .topLine = 1, .edge = 0x1e2d4b, .edgeA = .12, .glow = 0x283c64, .glowA = .28, .glowY = 9, .glowB = 20 } : (NXPlate){ .radius = 30, .fill = { 3, { 0x5c6178, 0x242737, 0x363a4e }, { .95, .94, .95 }, { 0, .48, 1 } }, .topLine = .6, .rim = .13, .glow = 0, .glowA = .5, .glowY = 9, .glowB = 20 }; p.size = CGSizeMake(140, 60); return p; }
- (NXPlate)pill { NXPlate p = NXGelPlate(@"sky", YES, YES, 25, _day); p.glowB = 10; p.glowY = 4; p.size = CGSizeMake(120, 50); return p; }
- (CGFloat)edge:(BOOL)pill { return NXPadOf(pill ? self.pill : self.glass); }
- (void)paint {
    BOOL day = NXDay(self); if (_drawn && day == _day) return; _day = day; _drawn = YES; NXPlate g = self.glass, p = self.pill; CGFloat a = NXPadOf(g) + 30, b = NXPadOf(p) + 25; _glass.image = [NXPaint(g) resizableImageWithCapInsets:UIEdgeInsetsMake(0, a, 0, a) resizingMode:UIImageResizingModeStretch]; _pill.image = [NXPaint(p) resizableImageWithCapInsets:UIEdgeInsetsMake(0, b, 0, b) resizingMode:UIImageResizingModeStretch]; [self tint];
}
- (void)tint { UIColor *off = _day ? NXHex(0x4c5361, 1) : NXHex(0xd3d7e2, 1); [_tabs enumerateObjectsUsingBlock:^(NXButton *b, NSUInteger i, __unused BOOL *stop) { [b icon:self->_icons[i] size:26 at:CGPointMake(25 + (i == (NSUInteger)self->_chosen ? 3 : 0), 25) color:i == (NSUInteger)self->_chosen ? UIColor.whiteColor : off]; b.accessibilityTraits = UIAccessibilityTraitButton | (i == (NSUInteger)self->_chosen ? UIAccessibilityTraitSelected : 0); }]; }
- (void)layoutSubviews { [super layoutSubviews]; [self paint]; [self place]; }
- (void)traitCollectionDidChange:(UITraitCollection *)was { [super traitCollectionDidChange:was]; [self setNeedsLayout]; }
- (void)choose:(NSInteger)i animated:(BOOL)a { if (i == _chosen) return; _chosen = i; [self tint]; if (!a) { [self setNeedsLayout]; return; } [UIView animateWithDuration:.46 delay:0 usingSpringWithDamping:.74 initialSpringVelocity:.2 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ [self place]; } completion:nil]; }
- (void)slid:(UIPanGestureRecognizer *)g {      // hold and slide along it
    CGFloat x = [g locationInView:self].x; if (g.state == UIGestureRecognizerStateBegan) _over = _chosen; NSInteger at = 0; CGFloat best = CGFLOAT_MAX; for (NSInteger i = 0; i < 4; i++) { CGFloat d = fabs(_tabs[i].center.x - x); if (d < best) { best = d; at = i; } }
    if (g.state == UIGestureRecognizerStateBegan || g.state == UIGestureRecognizerStateChanged) { if (at != _chosen) { NXBump(); [self choose:at animated:YES]; } } else if (g.state == UIGestureRecognizerStateEnded) { if (_picked && _chosen != _over) _picked(_chosen); } else [self choose:_over animated:YES];
}
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { CGRect r = CGRectInset(_glass.frame, [self edge:NO], [self edge:NO]); return CGRectContainsPoint(r, p) ? [super hitTest:p withEvent:e] : nil; }      // beside it, the page
@end

#pragma mark - What Settings knows

static SEL NXPicked(id spec, const char *var) { Ivar v = class_getInstanceVariable([spec class], var); return v ? *(SEL *)((char *)(__bridge void *)spec + ivar_getOffset(v)) : NULL; }
static id NXRead(id spec) {
    if (!spec) return nil; @try { if (NXCan(spec, @"performGetter")) return NXGet(spec, @"performGetter"); id t = NXGet(spec, @"target"); SEL g = NXPicked(spec, "getter"); return g && [t respondsToSelector:g] ? ((id (*)(id, SEL, id))objc_msgSend)(t, g, spec) : nil; } @catch (NSException *e) { return nil; }
}
static BOOL NXWriteTo(id spec, id v) {
    if (!spec) return NO; @try { id t = NXGet(spec, @"target"); SEL s = NXPicked(spec, "setter"); if (s && [t respondsToSelector:s]) { ((void (*)(id, SEL, id, id))objc_msgSend)(t, s, v, spec); return YES; } SEL p = NSSelectorFromString(@"performSetterWithValue:"); if (![spec respondsToSelector:p]) return NO; ((void (*)(id, SEL, id))objc_msgSend)(spec, p, v); return YES; } @catch (NSException *e) { NXLog(@"set %@: %@", NXGet(spec, @"identifier"), e.reason); return NO; }
}
static void *NXWiFi(void) {      // iOS's own Wi-Fi service, which Settings may use
    static void *m; static dispatch_once_t once; dispatch_once(&once, ^{ void *h = dlopen("/System/Library/PrivateFrameworks/MobileWiFi.framework/MobileWiFi", RTLD_LAZY); void *(*make)(CFAllocatorRef, int) = h ? dlsym(h, "WiFiManagerClientCreate") : NULL; m = make ? make(kCFAllocatorDefault, 0) : NULL; }); return m;
}
static NSArray *NXKnown(void) {      // icon, color, then words found in Apple's own names for the row
    static NSArray *a; return a ?: (a = @[@[@"plane", @"amber", @"airplane"], @[@"wifi", @"sky", @"wifi", @"wi-fi", @"wlan"], @[@"bt", @"sky", @"bluetooth"], @[@"cell", @"green", @"mobile_data", @"cellular", @"mobile data"], @[@"hot", @"green", @"tethering", @"hotspot"], @[@"vpn", @"violet", @"vpn"],
        @[@"note", @"coral", @"notifications"], @[@"vol", @"pink", @"sounds"], @[@"moon", @"violet", @"do_not_disturb", @"focus"], @[@"hour", @"sky", @"screen_time", @"screentime", @"screen time"], @[@"gear", @"teal", @"general"], @[@"sun", @"amber", @"display"], @[@"apps", @"sky", @"home_screen", @"homescreen", @"home screen"], @[@"wall", @"teal", @"wallpaper"],
        @[@"dial", @"green", @"controlcenter", @"control_center", @"control center"], @[@"access", @"sky", @"accessibility"], @[@"ai", @"violet", @"siri"], @[@"face", @"green", @"passcode", @"touchid", @"faceid", @"face id"], @[@"hand", @"sky", @"privacy"], @[@"low", @"green", @"battery"], @[@"wallet", @"amber", @"passbook", @"wallet"], @[@"key", @"violet", @"passwords"], @[@"safe", @"coral", @"emergency", @"sos"], @[@"heart", @"coral", @"exposure"], @[@"hammer", @"teal", @"developer"], @[@"person", @"green", @"family"]]);
}
static BOOL NXIsTweak(id spec, NSDictionary *p) {
    if ([NSStringFromClass(((Class (*)(id, SEL))objc_msgSend)(spec, NSSelectorFromString(@"detailControllerClass"))) hasPrefix:@"PL"]) return YES;
    for (id k in p) { if ([k isKindOfClass:NSString.class] && [k hasPrefix:@"pl_"]) return YES; id v = p[k]; NSString *s = [v isKindOfClass:NSString.class] ? v : [v isKindOfClass:NSBundle.class] ? [v bundlePath] : [v isKindOfClass:NSURL.class] ? [v path] : nil; if (!s || [s hasPrefix:@"/System/"] || [s containsString:@"CoreSimulator"]) continue; if ([s containsString:@"/Library/PreferenceBundles"] || [s containsString:@"/PreferenceLoader/"] || [s containsString:@"/.jbroot"] || [s containsString:@"/var/jb/"]) return YES; } return NO;
}
static UIImage *NXAppPicture(NSString *app) { SEL s = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:"); return app && [UIImage respondsToSelector:s] ? ((UIImage *(*)(id, SEL, id, int, double))objc_msgSend)(UIImage.class, s, app, 0, UIScreen.mainScreen.scale) : nil; }

#pragma mark - Host

static NSString *NXShort(NXItem *i) { if (!i.icon) return i.name; if ([i.icon isEqual:@"heart"]) return [i.name componentsSeparatedByString:@" "].firstObject; for (NSString *cut in @[@" & ", @" and "]) { NSRange r = [i.name rangeOfString:cut]; if (r.location != NSNotFound && r.location > 2) return [i.name substringToIndex:r.location]; } return i.name; }      // "Display & Brightness" is just "Display" under its button
@interface NXHost () @property(nonatomic) NSInteger tab; @end
@implementation NXHost { UIView *_cover; NXGround *_ground; UILabel *_title; NXButton *_me; NSArray<NXPage *> *_pages; NXBar *_bar; NSString *_seen; NSTimer *_timer; NSMutableDictionary<NSString *, NSArray *> *_want; BOOL _sideways, _looking; NSInteger _style; CAGradientLayer *_fade; UIView *_room, *_hint; NXGround *_veil; CAGradientLayer *_melt; double _born; BOOL _dims, _faced; NSMutableDictionary *_last, *_first; }
+ (NXHost *)shared { static NXHost *h; return h ?: (h = [NXHost new]); }
- (instancetype)init { self = [super init]; _want = [NSMutableDictionary dictionary]; _first = [NSMutableDictionary dictionary]; id was = NXPref(@"last"); _last = [was isKindOfClass:NSDictionary.class] ? [was mutableCopy] : [NSMutableDictionary dictionary]; _born = CACurrentMediaTime(); _style = -1; [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(again) name:NX_RELOAD object:nil]; for (NSString *n in @[UIKeyboardWillShowNotification, UIKeyboardWillHideNotification]) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keys:) name:n object:nil]; return self; }
- (UINavigationController *)nav { return _list.navigationController; }
- (void)keys:(NSNotification *)n { BOOL up = [n.name isEqual:UIKeyboardWillShowNotification]; [UIView animateWithDuration:.25 animations:^{ self->_bar.alpha = self->_veil.alpha = up ? 0 : 1; }]; }
- (BOOL)covers { return _cover.superview && !_cover.hidden; }
- (void)attach:(UIViewController *)list {
    if (_list == list && _cover) return; _list = list; UIView *v = list.view; [_cover removeFromSuperview]; [_bar removeFromSuperview]; [_veil removeFromSuperview]; _cover = [[UIView alloc] initWithFrame:v.bounds]; _cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; _ground = [[NXGround alloc] initWithFrame:_cover.bounds]; _ground.autoresizingMask = _cover.autoresizingMask; [_cover addSubview:_ground]; _room = [UIView new]; [_cover addSubview:_room];
    _title = NXWrite(@"Settings", 31, YES, CGRectZero, NSTextAlignmentLeft, _cover, NXInk()); _me = [[NXButton alloc] initWithFrame:CGRectMake(0, 0, 48, 48)]; _me.accessibilityLabel = @"Apple ID"; __weak NXHost *me = self; _me.tap = ^{ if (me.account) [me open:me.account]; }; [_cover addSubview:_me];
    _fade = [CAGradientLayer layer]; _fade.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor]; [v addSubview:_cover];
    _hint = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 260, 90)]; _hint.hidden = YES; { NXButton *g = [[NXButton alloc] initWithFrame:CGRectMake(110, 0, 40, 40)]; g.userInteractionEnabled = NO; [g icon:@"find" size:34 at:CGPointMake(20, 20) color:NXSoft()]; [_hint addSubview:g]; NXWrite(@"Search every page in Settings", 15, NO, CGRectMake(0, 52, 260, 22), NSTextAlignmentCenter, _hint, NXSoft()); } [_cover addSubview:_hint];
    _veil = [NXGround new]; _veil.userInteractionEnabled = NO; _melt = [CAGradientLayer layer]; _melt.colors = @[(id)UIColor.clearColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:.9].CGColor, (id)UIColor.blackColor.CGColor]; _melt.locations = @[@0, @.5, @.8]; _veil.layer.mask = _melt;      // rows melt into the background under the bar
    _bar = [NXBar new]; _bar.picked = ^(NSInteger i) { [me pick:i]; }; _seen = nil; _style = -1; [self again]; NXLog(@"attached to %@ in %@", list, NSStringFromClass(self.nav.class));
}
- (void)again { if (!_list) return; NSInteger s = [NXPref(@"style") integerValue] == 1; if (s != _style || !_pages) { _style = s; for (NXPage *p in _pages) [p removeFromSuperview]; _pages = @[s ? [NXRail new] : [NXTiles new], [[NXShelf alloc] initWithTweaks:NO], [[NXShelf alloc] initWithTweaks:YES], [[NXShelf alloc] initWithEverything]]; for (NXPage *p in _pages) { p.hidden = YES; [_room addSubview:p]; } } _seen = nil; [self refresh]; [self layout]; [self show]; }
- (void)show { [_pages enumerateObjectsUsingBlock:^(NXPage *p, NSUInteger i, __unused BOOL *stop) { p.hidden = (NSInteger)i != self->_tab; }]; _title.text = @[@"Settings", @"Apps", @"Tweaks", @"Search"][_tab]; if (!_looking) [_pages[_tab] shown]; }
- (void)pick:(NSInteger)i {      // a tab was chosen, maybe from deep inside a page
    UINavigationController *n = self.nav; BOOL deep = n.topViewController != _list; if (deep) [n popToRootViewControllerAnimated:YES]; if (i == 3) { _tab = i; if (deep) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 480 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (self->_tab == 3) [self search]; }); else [self search]; return; } if (_looking) [self stopSearch]; BOOL move = i != _tab; _tab = i; [self show];
    if (move && !deep) { UIView *p = _pages[i]; p.transform = CGAffineTransformMakeTranslation(0, 14); p.alpha = 0; [UIView animateWithDuration:.32 delay:0 usingSpringWithDamping:.85 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ p.transform = CGAffineTransformIdentity; p.alpha = 1; } completion:nil]; } if (_tab == 0 && !deep && !move) [_pages[0] shown];
}
// Search is Apple's own, which knows every page: our cover steps aside for it.
- (UISearchController *)finder { return _list.navigationItem.searchController ?: NXGet(_list, @"spotlightSearchController"); }
- (void)search {
    UISearchController *s = self.finder; if (!s) { NXLog(@"no search from Apple here: our own"); [self show]; return; } if (!_looking) _dims = s.obscuresBackgroundDuringPresentation; _looking = YES; s.obscuresBackgroundDuringPresentation = NO; [self cover:NO]; [self layout]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (!self->_looking) return; s.active = YES; [s.searchBar becomeFirstResponder]; });
}
- (void)stopSearch { [self finished]; self.finder.active = NO; [self cover]; }
- (void)finished { _looking = NO; self.finder.obscuresBackgroundDuringPresentation = _dims; }
- (void)searchEnded { if (!_looking) return; [self finished]; if (_list.navigationController.topViewController != _list) return; _tab = 0; [_bar choose:0 animated:YES]; [self cover]; [self show]; }
- (void)cover { [self cover:NO]; }
- (void)cover:(BOOL)a { BOOL side = _list.view.bounds.size.width > _list.view.bounds.size.height; _cover.hidden = side; for (UIView *x in @[_room, _title]) x.hidden = _looking; _me.hidden = _looking || !_account; _hint.hidden = !_looking; BOOL top = side || _looking; if (_list.navigationController.topViewController == _list || !self.nav.topViewController) if (self.nav.navigationBarHidden == top) [self.nav setNavigationBarHidden:!top animated:a]; UITableView *t = NXGet(_list, @"table"); t.accessibilityElementsHidden = !_cover.hidden; }
- (void)appear:(BOOL)a {
    UINavigationController *n = self.nav; if (!n) return; if (_bar.superview != n.view) { [n.view addSubview:_veil]; [n.view addSubview:_bar]; n.additionalSafeAreaInsets = UIEdgeInsetsMake(0, 0, 72, 0); } [self cover:a]; [self layout]; [self refresh]; if (!_looking) { if (_tab == 3 && self.finder) { _tab = 0; [_bar choose:0 animated:YES]; } [self show]; } [_timer invalidate]; __weak NXHost *me = self; _timer = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(__unused NSTimer *t) { [me refresh]; }];
    static dispatch_once_t once; dispatch_once(&once, ^{ NXLog(@"first page up"); for (NSNumber *t in @[@.25, @.6, @1, @2, @2.6]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(t.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [me refresh]; }); });      // Wi-Fi, Bluetooth and the account answer a little later
}
- (void)leave { [_timer invalidate]; _timer = nil; }
- (void)layout {
    UIView *v = _list.view; if (!_cover || !v.window) return; BOOL side = v.bounds.size.width > v.bounds.size.height; if (side != _sideways) { _sideways = side; if (!_looking) [self cover]; }
    if (!_looking) [v bringSubviewToFront:_cover]; CGFloat w = v.bounds.size.width, h = v.bounds.size.height, top = v.window.safeAreaInsets.top, low = v.window.safeAreaInsets.bottom; UIView *nv = self.nav.view; _bar.frame = CGRectMake(0, nv.bounds.size.height - MAX(20, low - 8) - 60, nv.bounds.size.width, 60); _bar.hidden = side || !self.nav.toolbarHidden; UIViewController *up = self.nav.topViewController; CGFloat vw = nv.bounds.size.width, vh = nv.bounds.size.height; CGRect vr = CGRectMake(0, vh - 118, vw, 118); _veil.hidden = _bar.hidden || (up != _list && !NXGet(up, @"table")); if (!CGRectEqualToRect(_veil.frame, vr)) { _veil.frame = _veil.slice = vr; [_veil setNeedsLayout]; [CATransaction begin]; [CATransaction setDisableActions:YES]; _melt.frame = _veil.bounds; [CATransaction commit]; } [nv bringSubviewToFront:_veil]; [nv bringSubviewToFront:_bar]; _hint.center = CGPointMake(w / 2, top + 220);
    _title.frame = CGRectMake(20, top + 2, w - 100, 48); _me.frame = CGRectMake(w - 64, top + 2, 48, 48); CGFloat y = top + 54; _room.frame = CGRectMake(0, y, w, h - y); for (NXPage *p in _pages) p.frame = _room.bounds;
    [CATransaction begin]; [CATransaction setDisableActions:YES]; _fade.frame = _room.bounds; CGFloat all = MAX(1, _room.bounds.size.height); _fade.locations = @[@0, @(10 / all), @(1 - 118 / all), @(1 - 48 / all)]; _room.layer.mask = _fade; [CATransaction commit];
}
- (void)readList {
    NSMutableArray *core = [NSMutableArray array], *apps = [NSMutableArray array], *tweaks = [NSMutableArray array]; NXItem *account = nil; NSArray *known = NXKnown(); NSMutableSet *used = [NSMutableSet set]; BOOL above = YES; NSUInteger row = 0;
    for (id s in NXGet(_list, @"specifiers")) {
        if (NXNum(s, @"cellType", 0) == 0) continue; NSString *name = NXText(NXGet(s, @"name")); NSDictionary *p = NXGet(s, @"properties"); if (![p isKindOfClass:NSDictionary.class]) p = @{}; NSString *face = [NSString stringWithFormat:@"%@", p[@"cellClass"] ?: @"-"]; if (row++ < 4) NXLog(@"row %lu: %@, %@, name %d", (unsigned long)row, NXGet(s, @"identifier"), face, name != nil);
        if (above && !account && (!name || [face containsString:@"Account"] || [face containsString:@"AppleID"])) { account = [NXItem new]; account.spec = s; account.name = name ?: @"Apple ID"; account.ident = NXText(NXGet(s, @"identifier")) ?: @"account"; continue; } if (!name) continue;      // the Apple ID row draws itself and has no name
        NXItem *i = [NXItem new]; i.spec = s; i.name = name; i.ident = NXText(NXGet(s, @"identifier")) ?: name; i.app = NXText(p[@"appIDForLazyIcon"]) ?: NXText(p[@"bundleIdentifier"]); id g = p[@"iconImage"]; i.image = [g isKindOfClass:UIImage.class] ? g : nil;
        NSString *low = i.ident.lowercaseString, *said = name.lowercaseString; if ([low containsString:@"appleaccount"] || [low containsString:@"apple_account"] || [low containsString:@"appleid"]) { if (!account) { account = i; continue; } }
        if (NXIsTweak(s, p)) { i.image = i.image ?: NXAppPicture(i.app); [tweaks addObject:i]; continue; }
        BOOL other = [low containsString:@"."] && ![low hasPrefix:@"com.apple."];      // someone's app may have "vpn" in its name
        for (NSUInteger k = 0; k < known.count && !i.icon && !other; k++) { NSArray *a = known[k]; if ([used containsObject:a[0]]) continue; for (NSUInteger w = 2; w < a.count; w++) if ([low isEqual:a[w]] || [low containsString:a[w]] || [said isEqual:a[w]]) { i.icon = a[0]; i.hue = a[1]; i.order = k; [used addObject:a[0]]; break; } }
        static NSSet *mine; if (!mine) mine = [NSSet setWithArray:[@"store appstore mail contacts calendar notes reminders freeform voicememos phone messages facetime safari news stocks weather translate maps compass measure shortcuts health home homekit music tv photos camera books ibooks podcasts gamecenter fitness itunesu itunesstore watch tips journal magnifier findmy" componentsSeparatedByString:@" "]]; BOOL app = !i.icon && [mine containsObject:[[low stringByReplacingOccurrencesOfString:@"_" withString:@""] stringByReplacingOccurrencesOfString:@"com.apple." withString:@""]];
        if (i.icon && ![i.icon isEqual:@"person"]) above = NO; if (above && !i.icon && !app && (!i.app || [i.app hasPrefix:@"com.apple."])) { i.notice = YES; i.icon = @"bell"; i.hue = @"coral"; i.order = 90 + core.count; }
        if (i.icon) [core addObject:i]; else if (app) [apps addObject:i]; else if (i.app && ![i.app hasPrefix:@"com.apple.graphic-icon"]) [apps addObject:i]; else { i.order = 100 + core.count; [core addObject:i]; }
    }
#ifdef NX_SIM
    if (getenv("NX_SAMPLE")) for (NSUInteger k = 0; k < known.count - 3; k++) { NSArray *a = known[k]; if ([used containsObject:a[0]]) continue; NXItem *i = [NXItem new]; i.name = @{ @"plane": @"Airplane", @"wifi": @"Wi-Fi", @"bt": @"Bluetooth", @"cell": @"Mobile Data", @"hot": @"Personal Hotspot", @"vpn": @"VPN", @"note": @"Notifications", @"vol": @"Sounds & Haptics", @"moon": @"Focus", @"hour": @"Screen Time", @"sun": @"Display & Brightness", @"apps": @"Home Screen", @"wall": @"Wallpaper", @"dial": @"Control Center", @"ai": @"Siri & Search", @"face": @"Face ID & Passcode", @"low": @"Battery", @"wallet": @"Wallet & Apple Pay", @"safe": @"Emergency SOS" }[a[0]] ?: a[2]; i.ident = a[2]; i.icon = a[0]; i.hue = a[1]; i.order = k; [core addObject:i]; }
    if (getenv("NX_SAMPLE")) { NXItem *n = [NXItem new]; n.name = @"Update Payment Information"; n.ident = @"followup"; n.icon = @"bell"; n.hue = @"coral"; n.order = 95; n.notice = YES; [core addObject:n]; NXItem *f = [NXItem new]; f.name = @"Family"; f.ident = @"family"; f.icon = @"person"; f.hue = @"green"; f.order = 25; [core addObject:f]; }
#endif
    [core sortUsingComparator:^NSComparisonResult(NXItem *a, NXItem *b) { return a.order < b.order ? NSOrderedAscending : a.order > b.order ? NSOrderedDescending : NSOrderedSame; }]; _core = core; _apps = apps; _tweaks = tweaks; _account = account;
}
- (void)refresh {
    if (!_list || !_cover) return; NSMutableString *now = [NSMutableString string]; for (id s in NXGet(_list, @"specifiers")) [now appendFormat:@"%@|", NXGet(s, @"identifier") ?: NXGet(s, @"name")];
    if (![now isEqual:_seen]) { _seen = now; [self readList]; NXLog(@"%lu of Apple's, %lu apps, %lu tweaks, account %d", (unsigned long)_core.count, (unsigned long)_apps.count, (unsigned long)_tweaks.count, _account != nil); _faced = NO; _me.hidden = !_account || _looking; NXPlate g = NXGelPlate(@"violet", YES, NO, 24, NXDay(_cover)); g.glowB = 8; g.glowY = 4; NXPut(_me.plate, g, _me.bounds); _me.picture.layer.cornerRadius = 20; _me.picture.clipsToBounds = YES; [_me image:nil size:40 at:CGPointMake(24, 24)]; [_me icon:@"person" size:26 at:CGPointMake(24, 24) color:UIColor.whiteColor]; }
    if (_account && !_faced) [self face]; [self keep];
    for (NXPage *p in _pages) if (!p.hidden || !p.subviews.count) [p fill];
}
- (void)face {      // the round picture Apple's own row already shows
    SEL at = NSSelectorFromString(@"indexPathForSpecifier:"); UITableView *t = NXGet(_list, @"table"); NSIndexPath *p = [_list respondsToSelector:at] ? ((id (*)(id, SEL, id))objc_msgSend)(_list, at, _account.spec) : nil; UITableViewCell *c = p ? [t cellForRowAtIndexPath:p] : nil; if (!c) return; NSMutableArray<UIView *> *go = [NSMutableArray arrayWithObject:c.contentView]; UIImageView *best = nil;
    while (go.count) { UIView *v = go.firstObject; [go removeObjectAtIndex:0]; [go addObjectsFromArray:v.subviews]; if ([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image && v.bounds.size.width >= 36 && fabs(v.bounds.size.width - v.bounds.size.height) < 2 && v.bounds.size.width > best.bounds.size.width) best = (UIImageView *)v; }
    if (!best || best.image.isSymbolImage || best.image.renderingMode == UIImageRenderingModeAlwaysTemplate) return; _faced = YES;      // not the empty head shown before a picture is there
    [_me image:best.image size:40 at:CGPointMake(24, 24)]; [_me.picture setNeedsDisplay]; [_me icon:@"person" size:26 at:CGPointMake(24, 24) color:UIColor.clearColor];
}
// iOS takes a second or two to say how Wi-Fi and Bluetooth are: until then, what they were last time.
- (BOOL)early { return CACurrentMediaTime() - _born < 3.5; }
- (void)keep { if (self.early || !_core.count) return; NSMutableDictionary *now = [NSMutableDictionary dictionary]; now[@"bt"] = [self state:@"bt"]; now[@"wifi"] = [self value:[self item:@"wifi"]]; if ([now isEqual:_last]) return; _last = now; NXSetPref(@"last", now); }
- (NXItem *)item:(NSString *)icon { for (NXItem *i in _core) if ([i.icon isEqual:icon]) return i; return nil; }
- (NSString *)value:(NXItem *)i { id v = NXRead(i.spec); NSString *s = [v isKindOfClass:NSString.class] ? NXText(v) : nil; if (!self.early || ![i.icon isEqual:@"wifi"]) return s; if (!_first[@"wifi"]) _first[@"wifi"] = s ?: @""; return [s ?: @"" isEqual:_first[@"wifi"]] ? NXText(_last[@"wifi"]) : s; }
- (NSNumber *)state:(NSString *)k {
    NSArray *w = _want[k]; if (w && [w[1] doubleValue] > CACurrentMediaTime()) return w[0];
#ifdef NX_SIM
    if (getenv("NX_SAMPLE")) return w ? w[0] : @([@[@"wifi", @"bt", @"cell"] containsObject:k]);
#endif
    if ([k isEqual:@"plane"]) { id v = NXRead([self item:k].spec); return [v isKindOfClass:NSNumber.class] ? v : @(NXYes(NSClassFromString(@"PSUIPrefsListController"), @"airplaneMode")); }
    if ([k isEqual:@"wifi"]) { static BOOL (*get)(void *); if (!get) get = dlsym(RTLD_DEFAULT, "WiFiManagerClientGetPower"); void *m = NXWiFi(); return @(m && get ? get(m) : NO); }
    if ([k isEqual:@"bt"]) { static dispatch_once_t once; dispatch_once(&once, ^{ dlopen("/System/Library/PrivateFrameworks/BluetoothManager.framework/BluetoothManager", RTLD_LAZY); }); id b = NXGet(NSClassFromString(@"BluetoothManager"), @"sharedInstance"); BOOL on = NXYes(b, @"powered") || NXYes(b, @"enabled"); return !on && self.early && !NXYes(b, @"available") && [_last[@"bt"] isKindOfClass:NSNumber.class] ? _last[@"bt"] : @(on); } if ([k isEqual:@"cell"]) { static Boolean (*get)(void); if (!get) get = dlsym(RTLD_DEFAULT, "CTCellularDataPlanGetIsEnabled"); return @(get ? get() : NO); }
    NSString *v = [self value:[self item:k]].lowercaseString; if ([k isEqual:@"vpn"]) { id b = NXRead([self item:k].spec); if ([b isKindOfClass:NSNumber.class]) return b; return @([v isEqual:@"connected"]); } return @([v isEqual:@"on"] || [v containsString:@"connection"]);
}
- (void)flip:(NSString *)k {
    BOOL on = ![self state:k].boolValue; _want[k] = @[@(on), @(CACurrentMediaTime() + 2.5)]; NXBump(); BOOL ok = NO;
    if ([k isEqual:@"plane"]) { ok = NXWriteTo([self item:k].spec, @(on)); if (!ok) ok = NXTell(NSClassFromString(@"PSUIPrefsListController"), @"setAirplaneMode:", on); }
    else if ([k isEqual:@"wifi"]) { void (*set)(void *, BOOL) = dlsym(RTLD_DEFAULT, "WiFiManagerClientSetPower"); void *m = NXWiFi(); if (m && set) { set(m, on); ok = YES; } }
    else if ([k isEqual:@"bt"]) { id b = NXGet(NSClassFromString(@"BluetoothManager"), @"sharedInstance"); BOOL p = NXTell(b, @"setPowered:", on), e = NXTell(b, @"setEnabled:", on); ok = p || e; } else if ([k isEqual:@"cell"]) { void (*set)(Boolean) = dlsym(RTLD_DEFAULT, "CTCellularDataPlanSetIsEnabled"); if (set) { set(on); ok = YES; } }
    NXLog(@"%@: asked for %d, %@", k, on, ok ? @"sent" : @"no way on this iOS"); if (!ok) [_want removeObjectForKey:k]; [self refresh]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2700 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self refresh]; NXLog(@"%@: now %@", k, [self state:k]); });
}
- (void)storage:(NXItem *)gear {      // straight to iPhone Storage, or through General where iOS won't jump
    NXBump(); Class k = NSClassFromString(@"LSApplicationWorkspace"); SEL go = NSSelectorFromString(@"openSensitiveURL:withOptions:"); id w = NXGet(k, @"defaultWorkspace"); BOOL ok = [w respondsToSelector:go] && ((BOOL (*)(id, SEL, id, id))objc_msgSend)(w, go, [NSURL URLWithString:@"prefs:root=General&path=STORAGE_MGMT"], nil); NXLog(@"iPhone Storage: jump %d", ok); __weak NXHost *me = self;
    void (^walk)(void) = ^{ NXHost *h = me; UINavigationController *n = h.nav; if (!h || n.topViewController != h.list || !gear) return; [h open:gear]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 520 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ UIViewController *top = n.topViewController; while ([top isKindOfClass:UINavigationController.class]) top = ((UINavigationController *)top).topViewController; if (top == me.list || !NXCan(top, @"specifiers")) return;
        for (id s in NXGet(top, @"specifiers")) { if (![NXGet(s, @"identifier") isEqual:@"STORAGE_MGMT"]) continue; SEL at = NSSelectorFromString(@"indexPathForSpecifier:"); UITableView *t = NXGet(top, @"table"); NSIndexPath *p = [top respondsToSelector:at] ? ((id (*)(id, SEL, id))objc_msgSend)(top, at, s) : nil; if (p && t) @try { [(id<UITableViewDelegate>)top tableView:t didSelectRowAtIndexPath:p]; } @catch (NSException *e) { NXLog(@"storage: %@", e.reason); } return; } NXLog(@"no storage row in %@", top.class); }); };
    if (ok) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 900 * NSEC_PER_MSEC), dispatch_get_main_queue(), walk); else walk();
}
- (void)open:(NXItem *)i {      // exactly what tapping Apple's row does
    if (!i.spec) return; UITableView *t = NXGet(_list, @"table"); SEL at = NSSelectorFromString(@"indexPathForSpecifier:"); NSIndexPath *p = [_list respondsToSelector:at] ? ((id (*)(id, SEL, id))objc_msgSend)(_list, at, i.spec) : nil; if (!p || p.section >= t.numberOfSections || p.row >= [t numberOfRowsInSection:p.section]) { NXLog(@"%@: its row is gone", i.ident); _seen = nil; [self refresh]; return; }
    NXBump(); @try { [t scrollToRowAtIndexPath:p atScrollPosition:UITableViewScrollPositionMiddle animated:NO]; [t layoutIfNeeded]; NXLog(@"open %@", i.ident); [(id<UITableViewDelegate>)_list tableView:t didSelectRowAtIndexPath:p]; } @catch (NSException *e) { NXLog(@"open %@: %@", i.ident, e.reason); }
}
@end

#pragma mark - A. Tiles

@implementation NXPage
- (void)fill {} - (void)shown { [self fill]; }
- (void)traitCollectionDidChange:(UITraitCollection *)was { [super traitCollectionDidChange:was]; [self fill]; }
@end
@implementation NXTiles { UIScrollView *_page; NSMutableDictionary<NSString *, NXButton *> *_keys; NSString *_drawn; UILabel *_power, *_free, *_charge; UIImageView *_disk; CAShapeLayer *_ring; double _used; }
- (void)layoutSubviews { [super layoutSubviews]; [self fill]; }
- (void)fill {
    CGFloat w = self.bounds.size.width; if (w < 200) return; NXHost *h = NXHost.shared; BOOL day = NXDay(self); NSMutableString *now = [NSMutableString stringWithFormat:@"%.0f %d ", w, day]; for (NXItem *i in h.core) [now appendFormat:@"%@%p,", i.ident, i.image]; if (![now isEqual:_drawn]) { _drawn = now; [self build:w day:day]; } [self live:day];
}
- (void)build:(CGFloat)w day:(BOOL)day {
    NXHost *h = NXHost.shared; CGPoint was = _page.contentOffset; [_page removeFromSuperview]; _page = [[NXScroll alloc] initWithFrame:self.bounds]; _page.autoresizingMask = UIViewAutoresizingFlexibleHeight | UIViewAutoresizingFlexibleWidth; _page.showsVerticalScrollIndicator = NO; _page.alwaysBounceVertical = YES; _page.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever; [self addSubview:_page]; _keys = [NSMutableDictionary dictionary]; CGFloat y = 12, full = w - 32;
    NSMutableArray<NXItem *> *wide = [NSMutableArray array], *small = [NSMutableArray array], *rest = [NSMutableArray array]; for (NXItem *i in h.core) { if (i.notice) { NXButton *b = [[NXButton alloc] initWithFrame:CGRectMake(16, y, full, 58)]; NXPut(b.plate, NXPanel(29, day), b.bounds); [b icon:@"bell" size:24 at:CGPointMake(33, 29) color:NXHex(day ? 0xc9352b : 0xff8a7d, 1)]; b.name = NXWrite(i.name, 15.5, YES, CGRectMake(58, 18, full - 100, 22), NSTextAlignmentLeft, b, NXInk()); CAShapeLayer *v = [CAShapeLayer layer]; UIBezierPath *c = [UIBezierPath bezierPath]; [c moveToPoint:CGPointMake(full - 29, 23)]; [c addLineToPoint:CGPointMake(full - 23, 29)]; [c addLineToPoint:CGPointMake(full - 29, 35)]; v.path = c.CGPath; v.fillColor = nil; v.lineWidth = 2; v.lineCap = kCALineCapRound; v.lineJoin = kCALineJoinRound; v.strokeColor = NXHex(day ? 0x4c5361 : 0xd3d7e2, .8).CGColor; [b.layer addSublayer:v]; b.accessibilityLabel = i.name; b.tap = ^{ [h open:i]; }; [_page addSubview:b]; y += 72; } else if ([@[@"wifi", @"bt"] containsObject:i.icon ?: @""]) [wide addObject:i]; else if ([@[@"plane", @"cell", @"hot", @"vpn"] containsObject:i.icon ?: @""]) [small addObject:i]; else if (![i.icon isEqual:@"low"]) [rest addObject:i]; }
    if (wide.count || small.count) {
        CGFloat tall = 11 + (wide.count ? 66 + 9 : 0) + (small.count ? 68 + 9 : 0) + 2; NXSheet(CGRectMake(16, y, full, tall), 34, _page, day); CGFloat a = y + 11, in = full - 22;
        if (wide.count) { CGFloat k = (in - 9 * (wide.count - 1)) / wide.count; for (NSUInteger n = 0; n < wide.count; n++) [self tile:wide[n] at:CGRectMake(27 + (k + 9) * n, a, k, 66) wide:YES]; a += 75; }
        if (small.count) { CGFloat k = (in - 9 * (small.count - 1)) / small.count; for (NSUInteger n = 0; n < small.count; n++) [self tile:small[n] at:CGRectMake(27 + (k + 9) * n, a, k, 68) wide:NO]; } y += tall + 14;
    }
    NXItem *low = [h item:@"low"], *gear = [h item:@"gear"]; CGFloat half = low ? (full - 12) / 2 : full;
    if (low) { NXButton *b = [[NXButton alloc] initWithFrame:CGRectMake(16, y, half, 104)]; NXPut(b.plate, NXPanel(32, day), b.bounds); b.accessibilityLabel = low.name; b.tap = ^{ [h open:low]; }; [_page addSubview:b]; CAShapeLayer *back = [CAShapeLayer layer]; _ring = [CAShapeLayer layer]; UIBezierPath *c = [UIBezierPath bezierPathWithArcCenter:CGPointMake(48, 52) radius:28 startAngle:-M_PI_2 endAngle:M_PI * 1.5 clockwise:YES]; for (CAShapeLayer *l in @[back, _ring]) { l.path = c.CGPath; l.fillColor = nil; l.lineWidth = 9; l.lineCap = kCALineCapRound; [b.layer addSublayer:l]; } back.strokeColor = (day ? NXHex(0x1e2d4b, .12) : NXHex(0xffffff, .13)).CGColor; _ring.strokeColor = NXHex(day ? 0x13984f : 0x3fcf7d, 1).CGColor; _power = NXWrite(@"", 16, YES, CGRectMake(26, 40, 44, 24), NSTextAlignmentCenter, b, NXInk()); NXWrite(low.name, 16, YES, CGRectMake(92, 31, half - 102, 21), NSTextAlignmentLeft, b, NXInk()); _charge = NXWrite(@"", 13, NO, CGRectMake(92, 53, half - 102, 18), NSTextAlignmentLeft, b, NXSoft()); }
    else { _ring = nil; _power = _charge = nil; }
    { NXButton *b = [[NXButton alloc] initWithFrame:CGRectMake(low ? 16 + half + 12 : 16, y, half, 104)]; NXPut(b.plate, NXPanel(32, day), b.bounds); b.accessibilityLabel = @"Storage"; b.tap = ^{ [h storage:gear]; }; [_page addSubview:b]; NXWrite(@"Storage", 16, YES, CGRectMake(16, 16, half - 32, 21), NSTextAlignmentLeft, b, NXInk()); _free = NXWrite(@"", 13, NO, CGRectMake(16, 38, half - 32, 18), NSTextAlignmentLeft, b, NXSoft()); UIImageView *t = [UIImageView new]; CGRect r = CGRectMake(16, 67, half - 32, 18); NXPut(t, day ? (NXPlate){ .radius = 9, .fill = { 2, { 0xc9d2de, 0xe4e9f0 }, { 1, 1 }, { 0, 1 } }, .sink = .12 } : (NXPlate){ .radius = 9, .fill = { 2, { 0, 0 }, { .4, .28 }, { 0, 1 } }, .sink = .4, .rim = .12 }, r); [b addSubview:t]; _disk = [UIImageView new]; [b addSubview:_disk]; _disk.tag = lround(half - 32); [self measure]; }
    y += 118; CGFloat col = full / 4; for (NSUInteger n = 0; n < rest.count; n++) { NXItem *i = rest[n]; NXButton *b = [[NXButton alloc] initWithFrame:CGRectMake(16 + col * (n % 4), y + 95 * (n / 4), col, 85)]; NXPlate g = NXGelPlate(i.icon ? i.hue : nil, i.icon != nil, NO, 30, day); g.glowB = i.icon ? 12 : 9; g.glowA = i.icon ? .42 : .2; NXPut(b.plate, g, CGRectMake(col / 2 - 30, 0, 60, 60)); if (i.icon) [b icon:i.icon size:29 at:CGPointMake(col / 2, 30) color:UIColor.whiteColor]; else if (i.image) [b image:i.image size:32 at:CGPointMake(col / 2, 30)]; else [b icon:@"dot" size:27 at:CGPointMake(col / 2, 30) color:NXInk()]; b.name = NXWrite(NXShort(i), 12.5, NO, CGRectMake(3, 66, col - 6, 16), NSTextAlignmentCenter, b, NXInk()); b.accessibilityLabel = i.name; b.tap = ^{ [h open:i]; }; [_page addSubview:b]; }
    y += 95 * ((rest.count + 3) / 4); _page.contentSize = CGSizeMake(w, y + 116); _page.contentOffset = CGPointMake(0, MIN(was.y, MAX(0, _page.contentSize.height - _page.bounds.size.height)));
}
- (void)tile:(NXItem *)i at:(CGRect)r wide:(BOOL)wide {
    NXHost *h = NXHost.shared; NXButton *b = [[NXButton alloc] initWithFrame:r]; NSString *k = i.icon; BOOL can = [@[@"wifi", @"bt", @"plane", @"cell"] containsObject:k]; b.accessibilityLabel = i.name; b.tap = ^{ if (can) [h flip:k]; else [h open:i]; }; if (![k isEqual:@"plane"]) b.more = ^{ [h open:i]; }; [_page addSubview:b]; _keys[k] = b;
    if (!wide) { b.name = NXWrite([k isEqual:@"cell"] ? @"Data" : [k isEqual:@"hot"] ? @"Hotspot" : [k isEqual:@"plane"] ? @"Airplane" : i.name, 11.5, YES, CGRectMake(3, 45, r.size.width - 6, 15), NSTextAlignmentCenter, b, NXInk()); return; }
    b.name = NXWrite(i.name, 15, YES, CGRectMake(50, 15, r.size.width - 79, 19), NSTextAlignmentLeft, b, NXInk()); b.sub = NXWrite(@"", 12, NO, CGRectMake(50, 34, r.size.width - 79, 16), NSTextAlignmentLeft, b, NXInk()); b.sub.minimumScaleFactor = .85;
    NXButton *go = [[NXButton alloc] initWithFrame:CGRectMake(r.size.width - 42, 0, 42, 66)]; go.accessibilityLabel = [@"Open " stringByAppendingString:i.name]; go.tap = ^{ [h open:i]; }; go.more = go.tap; go.tag = 9; [b addSubview:go];
}
- (void)live:(BOOL)day {
    NXHost *h = NXHost.shared; NSDictionary *hue = @{ @"wifi": @"sky", @"bt": @"sky", @"plane": @"amber", @"cell": @"green", @"hot": @"green", @"vpn": @"violet" };
    for (NSString *k in _keys) {
        NXButton *b = _keys[k]; BOOL on = [h state:k].boolValue, wide = b.sub != nil; NSString *say = wide ? ([h value:[h item:k]] ?: on ? @"On" : @"Off") : nil; if (wide && !on) say = @"Off"; if (b.tag != 1 + on) { if (b.tag && b.window) { CATransition *t = [CATransition animation]; t.duration = .24; [b.plate.layer addAnimation:t forKey:nil]; } b.tag = 1 + on; NXPlate g = NXGelPlate(hue[k], on, wide || on, 26, day); g.glowB = 10; g.glowY = 4; g.glowA *= .7; NXPut(b.plate, g, b.bounds); UIColor *c = on ? UIColor.whiteColor : NXInk(); b.name.textColor = b.sub.textColor = c; if (wide) { [b icon:k size:28 at:CGPointMake(29, 33) color:c]; [(NXButton *)[b viewWithTag:9] icon:@"chev" size:17 at:CGPointMake(22, 33) color:c]; } else [b icon:k size:26 at:CGPointMake(b.bounds.size.width / 2, 27) color:c]; }
        if (wide && ![b.sub.text isEqual:say]) b.sub.text = say; b.accessibilityValue = on ? @"On" : @"Off";
    }
    if (_ring) { UIDevice *d = UIDevice.currentDevice; d.batteryMonitoringEnabled = YES; float v = d.batteryLevel; if (v < 0) v = .88; _ring.strokeEnd = v; _power.text = [NSString stringWithFormat:@"%.0f", v * 100]; _charge.text = d.batteryState == UIDeviceBatteryStateCharging ? @"Charging" : d.batteryState == UIDeviceBatteryStateFull ? @"Full" : @"Not charging"; }
}
- (void)measure {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ NSDictionary *v = [[NSURL fileURLWithPath:@"/private/var"] resourceValuesForKeys:@[NSURLVolumeTotalCapacityKey, NSURLVolumeAvailableCapacityForImportantUsageKey, NSURLVolumeAvailableCapacityKey] error:nil]; double all = [v[NSURLVolumeTotalCapacityKey] doubleValue], left = MAX([v[NSURLVolumeAvailableCapacityForImportantUsageKey] doubleValue], [v[NSURLVolumeAvailableCapacityKey] doubleValue]); dispatch_async(dispatch_get_main_queue(), ^{ if (all < 1) return; self->_used = 1 - left / all; self->_free.text = [NSString stringWithFormat:@"%.0f GB free of %.0f", left / 1e9, all / 1e9]; NXPlate g = NXGelPlate(self->_used > .9 ? @"coral" : @"sky", YES, YES, 9, NXDay(self)); g.glowA = 0; NXPut(self->_disk, g, CGRectMake(16, 67, MAX(18, self->_disk.tag * self->_used), 18)); }); });
}
- (void)shown { [self fill]; if (_free) [self measure]; }
@end

#pragma mark - C. Side rail

@implementation NXRail { UIImageView *_glass, *_pill; UIScrollView *_rail; NSMutableArray<NXButton *> *_marks; NSArray<NXItem *> *_items; NSString *_drawn, *_open; UILabel *_name; UIView *_pane; UIViewController *_page; BOOL _busy, _waiting; }
- (void)layoutSubviews { [super layoutSubviews]; [self fill]; if (_pane) [self settle]; }
- (void)fill {
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height; if (w < 200 || h < 300) return; NXHost *host = NXHost.shared; BOOL day = NXDay(self); NSMutableString *now = [NSMutableString stringWithFormat:@"%.0f %.0f %d ", w, h, day]; for (NXItem *i in host.core) [now appendFormat:@"%@,", i.ident]; if ([now isEqual:_drawn]) { [self plane:day]; return; } _drawn = now;
    if (!_pane) { _pane = [UIView new]; _pane.clipsToBounds = YES; _name = NXWrite(@"", 21, YES, CGRectZero, NSTextAlignmentLeft, self, NXInk()); [self addSubview:_pane]; _glass = [UIImageView new]; [self addSubview:_glass]; _rail = [NXScroll new]; _rail.showsVerticalScrollIndicator = NO; _rail.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever; _rail.clipsToBounds = YES; _rail.layer.cornerRadius = 35; [self addSubview:_rail]; _pill = [UIImageView new]; }
    CGFloat tall = h - 12 - 112; NXPlate g = day ? (NXPlate){ .radius = 35, .fill = { 3, { 0xffffff, 0xe8edf4, 0xf8fafc }, { .98, .95, .98 }, { 0, .5, 1 } }, .topLine = 1, .edge = 0x1e2d4b, .edgeA = .12, .glow = 0x283c64, .glowA = .2, .glowY = 8, .glowB = 18 } : (NXPlate){ .radius = 35, .fill = { 3, { 0x5c6178, 0x2a2d40, 0x363a4e }, { .9, .88, .9 }, { 0, .3, 1 } }, .topLine = .6, .rim = .13, .glow = 0, .glowA = .4, .glowY = 8, .glowB = 18 }; NXPut(_glass, g, CGRectMake(16, 12, 70, tall)); _rail.frame = CGRectMake(16, 12, 70, tall);
    for (UIView *v in _rail.subviews.copy) [v removeFromSuperview]; [_rail addSubview:_pill]; _marks = [NSMutableArray array]; NSMutableArray *use = [NSMutableArray array]; for (NXItem *i in host.core) [use addObject:i]; _items = use; CGFloat y = 8; __weak NXRail *me = self;
    for (NXItem *i in use) { NXButton *b = [[NXButton alloc] initWithFrame:CGRectMake(8, y, 54, 54)]; b.accessibilityLabel = i.name; if (i.icon) [b icon:i.icon size:26 at:CGPointMake(27, 27) color:day ? NXHex(0x4c5361, 1) : NXHex(0xd3d7e2, 1)]; else if (i.image) [b image:i.image size:28 at:CGPointMake(27, 27)]; else [b icon:@"dot" size:25 at:CGPointMake(27, 27) color:NXSoft()]; b.tap = ^{ if ([i.icon isEqual:@"plane"]) [NXHost.shared flip:@"plane"]; else [me go:i animated:YES]; }; [_rail addSubview:b]; [_marks addObject:b]; y += 58; }
    _rail.contentSize = CGSizeMake(70, y + 4); _name.frame = CGRectMake(104, 14, w - 120, 28); [self settle]; [self mark:NO]; [self plane:day]; [self begin];
}
- (void)plane:(BOOL)day { NSUInteger n = [_items indexOfObjectPassingTest:^BOOL(NXItem *i, __unused NSUInteger x, __unused BOOL *s) { return [i.icon isEqual:@"plane"]; }]; if (n == NSNotFound) return; BOOL on = [NXHost.shared state:@"plane"].boolValue; NXButton *b = _marks[n]; if (b.tag == 1 + on) return; b.tag = 1 + on; if (on) { NXPlate g = NXGelPlate(@"amber", YES, NO, 27, day); g.glowB = 8; NXPut(b.plate, g, b.bounds); } else b.plate.image = nil; [b icon:@"plane" size:26 at:CGPointMake(27, 27) color:on ? UIColor.whiteColor : day ? NXHex(0x4c5361, 1) : NXHex(0xd3d7e2, 1)]; }
- (void)mark:(BOOL)animated {
    BOOL day = NXDay(self); UIColor *off = day ? NXHex(0x4c5361, 1) : NXHex(0xd3d7e2, 1); [_items enumerateObjectsUsingBlock:^(NXItem *i, NSUInteger n, __unused BOOL *s) { NXButton *b = self->_marks[n]; BOOL on = [i.ident isEqual:self->_open]; if ([i.icon isEqual:@"plane"]) return; if (i.icon) [b icon:i.icon size:26 at:CGPointMake(27, 27) color:on ? UIColor.whiteColor : off]; if (!on) return; NXPlate g = NXGelPlate(i.hue ?: @"sky", YES, NO, 27, day); g.glowB = 10; g.glowA = .4; BOOL was = self->_pill.image != nil; CGPoint from = self->_pill.center; NXPut(self->_pill, g, b.frame); if (!animated || !was) return; CGPoint to = self->_pill.center; self->_pill.center = from; [UIView animateWithDuration:.46 delay:0 usingSpringWithDamping:.74 initialSpringVelocity:.2 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_pill.center = to; } completion:nil]; [self->_rail scrollRectToVisible:CGRectInset(b.frame, 0, -40) animated:YES]; }];
}
// Settings opens the page in its usual way; the rail only catches it and shows it beside the icons.
- (void)go:(NXItem *)i animated:(BOOL)a {
    if (_busy) return; if ([_open isEqual:i.ident] && _page) { if ([_page isKindOfClass:UINavigationController.class]) { [(UINavigationController *)_page popToRootViewControllerAnimated:YES]; return; } UITableView *t = NXGet(_page, @"table"); [t setContentOffset:CGPointMake(0, -t.adjustedContentInset.top) animated:YES]; return; } NSString *before = _open; _open = i.ident; _name.text = i.name; [self mark:a]; NXHost *h = NXHost.shared; __weak NXRail *me = self; __block BOOL got = NO; _busy = YES;
    h.catcher = ^BOOL(UIViewController *vc) { got = YES; [me hold:vc]; return YES; }; [h open:i];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (got ? 0 : 900) * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ NXRail *s = me; h.catcher = nil; if (!s) return; s->_busy = NO; if (!got) { NXLog(@"%@: no page came", i.ident); if (i.spec) { s->_open = before; [s mark:YES]; } } });
}
- (void)hold:(UIViewController *)vc {
    UIViewController *list = NXHost.shared.list, *old = _page; if (vc.parentViewController) { NXLog(@"%@ already has a home", vc); return; } _page = vc; if ([vc isKindOfClass:UINavigationController.class]) ((UINavigationController *)vc).topViewController.view.backgroundColor = UIColor.clearColor; vc.viewRespectsSystemMinimumLayoutMargins = NO; [old willMoveToParentViewController:nil]; [old.view removeFromSuperview]; [old removeFromParentViewController]; vc.additionalSafeAreaInsets = UIEdgeInsetsMake(0, 0, 40, 0);
    [list addChildViewController:vc]; [self settle]; vc.view.frame = _pane.bounds; vc.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; vc.view.backgroundColor = UIColor.clearColor; [_pane addSubview:vc.view]; [vc didMoveToParentViewController:list]; vc.view.alpha = 0; vc.view.transform = CGAffineTransformMakeTranslation(18, 0); [UIView animateWithDuration:.32 delay:0 usingSpringWithDamping:.88 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ vc.view.alpha = 1; vc.view.transform = CGAffineTransformIdentity; } completion:nil]; NSString *t = NXText(vc.navigationItem.title) ?: NXText(vc.title); if (t) _name.text = t; NXLog(@"beside the icons: %@", NSStringFromClass(vc.class));
}
- (void)settle { CGFloat w = self.bounds.size.width, h = self.bounds.size.height; BOOL own = [_page isKindOfClass:UINavigationController.class]; _name.hidden = own; _pane.frame = CGRectMake(94, own ? 4 : 48, w - 94 - 3, h - (own ? 4 : 48)); _page.view.frame = _pane.bounds; }
- (void)shown { [self fill]; [self begin]; }
- (void)begin { if (_page || _busy || _waiting || !_items.count) return; _waiting = YES; NXHost *h = NXHost.shared; NXItem *first = [h item:@"sun"].spec ? [h item:@"sun"] : [h item:@"gear"]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 650 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ self->_waiting = NO; UIViewController *l = NXHost.shared.list; if (first && !self->_page && !self->_busy && self.window && !self.hidden && l.navigationController.topViewController == l) [self go:first animated:NO]; }); }      // a link into Settings goes first
@end

#pragma mark - Apps and Tweaks

static NSString *NXRoot(void) { Dl_info i; NSString *p = nil; if (dladdr((void *)NXRoot, &i) && i.dli_fname) p = @(i.dli_fname); NSRange r = [p rangeOfString:@"/Library/MobileSubstrate"]; if (r.location == NSNotFound) r = [p rangeOfString:@"/usr/lib/TweakInject"]; return r.location == NSNotFound ? @"" : [p substringToIndex:r.location]; }
static void NXRun(NSString *tool, NSArray *with) {
    extern char **environ; NSString *path = [NXRoot() stringByAppendingString:tool]; if (![NSFileManager.defaultManager fileExistsAtPath:path]) { NXLog(@"no %@", path); return; } char *argv[8] = { (char *)path.UTF8String }; int n = 1; for (NSString *a in with) argv[n++] = (char *)a.UTF8String; pid_t p; int e = posix_spawn(&p, path.UTF8String, NULL, NULL, argv, environ); NXLog(@"run %@: %d", tool, e);
}
static void NXRespring(void) {
    dlopen("/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices", RTLD_LAZY); dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_LAZY); id s = NXGet(NSClassFromString(@"FBSSystemService"), @"sharedService"); Class k = NSClassFromString(@"SBSRelaunchAction"); SEL make = NSSelectorFromString(@"actionWithReason:options:targetURL:"), send = NSSelectorFromString(@"sendActions:withResult:");
    if ([k respondsToSelector:make] && [s respondsToSelector:send]) { id a = ((id (*)(id, SEL, id, NSUInteger, id))objc_msgSend)(k, make, @"RestartRenderServer", 4, [NSURL URLWithString:@"prefs:root"]); NXLog(@"respring"); ((void (*)(id, SEL, id, id))objc_msgSend)(s, send, [NSSet setWithObject:a], nil); } else NXRun(@"/usr/bin/sbreload", @[]);
}
@interface NXShelf () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate> @end
@implementation NXShelf { BOOL _tweaks, _all; UITableView *_table; UITextField *_field; NSArray<NXItem *> *_rows; NSString *_drawn, *_armed; NSMutableArray<NXButton *> *_tools; NSMutableDictionary *_pictures; }
- (instancetype)initWithEverything { self = [self initWithTweaks:NO]; _all = YES; return self; }
- (instancetype)initWithTweaks:(BOOL)t { self = [super initWithFrame:CGRectZero]; _tweaks = t; _pictures = [NSMutableDictionary dictionary]; return self; }
- (void)layoutSubviews { [super layoutSubviews]; [self fill]; }
- (void)fill {
    CGFloat w = self.bounds.size.width; if (w < 200) return; if (!_table) { _table = [[NXList alloc] initWithFrame:self.bounds style:UITableViewStyleInsetGrouped]; _table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; _table.dataSource = self; _table.delegate = self; _table.rowHeight = _tweaks ? 60 : 56; _table.showsVerticalScrollIndicator = NO; _table.contentInset = UIEdgeInsetsMake(0, 0, 44, 0); _table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag; [self addSubview:_table]; }
    BOOL day = NXDay(self); NXHost *host = NXHost.shared; NSArray *all = _all ? [[host.core arrayByAddingObjectsFromArray:host.apps] arrayByAddingObjectsFromArray:host.tweaks] : _tweaks ? host.tweaks : host.apps; NSString *q = [_field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]; NSMutableString *now = [NSMutableString stringWithFormat:@"%.0f %d %@ ", w, day, q]; for (NXItem *i in all) [now appendString:i.ident]; if ([now isEqual:_drawn]) return; BOOL head = ![_drawn hasPrefix:[NSString stringWithFormat:@"%.0f %d", w, day]]; _drawn = now; if (head) [self head:w day:day];
    if (q.length) { NSMutableArray *a = [NSMutableArray array]; for (NXItem *i in all) if ([i.name localizedCaseInsensitiveContainsString:q]) [a addObject:i]; all = a; } _rows = [all sortedArrayUsingComparator:^NSComparisonResult(NXItem *a, NXItem *b) { return [a.name localizedCaseInsensitiveCompare:b.name]; }]; [_table reloadData];
}
- (void)head:(CGFloat)w day:(BOOL)day {
    NSString *q = _field.text; UIView *h = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, _tweaks ? 124 : 76)]; if (!_tweaks) { UIImageView *p = NXSheet(CGRectMake(16, 12, w - 32, 54), 27, h, day); p.userInteractionEnabled = NO; NXButton *g = [[NXButton alloc] initWithFrame:CGRectMake(26, 12, 40, 54)]; g.userInteractionEnabled = NO; [g icon:@"find" size:22 at:CGPointMake(20, 27) color:NXSoft()]; [h addSubview:g]; _field = [[UITextField alloc] initWithFrame:CGRectMake(68, 12, w - 100, 54)]; _field.font = NXFont(17, NO); _field.textColor = NXInk(); _field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:_all ? @"Search Settings" : @"Search apps" attributes:@{ NSForegroundColorAttributeName: NXSoft() }]; _field.clearButtonMode = UITextFieldViewModeWhileEditing; _field.autocorrectionType = UITextAutocorrectionTypeNo; _field.returnKeyType = UIReturnKeyDone; _field.delegate = self; _field.text = q; [_field addTarget:self action:@selector(fill) forControlEvents:UIControlEventEditingChanged]; [h addSubview:_field]; }
    else { _tools = [NSMutableArray array]; NSArray *a = @[@[@"spring", @"coral", @"Respring"], @[@"safe", @"amber", @"Safe mode"], @[@"apps", @"teal", @"Refresh icons"]]; CGFloat k = (w - 32 - 24) / 3; __weak NXShelf *me = self; for (NSUInteger n = 0; n < 3; n++) { NXButton *b = [[NXButton alloc] initWithFrame:CGRectMake(16 + (k + 12) * n, 12, k, 98)]; NXPlate g = NXGelPlate(a[n][1], YES, NO, 30, day); g.glowB = 12; NXPut(b.plate, g, b.bounds); [b icon:a[n][0] size:30 at:CGPointMake(k / 2, 38) color:UIColor.whiteColor]; b.name = NXWrite(a[n][2], 14.5, YES, CGRectMake(5, 64, k - 10, 20), NSTextAlignmentCenter, b, UIColor.whiteColor); b.accessibilityLabel = a[n][2]; __weak NXButton *it = b; b.tap = ^{ [me tool:a[n][2] button:it]; }; [h addSubview:b]; [_tools addObject:b]; } }
    _table.tableHeaderView = h;
}
- (void)tool:(NSString *)t button:(NXButton *)b {      // these restart things, so they ask for a second tap
    NXBump(); if (![_armed isEqual:t]) { for (NXButton *x in _tools) x.name.text = x.accessibilityLabel; _armed = t; b.name.text = @"Tap again"; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if ([self->_armed isEqual:t]) { self->_armed = nil; b.name.text = t; } }); return; } _armed = nil; b.name.text = t;
    if ([t isEqual:@"Respring"]) NXRespring(); else if ([t isEqual:@"Safe mode"]) { BOOL w = [[NSData data] writeToFile:@"/var/mobile/.eksafemode" atomically:NO]; NXLog(@"safe mode mark: %d", w); NXRespring(); } else { b.name.text = @"Working"; NXRun(@"/usr/bin/uicache", @[@"-a"]); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ b.name.text = t; }); }
}
- (BOOL)textFieldShouldReturn:(UITextField *)f { [f resignFirstResponder]; return YES; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return MAX(1, (NSInteger)_rows.count); }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"r"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"r"]; c.textLabel.textColor = NXInk(); c.textLabel.font = NXFont(16.5, NO); c.textLabel.numberOfLines = 2; if (!_rows.count) { c.textLabel.text = _all ? @"Nothing found. Try another word." : _tweaks ? @"No tweaks with settings found here." : @"No apps found."; c.imageView.image = nil; c.accessoryType = UITableViewCellAccessoryNone; c.selectionStyle = UITableViewCellSelectionStyleNone; return c; }
    NXItem *i = _rows[p.row]; c.textLabel.text = i.name; c.selectionStyle = UITableViewCellSelectionStyleDefault; c.accessoryType = UITableViewCellAccessoryDisclosureIndicator; c.imageView.image = [self picture:i]; return c;
}
- (UIImage *)picture:(NXItem *)i {      // every icon the same size
    UIImage *have = _pictures[i.ident]; if (have) return have; UIImage *g = i.icon ? nil : i.image ?: NXGet(i.spec, @"properties")[@"iconImage"] ?: NXAppPicture(i.app); if (![g isKindOfClass:UIImage.class]) g = nil; CGSize s = CGSizeMake(34, 34); BOOL day = NXDay(self);
    UIImage *out = [[[UIGraphicsImageRenderer alloc] initWithSize:s] imageWithActions:^(__unused UIGraphicsImageRendererContext *x) { CGRect r = { CGPointZero, s }; if (g) { [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:9] addClip]; [g drawInRect:r]; return; } NXPlate p = NXGelPlate(i.hue ?: @"violet", YES, NO, 17, day); p.glowA = 0; p.size = s; [NXPaint(p) drawInRect:r]; UIBezierPath *b = NXIcon(i.icon ?: self->_tweaks ? @"puzzle" : @"apps", 19); [b applyTransform:CGAffineTransformMakeTranslation(7.5, 7.5)]; b.lineWidth = 1.7; b.lineCapStyle = kCGLineCapRound; b.lineJoinStyle = kCGLineJoinRound; [UIColor.whiteColor setStroke]; [b stroke]; }]; if (g) _pictures[i.ident] = out; return out;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p { [t deselectRowAtIndexPath:p animated:YES]; [_field resignFirstResponder]; if (p.row < (NSInteger)_rows.count) [NXHost.shared open:_rows[p.row]]; }
@end
