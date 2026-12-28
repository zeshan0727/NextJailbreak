// The bar itself. Everything on it is placed from one number, the position of the gel, so a swipe,
// a tap and a half-finished move are all the same continuous shift.
#import "NT.h"
NTChoice NTSet = { YES, YES, 0 };

static id NTGet(id o, NSString *n) { SEL s = NSSelectorFromString(n); return [o respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(o, s) : nil; }
UIColor *NTHex(uint32_t c, CGFloat a) { return [UIColor colorWithRed:(c >> 16 & 255) / 255.0 green:(c >> 8 & 255) / 255.0 blue:(c & 255) / 255.0 alpha:a]; }
static uint32_t NTRGB(CGFloat h, CGFloat s, CGFloat b) { CGFloat r, g, u, a; [[UIColor colorWithHue:h saturation:MAX(0, MIN(1, s)) brightness:MAX(0, MIN(1, b)) alpha:1] getRed:&r green:&g blue:&u alpha:&a]; return (uint32_t)lround(MAX(0, MIN(1, r)) * 255) << 16 | (uint32_t)lround(MAX(0, MIN(1, g)) * 255) << 8 | (uint32_t)lround(MAX(0, MIN(1, u)) * 255); }

#pragma mark - Gloss

static void NTInner(CGContextRef c, CGPathRef shape, CGRect r, CGFloat dy, CGFloat blur, UIColor *color) {
    CGContextSaveGState(c); CGContextAddPath(c, shape); CGContextClip(c); CGContextSetShadowWithColor(c, CGSizeMake(0, dy), blur, color.CGColor); CGContextAddRect(c, CGRectInset(r, -50, -50)); CGContextAddPath(c, shape); [UIColor.blackColor setFill]; CGContextEOFillPath(c); CGContextRestoreGState(c);
}
UIImage *NTPaint(NTPlate p, CGFloat *outPad) {
    static NSCache *cache; if (!cache) cache = [NSCache new]; CGFloat pad = p.glowA > 0 ? ceil(p.glowB * 1.2 + fabs(p.glowY)) : 0; if (outPad) *outPad = pad; NSMutableString *key = [NSMutableString stringWithFormat:@"%.1f %.2f %.2f %.2f %x %.2f %x %.2f %.1f %.1f", p.height, p.topLine, p.lift, p.rim, p.edge, p.edgeA, p.glow, p.glowA, p.glowY, p.glowB]; for (int i = 0; i < 4; i++) [key appendFormat:@" %x %.2f %.2f", p.fill.c[i], p.fill.a[i], p.fill.at[i]];
    UIImage *have = [cache objectForKey:key]; if (have) return have; CGFloat h = p.height, w = h + 2; UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat]; f.opaque = NO; f.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIImage *out = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w + 2 * pad, h + 2 * pad) format:f] imageWithActions:^(UIGraphicsImageRendererContext *x) {
        CGContextRef c = x.CGContext; CGRect r = CGRectMake(pad, pad, w, h); CGPathRef shape = CGPathCreateWithRoundedRect(r, h / 2, h / 2, NULL);
        if (p.glowA > 0) { CGContextSaveGState(c); CGContextAddRect(c, CGRectInset(r, -50, -50)); CGContextAddPath(c, shape); CGContextEOClip(c); CGContextSetShadowWithColor(c, CGSizeMake(0, p.glowY), p.glowB, NTHex(p.glow, p.glowA).CGColor); [UIColor.blackColor setFill]; CGContextAddPath(c, shape); CGContextFillPath(c); CGContextRestoreGState(c); }
        CGContextSaveGState(c); CGContextAddPath(c, shape); CGContextClip(c); NSMutableArray *colors = [NSMutableArray array]; for (int i = 0; i < 4; i++) [colors addObject:(id)NTHex(p.fill.c[i], p.fill.a[i]).CGColor];
        CGColorSpaceRef s = CGColorSpaceCreateDeviceRGB(); CGGradientRef g = CGGradientCreateWithColors(s, (__bridge CFArrayRef)colors, p.fill.at); CGContextDrawLinearGradient(c, g, CGPointMake(0, pad), CGPointMake(0, pad + h), 0); CGGradientRelease(g); CGColorSpaceRelease(s); CGContextRestoreGState(c);
        if (p.lift > 0) NTInner(c, shape, r, -h * .11, h * .2, NTHex(0xffffff, p.lift)); if (p.topLine > 0) NTInner(c, shape, r, 1.2, .6, NTHex(0xffffff, p.topLine));
        for (int i = 0; i < 2; i++) { CGFloat a = i ? p.edgeA : p.rim; if (a <= 0) continue; CGContextSaveGState(c); CGContextAddPath(c, shape); CGContextClip(c); CGContextAddPath(c, shape); CGContextSetLineWidth(c, 2); [NTHex(i ? p.edge : 0xffffff, a) setStroke]; CGContextStrokePath(c); CGContextRestoreGState(c); } CGPathRelease(shape);
    }];
    out = [out resizableImageWithCapInsets:UIEdgeInsetsMake(0, pad + h / 2, 0, pad + h / 2) resizingMode:UIImageResizingModeStretch]; [cache setObject:out forKey:key]; return out;
}

#pragma mark - One tab

@interface NTTab : NSObject
@property(nonatomic, weak) UITabBarItem *item; @property(nonatomic, weak) UIControl *button; @property(nonatomic, strong) UIView *box; @property(nonatomic, strong) UIImageView *off, *on, *dot; @property(nonatomic, strong) UILabel *name, *count; @property(nonatomic) CGFloat open, shift; @property(nonatomic) BOOL own; @property(nonatomic) CGSize dotSize;
@end
@implementation NTTab @end

#pragma mark - The bar

static const CGFloat Tall = 60, Inset = 5, Gap = 2;
static CGFloat NTLerp(CGFloat a, CGFloat b, CGFloat t) { return a + (b - a) * t; }

@implementation NTBar {
    __weak UITabBar *_bar; UIView *_pill, *_clip; UIVisualEffectView *_blur; UIImageView *_plate, *_gel, *_shine; NSMutableArray<NTTab *> *_tabs; CADisplayLink *_link; CGFloat _goal, _speed, _small, _grow, _platePad, _gelPad, _tall, _startX, _fingerX; NSInteger _index, _near; BOOL _drag, _down, _dark; NSString *_look; UISelectionFeedbackGenerator *_click; __weak UITouch *_finger;
}
- (instancetype)initWithBar:(UITabBar *)bar {
    self = [super initWithFrame:bar.bounds]; _bar = bar; _tabs = [NSMutableArray array]; _index = -1; _tall = Tall; self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; _pill = [UIView new]; [self addSubview:_pill];
    _clip = [UIView new]; _clip.clipsToBounds = YES; _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]]; _blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; [_clip addSubview:_blur]; [_pill addSubview:_clip];
    _plate = [UIImageView new]; _gel = [UIImageView new]; _shine = [UIImageView new]; for (UIView *v in @[_plate, _gel, _shine]) [_pill addSubview:v]; _click = [UISelectionFeedbackGenerator new];
    _shine.image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(74, 22)] imageWithActions:^(UIGraphicsImageRendererContext *x) { CGContextRef c = x.CGContext; CGColorSpaceRef s = CGColorSpaceCreateDeviceRGB(); CGFloat at[] = { 0, 1 }; CGGradientRef g = CGGradientCreateWithColors(s, (__bridge CFArrayRef)@[(id)NTHex(0xffffff, .9).CGColor, (id)NTHex(0xffffff, 0).CGColor], at); CGContextTranslateCTM(c, 37, 9); CGContextScaleCTM(c, 37, 11); CGContextDrawRadialGradient(c, g, CGPointZero, 0, CGPointZero, 1, 0); CGGradientRelease(g); CGColorSpaceRelease(s); }];
    return self;
}
- (BOOL)ready { return _tabs.count > 1; }
- (void)leave { [_link invalidate]; _link = nil; [self removeFromSuperview]; }

// The app's own accent, made deep enough for white on top.
- (UIColor *)accent {
    static uint32_t fixed[] = { 0, 0x1577e6, 0x13984f, 0x7440de, 0xd92f6c, 0xc96a00, 0x0b8a93 }; if (NTSet.color > 0 && NTSet.color < 7) return NTHex(fixed[NTSet.color], 1);
    UIColor *(^solid)(UIColor *) = ^UIColor *(UIColor *c) { if (!c) return nil; c = [c resolvedColorWithTraitCollection:self->_bar.traitCollection]; CGFloat h, s, b, a; if (![c getHue:&h saturation:&s brightness:&b alpha:&a]) return nil; return s > .2 && b > .15 && a > .3 ? c : nil; };
    UIColor *a = nil; if (@available(iOS 13.0, *)) a = solid(_bar.standardAppearance.stackedLayoutAppearance.selected.iconColor); a = a ?: solid(_bar.tintColor); if (a) return a;
    NSDictionary *known = @{ @"net.whatsapp.WhatsApp": @(0x13984f), @"net.whatsapp.WhatsAppSMB": @(0x13984f) }; NSNumber *k = known[NSBundle.mainBundle.bundleIdentifier ?: @""]; if (k) return NTHex(k.unsignedIntValue, 1); return solid(_bar.window.tintColor) ?: NTHex(0x1577e6, 1);
}
- (void)dress {
    _dark = _bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark; UIColor *a = self.accent; CGFloat h, s, b, z; [a getHue:&h saturation:&s brightness:&b alpha:&z]; NSString *look = [NSString stringWithFormat:@"%d %.3f %.3f %.3f %.0f", _dark, h, s, b, _tall]; if ([look isEqual:_look]) return; _look = look; b = MIN(b, .9);
    // glass: bright above a hard line, darker below it, light again at the bottom
    NTPlate bar = _dark ? (NTPlate){ .height = _tall, .fill = { { 0x868da4, 0x434857, 0x1d1f28, 0x454a5a }, { .74, .66, .74, .7 }, { 0, .49, .5, 1 } }, .topLine = .8, .lift = .12, .rim = .15, .glow = 0, .glowA = .5, .glowY = 9, .glowB = 20 }
        : (NTPlate){ .height = _tall, .fill = { { 0xffffff, 0xf2f5f9, 0xd3dce8, 0xf8fafc }, { .96, .72, .72, .86 }, { 0, .49, .5, 1 } }, .topLine = 1, .lift = .6, .edge = 0x1e2d4b, .edgeA = .13, .glow = 0x24365a, .glowA = .3, .glowY = 9, .glowB = 20 };
    CGFloat deep = MAX(.36, MIN(.74, b * .8)); NTPlate gel = { .height = _tall - 2 * Inset, .fill = { { NTRGB(h, s * .42, 1), NTRGB(h, s, MIN(.92, deep + .16)), NTRGB(h, MIN(1, s * 1.05), deep * .86), NTRGB(h, s * .86, MIN(1, deep + .3)) }, { 1, 1, 1, 1 }, { 0, .48, .5, 1 } }, .topLine = .95, .lift = .34, .rim = .1, .glow = NTRGB(h, s, b), .glowA = .6, .glowY = 5, .glowB = 13 };
    _plate.image = NTPaint(bar, &_platePad); _gel.image = NTPaint(gel, &_gelPad); UIColor *off = _dark ? NTHex(0xe3e6ee, 1) : NTHex(0x3b4250, 1); for (NTTab *t in _tabs) t.off.tintColor = off;
}

#pragma mark Tabs

static UIImage *NTFirstImage(UIView *v) { if ([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image.size.width > 8) return ((UIImageView *)v).image; for (UIView *s in v.subviews) { UIImage *i = NTFirstImage(s); if (i) return i; } return nil; }
static NSString *NTFirstText(UIView *v) { if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) return ((UILabel *)v).text; for (UIView *s in v.subviews) { NSString *t = NTFirstText(s); if (t) return t; } return nil; }
static UIControl *NTButton(UITabBarItem *i) { id v = NTGet(i, @"view") ?: NTGet(i, @"_view"); return [v isKindOfClass:UIControl.class] ? v : nil; }
- (void)make:(NSArray<UITabBarItem *> *)items {
    for (NTTab *t in _tabs) [t.box removeFromSuperview]; [_tabs removeAllObjects]; _look = nil; _index = -1;
    for (UITabBarItem *i in items) {
        NTTab *t = [NTTab new]; t.item = i; t.box = [UIView new]; t.box.userInteractionEnabled = NO; t.box.isAccessibilityElement = YES; t.off = [UIImageView new]; t.on = [UIImageView new]; t.name = [UILabel new]; t.name.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightBold]; t.name.textColor = UIColor.whiteColor; t.on.tintColor = UIColor.whiteColor; t.dot = [UIImageView new]; t.count = [UILabel new]; t.count.font = [UIFont monospacedDigitSystemFontOfSize:11.5 weight:UIFontWeightBold]; t.count.textColor = UIColor.whiteColor; t.count.textAlignment = NSTextAlignmentCenter;
        for (UIImageView *v in @[t.off, t.on]) v.contentMode = UIViewContentModeScaleAspectFit; for (UIView *v in @[t.off, t.on, t.name, t.dot, t.count]) [t.box addSubview:v]; [_pill addSubview:t.box]; [_tabs addObject:t];
    }
}
- (void)read:(NTTab *)t {
    UITabBarItem *i = t.item; UIControl *b = NTButton(i); t.button = b; UIImage *off = i.image ?: NTFirstImage(b), *on = i.selectedImage ?: off; t.own = off.renderingMode == UIImageRenderingModeAlwaysOriginal && on.renderingMode == UIImageRenderingModeAlwaysOriginal;
    UIImage *(^mode)(UIImage *) = ^(UIImage *m) { return t.own ? m : [m imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]; }; if (t.off.image != off) t.off.image = off.renderingMode == UIImageRenderingModeAlwaysTemplate || t.own ? off : mode(off); if (t.on.image != on) t.on.image = on.renderingMode == UIImageRenderingModeAlwaysTemplate || t.own ? on : mode(on);
    NSString *n = i.title.length ? i.title : NTFirstText(b) ?: b.accessibilityLabel ?: i.accessibilityLabel ?: @""; if (![t.name.text isEqual:n]) t.name.text = n; t.box.accessibilityLabel = n; CGFloat w = n.length ? MIN(118, ceil([t.name sizeThatFits:CGSizeMake(200, 24)].width)) : 0; t.name.bounds = CGRectMake(0, 0, w, 24); NSString *v = i.badgeValue; BOOL has = v != nil; t.shift = has ? 7 : 0; t.open = n.length ? 16 + 26 + 8 + t.shift + w + 18 : 66;      // room for the badge between icon and name
    BOOL dot = has && (!v.length || [@[@" ", @"●", @"•"] containsObject:v]); t.dot.hidden = !has; t.count.hidden = !has || dot; if (!has) return; t.count.text = v; CGFloat bw = dot ? 11 : MAX(19, ceil([t.count sizeThatFits:CGSizeMake(60, 19)].width) + 10); t.dotSize = CGSizeMake(bw, dot ? 11 : 19); CGFloat pad = 0;
    t.dot.image = NTPaint((NTPlate){ .height = t.dotSize.height, .fill = { { 0xff9c86, 0xe2452f, 0xc22f1e, 0xe85a42 }, { 1, 1, 1, 1 }, { 0, .48, .5, 1 } }, .topLine = .85 }, &pad);
}
- (void)sync {
    UITabBar *bar = _bar; if (!bar) return; NSMutableArray<UITabBarItem *> *items = [NSMutableArray array]; for (UITabBarItem *i in bar.items) { UIControl *b = NTButton(i); if (!b || !b.hidden) [items addObject:i]; }
    BOOL same = items.count == _tabs.count; for (NSUInteger k = 0; same && k < items.count; k++) same = _tabs[k].item == items[k]; if (!same) [self make:items]; if (!self.ready) return;
    self.frame = bar.bounds; CGFloat room = bar.bounds.size.height, wide = bar.bounds.size.width - bar.safeAreaInsets.left - bar.safeAreaInsets.right - 20; _tall = MIN(Tall, MAX(40, room - 4)); for (NTTab *t in _tabs) [self read:t]; [self dress];
    CGFloat most = 0; for (NTTab *t in _tabs) most = MAX(most, t.open); NSUInteger n = _tabs.count; _small = MIN(54, (wide - 2 * Inset - Gap * (n - 1) - most) / (n - 1)); if (_small < 40) { _small = 40; CGFloat top = wide - 2 * Inset - Gap * (n - 1) - 40 * (n - 1); for (NTTab *t in _tabs) if (t.open > top) { t.name.bounds = CGRectMake(0, 0, MAX(0, t.name.bounds.size.width - (t.open - top)), 24); t.open = top; } }
    NSUInteger at = bar.selectedItem ? [items indexOfObjectIdenticalTo:bar.selectedItem] : NSNotFound; NSInteger to = at == NSNotFound ? MAX(0, _index) : (NSInteger)at; if (_down || _drag) { [self place]; return; }
    if (_index < 0 || !self.window) { _index = to; _near = to; _position = _goal = to; _speed = 0; [self place]; return; } if (to != _index) { _index = to; [self glide:to]; } else [self place];
}

#pragma mark Placing

- (void)setPosition:(CGFloat)p { _position = p; [self place]; }
- (void)place {
    NSInteger n = _tabs.count; if (n < 2) return; CGFloat p = _position, last = n - 1, over = p < 0 ? p : p > last ? p - last : 0, q = MAX(0, MIN(last, p)); CGFloat x[8], w[8], e[8], total = 2 * Inset + Gap * (n - 1); if (n > 8) n = 8;
    for (NSInteger i = 0; i < n; i++) { CGFloat t = MAX(0, 1 - fabs(q - i)); e[i] = t * t * (3 - 2 * t); w[i] = NTLerp(_small, _tabs[i].open, e[i]); total += w[i]; }
    CGFloat at = Inset; for (NSInteger i = 0; i < n; i++) { x[i] = at; at += w[i] + Gap; } CGFloat H = _tall, bottom = _bar.safeAreaInsets.bottom, room = self.bounds.size.height, y = room - H - (bottom > 20 ? 17 : 3); y = MAX(-6, MIN(y, room - H));
    _pill.frame = CGRectMake((self.bounds.size.width - total) / 2 + NTRubber(over) * .35, y, total, H); _clip.frame = CGRectInset(_pill.bounds, 1, 1); _clip.layer.cornerRadius = H / 2 - 1; _blur.frame = _clip.bounds; _plate.frame = CGRectInset(_pill.bounds, -_platePad, -_platePad);
    // the gel shifts from one tab to the next, longer and thinner the faster it goes, like a drop
    NSInteger a = MIN((NSInteger)floor(q), n - 2); CGFloat f = q - a, go = MIN(1, fabs(_speed) / 9), pull = sin(M_PI * f) * 9 + go * 9, gx = NTLerp(x[a], x[a + 1], f) - pull / 2 + NTRubber(over), gw = NTLerp(w[a], w[a + 1], f) + pull - fabs(NTRubber(over)), gh = H - 2 * Inset; CGFloat thin = go * 3, up = _grow * 3; CGRect g = CGRectMake(gx - up, Inset + thin / 2 - up, gw + 2 * up, gh - thin + 2 * up); _gel.frame = CGRectInset(g, -_gelPad, -_gelPad);
    CGFloat lean = MAX(-1, MIN(1, _speed / 8)); _shine.bounds = CGRectMake(0, 0, MIN(gw * .74, 92), gh * .42); _shine.center = CGPointMake(CGRectGetMidX(g) - lean * gw * .2, CGRectGetMinY(g) + gh * .25);      // the light stays behind as the gel moves on
    for (NSInteger i = 0; i < n; i++) {
        NTTab *t = _tabs[i]; t.box.frame = CGRectMake(x[i], 0, w[i], H); CGFloat k = e[i], ix = NTLerp(w[i] / 2, t.name.bounds.size.width ? 29 : w[i] / 2, k); CGSize z = t.off.image.size; CGFloat fit = z.width > 0 ? MIN(1, 28 / MAX(z.width, z.height)) : 1; if (z.width > 0 && MAX(z.width, z.height) < 20) fit = 22 / MAX(z.width, z.height); CGRect ib = CGRectMake(0, 0, z.width * fit, z.height * fit); CGPoint c = CGPointMake(ix, H / 2);
        // how much of the icon the gel covers decides its color
        CGFloat mid = x[i] + ix, cover = MAX(0, MIN(1, (MIN(mid + 13, CGRectGetMaxX(g)) - MAX(mid - 13, CGRectGetMinX(g))) / 26)); t.off.bounds = ib; t.on.bounds = ib; t.off.center = t.on.center = c; t.on.alpha = t.own ? k : cover; t.off.alpha = t.own ? 1 - k : 1 - cover;
        t.name.center = CGPointMake(ix + 13 + 8 + t.shift + t.name.bounds.size.width / 2, H / 2); t.name.alpha = MAX(0, (k - .62) / .38); if (!t.dot.hidden) { t.dot.frame = CGRectMake(c.x + 13 - MIN(6, t.dotSize.width / 3), c.y - 18, t.dotSize.width, t.dotSize.height); t.count.frame = t.dot.frame; } t.box.accessibilityTraits = i == _index ? UIAccessibilityTraitButton | UIAccessibilityTraitSelected : UIAccessibilityTraitButton;
    }
}
static CGFloat NTRubber(CGFloat over) { return over == 0 ? 0 : copysign(16 * (1 - 1 / (fabs(over) * 1.6 + 1)), over); }

#pragma mark Moving

- (void)glide:(CGFloat)to { _goal = to; if (UIAccessibilityIsReduceMotionEnabled()) { _speed = 0; _position = to; [self place]; return; } [self run]; }
- (void)run { if (_link) return; _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)]; if (@available(iOS 15.0, *)) _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120); [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes]; }
- (void)frame:(CADisplayLink *)l {      // one spring for everything: it chases the finger, and settles on the tab
    CGFloat dt = MIN(.034, MAX(.004, l.targetTimestamp - l.timestamp)), k = _drag ? 900 : 260, d = _drag ? 56 : 25; for (int i = 0; i < 4; i++) { _speed += (-k * (_position - _goal) - d * _speed) * dt / 4; _position += _speed * dt / 4; } _grow += ((_down ? 1 : 0) - _grow) * MIN(1, dt * 16);
    NSInteger near = MAX(0, MIN((NSInteger)_tabs.count - 1, lround(_position))); if (near != _near) { _near = near; if (_drag && NTSet.haptics) { [_click selectionChanged]; [_click prepare]; } }
    BOOL still = !_down && fabs(_position - _goal) < .002 && fabs(_speed) < .02 && _grow < .01; if (still) { _position = _goal; _speed = 0; _grow = 0; } [self place]; if (still || !self.window) { [_link invalidate]; _link = nil; }
}

#pragma mark Touch

- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { return !self.hidden && self.alpha > .01 && CGRectContainsPoint(CGRectInset(_pill.frame, -6, -6), p) ? self : nil; }
- (CGFloat)positionAt:(CGFloat)px { NSInteger n = _tabs.count; CGFloat best = 0, x = px - _pill.frame.origin.x; for (NSInteger i = 0; i < n; i++) { CGFloat c = CGRectGetMidX(_tabs[i].box.frame); if (x < c) { if (!i) return MAX(-.8, (x - c) / _small); CGFloat b = CGRectGetMidX(_tabs[i - 1].box.frame); return i - 1 + (x - b) / MAX(1, c - b); } best = i + MIN(.8, (x - c) / _small); } return best; }
- (void)touchesBegan:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e { if (_finger) return; UITouch *t = ts.anyObject; _finger = t; _startX = _fingerX = [t locationInView:self].x; _down = YES; if (NTSet.haptics) [_click prepare]; [self run]; }
- (void)touchesMoved:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e {
    UITouch *t = _finger; if (!t || ![ts containsObject:t]) return; CGFloat x = [t locationInView:self].x; if (!_drag) { if (fabs(x - _startX) < 7) return; _drag = YES; } _fingerX = x; _goal = [self positionAt:x]; [self run];
}
- (void)touchesEnded:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e {
    UITouch *t = _finger; if (!t || ![ts containsObject:t]) return; CGFloat x = [t locationInView:self].x; BOOL moved = _drag; NSInteger to; if (moved) to = lround(_goal); else { to = 0; CGFloat best = CGFLOAT_MAX, px = x - _pill.frame.origin.x; for (NSUInteger i = 0; i < _tabs.count; i++) { CGRect r = _tabs[i].box.frame; CGFloat d = px < CGRectGetMinX(r) ? CGRectGetMinX(r) - px : px > CGRectGetMaxX(r) ? px - CGRectGetMaxX(r) : 0; if (d < best) { best = d; to = i; } } }
    _finger = nil; _drag = _down = NO; [self pick:MAX(0, MIN((NSInteger)_tabs.count - 1, to))];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e { if (![ts containsObject:_finger]) return; _finger = nil; _drag = _down = NO; [self glide:MAX(0, _index)]; }
- (void)pick:(NSInteger)i {      // through the app's own button, so whatever the app does on a tap still happens
    NTTab *t = _tabs[i]; if (NTSet.haptics && i != _index) [_click selectionChanged]; NSInteger was = _index; _index = i; [self glide:i]; UIControl *b = t.button ?: NTButton(t.item);
    if (b) { [b sendActionsForControlEvents:UIControlEventTouchDown]; [b sendActionsForControlEvents:UIControlEventTouchUpInside]; } else if ([_bar.delegate respondsToSelector:@selector(tabBar:didSelectItem:)]) { _bar.selectedItem = t.item; [_bar.delegate tabBar:_bar didSelectItem:t.item]; }
    __weak NTBar *me = self; (void)was; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [me sync]; });      // if the app said no, the gel goes back
}
- (NSArray *)accessibilityElements { return [_tabs valueForKey:@"box"]; }
@end

BOOL NTWants(UITabBar *bar) {
    if (!NTSet.on || bar.items.count < 2 || bar.items.count > 7 || bar.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPhone || bar.itemPositioning == UITabBarItemPositioningCentered) return NO; for (UITabBarItem *i in bar.items) if (NTButton(i)) return YES; return NO;
}
