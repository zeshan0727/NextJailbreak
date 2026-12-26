// Pebbles and Fan: the two you play with.
#import "NAL.h"

static NALGroup *NALFind(NSArray<NALGroup *> *groups, NSString *key) { for (NALGroup *g in groups) if ([g.key isEqualToString:key]) return g; return nil; }
static CGFloat NALClamp(CGFloat v, CGFloat a, CGFloat b) { return MAX(a, MIN(b, v)); }

#pragma mark - Pebbles

@interface NALStone : NALPlate {
@public
    CGFloat x, y, px, py, r, gx, gy;
    BOOL held;
}
@property(nonatomic, strong) UILabel *big, *small;
@property(nonatomic, strong) CAShapeLayer *ring;
@end
@implementation NALStone
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _big = [UILabel new]; _small = [UILabel new];
    for (UILabel *l in @[_big, _small]) { l.textAlignment = NSTextAlignmentCenter; l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.4; [self addSubview:l]; }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat d = self.bounds.size.width, w = d * 0.82, bh = ceil(_big.font.lineHeight), sh = ceil(_small.font.lineHeight), y0 = (d - bh - sh) / 2;
    _big.frame = CGRectMake((d - w) / 2, y0, w, bh); _small.frame = CGRectMake((d - w * 0.88) / 2, y0 + bh, w * 0.88, sh);
}
- (BOOL)pointInside:(CGPoint)p withEvent:(__unused UIEvent *)e { return hypot(p.x - r, p.y - r) <= r + 2; }
@end

@interface NALPebbles : NALStage <UIGestureRecognizerDelegate> @end
@implementation NALPebbles {
    NALHead *_head; NSMutableArray<NALStone *> *_stones; CADisplayLink *_link; NSInteger _left; CGFloat _ceiling, _floor, _width; UIView *_ring;
}
- (void)step {
    for (NALStone *o in _stones) {
        if (o->held) { o->px = o->x; o->py = o->y; continue; }
        CGFloat vx = (o->x - o->px) * 0.97, vy = (o->y - o->py) * 0.985;
        o->px = o->x; o->py = o->y; o->x += vx; o->y += vy + 0.55;
    }
    NSUInteger n = _stones.count;
    for (int k = 0; k < 12; k++) {
        for (NSUInteger i = 0; i < n; i++) for (NSUInteger j = i + 1; j < n; j++) {
            NALStone *p = _stones[i], *q = _stones[j];
            CGFloat dx = q->x - p->x, dy = q->y - p->y, m = p->r + q->r + 5, d = hypot(dx, dy);
            if (d < 0.01) { d = 0.01; dx = 0.01; }
            if (d >= m) continue;
            CGFloat wp = p->held ? 0 : 1 / (p->r * p->r), wq = q->held ? 0 : 1 / (q->r * q->r), w = wp + wq, f = (m - d) / d;
            if (w <= 0) continue;
            p->x -= dx * f * wp / w; p->y -= dy * f * wp / w; q->x += dx * f * wq / w; q->y += dy * f * wq / w;
        }
        for (NALStone *o in _stones) { o->x = NALClamp(o->x, o->r + 10, _width - o->r - 10); if (o->y > _floor - o->r) o->y = _floor - o->r; }
    }
}
- (CGFloat)fastest { CGFloat v = 0; for (NALStone *o in _stones) v = MAX(v, hypot(o->x - o->px, o->y - o->py)); return v; }
- (void)show {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (NALStone *o in _stones) { o.center = CGPointMake(o->x, o->y); if ([NALKeyOf(o) isEqualToString:self.picked]) _ring.center = o.center; }
    [CATransaction commit];
}
- (void)settle { for (int i = 0; i < 600; i++) { [self step]; if (i > 60 && self.fastest < 0.06) break; } for (NALStone *o in _stones) { o->px = o->x; o->py = o->y; } [self show]; }
// Runs only while pebbles are really moving, then switches itself off.
- (void)run {
    if ([self quietMotion] || !self.window) { [self settle]; return; }
    _left = 300;
    if (_link) return;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)];
    _link.preferredFramesPerSecond = 60;
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)frame:(__unused CADisplayLink *)link {
    [self step]; [self step];
    _left -= self.fastest < 0.08 ? 20 : 1;
    BOOL held = NO; for (NALStone *o in _stones) held |= o->held;
    [self show];
    if (_left <= 0 && !held) [self stop];
}
- (void)stop { [_link invalidate]; _link = nil; }
- (void)didMoveToWindow { [super didMoveToWindow]; if (!self.window && _link) { [self stop]; [self settle]; } }
- (NALStone *)stoneFor:(NSString *)key { for (NALStone *s in _stones) if ([NALKeyOf(s) isEqualToString:key]) return s; return nil; }
- (void)tapped:(UITapGestureRecognizer *)r {
    NSString *key = NALKeyOf(r.view);
    if ([key isEqualToString:self.picked]) { [self does:NALDoOpen group:NALFind(self.groups, key)]; return; }
    self.picked = key; [self tick]; [self update:YES];
}
- (void)dragged:(UIPanGestureRecognizer *)r {
    NALStone *o = (NALStone *)r.view; CGPoint p = [r locationInView:self];
    if (r.state == UIGestureRecognizerStateBegan) { o->held = YES; o->gx = p.x - o->x; o->gy = p.y - o->y; [self tick]; [self run]; }
    else if (r.state == UIGestureRecognizerStateChanged) { o->x = NALClamp(p.x - o->gx, o->r, _width - o->r); o->y = NALClamp(p.y - o->gy, _ceiling + o->r, _floor - o->r); if (!_link) [self show]; }
    else { o->held = NO; CGPoint v = [r velocityInView:self]; o->px = o->x - NALClamp(v.x / 120, -14, 14); o->py = o->y - NALClamp(v.y / 120, -14, 14); [self run]; }
}
- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)a shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)b { return [b isKindOfClass:UIPanGestureRecognizer.class] && ![b.view isDescendantOfView:self]; }
- (void)update:(BOOL)animated {
    if (!_head) {
        _head = [NALHead new]; _head.textSize = 32; _stones = [NSMutableArray array]; [self addSubview:_head];
        _ring = [UIView new]; _ring.userInteractionEnabled = NO; _ring.layer.borderWidth = 3; [self addSubview:_ring];
    }
    NALConfig *c = self.config; UIColor *ink = c.paper;
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, side = 24;
    if (W < 100) return;
    NALGroup *now = self.pickedGroup; self.picked = now.key;
    _head.hidden = _ring.hidden = now == nil;
    if (now) {
        _head.lines = 2; [_head fill:now stage:self ink:ink on:c.paperOpposite];
        CGFloat h = [_head heightForWidth:W - 2 * side];
        _head.frame = CGRectMake(side, 0, W - 2 * side, h); [_head layoutIfNeeded];
        _ceiling = h + 12;
    }
    BOOL resized = _width != W || _floor != H; _width = W; _floor = H;
    // Sizes: the first is the biggest; together they fill a bit more than half of the pile's room.
    NSUInteger n = MIN((NSUInteger)10, self.groups.count);
    static const CGFloat shape[] = {86, 74, 66, 62, 60, 54, 48, 44, 42, 40};
    CGFloat area = 0; for (NSUInteger i = 0; i < n; i++) area += M_PI * shape[i] * shape[i];
    CGFloat k = MIN(1.0, sqrt((W * MAX(80, H - _ceiling) * 0.60) / MAX(1, area)));
    BOOL changed = resized, any = _stones.count > 0;
    NSMutableArray<NALStone *> *keep = [NSMutableArray array];
    for (NSUInteger i = 0; i < n; i++) {
        NALGroup *g = self.groups[i]; NALStone *s = [self stoneFor:g.key]; CGFloat r = floor(shape[i] * k);
        if (!s) {
            s = [NALStone new]; changed = YES;
            s->x = 60 + fmod(i * 157.0 + 40, MAX(1, W - 120)); s->y = any && animated ? _ceiling - r - 40 - 60 * i : H * 0.6 - 130.0 * i; s->px = s->x; s->py = s->y;
            [self insertSubview:s belowSubview:_ring]; [self holdOn:s key:g.key]; [self tapOn:s target:self action:@selector(tapped:)];
            UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragged:)]; pan.delegate = self; [s addGestureRecognizer:pan];
        }
        if (fabs(s->r - r) > 0.5) { s->r = r; changed = YES; }
        s.bounds = CGRectMake(0, 0, 2 * r, 2 * r);
        [s paint:[g tone:c] config:c corner:r];
        s.big.font = NALFont(MAX(17, r * 0.5) / c.scale, UIFontWeightBold, c, YES); s.small.font = NALFont(MAX(12, MIN(14, r * 0.24)) / c.scale, UIFontWeightSemibold, c, NO);
        s.big.textColor = s.ink; s.small.textColor = s.ink;
        BOOL little = r < 47 && ![g code:c shown:self.shown];   // a long title would be unreadable here
        s.big.text = little ? (self.shown && g.lead.messaging ? [g who:YES] : g.lead.app) : [g big:c shown:self.shown]; s.small.text = !little && self.shown && ![s.big.text isEqualToString:g.lead.app] ? g.items.count > 1 ? g.countLine : g.lead.app : g.countLine;
        s.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", s.big.text, s.small.text]; s.isAccessibilityElement = YES;
        [s setNeedsLayout]; [keep addObject:s];
    }
    for (NALStone *s in _stones) if (![keep containsObject:s]) {
        changed = YES;
        if (!animated || [self quietMotion]) { [s removeFromSuperview]; continue; }
        s.userInteractionEnabled = NO;
        [UIView animateWithDuration:0.22 animations:^{ s.alpha = 0; s.transform = CGAffineTransformMakeScale(0.5, 0.5); } completion:^(__unused BOOL done) { [s removeFromSuperview]; }];
    }
    _stones = keep;
    NALStone *on = [self stoneFor:now.key];
    _ring.hidden = on == nil;
    if (on) { _ring.bounds = CGRectMake(0, 0, 2 * on->r + 12, 2 * on->r + 12); _ring.layer.cornerRadius = on->r + 6; _ring.layer.borderColor = ink.CGColor; }
    if (changed && animated && any) [self run];
    else if (changed) { [self stop]; [self settle]; }
    else [self show];
}
@end

#pragma mark - Fan

@interface NALRow : UIView
@property(nonatomic, strong) UIImageView *icon;
@property(nonatomic, strong) UILabel *title, *time, *sub;
@property(nonatomic, strong) UIButton *go, *away;
@property(nonatomic) CGFloat width;
- (void)near:(CGFloat)t;
@end
static const CGFloat kReach = 290, kBig = 34;
@implementation NALRow
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _icon = [UIImageView new]; _icon.clipsToBounds = YES; _icon.layer.cornerRadius = 26; _icon.contentMode = UIViewContentModeScaleAspectFill;
    _title = [UILabel new]; _time = [UILabel new]; _sub = [UILabel new]; _go = NALButton(); _away = NALButton();
    _title.layer.anchorPoint = CGPointMake(0, 0);
    for (UIView *v in @[_icon, _title, _time, _sub, _go, _away]) [self addSubview:v];
    self.layer.anchorPoint = CGPointMake(0, 0.5);
    return self;
}
// t is 1 in the middle of the fan and 0 one place away.
- (void)near:(CGFloat)t {
    CGFloat mid = self.bounds.size.height / 2, x = kReach + 66, s = (22 + (kBig - 22) * t) / kBig, y = mid - 26 + 1;
    _icon.frame = CGRectMake(kReach, mid - 26, 52, 52);
    CGFloat th = ceil(_title.font.lineHeight), tw = MIN(ceil([_title sizeThatFits:CGSizeMake(1000, th)].width), _width / s);
    CGFloat time = ceil([_time sizeThatFits:CGSizeMake(200, 20)].width);
    tw = MIN(tw, (_width - time - 8) / s);
    _title.bounds = CGRectMake(0, 0, tw, th); _title.center = CGPointMake(x, y); _title.transform = CGAffineTransformMakeScale(s, s);
    _time.frame = CGRectMake(x + tw * s + 8, y + th * s - 20 - 3 * s, time, 18);
    CGFloat sh = MIN(ceil([_sub sizeThatFits:CGSizeMake(_width, CGFLOAT_MAX)].height), ceil(_sub.font.lineHeight * (t > 0.5 ? 2 : 1)));
    _sub.frame = CGRectMake(x, y + th * s, _width, sh);
    CGFloat by = CGRectGetMaxY(_sub.frame) + 9, gw = MIN(_width * 0.56, ceil([[_go titleForState:UIControlStateNormal] sizeWithAttributes:@{NSFontAttributeName: _go.titleLabel.font}].width) + 38);
    _go.frame = CGRectMake(x, by, gw, 42); _away.frame = CGRectMake(x + gw + 8, by, MIN(100, _width - gw - 8), 42);
    _go.layer.cornerRadius = _away.layer.cornerRadius = 21;
    _go.alpha = _away.alpha = t > 0.5 ? 1 : 0;
}
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    if (self.hidden || self.alpha < 0.05 || !self.userInteractionEnabled) return nil;
    for (UIButton *b in @[_go, _away]) if (b.alpha > 0.5 && CGRectContainsPoint(CGRectInset(b.frame, -3, -4), p)) return b;
    CGRect live = CGRectMake(kReach - 6, self.bounds.size.height / 2 - 32, _width + 78, _go.alpha > 0.5 ? CGRectGetMinY(_go.frame) - self.bounds.size.height / 2 + 32 : 64);
    return CGRectContainsPoint(live, p) ? self : nil;
}
@end

@interface NALFan : NALStage <UIGestureRecognizerDelegate> @end
@implementation NALFan { NSMutableDictionary<NSString *, NALRow *> *_rows; CGFloat _pos, _start; CAShapeLayer *_circle, *_marks; UIView *_ringView, *_needle, *_grip; CAGradientLayer *_fade; }
- (CGFloat)centerY { return round(self.bounds.size.height * 0.46); }
- (void)build {
    _rows = [NSMutableDictionary dictionary];
    _grip = [UIView new]; _grip.backgroundColor = UIColor.clearColor; [self addSubview:_grip];
    _ringView = [UIView new]; _ringView.userInteractionEnabled = NO; _circle = [CAShapeLayer layer]; _marks = [CAShapeLayer layer];
    _ringView.bounds = CGRectMake(0, 0, 560, 560);
    for (CAShapeLayer *l in @[_circle, _marks]) { l.fillColor = nil; [_ringView.layer addSublayer:l]; }
    _circle.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(_ringView.bounds, 3, 3)].CGPath; _circle.lineWidth = 1.5;
    _marks.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(_ringView.bounds, 12, 12)].CGPath; _marks.lineWidth = 12;
    CGFloat gap = 2 * M_PI * 268 / 120; _marks.lineDashPattern = @[@1.6, @(gap - 1.6)];
    [self addSubview:_ringView];
    _needle = [UIView new]; _needle.layer.cornerRadius = 2; _needle.userInteractionEnabled = NO; [self addSubview:_needle];
    _fade = [CAGradientLayer layer]; _fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor]; self.layer.mask = _fade;
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(spin:)]; pan.delegate = self;
    [self addGestureRecognizer:pan];
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)r {
    if (![r isKindOfClass:UIPanGestureRecognizer.class]) return YES;
    CGPoint v = [(UIPanGestureRecognizer *)r velocityInView:self];
    return self.groups.count > 1 && fabs(v.y) > fabs(v.x);
}
- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)a shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)b { return [b isKindOfClass:UIPanGestureRecognizer.class]; }
- (void)apply {
    NSArray<NALGroup *> *list = self.groups; NSInteger focus = (NSInteger)round(NALClamp(_pos, 0, MAX(0, (NSInteger)list.count - 1)));
    for (NSUInteger i = 0; i < list.count; i++) {
        NALRow *row = _rows[list[i].key]; CGFloat d = i - _pos;
        CGFloat deg = d * 12.5 + NALClamp(d, -1, 1) * (d > 0 ? 11 : 5);
        row.transform = CGAffineTransformMakeRotation(deg * M_PI / 180);
        row.alpha = NALClamp((2.7 - fabs(d)) / 0.6, 0, 1);
        row.userInteractionEnabled = fabs(d) < 2.4;
        [row near:MAX(0, 1 - fabs(d))];
        if ((NSInteger)i == focus) [self bringSubviewToFront:row];
    }
    _ringView.transform = CGAffineTransformMakeRotation(-_pos * 12.5 * M_PI / 180);
}
- (void)spin:(UIPanGestureRecognizer *)r {
    CGFloat last = (CGFloat)self.groups.count - 1, before = round(_pos);
    if (r.state == UIGestureRecognizerStateBegan) _start = _pos;
    if (r.state == UIGestureRecognizerStateChanged) {
        _pos = NALClamp(_start - [r translationInView:self].y / 84, -0.4, last + 0.4);
        if (round(_pos) != before && round(_pos) >= 0 && round(_pos) <= last) [self tick];
        [self apply];
    } else if (r.state >= UIGestureRecognizerStateEnded) {
        CGFloat throw = -[r velocityInView:self].y / 84 * 0.16;
        [self land:NALClamp(round(_pos + throw), 0, last)];
    }
}
- (void)land:(CGFloat)to { if (to < 0 || to >= self.groups.count) return; self.picked = self.groups[(NSUInteger)to].key; [self move:YES block:^{ self->_pos = to; [self apply]; }]; }
- (void)tapped:(UITapGestureRecognizer *)r {
    NSString *key = NALKeyOf(r.view); NALGroup *g = NALFind(self.groups, key);
    if (!g) return;
    if ([key isEqualToString:self.picked]) { [self does:NALDoOpen group:g]; return; }
    [self tick]; [self land:[self.groups indexOfObject:g]];
}
- (void)goTap:(UIButton *)b { NALGroup *g = NALFind(self.groups, NALKeyOf(b.superview)); [self does:[g code:self.config shown:self.shown] ? NALDoCopy : NALDoOpen group:g]; }
- (void)awayTap:(UIButton *)b { [self does:NALDoClear group:NALFind(self.groups, NALKeyOf(b.superview))]; }
- (void)update:(BOOL)animated {
    if (!_rows) [self build];
    NALConfig *c = self.config; UIColor *ink = c.paper;
    CGFloat W = self.bounds.size.width, cy = self.centerY, pivot = -218;
    if (W < 100) return;
    // Lower rows roll out of sight before they reach Next Charge, the player or the buttons below.
    CGFloat H = self.bounds.size.height, up = 140;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _fade.frame = CGRectMake(0, -up, W, H + up); _fade.locations = @[@0, @((H + up - 56) / (H + up)), @1];
    [CATransaction commit];
    BOOL some = self.groups.count > 0;
    _ringView.hidden = _needle.hidden = !some;
    _grip.frame = CGRectMake(0, MAX(0, cy - 200), 74, 400); _grip.hidden = !some;
    _ringView.center = CGPointMake(pivot, cy); _needle.frame = CGRectMake(42, cy - 2, 22, 4); _needle.backgroundColor = ink;
    _circle.strokeColor = [ink colorWithAlphaComponent:0.35].CGColor; _marks.strokeColor = [ink colorWithAlphaComponent:0.55].CGColor;
    NALGroup *now = self.pickedGroup; self.picked = now.key;
    CGFloat to = now ? [self.groups indexOfObject:now] : 0;
    NSMutableSet *keys = [NSMutableSet set];
    for (NALGroup *g in self.groups) {
        [keys addObject:g.key];
        NALRow *row = _rows[g.key];
        if (!row) {
            row = [NALRow new]; _rows[g.key] = row; row.bounds = CGRectMake(0, 0, kReach + 66 + 300, 260); [self addSubview:row];
            [self holdOn:row key:g.key]; [self tapOn:row target:self action:@selector(tapped:)];
            [row.go addTarget:self action:@selector(goTap:) forControlEvents:UIControlEventTouchUpInside];
            [row.away addTarget:self action:@selector(awayTap:) forControlEvents:UIControlEventTouchUpInside];
        }
        row.center = CGPointMake(pivot, cy); row.width = W - (pivot + kReach + 66) - 20;
        UIColor *tone = [g tone:c]; BOOL code = [g code:c shown:self.shown] != nil;
        row.icon.image = g.lead.icon; row.icon.backgroundColor = tone;
        row.title.font = NALFont(kBig, UIFontWeightBold, c, YES); row.time.font = NALFont(15, UIFontWeightSemibold, c, NO); row.sub.font = NALFont(17, UIFontWeightMedium, c, NO);
        row.title.textColor = row.sub.textColor = ink; row.time.textColor = [ink colorWithAlphaComponent:0.78]; row.sub.numberOfLines = 2;
        row.title.text = [g big:c shown:self.shown]; row.time.text = NALClock(g.lead.date); row.sub.text = [g sub:c shown:self.shown];
        NALDress(row.go, code ? ([self.copied isEqualToString:g.key] ? @"Copied" : @"Copy code") : @"Open", tone, NALInkOn(tone), c);
        NALDress(row.away, g.items.count > 1 ? [NSString stringWithFormat:@"Clear %lu", (unsigned long)g.items.count] : @"Clear", nil, ink, c);
        row.isAccessibilityElement = NO; row.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", row.title.text, row.sub.text];
    }
    for (NSString *key in _rows.allKeys) if (![keys containsObject:key]) { [_rows[key] removeFromSuperview]; [_rows removeObjectForKey:key]; }
    [self move:animated block:^{ self->_pos = to; [self apply]; }];
    if (animated) for (NALGroup *g in self.groups) if ([self.fresh containsObject:g.key] && ![self quietMotion] && c.arrive != 3) {
        NALRow *row = _rows[g.key]; CGFloat alpha = row.alpha; row.alpha = 0;
        [UIView animateWithDuration:0.5 delay:0.05 options:UIViewAnimationOptionAllowUserInteraction animations:^{ row.alpha = alpha; } completion:nil];
    }
}
@end
