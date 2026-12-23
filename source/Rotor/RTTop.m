// The top of the shelves: a rolling clock, a line of notifications, rolling counters, and Rotor's own status bar.
// Only changed numbers move, and there are no seconds, so a still screen draws nothing.
#import "Rotor.h"

static UILabel *RTText1(UIFont *f, UIColor *c, NSTextAlignment a) { UILabel *l = [UILabel new]; l.font = f; l.textColor = c; l.textAlignment = a; return l; }

#pragma mark - One rolling digit

@interface RTReel : UIView
- (instancetype)initWithFrame:(CGRect)r tall:(CGFloat)h font:(CGFloat)f color:(UIColor *)c;
- (void)roll:(NSInteger)digit;
@end
@implementation RTReel { CALayer *_strip; CGFloat _h; NSInteger _digit; }
+ (UIImage *)digits:(CGFloat)w tall:(CGFloat)h font:(CGFloat)f {      // 0 to 9 below each other, drawn once
    static NSCache *cache; static dispatch_once_t once; dispatch_once(&once, ^{ cache = [NSCache new]; }); NSString *key = [NSString stringWithFormat:@"%g %g %g %@", w, h, f, RTToHex(RTInk)]; UIImage *i = [cache objectForKey:key]; if (i) return i;
    NSDictionary *look = @{ NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:f weight:UIFontWeightHeavy], NSForegroundColorAttributeName: RTInk };
    i = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w, h * 10)] imageWithActions:^(UIGraphicsImageRendererContext *x) { for (int d = 0; d < 10; d++) { NSString *t = @(d).stringValue; CGSize s = [t sizeWithAttributes:look]; [t drawAtPoint:CGPointMake((w - s.width) / 2, d * h + (h - s.height) / 2) withAttributes:look]; } }];
    [cache setObject:i forKey:key]; return i;
}
- (instancetype)initWithFrame:(CGRect)r tall:(CGFloat)h font:(CGFloat)f color:(UIColor *)c {
    if ((self = [super initWithFrame:r])) {
        _h = h; _digit = -1; self.clipsToBounds = YES; self.userInteractionEnabled = NO; self.backgroundColor = c; CGFloat w = r.size.width; self.layer.cornerRadius = w > 40 ? 10 : 5; UIImage *i = [RTReel digits:w tall:h font:f];
        _strip = [CALayer layer]; _strip.anchorPoint = CGPointZero; _strip.bounds = CGRectMake(0, 0, w, h * 30); _strip.actions = @{ @"position": NSNull.null }; for (int k = 0; k < 3; k++) { CALayer *p = [CALayer layer]; p.frame = CGRectMake(0, k * h * 10, w, h * 10); p.contents = (__bridge id)i.CGImage; p.contentsScale = i.scale; [_strip addSublayer:p]; } [self.layer addSublayer:_strip];
        CAGradientLayer *shade = [CAGradientLayer layer]; shade.frame = self.bounds; UIColor *(^ink)(CGFloat) = ^(CGFloat a) { return [RTInk colorWithAlphaComponent:a]; }; shade.colors = @[(id)ink(1).CGColor, (id)ink(.34).CGColor, (id)ink(0).CGColor, (id)ink(0).CGColor, (id)ink(.34).CGColor, (id)ink(1).CGColor]; shade.locations = @[@0, @.2, @.34, @.66, @.8, @1]; [self.layer addSublayer:shade];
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
        _key = key; _color = color; _name = RTText1(RTFont(12.5, UIFontWeightSemibold), RTDim, NSTextAlignmentLeft); _name.frame = CGRectMake(2, 0, 96, 16); _name.text = [RTMeter key:key].name; _name.adjustsFontSizeToFitWidth = YES; _name.minimumScaleFactor = .8; [self addSubview:_name];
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
    void (^word)(NSString *, CGFloat, UIColor *) = ^(NSString *t, CGFloat size, UIColor *c) { UILabel *l = RTText1(RTFont(size, UIFontWeightHeavy), c, NSTextAlignmentLeft); l.text = t; [l sizeToFit]; l.frame = CGRectMake(x, 0, ceil(l.bounds.size.width), 34); [self->_row addSubview:l]; x += l.bounds.size.width + 3; };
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

#pragma mark - Clock, counters and the notification line

@implementation RTReels { UIControl *_tape, *_clock; UILabel *_now, *_next, *_count; NSArray<RTReel *> *_digits; NSArray<RTCounter *> *_counters; UIView *_tools; NSArray<NSArray<NSString *> *> *_lines; NSUInteger _at, _beats, _flash; RTStats _stats; BOOL _has, _off; }
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:CGRectMake(f.origin.x, f.origin.y, 430, 240)])) {
        _tape = [[UIControl alloc] initWithFrame:CGRectMake(14, 0, 402, 34)]; _tape.backgroundColor = RTPanel; _tape.layer.cornerRadius = 9; _tape.clipsToBounds = YES; [_tape addTarget:self action:@selector(lineTapped) forControlEvents:UIControlEventTouchUpInside]; [self addSubview:_tape]; _tape.isAccessibilityElement = YES; _tape.accessibilityTraits = UIAccessibilityTraitButton; _tape.accessibilityLabel = @"Notifications and reminders";
        _now = RTText1(RTFont(15, UIFontWeightRegular), RTText, NSTextAlignmentLeft); _next = RTText1(RTFont(15, UIFontWeightRegular), RTText, NSTextAlignmentLeft); for (UILabel *l in @[_now, _next]) { l.frame = CGRectMake(14, l == _next ? 34 : 0, 346, 34); [_tape addSubview:l]; }
        _count = RTText1([UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightHeavy], RTInk, NSTextAlignmentCenter); _count.backgroundColor = RTWheel; _count.layer.cornerRadius = 7; _count.clipsToBounds = YES; _count.hidden = YES; [_tape addSubview:_count];
        _clock = [[UIControl alloc] initWithFrame:CGRectMake(14, 42, 402, 128)]; [_clock addTarget:self action:@selector(clockTapped) forControlEvents:UIControlEventTouchUpInside]; [_clock addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(clockHeld:)]]; _clock.isAccessibilityElement = YES; _clock.accessibilityTraits = UIAccessibilityTraitButton; [self addSubview:_clock];
        NSMutableArray *digits = [NSMutableArray new]; const CGFloat xs[4] = { 0, 96, 214, 310 }; for (int i = 0; i < 4; i++) { RTReel *r = [[RTReel alloc] initWithFrame:CGRectMake(xs[i], 0, 92, 128) tall:82 font:78 color:i % 2 ? RTPale(.2) : RTWheel]; [_clock addSubview:r]; [digits addObject:r]; } _digits = digits;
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

- (NSAttributedString *)words:(NSArray<NSString *> *)l { NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:l[0] attributes:@{ NSForegroundColorAttributeName: RTWheel, NSFontAttributeName: RTFont(15, UIFontWeightBold) }]; if (l.count > 1 && l[1].length) [t appendAttributedString:[[NSAttributedString alloc] initWithString:[@"  " stringByAppendingString:l[1]] attributes:@{ NSForegroundColorAttributeName: RTText }]]; return t; }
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
    for (NSString *k in keys) { NSUInteger i = all.count; RTCounter *c = [[RTCounter alloc] initWithKey:k color:i % 2 ? RTPale(.2) : RTWheel]; c.frame = CGRectMake(14 + i * 103, 178, 100, 58); [c addTarget:self action:@selector(counterTapped:) forControlEvents:UIControlEventTouchUpInside]; [self addSubview:c]; [all addObject:c]; if (_has) [c show:[RTReading of:k from:_stats]]; }
    _counters = all;
}
- (void)stats:(RTStats)s { _stats = s; _has = YES; for (RTCounter *c in _counters) [c show:[RTReading of:c.key from:s]]; }
- (void)counterTapped:(RTCounter *)c { [[UISelectionFeedbackGenerator new] selectionChanged]; if (!_has) return; RTReading *r = [RTReading of:c.key from:_stats]; [self flash:@[r.title, [@[r.value, r.detail] componentsJoinedByString:@" "]] for:5]; }

#pragma mark Quick tools

- (void)clockTapped { if (self.tapped) self.tapped(); }
- (void)clockHeld:(UILongPressGestureRecognizer *)g { if (g.state == UIGestureRecognizerStateBegan && self.held) self.held(); }
- (BOOL)showsTools { return _tools != nil; }
- (void)setTools:(NSArray<NSArray *> *)tools { // [key, title, on]; eight keys over the clock, nil puts the clock back
    UIView *old = _tools; _tools = nil; if (tools) {
        _tools = [[UIView alloc] initWithFrame:_clock.frame]; _tools.backgroundColor = RTBack; __weak typeof(self) me = self;
        for (NSUInteger i = 0; i < tools.count && i < 8; i++) { NSString *key = tools[i][0]; BOOL on = [tools[i][2] boolValue]; UIButton *b = RTKeyCap(tools[i][1], nil, 14, on, ^{ if (me.tool) me.tool(key); }); b.frame = CGRectMake(i % 4 * 102, i / 4 * 66, 96, 60); [_tools addSubview:b]; }
        [self addSubview:_tools]; if (!old) { _tools.alpha = 0; UIView *t = _tools; [UIView animateWithDuration:.18 animations:^{ t.alpha = 1; }]; }
    }
    if (!old) return; if (tools) [old removeFromSuperview]; else [UIView animateWithDuration:.18 animations:^{ old.alpha = 0; } completion:^(BOOL f) { [old removeFromSuperview]; }];
}
@end

#pragma mark - Status bar

// Battery runs around the Dynamic Island, waves on both sides are the two SIMs, and the line along the top is Wi-Fi.
// Without Wi-Fi the line leaves and 4G or 5G rolls in. Phones without an island get the battery around its number.
@implementation RTStatus { CGRect _rest, _core; CGFloat _from, _to; BOOL _island; CALayer *_rails, *_under; NSArray<CAShapeLayer *> *_teeth, *_waves[2]; CAShapeLayer *_cog, *_track, *_fill, *_hole; UIView *_box; UILabel *_day, *_net, *_charge; double _battery, _wifi; RTAir _air; BOOL _shown, _on; NSString *_mobile; }
static UIBezierPath *RTPill(CGRect r) {         // clockwise from the middle of the top
    CGFloat k = r.size.height / 2, x0 = CGRectGetMinX(r), x1 = CGRectGetMaxX(r), y0 = CGRectGetMinY(r); UIBezierPath *p = [UIBezierPath bezierPath]; [p moveToPoint:CGPointMake((x0 + x1) / 2, y0)]; [p addLineToPoint:CGPointMake(x1 - k, y0)]; [p addArcWithCenter:CGPointMake(x1 - k, y0 + k) radius:k startAngle:-M_PI_2 endAngle:M_PI_2 clockwise:YES]; [p addLineToPoint:CGPointMake(x0 + k, y0 + 2 * k)]; [p addArcWithCenter:CGPointMake(x0 + k, y0 + k) radius:k startAngle:M_PI_2 endAngle:1.5 * M_PI clockwise:YES]; [p closePath]; return p;
}
- (CAShapeLayer *)stroke:(UIBezierPath *)path width:(CGFloat)w color:(UIColor *)c { CAShapeLayer *l = [CAShapeLayer layer]; l.path = path.CGPath; l.fillColor = nil; l.lineWidth = w; l.strokeColor = c.CGColor; l.lineCap = kCALineCapRound; [self.layer addSublayer:l]; return l; }
- (instancetype)initWithFrame:(CGRect)f island:(CGRect)island {
    if ((self = [super initWithFrame:f])) {
        self.userInteractionEnabled = NO; self.clipsToBounds = YES; _island = !CGRectIsEmpty(island); CGFloat h = f.size.height, mid = _island ? CGRectGetMidY(island) : MAX(16, h / 2); _rest = _island ? island : CGRectMake(340, mid - 11, 60, 22); _battery = -1;
        _rails = [CALayer layer]; _rails.frame = CGRectMake(0, 0, 430, 10); NSMutableArray *teeth = [NSMutableArray new]; for (int i = 0; i < 48; i++) { CAShapeLayer *t = [CAShapeLayer layer]; t.fillColor = RTLine.CGColor; [_rails addSublayer:t]; [teeth addObject:t]; } _teeth = teeth; [self.layer addSublayer:_rails];
        _under = [CALayer layer]; _under.frame = CGRectMake(0, 0, 430, h + 20); _under.masksToBounds = YES; [self.layer addSublayer:_under]; _cog = [self stroke:nil width:_island ? 4 : 3 color:RTText]; _cog.lineCap = kCALineCapButt; _cog.actions = @{ @"lineDashPhase": NSNull.null }; [_under addSublayer:_cog];
        _track = [self stroke:nil width:3.6 color:RTPanel]; _fill = [self stroke:nil width:3.6 color:RTWheel]; _fill.strokeEnd = 0; if (_island) { _hole = [self stroke:nil width:0 color:UIColor.blackColor]; _hole.fillColor = UIColor.blackColor.CGColor; }
        CGFloat k = _rest.size.height / 2; CGPoint centers[2] = { CGPointMake(_island ? CGRectGetMinX(_rest) + k : 88, mid), CGPointMake(_island ? CGRectGetMaxX(_rest) - k : 110, mid) };      // beside a notch both SIMs sit on the left
        for (int side = 0; side < 2; side++) { NSMutableArray *all = [NSMutableArray new]; for (int i = 0; i < 4; i++) { CGFloat r = (_island ? k + 20.5 : 18) + i * (_island ? 8 : 5), a = asin(MIN(.9, ((_island ? 11 : 5) + i * 1.5) / r)), base = side && _island ? 0 : M_PI; [all addObject:[self stroke:[UIBezierPath bezierPathWithArcCenter:centers[side] radius:r startAngle:base - a endAngle:base + a clockwise:YES] width:_island ? 4 : 3 color:RTLine]]; } _waves[side] = all; }
        CGFloat edge = _island ? CGRectGetMinX(_rest) - 54 : 52; _box = [[UIView alloc] initWithFrame:CGRectMake(18, mid - 15, edge - 18, 30)]; _box.clipsToBounds = YES; [self addSubview:_box]; _day = RTText1(RTFont(15, UIFontWeightHeavy), RTText, NSTextAlignmentRight); _net = RTText1(RTFont(19, UIFontWeightHeavy), RTWheel, NSTextAlignmentRight); _day.frame = _box.bounds; _net.frame = CGRectMake(0, 30, edge - 18, 30); for (UILabel *l in @[_day, _net]) { l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = .7; [_box addSubview:l]; }
        _charge = RTText1([UIFont monospacedDigitSystemFontOfSize:_island ? 15 : 13 weight:UIFontWeightHeavy], RTText, _island ? NSTextAlignmentLeft : NSTextAlignmentCenter); _charge.frame = _island ? CGRectMake(CGRectGetMaxX(_rest) + 54, mid - 15, 76, 30) : _rest; _charge.adjustsFontSizeToFitWidth = YES; _charge.minimumScaleFactor = .7; [self addSubview:_charge];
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
    _core = core; _from = from; _to = to; CGFloat out = _island ? 7 : 4.5, in = _island ? 2.2 : 0, room = MIN(from, 430 - to), shift[2] = { from - CGRectGetMinX(_rest), to - CGRectGetMaxX(_rest) }; BOOL huge = _island && core.size.height > _rest.size.height + 12; CGRect outer = CGRectInset(core, -out, -out); _crowded = _island && (huge || room < CGRectGetMinX(_rest) - 14);
    [self set:_cog path:RTPill(outer) animated:animated]; for (CAShapeLayer *l in @[_track, _fill]) [self set:l path:RTPill(CGRectInset(core, -in, -in)) animated:animated]; if (_hole) [self set:_hole path:RTPill(core) animated:animated];
    CGFloat round = 2 * (outer.size.width - outer.size.height) + M_PI * outer.size.height, w = 430.0 / 48; NSNumber *tooth = @(round / (2 * lround(round / (_island ? 10.6 : 8)))); _cog.lineDashPattern = @[tooth, tooth];
    [CATransaction begin]; [CATransaction setDisableActions:!animated]; [CATransaction setAnimationDuration:.4]; float ring = huge ? 0 : 1; _cog.opacity = _track.opacity = _fill.opacity = ring; _hole.opacity = ring; for (int side = 0; side < 2; side++) for (CAShapeLayer *l in _waves[side]) { l.position = CGPointMake(shift[side], 0); l.opacity = !_island || (room > 62 && !huge) ? 1 : 0; } [CATransaction commit];
    [CATransaction begin]; [CATransaction setDisableActions:YES]; for (int i = 0; i < 48; i++) { CGFloat x = i * w; BOOL low = _island && x > CGRectGetMinX(core) - 12 && x < CGRectGetMaxX(core) + 8; _teeth[i].path = [UIBezierPath bezierPathWithRect:CGRectMake(x, 0, w * .56, i % 4 || low ? 6 : 9)].CGPath; } [CATransaction commit];
    CGFloat text = _crowded ? 0 : 1; [UIView animateWithDuration:animated ? .2 : 0 animations:^{ self->_box.alpha = self->_charge.alpha = text; }];
}
- (void)rest { [self fit:_rest from:CGRectGetMinX(_rest) to:CGRectGetMaxX(_rest) animated:!self.hidden && self.window]; }
- (void)turn:(CGFloat)a { _cog.lineDashPhase = -fmod(a / 4, 1000); }
- (void)battery:(double)b charging:(BOOL)charging {
    if (isnan(b)) return; _fill.strokeEnd = MAX(.004, MIN(1, b)); BOOL hot = b < .2 && !charging; _fill.strokeColor = (hot ? RTHot : RTWheel).CGColor; _battery = b;
    NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:[NSString stringWithFormat:@"%.0f%%", b * 100] attributes:@{ NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:_island ? 15 : 13 weight:UIFontWeightHeavy], NSForegroundColorAttributeName: hot ? RTHot : RTText }];
    if (charging) [t appendAttributedString:[NSAttributedString attributedStringWithAttachment:[NSTextAttachment textAttachmentWithImage:[[UIImage systemImageNamed:@"bolt.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:_island ? 12 : 9 weight:UIImageSymbolWeightBold]] imageWithTintColor:RTWheel renderingMode:UIImageRenderingModeAlwaysOriginal]]]]; _charge.attributedText = t;
}
- (void)air:(RTAir)a wifi:(double)wifi mobile:(NSString *)mobile day:(NSString *)day {      // wifi below zero: not connected
    BOOL two = a.two >= 0; NSInteger bars[2] = { a.one, two ? a.two : a.one };
    for (int side = 0; side < 2; side++) { UIColor *on = two && a.data != side ? RTText : RTWheel; for (int i = 0; i < 4; i++) { _waves[side][i].hidden = bars[side] < 0; _waves[side][i].strokeColor = (i < bars[side] ? on : RTLine).CGColor; } }
    BOOL line = wifi >= 0; NSInteger lit = lround(MAX(0, MIN(1, wifi)) * 48); if (line) for (NSInteger i = 0; i < 48; i++) _teeth[i].fillColor = (i < lit ? RTWheel : RTLine).CGColor;
    _day.text = day; if (a.airplane) { _net.attributedText = [NSAttributedString attributedStringWithAttachment:[NSTextAttachment textAttachmentWithImage:[[UIImage systemImageNamed:@"airplane" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightBold]] imageWithTintColor:RTWheel renderingMode:UIImageRenderingModeAlwaysOriginal]]]; } else _net.attributedText = [[NSAttributedString alloc] initWithString:mobile ?: @"No data" attributes:@{ NSFontAttributeName: RTFont(mobile ? 19 : 14, UIFontWeightHeavy), NSForegroundColorAttributeName: RTWheel }];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, battery %.0f percent, %@", day, MAX(0, _battery) * 100, line ? @"Wi-Fi" : a.airplane ? @"airplane mode" : _net.text]; if (_shown && line == _on) return; BOOL still = !_shown; _shown = YES; _on = line; CGFloat w = _box.bounds.size.width;
    [CATransaction begin]; [CATransaction setDisableActions:still]; [CATransaction setAnimationDuration:.4]; _rails.position = CGPointMake(215, line ? 5 : -8); CGFloat cut = line && _island ? CGRectGetMinY(_rest) : 0; _under.frame = CGRectMake(0, cut, 430, self.bounds.size.height + 20); _under.bounds = CGRectMake(0, cut, 430, self.bounds.size.height + 20); [CATransaction commit];      // the gear's upper teeth make room for the line
    [UIView animateWithDuration:still ? 0 : .5 delay:0 usingSpringWithDamping:.8 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_day.frame = CGRectMake(0, line ? 0 : -30, w, 30); self->_net.frame = CGRectMake(0, line ? 30 : 0, w, 30); } completion:nil];
}
@end
