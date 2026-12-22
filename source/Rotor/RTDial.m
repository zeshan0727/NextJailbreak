// The thumb dial: sections of apps on a wheel, or the letter ring for the full list.
// The wheel has four quarters but any number of sections. The quarter behind the screen is refilled while it is out of sight.
// Hold an app to pick it up: the others make room as it moves, and the clock shows the sections it can be dropped on.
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
@property(nonatomic, strong) RTApp *app;       // nil is the Add tile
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
    RTApp *_lift; NSString *_liftFrom, *_liftKey; NSInteger _liftIndex, _liftOver; UIView *_ghost; CGVector _grip;       // the app in hand, where it came from and where it would land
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
- (void)didMoveToWindow { [super didMoveToWindow]; if (!self.window) { [self stop]; if (_lift) [self drop:NO]; } }
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e { return hypot(p.x - kRadius, p.y - kRadius) <= kRadius; }

#pragma mark Geometry

- (CGFloat)mirror:(CGFloat)theta { return self.left ? 540 - theta : theta; }
- (CGPoint)point:(CGFloat)theta radius:(CGFloat)r { CGFloat t = RTRad([self mirror:theta]); return CGPointMake(self.hub.x + r * cos(t), self.hub.y + r * sin(t)); }
- (void)polar:(CGPoint)p angle:(CGFloat *)a radius:(CGFloat *)r { CGFloat x = p.x - self.hub.x, y = p.y - self.hub.y; *a = atan2(y, x) * 180 / M_PI; *r = hypot(x, y); }
- (CGFloat)rest:(NSInteger)quarter { return (self.left ? 90 : -90) * quarter; }
- (NSInteger)index:(NSInteger)quarter { NSInteger n = _leaves.count; return n ? ((quarter % n) + n) % n : -1; }
- (RTLeaf *)leaf { NSInteger i = [self index:_quarter]; return i < 0 ? nil : _leaves[i]; }
- (RTSection *)current { return [self leaf].section; }
- (NSInteger)part { return [self leaf].start / RT_SLOTS; }
- (void)setHub:(CGPoint)h { _hub = h; self.center = h; }
- (void)setLeft:(BOOL)v { if (_left == v) return; _left = v; [self stop]; _angle = _target = [self rest:_quarter]; }
- (void)setLetters:(BOOL)v { if (_lift) [self drop:YES]; _letters = v; [self stop]; _angle = _target = [self rest:_quarter]; for (UIView *l in _rims) l.hidden = v; [self apply]; }
- (void)setEditing:(BOOL)v { if (_editing == v) return; if (_lift) [self drop:YES]; _editing = v; [self reload]; }

#pragma mark Tiles

- (void)reload {
    RTLeaf *was = [self leaf]; NSString *key = was.section.key; NSMutableArray<RTLeaf *> *leaves = [NSMutableArray new];
    for (RTSection *n in [RTData.shared shownSections]) {      // while editing, a full section gets one more part, so there is always room to add
        NSInteger count = [RTData.shared appsIn:n].count, parts = MAX(1, (count + (_editing ? 1 : 0) + RT_SLOTS - 1) / RT_SLOTS);
        for (NSInteger i = 0; i < parts; i++) { RTLeaf *l = [RTLeaf new]; l.section = n; l.start = i * RT_SLOTS; l.number = i + 1; l.of = parts; [leaves addObject:l]; }
    }
    _leaves = leaves; RTLeaf *now = [self leaf];
    if (key && !_dragging && !_link && !([now.section.key isEqual:key] && now.start == was.start)) {        // the order changed: stay on the same section
        NSInteger at = -1; for (NSUInteger i = 0; i < leaves.count; i++) if ([leaves[i].section.key isEqual:key] && leaves[i].start <= was.start) at = i;
        _quarter = MAX(0, at); _angle = _target = [self rest:_quarter];
    }
    for (int i = 0; i < 4; i++) _held[i] = NSNotFound;
    [self apply];
}
- (NSArray<RTApp *> *)apps:(RTSection *)n {      // with the app in hand already in its new place
    NSArray<RTApp *> *apps = [RTData.shared appsIn:n]; if (!_lift || !([n.key isEqual:_liftFrom] || [n.key isEqual:_liftKey])) return apps;
    NSMutableArray<RTApp *> *out = [NSMutableArray new]; for (RTApp *a in apps) if (![a.bid isEqual:_lift.bid]) [out addObject:a];
    if ([n.key isEqual:_liftKey]) [out insertObject:_lift atIndex:MAX(0, MIN(_liftIndex, (NSInteger)out.count))]; return out;
}
- (void)fill:(int)quarter with:(NSInteger)index {      // puts one section on one physical quarter
    _held[quarter] = index; RTLeaf *leaf = index < 0 ? nil : _leaves[index]; RTSection *n = leaf.section; NSArray<RTApp *> *apps = n ? [self apps:n] : @[]; NSUInteger slot = 0;
    apps = (NSInteger)apps.count > leaf.start ? [apps subarrayWithRange:NSMakeRange(leaf.start, apps.count - leaf.start)] : @[];
    UILabel *rim = _rims[quarter]; rim.text = !n ? nil : leaf.of > 1 ? [NSString stringWithFormat:@"‹  %@ %ld/%ld  ›", n.name, (long)leaf.number, (long)leaf.of] : [NSString stringWithFormat:@"‹  %@  ›", n.name]; CGFloat mid = [self mirror:225 + 90 * quarter]; rim.center = CGPointMake(kRadius + 352 * cos(RTRad(mid)), kRadius + 352 * sin(RTRad(mid))); rim.transform = CGAffineTransformMakeRotation(RTRad(mid + 90));
    for (int ring = 0; ring < 3; ring++) for (int j = 0; j < kPerRing[ring]; j++, slot++) {
        RTTile *t = _tiles[quarter * RT_SLOTS + slot]; RTApp *app = slot < apps.count ? apps[slot] : nil; BOOL used = n && slot <= apps.count; t.section = used ? n : nil; if (!used) { t.app = nil; t.hidden = YES; continue; }     // the slot after the last app is Add
        BOOL held = _lift && [app.bid isEqual:_lift.bid] && [n.key isEqual:_liftKey]; t.alpha = held ? .28 : 1; t.app = app; t.radius = kRings[ring]; t.theta = [self mirror:180 + 90 * quarter + 90 * (j + .5) / kPerRing[ring]];
        if (app) [t.hole showApp:app]; else [t.hole showSymbol:@"plus"];
        t.name.text = app ? app.name : @"Add"; t.isAccessibilityElement = YES; t.accessibilityLabel = t.name.text; t.accessibilityTraits = UIAccessibilityTraitButton;
        CGFloat a = RTRad(t.theta); t.transform = CGAffineTransformIdentity; t.layer.position = CGPointMake(kRadius + t.radius * cos(a), kRadius + t.radius * sin(a));
        NSString *count = app && !_editing ? [RTData.shared badge:app.bid] : nil; [t badge:held ? nil : _editing && app ? @"−" : count back:_editing ? RTHot : UIColor.whiteColor left:self.left];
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
    CGFloat a = RTRad(t.theta + _angle), x = self.hub.x + t.radius * cos(a) + (self.left ? 20 : -20), y = self.hub.y + t.radius * sin(a) - 19; return hypot(x - p.x, y - p.y) < 21;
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
    RTTile *t = _pressed; if (!t.app || (_editing && [self minus:t at:p])) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((_editing ? .14 : .45) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (mine == self->_press && !self->_dragging && self->_pressed == t && t.app) [self lift:t]; });      // a quick swipe still spins the dial
}

#pragma mark Moving an app

- (CGPoint)spot:(RTTile *)t { CGFloat a = RTRad(t.theta + _angle); return CGPointMake(self.hub.x + t.radius * cos(a), self.hub.y + t.radius * sin(a)); }
- (void)lift:(RTTile *)t {
    RTApp *app = t.app; RTSection *n = t.section; CGPoint at = [self spot:t]; if (!app || !n || !self.superview) return; NSString *key = n.key;
    [self press:nil]; _press++; [_thud impactOccurred]; if (!_editing && self.hold) self.hold();        // switches editing on, which reloads
    NSUInteger index = [[[RTData.shared appsIn:[RTData.shared section:key]] valueForKey:@"bid"] indexOfObject:app.bid]; if (index == NSNotFound) { _dragging = YES; return; }
    _lift = app; _liftFrom = _liftKey = key; _liftIndex = index; _liftOver = -1; _grip = CGVectorMake(at.x - _down.x, at.y - _down.y - 10); _dragging = YES;
    RTHole *hole = [[RTHole alloc] initWithSize:52 back:RTInk tint:RTText]; [hole showApp:app]; hole.userInteractionEnabled = NO; hole.layer.shadowColor = UIColor.blackColor.CGColor; hole.layer.shadowOpacity = .5; hole.layer.shadowRadius = 9; hole.layer.shadowOffset = CGSizeMake(0, 7); hole.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:hole.bounds].CGPath; hole.center = at; [self.superview addSubview:hole]; _ghost = hole;
    for (int i = 0; i < 4; i++) _held[i] = NSNotFound; [self apply]; if (self.lifting) self.lifting(YES);
    [UIView animateWithDuration:.22 delay:0 usingSpringWithDamping:.7 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ hole.transform = CGAffineTransformMakeScale(1.36, 1.36); hole.center = CGPointMake(at.x, at.y - 10); } completion:nil];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [@"Moving " stringByAppendingString:app.name]);
}
- (void)carry:(CGPoint)p {        // p is where the icon is, not the finger
    _ghost.center = p; NSInteger over = self.over ? self.over(p) : -1; if (over != _liftOver) { _liftOver = over; [_tick selectionChanged]; } if (over >= 0) return;
    RTLeaf *leaf = [self leaf]; if (!leaf) return; NSInteger q = ((_quarter % 4) + 4) % 4, best = -1; CGFloat near = 46;
    for (NSInteger i = 0; i < RT_SLOTS; i++) { RTTile *t = _tiles[q * RT_SLOTS + i]; if (!t.section) continue; CGPoint s = [self spot:t]; CGFloat d = hypot(s.x - p.x, s.y - p.y); if (d < near) { near = d; best = i; } }
    if (best < 0) return; NSInteger others = 0; for (RTApp *a in [RTData.shared appsIn:leaf.section]) others += ![a.bid isEqual:_lift.bid];
    [self land:leaf.section.key index:MIN(leaf.start + best, others)];
}
- (void)land:(NSString *)key index:(NSInteger)index {      // the others slide over to make room
    if ([key isEqual:_liftKey] && index == _liftIndex) return; NSMutableDictionary<NSString *, NSValue *> *was = [NSMutableDictionary new];
    for (RTTile *t in _tiles) if (t.app && !t.hidden) was[[NSString stringWithFormat:@"%@|%@", t.section.key, t.app.bid]] = [NSValue valueWithCGPoint:(t.layer.presentationLayer ?: t.layer).position];
    _liftKey = key; _liftIndex = index; for (int i = 0; i < 4; i++) _held[i] = NSNotFound; [self apply]; [_tick selectionChanged];
    for (RTTile *t in _tiles) {
        NSValue *v = t.app && !t.hidden && ![t.app.bid isEqual:_lift.bid] ? was[[NSString stringWithFormat:@"%@|%@", t.section.key, t.app.bid]] : nil; if (!v) continue;
        CGPoint to = t.center, from = v.CGPointValue; if (hypot(to.x - from.x, to.y - from.y) < 1) continue;
        t.center = from; [UIView animateWithDuration:.2 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{ t.center = to; } completion:nil];
    }
}
- (void)drop:(BOOL)keep {
    RTApp *app = _lift; NSString *from = _liftFrom, *key = _liftKey; NSInteger index = _liftIndex, over = keep ? _liftOver : -1; UIView *ghost = _ghost; if (!app) return;
    _lift = nil; _ghost = nil; _liftFrom = _liftKey = nil; _liftOver = -1; _dragging = NO; [_thud impactOccurredWithIntensity:.7];
    if (over >= 0) { if (self.sent) self.sent(app, from, over); } else if (keep) [RTData.shared place:app.bid from:from to:key at:index];
    [self reload]; if (self.lifting) self.lifting(NO);
    CGPoint to = ghost.center; CGFloat size = .2; if (over < 0) for (RTTile *t in _tiles) if (t.app && !t.hidden && [t.app.bid isEqual:app.bid] && [t.section.key isEqual:keep ? key : from]) { to = [self spot:t]; size = 1; break; }
    [UIView animateWithDuration:.2 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{ ghost.center = to; ghost.transform = CGAffineTransformMakeScale(size, size); if (size < 1) ghost.alpha = 0; } completion:^(BOOL f) { [ghost removeFromSuperview]; }];
}

#pragma mark Spinning

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *touch = touches.anyObject; CGPoint p = [touch locationInView:self.superview]; if (_scrubbing) { [self slide:p]; return; } if (_letters) return;
    if (_lift) { [self carry:CGPointMake(p.x + _grip.dx, p.y + _grip.dy)]; return; }
    if (!_dragging) { if (hypot(p.x - _down.x, p.y - _down.y) < 9) return; _dragging = YES; [self press:nil]; CGFloat r; [self polar:p angle:&_grab radius:&r]; _startAngle = _angle; return; }
    CGFloat a, r; [self polar:p angle:&a radius:&r]; if (r < 40) return; CGFloat d = remainder(a - _grab, 360), next = _startAngle + d, dt = touch.timestamp - _lastTime;
    if (dt > .001) { CGFloat v = (next - _angle) / dt; _velocity = _velocity * .4 + v * .6; _lastTime = touch.timestamp; } [self setAngleTo:next];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    _press++; if (_lift) { [self drop:YES]; return; } if (_scrubbing || _letters) { _scrubbing = NO; return; }
    RTTile *t = _pressed; [self press:nil];
    if (_dragging) { [self settle:touches.anyObject.timestamp - _lastTime > .08 ? 0 : _velocity]; return; }
    if (!t) return;
    [_tick selectionChanged]; if (!t.app) { if (self.add) self.add(t.section); } else if (_editing) { if (self.remove && [self minus:t at:_down]) self.remove(t.app, t.section); } else if (self.open) self.open(t.app);
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { _press++; if (_lift) { _liftOver = -1; [self drop:YES]; return; } [self press:nil]; _scrubbing = NO; if (_dragging) [self settle:0]; }
- (void)settle:(CGFloat)v {
    CGFloat unit = self.left ? 90 : -90, turns = (_angle + v * .16) / unit; NSInteger next = lround(turns);
    if (next == _quarter && fabs(_angle - [self rest:_quarter]) > 14) next += turns > _quarter ? 1 : -1;       // a small deliberate turn is enough
    _dragging = NO; _quarter = MAX(_quarter - 2, MIN(_quarter + 2, next)); _target = [self rest:_quarter]; _velocity = MAX(-900, MIN(900, v)); [self start];
}
@end
