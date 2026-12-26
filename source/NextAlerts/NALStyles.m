// Tiles, Dayline and Sentence.
#import "NAL.h"

static const CGFloat kSide = 14;

static NALGroup *NALFind(NSArray<NALGroup *> *groups, NSString *key) { for (NALGroup *g in groups) if ([g.key isEqualToString:key]) return g; return nil; }
static CGFloat NALRoom(NALConfig *c, CGFloat height, CGFloat used) { return c.anchor == 0 ? 0 : MAX(0, c.anchor == 1 ? (height - used) / 2 : height - used); }

#pragma mark - Tiles

@interface NALTile : NALPlate
@property(nonatomic) BOOL open;
@property(nonatomic, copy) void (^act)(void), (^clear)(void);
- (void)fill:(NALGroup *)g stage:(NALStage *)stage;
- (CGFloat)openHeight:(CGFloat)width;
- (CGFloat)closedHeight;
@end
@implementation NALTile {
    UIImageView *_icon; UILabel *_top, *_time, *_big, *_sub; UIButton *_go, *_away;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _icon = [UIImageView new]; _icon.clipsToBounds = YES; _icon.layer.cornerRadius = 5.5; _icon.layer.cornerCurve = kCACornerCurveContinuous;
    _top = [UILabel new]; _time = [UILabel new]; _big = [UILabel new]; _sub = [UILabel new];
    _big.adjustsFontSizeToFitWidth = YES; _big.minimumScaleFactor = 0.62;
    _go = NALButton(); _away = NALButton();
    [_go addTarget:self action:@selector(goTap) forControlEvents:UIControlEventTouchUpInside];
    [_away addTarget:self action:@selector(awayTap) forControlEvents:UIControlEventTouchUpInside];
    for (UIView *v in @[_icon, _top, _time, _big, _sub, _go, _away]) [self addSubview:v];
    return self;
}
- (void)goTap { if (self.act) self.act(); }
- (void)awayTap { if (self.clear) self.clear(); }
- (void)fill:(NALGroup *)g stage:(NALStage *)stage {
    NALConfig *c = stage.config; BOOL shown = stage.shown;
    [self paint:[g tone:c] config:c corner:c.corner];
    UIColor *ground = c.fill == 0 ? [g tone:c] : NALInkOn(self.ink);
    _icon.image = g.lead.icon;
    _top.font = NALFont(14, UIFontWeightSemibold, c, NO); _time.font = NALFont(14, UIFontWeightMedium, c, NO);
    _big.font = NALFont(self.open ? 30 : 28, UIFontWeightBold, c, YES); _sub.font = NALFont(self.open ? 17 : 15, UIFontWeightMedium, c, NO);
    _sub.numberOfLines = self.open ? 2 : 1;
    BOOL special = shown && ([g code:c shown:YES] || (c.amounts && g.lead.amount));
    NSString *line = !shown ? g.countLine : special ? g.lead.title.length ? g.lead.title : g.lead.app : g.lead.app;
    _top.text = shown && g.items.count > 1 ? [NSString stringWithFormat:@"%@  %lu", line, (unsigned long)g.items.count] : line;
    _time.text = NALClock(g.lead.date);
    _big.text = [g big:c shown:shown]; _sub.text = [g sub:c shown:shown];
    _top.textColor = _big.textColor = _sub.textColor = self.ink; _time.textColor = self.soft;
    BOOL code = [g code:c shown:shown] != nil;
    NALDress(_go, code ? ([stage.copied isEqualToString:g.key] ? @"Copied" : @"Copy code") : @"Open", self.ink, ground, c);
    NALDress(_away, g.items.count > 1 ? [NSString stringWithFormat:@"Clear %lu", (unsigned long)g.items.count] : @"Clear", nil, self.ink, c);
    self.isAccessibilityElement = !self.open;
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %@", _top.text, _big.text, _sub.text];
    [self setNeedsLayout];
}
- (CGFloat)openHeight:(CGFloat)width {
    CGFloat sub = ceil([_sub sizeThatFits:CGSizeMake(width - 32, CGFLOAT_MAX)].height);
    return 14 + 20 + 12 + ceil(_big.font.lineHeight) + 2 + MIN(sub, ceil(_sub.font.lineHeight * 2)) + 14 + 44 + 14;
}
- (CGFloat)closedHeight { return 13 + 20 + 8 + ceil(_big.font.lineHeight) + ceil(_sub.font.lineHeight) + 13; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, x = 16, y = self.open ? 14 : 13, in = w - 32;
    CGFloat time = MIN(in * 0.5, ceil([_time sizeThatFits:CGSizeMake(in, 20)].width));
    _icon.frame = CGRectMake(x, y, 20, 20);
    _time.frame = CGRectMake(w - x - time, y, time, 20);
    _top.frame = CGRectMake(x + 27, y, MAX(0, in - 27 - time - 6), 20);
    CGFloat big = ceil(_big.font.lineHeight), sub = MIN(ceil([_sub sizeThatFits:CGSizeMake(in, CGFLOAT_MAX)].height), ceil(_sub.font.lineHeight * _sub.numberOfLines));
    CGFloat foot = self.open ? 14 + 44 + 14 : 13;
    _sub.frame = CGRectMake(x, h - foot - sub, in, sub);
    _big.frame = CGRectMake(x, CGRectGetMinY(_sub.frame) - (self.open ? 2 : 0) - big, in, big);
    CGFloat away = MIN(120, in * 0.34);
    _go.frame = CGRectMake(x, h - 14 - 44, in - away - 8, 44); _away.frame = CGRectMake(w - x - away, h - 14 - 44, away, 44);
    _go.layer.cornerRadius = _away.layer.cornerRadius = 22;
    _go.alpha = _away.alpha = self.open ? 1 : 0;
}
@end

@interface NALTiles : NALStage @end
@implementation NALTiles {
    NSMutableDictionary<NSString *, NALTile *> *_tiles; NALPlate *_strip; UILabel *_stripText; NSUInteger _skip, _step;
}
- (NALTile *)tileFor:(NALGroup *)g {
    if (!_tiles) _tiles = [NSMutableDictionary dictionary];
    NALTile *t = _tiles[g.key];
    if (t) return t;
    t = [NALTile new]; _tiles[g.key] = t;
    [self addSubview:t]; [self holdOn:t key:g.key]; [self tapOn:t target:self action:@selector(tapped:)];
    __weak typeof(self) me = self; NSString *key = g.key;
    t.act = ^{ typeof(self) s = me; NALGroup *now = NALFind(s.groups, key); [s does:[now code:s.config shown:s.shown] ? NALDoCopy : NALDoOpen group:now]; };
    t.clear = ^{ typeof(self) s = me; [s does:NALDoClear group:NALFind(s.groups, key)]; };
    return t;
}
- (void)tapped:(UITapGestureRecognizer *)r {
    NALGroup *g = NALFind(self.groups, NALKeyOf(r.view));
    if (((NALTile *)r.view).open) { [self does:NALDoOpen group:g]; return; }
    self.picked = g.key; [self tick]; [self update:YES];
}
- (void)nextPage { _skip += MAX((NSUInteger)1, _step); [self tick]; [self update:YES]; }
- (void)update:(BOOL)animated {
    NALConfig *c = self.config;
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, G = c.gap, in = W - 2 * kSide;
    if (in < 100) return;
    NALGroup *open = self.pickedGroup; self.picked = open.key;
    NSMutableArray<NALGroup *> *rest = [self.groups mutableCopy]; if (open) [rest removeObject:open];
    NSMutableDictionary<NSString *, NSValue *> *frames = [NSMutableDictionary dictionary];
    CGFloat y = 0, stripH = 44; NSUInteger left = 0;
    if (open) {
        NALTile *t = [self tileFor:open]; BOOL isNew = CGRectIsEmpty(t.bounds);
        t.open = YES; [t fill:open stage:self];
        CGFloat h = [t openHeight:in];
        if (isNew) t.frame = CGRectMake(kSide, 0, in, h);
        frames[open.key] = [NSValue valueWithCGRect:CGRectMake(0, 0, in, h)]; y = h + G;
    }
    if (rest.count) {
        NALTile *probe = [self tileFor:rest[0]]; probe.open = NO; [probe fill:rest[0] stage:self];
        CGFloat low = probe.closedHeight;
        NSUInteger rows = (rest.count + 1) / 2, fit = MAX(0, floor((H - y + G) / (low + G)));
        if (rows > fit) { fit = MAX(0, floor((H - y - stripH) / (low + G))); rows = fit; }
        NSUInteger show = MIN(rest.count, rows * 2); left = rest.count - show; _step = show;
        if (left && _skip % rest.count) {
            NSUInteger s = _skip % rest.count;
            rest = [[[rest subarrayWithRange:NSMakeRange(s, rest.count - s)] arrayByAddingObjectsFromArray:[rest subarrayWithRange:NSMakeRange(0, s)]] mutableCopy];
        }
        CGFloat space = H - y - (left ? stripH + G : 0), h = rows ? MIN(low + 26, (space - (rows - 1) * G) / rows) : 0;
        h = MAX(low, h);
        for (NSUInteger i = 0; i < show; i++) {
            BOOL wide = i == show - 1 && i % 2 == 0; CGFloat half = (in - G) / 2;
            frames[rest[i].key] = [NSValue valueWithCGRect:CGRectMake((i % 2) * (half + G), y + (i / 2) * (h + G), wide ? in : half, h)];
        }
        y += rows * (h + G);
    }
    CGFloat used = left ? y + stripH : MAX(0, y - G), top = NALRoom(c, H, used);
    // Tiles that are gone.
    for (NSString *key in _tiles.allKeys) if (!frames[key]) {
        NALTile *t = _tiles[key]; [_tiles removeObjectForKey:key];
        if (!animated || [self quietMotion]) { [t removeFromSuperview]; continue; }
        [UIView animateWithDuration:0.2 animations:^{ t.alpha = 0; t.transform = CGAffineTransformMakeScale(0.9, 0.9); } completion:^(__unused BOOL done) { [t removeFromSuperview]; }];
    }
    for (NALGroup *g in self.groups) {
        if (!frames[g.key]) continue;
        CGRect f = CGRectOffset(frames[g.key].CGRectValue, kSide, top);
        NALTile *t = [self tileFor:g]; BOOL isNew = !t.window || CGRectIsEmpty(t.bounds) || t.tag == 0; t.tag = 1;
        if (isNew) { [UIView performWithoutAnimation:^{ t.frame = f; t.open = g == open; [t fill:g stage:self]; [t layoutIfNeeded]; }]; [self arrive:t key:g.key animated:animated]; continue; }
        if (g == open) [self bringSubviewToFront:t];
        [self move:animated block:^{ t.frame = f; t.open = g == open; [t fill:g stage:self]; [t layoutIfNeeded]; }];
    }
    if (left && !_strip) {
        _strip = [NALPlate new]; _stripText = [UILabel new]; _stripText.textAlignment = NSTextAlignmentCenter;
        [_strip addSubview:_stripText]; [self addSubview:_strip]; [self tapOn:_strip target:self action:@selector(nextPage)];
    }
    _strip.hidden = left == 0;
    if (left) {
        _strip.frame = CGRectMake(kSide, top + y, in, stripH);
        UIColor *tone = c.color == 0 ? [UIColor colorWithWhite:0.93 alpha:1] : [self.groups.firstObject tone:c];
        [_strip paint:tone config:c corner:MIN(22, c.corner)];
        _stripText.frame = _strip.bounds; _stripText.font = NALFont(16, UIFontWeightSemibold, c, NO); _stripText.textColor = _strip.ink;
        _stripText.text = [NSString stringWithFormat:@"Show %lu more", (unsigned long)left];
    }
}
@end

#pragma mark - Dayline

@interface NALDayline : NALStage <UIGestureRecognizerDelegate> @end
@implementation NALDayline {
    NALHead *_head; UIView *_ruler, *_knob; NSMutableArray<UIView *> *_bars, *_ticks; NSMutableArray<UILabel *> *_hours;
    NSArray<NSNumber *> *_xs; NSArray<NALGroup *> *_line;
}
- (void)build {
    _head = [NALHead new]; _head.textSize = 38; [self addSubview:_head];
    _ruler = [UIView new]; [self addSubview:_ruler];
    _bars = [NSMutableArray array]; _ticks = [NSMutableArray array]; _hours = [NSMutableArray array];
    _knob = [UIView new]; _knob.bounds = CGRectMake(0, 0, 20, 20); _knob.layer.cornerRadius = 10; _knob.layer.borderWidth = 4;
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(scrub:)]; pan.delegate = self;
    [_ruler addGestureRecognizer:pan]; [_ruler addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(scrub:)]];
}
// The page swipe waits while a finger is on the ruler.
- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)a shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)b { return [b isKindOfClass:UIPanGestureRecognizer.class]; }
- (void)scrub:(UIGestureRecognizer *)r {
    CGFloat x = [r locationInView:_ruler].x, far = CGFLOAT_MAX; NSUInteger best = 0;
    for (NSUInteger i = 0; i < _xs.count; i++) if (fabs(_xs[i].doubleValue - x) < far) { far = fabs(_xs[i].doubleValue - x); best = i; }
    if (best >= _line.count || [_line[best].key isEqualToString:self.picked]) return;
    self.picked = _line[best].key; [self tick]; [self update:YES];
}
- (UIView *)from:(NSMutableArray *)pool at:(NSUInteger)i make:(UIView *(^)(void))make { while (pool.count <= i) { UIView *v = make(); [_ruler addSubview:v]; [pool addObject:v]; } UIView *v = pool[i]; v.hidden = NO; return v; }
- (void)update:(BOOL)animated {
    if (!_head) [self build];
    NALConfig *c = self.config; UIColor *ink = c.paper;
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, side = 24, in = W - 2 * side;
    if (in < 100) return;
    NALGroup *now = self.pickedGroup;
    if (!now) { _head.hidden = _ruler.hidden = YES; return; }
    _head.hidden = _ruler.hidden = NO; self.picked = now.key;
    CGFloat rulerH = MIN(150, H * 0.34);
    _head.lines = 3;
    [_head fill:now stage:self ink:ink on:c.paperOpposite];
    while (_head.lines > 1 && [_head heightForWidth:in] > H - rulerH - 16) { _head.lines--; [_head fill:now stage:self ink:ink on:c.paperOpposite]; }
    CGFloat headH = [_head heightForWidth:in], top = NALRoom(c, H, headH + 20 + rulerH);
    _head.frame = CGRectMake(side, top, in, headH);
    [_head layoutIfNeeded];
    _ruler.frame = CGRectMake(side, top + headH + 20, in, rulerH);

    _line = [self.groups sortedArrayUsingComparator:^NSComparisonResult(NALGroup *a, NALGroup *b) { return [a.lead.date compare:b.lead.date]; }];
    NSTimeInterval end = NSDate.date.timeIntervalSince1970, start = _line.firstObject.lead.date.timeIntervalSince1970;
    start = MIN(start - (end - start) * 0.06, end - 3600);
    double span = end - start;
    CGFloat base = rulerH - 34, room = base - 8, wide = 9, apart = 14;
    NSMutableArray<NSNumber *> *xs = [NSMutableArray array];
    for (NALGroup *g in _line) [xs addObject:@((g.lead.date.timeIntervalSince1970 - start) / span * (in - wide) + wide / 2)];
    for (NSInteger i = (NSInteger)xs.count - 1; i >= 0; i--) {   // close ones step apart
        double most = i == (NSInteger)xs.count - 1 ? in - wide / 2 : xs[i + 1].doubleValue - apart;
        if (xs[i].doubleValue > most) xs[i] = @(most);
    }
    for (NSUInteger i = 0; i < xs.count; i++) { double least = wide / 2 + (i ? 0 : 0) + i * 1.0; if (xs[i].doubleValue < least) xs[i] = @(least); }
    _xs = xs;
    static const double steps[] = {600, 1800, 3600, 7200, 10800, 21600, 43200, 86400, 172800, 604800};
    double step = steps[9];
    for (int i = 0; i < 10; i++) if (span / steps[i] <= 5) { step = steps[i]; break; }
    double zone = [NSTimeZone.localTimeZone secondsFromGMT], small = step / 6;
    for (UIView *v in _ticks) v.hidden = YES;
    for (UIView *v in _hours) v.hidden = YES;
    NSUInteger n = 0, m = 0;
    CGFloat lastLabel = -100;
    for (double t = ceil((start + zone) / small) * small - zone; t <= end; t += small) {
        BOOL big = fabs(remainder(t + zone, step)) < 1; CGFloat x = (t - start) / span * (in - wide) + wide / 2;
        UIView *tick = [self from:_ticks at:n++ make:^{ return [UIView new]; }];
        tick.backgroundColor = [ink colorWithAlphaComponent:big ? 0.9 : 0.5]; tick.frame = CGRectMake(x, base + 6, 1, big ? 12 : 6);
        if (big && x < in - 34 && x > lastLabel + 62) {
            UILabel *label = (UILabel *)[self from:_hours at:m++ make:^{ return [UILabel new]; }];
            label.font = NALFont(14, UIFontWeightSemibold, nil, NO); label.textColor = ink; label.text = NALClock([NSDate dateWithTimeIntervalSince1970:t]);
            [label sizeToFit]; label.frame = CGRectMake(MAX(0, x - 2), base + 19, label.bounds.size.width, 16); lastLabel = x;
        }
    }
    while (_bars.count < _line.count) { UIView *b = [UIView new]; b.layer.cornerRadius = 4.5; b.tag = 0; [_ruler addSubview:b]; [_bars addObject:b]; }
    if (_knob.superview != _ruler) [_ruler addSubview:_knob];
    [_ruler bringSubviewToFront:_knob];
    UIColor *hot = c.color == 0 ? c.accent : [now tone:c];
    if (c.color == 2) hot = c.accent;
    [self move:animated block:^{
        for (NSUInteger i = 0; i < self->_bars.count; i++) {
            UIView *b = self->_bars[i]; b.hidden = i >= self->_line.count; if (b.hidden) continue;
            NALGroup *g = self->_line[i]; BOOL on = [g.key isEqualToString:now.key];
            CGFloat h = room * MIN(1, 0.34 + 0.12 * MIN(3, g.items.count) + (g.lead.messaging ? 0.18 : 0) + (g.lead.level > 1 ? 0.12 : 0) + (on ? 0.18 : 0));
            UIColor *tone = on ? hot : c.color == 0 ? g.lead.color : ink;
            b.frame = CGRectMake(xs[i].doubleValue - wide / 2, base - h, wide, h); b.backgroundColor = tone ?: ink;
            if (on) self->_knob.center = CGPointMake(xs[i].doubleValue, base + 9);
        }
    }];
    _knob.backgroundColor = hot; _knob.layer.borderColor = ink.CGColor;
    [self arrive:_head key:now.key animated:animated];
}
@end

#pragma mark - Sentence

@interface NALSentence : NALStage @end
@implementation NALSentence { UIView *_words; NALPlate *_card; NALHead *_head; NSUInteger _skip; }
static NSString *const kMore = @"\1more";
- (NSArray<NSArray *> *)tokens:(NSArray<NALGroup *> *)list more:(NSUInteger)more {
    NSMutableArray *out = [NSMutableArray array]; NALConfig *c = self.config;
    void (^say)(NSString *) = ^(NSString *s) { for (NSString *w in [s componentsSeparatedByString:@" "]) if (w.length) [out addObject:@[w, @""]]; };
    void (^pill)(NSString *, NSString *) = ^(NSString *s, NSString *key) { [out addObject:@[s, key]]; };
    NSUInteger i = 0;
    while (i < list.count) {
        NALGroup *g = list[i]; NALItem *n = g.lead;
        if (!self.shown) { pill(n.app, g.key); say([NSString stringWithFormat:@"has %@.", g.countLine]); }
        else if ([g code:c shown:YES]) { say(@"Your code is"); pill([[g big:c shown:YES] stringByAppendingString:@"."], g.key); }
        else if (c.amounts && n.amount) { pill(n.amount, g.key); say([NSString stringWithFormat:@"from %@.", n.app]); }
        else if (n.messaging && n.title.length) {
            pill(n.title, g.key);
            NALGroup *next = i + 1 < list.count ? list[i + 1] : nil;
            if (next.lead.messaging && next.lead.title.length && ![next code:c shown:YES] && !(c.amounts && next.lead.amount)) { say(@"and"); pill(next.lead.title, next.key); i++; }
            say(@"wrote to you.");
        } else if (g.items.count > 1 || !n.title.length) { pill(n.title.length ? n.title : n.app, g.key); say([NSString stringWithFormat:@"has %@.", g.countLine]); }
        else { pill(n.title, g.key); if (![n.title isEqualToString:n.app]) say([NSString stringWithFormat:@"from %@.", n.app]); }
        i++;
    }
    if (more) { say(@"And"); pill([NSString stringWithFormat:@"%lu more", (unsigned long)more], kMore); say(@"can wait."); }
    return out;
}
- (CGFloat)flow:(NSArray<NSArray *> *)tokens width:(CGFloat)w size:(CGFloat)size build:(BOOL)build picked:(NSString *)picked tone:(UIColor *)tone {
    NALConfig *c = self.config;
    UIFont *font = NALFont(size, UIFontWeightBold, c, YES);
    CGFloat line = ceil(font.lineHeight * 1.04), space = ceil([@" " sizeWithAttributes:@{NSFontAttributeName: font}].width) + 1, x = 0, y = 0;
    for (NSArray *t in tokens) {
        BOOL pill = [t[1] length] > 0; NSString *text = t[0];
        CGFloat tw = MIN(w, ceil([text sizeWithAttributes:@{NSFontAttributeName: font}].width));
        if (x > 0 && x + tw > w) { x = 0; y += line; }
        if (build) {
            UILabel *l = [UILabel new]; l.font = font; l.text = text; l.lineBreakMode = NSLineBreakByTruncatingTail;
            BOOL on = pill && [t[1] isEqualToString:picked]; CGFloat pad = pill ? 5 : 0;
            l.textAlignment = NSTextAlignmentCenter;
            l.textColor = on ? NALInkOn(tone) : pill ? c.paper : [c.paper colorWithAlphaComponent:0.68];
            l.frame = CGRectMake(x - pad, y, tw + 2 * pad, line);
            if (pill) {
                if (on) { l.backgroundColor = tone; l.layer.cornerRadius = MIN(c.corner * 0.5, line / 2); l.layer.cornerCurve = kCACornerCurveContinuous; l.clipsToBounds = YES; }
                [self holdOn:l key:t[1]]; [self tapOn:l target:self action:@selector(tapped:)];
                l.accessibilityTraits = UIAccessibilityTraitButton;
            }
            [_words addSubview:l];
        }
        x += tw + space;
    }
    return y + line;
}
- (void)tapped:(UITapGestureRecognizer *)r {
    NSString *key = NALKeyOf(r.view);
    [self tick];
    if ([key isEqualToString:kMore]) { _skip += 5; self.picked = nil; [self update:NO]; return; }
    if ([key isEqualToString:self.picked]) { [self does:NALDoOpen group:NALFind(self.groups, key)]; return; }
    self.picked = key; [self update:NO];
}
- (void)update:(BOOL)animated {
    if (!_words) { _words = [UIView new]; _card = [NALPlate new]; _head = [NALHead new]; [self addSubview:_words]; [self addSubview:_card]; [_card addSubview:_head]; }
    NALConfig *c = self.config;
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, side = 24, in = W - 2 * side;
    [_words.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    _words.hidden = _card.hidden = self.groups.count == 0;
    if (!self.groups.count || in < 100) return;
    NSUInteger total = self.groups.count, from = total > 5 ? _skip % total : 0;
    NSMutableArray<NALGroup *> *list = [NSMutableArray array];
    for (NSUInteger i = 0; i < MIN((NSUInteger)5, total); i++) [list addObject:self.groups[(from + i) % total]];
    NALGroup *now = NALFind(list, self.picked) ?: list.firstObject; self.picked = now.key;
    UIColor *tone = [now tone:c];
    CGFloat pad = 16, cardW = W - 2 * kSide;
    _head.textSize = 21; _head.lines = 2;
    _card.frame = CGRectMake(kSide, 0, cardW, 160);
    [_card paint:tone config:c corner:c.corner];
    [_head fill:now stage:self ink:_card.ink on:c.fill == 0 ? tone : NALInkOn(_card.ink)];
    CGFloat headH = [_head heightForWidth:cardW - 2 * pad], cardH = headH + 2 * pad - 2;
    NSArray *tokens = [self tokens:list more:total - list.count];
    CGFloat size = 44, room = H - cardH - 18;
    while (size > 18 && [self flow:tokens width:in size:size build:NO picked:nil tone:tone] > room) size -= 1.5;
    CGFloat textH = [self flow:tokens width:in size:size build:YES picked:now.key tone:tone], top = NALRoom(c, H, textH + 18 + cardH);
    _words.frame = CGRectMake(side, top, in, textH);
    _card.frame = CGRectMake(kSide, top + textH + 18, cardW, cardH);
    [_card paint:tone config:c corner:c.corner];
    _head.frame = CGRectMake(pad, pad - 2, cardW - 2 * pad, headH); [_head layoutIfNeeded];
    if (animated && self.fresh.count) [self arrive:_words key:self.fresh.anyObject animated:YES];
}
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { UIView *v = [super hitTest:p withEvent:e]; return v == _words ? nil : v; }
@end
