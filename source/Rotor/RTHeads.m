// The top of the four styles in RTBoards.m: the clock, the lines that go by, the live indicators and the speed.
// It lies over the apps from the status bar to the keys and lets touches through where it is empty. On the track the indicators sit between the bends of the belt.
#import "Rotor.h"

static UILabel *RTWords(UIFont *f, UIColor *c, NSTextAlignment a) { UILabel *l = [UILabel new]; l.font = f; l.textColor = c; l.textAlignment = a; l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = .7; return l; }

@interface RTCell : UIControl                  // an indicator as two words: above each other, or side by side on the display
@property(nonatomic, copy) NSString *key;
- (instancetype)initWithKey:(NSString *)key name:(NSString *)name side:(BOOL)side;
- (void)show:(RTReading *)r;
- (void)name:(NSString *)name value:(NSString *)value;
- (void)ink:(UIColor *)ink;                    // on a colored ground both words take this color
@end
@implementation RTCell { UILabel *_name, *_value; BOOL _side, _hot; UIColor *_ink; }
- (instancetype)initWithKey:(NSString *)key name:(NSString *)name side:(BOOL)side {
    if ((self = [super initWithFrame:CGRectZero])) { _key = [key copy]; _side = side; _name = RTWords(RTFont(side ? 14 : 12.5, UIFontWeightSemibold), RTDim, NSTextAlignmentLeft); _name.text = name; _value = RTWords([UIFont monospacedDigitSystemFontOfSize:side ? 14 : 20 weight:UIFontWeightHeavy], RTText, side ? NSTextAlignmentRight : NSTextAlignmentLeft); _value.text = @"–"; [self addSubview:_name]; [self addSubview:_value]; self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton; self.accessibilityLabel = name; } return self;
}
- (void)layoutSubviews { [super layoutSubviews]; CGFloat w = self.bounds.size.width, h = self.bounds.size.height; if (_side) { _name.frame = CGRectMake(0, 0, w * .5, h); _value.frame = CGRectMake(w * .5, 0, w * .5, h); } else { if (h < 40) { _name.font = RTFont(11.5, UIFontWeightSemibold); _value.font = [UIFont monospacedDigitSystemFontOfSize:17 weight:UIFontWeightHeavy]; _name.frame = CGRectMake(0, 0, w, 14); _value.frame = CGRectMake(0, 13, w, 20); } else { _name.frame = CGRectMake(0, 0, w, 17); _value.frame = CGRectMake(0, 17, w, 25); } } }
- (void)colors { _name.textColor = _ink ?: _hot ? RTHot : RTDim; _value.textColor = _ink ?: _hot ? RTHot : RTText; }
- (void)ink:(UIColor *)c { _ink = c; [self colors]; }
- (void)name:(NSString *)name value:(NSString *)value { if (![_name.text isEqual:name]) _name.text = self.accessibilityLabel = name; if (![_value.text isEqual:value]) _value.text = self.accessibilityValue = value; }
- (void)show:(RTReading *)r {
    if ([r.value isEqual:@"–"] && r.span > 0 && ![_value.text isEqual:@"–"]) return;      // the first moment back on the home screen: keep the last number
    BOOL close = !r.unit.length || [r.unit isEqual:@"%"] || [r.unit isEqual:@"°"]; [self name:_name.text value:[NSString stringWithFormat:close ? @"%@%@" : @"%@ %@", r.value, r.unit ?: @""]]; if (_hot != r.hot) { _hot = r.hot; [self colors]; }
}
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; self.alpha = h ? .55 : 1; }
@end

@interface RTHead : UIView <RTTop>
- (instancetype)initWithStyle:(NSString *)style;
@end
@implementation RTHead {
    BOOL _track, _map, _pads, _flaps, _has, _off, _lcdSpeed; UIView *_panel, *_tools; UIControl *_clock, *_tape; UILabel *_big, *_date, *_count, *_rows[2]; NSArray<RTCell *> *_cells, *_pair; RTSpeed *_speed; RTStats _stats; CGRect _toolArea; NSInteger _lineCount; UIColor *_ink;
    NSArray<NSArray<NSString *> *> *_lines; NSUInteger _at, _beats, _flash; NSMutableArray<CAShapeLayer *> *_segments; NSMutableArray<RTSplit *> *_splits; int _digit[4], _card[4]; BOOL _turning[4]; CADisplayLink *_link; CFTimeInterval _since; CGFloat _splitTall;
}
@synthesize tapped = _tapped, held = _held, line = _line, tool = _tool, showsSpeed = _showsSpeed, network = _network;

- (instancetype)initWithStyle:(NSString *)style {
    if ((self = [super initWithFrame:CGRectZero])) {
        _track = [style isEqual:@"track"]; _map = [style isEqual:@"lines"]; _pads = [style isEqual:@"pads"]; _flaps = [style isEqual:@"flaps"]; _cells = @[]; for (int i = 0; i < 4; i++) _digit[i] = -1; _lineCount = _pads ? 1 : 2;
        if (_map || _pads) { _panel = [UIView new]; _panel.userInteractionEnabled = NO; _panel.layer.cornerRadius = 22; _panel.layer.cornerCurve = kCACornerCurveContinuous; _panel.backgroundColor = _pads && !RTLightPage() ? RTBlend(RTBlend(RTBase, [UIColor colorWithRed:0 green:0 blue:0 alpha:1], .45), RTWheel, .07) : RTSolid; if (_pads) { _panel.layer.borderWidth = 3; _panel.layer.borderColor = RTLine.CGColor; } [self addSubview:_panel]; }
        _clock = [UIControl new]; [_clock addTarget:self action:@selector(clockTapped) forControlEvents:UIControlEventTouchUpInside]; [_clock addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(clockHeld:)]]; _clock.isAccessibilityElement = YES; _clock.accessibilityTraits = UIAccessibilityTraitButton; [self addSubview:_clock];
        if (_track || _map) { _big = RTWords([UIFont monospacedDigitSystemFontOfSize:_track ? 140 : 60 weight:UIFontWeightHeavy], RTText, NSTextAlignmentLeft); [_clock addSubview:_big]; _date = RTWords(RTFont(_track ? 18 : 16, UIFontWeightSemibold), RTDim, _track ? NSTextAlignmentLeft : NSTextAlignmentRight); [_clock addSubview:_date]; }
        if (_pads) { _segments = [NSMutableArray new]; for (int i = 0; i < 30; i++) { CAShapeLayer *s = [CAShapeLayer layer]; s.actions = @{ @"fillColor": NSNull.null }; [_clock.layer addSublayer:s]; [_segments addObject:s]; } [self shapeDigits]; }
        _tape = [UIControl new]; [_tape addTarget:self action:@selector(lineTapped) forControlEvents:UIControlEventTouchUpInside]; _tape.clipsToBounds = YES; _tape.isAccessibilityElement = YES; _tape.accessibilityTraits = UIAccessibilityTraitButton; _tape.accessibilityLabel = @"Notifications and reminders"; [self addSubview:_tape]; if (_flaps) { _tape.backgroundColor = RTFlapBack(); _tape.layer.cornerRadius = 14; }
        for (int i = 0; i < 2; i++) { _rows[i] = RTWords(RTFont(16, UIFontWeightMedium), RTText, NSTextAlignmentLeft); _rows[i].adjustsFontSizeToFitWidth = NO; _rows[i].lineBreakMode = NSLineBreakByTruncatingTail; [_tape addSubview:_rows[i]]; }
        _count = RTWords([UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightHeavy], RTInk, NSTextAlignmentCenter); _count.backgroundColor = RTWheel; _count.layer.cornerRadius = 7; _count.clipsToBounds = YES; _count.hidden = YES; [_tape addSubview:_count]; [self beat];
    }
    return self;
}
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { UIView *v = [super hitTest:p withEvent:e]; return v == self ? nil : v; }
- (void)didMoveToWindow { [super didMoveToWindow]; if (!self.window) [self settle]; }

#pragma mark Places

- (CGRect)fit:(CGFloat)room {
    BOOL big = room > 720; NSInteger n = _cells.count; CGFloat y = 0; CGRect board = CGRectZero;
    if (_track) {
        NSInteger runs = MAX(3, MIN(5, (NSInteger)floor((room - 318) / 126) + 1)); CGFloat belt = (runs - 1) * 126 + 92, head = room - belt; y = MAX(0, (head - 270) / 2); _date.frame = CGRectMake(8, 0, 386, 24); _big.frame = CGRectMake(2, 22, 398, 132); _clock.frame = CGRectMake(14, y, 402, 154); _tape.frame = CGRectMake(14, y + 164, 402, 58); _toolArea = CGRectMake(14, y + 20, 402, 126); board = CGRectMake(0, head, 430, belt);
        BOOL speed = _showsSpeed && (runs > 3 || n <= 2); NSInteger at = 0; for (NSInteger g = 0; g < runs - 1; g++) { CGFloat x = g % 2 ? 24 : 152, cy = head + 46 + 126 * g + 63 - 16; BOOL mine = speed && g == 1; for (int k = 0; k < 2; k++) { RTCell *c = mine ? _pair[k] : at < n ? _cells[at++] : nil; c.frame = CGRectMake(x + k * 128, cy, 122, 34); } } for (RTCell *c in _pair) c.hidden = !speed; _speed.hidden = YES;
    } else if (_map) {
        CGFloat h = 146; _panel.frame = CGRectMake(14, 0, 402, h); _clock.frame = CGRectMake(14, 0, 402, 80); _big.frame = CGRectMake(18, 12, 236, 62); _date.frame = CGRectMake(250, 44, 134, 24); _tape.frame = CGRectMake(18, 80, 394, 58); _toolArea = CGRectMake(23, 10, 384, 126); y = h + 10; if (n) { for (NSInteger i = 0; i < n; i++) _cells[i].frame = CGRectMake(24 + i * 98, y, 92, 42); y += 50; } if (_showsSpeed) { _speed.frame = CGRectMake(14, y, 402, 26); y += 34; } board = CGRectMake(0, y + 4, 430, room - y - 4);
    } else if (_pads) {
        CGFloat h = 138 + (_showsSpeed ? 28 : 0); _panel.frame = CGRectMake(14, 0, 402, h); _clock.frame = CGRectMake(14, 6, n ? 238 : 402, 94); for (NSInteger i = 0; i < n; i++) _cells[i].frame = CGRectMake(258, 16 + i * 21 + (4 - n) * 10.5, 138, 21); _tape.frame = CGRectMake(20, 102, 390, 28); _speed.frame = CGRectMake(20, 132, 390, 26); _toolArea = CGRectMake(24, 8 + (h - 138) / 2, 382, 122); board = CGRectMake(0, h + 16, 430, room - h - 16);
    } else {
        CGFloat tall = big ? 140 : 100, line = big ? 66 : 38; _lineCount = big ? 2 : 1; _clock.frame = _toolArea = CGRectMake(14, 0, 402, tall); [self splits:tall]; y = tall + 10; if (n) { for (NSInteger i = 0; i < n; i++) _cells[i].frame = CGRectMake(18 + i * 100, y, 94, 42); y += 52; } if (_showsSpeed) { _speed.frame = CGRectMake(14, y, 402, 26); y += 34; } _tape.frame = CGRectMake(14, room - line - 6, 402, line); board = CGRectMake(0, y + 2, 430, room - line - 18 - y);
    }
    CGFloat w = _tape.bounds.size.width, tall = 27, lead = _track ? 8 : _flaps ? 14 : _pads ? 12 : 14, first = (_tape.bounds.size.height - tall * _lineCount) / 2; for (int i = 0; i < 2; i++) { _rows[i].hidden = i >= _lineCount; _rows[i].frame = CGRectMake(lead, first + i * tall, w - lead - (i ? 12 : 52), tall); } [self placeCount]; return board;
}
- (void)placeCount { CGFloat w = MAX(24, ceil([_count sizeThatFits:CGSizeMake(60, 20)].width) + 12); _count.frame = CGRectMake(_tape.bounds.size.width - w - 12, CGRectGetMidY(_rows[0].frame) - 10, w, 20); }

#pragma mark The clock

- (void)shapeDigits {                          // seven segments each, and two dots
    static const CGFloat p[7][6][2] = { { { 5, 0 }, { 31, 0 }, { 25, 7 }, { 11, 7 }, { 11, 7 }, { 5, 0 } }, { { 36, 4 }, { 36, 34 }, { 32, 37 }, { 29, 33 }, { 29, 11 }, { 36, 4 } }, { { 36, 44 }, { 36, 74 }, { 29, 67 }, { 29, 45 }, { 32, 41 }, { 36, 44 } }, { { 5, 78 }, { 31, 78 }, { 25, 71 }, { 11, 71 }, { 11, 71 }, { 5, 78 } }, { { 0, 44 }, { 0, 74 }, { 7, 67 }, { 7, 45 }, { 4, 41 }, { 0, 44 } }, { { 0, 4 }, { 0, 34 }, { 4, 37 }, { 7, 33 }, { 7, 11 }, { 0, 4 } }, { { 6, 39 }, { 10, 35.5 }, { 26, 35.5 }, { 30, 39 }, { 26, 42.5 }, { 10, 42.5 } } };
    static const CGFloat xs[4] = { 0, 47, 112, 159 }; CGAffineTransform t = CGAffineTransformMake(1, 0, -.09, 1, 24, 10);
    for (int d = 0; d < 4; d++) for (int s = 0; s < 7; s++) { UIBezierPath *b = [UIBezierPath bezierPath]; for (int i = 0; i < 6; i++) { CGPoint q = CGPointMake(p[s][i][0] + xs[d], p[s][i][1]); if (i) [b addLineToPoint:q]; else [b moveToPoint:q]; } [b closePath]; [b applyTransform:t]; _segments[d * 7 + s].path = b.CGPath; }
    for (int i = 0; i < 2; i++) { UIBezierPath *b = [UIBezierPath bezierPathWithRect:CGRectMake(94, i ? 50 : 21, 8, 8)]; [b applyTransform:t]; _segments[28 + i].path = b.CGPath; _segments[28 + i].fillColor = RTWheel.CGColor; }
}
- (void)splits:(CGFloat)tall {
    if (_splitTall == tall) return; _splitTall = tall; [self settle]; for (UIView *v in _clock.subviews.copy) [v removeFromSuperview]; _splits = [NSMutableArray new]; static const CGFloat xs[4] = { 0, 97, 213, 310 };
    for (int i = 0; i < 4; i++) { RTSplit *s = [[RTSplit alloc] initWithFrame:CGRectMake(xs[i], 0, 92, tall) corner:15 back:RTFlapBack() make:^UIView *(CGRect b) { UILabel *l = [[UILabel alloc] initWithFrame:b]; l.font = [UIFont monospacedDigitSystemFontOfSize:tall * .86 weight:UIFontWeightHeavy]; l.textAlignment = NSTextAlignmentCenter; l.textColor = RTText; return l; }]; [_clock addSubview:s]; [_splits addObject:s]; _card[i] = 0; _turning[i] = NO; if (_digit[i] >= 0) for (UILabel *l in [s card:0]) l.text = @(_digit[i]).stringValue; }
    for (int i = 0; i < 2; i++) { UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(196, tall / 2 - 25 + i * 40, 10, 10)]; dot.layer.cornerRadius = 5; dot.backgroundColor = RTFlapBack(); dot.userInteractionEnabled = NO; [_clock addSubview:dot]; }
}
- (void)beat {                                 // every couple of seconds while the home screen is in front
    NSDateComponents *c = [NSCalendar.currentCalendar components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:NSDate.date]; int v[4] = { (int)c.hour / 10, (int)c.hour % 10, (int)c.minute / 10, (int)c.minute % 10 }; BOOL same = YES; for (int i = 0; i < 4; i++) same &= v[i] == _digit[i];
    if (!same) {
        _clock.accessibilityLabel = [NSString stringWithFormat:@"%02ld:%02ld", (long)c.hour, (long)c.minute]; static NSDateFormatter *full, *brief; if (!full) { full = [NSDateFormatter new]; [full setLocalizedDateFormatFromTemplate:@"EEEEdMMMM"]; brief = [NSDateFormatter new]; [brief setLocalizedDateFormatFromTemplate:@"EEEdMMM"]; } _date.text = [_track ? full : brief stringFromDate:NSDate.date];
        if (_big) { NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:_clock.accessibilityLabel attributes:@{ NSKernAttributeName: @(_track ? -5 : -1.5) }]; if (_track) [t addAttribute:NSKernAttributeName value:@5 range:NSMakeRange(1, 1)]; _big.attributedText = t; }      // a 4 reaches under the colon
        if (_segments) { static const char *on[10] = { "abcdef", "bc", "abdeg", "abcdg", "bcfg", "acdfg", "acdefg", "abc", "abcdefg", "abcdfg" }; UIColor *off = [RTWheel colorWithAlphaComponent:.09]; for (int d = 0; d < 4; d++) for (int s = 0; s < 7; s++) _segments[d * 7 + s].fillColor = (strchr(on[v[d]], 'a' + s) ? RTWheel : off).CGColor; }
        if (_splits) [self settle]; for (int i = 0; i < 4; i++) { if (_splits && v[i] != _digit[i]) { BOOL still = _digit[i] < 0 || !self.window || UIAccessibilityIsReduceMotionEnabled(); int k = still ? _card[i] : 1 - _card[i]; for (UILabel *l in [_splits[i] card:k]) l.text = @(v[i]).stringValue; _turning[i] = !still; } _digit[i] = v[i]; } if (_turning[0] || _turning[1] || _turning[2] || _turning[3]) [self turnOver];
    }
    if (!_flash && (NSInteger)_lines.count > _lineCount && ++_beats % 3 == 0) { _at = (_at + 1) % _lines.count; [self roll:YES]; }
}
- (void)turnOver { [_link invalidate]; _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(turn:)]; _since = 0; [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes]; }
- (void)turn:(CADisplayLink *)link { if (!_since) _since = link.timestamp; CGFloat t = (link.timestamp - _since) / .55; if (t >= 1) { [self settle]; return; } t = t * t * (3 - 2 * t); for (int i = 0; i < 4; i++) if (_turning[i]) [_splits[i] pose:t from:_card[i]]; }
- (void)settle { [_link invalidate]; _link = nil; for (int i = 0; i < 4; i++) if (_turning[i]) { _turning[i] = NO; _card[i] = 1 - _card[i]; [_splits[i] pose:0 from:_card[i]]; } }
- (void)clockTapped { if (self.tapped) self.tapped(); }
- (void)clockHeld:(UILongPressGestureRecognizer *)g { if (g.state == UIGestureRecognizerStateBegan && self.held) self.held(); }

#pragma mark The lines

- (NSAttributedString *)words:(NSArray<NSString *> *)l { if (!l) return nil; NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:l[0] attributes:@{ NSForegroundColorAttributeName: RTWheel, NSFontAttributeName: RTFont(16, UIFontWeightBold) }]; if (l.count > 1 && l[1].length) [t appendAttributedString:[[NSAttributedString alloc] initWithString:[(l[0].length ? @"  " : @"") stringByAppendingString:l[1]] attributes:@{ NSForegroundColorAttributeName: RTText }]]; return t; }
- (void)put:(NSArray<NSString *> *)l row:(int)i moving:(BOOL)moving {
    NSAttributedString *t = [self words:l]; UILabel *r = _rows[i]; if ([t.string ?: @"" isEqual:r.text ?: @""]) return; if (moving && self.window && !UIAccessibilityIsReduceMotionEnabled()) { CATransition *push = [CATransition animation]; push.type = kCATransitionPush; push.subtype = kCATransitionFromTop; push.duration = .35; push.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]; r.clipsToBounds = YES; [r.layer addAnimation:push forKey:@"roll"]; } r.attributedText = t; r.lineBreakMode = NSLineBreakByTruncatingTail;
}
- (void)roll:(BOOL)moving { NSUInteger n = _lines.count; if (!n) return; for (int i = 0; i < 2; i++) [self put:i < (int)n && i < _lineCount ? _lines[(_at + i) % n] : nil row:i moving:moving]; _tape.accessibilityValue = _rows[0].text; }
- (void)setLines:(NSArray<NSArray<NSString *> *> *)lines count:(NSUInteger)count hidden:(BOOL)hidden {
    _off = hidden; if (!_flash) _tape.hidden = hidden; _count.hidden = !count; if (count) { _count.text = count > 99 ? @"99+" : @(count).stringValue; [self placeCount]; } if (!lines.count || [lines isEqual:_lines]) return; BOOL fresh = ![lines[0] isEqual:_lines.firstObject]; _lines = lines; if (fresh || _at >= lines.count) { _at = 0; _beats = 0; } if (!_flash) [self roll:YES];
}
- (void)flash:(NSString *)text { [self flash:@[text] for:2.5]; }
- (void)flash:(NSArray<NSString *> *)l for:(NSTimeInterval)time {
    _tape.hidden = NO; NSUInteger mine = ++_flash; [self put:l row:0 moving:YES]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(time * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (self->_flash != mine) return; self->_flash = 0; self->_beats = 0; self->_tape.hidden = self->_off; [self roll:YES]; });
}
- (void)lineTapped { if (self.line) self.line(); }

#pragma mark Indicators and speed

- (void)setKeys:(NSArray<NSString *> *)keys {
    if ([[_cells valueForKey:@"key"] isEqual:keys]) return; for (RTCell *c in _cells) [c removeFromSuperview]; NSMutableArray *all = [NSMutableArray new];
    for (NSString *k in keys) { RTCell *c = [[RTCell alloc] initWithKey:k name:[RTMeter key:k].name side:_pads]; [c ink:_ink]; [c addTarget:self action:@selector(cellTapped:) forControlEvents:UIControlEventTouchUpInside]; [self addSubview:c]; [all addObject:c]; if (_has) [c show:[RTReading of:k from:_stats]]; } _cells = all;
}
- (void)cellTapped:(RTCell *)c { [[UISelectionFeedbackGenerator new] selectionChanged]; if (!_has) return; RTReading *r = [RTReading of:c.key from:_stats]; [self flash:@[r.title ?: @"", [@[r.value ?: @"", r.detail ?: @""] componentsJoinedByString:@" "]] for:5]; }
- (void)setShowsSpeed:(BOOL)v {
    if (v == _showsSpeed) return; _showsSpeed = v; for (RTCell *c in _pair) [c removeFromSuperview]; _pair = nil; [_speed removeFromSuperview]; _speed = nil; if (!v) return;
    if (_track) { NSMutableArray *two = [NSMutableArray new]; for (int i = 0; i < 2; i++) { RTCell *c = [[RTCell alloc] initWithKey:i ? @"up" : @"down" name:i ? @"Upload" : @"Download" side:NO]; c.userInteractionEnabled = NO; [self addSubview:c]; [two addObject:c]; } _pair = two; } else { _speed = [[RTSpeed alloc] initWithFrame:CGRectMake(14, 0, _pads ? 390 : 402, 26)]; if (_pads) _speed.backgroundColor = UIColor.clearColor; if (_flaps) _speed.backgroundColor = RTFlapBack(); [self addSubview:_speed]; } [self showSpeed];
}
- (void)setNetwork:(NSString *)v { _network = [v copy]; [self showSpeed]; }
- (void)showSpeed { if (_speed) { _speed.name = _network; if (_has) [_speed down:_stats.down up:_stats.up]; return; } if (!_pair.count || !_has || isnan(_stats.down) || isnan(_stats.up)) return; [_pair[0] name:_network.length ? _network : @"Download" value:[@"↓ " stringByAppendingString:[RTSpeed text:_stats.down]]]; [_pair[1] name:@"Upload" value:[@"↑ " stringByAppendingString:[RTSpeed text:_stats.up]]]; }
- (void)stats:(RTStats)s { _stats = s; _has = YES; for (RTCell *c in _cells) [c show:[RTReading of:c.key from:s]]; [self showSpeed]; }
- (void)tone:(UIColor *)ground { UIColor *ink = RTReadable(ground); if ([ink isEqual:_ink]) return; _ink = ink; for (RTCell *c in _cells) [c ink:ink]; }

#pragma mark Quick tools

- (BOOL)showsTools { return _tools != nil; }
- (void)setTools:(NSArray<NSArray *> *)tools { // [key, title, on]; eight keys over the clock, nil puts the clock back
    UIView *old = _tools; _tools = nil; NSArray<UIView *> *under = _map ? @[_clock, _tape] : _pads ? [@[_clock, _tape] arrayByAddingObjectsFromArray:[_cells arrayByAddingObjectsFromArray:_speed ? @[(id)_speed] : @[]]] : @[_clock];
    if (tools) {
        _tools = [[UIView alloc] initWithFrame:_toolArea]; __weak typeof(self) me = self; CGFloat w = (_toolArea.size.width - 18) / 4, h = MIN(60, (_toolArea.size.height - 6) / 2), top = (_toolArea.size.height - 2 * h - 6) / 2;
        for (NSUInteger i = 0; i < tools.count && i < 8; i++) { NSString *key = tools[i][0]; UIButton *b = RTKeyCap(tools[i][1], nil, 14, [tools[i][2] boolValue], ^{ if (me.tool) me.tool(key); }); b.frame = CGRectMake(i % 4 * (w + 6), top + i / 4 * (h + 6), w, h); [_tools addSubview:b]; }
        [self addSubview:_tools]; if (!old) { _tools.alpha = 0; UIView *t = _tools; [UIView animateWithDuration:.18 animations:^{ t.alpha = 1; for (UIView *v in under) v.alpha = 0; }]; }
    }
    if (!old) return; if (tools) [old removeFromSuperview]; else [UIView animateWithDuration:.18 animations:^{ old.alpha = 0; for (UIView *v in under) v.alpha = 1; } completion:^(BOOL f) { [old removeFromSuperview]; }];
}
@end

UIView<RTTop> *RTMakeHead(NSString *style) { return [[RTHead alloc] initWithStyle:style]; }
