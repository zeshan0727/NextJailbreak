// The thumb dial: sections of apps on a wheel, or the letter ring for the full list.
// The wheel has four quarters but any number of sections. The quarter behind the screen is refilled while it is out of sight.
#import "Rotor.h"

@interface RTLeaf : NSObject                   // what one quarter shows: a section, or a part of a long one
@property(nonatomic, strong) RTSection *section;
@property(nonatomic) NSInteger start, number, of;
@end
@implementation RTLeaf @end

static const CGFloat kRadius = 376;            // out to the tips of the teeth
static const CGFloat kRings[3] = { 134, 226, 309 };
static const int kPerRing[3] = { 3, 5, 6 };

@interface RTTile : UIView
@property(nonatomic, strong) RTApp *app;       // nil is the Add tile of an empty section
@property(nonatomic, strong) RTSection *section;
@property(nonatomic) CGFloat theta, radius;    // on the wheel, already mirrored for the left hand
@property(nonatomic, strong) RTHole *hole;
@property(nonatomic, strong) UILabel *name, *badge;
@property(nonatomic, strong) UIImageView *lock;
@end
@implementation RTTile
- (instancetype)init {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 70, 70)])) {
        self.userInteractionEnabled = NO; self.layer.anchorPoint = CGPointMake(.5, 26 / 70.0);   // turns around the hole
        _hole = [[RTHole alloc] initWithSize:52 back:RTInk tint:RTText]; _hole.center = CGPointMake(35, 26); [self addSubview:_hole];
        _name = [[UILabel alloc] initWithFrame:CGRectMake(2, 53, 66, 15)]; _name.font = RTFont(12, UIFontWeightSemibold); _name.textColor = RTInk; _name.textAlignment = NSTextAlignmentCenter; _name.adjustsFontSizeToFitWidth = YES; _name.minimumScaleFactor = .85; [self addSubview:_name];
        _badge = [UILabel new]; _badge.font = RTFont(12, UIFontWeightBold); _badge.textAlignment = NSTextAlignmentCenter; _badge.layer.borderWidth = 2; _badge.layer.borderColor = RTInk.CGColor; _badge.layer.cornerRadius = 10.5; _badge.clipsToBounds = YES; _badge.hidden = YES; [self addSubview:_badge];
        _lock = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"lock.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightBold]]]; _lock.contentMode = UIViewContentModeCenter; _lock.backgroundColor = RTWheel; _lock.tintColor = RTInk; _lock.layer.cornerRadius = 9; _lock.layer.borderWidth = 2; _lock.layer.borderColor = RTInk.CGColor; _lock.hidden = YES; [self addSubview:_lock];
    }
    return self;
}
- (void)badge:(NSString *)text back:(UIColor *)back left:(BOOL)left {
    _badge.hidden = !text; if (!text) return;
    _badge.text = text; _badge.backgroundColor = back; _badge.textColor = RTInk; CGFloat w = MAX(21, ceil([_badge sizeThatFits:CGSizeMake(60, 21)].width) + 10);
    _badge.frame = CGRectMake(left ? 45 : 25 - w, -4, w, 21);
}
@end

@implementation RTDial {
    NSMutableArray<RTTile *> *_tiles; NSMutableArray<UILabel *> *_rims; NSArray<RTLeaf *> *_leaves; NSInteger _held[4]; CALayer *_disc; CADisplayLink *_link;
    CGFloat _velocity, _target, _startAngle, _grab, _lastMove; CFTimeInterval _lastTime, _lastHaptic; NSInteger _quarter, _tooth; CGPoint _down; BOOL _dragging, _scrubbing; __weak RTTile *_pressed; NSUInteger _press; UISelectionFeedbackGenerator *_tick; UIImpactFeedbackGenerator *_thud;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:CGRectMake(0, 0, kRadius * 2, kRadius * 2)])) {
        _tiles = [NSMutableArray new]; _rims = [NSMutableArray new]; _tick = [UISelectionFeedbackGenerator new]; _thud = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium]; self.multipleTouchEnabled = NO; self.exclusiveTouch = YES;
        CGPoint c = CGPointMake(kRadius, kRadius); _disc = [CALayer layer]; _disc.frame = self.bounds;
        CAShapeLayer *face = [CAShapeLayer layer]; face.path = [UIBezierPath bezierPathWithArcCenter:c radius:367 startAngle:0 endAngle:2 * M_PI clockwise:YES].CGPath; face.fillColor = RTWheel.CGColor;
        CAShapeLayer *teeth = [CAShapeLayer layer]; teeth.path = [UIBezierPath bezierPathWithArcCenter:c radius:371 startAngle:0 endAngle:2 * M_PI clockwise:YES].CGPath; teeth.fillColor = nil; teeth.strokeColor = RTWheel.CGColor; teeth.lineWidth = 10; NSNumber *p = @(2 * M_PI * 371 / 240); teeth.lineDashPattern = @[p, p];
        [_disc addSublayer:face]; [_disc addSublayer:teeth];
        for (NSNumber *r in @[@181, @272]) { CAShapeLayer *g = [CAShapeLayer layer]; g.path = [UIBezierPath bezierPathWithArcCenter:c radius:r.doubleValue startAngle:0 endAngle:2 * M_PI clockwise:YES].CGPath; g.fillColor = nil; g.strokeColor = [RTInk colorWithAlphaComponent:.28].CGColor; g.lineWidth = 1.5; [_disc addSublayer:g]; }
        for (int i = 0; i < 4 * RT_SLOTS; i++) { RTTile *t = [RTTile new]; t.hidden = YES; [_tiles addObject:t]; }
        _disc.shouldRasterize = YES; _disc.rasterizationScale = UIScreen.mainScreen.scale; [self.layer addSublayer:_disc];      // drawn once, then only turned
        for (int i = 0; i < 4; i++) { UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 160, 18)]; l.font = RTFont(15, UIFontWeightBold); l.textColor = RTInk; l.textAlignment = NSTextAlignmentCenter; [_rims addObject:l]; [self addSubview:l]; }
        for (RTTile *t in _tiles) [self addSubview:t];
    }
    return self;
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (!self.window) [self stop]; }
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e { return hypot(p.x - kRadius, p.y - kRadius) <= kRadius; }

#pragma mark Geometry

- (CGFloat)mirror:(CGFloat)theta { return self.left ? 540 - theta : theta; }
- (CGPoint)point:(CGFloat)theta radius:(CGFloat)r { CGFloat t = RTRad([self mirror:theta]); return CGPointMake(self.hub.x + r * cos(t), self.hub.y + r * sin(t)); }
- (void)polar:(CGPoint)p angle:(CGFloat *)a radius:(CGFloat *)r { CGFloat x = p.x - self.hub.x, y = p.y - self.hub.y; *a = atan2(y, x) * 180 / M_PI; *r = hypot(x, y); }
- (CGFloat)rest:(NSInteger)quarter { return (self.left ? 90 : -90) * quarter; }
- (NSInteger)index:(NSInteger)quarter { NSInteger n = _leaves.count; return n ? ((quarter % n) + n) % n : -1; }
- (RTLeaf *)leaf { NSInteger i = [self index:_quarter]; return i < 0 ? nil : _leaves[i]; }
- (RTSection *)current { return [self leaf].section; }
- (void)setHub:(CGPoint)h { _hub = h; self.center = h; }
- (void)setLeft:(BOOL)v { if (_left == v) return; _left = v; [self stop]; _angle = _target = [self rest:_quarter]; }
- (void)setLetters:(BOOL)v { _letters = v; [self stop]; _angle = _target = [self rest:_quarter]; for (UIView *l in _rims) l.hidden = v; [self apply]; }
- (void)setEditing:(BOOL)v { if (_editing == v) return; _editing = v; [self reload]; }

#pragma mark Tiles

- (void)reload {
    RTLeaf *was = [self leaf]; NSString *key = was.section.key; NSMutableArray<RTLeaf *> *leaves = [NSMutableArray new];
    for (RTSection *n in [RTData.shared shownSections]) {
        NSInteger parts = MAX(1, ((NSInteger)[RTData.shared appsIn:n].count + RT_SLOTS - 1) / RT_SLOTS);
        for (NSInteger i = 0; i < parts; i++) { RTLeaf *l = [RTLeaf new]; l.section = n; l.start = i * RT_SLOTS; l.number = i + 1; l.of = parts; [leaves addObject:l]; }
    }
    _leaves = leaves; RTLeaf *now = [self leaf];
    if (key && !_dragging && !_link && !([now.section.key isEqual:key] && now.start == was.start)) {        // the order changed: stay on the same section
        NSInteger at = 0; for (NSUInteger i = 0; i < leaves.count; i++) if ([leaves[i].section.key isEqual:key] && leaves[i].start <= was.start) at = i;
        _quarter = at; _angle = _target = [self rest:_quarter];
    }
    for (int i = 0; i < 4; i++) _held[i] = NSNotFound;
    [self apply];
}
- (void)fill:(int)quarter with:(NSInteger)index {      // puts one section on one physical quarter
    _held[quarter] = index; RTLeaf *leaf = index < 0 ? nil : _leaves[index]; RTSection *n = leaf.section; NSArray<RTApp *> *apps = n ? [RTData.shared appsIn:n] : @[]; NSUInteger slot = 0; BOOL empty = !apps.count;
    apps = (NSInteger)apps.count > leaf.start ? [apps subarrayWithRange:NSMakeRange(leaf.start, apps.count - leaf.start)] : @[];
    UILabel *rim = _rims[quarter]; rim.text = !n ? nil : leaf.of > 1 ? [NSString stringWithFormat:@"‹  %@ %ld/%ld  ›", n.name, (long)leaf.number, (long)leaf.of] : [NSString stringWithFormat:@"‹  %@  ›", n.name]; CGFloat mid = [self mirror:225 + 90 * quarter]; rim.center = CGPointMake(kRadius + 352 * cos(RTRad(mid)), kRadius + 352 * sin(RTRad(mid))); rim.transform = CGAffineTransformMakeRotation(RTRad(mid + 90));
    for (int ring = 0; ring < 3; ring++) for (int j = 0; j < kPerRing[ring]; j++, slot++) {
        RTTile *t = _tiles[quarter * RT_SLOTS + slot]; RTApp *app = slot < apps.count ? apps[slot] : nil; BOOL used = n && (slot < apps.count || (empty && !slot)); t.section = used ? n : nil; if (!used) { t.app = nil; t.hidden = YES; continue; }     // adding and arranging happen in Settings
        t.app = app; t.radius = kRings[ring]; t.theta = [self mirror:180 + 90 * quarter + 90 * (j + .5) / kPerRing[ring]];
        if (app) [t.hole showApp:app]; else [t.hole showSymbol:@"plus"];
        t.name.text = app ? app.name : @"Add"; t.isAccessibilityElement = YES; t.accessibilityLabel = t.name.text; t.accessibilityTraits = UIAccessibilityTraitButton;
        CGFloat a = RTRad(t.theta); t.transform = CGAffineTransformIdentity; t.layer.position = CGPointMake(kRadius + t.radius * cos(a), kRadius + t.radius * sin(a));
        NSString *count = app && !_editing ? [RTData.shared badge:app.bid] : nil; [t badge:_editing && app ? @"−" : count back:_editing ? RTHot : UIColor.whiteColor left:self.left];
        t.lock.hidden = _editing || ![RTData.shared isLocked:app.bid]; t.lock.frame = CGRectMake(self.left ? 9 : 43, 35, 18, 18);
    }
}
- (void)apply {        // one frame: turn the wheel, keep every tile upright, skip the ones off screen
    NSInteger now = lround(_angle / (self.left ? 90 : -90));
    for (int i = 0; i < 4; i++) { NSInteger ahead = (((i - now) % 4) + 4) % 4, index = [self index:now + (ahead == 3 ? -1 : ahead)]; if (_held[i] != index) [self fill:i with:index]; }
    self.transform = CGAffineTransformMakeRotation(RTRad(_angle)); CGAffineTransform back = CGAffineTransformMakeRotation(RTRad(-_angle)); CGSize s = self.superview.bounds.size;
    for (RTTile *t in _tiles) {
        if (!t.section) continue;
        CGFloat a = RTRad(t.theta + _angle), x = self.hub.x + t.radius * cos(a), y = self.hub.y + t.radius * sin(a);
        BOOL off = _letters || x < -40 || x > s.width + 40 || y > s.height + 40; if (t.hidden != off) t.hidden = off; if (!off) t.transform = back;
    }
    if (self.turned) self.turned(_angle);
}

#pragma mark Motion

- (void)setAngleTo:(CGFloat)a {
    _angle = a; [self apply]; NSInteger tooth = (NSInteger)floor(a / 3);
    if (tooth != _tooth) { _tooth = tooth; CFTimeInterval now = CACurrentMediaTime(); if (now - _lastHaptic > .022) { _lastHaptic = now; [_tick selectionChanged]; } }
}
- (void)spin:(NSInteger)quarters animated:(BOOL)animated { _quarter += quarters; _target = [self rest:_quarter]; if (animated) [self start]; else { [self stop]; [self setAngleTo:_target]; } }
- (void)start {
    if (_link) return;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)]; if (@available(iOS 15.0, *)) _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
    _lastTime = 0; [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)stop { [_link invalidate]; _link = nil; _velocity = 0; }
- (void)step:(CADisplayLink *)link {   // a spring with a little overshoot, like a wheel dropping into its notch
    CFTimeInterval dt = _lastTime ? MIN(.032, link.timestamp - _lastTime) : 1 / 120.0; _lastTime = link.timestamp; CGFloat a = _angle;
    for (int i = 0; i < 2; i++) { CGFloat h = dt / 2; _velocity += (190 * (_target - a) - 21 * _velocity) * h; a += _velocity * h; }
    if (fabs(_target - a) < .04 && fabs(_velocity) < 2) { [self stop]; [self setAngleTo:_target]; [_thud impactOccurredWithIntensity:.7]; return; }
    [self setAngleTo:a];
}

#pragma mark Touch

- (RTTile *)tileAt:(CGPoint)p { RTTile *best = nil; CGFloat d = 40; for (RTTile *t in _tiles) { if (t.hidden) continue; CGFloat a = RTRad(t.theta + _angle), e = hypot(self.hub.x + t.radius * cos(a) - p.x, self.hub.y + t.radius * sin(a) + 7 - p.y); if (e < d) { d = e; best = t; } } return best; }
- (BOOL)minus:(RTTile *)t at:(CGPoint)p {        // the red button, with a larger area than it shows
    CGFloat a = RTRad(t.theta + _angle), x = self.hub.x + t.radius * cos(a) + (self.left ? 20 : -20), y = self.hub.y + t.radius * sin(a) - 19; return hypot(x - p.x, y - p.y) < 24;
}
- (void)press:(RTTile *)t { if (_pressed == t) return; RTTile *old = _pressed; _pressed = t; [UIView animateWithDuration:.12 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ old.hole.transform = CGAffineTransformIdentity; t.hole.transform = CGAffineTransformMakeScale(.86, .86); } completion:nil]; }
- (void)slide:(CGPoint)p {
    CGFloat a, r; [self polar:p angle:&a radius:&r]; CGFloat t = fmod(a + 360, 360); if (self.left) t = fmod(540 - t, 360);
    if (t < 90) t = 264; if (self.scrub) self.scrub(MAX(0, MIN(1, (t - 188) / 74)));
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    CGPoint p = [touches.anyObject locationInView:self.superview]; CGFloat a, r; [self polar:p angle:&a radius:&r]; _down = p; _dragging = _scrubbing = NO; [_tick prepare];
    if (_letters) { if (r > 268) { _scrubbing = YES; [self slide:p]; } return; }
    BOOL moving = _link != nil; [self stop]; _startAngle = _angle; _grab = a; _lastMove = 0; _lastTime = touches.anyObject.timestamp;
    [self press:moving ? nil : [self tileAt:p]]; NSUInteger mine = ++_press; if (moving) { _dragging = YES; return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (mine != self->_press || self->_dragging || !self->_pressed.app || self->_editing) return; [self press:nil]; self->_press++; self->_dragging = YES; [self->_thud impactOccurred]; if (self.hold) self.hold(); });
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *touch = touches.anyObject; CGPoint p = [touch locationInView:self.superview]; if (_scrubbing) { [self slide:p]; return; } if (_letters) return;
    if (!_dragging) { if (hypot(p.x - _down.x, p.y - _down.y) < 9) return; _dragging = YES; [self press:nil]; CGFloat r; [self polar:p angle:&_grab radius:&r]; _startAngle = _angle; return; }
    CGFloat a, r; [self polar:p angle:&a radius:&r]; if (r < 40) return; CGFloat d = remainder(a - _grab, 360), next = _startAngle + d, dt = touch.timestamp - _lastTime;
    if (dt > .001) { CGFloat v = (next - _angle) / dt; _velocity = _velocity * .4 + v * .6; _lastTime = touch.timestamp; } [self setAngleTo:next];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    _press++; if (_scrubbing || _letters) { _scrubbing = NO; return; }
    RTTile *t = _pressed; [self press:nil];
    if (_dragging) { [self settle:touches.anyObject.timestamp - _lastTime > .08 ? 0 : _velocity]; return; }
    if (!t) return;
    [_tick selectionChanged]; if (!t.app) { if (self.add) self.add(); } else if (_editing) { if (self.remove && [self minus:t at:_down]) self.remove(t.app, t.section); } else if (self.open) self.open(t.app);
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { _press++; [self press:nil]; _scrubbing = NO; if (_dragging) [self settle:0]; }
- (void)settle:(CGFloat)v {
    CGFloat unit = self.left ? 90 : -90, turns = (_angle + v * .16) / unit; NSInteger next = lround(turns);
    if (next == _quarter && fabs(_angle - [self rest:_quarter]) > 14) next += turns > _quarter ? 1 : -1;       // a small deliberate turn is enough
    _dragging = NO; _quarter = MAX(_quarter - 2, MIN(_quarter + 2, next)); _target = [self rest:_quarter]; _velocity = MAX(-900, MIN(900, v)); [self start];
}
@end
