// The top of the shelves: a rolling clock, a line of notifications, rolling counters, and Rotor's own status bar.
// Only changed numbers move, and there are no seconds, so a still screen draws nothing.
#import "Rotor.h"

static void RTShade1(UILabel *l) { l.shadowColor = [RTHex(0x060828) colorWithAlphaComponent:.55]; l.shadowOffset = CGSizeMake(0, 1); }      // straight on the wallpaper
static UILabel *RTText1(UIFont *f, UIColor *c, NSTextAlignment a) { UILabel *l = [UILabel new]; l.font = f; l.textColor = c; l.textAlignment = a; return l; }

#pragma mark - One rolling digit

@interface RTReel : UIView
- (instancetype)initWithFrame:(CGRect)r tall:(CGFloat)h font:(CGFloat)f color:(UIColor *)c;
- (void)roll:(NSInteger)digit;
@end
@implementation RTReel { CALayer *_strip; CGFloat _h; NSInteger _digit; }
+ (UIImage *)digits:(CGFloat)w tall:(CGFloat)h font:(CGFloat)f color:(UIColor *)ink {      // 0 to 9 below each other, drawn once
    static NSCache *cache; static dispatch_once_t once; dispatch_once(&once, ^{ cache = [NSCache new]; }); NSString *key = [NSString stringWithFormat:@"%g %g %g %@", w, h, f, RTToHex(ink)]; UIImage *i = [cache objectForKey:key]; if (i) return i;
    NSDictionary *look = @{ NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:f weight:UIFontWeightHeavy], NSForegroundColorAttributeName: ink };
    i = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w, h * 10)] imageWithActions:^(UIGraphicsImageRendererContext *x) { for (int d = 0; d < 10; d++) { NSString *t = @(d).stringValue; CGSize s = [t sizeWithAttributes:look]; [t drawAtPoint:CGPointMake((w - s.width) / 2, d * h + (h - s.height) / 2) withAttributes:look]; } }];
    [cache setObject:i forKey:key]; return i;
}
- (instancetype)initWithFrame:(CGRect)r tall:(CGFloat)h font:(CGFloat)f color:(UIColor *)c {
    if ((self = [super initWithFrame:r])) {
        _h = h; _digit = -1; self.clipsToBounds = YES; self.userInteractionEnabled = NO; self.backgroundColor = c; CGFloat w = r.size.width; self.layer.cornerRadius = RTSmooth() ? (w > 40 ? 16 : 6) : w > 40 ? 10 : 5; UIImage *i = [RTReel digits:w tall:h font:f color:RTDigitOn(c)];
        _strip = [CALayer layer]; _strip.anchorPoint = CGPointZero; _strip.bounds = CGRectMake(0, 0, w, h * 30); _strip.actions = @{ @"position": NSNull.null }; for (int k = 0; k < 3; k++) { CALayer *p = [CALayer layer]; p.frame = CGRectMake(0, k * h * 10, w, h * 10); p.contents = (__bridge id)i.CGImage; p.contentsScale = i.scale; [_strip addSublayer:p]; } [self.layer addSublayer:_strip];
        if (RTGlass() && c != RTHot) {      // the numbers come and go inside the glass, nothing dark lies over it
            self.backgroundColor = UIColor.clearColor; RTPane *pane = [[RTPane alloc] initWithRadius:self.layer.cornerRadius small:w <= 40 tint:RTGlass() == RTGlassStained ? @[c, c] : nil]; pane.frame = self.bounds; [self insertSubview:pane atIndex:0]; CALayer *in = [CALayer layer]; in.frame = self.bounds; [_strip removeFromSuperlayer]; [in addSublayer:_strip]; [self.layer addSublayer:in];
            CAGradientLayer *hide = [CAGradientLayer layer]; hide.frame = self.bounds; id none = (id)UIColor.clearColor.CGColor, all = (id)UIColor.blackColor.CGColor; hide.colors = @[none, none, all, all, none, none]; hide.locations = w > 40 ? @[@0, @.17, @.3, @.7, @.83, @1] : @[@0, @.1, @.22, @.78, @.9, @1]; in.mask = hide; return self;
        }
        CAGradientLayer *shade = [CAGradientLayer layer]; shade.frame = self.bounds; UIColor *(^ink)(CGFloat) = ^(CGFloat a) { return RTFadeAt(a); }; shade.colors = @[(id)ink(1).CGColor, (id)ink(.34).CGColor, (id)ink(0).CGColor, (id)ink(0).CGColor, (id)ink(.34).CGColor, (id)ink(1).CGColor]; shade.locations = @[@0, @.2, @.34, @.66, @.8, @1]; [self.layer addSublayer:shade];
    }
    return self;
}
- (CGFloat)y:(NSInteger)n { return (self.bounds.size.height - _h) / 2 - n * _h; }
- (void)roll:(NSInteger)d {                    // always upwards, the short way
    if (d == _digit || d < 0 || d > 9) return; NSInteger from = _digit < 0 ? d : _digit, steps = (d - from + 10) % 10; BOOL still = _digit < 0 || !self.window || UIAccessibilityIsReduceMotionEnabled(); _digit = d; _strip.position = CGPointMake(0, [self y:10 + d]); if (still) return;
    CASpringAnimation *a = [CASpringAnimation animationWithKeyPath:@"position.y"]; a.fromValue = @([self y:10 + from]); a.toValue = @([self y:10 + from + steps]); a.stiffness = 150; a.damping = 19; a.duration = a.settlingDuration; [_strip addAnimation:a forKey:@"roll"];
}
@end

#pragma mark - One counter

@interface RTCounter : UIControl
@property(nonatomic, copy) NSString *key;
- (instancetype)initWithKey:(NSString *)key color:(UIColor *)color;
- (void)show:(RTReading *)r;
@end
@implementation RTCounter { UILabel *_name; UIView *_row; UIColor *_color; NSString *_shape; NSArray<RTReel *> *_reels; BOOL _hot; }
- (instancetype)initWithKey:(NSString *)key color:(UIColor *)color {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 100, 58)])) {
        _key = key; _color = color; _name = RTText1(RTFont(12.5, UIFontWeightSemibold), RTDim, NSTextAlignmentLeft); _name.frame = CGRectMake(2, 0, 96, 16); _name.text = [RTMeter key:key].name; _name.adjustsFontSizeToFitWidth = YES; _name.minimumScaleFactor = .8; if (RTGlass()) RTShade1(_name); [self addSubview:_name];
        _row = [UIView new]; _row.userInteractionEnabled = NO; _row.layer.anchorPoint = CGPointZero; _row.layer.position = CGPointMake(0, 19); [self addSubview:_row]; self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton; self.accessibilityLabel = _name.text;
    }
    return self;
}
- (void)show:(RTReading *)r {
    if ([r.value isEqual:@"–"] && r.span > 0 && _reels.count) return;      // the first moment back on the home screen: keep the last number
    NSString *text = [r.value stringByAppendingFormat:@"\n%@", r.unit ?: @""], *shape = [text stringByReplacingOccurrencesOfString:@"[0-9]" withString:@"0" options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)]; self.accessibilityValue = [text stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    if (![shape isEqual:_shape] || r.hot != _hot) { _shape = shape; _hot = r.hot; [self build:r]; }
    NSUInteger at = 0; for (NSUInteger i = 0; i < r.value.length; i++) { unichar c = [r.value characterAtIndex:i]; if (c >= '0' && c <= '9' && at < _reels.count) [_reels[at++] roll:c - '0']; }
}
- (void)build:(RTReading *)r {                 // digits get reels, everything else is text
    for (UIView *v in _row.subviews) [v removeFromSuperview]; NSMutableArray *reels = [NSMutableArray new]; __block CGFloat x = 0; _name.textColor = r.hot ? RTHot : RTDim; NSCharacterSet *digits = [NSCharacterSet characterSetWithRange:NSMakeRange('0', 10)];
    void (^word)(NSString *, CGFloat, UIColor *) = ^(NSString *t, CGFloat size, UIColor *c) { UILabel *l = RTText1(RTFont(size, UIFontWeightHeavy), c, NSTextAlignmentLeft); l.text = t; if (RTGlass()) RTShade1(l); [l sizeToFit]; l.frame = CGRectMake(x, 0, ceil(l.bounds.size.width), 34); [self->_row addSubview:l]; x += l.bounds.size.width + 3; };
    if ([r.value rangeOfCharacterFromSet:digits].location == NSNotFound) word(r.value, 19, r.hot ? RTHot : RTText);
    else for (NSUInteger i = 0; i < r.value.length; ) {
        unichar c = [r.value characterAtIndex:i]; if ([digits characterIsMember:c]) { RTReel *d = [[RTReel alloc] initWithFrame:CGRectMake(x, 0, 21, 34) tall:26 font:20 color:r.hot ? RTHot : _color]; [_row addSubview:d]; [reels addObject:d]; x += 23; i++; continue; }
        if (c == '.') { UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(x, 26, 4, 4)]; dot.layer.cornerRadius = 2; dot.backgroundColor = RTWheel; [_row addSubview:dot]; x += 6; i++; continue; }
        NSUInteger end = i; while (end < r.value.length && ![digits characterIsMember:[r.value characterAtIndex:end]]) end++; NSString *t = [[r.value substringWithRange:NSMakeRange(i, end - i)] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]; if (t.length) { x += 1; word(t, [t isEqual:@"°"] ? 20 : 14, RTText); } i = end;
    }
    if (r.unit) { x += 1; word(r.unit, 12, RTText); } _reels = reels; _row.bounds = CGRectMake(0, 0, MAX(1, x), 34); CGFloat k = MIN(1, 98 / MAX(1, x)); _row.transform = CGAffineTransformMakeScale(k, k);
}
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; self.alpha = h ? .6 : 1; }
@end

#pragma mark - Small reels with letters or digits, and the internet speed

@interface RTTiles : UIView
@property(nonatomic) BOOL middle;              // keeps its middle on the edge instead of a side
- (instancetype)initWithEdge:(CGPoint)edge right:(BOOL)right;      // the side it keeps its place on, and the middle of its height
@property(nonatomic) UIColor *tint;            // of the reels while the battery charges, and of the sign
@property(nonatomic) BOOL bright;              // the reels take it too
- (void)show:(NSString *)text symbol:(NSString *)symbol hot:(BOOL)hot;
@end
// Rotor's fade tells all of SpringBoard that motion is reduced, so the real switch is read here.
static BOOL RTCalm(void) { Boolean there = NO, on = CFPreferencesGetAppBooleanValue(CFSTR("ReduceMotionEnabled"), CFSTR("com.apple.Accessibility"), &there); return there && on; }
@implementation RTTiles { NSMutableArray<UILabel *> *_all; CGPoint _edge; BOOL _right; NSString *_text; UIImageView *_mark; }
- (instancetype)initWithEdge:(CGPoint)edge right:(BOOL)right { if ((self = [super initWithFrame:CGRectZero])) { _edge = edge; _right = right; _all = [NSMutableArray new]; _mark = [UIImageView new]; _mark.contentMode = UIViewContentModeCenter; _mark.tintColor = RTWheel; [self addSubview:_mark]; } return self; }
- (void)show:(NSString *)text symbol:(NSString *)symbol hot:(BOOL)hot {      // symbol: a small sign beside the reels, or alone in place of them
    NSString *now = [NSString stringWithFormat:@"%@ %@ %d %d %d", text, symbol, hot, _tint != nil, _bright]; if ([now isEqual:_text]) return; BOOL still = !_text || !self.window || RTCalm(); _text = now; NSUInteger n = text.length;
    while (_all.count < n) {
        UILabel *l = RTText1([UIFont monospacedDigitSystemFontOfSize:19 weight:UIFontWeightHeavy], RTInk, NSTextAlignmentCenter); l.textColor = RTDigitOn(RTReelColor(_all.count)); l.frame = CGRectMake(0, 0, 20, 29); l.clipsToBounds = YES; l.layer.cornerRadius = 5; CAGradientLayer *g = [CAGradientLayer layer]; g.frame = l.bounds; UIColor *(^ink)(CGFloat) = ^(CGFloat a) { return RTFadeAt(a); }; g.colors = @[(id)ink(1).CGColor, (id)ink(.25).CGColor, (id)ink(0).CGColor, (id)ink(0).CGColor, (id)ink(.25).CGColor, (id)ink(1).CGColor]; g.locations = @[@0, @.24, @.36, @.64, @.76, @1];
        UIView *box = [[UIView alloc] initWithFrame:l.frame]; box.clipsToBounds = YES; box.layer.cornerRadius = 5; [box addSubview:l]; if (!RTGlass()) [box.layer addSublayer:g]; [self addSubview:box]; [_all addObject:l];
    }
    CGFloat w = n ? n * 22 - 2 : 0, side = symbol ? (n ? _tint ? 20 : 14 : 24) : 0, all = w + side; self.bounds = CGRectMake(0, 0, all, 29); self.center = CGPointMake(_edge.x + (_middle ? 0 : _right ? -all : all) / 2 * self.transform.a, _edge.y); _mark.hidden = !symbol; _mark.tintColor = _tint ?: RTWheel; if (symbol) { _mark.image = [UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:n ? _tint ? 15 : 11 : 20 weight:UIImageSymbolWeightBold]]; _mark.frame = CGRectMake(w, 0, side, 29); }
    for (NSUInteger i = 0; i < _all.count; i++) {
        UILabel *l = _all[i]; UIView *box = l.superview; box.hidden = i >= n; if (box.hidden) { l.text = nil; continue; } box.frame = CGRectMake(i * 22, 0, 20, 29); BOOL green = _bright && _tint && !hot; UIColor *back = hot ? RTHot : green ? _tint : RTReelColor(i); box.backgroundColor = back; l.textColor = green ? RTHex(0x06321a) : RTDigitOn(back); NSString *c = [text substringWithRange:NSMakeRange(i, 1)]; if ([l.text isEqual:c]) continue;
        if (!still) { CATransition *roll = [CATransition animation]; roll.type = kCATransitionPush; roll.subtype = kCATransitionFromTop; roll.duration = .35; roll.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]; [l.layer addAnimation:roll forKey:@"roll"]; } l.text = c;
    }
}
@end

@implementation RTSpeed { UILabel *_down, *_up, *_network; }
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = RTGlass() ? UIColor.clearColor : RTPanel; self.layer.cornerRadius = RTSmooth() ? 13 : 8; self.userInteractionEnabled = NO; if (RTGlass()) { RTPane *pane = [[RTPane alloc] initWithRadius:13 small:NO tint:nil]; pane.frame = self.bounds; [self addSubview:pane]; } UIFont *font = [UIFont monospacedDigitSystemFontOfSize:13.5 weight:UIFontWeightHeavy]; CGFloat w = f.size.width, h = f.size.height;
        _down = RTText1(font, RTPaneText(), NSTextAlignmentLeft); _down.frame = CGRectMake(29, 0, 82, h); _up = RTText1(font, RTPaneText(), NSTextAlignmentRight); _up.frame = CGRectMake(w - 111, 0, 82, h); for (UILabel *l in @[_down, _up]) { l.text = @"0 KB/s"; l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = .7; [self addSubview:l]; }
        for (int i = 0; i < 2; i++) { CAShapeLayer *t = [CAShapeLayer layer]; UIBezierPath *p = [UIBezierPath bezierPath]; CGFloat x = i ? w - 22 : 12, a = i ? h / 2 + 4 : h / 2 - 4, b = i ? h / 2 - 4 : h / 2 + 4; [p moveToPoint:CGPointMake(x, a)]; [p addLineToPoint:CGPointMake(x + 10, a)]; [p addLineToPoint:CGPointMake(x + 5, b)]; [p closePath]; t.path = p.CGPath; t.fillColor = (RTGlass() ? RTPaneMark() : i ? RTSecond : RTWheel).CGColor; [self.layer addSublayer:t]; }
        _network = RTText1(RTFont(13.5, UIFontWeightHeavy), RTPaneMark(), NSTextAlignmentCenter); _network.frame = CGRectMake(114, 0, w - 228, h); _network.adjustsFontSizeToFitWidth = YES; _network.minimumScaleFactor = .8; _network.lineBreakMode = NSLineBreakByTruncatingMiddle; [self addSubview:_network];
        self.isAccessibilityElement = YES; self.accessibilityLabel = @"Internet speed";
    }
    return self;
}
- (void)setName:(NSString *)name { _name = [name copy]; if (![_network.text isEqual:name]) _network.text = name; }
+ (NSString *)text:(double)v { BOOL mega = v >= 999500; return [NSString stringWithFormat:mega && v < 9.95e6 ? @"%.1f %@" : @"%.0f %@", v / (mega ? 1e6 : 1e3), mega ? @"MB/s" : @"KB/s"]; }
- (void)down:(double)down up:(double)up {
    if (isnan(down) || isnan(up)) return; _down.text = [RTSpeed text:down]; _up.text = [RTSpeed text:up]; self.accessibilityValue = [NSString stringWithFormat:@"download %@, upload %@, %@", _down.text, _up.text, _network.text ?: @""];
}
@end

#pragma mark - Clock, counters and the notification line

@implementation RTReels { UIControl *_tape, *_clock; UILabel *_now, *_next, *_count; NSArray<RTReel *> *_digits; NSArray<RTCounter *> *_counters; UIView *_tools; RTSpeed *_speed; NSArray<NSArray<NSString *> *> *_lines; NSUInteger _at, _beats, _flash; RTStats _stats; BOOL _has, _off; }
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:CGRectMake(f.origin.x, f.origin.y, 430, 240)])) {
        _tape = [[UIControl alloc] initWithFrame:CGRectMake(14, 0, 402, 34)]; _tape.backgroundColor = RTGlass() ? UIColor.clearColor : RTPanel; _tape.layer.cornerRadius = RTSmooth() ? 14 : 9; _tape.clipsToBounds = YES; if (RTGlass()) { RTPane *pane = [[RTPane alloc] initWithRadius:14 small:NO tint:nil]; pane.frame = _tape.bounds; [_tape addSubview:pane]; } [_tape addTarget:self action:@selector(lineTapped) forControlEvents:UIControlEventTouchUpInside]; [self addSubview:_tape]; _tape.isAccessibilityElement = YES; _tape.accessibilityTraits = UIAccessibilityTraitButton; _tape.accessibilityLabel = @"Notifications and reminders";
        UIFont *font = RTFont(15, RTGlass() ? UIFontWeightMedium : UIFontWeightRegular); _now = RTText1(font, RTPaneText(), NSTextAlignmentLeft); _next = RTText1(font, RTPaneText(), NSTextAlignmentLeft); for (UILabel *l in @[_now, _next]) { l.frame = CGRectMake(14, l == _next ? 34 : 0, 346, 34); [_tape addSubview:l]; }
        _count = RTText1([UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightHeavy], RTGlass() ? RTReadable(RTPaneMark()) : RTInk, NSTextAlignmentCenter); _count.backgroundColor = RTPaneMark(); _count.layer.cornerRadius = 7; _count.clipsToBounds = YES; _count.hidden = YES; [_tape addSubview:_count];
        _clock = [[UIControl alloc] initWithFrame:CGRectMake(14, 42, 402, 128)]; [_clock addTarget:self action:@selector(clockTapped) forControlEvents:UIControlEventTouchUpInside]; [_clock addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(clockHeld:)]]; _clock.isAccessibilityElement = YES; _clock.accessibilityTraits = UIAccessibilityTraitButton; [self addSubview:_clock];
        NSMutableArray *digits = [NSMutableArray new]; const CGFloat xs[4] = { 0, 96, 214, 310 }; for (int i = 0; i < 4; i++) { RTReel *r = [[RTReel alloc] initWithFrame:CGRectMake(xs[i], 0, 92, 128) tall:82 font:78 color:RTReelColor(i)]; [_clock addSubview:r]; [digits addObject:r]; } _digits = digits;
        for (int i = 0; i < 2; i++) { UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(196, 45 + i * 28, 10, 10)]; dot.layer.cornerRadius = 5; dot.backgroundColor = RTWheel; dot.userInteractionEnabled = NO; [_clock addSubview:dot]; }
        _counters = @[]; [self beat];
    }
    return self;
}
- (void)beat {                                 // every couple of seconds while the home screen is in front
    NSDateComponents *c = [NSCalendar.currentCalendar components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:NSDate.date]; NSInteger v[4] = { c.hour / 10, c.hour % 10, c.minute / 10, c.minute % 10 }; for (int i = 0; i < 4; i++) [_digits[i] roll:v[i]]; _clock.accessibilityLabel = [NSString stringWithFormat:@"%02ld:%02ld", (long)c.hour, (long)c.minute];
    if (!_flash && _lines.count > 1 && ++_beats % 3 == 0) { _at = (_at + 1) % _lines.count; [self roll:_lines[_at]]; }
}

#pragma mark The line

- (NSAttributedString *)words:(NSArray<NSString *> *)l { NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:l[0] attributes:@{ NSForegroundColorAttributeName: RTPaneMark(), NSFontAttributeName: RTFont(15, UIFontWeightBold) }]; if (l.count > 1 && l[1].length) [t appendAttributedString:[[NSAttributedString alloc] initWithString:[@"  " stringByAppendingString:l[1]] attributes:@{ NSForegroundColorAttributeName: RTPaneText() }]]; return t; }
- (void)roll:(NSArray<NSString *> *)l {
    NSAttributedString *t = [self words:l]; if ([t.string isEqual:_now.text]) return; UILabel *old = _now, *new = _next; [old.layer removeAllAnimations]; [new.layer removeAllAnimations]; new.attributedText = t; new.lineBreakMode = NSLineBreakByTruncatingTail; new.frame = CGRectMake(14, 34, 346, 34); old.frame = CGRectMake(14, 0, 346, 34); _now = new; _next = old; _tape.accessibilityValue = t.string;
    [UIView animateWithDuration:self.window ? .5 : 0 delay:0 usingSpringWithDamping:.8 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ new.frame = CGRectMake(14, 0, 346, 34); old.frame = CGRectMake(14, -34, 346, 34); } completion:nil];
}
- (void)setLines:(NSArray<NSArray<NSString *> *> *)lines count:(NSUInteger)count hidden:(BOOL)hidden {
    _off = hidden; if (!_flash) _tape.hidden = hidden; _count.hidden = !count; if (count) { _count.text = count > 99 ? @"99+" : @(count).stringValue; CGFloat w = MAX(24, ceil([_count sizeThatFits:CGSizeMake(60, 20)].width) + 12); _count.frame = CGRectMake(395 - w, 7, w, 20); }
    if (!lines.count || [lines isEqual:_lines]) return; BOOL fresh = ![lines[0] isEqual:_lines.firstObject]; _lines = lines; if (fresh || _at >= lines.count) { _at = 0; _beats = 0; } if (!_flash) [self roll:lines[_at]];
}
- (void)flash:(NSString *)text { [self flash:@[text] for:2.5]; }
- (void)flash:(NSArray<NSString *> *)l for:(NSTimeInterval)time {
    _tape.hidden = NO; NSUInteger mine = ++_flash; [self roll:l]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(time * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (self->_flash != mine) return; self->_flash = 0; self->_beats = 0; self->_tape.hidden = self->_off; if (self->_at < self->_lines.count) [self roll:self->_lines[self->_at]]; });
}
- (void)lineTapped { if (self.line) self.line(); }

#pragma mark The counters

- (void)setKeys:(NSArray<NSString *> *)keys {
    if ([[_counters valueForKey:@"key"] isEqual:keys]) return; for (RTCounter *c in _counters) [c removeFromSuperview]; NSMutableArray *all = [NSMutableArray new];
    for (NSString *k in keys) { NSUInteger i = all.count; RTCounter *c = [[RTCounter alloc] initWithKey:k color:RTReelColor(i)]; c.frame = CGRectMake(14 + i * 103, 178, 100, 58); [c addTarget:self action:@selector(counterTapped:) forControlEvents:UIControlEventTouchUpInside]; [self addSubview:c]; [all addObject:c]; if (_has) [c show:[RTReading of:k from:_stats]]; }
    _counters = all;
}
- (void)setNetwork:(NSString *)v { _network = [v copy]; _speed.name = v; }
- (BOOL)showsSpeed { return _speed != nil; }
- (void)setShowsSpeed:(BOOL)v { if (v == (_speed != nil)) return; [_speed removeFromSuperview]; _speed = v ? [[RTSpeed alloc] initWithFrame:CGRectMake(14, 240, 402, 26)] : nil; if (v) { [self addSubview:_speed]; _speed.name = _network; if (_has) [_speed down:_stats.down up:_stats.up]; } }
- (void)stats:(RTStats)s { _stats = s; _has = YES; [_speed down:s.down up:s.up]; for (RTCounter *c in _counters) [c show:[RTReading of:c.key from:s]]; }
- (void)counterTapped:(RTCounter *)c { [[UISelectionFeedbackGenerator new] selectionChanged]; if (!_has) return; RTReading *r = [RTReading of:c.key from:_stats]; [self flash:@[r.title, [@[r.value, r.detail] componentsJoinedByString:@" "]] for:5]; }

#pragma mark Quick tools

- (void)clockTapped { if (self.tapped) self.tapped(); }
- (void)clockHeld:(UILongPressGestureRecognizer *)g { if (g.state == UIGestureRecognizerStateBegan && self.held) self.held(); }
- (BOOL)showsTools { return _tools != nil; }
- (void)setTools:(NSArray<NSArray *> *)tools { // [key, title, on]; eight keys over the clock, nil puts the clock back
    UIView *old = _tools; _tools = nil; if (tools) {
        _tools = [[UIView alloc] initWithFrame:_clock.frame]; __weak typeof(self) me = self;
        for (NSUInteger i = 0; i < tools.count && i < 8; i++) { NSString *key = tools[i][0]; UIButton *b = RTToolKey(tools[i], ^{ if (me.tool) me.tool(key); }); b.frame = CGRectMake(i % 4 * 102, i / 4 * 66, 96, 60); [_tools addSubview:b]; }
        [self addSubview:_tools]; if (!old) { _tools.alpha = 0; UIView *t = _tools; [UIView animateWithDuration:.18 animations:^{ t.alpha = 1; self->_clock.alpha = 0; }]; }
    }
    if (!old) return; if (tools) [old removeFromSuperview]; else [UIView animateWithDuration:.18 animations:^{ old.alpha = 0; self->_clock.alpha = 1; } completion:^(BOOL f) { [old removeFromSuperview]; }];
}
@end

#pragma mark - Status bar

// Battery is a green ring around the Dynamic Island, waves on both sides are the two SIMs, and the line along the top is Wi-Fi.
// Without Wi-Fi the line leaves and 4G or 5G rolls in. Phones without an island get the battery around its number.
@implementation RTStatus { CGRect _rest, _core; CGFloat _from, _to; BOOL _island; CALayer *_rails; NSArray<CAShapeLayer *> *_teeth, *_waves[2]; CAShapeLayer *_track, *_fill, *_hole, *_shade, *_cable, *_flow; RTTiles *_left, *_right; double _battery; BOOL _shown, _on, _huge, _known, _plugged, _charging; }
static UIBezierPath *RTPill(CGRect r) {         // clockwise from the middle of the top
    CGFloat k = r.size.height / 2, x0 = CGRectGetMinX(r), x1 = CGRectGetMaxX(r), y0 = CGRectGetMinY(r); UIBezierPath *p = [UIBezierPath bezierPath]; [p moveToPoint:CGPointMake((x0 + x1) / 2, y0)]; [p addLineToPoint:CGPointMake(x1 - k, y0)]; [p addArcWithCenter:CGPointMake(x1 - k, y0 + k) radius:k startAngle:-M_PI_2 endAngle:M_PI_2 clockwise:YES]; [p addLineToPoint:CGPointMake(x0 + k, y0 + 2 * k)]; [p addArcWithCenter:CGPointMake(x0 + k, y0 + k) radius:k startAngle:M_PI_2 endAngle:1.5 * M_PI clockwise:YES]; [p closePath]; return p;
}
- (CAShapeLayer *)stroke:(UIBezierPath *)path width:(CGFloat)w color:(UIColor *)c { CAShapeLayer *l = [CAShapeLayer layer]; l.path = path.CGPath; l.fillColor = nil; l.lineWidth = w; l.strokeColor = c.CGColor; l.lineCap = kCALineCapRound; [self.layer addSublayer:l]; return l; }
- (instancetype)initWithFrame:(CGRect)f island:(CGRect)island {
    if ((self = [super initWithFrame:f])) {
        self.userInteractionEnabled = NO; self.clipsToBounds = YES; _island = !CGRectIsEmpty(island); CGFloat h = f.size.height, mid = _island ? CGRectGetMidY(island) : h < 34 ? h - 10 : MAX(16, h / 2), half = h < 34 ? 7.5 : 11; _rest = _island ? island : CGRectMake(340, mid - half, 60, 2 * half);      // less room beside a Home button's status bar
        _battery = -1;
        _rails = [CALayer layer]; _rails.frame = CGRectMake(0, 0, 430, 10); NSMutableArray *teeth = [NSMutableArray new]; for (int i = 0; i < 48; i++) { CAShapeLayer *t = [CAShapeLayer layer]; t.fillColor = RTLine.CGColor; [_rails addSublayer:t]; [teeth addObject:t]; } _teeth = teeth; [self.layer addSublayer:_rails];
        UIColor *full = RTHex(0x35d56f); _shade = [self stroke:nil width:6 color:[RTHex(0x0b1430) colorWithAlphaComponent:.35]]; _cable = [self stroke:nil width:3.6 color:[full colorWithAlphaComponent:.6]]; _flow = [self stroke:nil width:3.6 color:RTHex(0xd9ffe6)]; _flow.lineDashPattern = @[@13, @21.4]; _flow.opacity = 0; for (CAShapeLayer *l in @[_shade, _cable]) { l.strokeEnd = 0; l.opacity = 0; }      // the charger's cable, under the ring
        _track = [self stroke:nil width:3.6 color:[full colorWithAlphaComponent:.28]]; _fill = [self stroke:nil width:3.6 color:full]; _fill.strokeEnd = 0; if (_island) { _hole = [self stroke:nil width:0 color:UIColor.blackColor]; _hole.fillColor = UIColor.blackColor.CGColor; }
        CGFloat k = _rest.size.height / 2; CGPoint centers[2] = { CGPointMake(_island ? CGRectGetMinX(_rest) + k : 88, mid), CGPointMake(_island ? CGRectGetMaxX(_rest) - k : 110, mid) };      // beside a notch both SIMs sit on the left
        for (int side = 0; side < 2; side++) { NSMutableArray *all = [NSMutableArray new]; for (int i = 0; i < 4; i++) { CGFloat r = (_island ? k + 20.5 : 18) + i * (_island ? 8 : 5), a = asin(MIN(.9, ((_island ? 11 : 5) + i * 1.5) / r)), base = side && _island ? 0 : M_PI; [all addObject:[self stroke:[UIBezierPath bezierPathWithArcCenter:centers[side] radius:r startAngle:base - a endAngle:base + a clockwise:YES] width:_island ? 4 : 3 color:RTLine]]; } _waves[side] = all; }
        _left = [[RTTiles alloc] initWithEdge:CGPointMake(_island ? CGRectGetMinX(_rest) - 60 : 14, mid) right:_island]; _right = [[RTTiles alloc] initWithEdge:_island ? CGPointMake(CGRectGetMaxX(_rest) + 60, mid) : CGPointMake(CGRectGetMidX(_rest), mid) right:NO]; if (!_island) { _right.middle = YES; CGFloat a = half < 11 ? .58 : .8, b = half < 11 ? .44 : .62; _left.transform = CGAffineTransformMakeScale(a, a); _right.transform = CGAffineTransformMakeScale(b, b); } [self addSubview:_left]; [self addSubview:_right];
        self.isAccessibilityElement = YES; [self fit:_rest from:CGRectGetMinX(_rest) to:CGRectGetMaxX(_rest) animated:NO];
    }
    return self;
}
- (void)set:(CAShapeLayer *)l path:(UIBezierPath *)p animated:(BOOL)animated {
    if (animated && l.path) { CASpringAnimation *a = [CASpringAnimation animationWithKeyPath:@"path"]; a.fromValue = (__bridge id)(((CAShapeLayer *)l.presentationLayer).path ?: l.path); a.toValue = (__bridge id)p.CGPath; a.stiffness = 190; a.damping = 22; a.duration = a.settlingDuration; [l addAnimation:a forKey:@"path"]; }
    [CATransaction begin]; [CATransaction setDisableActions:YES]; l.path = p.CGPath; [CATransaction commit];
}
- (void)fit:(CGRect)core from:(CGFloat)from to:(CGFloat)to animated:(BOOL)animated {      // from and to: everything the island covers, a second bubble included
    if (!_island) { core = _rest; from = CGRectGetMinX(_rest); to = CGRectGetMaxX(_rest); } if (fabs(core.size.width - _core.size.width) < 1 && fabs(core.size.height - _core.size.height) < 1 && fabs(core.origin.x - _core.origin.x) < 1 && fabs(from - _from) < 1 && fabs(to - _to) < 1) return;
    _core = core; _from = from; _to = to; CGFloat in = _island ? 2.2 : 0, room = MIN(from, 430 - to), shift[2] = { from - CGRectGetMinX(_rest), to - CGRectGetMaxX(_rest) }; BOOL huge = _island && core.size.height > _rest.size.height + 12; _crowded = _island && (huge || room < CGRectGetMinX(_rest) - 14);
    for (CAShapeLayer *l in @[_track, _fill]) [self set:l path:RTPill(CGRectInset(core, -in, -in)) animated:animated]; if (_hole) [self set:_hole path:RTPill(core) animated:animated];
    CGRect out = CGRectInset(core, -in, -in); CGFloat y = _island ? CGRectGetMaxY(out) : CGRectGetMidY(out), end = CGRectGetMaxX(out) - (_island ? out.size.height / 2 : 0); UIBezierPath *line = [UIBezierPath bezierPath]; [line moveToPoint:CGPointMake(432, y)]; [line addLineToPoint:CGPointMake(end, y)]; for (CAShapeLayer *l in @[_shade, _cable, _flow]) [self set:l path:line animated:animated]; _huge = huge;
    CGFloat w = 430.0 / 48;
    [CATransaction begin]; [CATransaction setDisableActions:!animated]; [CATransaction setAnimationDuration:.4]; float ring = huge ? 0 : 1; _track.opacity = _fill.opacity = ring; _hole.opacity = ring; [self cable]; for (int side = 0; side < 2; side++) for (CAShapeLayer *l in _waves[side]) { l.position = CGPointMake(shift[side], 0); l.opacity = !_island || (room > 62 && !huge) ? 1 : 0; } [CATransaction commit];
    [CATransaction begin]; [CATransaction setDisableActions:YES]; for (int i = 0; i < 48; i++) { CGFloat x = i * w; BOOL low = x > CGRectGetMinX(core) - 12 && x < CGRectGetMaxX(core) + 8; _teeth[i].path = [UIBezierPath bezierPathWithRect:CGRectMake(x, 0, w * .56, i % 4 || low ? 6 : 9)].CGPath; } [CATransaction commit];
    CGFloat text = _crowded ? 0 : 1; [UIView animateWithDuration:animated ? .2 : 0 animations:^{ self->_left.alpha = self->_right.alpha = text; }];
}
- (void)rest { [self fit:_rest from:CGRectGetMinX(_rest) to:CGRectGetMaxX(_rest) animated:!self.hidden && self.window]; }
- (void)cable { float see = _plugged && !_huge ? 1 : 0; _shade.opacity = _cable.opacity = see; _flow.opacity = see && _charging ? 1 : 0; }      // a grown island covers its place
- (void)still { [_flow removeAnimationForKey:@"flow"]; }
- (void)battery:(double)b plugged:(BOOL)plugged charging:(BOOL)charging watts:(double)watts {
    if (isnan(b)) return; _fill.strokeEnd = MAX(.004, MIN(1, b)); BOOL hot = b < .2 && !charging; UIColor *full = RTHex(0x35d56f), *c = hot ? RTHot : full; _fill.strokeColor = c.CGColor; _track.strokeColor = [c colorWithAlphaComponent:.28].CGColor; _battery = b;
    if (!_known || plugged != _plugged || charging != _charging) {      // the cable slides in from the side, and out again
        BOOL moving = _known && self.window && !RTCalm(); _known = YES; _plugged = plugged; _charging = charging; [CATransaction begin]; [CATransaction setDisableActions:!moving]; [CATransaction setAnimationDuration:.5]; _shade.strokeEnd = _cable.strokeEnd = plugged ? 1 : 0; [self cable]; [CATransaction commit];
    }
    if (!charging || RTCalm()) [self still]; else if (self.window && ![_flow animationForKey:@"flow"]) { CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"lineDashPhase"]; a.fromValue = @34.4; a.toValue = @0; a.duration = 1.4; a.repeatCount = HUGE_VALF; a.preferredFrameRateRange = CAFrameRateRangeMake(10, 30, 30); [_flow addAnimation:a forKey:@"flow"]; }
    BOOL power = charging && !isnan(watts) && watts >= 1 && ((NSInteger)(CACurrentMediaTime() / 4) & 1); _right.tint = plugged ? full : nil; _right.bright = charging;      // the number and the watts take turns
    [_right show:power ? [NSString stringWithFormat:@"%.0fW", MIN(99, watts)] : [NSString stringWithFormat:@"%.0f", MAX(0, MIN(1, b)) * 100] symbol:charging ? @"bolt.fill" : plugged ? @"powerplug.fill" : nil hot:hot];
}
- (void)air:(RTAir)a wifi:(double)wifi mobile:(NSString *)mobile day:(NSInteger)day {      // wifi below zero: not connected
    BOOL two = a.two >= 0; NSInteger bars[2] = { a.one, two ? a.two : a.one };
    for (int side = 0; side < 2; side++) { UIColor *on = two && a.data != side ? RTText : RTWheel; for (int i = 0; i < 4; i++) { _waves[side][i].hidden = bars[side] < 0; _waves[side][i].strokeColor = (i < bars[side] ? on : RTLine).CGColor; } }
    BOOL line = wifi >= 0; NSInteger lit = lround(MAX(0, MIN(1, wifi)) * 48); if (line) for (NSInteger i = 0; i < 48; i++) _teeth[i].fillColor = (i < lit ? RTWheel : RTLine).CGColor;
    BOOL plane = a.airplane && !line; [_left show:plane ? @"" : line ? @(day).stringValue : mobile ?: @"OFF" symbol:plane ? @"airplane" : nil hot:NO];      // the date on Wi-Fi, else what carries the internet
    self.accessibilityLabel = [NSString stringWithFormat:@"Battery %.0f percent%@, %@", MAX(0, _battery) * 100, _charging ? @", charging" : _plugged ? @", charger connected" : @"", line ? @"Wi-Fi" : plane ? @"airplane mode" : mobile ?: @"no internet"]; if (_shown && line == _on) return; BOOL still = !_shown; _shown = YES; _on = line;
    [CATransaction begin]; [CATransaction setDisableActions:still]; [CATransaction setAnimationDuration:.4]; _rails.position = CGPointMake(215, line ? 5 : -8); [CATransaction commit];
}
@end
