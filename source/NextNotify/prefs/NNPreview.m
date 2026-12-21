#import "NNPrefs.h"
#import "../NNGeometry.h"

UIColor *NNCardColor(NSInteger mode) {
    switch (mode) {
        case 1: return [UIColor colorWithRed:.12 green:.18 blue:.28 alpha:1];
        case 2: return [UIColor colorWithRed:.84 green:.88 blue:.94 alpha:1];
        case 3: return [UIColor colorWithRed:.33 green:.43 blue:.62 alpha:.88];
        default: return UIColor.blackColor;
    }
}
// The color the engine uses for Messages, or the custom hue.
UIColor *NNGlowColor(void) {
    if (NNGet(@"NotificationGlowColorMode", @0).integerValue == 1)
        return [UIColor colorWithHue:NNGet(@"NotificationGlowHue", @.56).doubleValue saturation:.9 brightness:1 alpha:1];
    return [UIColor colorWithRed:.25 green:1 blue:.48 alpha:1];
}
NSArray<NSString *> *NNEffectNames(void) {
    return @[@"Island", @"Edges", @"Full", @"Dot", @"Island & Edges", @"Icon", @"Burning", @"Electric", @"Inferno",
             @"Aurora Wave", @"Neon Chase", @"Particles", @"Plasma", @"Liquid Glow", @"Heartbeat"];
}
static BOOL NNStyleHasRing(NSInteger s) { return s == 0 || s == 2 || s == 4; }
static BOOL NNStyleHasDot(NSInteger s) { return s == 3 || s == 5; }
static BOOL NNStyleHasEdge(NSInteger s) { return s != 0 && !NNStyleHasDot(s); }
static UIColor *NNEdgeColor(NSInteger style, UIColor *color, NSInteger pass) {
    if (style == 6 || style == 8) return pass ? [UIColor colorWithRed:1 green:.83 blue:.4 alpha:1] : [UIColor colorWithRed:1 green:.32 blue:.04 alpha:1];
    if (style == 9 || style == 12) return [UIColor colorWithHue:fmod(NNGet(@"NotificationGlowHue", @.56).doubleValue + pass * .23, 1) saturation:.85 brightness:1 alpha:1];
    return color;
}

UIImage *NNEffectThumbnail(NSInteger style, UIColor *color) {
    CGRect tile = CGRectMake(0, 0, 74, 42);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:tile.size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef c = context.CGContext;
        UIBezierPath *frame = [UIBezierPath bezierPathWithRoundedRect:tile cornerRadius:9];
        [frame addClip];
        [[UIColor colorWithRed:.05 green:.07 blue:.1 alpha:1] setFill];
        [frame fill];
        void (^glow)(UIBezierPath *, UIColor *, CGFloat, CGFloat) = ^(UIBezierPath *path, UIColor *tint, CGFloat width, CGFloat blur) {
            CGContextSaveGState(c);
            CGContextSetShadowWithColor(c, CGSizeZero, blur, tint.CGColor);
            [tint setStroke];
            path.lineWidth = width;
            [path stroke];
            [path stroke];
            CGContextRestoreGState(c);
        };
        CGRect edge = CGRectInset(tile, 4, 4);
        UIBezierPath *border = [UIBezierPath bezierPathWithRoundedRect:edge cornerRadius:7];
        if (NNStyleHasEdge(style)) {
            if (style == 7) { // Electric Lightning
                UIBezierPath *bolt = [UIBezierPath bezierPath];
                for (NSInteger i = 0; i <= 40; i++) {
                    CGFloat t = i / 40.0 * M_PI * 2, wobble = (i % 2 ? 2.4 : -1.2) * ((i % 5) / 4.0 + .4);
                    CGPoint p = CGPointMake(CGRectGetMidX(edge) + (CGRectGetWidth(edge) / 2 - 2 + wobble) * MAX(-1, MIN(1, cos(t) * 1.35)),
                                            CGRectGetMidY(edge) + (CGRectGetHeight(edge) / 2 - 2 + wobble) * MAX(-1, MIN(1, sin(t) * 1.35)));
                    i ? [bolt addLineToPoint:p] : [bolt moveToPoint:p];
                }
                [bolt closePath];
                glow(bolt, color, 1.4, 6);
            } else if (style == 10) { // Neon Chase
                [border setLineDash:(CGFloat[]){34, 15} count:2 phase:0];
                glow(border, color, 2.2, 7);
            } else if (style == 11) { // Particle Explosion
                for (NSInteger i = 0; i < 22; i++) {
                    CGFloat t = i / 22.0 * 2 * M_PI, r = .82 + .2 * sin(i * 2.7);
                    CGPoint p = CGPointMake(CGRectGetMidX(edge) + cos(t) * CGRectGetWidth(edge) / 2 * r, CGRectGetMidY(edge) + sin(t) * CGRectGetHeight(edge) / 2 * r);
                    CGFloat size = 1.6 + (i % 3) * .8;
                    [(i % 3 ? color : UIColor.whiteColor) setFill];
                    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(p.x - size / 2, p.y - size / 2, size, size)] fill];
                }
            } else if (style == 13) { // Liquid Glow
                UIBezierPath *wave = [UIBezierPath bezierPath];
                for (NSInteger i = 0; i <= 72; i++) {
                    CGFloat t = i / 72.0 * M_PI * 2, wobble = sin(i * .7) * 1.8 - 1;
                    CGPoint p = CGPointMake(CGRectGetMidX(edge) + (CGRectGetWidth(edge) / 2 + wobble) * MAX(-1, MIN(1, cos(t) * 1.25)),
                                            CGRectGetMidY(edge) + (CGRectGetHeight(edge) / 2 + wobble) * MAX(-1, MIN(1, sin(t) * 1.25)));
                    i ? [wave addLineToPoint:p] : [wave moveToPoint:p];
                }
                [wave closePath];
                glow(wave, color, 2, 7);
            } else {
                CGFloat blur = (style == 6 || style == 8) ? 11 : 7;
                glow(border, NNEdgeColor(style, color, 0), style == 8 ? 3.4 : 2.2, blur);
                if (style == 6 || style == 8 || style == 9 || style == 12) {
                    if (style == 9 || style == 12) [border setLineDash:(CGFloat[]){28, 22} count:2 phase:0];
                    glow(border, NNEdgeColor(style, color, 1), 1.2, 4);
                }
                if (style == 14) { // Heartbeat Pulse
                    UIBezierPath *beat = [UIBezierPath bezierPath];
                    CGFloat y = CGRectGetMidY(tile);
                    [beat moveToPoint:CGPointMake(20, y)];
                    for (NSValue *v in @[@(CGPointMake(30, y)), @(CGPointMake(34, y - 7)), @(CGPointMake(39, y + 7)), @(CGPointMake(43, y)), @(CGPointMake(54, y))]) [beat addLineToPoint:v.CGPointValue];
                    glow(beat, color, 1.6, 3);
                }
            }
        }
        if (NNStyleHasRing(style)) {
            UIBezierPath *pill = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(17, 13, 40, 16) cornerRadius:8];
            glow(pill, color, 2.4, 8);
            [UIColor.blackColor setFill];
            [pill fill];
        }
        if (NNStyleHasDot(style)) {
            CGFloat size = style == 3 ? 8 : 18;
            CGRect dot = CGRectMake(37 - size / 2, 21 - size / 2, size, size);
            CGContextSetShadowWithColor(c, CGSizeZero, 9, color.CGColor);
            [color setFill];
            [[UIBezierPath bezierPathWithOvalInRect:dot] fill];
            if (style == 5) {
                CGContextSetShadowWithColor(c, CGSizeZero, 0, NULL);
                UIImage *bubble = [[UIImage systemImageNamed:@"message.fill"] imageWithTintColor:UIColor.blackColor];
                [bubble drawInRect:CGRectInset(dot, 4.5, 5)];
            }
        }
    }];
}

#pragma mark - Live preview

static const CGFloat NNPhoneWidth = 430.0;

@implementation NNLivePreview {
    UIView *_scene, *_card, *_glow;
    UILabel *_app, *_time, *_body;
    UIImageView *_icon;
    CAShapeLayer *_edge, *_ring, *_cardMask, *_cutout;
    UIView *_dot;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithRed:.106 green:.184 blue:.322 alpha:1];
    self.layer.cornerRadius = 18;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    [self.heightAnchor constraintEqualToConstant:196].active = YES;
    self.isAccessibilityElement = YES;

    _scene = [UIView new];
    [self addSubview:_scene];
    for (NSArray *ball in @[@[@(360), @(230), @(140), @(.149), @(.271), @(.478)], @[@(60), @(205), @(96), @(.129), @(.224), @(.416)]]) {
        CGFloat r = [ball[2] doubleValue];
        UIView *circle = [[UIView alloc] initWithFrame:CGRectMake([ball[0] doubleValue] - r, [ball[1] doubleValue] - r, r * 2, r * 2)];
        circle.layer.cornerRadius = r;
        circle.backgroundColor = [UIColor colorWithRed:[ball[3] doubleValue] green:[ball[4] doubleValue] blue:[ball[5] doubleValue] alpha:1];
        [_scene addSubview:circle];
    }
    _glow = [UIView new];
    [_scene addSubview:_glow];
    _edge = [self stroke]; _ring = [self stroke];
    _cutout = [CAShapeLayer layer];
    _cutout.fillColor = UIColor.blackColor.CGColor;
    [_glow.layer addSublayer:_edge];
    _card = [UIView new];
    _cardMask = [CAShapeLayer layer];
    _card.layer.mask = _cardMask;
    _icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"message.fill"]];
    _icon.tintColor = UIColor.whiteColor;
    _icon.contentMode = UIViewContentModeCenter;
    _icon.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:12];
    _icon.backgroundColor = UIColor.systemGreenColor;
    _icon.layer.cornerRadius = 6.5;
    _app = NNLabel(@"Messages", 14, UIFontWeightSemibold);
    _time = NNLabel(@"now", 11, UIFontWeightMedium);
    _time.textAlignment = NSTextAlignmentRight;
    _body = NNLabel(@"Sara: See you at seven tonight", 13, UIFontWeightRegular);
    for (UIView *view in @[_icon, _app, _time, _body]) [_card addSubview:view];
    _dot = [UIView new];
    _dot.bounds = CGRectMake(0, 0, 14, 14);
    _dot.layer.cornerRadius = 7;
    _dot.layer.shadowOffset = CGSizeZero;
    _dot.layer.shadowOpacity = 1;
    _dot.layer.shadowRadius = 10;
    [_scene addSubview:_card];
    [_scene addSubview:_dot];
    return self;
}
- (CAShapeLayer *)stroke {
    CAShapeLayer *layer = [CAShapeLayer layer];
    layer.fillColor = UIColor.clearColor.CGColor;
    layer.lineJoin = kCALineJoinRound;
    layer.shadowOffset = CGSizeZero;
    layer.shadowRadius = 9;
    return layer;
}
- (void)layoutSubviews { [super layoutSubviews]; [self refresh]; }
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) [self refresh]; }
- (void)refresh {
    CGFloat scale = CGRectGetWidth(self.bounds) / NNPhoneWidth;
    if (scale <= 0) return;
    CGFloat sceneHeight = CGRectGetHeight(self.bounds) / scale;
    _scene.transform = CGAffineTransformIdentity;
    _scene.bounds = CGRectMake(0, 0, NNPhoneWidth, sceneHeight);
    _scene.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    _scene.transform = CGAffineTransformMakeScale(scale, scale);
    _glow.frame = _scene.bounds;

    BOOL island = NNGet(@"NotificationIslandEnabled", @YES).boolValue;
    BOOL glow = NNGet(@"NotificationGlowEnabled", @YES).boolValue;
    BOOL follow = NNGet(@"NextNotifyGlowFollowsCard", @YES).boolValue;
    NSInteger style = NNGet(@"NotificationGlowStyle", @0).integerValue;
    NSInteger shape = MAX(0, MIN(4, NNGet(@"NotificationIslandShapeStyle", @1).integerValue));
    NSInteger mode = NNGet(@"NotificationIslandAppearanceMode", @0).integerValue;
    CGFloat rounding = MAX(16, MIN(40, NNGet(@"NotificationIslandCornerRadius", @32).doubleValue));
    CGFloat position = MAX(0, MIN(1, NNGet(@"NotificationIslandVerticalPosition", @0).doubleValue));
    CGFloat w = MAX(190, MIN(NNPhoneWidth - 16, NNGet(@"NotificationIslandCompactWidth", @330).doubleValue));
    CGFloat h = MAX(58, MIN(110, NNGet(@"NotificationIslandCompactHeight", @68).doubleValue));
    CGFloat top = 24; // leaves room above the cutout for the glow
    CGRect pill = CGRectMake((NNPhoneWidth - 126) / 2, top + 3, 126, 38);
    BOOL docked = position <= .015 && shape != 2 && shape != 3;
    CGFloat reserve = docked ? 57 : 0;
    if (shape == 2) { w = MIN(w, 300); h = MAX(h, 64); }
    if (shape == 4 && docked) w = MAX(w, 230);
    CGFloat free = MAX(0, sceneHeight - h - 24 - (top + 54));
    CGFloat side = docked ? 0 : MAX(-140, MIN(140, NNGet(@"NotificationIslandHorizontalOffset", @0).doubleValue));
    CGFloat x = MAX(8, MIN(NNPhoneWidth - 8 - w, (NNPhoneWidth - w) / 2 + side));
    CGRect frame = CGRectMake(x, docked ? top : top + 54 + free * position, w, h + reserve);
    CGRect local = CGRectMake(0, 0, w, h + reserve);
    UIBezierPath *outline = docked ? NNDockPath(local, reserve, shape, rounding)
        : [UIBezierPath bezierPathWithRoundedRect:local cornerRadius:shape == 2 ? h / 2 : MIN(rounding, h / 2)];

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _cutout.path = [UIBezierPath bezierPathWithRoundedRect:pill cornerRadius:19].CGPath;
    _card.hidden = !island;
    _card.frame = frame;
    _card.backgroundColor = NNCardColor(mode);
    _cardMask.path = outline.CGPath;
    UIColor *text = mode == 2 ? UIColor.blackColor : UIColor.whiteColor;
    _app.textColor = text;
    _body.textColor = [text colorWithAlphaComponent:.85];
    _time.textColor = [text colorWithAlphaComponent:.6];
    _icon.frame = CGRectMake(11, reserve + 6, 26, 26);
    _app.frame = CGRectMake(47, reserve + 9, w - 130, 19);
    _time.frame = CGRectMake(w - 74, reserve + 9, 60, 19);
    _body.font = [UIFont systemFontOfSize:12.5 * MAX(.75, MIN(1.5, NNGet(@"NotificationIslandCompactTextScale", @1).doubleValue))];
    _body.numberOfLines = 1;
    _body.frame = CGRectMake(47, reserve + 30, w - 61, 22);

    UIColor *color = NNGlowColor();
    CGFloat thickness = MAX(1, MIN(10, NNGet(@"NotificationGlowThickness", @3).doubleValue));
    CGFloat strength = MAX(.15, MIN(1, NNGet(@"NotificationGlowIntensity", @.85).doubleValue));
    BOOL wrap = island && follow;
    UIBezierPath *ringPath = [UIBezierPath bezierPathWithRoundedRect:pill cornerRadius:19];
    if (wrap) { ringPath = [outline copy]; [ringPath applyTransform:CGAffineTransformMakeTranslation(CGRectGetMinX(frame), CGRectGetMinY(frame))]; }
    _ring.hidden = !(glow && NNStyleHasRing(style));
    _ring.path = ringPath.CGPath;
    _ring.lineWidth = wrap ? thickness * 2 : thickness;
    _ring.strokeColor = _ring.shadowColor = color.CGColor;
    _ring.shadowOpacity = strength;
    UIColor *edge = NNEdgeColor(style, color, 0);
    _edge.hidden = !(glow && NNStyleHasEdge(style));
    _edge.path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 3, NNPhoneWidth - 6, sceneHeight - 6) cornerRadius:18 / scale - 3].CGPath;
    _edge.lineWidth = thickness + 1;
    _edge.strokeColor = _edge.shadowColor = edge.CGColor;
    _edge.shadowOpacity = strength;
    // Without "follows the card" the ring sits on top, exactly as it does on the phone.
    [_cutout removeFromSuperlayer];
    [_ring removeFromSuperlayer];
    if (wrap) { [_glow.layer addSublayer:_ring]; [_glow.layer addSublayer:_cutout]; }
    else { [_glow.layer addSublayer:_cutout]; [_scene.layer addSublayer:_ring]; }
    _dot.hidden = !(glow && NNStyleHasDot(style));
    _dot.backgroundColor = color;
    _dot.layer.shadowColor = color.CGColor;
    CGFloat dotY = top + 64;
    if (wrap && CGRectIntersectsRect(CGRectMake(NNPhoneWidth / 2 - 17, dotY - 17, 34, 34), frame)) dotY = CGRectGetMaxY(frame) + 22;
    _dot.center = CGPointMake(NNPhoneWidth / 2, dotY);
    [CATransaction commit];

    BOOL still = UIAccessibilityIsReduceMotionEnabled() || !NNGet(@"NotificationGlowPulse", @YES).boolValue;
    for (CALayer *layer in @[_ring, _edge, _dot.layer]) {
        [layer removeAnimationForKey:@"nn.breathe"];
        if (still || layer.hidden) continue;
        CABasicAnimation *breathe = [CABasicAnimation animationWithKeyPath:@"opacity"];
        breathe.fromValue = @1; breathe.toValue = @.4;
        breathe.duration = 1.2; breathe.autoreverses = YES; breathe.repeatCount = HUGE_VALF;
        breathe.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [layer addAnimation:breathe forKey:@"nn.breathe"];
    }
    self.accessibilityLabel = [NSString stringWithFormat:@"Live preview. Island card %@, glow effect %@.",
        island ? @"on" : @"off", glow ? NNEffectNames()[MAX(0, MIN(14, style))] : @"off"];
}
@end

#pragma mark - Position preview

@implementation NNPhonePreview {
    UIView *_phone, *_cutout, *_tile, *_dockCap;
    UILabel *_sample;
    CAShapeLayer *_dockMask;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    self.layer.cornerRadius = 18;
    [self.heightAnchor constraintEqualToConstant:226].active = YES;
    _phone = [UIView new];
    _phone.backgroundColor = [UIColor colorWithRed:.12 green:.22 blue:.40 alpha:1];
    _phone.layer.cornerRadius = 24;
    _phone.layer.borderWidth = 4;
    _phone.layer.borderColor = UIColor.blackColor.CGColor;
    _phone.clipsToBounds = YES;
    _cutout = [UIView new];
    _cutout.backgroundColor = UIColor.blackColor;
    _cutout.layer.cornerRadius = 6;
    _tile = [UIView new];
    _tile.clipsToBounds = YES;
    _sample = NNLabel(@"Messages\nNew notification", 10, UIFontWeightSemibold);
    _dockCap = [UIView new];
    _dockCap.backgroundColor = UIColor.blackColor;
    _dockMask = [CAShapeLayer layer];
    [_tile addSubview:_dockCap]; [_tile addSubview:_sample];
    [_phone addSubview:_cutout]; [_phone addSubview:_tile]; [self addSubview:_phone];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"Card position preview";
    return self;
}
- (void)setPosition:(CGFloat)position { _position = position; [self setNeedsLayout]; }
- (void)setMode:(NSInteger)mode { _mode = mode; [self setNeedsLayout]; }
- (void)setShape:(NSInteger)shape { _shape = shape; [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = MAX(1.0, self.bounds.size.height - 16), w = MIN(h * .49, self.bounds.size.width - 16);
    _phone.frame = CGRectMake((self.bounds.size.width - w) / 2, 8, w, h);
    _cutout.frame = CGRectMake((w - 45) / 2, 9, 45, 12);
    BOOL docked = self.position <= .015 && (self.shape < 2 || self.shape == 4);
    CGFloat th = 34, minY = 24, maxY = MAX(minY, h - th - 14);
    CGFloat margin = self.shape == 2 ? 17 : (self.shape == 3 ? 12 : 9);
    _tile.frame = docked ? CGRectMake(9, 7, w - 18, 52) : CGRectMake(margin, minY + (maxY - minY) * self.position, w - 2 * margin, th);
    _tile.backgroundColor = NNCardColor(self.mode);
    _sample.textColor = self.mode == 2 ? UIColor.blackColor : UIColor.whiteColor;
    _dockCap.hidden = !docked || (self.shape == 4 && self.mode == 0);
    _tile.layer.borderWidth = (!docked && self.shape == 3) ? 1 : 0;
    _tile.layer.borderColor = [UIColor colorWithWhite:1 alpha:.4].CGColor;
    if (!docked) {
        _tile.layer.mask = nil;
        _tile.layer.cornerRadius = self.shape == 2 ? 17 : 12;
        _tile.layer.cornerCurve = kCACornerCurveContinuous;
        _sample.frame = CGRectInset(_tile.bounds, 7, 2);
        return;
    }
    // The real outline at one third of its size.
    CGFloat tw = _tile.bounds.size.width, k = 3.0;
    UIBezierPath *path = NNDockPath(CGRectMake(0, 0, tw * k, 52 * k), 57, self.shape, 32);
    [path applyTransform:CGAffineTransformMakeScale(1 / k, 1 / k)];
    _tile.layer.cornerRadius = 0;
    _dockMask.frame = _tile.bounds;
    _dockMask.path = path.CGPath;
    _tile.layer.mask = _dockMask;
    _dockCap.frame = self.shape == 4 ? CGRectMake(tw / 2 - 25, 1, 50, 14) : CGRectMake(0, 0, tw, 19);
    _dockCap.layer.cornerRadius = self.shape == 4 ? 7 : 0;
    _sample.frame = CGRectMake(7, 21, tw - 14, 29);
}
@end
