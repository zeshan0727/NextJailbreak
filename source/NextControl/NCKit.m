// Drawing shared by the four designs: glossy plates, icons, buttons, sliders and the stage they stand on.
#import "NC.h"
#import "NCIcons.h"

UIColor *NCHex(uint32_t c, CGFloat a) { return [UIColor colorWithRed:(c >> 16 & 255) / 255.0 green:(c >> 8 & 255) / 255.0 blue:(c & 255) / 255.0 alpha:a]; }
NCHue NCHueNamed(NSString *n) {
    if ([n isEqual:@"sky"]) return (NCHue){ 0x7fd0ff, 0x1577e6, 0x0d5cc4, 0x146ee6 }; if ([n isEqual:@"green"]) return (NCHue){ 0x8ff0b4, 0x13984f, 0x0c7a3f, 0x14a055 }; if ([n isEqual:@"amber"]) return (NCHue){ 0xffd27a, 0xc96a00, 0xa95400, 0xdc8214 };
    if ([n isEqual:@"violet"]) return (NCHue){ 0xc9a8ff, 0x7440de, 0x5a2bc0, 0x7846e1 }; if ([n isEqual:@"coral"]) return (NCHue){ 0xff9c86, 0xd8402c, 0xb52a1c, 0xe14632 }; return (NCHue){ 0x86f0ea, 0x0b8a93, 0x066e78, 0x1496a0 };
}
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
    NSMutableString *key = [NSMutableString stringWithFormat:@"%.2f %.2f %.1f|%.2f %.2f %.2f %.2f %d|%.2f %.2f %.2f %.2f|%x %.2f %.1f %.1f|", p.size.width, p.size.height, p.radius, p.gloss, p.glossW, p.glossH, p.glossY, p.band, p.topLine, p.rim, p.lift, p.sink, p.glow, p.glowA, p.glowY, p.glowB];
    for (int i = 0; i < p.fill.n; i++) [key appendFormat:@"%x %.2f %.2f ", p.fill.c[i], p.fill.a[i], p.fill.at[i]];
    UIImage *have = [cache objectForKey:key]; if (have) return have;
    CGFloat pad = NCPad(p), w = p.size.width, h = p.size.height; UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat]; f.opaque = NO; f.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIImage *out = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w + 2 * pad, h + 2 * pad) format:f] imageWithActions:^(UIGraphicsImageRendererContext *x) {
        CGContextRef c = x.CGContext; CGRect r = CGRectMake(pad, pad, w, h); UIBezierPath *shape = [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:MIN(p.radius, MIN(w, h) / 2)];
        if (p.glowA > 0) { CGContextSaveGState(c); [NCAround(shape, r) addClip]; CGContextSetShadowWithColor(c, CGSizeMake(0, p.glowY), p.glowB, NCHex(p.glow, p.glowA).CGColor); [UIColor.blackColor setFill]; [shape fill]; CGContextRestoreGState(c); }
        CGContextSaveGState(c); [shape addClip]; if (p.fill.n) NCSweep(c, r, p.fill);
        if (p.gloss > 0) NCBlob(c, pad + w / 2, pad + h * p.glossY, w * p.glossW, h * p.glossH, 0xffffff, p.gloss, 1);
        if (p.band) NCSweep(c, r, (NCRamp){ 5, { 0xffffff, 0xffffff, 0xffffff, 0xffffff, 0xffffff }, { .7, .16, .06, 0, 0 }, { 0, MIN(.4, 7 / h), .48, .5, 1 } });
        CGContextRestoreGState(c);
        if (p.lift > 0) NCInner(c, shape, r, -MIN(9, h * .12), MIN(16, h * .2), NCHex(0xffffff, p.lift)); if (p.sink > 0) NCInner(c, shape, r, 5, 10, NCHex(0, p.sink));
        if (p.topLine > 0) NCInner(c, shape, r, 1, 0, NCHex(0xffffff, p.topLine)); if (p.rim > 0) { CGContextSaveGState(c); [shape addClip]; shape.lineWidth = 2; [NCHex(0xffffff, p.rim) setStroke]; [shape stroke]; CGContextRestoreGState(c); }
    }];
    [cache setObject:out forKey:key]; return out;
}
void NCPut(UIImageView *v, NCPlate p, CGRect r) { p.size = r.size; CGFloat pad = NCPad(p); v.image = NCPaint(p); v.bounds = CGRectMake(0, 0, r.size.width + 2 * pad, r.size.height + 2 * pad); v.center = CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)); }

#pragma mark - Controls

@interface NCButton () <UIGestureRecognizerDelegate> @end
@implementation NCButton { CAShapeLayer *_line; UIImageView *_picture; }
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
- (void)setOn:(BOOL)on { _on = on; if (_dress) _dress(self, on); self.accessibilityLabel = _item.name; self.accessibilityValue = on ? @"On" : nil; }
- (void)tapped { if (_tap) _tap(); else if (_item) [NCSystem.shared tap:_item]; }
- (void)held:(UILongPressGestureRecognizer *)g { if (g.state == UIGestureRecognizerStateBegan && _item) { self.highlighted = NO; [self cancelTrackingWithEvent:nil]; [NCSystem.shared hold:_item]; } }
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; [UIView animateWithDuration:h ? .1 : .3 delay:0 usingSpringWithDamping:h ? 1 : .55 initialSpringVelocity:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ self.transform = h ? CGAffineTransformMakeScale(.92, .92) : CGAffineTransformIdentity; } completion:nil]; }
@end

@interface NCSlide () <UIGestureRecognizerDelegate> @end
@implementation NCSlide { float _from; NSInteger _step; }
- (instancetype)initWithFrame:(CGRect)frame { self = [super initWithFrame:frame]; _travel = frame.size.height; UIPanGestureRecognizer *g = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]; g.maximumNumberOfTouches = 1; [self addGestureRecognizer:g]; return self; }
- (void)setValue:(float)v { _value = MAX(0, MIN(1, v)); if (_show) _show(_value); }
- (void)setShow:(void (^)(float))show { _show = [show copy]; if (show) show(_value); }
- (void)drag:(UIPanGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) { _from = _value; _step = lroundf(_value * 20); } CGPoint t = [g translationInView:self]; CGFloat d = -t.y + (_sideways ? t.x : 0);
    if (g.state == UIGestureRecognizerStateBegan || g.state == UIGestureRecognizerStateChanged) { self.value = _from + d / _travel; if (_moved) _moved(_value); NSInteger s = lroundf(_value * 20); if (s != _step) { _step = s; NCBump(s == 0 || s == 20 ? UIImpactFeedbackStyleMedium : UIImpactFeedbackStyleSoft); } }
}
@end

#pragma mark - A design

@implementation NCFace
+ (NSArray<NSString *> *)names { return @[@"Gel", @"Cockpit", @"Glass Racks", @"Halo"]; }
+ (NCFace *)style:(NSInteger)i { Class c = @[NCGel.class, NCCockpit.class, NCRacks.class, NCHalo.class][MAX(0, MIN(3, i))]; NCFace *f = [[c alloc] initWithFrame:CGRectMake(0, 0, 430, 932)]; return f; }
- (instancetype)initWithFrame:(CGRect)frame { self = [super initWithFrame:frame]; _buttons = [NSMutableArray array]; [self build]; [self refresh]; [self tick]; [self song]; return self; }
- (NCSystem *)sys { return NCSystem.shared; }
- (void)build {}
- (void)tick {}
- (void)song {}
- (void)paint:(CGContextRef)c size:(CGSize)s {}
- (UIColor *)ink { return UIColor.whiteColor; }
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

#pragma mark - The stage

@interface NCStage () <UIGestureRecognizerDelegate> @end
@implementation NCStage { UIImageView *_back; UIView *_hold; UILabel *_note; NSUInteger _notes; CGSize _painted; }
- (instancetype)initWithStyle:(NSInteger)style {
    self = [super initWithFrame:UIScreen.mainScreen.bounds]; _back = [UIImageView new]; [self addSubview:_back]; _hold = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 430, 932)]; [self addSubview:_hold];
    _note = [UILabel new]; _note.numberOfLines = 0; _note.textAlignment = NSTextAlignmentCenter; _note.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]; _note.textColor = UIColor.whiteColor; _note.backgroundColor = [UIColor colorWithWhite:.06 alpha:.94]; _note.layer.cornerRadius = 22; _note.layer.cornerCurve = kCACornerCurveContinuous; _note.clipsToBounds = YES; _note.alpha = 0; [self addSubview:_note];
    UIPanGestureRecognizer *p = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pulled:)]; p.delegate = self; [self addGestureRecognizer:p]; UITapGestureRecognizer *t = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(empty)]; t.delegate = self; [self addGestureRecognizer:t];
    UILongPressGestureRecognizer *l = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(next:)]; l.minimumPressDuration = .7; l.delegate = self; [self addGestureRecognizer:l]; _style = -1; self.style = style; return self;
}
- (void)setStyle:(NSInteger)style { style = MAX(0, MIN(3, style)); if (style == _style) return; _style = style; [_face removeFromSuperview]; _face = [NCFace style:style]; [_hold addSubview:_face]; _painted = CGSizeZero; [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews]; CGSize s = self.bounds.size; if (s.width < 10) return; _back.frame = self.bounds; CGFloat k = MIN(s.width / 430, s.height / 932); CGAffineTransform t = _hold.transform; _hold.transform = CGAffineTransformIdentity; _hold.bounds = CGRectMake(0, 0, 430, 932); _hold.center = CGPointMake(s.width / 2, s.height / 2);
    _hold.transform = CGAffineTransformIsIdentity(t) || fabs(t.a - k) < .001 ? CGAffineTransformMakeScale(k, k) : t; if (CGSizeEqualToSize(_painted, s)) return; _painted = s; NCFace *f = _face;
    UIGraphicsImageRendererFormat *m = [UIGraphicsImageRendererFormat preferredFormat]; m.opaque = YES; m.scale = 2; _back.image = [[[UIGraphicsImageRenderer alloc] initWithSize:s format:m] imageWithActions:^(UIGraphicsImageRendererContext *x) { [f paint:x.CGContext size:s]; }];
}
- (CGFloat)fit { return MIN(self.bounds.size.width / 430, self.bounds.size.height / 932); }
- (void)appear {
    [self layoutIfNeeded]; CGFloat k = self.fit; self.alpha = 0; _hold.transform = CGAffineTransformTranslate(CGAffineTransformMakeScale(k * .94, k * .94), 0, -46);
    [UIView animateWithDuration:.18 animations:^{ self.alpha = 1; }]; [UIView animateWithDuration:.5 delay:0 usingSpringWithDamping:.8 initialSpringVelocity:.6 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_hold.transform = CGAffineTransformMakeScale(k, k); } completion:nil];
}
- (void)vanish { CGFloat k = self.fit; _note.alpha = 0; [UIView animateWithDuration:.22 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseIn animations:^{ self.alpha = 0; self->_hold.transform = CGAffineTransformTranslate(CGAffineTransformMakeScale(k * .96, k * .96), 0, -40); } completion:nil]; }
- (void)say:(NSString *)text {
    NSUInteger n = ++_notes; _note.text = text; CGFloat w = MIN(self.bounds.size.width - 40, ceil([_note sizeThatFits:CGSizeMake(self.bounds.size.width - 80, 200)].width) + 40), h = MAX(44, ceil([_note sizeThatFits:CGSizeMake(w - 32, 200)].height) + 20); _note.frame = CGRectMake((self.bounds.size.width - w) / 2, 56, w, h); [self bringSubviewToFront:_note];
    [UIView animateWithDuration:.2 animations:^{ self->_note.alpha = 1; }]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2600 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (self->_notes == n) [UIView animateWithDuration:.3 animations:^{ self->_note.alpha = 0; }]; });
}
// Buttons, sliders, racks and the dial keep their own touches; the empty space around them is ours.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)t { if ([g isKindOfClass:UIPanGestureRecognizer.class]) { for (UIView *v = t.view; v && v != self; v = v.superview) if ([v isKindOfClass:NCSlide.class] || v.tag == 99) return NO; return YES; } for (UIView *v = t.view; v && v != self; v = v.superview) if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:NCSlide.class]) return NO; return YES; }
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g { if (![g isKindOfClass:UIPanGestureRecognizer.class] || g.view != self) return YES; CGPoint v = [(UIPanGestureRecognizer *)g velocityInView:self]; return v.y < 0 && fabs(v.y) > fabs(v.x) * 1.4; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRequireFailureOfGestureRecognizer:(UIGestureRecognizer *)o { return [g isKindOfClass:UIPanGestureRecognizer.class] && [o.view isKindOfClass:UIScrollView.class] && ((UIScrollView *)o.view).contentSize.height > o.view.bounds.size.height + 1; }
- (void)pulled:(UIPanGestureRecognizer *)g {
    CGFloat y = MIN(0, [g translationInView:self].y), k = self.fit; if (g.state == UIGestureRecognizerStateChanged) { _hold.transform = CGAffineTransformTranslate(CGAffineTransformMakeScale(k, k), 0, y * .5); self.alpha = 1 + MAX(-.5, y / 600); return; }
    if (g.state != UIGestureRecognizerStateEnded && g.state != UIGestureRecognizerStateCancelled) return; if (g.state == UIGestureRecognizerStateEnded && (y < -110 || [g velocityInView:self].y < -650)) { if (_leave) _leave(); return; }
    [UIView animateWithDuration:.4 delay:0 usingSpringWithDamping:.8 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self.alpha = 1; self->_hold.transform = CGAffineTransformMakeScale(k, k); } completion:nil];
}
- (void)empty { if (_leave) _leave(); }
- (void)next:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return; NCBump(UIImpactFeedbackStyleMedium); NSInteger to = (_style + 1) % 4; NCSetPref(@"style", @(to)); UIView *old = [self snapshotViewAfterScreenUpdates:NO]; if (old) [self addSubview:old]; self.style = to; [self layoutIfNeeded]; [UIView animateWithDuration:.35 animations:^{ old.alpha = 0; } completion:^(__unused BOOL f) { [old removeFromSuperview]; }]; [self say:NCFace.names[to]];
}
@end
