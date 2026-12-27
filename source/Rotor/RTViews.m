// The small pieces: holes, the clock gear, gauges, the feed and list rows.
#import "Rotor.h"

static UILabel *RTLabel(UIFont *font, UIColor *color, NSTextAlignment align) { UILabel *l = [UILabel new]; l.font = font; l.textColor = color; l.textAlignment = align; return l; }

@implementation RTWash
+ (Class)layerClass { return CAGradientLayer.class; }
- (void)setDown:(BOOL)v { _down = v; [self setColors:_colors]; }
- (void)setColors:(NSArray<UIColor *> *)c {
    _colors = c; CAGradientLayer *l = (CAGradientLayer *)self.layer; BOOL two = c.count > 1; self.backgroundColor = two ? nil : c.firstObject; l.colors = two ? @[(id)c[0].CGColor, (id)c[1].CGColor] : nil; l.startPoint = CGPointMake(0, _down ? 0 : .5); l.endPoint = CGPointMake(_down ? 0 : 1, _down ? 1 : .5);
}
@end

@interface RTBlockButton : UIButton
@property(nonatomic, copy) void (^action)(void);
@property(nonatomic, strong) CAGradientLayer *wash;
@end
@implementation RTBlockButton
- (void)layoutSubviews { [super layoutSubviews]; if (!_wash || CGRectEqualToRect(_wash.frame, self.bounds)) return; [CATransaction begin]; [CATransaction setDisableActions:YES]; _wash.frame = self.bounds; [CATransaction commit]; }
- (void)fire { if (self.action) self.action(); }
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; self.alpha = h ? .6 : 1; }
@end
UIButton *RTButton(NSString *title, NSString *symbol, CGFloat size, UIColor *color, void (^action)(void)) {
    RTBlockButton *b = [RTBlockButton buttonWithType:UIButtonTypeCustom]; b.action = action; b.adjustsImageWhenHighlighted = NO;
    b.titleLabel.font = RTFont(size, UIFontWeightBold); b.titleLabel.numberOfLines = 2; b.titleLabel.textAlignment = NSTextAlignmentCenter; b.titleLabel.adjustsFontSizeToFitWidth = YES; b.titleLabel.minimumScaleFactor = .8;
    [b setTitleColor:color forState:UIControlStateNormal]; [b setTitle:title forState:UIControlStateNormal]; b.tintColor = color;
    if (symbol) { [b setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal]; b.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3); b.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3); }
    [b addTarget:b action:@selector(fire) forControlEvents:UIControlEventTouchUpInside]; return b;
}

void RTPaint(UIButton *button, NSArray<UIColor *> *c) {
    RTBlockButton *b = (RTBlockButton *)button; [b.wash removeFromSuperlayer]; b.wash = nil; if (c.count < 2) { b.backgroundColor = c.firstObject; return; }
    CAGradientLayer *g = b.wash = [CAGradientLayer layer]; g.colors = @[(id)c[0].CGColor, (id)c[1].CGColor]; g.startPoint = CGPointMake(0, .5); g.endPoint = CGPointMake(1, .5); g.zPosition = -1; [b.layer insertSublayer:g atIndex:0];      // the button adds its icon below everything later on
    b.backgroundColor = nil; [b setNeedsLayout];
}
UIButton *RTKeyCap(NSString *title, NSString *symbol, CGFloat size, BOOL bright, void (^action)(void)) {
    BOOL glass = RTGlass() != RTGlassNone; UIButton *b = RTButton(title, symbol, size, bright ? RTLabelInk : RTPaneText(), action); RTPaint(b, glass ? @[UIColor.clearColor] : bright ? RTButtonWash() : @[RTSolid]); b.layer.cornerRadius = RTSmooth() ? 18 : 11; b.clipsToBounds = YES; b.contentEdgeInsets = UIEdgeInsetsMake(0, 4, RTSmooth() ? 0 : 5, 4);
    if (glass) { RTPane *pane = [[RTPane alloc] initWithRadius:18 small:NO tint:bright && RTGlass() == RTGlassStained ? RTButtonWash() : nil]; pane.frame = b.bounds; pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; pane.layer.zPosition = -1; [b insertSubview:pane atIndex:0]; return b; }
    if (RTSmooth()) { b.layer.cornerCurve = kCACornerCurveContinuous; if (bright && RTKeyLine()) { b.layer.borderWidth = 1.5; b.layer.borderColor = RTKeyLine().CGColor; } return b; }
    UIView *lip = [[UIView alloc] initWithFrame:CGRectMake(0, -6, 0, 6)]; lip.backgroundColor = bright ? RTLip : RTLine; lip.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin; lip.userInteractionEnabled = NO; [b insertSubview:lip atIndex:0]; return b;
}

static void RTPutApp(UIButton *b, RTApp *a, UIColor *text, CGFloat top) {      // an app on a key: its icon, and its name under it
    RTHole *h = [[RTHole alloc] initWithSize:32 back:UIColor.clearColor tint:RTPaneMark()]; [h showApp:a]; UILabel *l = [UILabel new]; l.text = a.name; l.font = RTFont(11.5, UIFontWeightBold); l.textColor = text; l.textAlignment = NSTextAlignmentCenter; l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = .8; b.accessibilityLabel = a.name;
    for (UIView *v in @[h, l]) { v.translatesAutoresizingMaskIntoConstraints = NO; [b addSubview:v]; } [NSLayoutConstraint activateConstraints:@[[h.widthAnchor constraintEqualToConstant:32], [h.heightAnchor constraintEqualToConstant:32], [h.centerXAnchor constraintEqualToAnchor:b.centerXAnchor], [h.topAnchor constraintEqualToAnchor:b.topAnchor constant:top], [l.topAnchor constraintEqualToAnchor:h.bottomAnchor constant:1], [l.leadingAnchor constraintEqualToAnchor:b.leadingAnchor constant:5], [l.trailingAnchor constraintEqualToAnchor:b.trailingAnchor constant:-5]]];
}
UIButton *RTToolKey(NSArray *t, void (^action)(void)) {
    RTApp *a = t.count > 3 ? t[3] : nil; BOOL on = [t[2] boolValue]; UIButton *b = RTKeyCap(a ? nil : t[1], nil, 14, on, action); if (on && RTGlass()) { b.layer.borderWidth = 2; b.layer.borderColor = RTPaneMark().CGColor; } if (a) RTPutApp(b, a, RTPaneText(), RTSmooth() ? 6 : 4); return b;
}

#pragma mark - Hole

@implementation RTHole { UIImageView *_image; UILabel *_initials; CGFloat _size; UIColor *_back; }
- (instancetype)initWithSize:(CGFloat)s back:(UIColor *)back tint:(UIColor *)tint {
    if ((self = [super initWithFrame:CGRectMake(0, 0, s, s)])) {
        _size = s; _back = back; self.backgroundColor = back; self.layer.cornerRadius = s / 2; self.clipsToBounds = YES; self.userInteractionEnabled = NO;
        _image = [[UIImageView alloc] initWithFrame:self.bounds]; _image.tintColor = tint; [self addSubview:_image];
        _initials = RTLabel(RTMono(s * .34, UIFontWeightHeavy), tint, NSTextAlignmentCenter); _initials.frame = self.bounds; [self addSubview:_initials];
    }
    return self;
}
- (void)shape:(BOOL)round { self.layer.cornerRadius = round ? _size / 2 : 0; self.backgroundColor = round ? _back : UIColor.clearColor; }
- (void)showSymbol:(NSString *)symbol {
    [self shape:YES];
    _initials.text = nil; _image.contentMode = UIViewContentModeCenter; _image.frame = self.bounds;
    _image.image = [[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:_size * .42 weight:UIImageSymbolWeightSemibold]] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}
+ (UIImage *)icon:(NSString *)bid {
    static NSCache *cache; static dispatch_once_t once; dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 160; });
    UIImage *i = [cache objectForKey:bid]; if (i) return i;
    SEL s = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if ([UIImage respondsToSelector:s]) i = ((id (*)(id, SEL, id, NSInteger, CGFloat))objc_msgSend)(UIImage.class, s, bid, 2, UIScreen.mainScreen.scale);
    if (i) [cache setObject:i forKey:bid]; return i;
}
- (void)showApp:(RTApp *)app {
    RTIcons style = RTData.shared.icons; UIImage *real = style == RTIconsLine ? nil : [RTHole icon:app.bid]; BOOL round = style == RTIconsRound || !real; [self shape:round];
    if (real) { _initials.text = nil; _image.contentMode = UIViewContentModeScaleAspectFill; _image.frame = CGRectInset(self.bounds, round ? -2.5 : 0, round ? -2.5 : 0);     // round: cut inside the icon's own corners
        _image.image = [real imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]; return; }
    if (app.symbol && [UIImage systemImageNamed:app.symbol]) { [self showSymbol:app.symbol]; return; }
    _image.image = nil; NSArray<NSString *> *w = [[app.name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] componentsSeparatedByString:@" "];
    #define RTCut(t, n) [(t) substringWithRange:[(t) rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, MIN((n), (t).length))]]
    _initials.text = w.count > 1 && w[1].length ? [RTCut(w[0], 1) stringByAppendingString:RTCut(w[1], 1)] : app.name.length ? RTCut(app.name, 2) : @"?";
}
@end

#pragma mark - Core

@implementation RTCore { CALayer *_gear; CAShapeLayer *_track, *_fill; UILabel *_top, *_main, *_sub; UIView *_face, *_tools; NSString *_subText; NSUInteger _flash; }
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 310, 310)])) {
        CGPoint c = CGPointMake(155, 155); CGFloat scale = UIScreen.mainScreen.scale;
        CAShapeLayer *(^ring)(CGFloat, CGFloat, UIColor *) = ^(CGFloat r, CGFloat w, UIColor *color) { CAShapeLayer *l = [CAShapeLayer layer]; l.path = [UIBezierPath bezierPathWithArcCenter:c radius:r startAngle:-M_PI_2 endAngle:1.5 * M_PI clockwise:YES].CGPath; l.fillColor = nil; l.strokeColor = color.CGColor; l.lineWidth = w; return l; };
        _gear = [CALayer layer]; _gear.frame = self.bounds; _gear.shouldRasterize = YES; _gear.rasterizationScale = scale; _gear.actions = @{ @"transform": NSNull.null };
        CAShapeLayer *teeth = ring(148.4, 10, RTText); teeth.path = [UIBezierPath bezierPathWithArcCenter:c radius:148.4 startAngle:0 endAngle:2 * M_PI clockwise:YES].CGPath; NSNumber *p = @(2 * M_PI * 148.4 / 96); teeth.lineDashPattern = @[p, p];
        CAShapeLayer *dot = [CAShapeLayer layer]; dot.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(151, 18, 8, 8)].CGPath; dot.fillColor = RTText.CGColor;
        [_gear addSublayer:teeth]; [_gear addSublayer:ring(142, 3, RTText)]; [_gear addSublayer:dot]; [self.layer addSublayer:_gear];
        _face = [[UIView alloc] initWithFrame:self.bounds]; [self addSubview:_face];
        _track = ring(118, 11, RTPanel); _fill = ring(118, 11, RTWheel); [_face.layer addSublayer:_track]; [_face.layer addSublayer:_fill];
        _top = RTLabel(RTFont(17, UIFontWeightSemibold), RTDim, NSTextAlignmentCenter); _top.frame = CGRectMake(55, 98, 200, 22);
        _main = RTLabel(RTMono(62, UIFontWeightHeavy), RTText, NSTextAlignmentCenter); _main.frame = CGRectMake(52, 121, 206, 68); _main.adjustsFontSizeToFitWidth = YES; _main.minimumScaleFactor = .5;
        _sub = RTLabel(RTFont(16, UIFontWeightBold), RTWheel, NSTextAlignmentCenter); _sub.frame = CGRectMake(62, 191, 186, 22); _sub.adjustsFontSizeToFitWidth = YES; _sub.minimumScaleFactor = .7;
        for (UIView *v in @[_top, _main, _sub]) [_face addSubview:v];
        _tools = [[UIView alloc] initWithFrame:self.bounds]; _tools.hidden = YES; [self addSubview:_tools];
        [_face addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap)]];
        UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(hold:)]; [_face addGestureRecognizer:hold];
    }
    return self;
}
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e { return hypot(p.x - 155, p.y - 155) < 142; }
- (void)tap { if (self.tapped) self.tapped(); }
- (void)hold:(UILongPressGestureRecognizer *)g { if (g.state == UIGestureRecognizerStateBegan && self.held) self.held(); }
- (void)setGearAngle:(CGFloat)a { _gearAngle = a; _gear.transform = CATransform3DMakeRotation(RTRad(a + self.phase), 0, 0, 1); }
- (void)top:(NSString *)top main:(NSString *)main sub:(NSString *)sub fill:(CGFloat)fill hot:(BOOL)hot {
    if (![_top.text isEqualToString:top]) _top.text = top;
    if (![_main.text isEqualToString:main]) _main.attributedText = [[NSAttributedString alloc] initWithString:main attributes:@{ NSKernAttributeName: @-2 }];
    _subText = sub; if (!_flash) _sub.text = sub;
    _sub.textColor = hot ? RTHot : RTWheel; _fill.strokeColor = (hot ? RTHot : RTWheel).CGColor; _fill.strokeEnd = isnan(fill) ? 0 : MAX(0, MIN(1, fill));
}
- (void)flash:(NSString *)text {
    NSUInteger mine = ++_flash; _sub.text = text;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (self->_flash == mine) { self->_flash = 0; self->_sub.text = self->_subText; } });
}
- (void)setShowsTools:(BOOL)v { if (_showsTools == v) return; _showsTools = v; [UIView transitionWithView:self duration:.22 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction animations:^{ self->_tools.hidden = !v; self->_face.hidden = v; } completion:nil]; }
- (void)setTools:(NSArray<NSArray *> *)tools {
    for (UIView *v in _tools.subviews) [v removeFromSuperview];
    __weak typeof(self) me = self;
    for (NSUInteger i = 0; i < tools.count && i < 6; i++) {
        NSArray *t = tools[i]; BOOL on = [t[2] boolValue]; NSString *key = t[0];
        UIButton *b = RTButton(t[1], nil, 14, on ? RTInk : RTText, ^{ if (me.tool) me.tool(key); });
        b.frame = CGRectMake(31 + (i % 3) * 85, 67 + (i / 3) * 85, 78, 78); b.layer.cornerRadius = 39; b.backgroundColor = on ? RTWheel : RTPanel; b.titleEdgeInsets = UIEdgeInsetsMake(0, 7, 0, 7); if (t.count > 3) { [b setTitle:nil forState:UIControlStateNormal]; RTPutApp(b, t[3], RTText, 13); } [_tools addSubview:b];
    }
    UIButton *close = RTButton(@"Close", nil, 16, RTWheel, ^{ if (me.tool) me.tool(@"close"); }); close.frame = CGRectMake(105, 236, 100, 44); [_tools addSubview:close];
}
@end

#pragma mark - Gauge

@implementation RTGauge { UILabel *_title, *_value; UIView *_bar, *_fill; CGFloat _part; CAShapeLayer *_line, *_under, *_dot; NSMutableArray<NSNumber *> *_past; NSString *_text; }
- (instancetype)initWithKey:(NSString *)key title:(NSString *)title {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 94, 58)])) {
        _key = key; _past = [NSMutableArray new]; self.layer.cornerRadius = 10; self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton; self.accessibilityLabel = title;
        _title = RTLabel(RTFont(13, UIFontWeightSemibold), RTDim, NSTextAlignmentLeft); _title.text = title; _title.frame = CGRectMake(6, 2, 86, 16); _title.adjustsFontSizeToFitWidth = YES; _title.minimumScaleFactor = .8;
        _value = RTLabel([UIFont monospacedDigitSystemFontOfSize:19 weight:UIFontWeightHeavy], RTText, NSTextAlignmentLeft); _value.frame = CGRectMake(6, 17, 86, 24); _value.adjustsFontSizeToFitWidth = YES; _value.minimumScaleFactor = .6; _value.text = @"–";
        _bar = [[UIView alloc] initWithFrame:CGRectMake(6, 45, 82, 6)]; _bar.backgroundColor = RTLine; _fill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 6)]; _bar.layer.cornerRadius = _fill.layer.cornerRadius = 3; _bar.userInteractionEnabled = NO; _bar.hidden = YES; [_bar addSubview:_fill];
        for (UIView *v in @[_title, _value, _bar]) [self addSubview:v];
        NSDictionary *still = @{ @"path": NSNull.null, @"bounds": NSNull.null, @"position": NSNull.null, @"hidden": NSNull.null, @"strokeColor": NSNull.null, @"fillColor": NSNull.null }; CAShapeLayer *(^shape)(void) = ^{ CAShapeLayer *l = [CAShapeLayer layer]; l.frame = CGRectMake(6, 42, 82, 13); l.actions = still; l.hidden = YES; [self.layer addSublayer:l]; return l; };
        _under = shape(); _under.opacity = .22; _line = shape(); _line.fillColor = nil; _line.lineWidth = 2; _line.lineJoin = kCALineJoinRound; _line.lineCap = kCALineCapRound;
        _dot = shape(); _dot.bounds = CGRectZero; _dot.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(-3, -3, 6, 6)].CGPath; _dot.fillColor = RTText.CGColor;
    }
    return self;
}
- (void)show:(RTReading *)r {
    if (isnan(r.raw) && r.span > 0 && _past.count && [r.value isEqual:@"–"]) return;      // the first moment back on the home screen: keep the last number
    NSString *text = [r.value stringByAppendingString:r.unit ?: @""];
    if (![_text isEqualToString:text]) {
        _text = text; self.accessibilityValue = r.unit ? [NSString stringWithFormat:@"%@ %@", r.value, r.unit] : r.value; NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:r.value attributes:@{ NSForegroundColorAttributeName: RTText }];
        if (r.unit) [t appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\u2009" stringByAppendingString:r.unit] attributes:@{ NSFontAttributeName: RTFont(12, UIFontWeightBold), NSForegroundColorAttributeName: RTDim }]]; _value.attributedText = t;
    }
    UIColor *color = r.hot ? RTHot : RTWheel; BOOL live = r.span > 0; _bar.hidden = live || isnan(r.part); _line.hidden = _under.hidden = _dot.hidden = !live || _past.count + (isnan(r.raw) ? 0 : 1) < 2;
    if (live) { if (!isnan(r.raw)) { [_past addObject:@(r.raw)]; if (_past.count > 28) [_past removeObjectAtIndex:0]; } if (!_line.hidden) [self drawFrom:r.low span:r.span color:color]; return; }
    _fill.backgroundColor = color; CGFloat part = MAX(0, MIN(1, isnan(r.part) ? 0 : r.part)); if (fabs(part - _part) < .005) return;
    _part = part; [UIView animateWithDuration:.4 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{ self->_fill.frame = CGRectMake(0, 0, 82 * part, 6); } completion:nil];
}
- (void)drawFrom:(double)low span:(double)span color:(UIColor *)color {      // newest on the right, 28 readings at most
    double least = INFINITY, most = -INFINITY; for (NSNumber *n in _past) { least = MIN(least, n.doubleValue); most = MAX(most, n.doubleValue); }
    double from = isnan(low) ? MIN(least, (least + most - span) / 2) : low, range = MAX(span, most - from); UIBezierPath *line = [UIBezierPath bezierPath]; NSUInteger count = _past.count; CGFloat step = 82.0 / 27; CGPoint p = CGPointZero, first = CGPointZero;
    for (NSUInteger i = 0; i < count; i++) { p = CGPointMake(82 - step * (count - 1 - i), 11.5 - 10 * MAX(0, MIN(1, (_past[i].doubleValue - from) / range))); if (i) [line addLineToPoint:p]; else { first = p; [line moveToPoint:p]; } }
    UIBezierPath *under = [line copy]; [under addLineToPoint:CGPointMake(82, 13)]; [under addLineToPoint:CGPointMake(first.x, 13)]; [under closePath]; _line.path = line.CGPath; _line.strokeColor = color.CGColor; _under.path = under.CGPath; _under.fillColor = color.CGColor; _dot.position = CGPointMake(6 + p.x, 42 + p.y);
}
- (void)setSelected:(BOOL)s { [super setSelected:s]; self.backgroundColor = s ? RTPanel : UIColor.clearColor; }
@end

#pragma mark - Feed

@interface RTFeedCell : UITableViewCell
@end
@implementation RTFeedCell { UILabel *_time, *_title, *_text; UIImageView *_check; }
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    if ((self = [super initWithStyle:style reuseIdentifier:rid])) {
        self.backgroundColor = UIColor.clearColor; self.selectionStyle = UITableViewCellSelectionStyleNone;
        _time = RTLabel(RTMono(14, UIFontWeightMedium), RTDim, NSTextAlignmentLeft); _time.adjustsFontSizeToFitWidth = YES; _title = RTLabel(RTFont(16, UIFontWeightBold), RTWheel, NSTextAlignmentLeft); _text = RTLabel(RTFont(16, UIFontWeightRegular), RTText, NSTextAlignmentLeft);
        _check = [UIImageView new]; _check.tintColor = RTWheel; _check.contentMode = UIViewContentModeCenter; for (UIView *v in @[_time, _title, _text, _check]) [self.contentView addSubview:v];
    }
    return self;
}
- (void)show:(RTNote *)n reminder:(BOOL)reminder width:(CGFloat)w {
    static NSDateFormatter *hour, *day; if (!hour) { hour = [NSDateFormatter new]; hour.dateFormat = @"HH:mm"; day = [NSDateFormatter new]; day.dateFormat = @"d MMM"; }
    _time.text = [[NSCalendar.currentCalendar isDateInToday:n.date] ? hour : day stringFromDate:n.date]; _time.textColor = reminder && n.date.timeIntervalSinceNow < 0 && !n.done ? RTHot : RTDim; _time.frame = CGRectMake(10, 0, 50, 44);
    _check.hidden = !reminder; _title.hidden = reminder; CGFloat x = 68;
    if (reminder) { _check.image = [UIImage systemImageNamed:n.done ? @"checkmark.circle.fill" : @"circle" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]]; _check.frame = CGRectMake(x - 2, 0, 24, 44); x += 32; }
    else { _title.text = n.title; CGFloat t = MIN(130, ceil([_title sizeThatFits:CGSizeMake(200, 44)].width)); _title.frame = CGRectMake(x, 0, t, 44); x += t + 8; }
    _text.attributedText = [[NSAttributedString alloc] initWithString:[RTData.shared isLocked:n.bid] && !reminder ? @"New notification" : n.text ?: @"" attributes:@{ NSStrikethroughStyleAttributeName: @(n.done ? 1 : 0) }]; _text.frame = CGRectMake(x, 0, w - x - 10, 44);
}
@end

@implementation RTFeed { BOOL _compact; NSArray<RTNote *> *_items; UIButton *_tabs[2]; UILabel *_counts[2], *_empty; UITableView *_table; UIView *_box; CAGradientLayer *_fade; }
- (instancetype)initWithFrame:(CGRect)f { return [self initWithFrame:f compact:NO]; }
- (instancetype)initWithFrame:(CGRect)f compact:(BOOL)compact {
    if ((self = [super initWithFrame:f])) {
        _compact = compact; __weak typeof(self) me = self; CGFloat w = (f.size.width - 8) / 2, tall = compact ? 36 : 44;
        for (int i = 0; i < 2; i++) {
            UIButton *b = RTButton(i ? @"Reminders" : @"Notifications", i ? @"checklist" : @"bell.fill", 16, RTText, ^{ [me tab:i]; }); b.frame = CGRectMake(i * (w + 8), 0, w, tall); b.layer.cornerRadius = tall / 2; b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft; b.contentEdgeInsets = UIEdgeInsetsMake(0, 16, 0, 44);
            UILabel *n = RTLabel(RTMono(16, UIFontWeightHeavy), RTInk, NSTextAlignmentCenter); n.layer.cornerRadius = tall / 2 - 7; n.clipsToBounds = YES; [b addSubview:n]; _tabs[i] = b; _counts[i] = n; [self addSubview:b];
        }
        _box = [[UIView alloc] initWithFrame:CGRectMake(0, tall + 4, f.size.width, f.size.height - tall - 4)]; _fade = [CAGradientLayer layer]; _fade.frame = _box.bounds; _fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor]; _fade.locations = @[@0, @.76, @1]; if (compact) { _box.backgroundColor = RTSolid; _box.layer.cornerRadius = 20; _box.clipsToBounds = YES; _box.hidden = YES; } else _box.layer.mask = _fade; [self addSubview:_box];
        _table = [[UITableView alloc] initWithFrame:_box.bounds style:UITableViewStylePlain]; _table.backgroundColor = UIColor.clearColor; _table.separatorStyle = UITableViewCellSeparatorStyleNone; _table.rowHeight = 44; _table.dataSource = self; _table.delegate = self; _table.showsVerticalScrollIndicator = NO; _table.contentInset = UIEdgeInsetsMake(0, 0, 24, 0); _table.scrollsToTop = NO; [_table registerClass:RTFeedCell.class forCellReuseIdentifier:@"n"]; [_box addSubview:_table];
        _empty = RTLabel(RTFont(16, UIFontWeightRegular), RTDim, NSTextAlignmentLeft); _empty.frame = CGRectMake(10, 0, f.size.width - 20, 44); [_box addSubview:_empty]; [self reload];
    }
    return self;
}
- (void)tab:(NSInteger)i { if (_compact) self.open = !(_open && self.showsReminders == i); self.showsReminders = i; }
- (void)setOpen:(BOOL)v { _open = v; if (!_compact) return; _box.hidden = !v; [self reload]; if (self.opened) self.opened(v); }
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e { return [super pointInside:p withEvent:e] && (!_compact || _open || p.y < 42); }
- (void)setShowsReminders:(BOOL)v { _showsReminders = v; _table.contentOffset = CGPointZero; [self reload]; }
// The table only ever reads _items, which changes together with reloadData. Notifications can vanish at any moment.
- (void)reload {
    _items = [(self.showsReminders ? RTData.shared.reminders : RTData.shared.notes) copy] ?: @[];
    NSUInteger left = 0; for (RTNote *n in RTData.shared.reminders) left += !n.done;
    NSUInteger numbers[2] = { RTData.shared.notes.count, left };
    for (int i = 0; i < 2; i++) {
        BOOL on = self.showsReminders == i && (!_compact || _open); UIColor *ink = on ? RTInk : RTText; UIButton *b = _tabs[i]; b.backgroundColor = on ? RTWheel : RTPanel; [b setTitleColor:ink forState:UIControlStateNormal]; b.tintColor = ink;
        UILabel *n = _counts[i]; n.text = numbers[i] > 99 ? @"99+" : @(numbers[i]).stringValue; n.backgroundColor = on ? RTInk : RTWheel; n.textColor = on ? RTWheel : RTInk; CGFloat h = b.bounds.size.height - 14, w = MAX(h, ceil([n sizeThatFits:CGSizeMake(80, 30)].width) + 14); n.frame = CGRectMake(b.bounds.size.width - w - 7, 7, w, h);
        b.accessibilityValue = n.text;
    }
    _empty.text = self.showsReminders ? @"Nothing due today" : @"No notifications"; _empty.hidden = _items.count > 0; [_table reloadData];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _items.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p { RTFeedCell *c = [t dequeueReusableCellWithIdentifier:@"n" forIndexPath:p]; if (p.row < (NSInteger)_items.count) [c show:_items[p.row] reminder:self.showsReminders width:t.bounds.size.width]; return c; }
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p { if (p.row < (NSInteger)_items.count && self.picked) self.picked(_items[p.row], self.showsReminders); }
@end

#pragma mark - App row

@implementation RTAppCell { UILabel *_head, *_name, *_group, *_note, *_mark; RTHole *_hole; UIButton *_star; UIView *_line; }
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    if ((self = [super initWithStyle:style reuseIdentifier:rid])) {
        self.backgroundColor = UIColor.clearColor; self.selectionStyle = UITableViewCellSelectionStyleNone; __weak typeof(self) me = self;
        _line = [[UIView alloc] initWithFrame:CGRectMake(14, 0, 402, 1)]; _line.backgroundColor = RTLine; _head = RTLabel(RTMono(16, UIFontWeightHeavy), RTWheel, NSTextAlignmentLeft); _head.frame = CGRectMake(14, 0, 24, 54);
        _hole = [[RTHole alloc] initWithSize:42 back:RTPanel tint:RTWheel]; _hole.center = CGPointMake(59, 27); _name = RTLabel(RTFont(20, UIFontWeightSemibold), RTText, NSTextAlignmentLeft); _name.frame = CGRectMake(94, 0, 270, 54);
        _star = RTButton(nil, @"star", 19, RTWheel, ^{ if (me.starred) me.starred(); }); _star.frame = CGRectMake(368, 3, 52, 48); _group = RTLabel(RTFont(14, UIFontWeightBold), RTWheel, NSTextAlignmentLeft); _group.frame = CGRectMake(14, 9, 300, 18); _note = RTLabel(RTFont(13, UIFontWeightMedium), RTDim, NSTextAlignmentLeft); _mark = RTLabel(RTFont(11, UIFontWeightHeavy), RTInk, NSTextAlignmentCenter); _mark.text = @"NEW"; _mark.backgroundColor = RTWheel; _mark.layer.cornerRadius = 7; _mark.clipsToBounds = YES;
        for (UIView *v in @[_line, _head, _hole, _name, _star, _group, _note, _mark]) [self.contentView addSubview:v]; [self setGroup:nil note:nil fresh:NO];
    }
    return self;
}
- (void)setGroup:(NSString *)group note:(NSString *)note fresh:(BOOL)fresh {
    CGFloat y = group ? 32 : 0; _group.text = group; _note.text = note; _group.hidden = !group; _note.hidden = !note; _mark.hidden = !fresh; if (group) _line.hidden = NO; _hole.center = CGPointMake(59, y + 27); _star.frame = CGRectMake(368, y + 3, 52, 48); _note.frame = CGRectMake(94, y + 30, 270, 17);
    CGFloat w = fresh ? MIN(218, ceil([_name sizeThatFits:CGSizeMake(300, 30)].width)) : 270; _name.frame = note ? CGRectMake(94, y + 5, w, 25) : CGRectMake(94, y, w, 54); _mark.frame = CGRectMake(94 + w + 9, y + 8, 42, 19);
}
- (void)showApp:(RTApp *)app head:(NSString *)head {
    _head.text = head; _line.hidden = !head; _name.text = app.name; [_hole showApp:app]; BOOL on = [RTData.shared isFavorite:app.bid];
    [_star setImage:[UIImage systemImageNamed:on ? @"star.fill" : @"star" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal]; _star.accessibilityLabel = on ? @"Remove from favorites" : @"Add to favorites";
}
@end
