// The glossy look on every page Apple makes: panels behind the rows, gel switches and sliders, the colored ground.
#import "NX.h"

#pragma mark - Ground

@implementation NXGround
+ (UIImage *)picture:(CGSize)s day:(BOOL)day {
    static NSCache *all; if (!all) all = [NSCache new]; NSString *k = [NSString stringWithFormat:@"%.0f %.0f %d", s.width, s.height, day]; UIImage *have = [all objectForKey:k]; if (have) return have; if (s.width < 10 || s.height < 10) return nil;
    UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat]; f.opaque = YES; f.scale = 2; f.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    have = [[[UIGraphicsImageRenderer alloc] initWithSize:s format:f] imageWithActions:^(UIGraphicsImageRendererContext *x) {
        CGContextRef c = x.CGContext; CGRect r = { CGPointZero, s }; if (day) { NXSweep(c, r, (NXRamp){ 3, { 0xe4e9f1, 0xf3f5f9, 0xe7ecf3 }, { 1, 1, 1 }, { 0, .38, 1 } }); return; }
        [NXHex(0x10142b, 1) setFill]; UIRectFill(r); CGFloat k = s.width / 430; NXBlob(c, s.width * .9, s.height * .04, 420 * k, 300 * k, 0x1f6f8f, 1, .7); NXBlob(c, 0, s.height * .46, 420 * k, 380 * k, 0x5a2a78, 1, .72); NXBlob(c, s.width, s.height * .92, 460 * k, 360 * k, 0x8a3350, 1, .7);
    }]; [all setObject:have forKey:k]; return have;
}
- (void)layoutSubviews { [super layoutSubviews]; CGSize s = UIScreen.mainScreen.bounds.size; BOOL part = _slice.size.width > 0; self.contentMode = part ? UIViewContentModeScaleToFill : UIViewContentModeTop; self.clipsToBounds = YES; if (part) self.layer.contentsRect = CGRectMake(_slice.origin.x / s.width, _slice.origin.y / s.height, _slice.size.width / s.width, _slice.size.height / s.height); UIImage *i = [NXGround picture:s day:NXDay(self)]; if (self.image != i) self.image = i; }
- (void)traitCollectionDidChange:(UITraitCollection *)was { [super traitCollectionDidChange:was]; [self setNeedsLayout]; }
@end

static char kBack, kToggle, kDone, kFont;
static BOOL NXBare(UIView *v) { for (int i = 0; v && i < 12; i++, v = v.superview) if ([v isKindOfClass:NXPage.class]) return YES; return NO; }
static BOOL NXBeside(UIView *v) { for (int i = 0; v && i < 12; i++, v = v.superview) if ([v isKindOfClass:NXRail.class]) return YES; return NO; }
void NXSkinTable(UITableView *t) {
    if (!t.window || t.bounds.size.width < 180 || [NSStringFromClass(t.class) containsString:@"Picker"]) return; BOOL bare = NXBare(t);
    if (bare && NXBeside(t)) {      // its own piece of the background, so pages slide over each other cleanly
        UIView *pane = t; while (pane.superview && ![pane.superview isKindOfClass:NXRail.class]) pane = pane.superview; CGRect r = [pane.superview convertRect:pane.frame toView:nil]; NXGround *g = [t.backgroundView isKindOfClass:NXGround.class] ? (NXGround *)t.backgroundView : nil; if (!g) { g = [NXGround new]; g.slice = r; t.backgroundView = g; } else if (!CGRectEqualToRect(g.slice, r)) { g.slice = r; [g setNeedsLayout]; }
    } else if (bare) { if (t.backgroundView) t.backgroundView = nil; } else if (![t.backgroundView isKindOfClass:NXGround.class]) t.backgroundView = [NXGround new];
    if (![t.backgroundColor isEqual:UIColor.clearColor]) t.backgroundColor = UIColor.clearColor; if (objc_getAssociatedObject(t, &kDone)) return; objc_setAssociatedObject(t, &kDone, @1, OBJC_ASSOCIATION_RETAIN_NONATOMIC); t.separatorColor = NXLine();
    if (bare && NXBeside(t)) { t.preservesSuperviewLayoutMargins = NO; t.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 8, 0, 8); }
}

#pragma mark - Rows

typedef NS_ENUM(NSInteger, NXSpot) { NXMiddle, NXTop, NXBottom, NXAlone };
@interface NXBack : UIView @property(nonatomic) NXSpot spot; @property(nonatomic) BOOL lit; @end
@implementation NXBack { CAGradientLayer *_fill; CAShapeLayer *_rim, *_shine; NSString *_drawn; }
- (instancetype)initWithFrame:(CGRect)r {
    self = [super initWithFrame:r]; self.userInteractionEnabled = NO; _fill = [CAGradientLayer layer]; _rim = [CAShapeLayer layer]; _shine = [CAShapeLayer layer]; NSDictionary *still = @{ @"path": NSNull.null, @"bounds": NSNull.null, @"position": NSNull.null, @"colors": NSNull.null, @"strokeColor": NSNull.null, @"locations": NSNull.null, @"hidden": NSNull.null, @"cornerRadius": NSNull.null };
    for (CALayer *l in @[_fill, _rim, _shine]) { l.actions = still; [self.layer addSublayer:l]; } _rim.fillColor = _shine.fillColor = nil; _rim.lineWidth = _shine.lineWidth = 1; return self;
}
- (void)setSpot:(NXSpot)s { if (s == _spot) return; _spot = s; [self setNeedsLayout]; }
- (void)setLit:(BOOL)l { if (l == _lit) return; _lit = l; [self setNeedsLayout]; }
- (void)traitCollectionDidChange:(UITraitCollection *)was { [super traitCollectionDidChange:was]; [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat w = self.bounds.size.width, h = self.bounds.size.height, r = MIN(26, _spot == NXAlone ? h / 2 : h); BOOL day = NXDay(self), up = _spot == NXTop || _spot == NXAlone, down = _spot == NXBottom || _spot == NXAlone; if (w < 1 || h < 1) return;
    NSString *k = [NSString stringWithFormat:@"%.1f %.1f %ld %d %d", w, h, (long)_spot, day, _lit]; if ([k isEqual:_drawn]) return; _drawn = k; CGFloat o = .5, a = w - .5, b = h - .5, m = r * .293;
    _fill.frame = _rim.frame = _shine.frame = self.bounds; _fill.cornerRadius = r; _fill.maskedCorners = (up ? kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner : 0) | (down ? kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner : 0); if (!up && !down) _fill.cornerRadius = 0;
    uint32_t c = day ? 0xffffff : 0xffffff; CGFloat base = day ? .94 : .1, top = day ? 1 : .22, more = _lit ? (day ? -.35 : .14) : 0; _fill.colors = up ? @[(id)NXHex(c, top + more).CGColor, (id)NXHex(c, base + more).CGColor] : @[(id)NXHex(c, base + more).CGColor, (id)NXHex(c, base + more + (down && !day ? .02 : 0)).CGColor]; _fill.locations = up ? @[@0, @(MIN(1, 40 / h))] : @[@0, @1];
    UIBezierPath *p = [UIBezierPath bezierPath], *s = [UIBezierPath bezierPath];
    if (_spot == NXAlone) p = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds, .5, .5) cornerRadius:r];
    else if (_spot == NXTop) { [p moveToPoint:CGPointMake(o, h)]; [p addLineToPoint:CGPointMake(o, r)]; [p addArcWithCenter:CGPointMake(r, r) radius:r - o startAngle:M_PI endAngle:M_PI * 1.5 clockwise:YES]; [p addLineToPoint:CGPointMake(w - r, o)]; [p addArcWithCenter:CGPointMake(w - r, r) radius:r - o startAngle:M_PI * 1.5 endAngle:0 clockwise:YES]; [p addLineToPoint:CGPointMake(a, h)]; }
    else if (_spot == NXBottom) { [p moveToPoint:CGPointMake(o, 0)]; [p addLineToPoint:CGPointMake(o, h - r)]; [p addArcWithCenter:CGPointMake(r, h - r) radius:r - o startAngle:M_PI endAngle:M_PI_2 clockwise:NO]; [p addLineToPoint:CGPointMake(w - r, b)]; [p addArcWithCenter:CGPointMake(w - r, h - r) radius:r - o startAngle:M_PI_2 endAngle:0 clockwise:NO]; [p addLineToPoint:CGPointMake(a, 0)]; }
    else { [p moveToPoint:CGPointMake(o, 0)]; [p addLineToPoint:CGPointMake(o, h)]; [p moveToPoint:CGPointMake(a, 0)]; [p addLineToPoint:CGPointMake(a, h)]; }
    _rim.path = p.CGPath; _rim.strokeColor = (day ? NXHex(0x1e2d4b, .1) : NXHex(0xffffff, .14)).CGColor; _shine.hidden = !up || day;
    if (up) { [s moveToPoint:CGPointMake(m, m)]; [s addArcWithCenter:CGPointMake(r, r) radius:r - o startAngle:M_PI * 1.25 endAngle:M_PI * 1.5 clockwise:YES]; [s addLineToPoint:CGPointMake(w - r, o)]; [s addArcWithCenter:CGPointMake(w - r, r) radius:r - o startAngle:M_PI * 1.5 endAngle:M_PI * 1.75 clockwise:YES]; _shine.path = s.CGPath; _shine.strokeColor = NXHex(0xffffff, .42).CGColor; }
}
@end
static UITableView *NXTableOf(UIView *c) { UIView *v = c.superview; for (int i = 0; v && i < 4; i++, v = v.superview) if ([v isKindOfClass:UITableView.class]) return (UITableView *)v; return nil; }
void NXSkinCell(UITableViewCell *c, BOOL before) {
    UITableView *t = NXTableOf(c); if (!t || t.bounds.size.width < 180) return; UILabel *n = c.contentConfiguration ? nil : c.textLabel;
    if (before) { if (n && !n.hidden && n.font.pointSize > 13 && n.font.pointSize < 21 && ![n.font.fontName containsString:@"Rounded"]) { double now = CACurrentMediaTime(); if (now - [objc_getAssociatedObject(c, &kFont) doubleValue] > .2) { objc_setAssociatedObject(c, &kFont, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC); n.font = NXFont(n.font.pointSize, NO); } } return; }      // never twice in one go, should Apple set it back
    NXBack *b = objc_getAssociatedObject(c, &kBack); if (t.style == UITableViewStylePlain) { if (b) { [b removeFromSuperview]; objc_setAssociatedObject(c, &kBack, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); } return; }
    if (!b) { b = [[NXBack alloc] initWithFrame:c.bounds]; b.spot = NXAlone; b.layer.zPosition = -1; objc_setAssociatedObject(c, &kBack, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    if (b.superview != c) [c insertSubview:b atIndex:0]; if (c.backgroundColor && CGColorGetAlpha(c.backgroundColor.CGColor) > 0) c.backgroundColor = UIColor.clearColor; if (!CGRectEqualToRect(b.frame, c.bounds)) b.frame = c.bounds;
    NSIndexPath *p = [t indexPathForCell:c]; if (p && p.section < t.numberOfSections) { NSInteger rows = [t numberOfRowsInSection:p.section]; b.spot = rows <= 1 ? NXAlone : p.row == 0 ? NXTop : p.row == rows - 1 ? NXBottom : NXMiddle; }
    for (UIView *v in c.subviews) { if (v == b || v == c.contentView) continue; NSString *k = NSStringFromClass(v.class); if (!v.hidden && ([k containsString:@"BackgroundView"] || [k containsString:@"CellBackground"] || [k containsString:@"SelectedBackground"])) v.hidden = YES; }
    for (UIView *v in c.contentView.subviews) if ([v isKindOfClass:UISlider.class]) [v setNeedsLayout];      // its row may still move it: it levels itself right after
}
void NXLevel(UISlider *s) {      // Apple places the volume slider for its own thinner one, which leaves ours too high in the row
    UIView *in = s.superview; if (![in.superview isKindOfClass:UITableViewCell.class] || s.hidden) return; CGFloat h = in.bounds.size.height; if (h < 36 || h > 70) return; CGFloat y = CGRectGetMidY(s.frame), by = h / 2 - y; if (fabs(by) < 2) return;
    for (UIView *v in in.subviews) if (v != s && !v.hidden && v.alpha > 0 && fabs(CGRectGetMidY(v.frame) - y) > 4 && v.bounds.size.height > 4 && v.bounds.size.width < in.bounds.size.width - 60) return;      // something above or below it: leave the row alone
    for (UIView *v in in.subviews) if (fabs(CGRectGetMidY(v.frame) - y) <= 4) v.center = CGPointMake(v.center.x, v.center.y + by);
}
void NXLit(UITableViewCell *c) { NXBack *b = objc_getAssociatedObject(c, &kBack); if (b) b.lit = (c.highlighted || c.selected) && c.selectionStyle != UITableViewCellSelectionStyleNone; }
void NXSkinHeader(UITableViewHeaderFooterView *h) { if (h.contentConfiguration) return; UILabel *l = h.textLabel; if (l && l.textColor != NXSoft()) l.textColor = NXSoft(); }

#pragma mark - Switches and sliders

@interface NXToggle : UIView @property(nonatomic, weak) UISwitch *of; - (void)sync; @end
@implementation NXToggle { UIImageView *_off, *_on, *_knob; BOOL _is, _day, _ready; }
- (instancetype)initWithSwitch:(UISwitch *)s { self = [super initWithFrame:s.bounds]; _of = s; self.userInteractionEnabled = NO; _off = [UIImageView new]; _on = [UIImageView new]; _knob = [UIImageView new]; for (UIView *v in @[_off, _on, _knob]) [self addSubview:v]; [s addTarget:self action:@selector(sync) forControlEvents:UIControlEventValueChanged]; return self; }
- (void)traitCollectionDidChange:(UITraitCollection *)was { [super traitCollectionDidChange:was]; _ready = NO; [self sync]; }
- (void)sync {
    UISwitch *s = _of; if (!s) return; CGRect r = s.bounds; CGFloat h = r.size.height, w = r.size.width, k = h - 6; BOOL day = NXDay(self), on = s.on; self.alpha = s.enabled ? 1 : .45;
    if (!_ready || day != _day) { NXPlate g = NXGelPlate(@"green", YES, YES, h / 2, day); g.glowA = .3; g.glowB = 8; g.glowY = 3; NXPut(_on, g, r); NXPut(_off, day ? (NXPlate){ .radius = h / 2, .fill = { 2, { 0xb9c3d1, 0xdbe2eb }, { 1, 1 }, { 0, 1 } }, .sink = .16 } : (NXPlate){ .radius = h / 2, .fill = { 2, { 0x000000, 0x000000 }, { .42, .3 }, { 0, 1 } }, .sink = .5, .rim = .22 }, r); NXPut(_knob, (NXPlate){ .radius = k / 2, .fill = { 3, { 0xffffff, 0xe2e8f0, 0xffffff }, { 1, 1, 1 }, { 0, .6, 1 } }, .topLine = 1, .glow = 0, .glowA = .35, .glowY = 2, .glowB = 5 }, CGRectMake(0, 0, k, k)); }
    void (^set)(void) = ^{ self->_on.alpha = on; self->_knob.center = CGPointMake(on ? w - 3 - k / 2 : 3 + k / 2, h / 2); }; if (_ready && on != _is && self.window) [UIView animateWithDuration:.34 delay:0 usingSpringWithDamping:.72 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:set completion:nil]; else set(); _is = on; _day = day; _ready = YES;
}
@end
void NXSkinSwitch(UISwitch *s) {
    if (s.bounds.size.width < 40) return; NXToggle *t = objc_getAssociatedObject(s, &kToggle); if (!t) { t = [[NXToggle alloc] initWithSwitch:s]; objc_setAssociatedObject(s, &kToggle, t, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    for (UIView *v in s.subviews) if (v != t && v.alpha > .02) v.alpha = .011;      // still there for the finger
    if (t.superview != s) { t.layer.zPosition = 1; [s addSubview:t]; } if (!CGRectEqualToRect(t.frame, s.bounds)) t.frame = s.bounds; [t sync];
}
void NXSkinSlider(UISlider *s) {
    BOOL steps = NXYes(s, @"isSegmented"); NSNumber *day = @(NXDay(s)), *now = @(day.intValue + 2 * steps); if ([objc_getAssociatedObject(s, &kDone) isEqual:now]) return; objc_setAssociatedObject(s, &kDone, now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat h = 24; NXPlate g = NXGelPlate([NSStringFromClass(s.class) containsString:@"right"] ? @"amber" : @"sky", YES, YES, h / 2, day.boolValue); g.glowA = 0; g.size = CGSizeMake(h * 2, h); NXPlate w = day.boolValue ? (NXPlate){ .size = { h * 2, h }, .radius = h / 2, .fill = { 2, { 0xc3ccd8, 0xe4e9f0 }, { 1, 1 }, { 0, 1 } }, .sink = .12 } : (NXPlate){ .size = { h * 2, h }, .radius = h / 2, .fill = { 2, { 0, 0 }, { .45, .3 }, { 0, 1 } }, .sink = .4, .rim = .16 };
    UIEdgeInsets cap = UIEdgeInsetsMake(0, h / 2, 0, h / 2); [s setMinimumTrackImage:steps ? nil : [NXPaint(g) resizableImageWithCapInsets:cap] forState:UIControlStateNormal]; [s setMaximumTrackImage:steps ? nil : [NXPaint(w) resizableImageWithCapInsets:cap] forState:UIControlStateNormal]; if (steps) [s setNeedsDisplay];      // Text Size draws its own thin line with marks, as thick as this picture
    NXPlate k = { .size = { 28, 28 }, .radius = 14, .fill = { 3, { 0xffffff, 0xe2e8f0, 0xffffff }, { 1, 1, 1 }, { 0, .6, 1 } }, .topLine = 1, .glow = 0, .glowA = .35, .glowY = 2, .glowB = 5 }; [s setThumbImage:NXPaint(k) forState:UIControlStateNormal];
}

#pragma mark - The bar on top

static UIImage *NXBackPicture(BOOL day) {
    static NSMutableDictionary *all; if (!all) all = [NSMutableDictionary dictionary]; if (all[@(day)]) return all[@(day)]; NXPlate p = NXGelPlate(nil, NO, NO, 19, day); p.glowA = 0; p.size = CGSizeMake(38, 38); UIImage *plate = NXPaint(p); CGSize s = plate.size;
    UIImage *i = [[[UIGraphicsImageRenderer alloc] initWithSize:s] imageWithActions:^(__unused UIGraphicsImageRendererContext *x) { [plate drawAtPoint:CGPointZero]; UIBezierPath *b = NXIcon(@"back", 22); [b applyTransform:CGAffineTransformMakeTranslation((s.width - 22) / 2 - 1, (s.height - 22) / 2)]; b.lineWidth = 2.2; b.lineCapStyle = kCGLineCapRound; b.lineJoinStyle = kCGLineJoinRound; [(day ? NXHex(0x15171d, 1) : UIColor.whiteColor) setStroke]; [b stroke]; }];
    return all[@(day)] = [i imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}
void NXSkinBar(UINavigationBar *b) {
    NSNumber *day = @(NXDay(b)); if ([objc_getAssociatedObject(b, &kDone) isEqual:day]) return; objc_setAssociatedObject(b, &kDone, day, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UINavigationBarAppearance *(^make)(BOOL) = ^(BOOL scrolled) { UINavigationBarAppearance *a = [UINavigationBarAppearance new]; if (scrolled) { [a configureWithTransparentBackground]; a.backgroundEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]; a.backgroundColor = day.boolValue ? NXHex(0xf3f5f9, .6) : NXHex(0x10142b, .55); a.shadowColor = NXLine(); } else [a configureWithTransparentBackground]; a.titlePositionAdjustment = UIOffsetMake(0, -5); a.titleTextAttributes = @{ NSFontAttributeName: NXFont(19, YES), NSForegroundColorAttributeName: NXInk() }; a.largeTitleTextAttributes = @{ NSFontAttributeName: NXFont(31, YES), NSForegroundColorAttributeName: NXInk() }; [a setBackIndicatorImage:NXBackPicture(day.boolValue) transitionMaskImage:NXBackPicture(day.boolValue)]; UIBarButtonItemAppearance *n = [[UIBarButtonItemAppearance alloc] initWithStyle:UIBarButtonItemStylePlain]; n.normal.titleTextAttributes = @{ NSForegroundColorAttributeName: UIColor.clearColor, NSFontAttributeName: [UIFont systemFontOfSize:1] }; a.backButtonAppearance = n; return a; };
    b.standardAppearance = make(YES); b.scrollEdgeAppearance = make(NO); b.compactAppearance = make(YES); if (@available(iOS 15.0, *)) b.compactScrollEdgeAppearance = make(NO); b.tintColor = NXLink();
}

#pragma mark - Search field

void NXSkinSearch(UISearchBar *b) {
    NSNumber *day = @(NXDay(b)); if ([objc_getAssociatedObject(b, &kDone) isEqual:day]) return; objc_setAssociatedObject(b, &kDone, day, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NXPlate p = NXPanel(19, day.boolValue); p.glowA = 0; p.size = CGSizeMake(80, 38); [b setSearchFieldBackgroundImage:[NXPaint(p) resizableImageWithCapInsets:UIEdgeInsetsMake(18.5, 30, 18.5, 30) resizingMode:UIImageResizingModeStretch] forState:UIControlStateNormal]; b.searchTextPositionAdjustment = UIOffsetMake(4, 0); b.searchTextField.font = NXFont(17, NO); b.searchTextField.textColor = NXInk(); b.tintColor = NXLink();
}
