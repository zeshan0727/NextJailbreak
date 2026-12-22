// The small pieces: holes, the clock gear, gauges, the feed and list rows.
#import "Rotor.h"

static UILabel *RTLabel(UIFont *font, UIColor *color, NSTextAlignment align) { UILabel *l = [UILabel new]; l.font = font; l.textColor = color; l.textAlignment = align; return l; }

@interface RTBlockButton : UIButton
@property(nonatomic, copy) void (^action)(void);
@end
@implementation RTBlockButton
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

@implementation RTCore { CALayer *_gear; CAShapeLayer *_track, *_fill; UILabel *_top, *_main, *_sub; UIView *_face, *_tools, *_targets; NSArray<UILabel *> *_chips; NSInteger _lit; NSString *_subText; NSUInteger _flash; }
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
        _tools = [[UIView alloc] initWithFrame:self.bounds]; _tools.hidden = YES; [self addSubview:_tools]; _targets = [[UIView alloc] initWithFrame:self.bounds]; _targets.hidden = YES; _targets.userInteractionEnabled = NO; [self addSubview:_targets]; _lit = -1;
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
- (void)setShowsTools:(BOOL)v { if (_showsTools == v) return; _showsTools = v; [UIView transitionWithView:self duration:.22 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction animations:^{ self->_tools.hidden = !v; self->_face.hidden = v || !self->_targets.hidden; } completion:nil]; }
// Rows of names inside the clock, as large as they fit. The circle is narrower at the top and bottom, so each row has its own width.
- (void)setTargets:(NSArray<NSString *> *)names {
    for (UIView *v in _targets.subviews) [v removeFromSuperview]; _chips = nil; _lit = -1; BOOL on = names.count > 0;
    if (on) {
        NSMutableArray *chips = [NSMutableArray new];
        for (int size = 16; size >= 12; size--) {
            CGFloat tall = size * 2.5, pitch = tall + 7; NSMutableArray<NSNumber *> *widths = [NSMutableArray new]; for (NSString *n in names) [widths addObject:@(MIN(150, ceil([n sizeWithAttributes:@{ NSFontAttributeName: RTFont(size, UIFontWeightBold) }].width) + size * 1.7))];
            int most = (int)(250 / pitch); BOOL fits = NO;
            for (int rows = 1; rows <= most && !fits; rows++) {
                [chips removeAllObjects]; NSUInteger i = 0;
                for (int r = 0; r < rows && i < names.count; r++) {
                    CGFloat y = (r - (rows - 1) / 2.0) * pitch + (rows < most ? 10 : 0), reach = fabs(y) + tall / 2, room = reach < 132 ? 2 * sqrt(132 * 132 - reach * reach) : 0, used = 0; NSUInteger from = i;
                    while (i < names.count && used + widths[i].doubleValue + (i > from ? 6 : 0) <= room) { used += widths[i].doubleValue + (i > from ? 6 : 0); i++; }
                    CGFloat x = 155 - used / 2; for (NSUInteger k = from; k < i; k++) { UILabel *l = RTLabel(RTFont(size, UIFontWeightBold), RTText, NSTextAlignmentCenter); l.text = names[k]; l.frame = CGRectMake(x, 155 + y - tall / 2, widths[k].doubleValue, tall); l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = .7; l.layer.cornerRadius = tall / 2; l.clipsToBounds = YES; l.backgroundColor = RTPanel; [chips addObject:l]; x += widths[k].doubleValue + 6; }
                }
                fits = i == names.count;
            }
            if (fits) break;
        }
        for (UILabel *l in chips) [_targets addSubview:l]; _chips = [chips copy]; CGFloat top = _chips.count ? CGRectGetMinY(_chips.firstObject.frame) : 155;
        if (top > 56) { UILabel *t = RTLabel(RTFont(15, UIFontWeightSemibold), RTDim, NSTextAlignmentCenter); t.text = @"Move to"; t.frame = CGRectMake(85, top - 26, 140, 20); [_targets addSubview:t]; }
    }
    [UIView transitionWithView:self duration:.18 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction animations:^{ self->_targets.hidden = !on; self->_face.hidden = on || self->_showsTools; if (on) self->_tools.hidden = YES; else self->_tools.hidden = !self->_showsTools; } completion:nil];
}
- (NSInteger)targetAt:(CGPoint)p {
    NSInteger best = -1; CGFloat near = 9; for (NSUInteger i = 0; i < _chips.count; i++) { CGRect f = CGRectMake(_chips[i].center.x - _chips[i].bounds.size.width / 2, _chips[i].center.y - _chips[i].bounds.size.height / 2, _chips[i].bounds.size.width, _chips[i].bounds.size.height); CGFloat dx = MAX(0, MAX(CGRectGetMinX(f) - p.x, p.x - CGRectGetMaxX(f))), dy = MAX(0, MAX(CGRectGetMinY(f) - p.y, p.y - CGRectGetMaxY(f))), d = hypot(dx, dy); if (d < near) { near = d; best = i; } }
    if (best == _lit) return best; NSArray<UILabel *> *chips = _chips; NSInteger was = _lit; _lit = best;
    [UIView animateWithDuration:.14 animations:^{
        if (was >= 0 && was < (NSInteger)chips.count) { chips[was].backgroundColor = RTPanel; chips[was].textColor = RTText; chips[was].transform = CGAffineTransformIdentity; }
        if (best >= 0) { chips[best].backgroundColor = RTWheel; chips[best].textColor = RTInk; chips[best].transform = CGAffineTransformMakeScale(1.14, 1.14); [chips[best].superview bringSubviewToFront:chips[best]]; }
    }];
    return best;
}
- (void)setTools:(NSArray<NSArray *> *)tools {
    for (UIView *v in _tools.subviews) [v removeFromSuperview];
    __weak typeof(self) me = self;
    for (NSUInteger i = 0; i < tools.count && i < 6; i++) {
        NSArray *t = tools[i]; BOOL on = [t[2] boolValue]; NSString *key = t[0];
        UIButton *b = RTButton(t[1], nil, 14, on ? RTInk : RTText, ^{ if (me.tool) me.tool(key); });
        b.frame = CGRectMake(31 + (i % 3) * 85, 67 + (i / 3) * 85, 78, 78); b.layer.cornerRadius = 39; b.backgroundColor = on ? RTWheel : RTPanel; b.titleEdgeInsets = UIEdgeInsetsMake(0, 7, 0, 7); [_tools addSubview:b];
    }
    UIButton *close = RTButton(@"Close", nil, 16, RTWheel, ^{ if (me.tool) me.tool(@"close"); }); close.frame = CGRectMake(105, 236, 100, 44); [_tools addSubview:close];
}
@end

#pragma mark - Gauge

@implementation RTGauge { UILabel *_title, *_value; UIView *_bar, *_fill; CGFloat _part; }
- (instancetype)initWithKey:(NSString *)key title:(NSString *)title {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 94, 46)])) {
        _key = key; self.layer.cornerRadius = 10; self.accessibilityLabel = title;
        _title = RTLabel(RTFont(14, UIFontWeightSemibold), RTDim, NSTextAlignmentLeft); _title.text = title; _title.frame = CGRectMake(6, 8, 50, 20); _title.adjustsFontSizeToFitWidth = YES; _title.minimumScaleFactor = .8;
        _value = RTLabel(RTMono(16, UIFontWeightHeavy), RTText, NSTextAlignmentRight); _value.frame = CGRectMake(44, 7, 44, 20); _value.adjustsFontSizeToFitWidth = YES;
        _bar = [[UIView alloc] initWithFrame:CGRectMake(6, 32, 82, 6)]; _bar.backgroundColor = RTLine; _fill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 6)]; _bar.layer.cornerRadius = _fill.layer.cornerRadius = 3; _bar.userInteractionEnabled = NO; [_bar addSubview:_fill];
        for (UIView *v in @[_title, _value, _bar]) [self addSubview:v];
    }
    return self;
}
- (void)value:(NSString *)value fill:(CGFloat)fill hot:(BOOL)hot {
    if (![_value.text isEqualToString:value]) { _value.text = value; self.accessibilityValue = value; }
    _fill.backgroundColor = hot ? RTHot : RTWheel; fill = MAX(0, MIN(1, isnan(fill) ? 0 : fill)); if (fabs(fill - _part) < .005) return;
    _part = fill; [UIView animateWithDuration:.4 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{ self->_fill.frame = CGRectMake(0, 0, 82 * fill, 6); } completion:nil];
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
        _box = [[UIView alloc] initWithFrame:CGRectMake(0, tall + 4, f.size.width, f.size.height - tall - 4)]; _fade = [CAGradientLayer layer]; _fade.frame = _box.bounds; _fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor]; _fade.locations = @[@0, @.76, @1]; if (compact) { _box.backgroundColor = [RTPanel colorWithAlphaComponent:1]; _box.layer.cornerRadius = 20; _box.clipsToBounds = YES; _box.hidden = YES; } else _box.layer.mask = _fade; [self addSubview:_box];
        _table = [[UITableView alloc] initWithFrame:_box.bounds style:UITableViewStylePlain]; _table.backgroundColor = UIColor.clearColor; _table.separatorStyle = UITableViewCellSeparatorStyleNone; _table.rowHeight = 44; _table.dataSource = self; _table.delegate = self; _table.showsVerticalScrollIndicator = NO; _table.contentInset = UIEdgeInsetsMake(0, 0, 24, 0); _table.scrollsToTop = NO; [_table registerClass:RTFeedCell.class forCellReuseIdentifier:@"n"]; [_box addSubview:_table];
        _empty = RTLabel(RTFont(16, UIFontWeightRegular), RTDim, NSTextAlignmentLeft); _empty.frame = CGRectMake(10, 0, f.size.width - 20, 44); [_box addSubview:_empty]; [self reload];
    }
    return self;
}
- (void)tab:(NSInteger)i { if (_compact) self.open = !(_open && self.showsReminders == i); self.showsReminders = i; }
- (void)setOpen:(BOOL)v { _open = v; if (!_compact) return; _box.hidden = !v; [self reload]; }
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

@implementation RTAppCell { UILabel *_head, *_name; RTHole *_hole; UIButton *_star; UIView *_line; }
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    if ((self = [super initWithStyle:style reuseIdentifier:rid])) {
        self.backgroundColor = UIColor.clearColor; self.selectionStyle = UITableViewCellSelectionStyleNone; __weak typeof(self) me = self;
        _line = [[UIView alloc] initWithFrame:CGRectMake(14, 0, 402, 1)]; _line.backgroundColor = RTLine; _head = RTLabel(RTMono(16, UIFontWeightHeavy), RTWheel, NSTextAlignmentLeft); _head.frame = CGRectMake(14, 0, 24, 54);
        _hole = [[RTHole alloc] initWithSize:42 back:RTPanel tint:RTWheel]; _hole.center = CGPointMake(59, 27); _name = RTLabel(RTFont(20, UIFontWeightSemibold), RTText, NSTextAlignmentLeft); _name.frame = CGRectMake(94, 0, 270, 54);
        _star = RTButton(nil, @"star", 19, RTWheel, ^{ if (me.starred) me.starred(); }); _star.frame = CGRectMake(368, 3, 52, 48); for (UIView *v in @[_line, _head, _hole, _name, _star]) [self.contentView addSubview:v];
    }
    return self;
}
- (void)showApp:(RTApp *)app head:(NSString *)head {
    _head.text = head; _line.hidden = !head; _name.text = app.name; [_hole showApp:app]; BOOL on = [RTData.shared isFavorite:app.bid];
    [_star setImage:[UIImage systemImageNamed:on ? @"star.fill" : @"star" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal]; _star.accessibilityLabel = on ? @"Remove from favorites" : @"Add to favorites"; _star.userInteractionEnabled = YES;
}
- (void)showPicked:(BOOL)on { [_star setImage:[UIImage systemImageNamed:on ? @"checkmark.circle.fill" : @"circle" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal]; _star.accessibilityLabel = on ? @"Added" : @"Not added"; _star.userInteractionEnabled = NO; }
@end
