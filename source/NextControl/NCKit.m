// Drawing shared by the four designs: glossy plates, icons, buttons, sliders and the stage they stand on.
#import "NC.h"
#import "NCIcons.h"

UIColor *NCHex(uint32_t c, CGFloat a) { return [UIColor colorWithRed:(c >> 16 & 255) / 255.0 green:(c >> 8 & 255) / 255.0 blue:(c & 255) / 255.0 alpha:a]; }
NCHue NCHueNamed(NSString *n) {
    if ([n isEqual:@"sky"]) return (NCHue){ 0x7fd0ff, 0x1577e6, 0x0d5cc4, 0x146ee6 }; if ([n isEqual:@"green"]) return (NCHue){ 0x8ff0b4, 0x13984f, 0x0c7a3f, 0x14a055 }; if ([n isEqual:@"amber"]) return (NCHue){ 0xffd27a, 0xc96a00, 0xa95400, 0xdc8214 };
    if ([n isEqual:@"violet"]) return (NCHue){ 0xc9a8ff, 0x7440de, 0x5a2bc0, 0x7846e1 }; if ([n isEqual:@"coral"]) return (NCHue){ 0xff9c86, 0xd8402c, 0xb52a1c, 0xe14632 }; return (NCHue){ 0x86f0ea, 0x0b8a93, 0x066e78, 0x1496a0 };
}
BOOL NCIsDay(void) {
    static BOOL board; static dispatch_once_t once; dispatch_once(&once, ^{ board = [NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.springboard"]; }); NSInteger s = board ? NCNum(NCGet(NSClassFromString(@"UIUserInterfaceStyleArbiter"), @"sharedInstance"), @"currentStyle", 0) : 0; if (s == 1 || s == 2) return s == 1;      // SpringBoard decides it itself
    return UIScreen.mainScreen.traitCollection.userInterfaceStyle != UIUserInterfaceStyleDark; }
UIBezierPath *NCIcon(NSString *key, CGFloat size) {
    static NSDictionary *paths; if (!paths) paths = NCIconPaths(); NSString *d = paths[key] ?: paths[@"mod"]; UIBezierPath *p = [UIBezierPath bezierPath]; const char *s = d.UTF8String; char *e; CGFloat k = size / 24;
    while (*s) {
        char c = *s++; if (c == 'Z') { [p closePath]; continue; } CGFloat v[6] = {0}; int n = c == 'C' ? 6 : 2; for (int i = 0; i < n; i++) { v[i] = strtod(s, &e) * k; s = e; }
        if (c == 'M') [p moveToPoint:CGPointMake(v[0], v[1])]; else if (c == 'L') [p addLineToPoint:CGPointMake(v[0], v[1])]; else if (c == 'C') [p addCurveToPoint:CGPointMake(v[4], v[5]) controlPoint1:CGPointMake(v[0], v[1]) controlPoint2:CGPointMake(v[2], v[3])];
    }
    return p;
}

#pragma mark - Plates

static CGGradientRef NCGradient(NCRamp r) {
    NSMutableArray *c = [NSMutableArray array]; CGFloat at[6]; for (int i = 0; i < r.n; i++) { [c addObject:(id)NCHex(r.c[i], r.a[i]).CGColor]; at[i] = r.at[i]; }
    CGColorSpaceRef s = CGColorSpaceCreateDeviceRGB(); CGGradientRef g = CGGradientCreateWithColors(s, (__bridge CFArrayRef)c, at); CGColorSpaceRelease(s); return g;
}
void NCSweep(CGContextRef c, CGRect r, NCRamp ramp) { CGGradientRef g = NCGradient(ramp); CGContextDrawLinearGradient(c, g, CGPointMake(0, CGRectGetMinY(r)), CGPointMake(0, CGRectGetMaxY(r)), kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation); CGGradientRelease(g); }
void NCBlob(CGContextRef c, CGFloat x, CGFloat y, CGFloat rx, CGFloat ry, uint32_t rgb, CGFloat alpha, CGFloat end) {
    if (rx <= 0 || ry <= 0) return; CGGradientRef g = NCGradient((NCRamp){ 2, { rgb, rgb }, { alpha, 0 }, { 0, end } });
    CGContextSaveGState(c); CGContextTranslateCTM(c, x, y); CGContextScaleCTM(c, rx, ry); CGContextDrawRadialGradient(c, g, CGPointZero, 0, CGPointZero, 1, 0); CGContextRestoreGState(c); CGGradientRelease(g);
}
static CGFloat NCPad(NCPlate p) { return p.glowA > 0 ? ceil(p.glowB * 1.2 + fabs(p.glowY)) : 0; }
static UIBezierPath *NCAround(UIBezierPath *shape, CGRect r) { UIBezierPath *p = [UIBezierPath bezierPathWithRect:CGRectInset(r, -60, -60)]; [p appendPath:shape]; p.usesEvenOddFillRule = YES; return p; }
static void NCInner(CGContextRef c, UIBezierPath *shape, CGRect r, CGFloat dy, CGFloat blur, UIColor *color) {
    CGContextSaveGState(c); [shape addClip]; CGContextSetShadowWithColor(c, CGSizeMake(0, dy), blur, color.CGColor); [UIColor.blackColor setFill]; [NCAround(shape, r) fill]; CGContextRestoreGState(c);
}
UIImage *NCPaint(NCPlate p) {
    static NSCache *cache; if (!cache) cache = [NSCache new];
    NSMutableString *key = [NSMutableString stringWithFormat:@"%.2f %.2f %.1f|%.2f %.2f %.2f %.2f %d|%.2f %.2f %.2f %.2f|%x %.2f|%x %.2f %.1f %.1f|", p.size.width, p.size.height, p.radius, p.gloss, p.glossW, p.glossH, p.glossY, p.band, p.topLine, p.rim, p.lift, p.sink, p.edge, p.edgeA, p.glow, p.glowA, p.glowY, p.glowB];
    for (int i = 0; i < p.fill.n; i++) [key appendFormat:@"%x %.2f %.2f ", p.fill.c[i], p.fill.a[i], p.fill.at[i]];
    UIImage *have = [cache objectForKey:key]; if (have) return have;
    CGFloat pad = NCPad(p), w = p.size.width, h = p.size.height; UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat]; f.opaque = NO; f.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIImage *out = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w + 2 * pad, h + 2 * pad) format:f] imageWithActions:^(UIGraphicsImageRendererContext *x) {
        CGContextRef c = x.CGContext; CGRect r = CGRectMake(pad, pad, w, h); CGFloat round = MIN(p.radius, MIN(w, h) / 2); CGPathRef path = CGPathCreateWithRoundedRect(r, round, round, NULL); UIBezierPath *shape = [UIBezierPath bezierPathWithCGPath:path]; CGPathRelease(path);      // UIKit's own turns a tile with big corners into a circle
        if (p.glowA > 0) { CGContextSaveGState(c); [NCAround(shape, r) addClip]; CGContextSetShadowWithColor(c, CGSizeMake(0, p.glowY), p.glowB, NCHex(p.glow, p.glowA).CGColor); [UIColor.blackColor setFill]; [shape fill]; CGContextRestoreGState(c); }
        CGContextSaveGState(c); [shape addClip]; if (p.fill.n) NCSweep(c, r, p.fill);
        if (p.gloss > 0) NCBlob(c, pad + w / 2, pad + h * p.glossY, w * p.glossW, h * p.glossH, 0xffffff, p.gloss, 1);
        if (p.band) NCSweep(c, r, (NCRamp){ 5, { 0xffffff, 0xffffff, 0xffffff, 0xffffff, 0xffffff }, { .7, .16, .06, 0, 0 }, { 0, MIN(.4, 7 / h), .48, .5, 1 } });
        CGContextRestoreGState(c);
        if (p.lift > 0) NCInner(c, shape, r, -MIN(9, h * .12), MIN(16, h * .2), NCHex(0xffffff, p.lift)); if (p.sink > 0) NCInner(c, shape, r, 5, 10, NCHex(0, p.sink));
        if (p.topLine > 0) NCInner(c, shape, r, 1, 0, NCHex(0xffffff, p.topLine)); if (p.rim > 0) { CGContextSaveGState(c); [shape addClip]; shape.lineWidth = 2; [NCHex(0xffffff, p.rim) setStroke]; [shape stroke]; CGContextRestoreGState(c); }
        if (p.edgeA > 0) { CGContextSaveGState(c); [shape addClip]; shape.lineWidth = 2; [NCHex(p.edge, p.edgeA) setStroke]; [shape stroke]; CGContextRestoreGState(c); }
    }];
    [cache setObject:out forKey:key]; return out;
}
void NCPut(UIImageView *v, NCPlate p, CGRect r) { p.size = r.size; CGFloat pad = NCPad(p); v.image = NCPaint(p); v.bounds = CGRectMake(0, 0, r.size.width + 2 * pad, r.size.height + 2 * pad); v.center = CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)); }

#pragma mark - Controls

@interface NCButton () <UIGestureRecognizerDelegate> @end
static UIView *NCBadge(BOOL plus) {
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 22, 22)]; v.userInteractionEnabled = NO; UIImageView *i = [UIImageView new]; NCHue h = NCHueNamed(plus ? @"green" : @"coral"); NCPut(i, (NCPlate){ .radius = 11, .fill = { 3, { h.light, h.main, h.deep }, { 1, 1, 1 }, { 0, .5, 1 } }, .topLine = .8, .glow = 0, .glowA = .4, .glowY = 2, .glowB = 5 }, v.bounds); [v addSubview:i];
    CAShapeLayer *l = [CAShapeLayer layer]; UIBezierPath *p = [UIBezierPath bezierPath]; CGFloat d = plus ? 4.4 : 3.4; [p moveToPoint:CGPointMake(11 - d, plus ? 11 : 11 - d)]; [p addLineToPoint:CGPointMake(11 + d, plus ? 11 : 11 + d)]; [p moveToPoint:CGPointMake(plus ? 11 : 11 + d, 11 - d)]; [p addLineToPoint:CGPointMake(plus ? 11 : 11 - d, 11 + d)]; l.path = p.CGPath; l.strokeColor = UIColor.whiteColor.CGColor; l.lineWidth = 2.2; l.lineCap = kCALineCapRound; [v.layer addSublayer:l]; return v;
}
@implementation NCButton { CAShapeLayer *_line; UIImageView *_picture; UIView *_badge; }
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame]; _plate = [UIImageView new]; [self addSubview:_plate]; _line = [CAShapeLayer layer]; _line.fillColor = nil; _line.lineCap = kCALineCapRound; _line.lineJoin = kCALineJoinRound; _line.actions = @{ @"path": NSNull.null, @"bounds": NSNull.null, @"position": NSNull.null }; [self.layer addSublayer:_line];
    _picture = [UIImageView new]; _picture.contentMode = UIViewContentModeScaleAspectFit; [self addSubview:_picture]; [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]; g.minimumPressDuration = .45; [self addGestureRecognizer:g]; self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton; return self;
}
- (void)icon:(NSString *)key size:(CGFloat)size at:(CGPoint)center {
    CGRect r = CGRectMake(center.x - size / 2, center.y - size / 2, size, size); BOOL own = _item.image != nil; _picture.hidden = !own; _line.hidden = own; if (own) { _picture.image = _item.image; _picture.frame = r; return; }
    _line.frame = r; _line.path = NCIcon(key, size).CGPath; _line.lineWidth = size / 12;
}
- (void)tint:(UIColor *)color { _line.strokeColor = color.CGColor; _picture.tintColor = color; }
- (void)setOn:(BOOL)on {
    BOOL live = self.window && _on != on && _plate.image; if (live) { CATransition *t = [CATransition animation]; t.duration = .24; t.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]; [_plate.layer addAnimation:t forKey:@"change"]; [self pop:on ? .84 : .94 after:0]; }
    _on = on; if (_dress) _dress(self, on); self.accessibilityLabel = _item.name; self.accessibilityValue = on ? @"On" : nil; }
- (void)pop:(CGFloat)from after:(CFTimeInterval)delay {      // on top of whatever else moves it
    CASpringAnimation *a = [CASpringAnimation animationWithKeyPath:@"transform.scale"]; a.additive = NO; a.fromValue = @(from); a.toValue = @1; a.mass = 1; a.stiffness = 420; a.damping = 20; a.duration = a.settlingDuration; a.beginTime = delay ? CACurrentMediaTime() + delay : 0; a.fillMode = kCAFillModeBackwards;
    if (@available(iOS 15.0, *)) a.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120); [_plate.layer addAnimation:a forKey:@"pop"]; [_line addAnimation:a forKey:@"pop"]; [_picture.layer addAnimation:a forKey:@"pop"];
}
- (void)setCross:(void (^)(void))cross {
    _cross = [cross copy]; NSArray<CALayer *> *parts = @[_plate.layer, _line, _picture.layer]; if (!cross) { UIView *b = _badge; _badge = nil; [UIView animateWithDuration:.2 animations:^{ b.transform = CGAffineTransformMakeScale(.1, .1); b.alpha = 0; } completion:^(__unused BOOL f) { [b removeFromSuperview]; }]; for (CALayer *l in parts) [l removeAnimationForKey:@"shake"]; return; }
    if (_badge) return; _badge = NCBadge(NO); _badge.center = CGPointMake(_corner.x + 6, _corner.y + 6); [self addSubview:_badge]; _badge.transform = CGAffineTransformMakeScale(.1, .1); UIView *b = _badge; [UIView animateWithDuration:.35 delay:0 usingSpringWithDamping:.6 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ b.transform = CGAffineTransformIdentity; } completion:nil];
    if (UIAccessibilityIsReduceMotionEnabled()) return; CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"]; a.fromValue = @(-.03); a.toValue = @(.03); a.duration = .15; a.autoreverses = YES; a.repeatCount = HUGE_VALF; a.timeOffset = arc4random_uniform(300) / 1000.0; a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut]; for (CALayer *l in parts) [l addAnimation:a forKey:@"shake"];
}
- (void)tapped { if (_cross) { _cross(); return; } if (_tap) _tap(); else if (_item) [NCSystem.shared tap:_item]; }
- (void)held:(UILongPressGestureRecognizer *)g { if (g.state == UIGestureRecognizerStateBegan && (_item || _more) && !_cross) { self.highlighted = NO; [self cancelTrackingWithEvent:nil]; if (_more) _more(); else [NCSystem.shared hold:_item]; } }
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; [UIView animateWithDuration:h ? .1 : .3 delay:0 usingSpringWithDamping:h ? 1 : .55 initialSpringVelocity:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ self.transform = h ? CGAffineTransformMakeScale(.92, .92) : CGAffineTransformIdentity; } completion:nil]; }
@end

CGFloat NCStretch(CGFloat over, CGFloat most) { CGFloat o = fabs(over); return copysign(most * (1 - 1 / (o * .55 / most + 1)), over); }

static const NSTimeInterval Hold = .42;
@implementation NCSlide { float _from; NSInteger _step; CGPoint _start; CGFloat _over; __weak UITouch *_finger; BOOL _dragged; UIViewPropertyAnimator *_grower; }
- (instancetype)initWithFrame:(CGRect)frame { self = [super initWithFrame:frame]; _travel = frame.size.height; _swell = 1.13; _pivot = CGPointMake(.5, .5); self.exclusiveTouch = YES; self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitAdjustable; return self; }
- (void)setValue:(float)v {      // from outside: glides there, and never fights the finger
    v = MAX(0, MIN(1, v)); if (_held || fabsf(v - _value) < .002) return; _value = v; if (!_show) return;
    if (!self.window) { _show(v); return; } [UIView animateWithDuration:.45 delay:0 usingSpringWithDamping:.86 initialSpringVelocity:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ self->_show(v); } completion:nil];
}
- (void)setShow:(void (^)(float))show { _show = [show copy]; if (show) show(_value); }
- (void)give:(CGFloat)over { if (over == _over) return; _over = over; if (_past) { _past(over); return; } CGFloat h = self.bounds.size.height, s = NCStretch(over, 16) / h; self.transform = CGAffineTransformTranslate(CGAffineTransformMakeScale(1 - fabs(s) * .35, 1 + fabs(s)), 0, -s * h / 2 / (1 + fabs(s))); }
- (void)touchesBegan:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if (_finger) return; UITouch *f = t.anyObject; _finger = f; _held = YES; _start = [f locationInView:self.superview]; _from = _value; _step = lroundf(_value * 20); NCBump(UIImpactFeedbackStyleSoft); if (_longer) { [self grow]; [self performSelector:@selector(still) withObject:nil afterDelay:Hold]; } }
- (void)grow {      // swells under the finger all the way to the moment its panel comes out of it
    CGFloat k = _swell; CGSize z = self.bounds.size; CGAffineTransform big = CGAffineTransformScale(CGAffineTransformMakeTranslation((_pivot.x - .5) * z.width * (1 - k), (_pivot.y - .5) * z.height * (1 - k)), k, k); self.layer.zPosition = 5;
    _grower = [[UIViewPropertyAnimator alloc] initWithDuration:Hold controlPoint1:CGPointMake(.3, .3) controlPoint2:CGPointMake(.7, 1) animations:^{ self.transform = big; }]; _grower.userInteractionEnabled = YES; [_grower startAnimation];
}
- (void)calm {      // and settles back when it becomes a drag or a short touch
    if (!_grower) return; if (_grower.state == UIViewAnimatingStateActive) [_grower stopAnimation:YES]; _grower = nil; [UIView animateWithDuration:.42 delay:0 usingSpringWithDamping:.55 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ self.transform = CGAffineTransformIdentity; } completion:^(__unused BOOL f) { if (!self->_grower) self.layer.zPosition = 0; }];
}
- (void)still { if (!_finger) return; NCBump(UIImpactFeedbackStyleHeavy); _longer(); [self letGo]; }      // the panel starts from the swollen size
- (void)touchesMoved:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e {
    UITouch *f = _finger; if (!f || ![t containsObject:f]) return; CGPoint p = [f locationInView:self.superview]; CGFloat d = _start.y - p.y + (_sideways ? p.x - _start.x : 0), raw = _from + d / _travel; float v = MAX(0, MIN(1, raw)); CGFloat over = (raw - v) * _travel; if (_longer) { if (hypot(p.x - _start.x, p.y - _start.y) < 7 && !_dragged) return; if (!_dragged) { _dragged = YES; [self calm]; [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(still) object:nil]; _start = p; return; } }
    if (over && fabs(over) < fabs(_over) - .5) { _start = p; _from = v; over = 0; }      // turning back answers at once, however far past the end the finger went
    if (v != _value) { _value = v; if (_show) _show(v); if (_moved) _moved(v); NSInteger s = lroundf(v * 20); if (v == 0 || v == 1) NCBump(UIImpactFeedbackStyleMedium); else if (s != _step) NCBump(UIImpactFeedbackStyleSoft); _step = s; } [self give:over];
}
- (void)letGo { [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(still) object:nil]; _finger = nil; _held = NO; _dragged = NO; [self calm]; if (_done) _done(); if (_over) [UIView animateWithDuration:.5 delay:0 usingSpringWithDamping:.55 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ [self give:0]; } completion:nil]; }
- (void)touchesEnded:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if ([t containsObject:_finger]) [self letGo]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if ([t containsObject:_finger]) [self letGo]; }
- (void)accessibilityIncrement { self.value = _value + .1; if (_moved) _moved(_value); }
- (void)accessibilityDecrement { self.value = _value - .1; if (_moved) _moved(_value); }
- (NSString *)accessibilityValue { return [NSString stringWithFormat:@"%.0f%%", _value * 100]; }
@end

@implementation NCGrid
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    if (g != self.panGestureRecognizer || !self.scrollEnabled) return [super gestureRecognizerShouldBegin:g]; CGPoint v = [self.panGestureRecognizer velocityInView:self]; CGFloat end = self.contentSize.height - self.bounds.size.height;
    if (v.y < 0 && -v.y > fabs(v.x) && self.contentOffset.y >= end - 1) return NO; return [super gestureRecognizerShouldBegin:g];
}
- (BOOL)touchesShouldCancelInContentView:(UIView *)v { return YES; }
@end

#pragma mark - A design

@implementation NCFace { NSMutableArray<NCSwitch *> *_others; }
+ (NSArray<NSString *> *)names { return @[@"Gel", @"Cockpit", @"Glass Racks", @"Halo"]; }
+ (NCFace *)style:(NSInteger)i { Class c = @[NCGel.class, NCCockpit.class, NCRacks.class, NCHalo.class][MAX(0, MIN(3, i))]; NCFace *f = [[c alloc] initWithFrame:CGRectMake(0, 0, 430, 932)]; return f; }
- (instancetype)initWithFrame:(CGRect)frame { self = [super initWithFrame:frame]; _buttons = [NSMutableArray array]; _others = [NSMutableArray array]; [self build]; [self refresh]; [self tick]; [self song]; return self; }
- (NCSystem *)sys { return NCSystem.shared; }
- (void)build {}
- (void)fill {}
- (BOOL)light { return NO; }
- (NCPlate)panel { return self.light ? (NCPlate){ .radius = 44, .fill = { 3, { 0xffffff, 0xeef1f6, 0xf8fafc }, { 1, 1, 1 }, { 0, .45, 1 } }, .topLine = 1, .edge = 0x1e2d4b, .edgeA = .12, .glow = 0x283c64, .glowA = .34, .glowY = -6, .glowB = 30 } : (NCPlate){ .radius = 44, .fill = { 3, { 0x3c4056, 0x20232f, 0x2a2d3b }, { 1, 1, 1 }, { 0, .4, 1 } }, .topLine = .6, .rim = .14, .glow = 0, .glowA = .55, .glowY = -6, .glowB = 30 }; }
- (NSString *)list { return [NSString stringWithFormat:@"gone.%lu", (unsigned long)[@[NCGel.class, NCCockpit.class, NCRacks.class, NCHalo.class] indexOfObject:self.class]]; }      // each design keeps its own
- (NSArray<NSString *> *)gone { NSArray *a = NCPref(self.list); return [a isKindOfClass:NSArray.class] ? a : @[]; }
- (NSArray<NCSwitch *> *)keep:(NSArray<NCSwitch *> *)all { NSArray *gone = self.gone; NSMutableArray *stay = [NSMutableArray array]; for (NCSwitch *w in all) [[gone containsObject:w.mark] ? _others : stay addObject:w]; return stay; }
- (NSArray<NCSwitch *> *)others { return _others.copy; }
- (void)refill { [_others removeAllObjects]; [self fill]; if (_editing) [self crosses]; }
- (void)crosses { __weak NCFace *me = self; for (NCButton *b in _buttons) if (b.loose) { NCSwitch *w = b.item; b.cross = _editing ? ^{ NCBump(UIImpactFeedbackStyleMedium); [me move:w away:YES]; } : nil; } }
- (void)setEditing:(BOOL)e {      // everything that stays put steps back
    _editing = e; [self crosses]; NSMutableArray *back = [NSMutableArray array]; for (UIView *v in self.subviews) { if (v.tag == 300 || v.tag == 99 || [v isKindOfClass:NCGrid.class]) continue; [back addObject:v]; }
    [UIView animateWithDuration:.28 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ for (UIView *v in back) v.alpha = e ? .34 : 1; } completion:nil];
}
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v = [super hitTest:p withEvent:e]; if (!_editing || !v) return v;
    for (UIView *u = v; u && u != self; u = u.superview) { if ([u isKindOfClass:NCButton.class]) return ((NCButton *)u).loose ? v : self; if ([u isKindOfClass:NCSlide.class]) return self; if ([u isKindOfClass:NCGrid.class] || u.tag == 99) return v; } return self;
}
- (void)move:(NCSwitch *)w away:(BOOL)away {
    NSMutableArray *gone = [self.gone mutableCopy]; if (!w) [gone removeAllObjects]; else { [gone removeObject:w.mark]; if (away) [gone addObject:w.mark]; }
    NSMutableDictionary<NSString *, NSValue *> *was = [NSMutableDictionary dictionary]; UIView *ghost = nil;
    for (NCButton *b in _buttons) if (b.loose) { CGPoint c = [b.superview convertPoint:b.center toView:self]; was[b.item.mark] = [NSValue valueWithCGPoint:c]; if (away && [b.item.mark isEqual:w.mark]) { ghost = [b snapshotViewAfterScreenUpdates:NO]; ghost.center = c; } }
    NCSetPref(self.list, gone); [self refill]; [self refresh]; if (ghost) { [self addSubview:ghost]; [UIView animateWithDuration:.24 animations:^{ ghost.transform = CGAffineTransformMakeScale(.2, .2); ghost.alpha = 0; } completion:^(__unused BOOL f) { [ghost removeFromSuperview]; }]; }
    NSMutableArray *all = [NSMutableArray array]; for (NCButton *b in _buttons) if (b.loose) { [all addObject:b]; NSValue *v = was[b.item.mark]; if (!v) { b.transform = CGAffineTransformMakeScale(.2, .2); b.alpha = 0; continue; } CGPoint from = [self convertPoint:v.CGPointValue toView:b.superview]; b.transform = CGAffineTransformMakeTranslation(from.x - b.center.x, from.y - b.center.y); }
    [UIView animateWithDuration:.5 delay:0 usingSpringWithDamping:.82 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ for (NCButton *b in all) { b.transform = CGAffineTransformIdentity; b.alpha = 1; } } completion:nil]; if (_moved) _moved();
}
- (void)tick {}
- (void)song {}
- (void)paint:(CGContextRef)c size:(CGSize)s {}
- (UIColor *)ink { return UIColor.whiteColor; }
- (void)place:(UIView *)v open:(CGFloat)p { CGFloat y = v.center.y / 932; v.transform = p == 1 ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0, -(1 - p) * (24 + 150 * y)); }      // lower parts have further to come
- (void)arrive { for (NCButton *b in _buttons) if (b.item) { CGPoint c = [b.superview convertPoint:b.center toView:self]; [b pop:.7 after:.02 + c.y / 932 * .16 + c.x / 430 * .05]; } }
- (void)refresh { for (NCButton *b in _buttons) if (b.item) { BOOL on = [[self.sys state:b.item] boolValue]; if (on != b.on || !b.plate.image) b.on = on; } }
- (UIFont *)font:(CGFloat)size bold:(BOOL)bold { UIFont *f = [UIFont systemFontOfSize:size weight:bold ? UIFontWeightBold : UIFontWeightSemibold]; UIFontDescriptor *d = [f.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded]; return d ? [UIFont fontWithDescriptor:d size:size] : f; }
- (UILabel *)text:(NSString *)t size:(CGFloat)size bold:(BOOL)bold at:(CGRect)r align:(NSTextAlignment)a in:(UIView *)v { UILabel *l = [[UILabel alloc] initWithFrame:r]; l.text = t; l.font = [self font:size bold:bold]; l.textColor = self.ink; l.textAlignment = a; l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = .7; [v addSubview:l]; return l; }
- (NCButton *)add:(NCSwitch *)w at:(CGRect)r in:(UIView *)v dress:(void (^)(NCButton *, BOOL))dress { NCButton *b = [[NCButton alloc] initWithFrame:r]; b.item = w; b.dress = dress; [v addSubview:b]; [_buttons addObject:b]; return b; }
- (NCButton *)plain:(NSString *)icon size:(CGFloat)size color:(UIColor *)color at:(CGRect)r in:(UIView *)v tap:(void (^)(void))tap {
    NCButton *b = [[NCButton alloc] initWithFrame:r]; b.tap = tap; [v addSubview:b]; UIImageView *i = [[UIImageView alloc] initWithFrame:b.bounds]; i.contentMode = UIViewContentModeCenter; i.tintColor = color; i.image = [UIImage systemImageNamed:icon withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightBold]]; i.tag = 7; [b addSubview:i];
    b.accessibilityLabel = [icon hasPrefix:@"play"] ? @"Play or pause" : [icon hasPrefix:@"backward"] ? @"Previous track" : [icon hasPrefix:@"forward"] ? @"Next track" : icon; return b;
}
- (UIImageView *)plate:(NCPlate)p at:(CGRect)r in:(UIView *)v { UIImageView *i = [UIImageView new]; NCPut(i, p, r); [v addSubview:i]; return i; }
@end

#pragma mark - Others: the switches that were taken off

@interface NCOthers : UIView @property(nonatomic, copy) void (^picked)(NCSwitch *w); - (void)show:(NCFace *)face; @end
@implementation NCOthers
- (void)show:(NCFace *)face {      // 410 wide, as tall as it needs
    for (UIView *v in self.subviews.copy) [v removeFromSuperview]; NSArray<NCSwitch *> *all = face.others; NSUInteger rows = MAX(1, (all.count + 4) / 5); CGFloat tall = 72 + 84 * MIN(rows, 4) + 14; UIColor *ink = face.light ? NCHex(0x15171d, 1) : UIColor.whiteColor; __weak NCOthers *me = self;
    self.bounds = CGRectMake(0, 0, 410, tall); self.center = CGPointMake(215, 922 - tall / 2); [face plate:face.panel at:self.bounds in:self];
    UILabel *t = [face text:@"Others" size:21 bold:YES at:CGRectMake(24, 16, 180, 40) align:NSTextAlignmentLeft in:self]; t.textColor = ink;
    if (!all.count) { UILabel *n = [face text:@"Everything is on the page. Tap a cross to move a switch here." size:15 bold:NO at:CGRectMake(24, 62, 362, 60) align:NSTextAlignmentLeft in:self]; n.numberOfLines = 2; n.textColor = ink; return; }
    NCButton *back = [[NCButton alloc] initWithFrame:CGRectMake(270, 14, 120, 44)]; back.accessibilityLabel = @"Add all back"; back.tap = ^{ if (me.picked) me.picked(nil); }; [self addSubview:back]; UILabel *l = [face text:@"Add all back" size:15 bold:YES at:back.bounds align:NSTextAlignmentRight in:back]; l.textColor = NCHex(face.light ? 0x0b5fc2 : 0xa9e4ff, 1);
    NCGrid *g = [[NCGrid alloc] initWithFrame:CGRectMake(0, 62, 410, tall - 72)]; g.contentSize = CGSizeMake(410, 10 + 84 * rows); g.scrollEnabled = rows > 4; g.showsVerticalScrollIndicator = NO; g.delaysContentTouches = NO; [self addSubview:g];
    for (NSUInteger i = 0; i < all.count; i++) {
        NCSwitch *w = all[i]; NCButton *b = [[NCButton alloc] initWithFrame:CGRectMake(12 + 77.2 * (i % 5), 8 + 84 * (i / 5), 77.2, 74)]; b.item = w; b.tap = ^{ if (me.picked) me.picked(w); }; b.accessibilityLabel = [@"Add " stringByAppendingString:w.name]; [g addSubview:b]; NCPut(b.plate, NCGelPlate(nil, NO, NO, 26, face.light), CGRectMake(12.6, 0, 52, 52));
        [b tint:ink]; [b icon:w.key size:25 at:CGPointMake(38.6, 26)]; UILabel *n = [face text:w.name size:11.5 bold:NO at:CGRectMake(1, 57, 75.2, 15) align:NSTextAlignmentCenter in:b]; n.textColor = ink; UIView *p = NCBadge(YES); p.center = CGPointMake(18.6, 6); [b addSubview:p];
    }
}
@end

#pragma mark - Light: everything about the screen's light, opened by holding brightness

@interface NCLight : UIView @property(nonatomic) BOOL sound; - (void)show:(NCFace *)face; - (void)refresh; @end
@implementation NCLight { BOOL _noise; NCButton *_day, *_night; NSMutableArray<NCSlide *> *_tubes; NSMutableArray<NCButton *> *_rounds; NCFace *_face; }
- (NCSlide *)tube:(NSString *)name icon:(NSString *)icon x:(CGFloat)x fill:(NCRamp)fill {
    BOOL day = _face.light; NCSlide *s = [[NCSlide alloc] initWithFrame:CGRectMake(x, 92, 115, 230)]; s.layer.cornerRadius = 40; s.layer.cornerCurve = kCACornerCurveContinuous; s.clipsToBounds = YES; s.layer.borderWidth = 1; s.layer.borderColor = (day ? NCHex(0x1e2d4b, .18) : NCHex(0xffffff, .22)).CGColor; s.accessibilityLabel = name; [self addSubview:s];
    [_face plate:day ? (NCPlate){ .fill = { 3, { 0xdfe5ee, 0xf8fafc, 0xe6ebf2 }, { 1, 1, 1 }, { 0, .5, 1 } } } : (NCPlate){ .fill = { 2, { 0xffffff, 0xffffff }, { .1, .14 }, { 0, 1 } } } at:s.bounds in:s]; UIImageView *level = [_face plate:(NCPlate){ .fill = fill, .topLine = .8 } at:s.bounds in:s]; [_face plate:(NCPlate){ .radius = 8, .fill = { 3, { 0xffffff, 0xffffff, 0xffffff }, { .62, .1, .25 }, { 0, .6, 1 } } } at:CGRectMake(13, 18, 15, 194) in:s];
    UIColor *off = day ? NCHex(0x15171d, 1) : UIColor.whiteColor, *deep = NCHex(0x2b2310, 1); UILabel *l = [_face text:@"" size:17 bold:YES at:CGRectMake(20, 16, 75, 24) align:NSTextAlignmentCenter in:s]; NCButton *i = [[NCButton alloc] initWithFrame:CGRectMake(41, 180, 33, 33)]; i.userInteractionEnabled = NO; [i icon:icon size:33 at:CGPointMake(16.5, 16.5)]; [s addSubview:i];
    s.show = ^(float v) { level.center = CGPointMake(57.5, 115 + 230 * (1 - v)); l.text = [NSString stringWithFormat:@"%.0f%%", v * 100]; l.textColor = v > .88 ? deep : off; [i tint:v > .17 ? deep : off]; }; s.done = ^{ [NCSystem.shared settle]; };
    UILabel *n = [_face text:name size:14 bold:YES at:CGRectMake(x - 4, 328, 123, 20) align:NSTextAlignmentCenter in:self]; n.textColor = off; [_tubes addObject:s]; return s;
}
- (void)show:(NCFace *)face {
    _face = face; for (UIView *v in self.subviews.copy) [v removeFromSuperview]; _tubes = [NSMutableArray array]; _rounds = [NSMutableArray array]; BOOL day = face.light; UIColor *ink = day ? NCHex(0x15171d, 1) : UIColor.whiteColor; if (_sound) { [self showSound]; return; } self.bounds = CGRectMake(0, 0, 398, 456); self.center = CGPointMake(215, 466); [face plate:face.panel at:self.bounds in:self]; NCSystem *y = NCSystem.shared;
    for (int i = 0; i < 2; i++) { NCButton *b = [[NCButton alloc] initWithFrame:CGRectMake(14 + 191 * i, 14, 179, 64)]; b.accessibilityLabel = i ? @"Dark mode" : @"Light mode"; b.tap = ^{ [y look:!i]; }; b.dress = ^(NCButton *x, BOOL on) { NCPut(x.plate, NCGelPlate(i ? @"violet" : @"amber", on, YES, 32, day), x.bounds); UIColor *c = on ? UIColor.whiteColor : ink; [x tint:c]; x.name.textColor = c; }; [self addSubview:b]; [b icon:i ? @"moon" : @"sun" size:27 at:CGPointMake(52, 32)]; b.name = [face text:i ? @"Dark" : @"Light" size:18 bold:YES at:CGRectMake(76, 0, 90, 64) align:NSTextAlignmentLeft in:b]; if (i) _night = b; else _day = b; }
    [self tube:@"Brightness" icon:@"sun" x:14 fill:(NCRamp){ 3, { 0xffe9a8, 0xffc33d, 0xffb21f }, { 1, 1, 1 }, { 0, .6, 1 } }].moved = ^(float v) { y.brightness = v; };
    [self tube:@"Warmth" icon:@"night" x:141.5 fill:(NCRamp){ 3, { 0xffd0a0, 0xff8f3a, 0xf5781e }, { 1, 1, 1 }, { 0, .6, 1 } }].moved = ^(float v) { y.warmth = v; };
    [self tube:@"White light" icon:@"dot" x:269 fill:(NCRamp){ 3, { 0xffffff, 0xdfe9f5, 0xc6d6e8 }, { 1, 1, 1 }, { 0, .6, 1 } }].moved = ^(float v) { y.white = v; };
    int i = 0; for (NCSwitch *w in [NCSwitch named:@"auto night tone white"]) { NCButton *b = [[NCButton alloc] initWithFrame:CGRectMake(14 + 92.5 * i++, 362, 92.5, 80)]; b.item = w; b.tap = ^{ [y tap:w]; }; b.dress = ^(NCButton *x, BOOL on) { NCPut(x.plate, NCGelPlate(x.item.hue, on, NO, 28, day), CGRectMake(18.25, 0, 56, 56)); [x tint:on ? UIColor.whiteColor : ink]; }; [self addSubview:b]; [b icon:w.key size:27 at:CGPointMake(46.25, 28)]; [face text:w.name size:12.5 bold:YES at:CGRectMake(0, 61, 92.5, 17) align:NSTextAlignmentCenter in:b].textColor = ink; [_rounds addObject:b]; }
    [self refresh];
}
- (NCButton *)round:(NCSwitch *)w x:(CGFloat)x width:(CGFloat)wide ink:(UIColor *)ink day:(BOOL)day {
    NCButton *b = [[NCButton alloc] initWithFrame:CGRectMake(x, 362, wide, 80)]; b.item = w; b.tap = ^{ [NCSystem.shared tap:w]; }; b.dress = ^(NCButton *z, BOOL on) { NCPut(z.plate, NCGelPlate(z.item.hue, on, NO, 28, day), CGRectMake(wide / 2 - 28, 0, 56, 56)); [z tint:on ? UIColor.whiteColor : ink]; }; [self addSubview:b]; [b icon:w.key size:27 at:CGPointMake(wide / 2, 28)]; [_face text:w.name size:12.5 bold:YES at:CGRectMake(0, 61, wide, 17) align:NSTextAlignmentCenter in:b].textColor = ink; [_rounds addObject:b]; return b;
}
- (void)showSound {      // the same panel for sound: where it plays, the three volumes, and headphones
    NCSystem *y = NCSystem.shared; NCFace *face = _face; BOOL day = face.light; UIColor *ink = day ? NCHex(0x15171d, 1) : UIColor.whiteColor; self.bounds = CGRectMake(0, 0, 398, 456); self.center = CGPointMake(215, 466); [face plate:face.panel at:self.bounds in:self];
    NCButton *o = [[NCButton alloc] initWithFrame:CGRectMake(14, 14, 179, 64)]; o.accessibilityLabel = @"Sound output"; o.tap = ^{ [y pickOutput]; }; o.more = ^{ [y hold:[NCSwitch named:y.outputLeft ? @"bt" : @"mute"].firstObject]; }; NCPut(o.plate, NCGelPlate(nil, NO, YES, 32, day), o.bounds); [o tint:ink]; [self addSubview:o]; [o icon:@"out" size:27 at:CGPointMake(34, 32)]; o.name = [face text:y.output size:16 bold:YES at:CGRectMake(56, 0, 112, 64) align:NSTextAlignmentLeft in:o]; o.name.textColor = ink; o.sub = [face text:@"" size:12.5 bold:NO at:CGRectMake(56, 34, 112, 17) align:NSTextAlignmentLeft in:o]; o.sub.textColor = ink; _day = o; _noise = y.canCancelNoise;
    NCSwitch *bell = [NCSwitch named:@"bell"].firstObject; NCButton *q = [[NCButton alloc] initWithFrame:CGRectMake(205, 14, 179, 64)]; q.item = bell; q.tap = ^{ [y tap:bell]; }; q.dress = ^(NCButton *x, BOOL on) { NCPut(x.plate, NCGelPlate(@"coral", on, YES, 32, day), x.bounds); UIColor *c = on ? UIColor.whiteColor : ink; [x tint:c]; x.name.textColor = c; }; [self addSubview:q]; [q icon:@"bell" size:27 at:CGPointMake(48, 32)]; q.name = [face text:@"Silent" size:18 bold:YES at:CGRectMake(72, 0, 96, 64) align:NSTextAlignmentLeft in:q]; [_rounds addObject:q];
    [self tube:@"Media" icon:@"vol" x:14 fill:(NCRamp){ 3, { 0xb6f7ff, 0x45d6ea, 0x2cc3da }, { 1, 1, 1 }, { 0, .6, 1 } }].moved = ^(float v) { y.volume = v; };
    [self tube:@"Ringer" icon:@"bell" x:141.5 fill:(NCRamp){ 3, { 0xffd0c4, 0xff9079, 0xf4705a }, { 1, 1, 1 }, { 0, .6, 1 } }].moved = ^(float v) { y.ringing = v; };
    [self tube:@"Calls" icon:@"call" x:269 fill:(NCRamp){ 3, { 0xc4f7d6, 0x67d994, 0x46c57a }, { 1, 1, 1 }, { 0, .6, 1 } }].moved = ^(float v) { y.calls = v; };
    NSArray<NCSwitch *> *all = [NCSwitch named:y.canCancelNoise ? @"mute nc1 nc3 nc2" : @"mute music"]; CGFloat wide = 370.0 / MAX(3, all.count), x = 199 - wide * all.count / 2; for (NCSwitch *w in all) { [self round:w x:x width:wide ink:ink day:day]; x += wide; } [self refresh];
}
- (void)refresh {
    if (_sound) { NCSystem *y = NCSystem.shared; if (_tubes.count < 3) return; if (_noise != y.canCancelNoise) { [self show:_face]; return; }      // headphones came or went while it was open
        _tubes[0].value = y.volume; _tubes[1].value = y.ringing; _tubes[2].value = y.calls; _day.name.text = y.output; _day.sub.text = y.outputLeft ? [NSString stringWithFormat:@"Battery %ld%%", (long)y.outputLeft] : @""; _day.name.frame = y.outputLeft ? CGRectMake(56, 13, 112, 21) : CGRectMake(56, 0, 112, 64); for (NCButton *b in _rounds) { BOOL on = [[y state:b.item] boolValue]; if (on != b.on || !b.plate.image) b.on = on; } return; }
    NCSystem *y = NCSystem.shared; BOOL day = NCIsDay(); if (_day.on != day || !_day.plate.image) _day.on = day; if (_night.on == day || !_night.plate.image) _night.on = !day; _tubes[0].value = y.brightness; _tubes[1].value = y.warmth; _tubes[2].value = y.white; for (NCButton *b in _rounds) { BOOL on = [[y state:b.item] boolValue]; if (on != b.on || !b.plate.image) b.on = on; }
}
@end

#pragma mark - The stage

@interface NCStage () <UIGestureRecognizerDelegate> @end
static const CGFloat Pull = 250;      // points of finger travel from closed to open
@implementation NCStage { UIImageView *_back; UIView *_hold; UILabel *_note; NSUInteger _notes, _runs; CGSize _painted; CGFloat _open, _away; BOOL _moving, _passed, _day, _sound; NCButton *_done, *_plus; NCOthers *_sheet; NCLight *_light; UIView *_veil, *_ghost; CGRect _from; CGAffineTransform _small; }
- (instancetype)initWithStyle:(NSInteger)style {
    self = [super initWithFrame:UIScreen.mainScreen.bounds]; _back = [UIImageView new]; [self addSubview:_back]; _hold = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 430, 932)]; _hold.layer.allowsGroupOpacity = NO; _open = 1; [self addSubview:_hold];
    _note = [UILabel new]; _note.numberOfLines = 0; _note.textAlignment = NSTextAlignmentCenter; _note.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]; _note.textColor = UIColor.whiteColor; _note.backgroundColor = [UIColor colorWithWhite:.06 alpha:.94]; _note.layer.cornerRadius = 22; _note.layer.cornerCurve = kCACornerCurveContinuous; _note.clipsToBounds = YES; _note.alpha = 0; [self addSubview:_note];
    UIPanGestureRecognizer *p = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pulled:)]; p.delegate = self; [self addGestureRecognizer:p]; UITapGestureRecognizer *t = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(empty)]; t.delegate = self; [self addGestureRecognizer:t];
    UILongPressGestureRecognizer *l = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(edit:)]; l.minimumPressDuration = .5; l.delegate = self; [self addGestureRecognizer:l]; _style = -1; self.style = style; return self;
}
- (void)setStyle:(NSInteger)style { style = MAX(0, MIN(3, style)); if (style == _style) return; self.editing = NO; _style = style; _day = NCIsDay(); [_face removeFromSuperview]; _face = [NCFace style:style]; [_hold insertSubview:_face atIndex:0]; __weak NCStage *me = self; _face.openLight = ^(NCSlide *from) { [me openLightFrom:from sound:NO]; }; _face.openSound = ^(NCSlide *from) { [me openLightFrom:from sound:YES]; }; if (_lightOpen) { _veil.backgroundColor = self.veilColor; [_light show:_face]; } _painted = CGSizeZero; [self setNeedsLayout]; }

- (void)refresh { [self checkDay]; [_face refresh]; [_light refresh]; }
- (UIColor *)veilColor { return _face.light ? NCHex(0xf0f3f8, .84) : NCHex(0x07090f, .78); }
- (void)openLightFrom:(UIView *)v sound:(BOOL)sound { _sound = sound; _from = [v convertRect:v.bounds toView:_hold]; _ghost = [v snapshotViewAfterScreenUpdates:NO]; self.lightOpen = YES; _ghost = nil; }
- (void)setLightOpen:(BOOL)o {      // grows out of the slider that was held, and goes back into it
    if (o == _lightOpen) return; _lightOpen = o; NCLight *p = _light; UIView *veil = _veil, *ghost = _ghost; CGAffineTransform small = _small;
    if (!o) { _light = nil; _veil = nil; [UIView animateWithDuration:.26 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{ veil.alpha = 0; p.alpha = 0; p.transform = small; } completion:^(__unused BOOL f) { [p removeFromSuperview]; [veil removeFromSuperview]; }]; return; }
    self.editing = NO; _veil = veil = [[UIView alloc] initWithFrame:CGRectMake(-200, -200, 830, 1332)]; veil.backgroundColor = self.veilColor; veil.alpha = 0; [_hold addSubview:veil]; _light = p = [NCLight new]; p.sound = _sound; [p show:_face]; [_hold addSubview:p]; CGSize b = p.bounds.size, f = _from.size; if (f.width < 1 || f.height < 1) { f = CGSizeMake(88, 137); _from = CGRectMake(171, 397, 88, 137); }
    _small = small = CGAffineTransformScale(CGAffineTransformMakeTranslation(CGRectGetMidX(_from) - p.center.x, CGRectGetMidY(_from) - p.center.y), f.width / b.width, f.height / b.height); p.transform = small; p.alpha = 0; if (ghost) { ghost.frame = _from; ghost.userInteractionEnabled = NO; [_hold addSubview:ghost]; }      // the slider itself stretches into the panel
    [UIView animateWithDuration:.16 delay:.03 options:UIViewAnimationOptionAllowUserInteraction animations:^{ p.alpha = 1; } completion:nil]; [UIView animateWithDuration:.2 delay:.05 options:UIViewAnimationOptionAllowUserInteraction animations:^{ ghost.alpha = 0; } completion:^(__unused BOOL done) { [ghost removeFromSuperview]; }]; [UIView animateWithDuration:.26 animations:^{ veil.alpha = 1; }];
    [UIView animateWithDuration:.52 delay:0 usingSpringWithDamping:.72 initialSpringVelocity:.6 options:UIViewAnimationOptionAllowUserInteraction animations:^{ p.transform = CGAffineTransformIdentity; ghost.center = p.center; ghost.transform = CGAffineTransformMakeScale(b.width / f.width, b.height / f.height); } completion:nil];
}
- (void)checkDay {
    BOOL d = NCIsDay(); if (d == _day) return; _day = d; if (_style != 0) return; UIView *old = _open > .5 && self.window ? [self snapshotViewAfterScreenUpdates:NO] : nil; if (old) [self addSubview:old]; self.editing = NO; _style = -1; [UIView performWithoutAnimation:^{ self.style = 0; [self layoutIfNeeded]; }];
    [UIView animateWithDuration:.4 animations:^{ old.alpha = 0; } completion:^(__unused BOOL f) { [old removeFromSuperview]; }];
}
// Edit mode: crosses on the lower switches, Done and + in the corners. In normal use none of it is there.
- (void)setEditing:(BOOL)e {
    if (e == _editing) return; _editing = e; __weak NCStage *me = self; if (!e) self.othersOpen = NO; _face.moved = ^{ [me showOthers]; };
    if (e) {
        BOOL light = _face.light; UIColor *ink = light ? NCHex(0x15171d, 1) : UIColor.whiteColor; _done = [[NCButton alloc] initWithFrame:CGRectMake(20, 9, 84, 44)]; _done.accessibilityLabel = @"Done"; _done.tap = ^{ me.editing = NO; NCBump(UIImpactFeedbackStyleLight); };
        NCPlate p = light ? NCGelPlate(nil, NO, NO, 22, YES) : (NCPlate){ .radius = 22, .fill = { 3, { 0x5a5e70, 0x2b2e3a, 0x3c404e }, { 1, 1, 1 }, { 0, .5, 1 } }, .topLine = .65, .glow = 0, .glowA = .3, .glowY = 4, .glowB = 10 }; NCPut(_done.plate, p, _done.bounds); [_face text:@"Done" size:16 bold:YES at:_done.bounds align:NSTextAlignmentCenter in:_done].textColor = ink;
        _plus = [self->_face plain:@"plus" size:19 color:UIColor.whiteColor at:CGRectMake(366, 9, 44, 44) in:_hold tap:^{ me.othersOpen = !me.othersOpen; NCBump(UIImpactFeedbackStyleLight); }]; _plus.accessibilityLabel = @"Add a switch"; NCPut(_plus.plate, NCGelPlate(@"green", YES, NO, 22, NO), _plus.bounds); [_hold addSubview:_done];
        for (NCButton *b in @[_done, _plus]) { b.alpha = 0; b.transform = CGAffineTransformMakeScale(.4, .4); } [UIView animateWithDuration:.4 delay:0 usingSpringWithDamping:.7 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ for (NCButton *b in @[self->_done, self->_plus]) { b.alpha = 1; b.transform = CGAffineTransformIdentity; } } completion:nil];
    } else { NCButton *a = _done, *b = _plus; _done = _plus = nil; [UIView animateWithDuration:.2 animations:^{ a.alpha = b.alpha = 0; } completion:^(__unused BOOL f) { [a removeFromSuperview]; [b removeFromSuperview]; }]; }
    _face.editing = e;
}
- (void)showOthers { if (_sheet) [_sheet show:_face]; }
- (void)setOthersOpen:(BOOL)o {
    if (o == _othersOpen) return; _othersOpen = o; __weak NCStage *me = self;
    if (o) { _sheet = [NCOthers new]; [_hold addSubview:_sheet]; [_sheet show:_face]; _sheet.picked = ^(NCSwitch *w) { NCBump(UIImpactFeedbackStyleLight); [me.face move:w away:NO]; }; _sheet.transform = CGAffineTransformMakeTranslation(0, _sheet.bounds.size.height + 40); [UIView animateWithDuration:.45 delay:0 usingSpringWithDamping:.84 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_sheet.transform = CGAffineTransformIdentity; } completion:nil]; return; }
    NCOthers *s = _sheet; _sheet = nil; [UIView animateWithDuration:.26 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{ s.transform = CGAffineTransformMakeTranslation(0, s.bounds.size.height + 40); } completion:^(__unused BOOL f) { [s removeFromSuperview]; }];
}
- (CGFloat)fit { return MIN(self.bounds.size.width / 430, self.bounds.size.height / 932); }
- (void)layoutSubviews {
    [super layoutSubviews]; CGSize s = self.bounds.size; if (s.width < 10) return; _back.frame = self.bounds; _hold.bounds = CGRectMake(0, 0, 430, 932); _hold.center = CGPointMake(s.width / 2, s.height / 2); if (!_moving) [self open:_open];
    if (CGSizeEqualToSize(_painted, s)) return; _painted = s; NCFace *f = _face; UIGraphicsImageRendererFormat *m = [UIGraphicsImageRendererFormat preferredFormat]; m.opaque = YES; m.scale = 2; _back.image = [[[UIGraphicsImageRenderer alloc] initWithSize:s format:m] imageWithActions:^(UIGraphicsImageRendererContext *x) { [f paint:x.CGContext size:s]; }];
}
// 0 is closed and 1 is open. Past 1 the whole page gives a little.
- (void)open:(CGFloat)p {
    _open = p; CGFloat k = self.fit, in = MIN(1, p), over = MAX(0, p - 1) * Pull; _back.alpha = MIN(1, in * 1.7); _hold.alpha = MAX(0, MIN(1, in * 1.5 - .15)); CGFloat z = k * (.93 + .07 * in); _hold.transform = CGAffineTransformTranslate(CGAffineTransformMakeScale(z, z * (1 + NCStretch(over, 26) / 932)), 0, NCStretch(over, 26));
    for (UIView *v in _face.subviews) [_face place:v open:in];
}
- (void)follow { [_hold.layer removeAllAnimations]; _moving = NO; [self layoutIfNeeded]; [UIView performWithoutAnimation:^{ self.alpha = 1; [self open:0]; }]; }
- (void)pull:(CGFloat)d { _moving = NO; [self open:MAX(0, d / Pull)]; }
- (void)spring:(CGFloat)to speed:(CGFloat)speed time:(NSTimeInterval)time soft:(CGFloat)soft {
    _moving = YES; NSUInteger n = ++_runs; CGFloat gap = MAX(.08, fabs(to - _open));
    [UIView animateWithDuration:time delay:0 usingSpringWithDamping:soft initialSpringVelocity:MIN(12, fabs(speed) / Pull / gap) options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ [self open:to]; } completion:^(__unused BOOL f) { if (self->_runs == n) self->_moving = NO; }];
}
- (void)appear:(CGFloat)speed { if (_open < .6) [_face arrive]; [self spring:1 speed:speed time:.52 soft:.8]; }
- (void)vanish { self.editing = NO; self.lightOpen = NO; _note.alpha = 0; [self spring:0 speed:_away time:.34 soft:1]; _away = 0; }
- (void)say:(NSString *)text {
    NSUInteger n = ++_notes; _note.text = text; CGFloat w = MIN(self.bounds.size.width - 40, ceil([_note sizeThatFits:CGSizeMake(self.bounds.size.width - 80, 200)].width) + 40), h = MAX(44, ceil([_note sizeThatFits:CGSizeMake(w - 32, 200)].height) + 20); _note.frame = CGRectMake((self.bounds.size.width - w) / 2, 56, w, h); [self bringSubviewToFront:_note];
    [UIView animateWithDuration:.2 animations:^{ self->_note.alpha = 1; }]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2600 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (self->_notes == n) [UIView animateWithDuration:.3 animations:^{ self->_note.alpha = 0; }]; });
}
// Buttons, sliders, racks and the dial keep their own touches; the empty space around them is ours.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)t { if ([g isKindOfClass:UIPanGestureRecognizer.class]) { for (UIView *v = t.view; v && v != self; v = v.superview) if ([v isKindOfClass:NCSlide.class] || [v isKindOfClass:NCOthers.class] || [v isKindOfClass:NCLight.class] || v.tag == 99) return NO; return YES; } for (UIView *v = t.view; v && v != self; v = v.superview) if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:NCSlide.class] || [v isKindOfClass:NCOthers.class] || [v isKindOfClass:NCLight.class]) return NO; return YES; }
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g { if (![g isKindOfClass:UIPanGestureRecognizer.class] || g.view != self) return YES; CGPoint v = [(UIPanGestureRecognizer *)g velocityInView:self]; if (fabs(v.y) <= fabs(v.x) * 1.3) return NO;
    for (UIView *w = [self hitTest:[g locationInView:self] withEvent:nil]; w && w != self; w = w.superview) if ([w isKindOfClass:NCGrid.class] && ((NCGrid *)w).contentSize.height > w.bounds.size.height + 1) { NCGrid *n = (NCGrid *)w; return v.y < 0 && n.contentOffset.y >= n.contentSize.height - n.bounds.size.height - 1; }      // a longer list scrolls first, then the page follows
    return YES;
}
- (void)pulled:(UIPanGestureRecognizer *)g {      // the page follows the finger up to close, and gives a little when pulled down
    CGFloat y = [g translationInView:self].y, v = [g velocityInView:self].y; if (g.state == UIGestureRecognizerStateBegan) { [g setTranslation:CGPointZero inView:self]; _passed = NO; return; }
    if (g.state == UIGestureRecognizerStateChanged) { [self pull:Pull + (y < 0 ? y * .62 : y)]; BOOL past = y < -120; if (past != _passed) { _passed = past; NCBump(past ? UIImpactFeedbackStyleLight : UIImpactFeedbackStyleSoft); } return; }
    if (g.state != UIGestureRecognizerStateEnded && g.state != UIGestureRecognizerStateCancelled) return; if (g.state == UIGestureRecognizerStateEnded && v < 250 && (y < -120 || (y < -20 && v < -500))) { _away = v; if (_leave) _leave(); return; } [self spring:1 speed:v time:.5 soft:.74];
}
- (void)empty { if (_lightOpen) self.lightOpen = NO; else if (_othersOpen) self.othersOpen = NO; else if (_editing) self.editing = NO; else if (_leave) _leave(); }
- (void)edit:(UILongPressGestureRecognizer *)g { if (g.state == UIGestureRecognizerStateBegan && !_editing && !_lightOpen) { NCBump(UIImpactFeedbackStyleMedium); self.editing = YES; } }
@end
