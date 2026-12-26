// The wheel: three rings of apps that turn separately and never end. Tap a folder and it grows into a wheel of its own.
// In All apps the rings are bare and carry the letters, which RTHome draws.
// Angles are for the right hand, clockwise, 180 to 270 being the visible quarter; the left hand mirrors them.
#import "Rotor.h"

static const CGFloat kRadius = 376, kHub = 76;       // out to the tips of the teeth; the round button in the middle
typedef struct { CGFloat radius, step, edge, head, hole; int rest; } RTShape;       // rest: how many icons the visible quarter holds
// Icons, names and section names never touch, whatever way the rings are turned. ci/spacing.py checks these numbers.
static const RTShape kShapes[4] = { { 125, 38, 169, 156, 48, 3 }, { 219, 22, 262, 249.5, 48, 5 }, { 312, 17, 367, 353, 48, 6 }, { 262, 22, 367, 0, 62, 5 } };
static CGFloat RTPart(CGFloat v) { return MAX(0, MIN(1, v)); }
static CGFloat RTEase(CGFloat p) { return 1 - pow(1 - p, 3); }
static CGFloat RTSwing(CGFloat p) { return p < .5 ? 4 * p * p * p : 1 - pow(2 - 2 * p, 3) / 2; }
static CGFloat RTOver(CGFloat p) { return 1 + 2.4 * pow(p - 1, 3) + 1.4 * pow(p - 1, 2); }        // goes a little too far, then settles
static CGFloat RTMix(CGFloat a, CGFloat b, CGFloat p) { return a + (b - a) * p; }
static NSInteger RTMod(NSInteger a, NSInteger n) { return n ? ((a % n) + n) % n : 0; }

#pragma mark - Items

@interface RTItem : NSObject                   // an app, a folder, or with neither the Add button
@property(nonatomic, strong) RTApp *app;
@property(nonatomic, strong) RTSection *folder, *section;
@property(nonatomic, copy) NSString *head;     // the section's name, on its first app
@end
@implementation RTItem @end

@interface RTTile : UIView
@property(nonatomic, strong) RTItem *item;     // nil: an empty place
@property(nonatomic) NSInteger index;          // which place on the endless ring it shows now
@property(nonatomic) CGFloat theta;
@property(nonatomic, strong) RTHole *hole;
@property(nonatomic, strong) UILabel *name, *badge, *head;
@property(nonatomic, strong) UIImageView *lock;
@property(nonatomic, strong) CAShapeLayer *cog;
@property(nonatomic, strong) NSArray<RTHole *> *minis;
@end
@implementation RTTile { CGFloat _size; UIColor *_front; BOOL _plain; }
- (instancetype)initWithSize:(CGFloat)s on:(UIColor *)on {      // on: the text color of its ring; nil inside an open folder
    if ((self = [super initWithFrame:CGRectMake(0, 0, 90, s + 20)])) {
        BOOL dark = !on; UIColor *back = dark ? RTWheel : RTKeyBack, *front = dark ? RTInk : RTKeyFront; _size = s; _front = front; _plain = dark; _index = NSNotFound; self.userInteractionEnabled = NO; self.layer.anchorPoint = CGPointMake(.5, s / 2 / (s + 20));
        _cog = [CAShapeLayer layer]; _cog.bounds = CGRectMake(0, 0, s + 10, s + 10); _cog.position = CGPointMake(45, s / 2); _cog.path = [UIBezierPath bezierPathWithArcCenter:CGPointMake(s / 2 + 5, s / 2 + 5) radius:s / 2 + 1.5 startAngle:0 endAngle:2 * M_PI clockwise:YES].CGPath; _cog.fillColor = nil; _cog.strokeColor = back.CGColor; _cog.lineWidth = 6; NSNumber *tooth = @(M_PI * (s / 2 + 1.5) / 9); _cog.lineDashPattern = @[tooth, tooth]; _cog.actions = @{ @"transform": NSNull.null }; _cog.hidden = YES; [self.layer addSublayer:_cog];
        _hole = [[RTHole alloc] initWithSize:s back:back tint:front]; _hole.center = CGPointMake(45, s / 2); [self addSubview:_hole];
        _name = [UILabel new]; _name.frame = dark ? CGRectMake(6, s + 3, 78, 17) : CGRectMake(16, s + 2, 58, 14); _name.font = RTFont(dark ? 13.5 : 11.5, UIFontWeightSemibold); _name.textColor = on ?: RTText; _name.textAlignment = NSTextAlignmentCenter; _name.adjustsFontSizeToFitWidth = YES; _name.minimumScaleFactor = .78; _name.lineBreakMode = NSLineBreakByTruncatingTail; [self addSubview:_name];
        _badge = [UILabel new]; _badge.font = RTFont(12, UIFontWeightBold); _badge.textAlignment = NSTextAlignmentCenter; _badge.layer.borderWidth = 2; _badge.layer.borderColor = RTEdge.CGColor; _badge.layer.cornerRadius = 10.5; _badge.clipsToBounds = YES; _badge.hidden = YES; [self addSubview:_badge];
        _lock = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"lock.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightBold]]]; _lock.contentMode = UIViewContentModeCenter; _lock.backgroundColor = RTPale(.2); _lock.tintColor = RTEdge; _lock.layer.cornerRadius = 9; _lock.layer.borderWidth = 2; _lock.layer.borderColor = RTEdge.CGColor; _lock.hidden = YES; [self addSubview:_lock];
        _head = [UILabel new]; _head.bounds = CGRectMake(0, 0, 84, 14); _head.adjustsFontSizeToFitWidth = YES; _head.minimumScaleFactor = .7; _head.font = RTFont(11, UIFontWeightHeavy); _head.textColor = [on ?: RTText colorWithAlphaComponent:.78]; _head.textAlignment = NSTextAlignmentCenter; _head.hidden = YES;
        self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}
- (void)show:(RTItem *)item editing:(BOOL)editing left:(BOOL)left {
    _item = item; RTApp *app = item.app; RTSection *folder = item.folder; RTData *d = RTData.shared; _cog.hidden = !folder; _head.text = item.head;
    for (RTHole *m in _minis) m.hidden = YES;
    if (folder) {
        [_hole showSymbol:@""]; NSArray<RTApp *> *apps = [d appsIn:folder]; CGFloat at = _size * .2;
        if (!_minis) { NSMutableArray *all = [NSMutableArray new]; for (int i = 0; i < 4; i++) { RTHole *m = [[RTHole alloc] initWithSize:_size * .46 back:UIColor.clearColor tint:_front]; m.center = CGPointMake(45 + (i % 2 ? at : -at), _size / 2 + (i > 1 ? at : -at)); [self addSubview:m]; [all addObject:m]; } _minis = all; }
        for (NSUInteger i = 0; i < 4 && i < apps.count; i++) { _minis[i].hidden = NO; [_minis[i] showApp:apps[i]]; }
    } else if (app) [_hole showApp:app]; else [_hole showSymbol:@"plus"];
    BOOL edge = !_plain && RTKeyLine() && (!app || d.icons == RTIconsLine); _hole.layer.borderWidth = edge ? 1.5 : 0; _hole.layer.borderColor = edge ? RTKeyLine().CGColor : nil;
    _name.text = folder ? folder.name : app ? app.name : @"Add"; _name.hidden = ![d on:@"showNames"]; self.accessibilityLabel = folder ? [folder.name stringByAppendingString:@", folder"] : _name.text;
    BOOL minus = editing && app; NSString *mark = minus ? @"−" : app && !editing ? [d badge:app.bid] : nil; _badge.hidden = !mark;
    if (mark) { _badge.text = mark; _badge.backgroundColor = minus ? RTHot : UIColor.whiteColor; _badge.textColor = RTEdge; CGFloat w = MAX(21, ceil([_badge sizeThatFits:CGSizeMake(60, 21)].width) + 10), side = 45 - _size / 2; _badge.frame = CGRectMake(left ? 90 - side - 16 : side + 16 - w, -4, w, 21); [self bringSubviewToFront:_badge]; }
    _lock.hidden = editing || !app || ![d isLocked:app.bid]; _lock.frame = CGRectMake(left ? 45 - _size / 2 : 45 + _size / 2 - 18, _size - 16, 18, 18);
}
@end

#pragma mark - Ring

@interface RTRing : NSObject
@property(nonatomic) RTShape shape;
@property(nonatomic) CGFloat off, v, to;       // turned so far, speed, and where it comes to rest
@property(nonatomic) BOOL held;
@property(nonatomic) NSInteger notch;
@property(nonatomic, strong) NSArray *items;   // RTItem, or NSNull for an empty place
@property(nonatomic, strong) NSMutableArray<RTTile *> *tiles;
@property(nonatomic, strong) CALayer *plate;
@property(nonatomic, strong) CAShapeLayer *glow;
@property(nonatomic, strong) UIColor *on;      // text on it
@end
@implementation RTRing
- (CGFloat)theta:(NSInteger)i { return 225 - self.shape.step * (self.shape.rest - 1) / 2 + self.off + i * self.shape.step; }
- (NSInteger)index:(CGFloat)theta { return (NSInteger)floor((theta - [self theta:0]) / self.shape.step); }
- (RTItem *)item:(NSInteger)i { id x = self.items.count ? self.items[RTMod(i, self.items.count)] : nil; return [x isKindOfClass:RTItem.class] ? x : nil; }
- (void)clear { for (RTTile *t in self.tiles) t.index = NSNotFound; }       // draw every place again
- (BOOL)move:(CGFloat)dt {                     // a spring that drops into the nearest notch; NO when it rests
    if (self.held) return NO; if (_off == _to && !_v) return NO; int n = MAX(1, (int)ceil(dt / .006)); CGFloat h = dt / n;
    for (int i = 0; i < n; i++) { _v += (130 * (_to - _off) - 17 * _v) * h; _off += _v * h; }
    if (fabs(_to - _off) < .02 && fabs(_v) < .5) { _off = _to; _v = 0; } return YES;
}
- (void)rest { _to = round(_off / self.shape.step) * self.shape.step; }
@end

#pragma mark - Dial

@implementation RTDial {
    NSArray<RTRing *> *_rings; RTRing *_inner; UIView *_box, *_foldBox; CALayer *_lid; UILabel *_foldName, *_foldCount; CADisplayLink *_link; CFTimeInterval _lastTime, _lastHaptic; UISelectionFeedbackGenerator *_tick; UIImpactFeedbackGenerator *_thud;
    RTRing *_touched; RTTile *_pressed; CGPoint _down; CGFloat _grab, _from; CFTimeInterval _lastMove; BOOL _dragging, _scrubbing, _caught, _asking; NSUInteger _press; RTApp *_first; CGRect _firstKey; CFTimeInterval _began;
    NSString *_openKey; NSInteger _openRing, _openIndex, _way; CGFloat _openTheta, _t;       // the open folder, where it came from, and how far it is open
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:CGRectMake(0, 0, kRadius * 2, kRadius * 2)])) {
        _tick = [UISelectionFeedbackGenerator new]; _thud = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium]; self.multipleTouchEnabled = NO; self.exclusiveTouch = YES; NSMutableArray *rings = [NSMutableArray new];
        for (int k = 2; k >= 0; k--) {
            RTRing *r = [RTRing new]; r.shape = kShapes[k]; r.tiles = [NSMutableArray new]; r.items = @[]; CGFloat edge = r.shape.edge, below = k ? kShapes[k - 1].edge : kHub; r.on = RTRingOn(k);
            r.plate = [self plate:edge wash:RTRingWash(k) teeth:k == 2 ? 120 : 0 color:RTRingTeeth()]; if (k < 2) { [r.plate addSublayer:[self circle:edge + 1 width:2.5 color:RTRingLine(k) teeth:0]]; [r.plate addSublayer:[self circle:edge - 3 width:6 color:[RTRingLine(k) colorWithAlphaComponent:.3] teeth:k ? 90 : 60]]; }
            [self.layer addSublayer:r.plate]; r.glow = [self circle:(edge + below) / 2 width:edge - below color:UIColor.whiteColor teeth:0]; r.glow.opacity = 0; [rings insertObject:r atIndex:0];
        }
        for (RTRing *r in rings) [self.layer addSublayer:r.glow];
        _rings = rings; _box = [[UIView alloc] initWithFrame:self.bounds]; _box.userInteractionEnabled = NO; [self addSubview:_box];
        _inner = [RTRing new]; _inner.shape = kShapes[3]; _inner.tiles = [NSMutableArray new]; _inner.items = @[];
        _foldBox = [[UIView alloc] initWithFrame:self.bounds]; _foldBox.userInteractionEnabled = NO; _foldBox.hidden = YES; [self addSubview:_foldBox]; _lid = [self plate:367 wash:@[RTSolid] teeth:120 color:RTWheel]; CAShapeLayer *line = [self circle:188 width:1.5 color:[RTWheel colorWithAlphaComponent:.25] teeth:0]; [_lid addSublayer:line]; [_foldBox.layer addSublayer:_lid];
        _foldName = [UILabel new]; _foldName.font = RTFont(26, UIFontWeightHeavy); _foldName.textColor = RTWheel; _foldName.bounds = CGRectMake(0, 0, 200, 32); _foldName.adjustsFontSizeToFitWidth = YES; _foldName.minimumScaleFactor = .6; _foldCount = [UILabel new]; _foldCount.font = RTFont(15, UIFontWeightSemibold); _foldCount.textColor = RTDim; _foldCount.bounds = CGRectMake(0, 0, 120, 20);
        for (UILabel *l in @[_foldName, _foldCount]) { l.textAlignment = NSTextAlignmentCenter; [_foldBox addSubview:l]; }
    }
    return self;
}
- (CAShapeLayer *)circle:(CGFloat)r width:(CGFloat)w color:(UIColor *)color teeth:(int)teeth {
    CAShapeLayer *l = [CAShapeLayer layer]; l.frame = self.bounds; l.path = [UIBezierPath bezierPathWithArcCenter:CGPointMake(kRadius, kRadius) radius:r startAngle:0 endAngle:2 * M_PI clockwise:YES].CGPath; l.fillColor = nil; l.strokeColor = color.CGColor; l.lineWidth = w; if (teeth) { NSNumber *p = @(M_PI * r / teeth); l.lineDashPattern = @[p, p]; } return l;
}
- (CALayer *)plate:(CGFloat)r wash:(NSArray<UIColor *> *)wash teeth:(int)teeth color:(UIColor *)edge {      // drawn once, then only turned and scaled
    CALayer *l = [CALayer layer]; l.frame = self.bounds; l.actions = @{ @"transform": NSNull.null, @"position": NSNull.null, @"opacity": NSNull.null }; l.shouldRasterize = YES; l.rasterizationScale = UIScreen.mainScreen.scale;
    CAGradientLayer *face = [CAGradientLayer layer]; face.frame = CGRectMake(kRadius - r, kRadius - r, 2 * r, 2 * r); face.cornerRadius = r; face.masksToBounds = YES; if (wash.count > 1) { face.colors = @[(id)wash[0].CGColor, (id)wash[1].CGColor]; face.startPoint = CGPointMake(0, 0); face.endPoint = CGPointMake(1, 1); } else face.backgroundColor = wash[0].CGColor; [l addSublayer:face]; if (teeth) [l addSublayer:[self circle:371 width:10 color:edge teeth:teeth]]; return l;
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) return; [self stop]; [self settle]; [self closeFolder:NO]; }
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e { return hypot(p.x - kRadius, p.y - kRadius) <= kRadius; }

#pragma mark Geometry

- (CGFloat)mirror:(CGFloat)theta { return self.left ? 540 - theta : theta; }
- (CGPoint)point:(CGFloat)theta radius:(CGFloat)r { CGFloat t = RTRad([self mirror:theta]); return CGPointMake(self.hub.x + r * cos(t), self.hub.y + r * sin(t)); }      // in the superview
- (CGPoint)local:(CGFloat)theta radius:(CGFloat)r { CGFloat t = RTRad([self mirror:theta]); return CGPointMake(kRadius + r * cos(t), kRadius + r * sin(t)); }
- (void)polar:(CGPoint)p angle:(CGFloat *)a radius:(CGFloat *)r { CGFloat x = (p.x - self.hub.x) * (self.left ? -1 : 1), y = p.y - self.hub.y; *a = fmod(atan2(y, x) * 180 / M_PI + 360, 360); *r = hypot(x, y); }
- (void)setHub:(CGPoint)h { _hub = h; self.center = h; }
- (void)setLeft:(BOOL)v { if (_left == v) return; _left = v; [self closeFolder:NO]; for (RTRing *r in _rings) [r clear]; }
- (void)setLetters:(BOOL)v { _letters = v; if (v) [self closeFolder:NO]; [self settle]; _box.hidden = v; [self pose]; }
- (void)setEditing:(BOOL)v { if (_editing == v) return; _editing = v; [self reload]; }
- (void)settle { _touched.held = NO; _touched.glow.opacity = 0; _touched = nil; _press++; [self press:nil]; for (RTRing *r in [_rings arrayByAddingObject:_inner]) { [r rest]; r.off = r.to; r.v = 0; } }

#pragma mark Content

- (NSArray *)fill:(NSMutableArray *)items ring:(RTRing *)r {      // a short ring gets empty places, so an app is never on screen twice
    if (!items.count) [items addObject:[RTItem new]]; while ((int)items.count < r.shape.rest + 2) [items addObject:NSNull.null]; return items;
}
- (NSMutableArray *)itemsIn:(RTSection *)n {
    NSMutableArray *out = [NSMutableArray new]; for (RTApp *a in [RTData.shared appsIn:n]) { RTItem *i = [RTItem new]; i.app = a; i.section = n; [out addObject:i]; } return out;
}
- (void)reload {
    for (NSInteger k = 0; k < 3; k++) {
        NSMutableArray *items = [NSMutableArray new];
        for (RTSection *n in [RTData.shared shownIn:k]) {
            if (n.folder) { RTItem *i = [RTItem new]; i.folder = i.section = n; [items addObject:i]; continue; }
            NSMutableArray *apps = [self itemsIn:n]; if (!apps.count) { RTItem *add = [RTItem new]; add.section = n; [apps addObject:add]; } ((RTItem *)apps[0]).head = n.name; [items addObjectsFromArray:apps];
        }
        _rings[k].items = [self fill:items ring:_rings[k]]; [_rings[k] clear];
    }
    if (_openKey) { RTSection *n = [RTData.shared section:_openKey]; if (n.folder && n.on) [self load:n]; else { [self closeFolder:NO]; return; } }
    [self pose];
}
- (void)load:(RTSection *)folder {
    NSMutableArray *items = [self itemsIn:folder]; _foldName.text = folder.name; _foldCount.text = items.count == 1 ? @"1 app" : [NSString stringWithFormat:@"%lu apps", (unsigned long)items.count]; _inner.items = [self fill:items ring:_inner]; [_inner clear];
}

#pragma mark Drawing

- (void)place:(RTRing *)r in:(UIView *)box extra:(CGFloat)extra scale:(CGFloat)scale {
    CGSize s = self.superview.bounds.size; if (s.width < 10) return; CGFloat radius = r.shape.radius, down = MIN(1, (s.height - self.hub.y + 30) / radius), side = MIN(1, ((self.left ? self.hub.x : s.width - self.hub.x) + 36) / radius);
    CGFloat low = 180 - asin(MAX(0, down)) * 180 / M_PI, high = 270 + asin(MAX(0, side)) * 180 / M_PI; NSUInteger want = (NSUInteger)ceil((high - low) / r.shape.step) + 2; 
    while (r.tiles.count < want) { RTTile *t = [[RTTile alloc] initWithSize:r.shape.hole on:r.on]; t.hidden = YES; [box addSubview:t.head]; [box addSubview:t]; [r.tiles addObject:t]; }
    NSInteger first = [r index:low] + 1, last = [r index:high], n = r.tiles.count;
    for (NSInteger k = 0; k < n; k++) {
        RTTile *t = r.tiles[k]; NSInteger i = first + RTMod(k - first, n); RTItem *item = i <= last ? [r item:i] : nil; if (!item) { t.hidden = t.head.hidden = YES; t.index = NSNotFound; t.item = nil; continue; }
        if (t.index != i || t.item != item) { t.index = i; [t show:item editing:_editing left:self.left]; }
        CGFloat a = [r theta:i]; t.theta = a; t.hidden = NO; t.alpha = 1; CGFloat turn = a + extra; t.center = [self local:turn radius:radius * scale]; t.transform = scale == 1 ? CGAffineTransformIdentity : CGAffineTransformMakeScale(scale, scale); if (item.folder) t.cog.transform = CATransform3DMakeRotation(RTRad(r.off * (self.left ? -2 : 2)), 0, 0, 1);
        t.head.hidden = !item.head; if (item.head) { t.head.center = [self local:turn radius:r.shape.head * scale]; t.head.transform = CGAffineTransformScale(CGAffineTransformMakeRotation(RTRad([self mirror:turn] + 90)), scale, scale); }
    }
}
- (void)pose {        // everything, for this moment
    static const CGFloat kApart[3] = { -70, 60, -50 }; CGFloat sign = self.left ? -1 : 1, outer = _rings[2].off, g = RTSwing(RTPart(_t * 1.15)); CGPoint middle = CGPointMake(kRadius, kRadius);
    for (int k = 0; k < 3; k++) {      // the rings spin apart and sink while a folder opens over them
        RTRing *r = _rings[k]; CGFloat q = RTSwing(RTPart(_t * 1.25 - k * .08)), scale = 1 - .22 * q; CATransform3D m = CATransform3DMakeRotation(RTRad(sign * (r.off + kApart[k] * q)), 0, 0, 1); r.plate.transform = CATransform3DScale(m, scale, scale, 1); r.plate.opacity = 1 - .5 * q;
        if (!_letters) [self place:r in:_box extra:kApart[k] * q scale:scale];
    }
    _box.alpha = 1 - .5 * RTSwing(RTPart(_t * 1.25)); _foldBox.hidden = !_openKey;
    if (_openKey) {      // the folder's own gear grows from where it sits into the whole wheel
        for (RTTile *t in _rings[_openRing].tiles) if (t.index == _openIndex) t.alpha = 1 - RTPart(_t * 9);
        CGFloat start = _rings[_openRing].shape.radius, size = RTMix(27, 367, g) / 367, turn = outer + (_inner.off + 60) * g; CGPoint at = [self local:_openTheta + 38 * g radius:start * (1 - g)];
        _lid.position = at; _lid.transform = CATransform3DScale(CATransform3DMakeRotation(RTRad(sign * turn), 0, 0, 1), size, size, 1); if (g == 1) _lid.position = middle;
        CGFloat tilt = RTRad([self mirror:225] + 90); _foldName.alpha = _foldCount.alpha = RTPart((g - .55) * 2.2); _foldName.center = [self local:225 radius:160]; _foldCount.center = [self local:225 radius:128]; _foldName.transform = _foldCount.transform = CGAffineTransformMakeRotation(tilt);
        [self place:_inner in:_foldBox extra:0 scale:1];
        if (_t < 1) for (RTTile *t in _inner.tiles) if (!t.hidden) {      // its apps fly out one after the other
            CGFloat q = RTPart((_t - .3 - MAX(0, (t.theta - 184) / _inner.shape.step) * .045) / .5), b = RTOver(q), scale = RTMix(.35, 1, b); t.center = [self local:RTMix(_openTheta + 25, t.theta, b) radius:RTMix(start, _inner.shape.radius, RTEase(q))]; t.transform = CGAffineTransformMakeScale(scale, scale); t.alpha = RTPart(q * 3);
        }
        outer = turn;
    }
    if (self.turned) self.turned(sign * outer);
}

#pragma mark Motion

- (void)start {
    if (_link || !self.window) return; _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)]; _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120); _lastTime = 0; [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)stop { [_link invalidate]; _link = nil; }
- (void)step:(CADisplayLink *)link {
    CFTimeInterval dt = _lastTime ? MIN(.032, link.timestamp - _lastTime) : 1 / 120.0; _lastTime = link.timestamp; BOOL busy = NO;
    for (RTRing *r in _rings) if ([r move:dt]) { busy = YES; [self feel:r]; } if (_openKey && [_inner move:dt]) { busy = YES; [self feel:_inner]; }
    if (_way) { busy = YES; _t += _way * dt * RTData.shared.folderSpeed / (_way > 0 ? .42 : .32); if (_t >= 1) { _t = 1; _way = 0; [_thud impactOccurredWithIntensity:.6]; } else if (_t <= 0) { [self shut]; [_thud impactOccurredWithIntensity:.5]; } }
    [self pose]; if (!busy) [self stop];
}
- (void)feel:(RTRing *)r { NSInteger n = lround(r.off / r.shape.step); if (n == r.notch) return; r.notch = n; CFTimeInterval now = CACurrentMediaTime(); if (now - _lastHaptic > .03) { _lastHaptic = now; [_tick selectionChanged]; } }
- (void)spin:(NSInteger)places ring:(NSInteger)k { if (k < 0 || k > 2) return; RTRing *r = _rings[k]; [r rest]; r.to += places * r.shape.step; [self start]; }

#pragma mark Folders

- (BOOL)folderOpen { return _openKey != nil; }
- (void)openFolder:(RTTile *)t ring:(NSInteger)k {
    RTSection *n = t.item.folder; if (_openKey || !n) return; _openKey = n.key; _openRing = k; _openIndex = t.index; _openTheta = t.theta; _t = 0; _way = 1; _inner.off = _inner.to = _inner.v = 0; [self load:n]; [_thud impactOccurred]; if (self.folder) self.folder(YES); if (self.folded) self.folded(YES, YES); [self pose]; [self start];
}
- (void)openFolder { for (NSInteger k = 2; k >= 0; k--) for (RTTile *t in _rings[k].tiles) if (!t.hidden && t.item.folder && t.theta > 182 && t.theta < 268) { [self openFolder:t ring:k]; return; } }
- (void)closeFolder:(BOOL)animated { if (!_openKey) return; if (self.folded) self.folded(NO, animated && self.window); if (_touched == _inner) { _inner.held = NO; _touched = nil; _press++; [self press:nil]; } if (!animated || !self.window) { [self shut]; [self pose]; return; } [_inner rest]; _way = -1; [_tick selectionChanged]; [self start]; }
- (void)shut { _t = 0; _way = 0; _openKey = nil; _foldBox.hidden = YES; if (self.folder) self.folder(NO); }

#pragma mark Touch

- (CGPoint)spot:(RTTile *)t { return [self convertPoint:t.center toView:self.superview]; }
- (RTTile *)tileAt:(CGPoint)p ring:(RTRing *)r { RTTile *best = nil; CGFloat d = r == _inner ? 44 : 36; for (RTTile *t in r.tiles) { if (t.hidden) continue; CGPoint s = [self spot:t]; CGFloat e = hypot(s.x - p.x, s.y + 6 - p.y); if (e < d) { d = e; best = t; } } return best; }
- (BOOL)minus:(RTTile *)t at:(CGPoint)p { CGPoint s = [self spot:t]; CGFloat half = t.hole.bounds.size.width / 2; return hypot(s.x + (self.left ? 1 : -1) * (half - 5.5) - p.x, s.y - half + 6.5 - p.y) < 23; }      // the red button, with a larger area than it shows
- (void)press:(RTTile *)t { if (_pressed == t) return; RTTile *old = _pressed; _pressed = t; [UIView animateWithDuration:.12 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ old.hole.transform = CGAffineTransformIdentity; t.hole.transform = CGAffineTransformMakeScale(.86, .86); } completion:nil]; }
- (void)slide:(CGFloat)a { if (a < 90) a = 264; if (self.scrub) self.scrub(MAX(0, MIN(1, (a - 188) / 74))); }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *touch = touches.anyObject; CGPoint p = [touch locationInView:self.superview]; CGFloat a, r; [self polar:p angle:&a radius:&r]; _down = p; _dragging = _scrubbing = NO; _touched = nil; [_tick prepare];
    if (_letters) { if (r > 268) { _scrubbing = YES; [self slide:a]; } return; }
    if (_way || r < kHub) return; RTRing *ring = _openKey ? _inner : r < kShapes[0].edge ? _rings[0] : r < kShapes[1].edge ? _rings[1] : _rings[2];
    _touched = ring; _caught = fabs(ring.v) > 40; ring.held = YES; ring.v = 0; ring.glow.opacity = .2; _grab = a; _from = ring.off; _lastMove = touch.timestamp; [self press:_caught ? nil : [self tileAt:p ring:ring]]; _asking = NO; _began = touch.timestamp; _first = _pressed.item.app; _firstKey = _pressed ? [self keyOf:_pressed] : CGRectNull; NSUInteger mine = ++_press; RTTile *t = _pressed; if (!t.item.app || _editing) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (mine != self->_press || self->_dragging || self->_pressed != t) return; self->_press++; [self press:nil]; self->_caught = YES; if ([self askFor:t on:ring]) { self->_asking = YES; return; } [self->_thud impactOccurred]; if (self.hold) self.hold(); });
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *touch = touches.anyObject; CGPoint p = [touch locationInView:self.superview]; CGFloat a, r; [self polar:p angle:&a radius:&r]; if (_scrubbing) { [self slide:a]; return; }
    if (_asking) { if (hypot(p.x - _down.x, p.y - _down.y) < 14) return; _asking = NO; if (self.unhold) self.unhold(); [_thud impactOccurred]; if (self.hold) self.hold(); return; }      // the menu goes, the red buttons come
    RTRing *ring = _touched; if (!ring) return; if (!_dragging) { if (hypot(p.x - _down.x, p.y - _down.y) < 8) return; _dragging = YES; [self press:nil]; _grab = a; _from = ring.off; return; }
    if (r < 36) return; CGFloat next = _from + remainder(a - _grab, 360), dt = touch.timestamp - _lastMove; if (fabs(next - _from) > 120) { _from = next; _grab = a; }      // so a full turn keeps counting
    if (dt > .001) { ring.v = ring.v * .35 + .65 * (next - ring.off) / dt; _lastMove = touch.timestamp; } ring.off = next; [self feel:ring]; if (!_link) [self pose];
}
- (void)letGo:(CFTimeInterval)time { RTRing *r = _touched; _touched = nil; r.held = NO; r.glow.opacity = 0; if (!_dragging || time - _lastMove > .09) r.v = 0; r.v = MAX(-1400, MIN(1400, r.v)); r.to = round((r.off + r.v * .34) / r.shape.step) * r.shape.step; [self start]; }
- (CGRect)keyOf:(RTTile *)t { CGPoint c = [t convertPoint:t.hole.center toView:self.superview]; CGFloat s = t.hole.bounds.size.width; return CGRectMake(c.x - s / 2, c.y - s / 2, s, s); }
- (BOOL)askFor:(RTTile *)t on:(RTRing *)r {      // a held app: its menu
    RTItem *i = t.item; if (!self.menu || !i.app || !i.section) return NO; [UIView performWithoutAnimation:^{ [t.hole.layer removeAllAnimations]; t.hole.transform = CGAffineTransformIdentity; }]; CGRect key = [self keyOf:t]; UIView *copy = [t.hole snapshotViewAfterScreenUpdates:YES] ?: [UIView new]; copy.frame = key;
    return self.menu(i.app, i.section, copy, key, self.superview);
}
- (void)showMenu { for (RTTile *t in _rings.lastObject.tiles) if (!t.hidden && t.item.app && t.theta > 195 && t.theta < 260 && [self askFor:t on:_rings.lastObject]) return; }      // for the test
- (BOOL)flicked:(UITouch *)touch {      // a short, quick swipe up that starts on an app. A longer one turns the ring
    CGPoint p = [touch locationInView:self.superview]; CGFloat up = _down.y - p.y; RTRing *r = _touched; if (!r || !_first || !_dragging || _asking || _editing || !self.flick || touch.timestamp - _began > .32 || up < 16 || up > 66 || fabs(p.x - _down.x) > .7 * up) return NO;
    if (!self.flick(_first, _firstKey, self.superview)) return NO; [self letGo:_lastMove + 1]; _dragging = NO; r.to = round(_from / r.shape.step) * r.shape.step; [self start]; return YES;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    _press++; if (_scrubbing) { _scrubbing = NO; return; } if ([self flicked:touches.anyObject]) return; _asking = NO; RTRing *ring = _touched; if (!ring) return; RTTile *t = _pressed; [self press:nil]; BOOL tap = !_dragging && !_caught; [self letGo:touches.anyObject.timestamp]; _dragging = NO; if (!tap || !t.item) return;
    RTItem *item = t.item; [_tick selectionChanged];
    if (item.folder) [self openFolder:t ring:[_rings indexOfObject:ring]]; else if (!item.app) { if (self.add) self.add(); } else if (_editing) { if (self.remove && [self minus:t at:_down]) self.remove(item.app, item.section); }
    else { if (self.open) self.open(item.app); if (_openKey) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self closeFolder:YES]; }); }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { _press++; _scrubbing = _asking = NO; [self press:nil]; if (_touched) { _dragging = NO; [self letGo:0]; } }
@end
