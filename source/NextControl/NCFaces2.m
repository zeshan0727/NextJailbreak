// Glass Racks and Halo.
#import "NC.h"

static NSString *NCWhole(double v) { return isnan(v) ? @"–" : [NSString stringWithFormat:@"%.0f%%", v * 100]; }
static UIImage *NCPlayIcon(BOOL playing, CGFloat size) { return [UIImage systemImageNamed:playing ? @"pause.fill" : @"play.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightBold]]; }

#pragma mark - Glass Racks

enum { Navy = 0x10263c };
@implementation NCRacks { UILabel *_line, *_title, *_artist; UIImageView *_art; NCButton *_play; NCSlide *_bright, *_loud; UIView *_simRow; NSMutableArray<NCButton *> *_sims; NSUInteger _simCount, _extraCount; NSMutableArray<UIScrollView *> *_racks; NSMutableArray<UIView *> *_ledges; UIImageView *_simWell; CGFloat _wellWide; }
- (BOOL)light { return YES; }
- (UIColor *)ink { return NCHex(Navy, 1); }
- (UIFont *)font:(CGFloat)size bold:(BOOL)bold { return [UIFont systemFontOfSize:size weight:bold ? UIFontWeightBold : UIFontWeightSemibold]; }
- (void)paint:(CGContextRef)c size:(CGSize)s {
    [NCHex(0xeef4fa, 1) setFill]; CGContextFillRect(c, (CGRect){ CGPointZero, s }); CGFloat w = s.width, h = s.height, k = w / 430;
    NCBlob(c, 10 * k, h, 420 * k, 300 * k, 0xc5f3df, 1, .72); NCBlob(c, w, h * .66, 420 * k, 340 * k, 0xffc9dc, 1, .72); NCBlob(c, 0, h * .34, 420 * k, 360 * k, 0xbfe6ff, 1, .74); NCBlob(c, w, 0, 360 * k, 260 * k, 0xffd9b8, 1, .72);
}
- (void)build {
    __weak NCRacks *me = self; _sims = [NSMutableArray array]; _racks = [NSMutableArray array]; _ledges = [NSMutableArray array]; _simRow = [[UIView alloc] initWithFrame:CGRectMake(18, 60, 160, 40)]; [self addSubview:_simRow]; _line = [self text:@"" size:13 bold:YES at:CGRectMake(184, 60, 228, 40) align:NSTextAlignmentRight in:self];
    for (int i = 0; i < 5; i++) {
        UIScrollView *s = [[NCGrid alloc] initWithFrame:CGRectMake(0, 104 + 122 * i, 430, 122)]; s.directionalLockEnabled = YES; s.showsHorizontalScrollIndicator = NO; s.alwaysBounceHorizontal = YES; s.delaysContentTouches = NO; s.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever; s.decelerationRate = .994; s.delegate = self; s.tag = 200 + i; [self addSubview:s]; [_racks addObject:s];
        UIImageView *ledge = [self plate:(NCPlate){ .fill = { 4, { 0xffffff, 0xa0c8e8, 0xffffff, 0x78a5cd }, { .95, .35, .35, .55 }, { 0, .22, .6, 1 } }, .glow = 0x3c648c, .glowA = .2, .glowY = 8, .glowB = 13 } at:CGRectMake(-6, 104 + 122 * i + 71, 442, 12) in:self]; ledge.tag = 300; [_ledges addObject:ledge];
    }
    [self refill]; UIView *p = [[UIView alloc] initWithFrame:CGRectMake(14, 720, 402, 186)]; [self addSubview:p]; [self plate:(NCPlate){ .radius = 40, .fill = { 3, { 0xffffff, 0xffffff, 0xffffff }, { .95, .5, .72 }, { 0, .45, 1 } }, .rim = .9, .glow = 0x3c5a82, .glowA = .28, .glowY = 14, .glowB = 28 } at:p.bounds in:p];
    _art = [[UIImageView alloc] initWithFrame:CGRectMake(19, 19, 54, 54)]; _art.layer.cornerRadius = 17; _art.layer.cornerCurve = kCACornerCurveContinuous; _art.clipsToBounds = YES; _art.backgroundColor = NCHex(Navy, 1); _art.tintColor = NCHex(0x8fd8ff, 1); [p addSubview:_art];
    _title = [self text:@"" size:16 bold:YES at:CGRectMake(85, 25, 136, 22) align:NSTextAlignmentLeft in:p]; _artist = [self text:@"" size:13 bold:NO at:CGRectMake(85, 47, 136, 18) align:NSTextAlignmentLeft in:p]; _artist.textColor = NCHex(0x3f5870, 1);
    [self plain:@"backward.fill" size:21 color:NCHex(Navy, 1) at:CGRectMake(22, 114, 50, 50) in:p tap:^{ [me.sys media:5]; }]; [self plain:@"forward.fill" size:21 color:NCHex(Navy, 1) at:CGRectMake(166, 114, 50, 50) in:p tap:^{ [me.sys media:4]; }];
    _play = [self plain:@"play.fill" size:25 color:UIColor.whiteColor at:CGRectMake(87, 107, 64, 64) in:p tap:^{ [me.sys media:2]; }]; NCPut(_play.plate, (NCPlate){ .radius = 32, .fill = { 3, { 0x45617d, 0x10263c, 0x28435e }, { 1, 1, 1 }, { 0, .55, 1 } }, .gloss = .75, .glossW = .62, .glossH = .36, .glossY = .14, .topLine = .7, .glow = Navy, .glowA = .38, .glowY = 8, .glowB = 16 }, _play.bounds);
    _bright = [self tube:CGRectMake(234, 13, 72, 160) icon:@"sun" fill:(NCRamp){ 3, { 0xffeab0, 0xffc748, 0xffb92e }, { 1, 1, 1 }, { 0, .6, 1 } } in:p]; _bright.longer = ^{ [me lightFromBright]; }; _bright.moved = ^(float v) { me.sys.brightness = v; }; _loud = [self tube:CGRectMake(317, 13, 72, 160) icon:@"vol" fill:(NCRamp){ 3, { 0xc0ecff, 0x69c4f7, 0x4db4ef }, { 1, 1, 1 }, { 0, .6, 1 } } in:p]; _loud.longer = ^{ [me soundFromLoud]; }; _loud.moved = ^(float v) { me.sys.volume = v; };
}
- (void)fill {
    NSArray *rows = @[@"wifi bt cell hot plane drop vpn loc", @"rot moon bell dark night tone low mirror", @"torch cam timer calc home mag yt", @"rec shot text scan music ai", @"spring close safe cpu clean power"]; _extraCount = self.sys.extras.count; int used = 0;
    for (int i = 0; i < 5; i++) {
        UIScrollView *s = _racks[i]; for (UIView *v in s.subviews) if ([v isKindOfClass:NCButton.class]) { [self.buttons removeObject:(id)v]; [v removeFromSuperview]; } NSArray *all = [NCSwitch named:rows[i]]; if (i == 3) all = [all arrayByAddingObjectsFromArray:self.sys.extras]; all = [self keep:all]; used += all.count > 0; CGFloat x = 18;      // the phone's own other modules stand on the fourth rack
        for (NCSwitch *w in all) {
            NCButton *b = [self add:w at:CGRectMake(x, 7, 66, 110) in:s dress:^(NCButton *y, BOOL on) {
                NCHue h = NCHueNamed(y.item.hue); NCPlate p = on ? (NCPlate){ .radius = 21, .fill = { 4, { h.light, h.main, h.deep, h.main }, { 1, 1, 1, 1 }, { 0, .46, .78, 1 } }, .gloss = .88, .glossW = .64, .glossH = .32, .glossY = .12, .topLine = 1, .lift = .25, .glow = h.glow, .glowA = .4, .glowY = 6, .glowB = 14 }
                    : (NCPlate){ .radius = 21, .fill = { 4, { 0xffffff, 0xe4edf5, 0xd3e0ec, 0xedf3f9 }, { 1, 1, 1, 1 }, { 0, .5, .78, 1 } }, .gloss = 1, .glossW = .64, .glossH = .3, .glossY = .12, .rim = .9, .glow = 0x3c5f82, .glowA = .26, .glowY = 5, .glowB = 12 };
                NCPut(y.plate, p, CGRectMake(1, 0, 64, 64)); [y tint:on ? UIColor.whiteColor : NCHex(h.deep, 1)]; UIImageView *r = [y viewWithTag:41]; if (!r) { r = [UIImageView new]; r.tag = 41; [y addSubview:r]; } NCPut(r, (NCPlate){ .fill = { 2, { on ? h.glow : 0xffffff, on ? h.glow : 0xffffff }, { on ? .42 : .8, 0 }, { 0, 1 } } }, CGRectMake(8, 64, 50, 12)); }];
            b.loose = YES; b.corner = CGPointMake(1, 0); [b icon:w.key size:31 at:CGPointMake(33, 32)]; [self text:w.name size:12 bold:YES at:CGRectMake(-4, 80, 74, 16) align:NSTextAlignmentCenter in:b]; x += 78;
        }
        s.contentSize = CGSizeMake(x + 6, 122); CGFloat end = MAX(0, x + 6 - 430); if (s.contentOffset.x > end) s.contentOffset = CGPointMake(end, 0);
    }
    CGFloat step = used ? MIN(150, 610.0 / used) : 122, y = 104 + (used ? (610 - step * used) / 2 : 0); for (int i = 0; i < 5; i++) { BOOL full = [_racks[i].subviews indexOfObjectPassingTest:^BOOL(UIView *v, __unused NSUInteger n, __unused BOOL *z) { return [v isKindOfClass:NCButton.class]; }] != NSNotFound; _racks[i].hidden = _ledges[i].hidden = !full; if (!full) continue; _racks[i].center = CGPointMake(215, y + 61); _ledges[i].center = CGPointMake(215, y + 77); y += step; }      // an empty rack goes away and the others spread out
}
// Racks always come to rest on a whole switch, and never past their last one.
- (void)scrollViewWillEndDragging:(UIScrollView *)s withVelocity:(CGPoint)v targetContentOffset:(inout CGPoint *)to { CGFloat end = MAX(0, s.contentSize.width - s.bounds.size.width), x = round(to->x / 78) * 78; to->x = to->x >= end - 20 || x > end ? end : MAX(0, x); }
- (void)place:(UIView *)v open:(CGFloat)p { NSInteger i = v.tag - 200; if (i < 0 || i > 4) { [super place:v open:p]; return; } v.transform = p == 1 ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation((i % 2 ? -1 : 1) * (1 - p) * (90 + 26 * i), -(1 - p) * (24 + 150 * v.center.y / 932)); }      // racks slide in from both sides
- (NCSlide *)tube:(CGRect)r icon:(NSString *)icon fill:(NCRamp)fill in:(UIView *)v {
    NCSlide *s = [[NCSlide alloc] initWithFrame:r]; s.layer.cornerRadius = 28; s.layer.cornerCurve = kCACornerCurveContinuous; s.clipsToBounds = YES; s.layer.borderWidth = 1; s.layer.borderColor = NCHex(0xb4c5d6, 1).CGColor; [v addSubview:s]; CGFloat w = r.size.width, h = r.size.height;
    CAGradientLayer *g = [CAGradientLayer layer]; g.frame = s.bounds; g.startPoint = CGPointMake(0, .5); g.endPoint = CGPointMake(1, .5); g.colors = @[(id)NCHex(0xd3dfea, 1).CGColor, (id)NCHex(0xf7fafd, 1).CGColor, (id)NCHex(0xccd9e5, 1).CGColor]; [s.layer addSublayer:g];
    UIImageView *level = [self plate:(NCPlate){ .fill = fill, .topLine = .85 } at:s.bounds in:s]; [self plate:(NCPlate){ .radius = 6.5, .fill = { 2, { 0xffffff, 0xffffff }, { .9, .25 }, { 0, 1 } } } at:CGRectMake(8, 12, 11, h - 24) in:s];
    UILabel *l = [self text:@"" size:14 bold:YES at:CGRectMake(12, 12, w - 16, 19) align:NSTextAlignmentCenter in:s]; NCButton *i = [[NCButton alloc] initWithFrame:CGRectMake(w / 2 - 13, h - 39, 26, 26)]; i.userInteractionEnabled = NO; [i icon:icon size:26 at:CGPointMake(13, 13)]; [i tint:NCHex(Navy, 1)]; [s addSubview:i];
    s.show = ^(float x) { level.center = CGPointMake(w / 2, h / 2 + h * (1 - x)); l.text = [NSString stringWithFormat:@"%.0f%%", x * 100]; }; return s;
}
- (void)soundFromLoud { if (self.openSound) self.openSound(_loud); }
- (void)lightFromBright { if (self.openLight) self.openLight(_bright); }
- (void)refresh {
    [super refresh]; __weak NCRacks *me = self; NCSystem *y = self.sys; _bright.value = y.brightness; _loud.value = y.volume; if (_extraCount != y.extras.count) { [self refill]; [super refresh]; }
    if (_simCount != y.sims.count) { _simCount = y.sims.count; for (UIView *v in _simRow.subviews) [v removeFromSuperview]; [_sims removeAllObjects]; _simWell = [self plate:(NCPlate){ .radius = 20, .fill = { 2, { Navy, Navy }, { .14, .08 }, { 0, 1 } } } at:CGRectMake(0, 0, 160, 40) in:_simRow]; for (NSUInteger i = 0; i < _simCount; i++) { NCButton *b = [[NCButton alloc] initWithFrame:CGRectMake(3, 3, 80, 34)]; b.tap = ^{ [me.sys pickSim:i]; }; b.more = ^{ [me.sys hold:[NCSwitch named:@"cell"].firstObject]; }; b.accessibilityLabel = [NSString stringWithFormat:@"SIM %lu", (unsigned long)i + 1]; [_simRow addSubview:b]; b.name = [self text:@"" size:13 bold:YES at:b.bounds align:NSTextAlignmentCenter in:b]; [_sims addObject:b]; } }
    CGFloat x = 3; for (NSUInteger i = 0; i < _sims.count; i++) { BOOL on = y.sims[i].data; NCButton *b = _sims[i]; NSString *t = y.sims[i].brief; CGFloat w = MIN(_simCount == 1 ? 150 : 96, MAX(54, ceil([t sizeWithAttributes:@{ NSFontAttributeName: b.name.font }].width) + 24)); b.frame = CGRectMake(x, 3, w, 34); b.name.frame = CGRectInset(b.bounds, 6, 0); x += w + 2; b.name.text = t; b.accessibilityLabel = t; if (on) NCPut(b.plate, (NCPlate){ .radius = 17, .fill = { 2, { 0xffffff, 0xdfeaf4 }, { 1, 1 }, { 0, 1 } }, .topLine = 1, .glow = Navy, .glowA = .25, .glowY = 3, .glowB = 8 }, b.bounds); else b.plate.image = nil; }
    if (_simWell && x + 1 != _wellWide) { _wellWide = x + 1; NCPut(_simWell, (NCPlate){ .radius = 20, .fill = { 2, { Navy, Navy }, { .14, .08 }, { 0, 1 } } }, CGRectMake(0, 0, x + 1, 40)); _line.frame = CGRectMake(18 + x + 7, 60, 412 - 25 - x, 40); }
}
- (void)tick { NCStats s = self.sys.stats; _line.text = [NSString stringWithFormat:@"%@ Mb/s    %@    CPU %@    %@", NCSpeed(s.down), isnan(s.temp) ? @"–" : [NSString stringWithFormat:@"%.0f°", s.temp], NCWhole(s.cpu), NCWhole(s.battery)]; }
- (void)song { NCSystem *y = self.sys; _title.text = y.title; _artist.text = y.artist; _art.image = y.art ?: [UIImage systemImageNamed:@"waveform" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:25 weight:UIImageSymbolWeightBold]]; _art.contentMode = y.art ? UIViewContentModeScaleAspectFill : UIViewContentModeCenter; ((UIImageView *)[_play viewWithTag:7]).image = NCPlayIcon(y.playing, 25); }
@end

#pragma mark - Halo

static UIColor *NCSpectrum(CGFloat h, CGFloat s, CGFloat l, CGFloat a) { CGFloat v = l + s * MIN(l, 1 - l); return [UIColor colorWithHue:fmod(h, 360) / 360 saturation:v > 0 ? 2 * (1 - l / v) : 0 brightness:v alpha:a]; }
static uint32_t NCRGB(UIColor *c) { CGFloat r, g, b, a; [c getRed:&r green:&g blue:&b alpha:&a]; return (uint32_t)lround(r * 255) << 16 | (uint32_t)lround(g * 255) << 8 | (uint32_t)lround(b * 255); }

@interface NCDial : UIView @property(nonatomic, copy) void (^place)(void); @property(nonatomic) CGFloat outer, inner; @property(nonatomic) NSInteger outerCount, innerCount; - (void)rest; @end
@implementation NCDial { CADisplayLink *_link; CGFloat _speed, _last, _goal; BOOL _landing; int _ring; NSInteger _tick; }
- (instancetype)initWithFrame:(CGRect)f { self = [super initWithFrame:f]; self.tag = 99; UIPanGestureRecognizer *g = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(turn:)]; g.maximumNumberOfTouches = 1; [self addGestureRecognizer:g]; return self; }
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e { return hypot(p.x - 207, p.y - 207) < 212; }
- (void)touchesBegan:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [super touchesBegan:t withEvent:e]; if (_link) [self rest]; }
- (CGFloat)now { return _ring == 1 ? _outer : _inner; }
- (CGFloat)slot { return 2 * M_PI / MAX(1, _ring == 1 ? _outerCount : _innerCount); }
- (void)to:(CGFloat)a { if (_ring == 1) _outer = a; else _inner = a; if (_place) _place(); NSInteger n = lround(a / self.slot); if (n != _tick) { _tick = n; NCBump(UIImpactFeedbackStyleSoft); } }
- (void)rest { [_link invalidate]; _link = nil; if (!_ring) return; CGFloat s = self.slot; if (_ring == 1) _outer = round(_outer / s) * s; else _inner = round(_inner / s) * s; if (_place) _place(); }
- (void)turn:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:self], t = [g translationInView:self]; CGFloat a = atan2(p.y - 207, p.x - 207), d = remainder(a - _last, 2 * M_PI); _last = a;
    if (g.state == UIGestureRecognizerStateBegan) { [_link invalidate]; _link = nil; CGFloat r = hypot(p.x - t.x - 207, p.y - t.y - 207); _ring = r > 151 ? 1 : 2; _tick = lround(self.now / self.slot); return; } if (g.state == UIGestureRecognizerStateChanged) { [self to:self.now + d]; return; } if (g.state != UIGestureRecognizerStateEnded && g.state != UIGestureRecognizerStateCancelled) return;
    // Where a free spin would stop, moved to the nearest whole switch: the ring glides straight there.
    CGPoint v = [g velocityInView:self]; CGFloat x = p.x - 207, y = p.y - 207; _speed = MAX(-9, MIN(9, (x * v.y - y * v.x) / MAX(3000, x * x + y * y))); _goal = round((self.now + _speed * .42) / self.slot) * self.slot;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(coast:)]; if (@available(iOS 15.0, *)) _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120); [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)coast:(CADisplayLink *)l {      // a critically damped spring keeps the finger's speed and never overshoots
    CGFloat dt = MIN(.034, l.targetTimestamp - l.timestamp), w = 4.6, x = self.now - _goal, c = _speed + w * x, e = exp(-w * dt); CGFloat next = (x + c * dt) * e; _speed = (_speed - w * c * dt) * e; [self to:_goal + next]; if ((fabs(next) < .0008 && fabs(_speed) < .02) || !self.window) { [self to:_goal]; [_link invalidate]; _link = nil; }
}
@end

@implementation NCHalo { UILabel *_net, *_down, *_up, *_battery, *_temp, *_load, *_title, *_artist, *_sun, *_vol, *_hubName, *_hubState; UIView *_cell; UIImageView *_art; NCDial *_dial; NSMutableArray<NCButton *> *_out, *_in, *_sims, *_focus; UIView *_simRow, *_focusRow; NSUInteger _simCount, _extraCount; NSArray *_focusShown; NCButton *_play; NCSlide *_bright, *_loud; NCSwitch *_last; }
- (UIFont *)font:(CGFloat)size bold:(BOOL)bold { return [UIFont fontWithName:bold ? @"AvenirNext-Bold" : @"AvenirNext-DemiBold" size:size] ?: [super font:size bold:bold]; }
- (void)paint:(CGContextRef)c size:(CGSize)s {
    [NCHex(0x04222b, 1) setFill]; CGContextFillRect(c, (CGRect){ CGPointZero, s }); CGFloat w = s.width, h = s.height, k = w / 430;
    NCBlob(c, 0, h * .26, 320 * k, 260 * k, 0x2f7a3e, 1, .74); NCBlob(c, w, h * .06, 380 * k, 260 * k, 0x1f5fa8, 1, .74); NCBlob(c, w / 2, h * .74, 330 * k, 330 * k, 0x14907f, 1, .78);
}
- (void)build {
    __weak NCHalo *me = self; _out = [NSMutableArray array]; _in = [NSMutableArray array]; _sims = [NSMutableArray array]; _focus = [NSMutableArray array]; NCPlate glass = { .radius = 30, .fill = { 3, { 0xffffff, 0xffffff, 0xffffff }, { .26, .07, .14 }, { 0, .46, 1 } }, .topLine = .65, .rim = .12, .glow = 0, .glowA = .25, .glowY = 10, .glowB = 20 };
    [self plate:glass at:CGRectMake(16, 60, 194, 100) in:self]; [self plate:glass at:CGRectMake(220, 60, 194, 100) in:self]; [self plate:glass at:CGRectMake(16, 228, 398, 86) in:self];
    _net = [self text:@"" size:14 bold:YES at:CGRectMake(32, 72, 162, 20) align:NSTextAlignmentLeft in:self]; _down = [self text:@"" size:34 bold:YES at:CGRectMake(32, 96, 82, 42) align:NSTextAlignmentLeft in:self]; [self text:@"Mb/s down" size:12 bold:NO at:CGRectMake(116, 100, 84, 17) align:NSTextAlignmentLeft in:self]; _up = [self text:@"" size:12 bold:NO at:CGRectMake(116, 117, 84, 17) align:NSTextAlignmentLeft in:self];
    _battery = [self text:@"" size:14 bold:YES at:CGRectMake(236, 72, 110, 20) align:NSTextAlignmentLeft in:self]; _temp = [self text:@"" size:14 bold:YES at:CGRectMake(346, 72, 52, 20) align:NSTextAlignmentRight in:self]; [self plate:(NCPlate){ .radius = 11, .fill = { 2, { 0, 0 }, { .45, .38 }, { 0, 1 } }, .sink = .5 } at:CGRectMake(236, 98, 162, 22) in:self];
    _cell = [[UIView alloc] initWithFrame:CGRectMake(239, 101, 156, 16)]; _cell.clipsToBounds = YES; _cell.layer.cornerRadius = 8; [self addSubview:_cell]; [self plate:(NCPlate){ .fill = { 3, { 0xe2ffd0, 0x7be06a, 0x4fc24a }, { 1, 1, 1 }, { 0, .45, 1 } } } at:CGRectMake(0, 0, 156, 16) in:_cell]; _load = [self text:@"" size:12 bold:NO at:CGRectMake(236, 129, 166, 18) align:NSTextAlignmentLeft in:self];
    NCPlate well = { .radius = 24, .fill = { 2, { 0, 0 }, { .38, .3 }, { 0, 1 } }, .sink = .4 }; [self plate:well at:CGRectMake(16, 170, 194, 48) in:self]; [self plate:well at:CGRectMake(220, 170, 194, 48) in:self]; _simRow = [[UIView alloc] initWithFrame:CGRectMake(20, 174, 186, 40)]; _focusRow = [[UIView alloc] initWithFrame:CGRectMake(224, 174, 186, 40)]; [self addSubview:_simRow]; [self addSubview:_focusRow];
    _art = [[UIImageView alloc] initWithFrame:CGRectMake(30, 242, 58, 58)]; _art.layer.cornerRadius = 18; _art.layer.cornerCurve = kCACornerCurveContinuous; _art.clipsToBounds = YES; _art.backgroundColor = NCHex(0x02161c, 1); _art.tintColor = NCHex(0x6ff0d2, 1); [self addSubview:_art];
    _title = [self text:@"" size:17 bold:YES at:CGRectMake(101, 248, 196, 24) align:NSTextAlignmentLeft in:self]; _artist = [self text:@"" size:14 bold:NO at:CGRectMake(101, 272, 196, 20) align:NSTextAlignmentLeft in:self]; [self plain:@"backward.fill" size:20 color:UIColor.whiteColor at:CGRectMake(304, 246, 50, 50) in:self tap:^{ [me.sys media:5]; }]; [self plain:@"forward.fill" size:20 color:UIColor.whiteColor at:CGRectMake(356, 246, 50, 50) in:self tap:^{ [me.sys media:4]; }];
    for (int i = 0; i < 2; i++) { NCButton *b = [[NCButton alloc] initWithFrame:CGRectMake(i ? 386 : 24, 455, 20, 20)]; b.userInteractionEnabled = NO; [b icon:i ? @"vol" : @"sun" size:20 at:CGPointMake(10, 10)]; [b tint:NCHex(i ? 0x7fe9ff : 0xffd257, 1)]; [self addSubview:b]; } _sun = [self text:@"" size:14 bold:YES at:CGRectMake(51, 455, 60, 20) align:NSTextAlignmentLeft in:self]; _vol = [self text:@"" size:14 bold:YES at:CGRectMake(319, 455, 60, 20) align:NSTextAlignmentRight in:self];
    _dial = [[NCDial alloc] initWithFrame:CGRectMake(8, 492, 414, 414)]; [self addSubview:_dial]; UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(414, 414)]; UIImageView *disc = [[UIImageView alloc] initWithFrame:_dial.bounds]; [_dial addSubview:disc];
    disc.image = [r imageWithActions:^(UIGraphicsImageRendererContext *x) {
        CGContextRef c = x.CGContext; void (^ring)(CGFloat, CGFloat, UIColor *) = ^(CGFloat a, CGFloat b, UIColor *f) { UIBezierPath *p = [UIBezierPath bezierPathWithArcCenter:CGPointMake(207, 207) radius:b startAngle:0 endAngle:2 * M_PI clockwise:YES]; [p appendPath:[UIBezierPath bezierPathWithArcCenter:CGPointMake(207, 207) radius:a startAngle:0 endAngle:2 * M_PI clockwise:YES]]; p.usesEvenOddFillRule = YES; [f setFill]; [p fill]; };
        ring(152, 205, NCHex(0x02181e, .62)); ring(98, 150, NCHex(0x03282e, .52)); CGContextSaveGState(c); [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(2, 2, 410, 410)] addClip]; NCBlob(c, 90, 60, 190, 120, 0xffffff, .22, 1); NCBlob(c, 330, 380, 170, 90, 0xffffff, .1, 1); CGContextRestoreGState(c); for (NSNumber *q in @[@205, @151, @97.5]) ring(q.doubleValue - .7, q.doubleValue + .7, NCHex(0xffffff, .55));
    }];
    [self refill]; _dial.place = ^{ [me place]; }; _bright = [self half:YES]; _bright.longer = ^{ [me lightFromBright]; }; _bright.moved = ^(float v) { me.sys.brightness = v; [me hub:@"Brightness" state:NCWhole(v)]; }; _loud = [self half:NO]; _loud.longer = ^{ [me soundFromLoud]; }; _loud.moved = ^(float v) { me.sys.volume = v; [me hub:@"Volume" state:NCWhole(v)]; };
    _play = [self plain:@"play.fill" size:27 color:NCHex(0x03232b, 1) at:CGRectMake(141, 141, 132, 132) in:_dial tap:^{ [me.sys media:2]; }]; [_play viewWithTag:7].center = CGPointMake(66, 42); NCPut(_play.plate, (NCPlate){ .radius = 66, .fill = { 4, { 0xd9fff4, 0x86ecd3, 0x5bd6ba, 0xa5f5e0 }, { 1, 1, 1, 1 }, { 0, .5, .78, 1 } }, .gloss = 1, .glossW = .6, .glossH = .32, .glossY = .13, .topLine = 1, .glow = 0, .glowA = .4, .glowY = 10, .glowB = 20 }, _play.bounds);
    _hubName = [self text:@"" size:16 bold:YES at:CGRectMake(12, 64, 108, 21) align:NSTextAlignmentCenter in:_play]; _hubState = [self text:@"" size:13 bold:NO at:CGRectMake(12, 85, 108, 18) align:NSTextAlignmentCenter in:_play]; _hubName.textColor = _hubState.textColor = NCHex(0x03232b, 1);
}
- (void)fill {
    for (NCButton *b in [_out arrayByAddingObjectsFromArray:_in]) { [self.buttons removeObject:b]; [b removeFromSuperview]; } [_out removeAllObjects]; [_in removeAllObjects]; _extraCount = self.sys.extras.count; NSArray *more = [self keep:self.sys.extras], *a = [self keep:[NCSwitch named:@"wifi bt cell hot drop plane vpn loc mirror rec shot text scan music ai yt home close spring"]], *z = [self keep:[NCSwitch named:@"torch cam timer calc mag rot bell dark night tone low safe"]];
    NSUInteger first = MIN(more.count, a.count < 22 ? 22 - a.count : 0), second = MIN(more.count - first, z.count < 14 ? 14 - z.count : 0); a = [a arrayByAddingObjectsFromArray:[more subarrayWithRange:NSMakeRange(0, first)]]; z = [z arrayByAddingObjectsFromArray:[more subarrayWithRange:NSMakeRange(first, second)]];      // the phone's own modules take the free places
    __weak NCHalo *me = self;
    for (int ring = 0; ring < 2; ring++) { NSArray *all = ring ? z : a; for (NSUInteger i = 0; i < all.count; i++) {
        CGFloat h = ring ? 45 + 145.0 * i / all.count : 75 + 140.0 * i / all.count; NCSwitch *w = all[i]; uint32_t c1 = NCRGB(NCSpectrum(h, .95, .82, 1)), c2 = NCRGB(NCSpectrum(h, .82, .58, 1)), c3 = NCRGB(NCSpectrum(h, .9, .7, 1)), d1 = NCRGB(NCSpectrum(h, .45, .42, 1)), d2 = NCRGB(NCSpectrum(h, .6, .18, 1)), d3 = NCRGB(NCSpectrum(h, .5, .32, 1));
        NCButton *b = [self add:w at:CGRectMake(0, 0, 46, 46) in:_dial dress:^(NCButton *y, BOOL on) { NCPut(y.plate, on ? (NCPlate){ .radius = 23, .fill = { 3, { c1, c2, c3 }, { 1, 1, 1 }, { 0, .6, 1 } }, .gloss = .95, .glossW = .62, .glossH = .34, .glossY = .14, .topLine = 1, .glow = c2, .glowA = .7, .glowY = 0, .glowB = 14 } : (NCPlate){ .radius = 23, .fill = { 3, { d1, d2, d3 }, { .75, .8, .75 }, { 0, .6, 1 } }, .gloss = .4, .glossW = .62, .glossH = .32, .glossY = .12, .topLine = .5, .glow = 0, .glowA = .3, .glowY = 3, .glowB = 7 }, y.bounds); [y tint:NCHex(on ? 0x03181d : 0xffffff, 1)]; }];
        b.loose = YES; b.corner = CGPointMake(-1, -1); [b icon:w.key size:24 at:CGPointMake(23, 23)]; b.tap = ^{ NCHalo *f = me; f->_last = w; [f.sys tap:w]; [f showLast]; }; [ring ? _in : _out addObject:b];
    } }
    _dial.outerCount = _out.count; _dial.innerCount = _in.count; [self place]; if (_play) [_dial bringSubviewToFront:_play];
}
- (void)place:(UIView *)v open:(CGFloat)p { if (v != _dial) { [super place:v open:p]; return; } v.transform = p == 1 ? CGAffineTransformIdentity : CGAffineTransformRotate(CGAffineTransformScale(CGAffineTransformMakeTranslation(0, (1 - p) * 110), .72 + .28 * p, .72 + .28 * p), (p - 1) * .9); }      // the dial rolls up from below
- (void)place { for (int ring = 0; ring < 2; ring++) { NSArray<NCButton *> *all = ring ? _in : _out; CGFloat r = ring ? 124 : 178.5, turn = ring ? _dial.inner : _dial.outer; for (NSUInteger i = 0; i < all.count; i++) { CGFloat a = -M_PI_2 + turn + i * 2 * M_PI / all.count; all[i].center = CGPointMake(207 + r * cos(a), 207 + r * sin(a)); } } }
- (NCSlide *)half:(BOOL)left {      // the arcs around the middle: left is brightness, right is volume
    NCSlide *s = [[NCSlide alloc] initWithFrame:CGRectMake(left ? 112 : 207, 112, 95, 190)]; s.travel = 170; s.swell = 1.1; s.pivot = CGPointMake(left ? 1 : 0, .5); [_dial addSubview:s]; CGPoint c = CGPointMake(left ? 95 : 0, 95); CGFloat from = left ? .555 * M_PI : .445 * M_PI, to = left ? 1.445 * M_PI : -.445 * M_PI; CGPathRef p = [UIBezierPath bezierPathWithArcCenter:c radius:81 startAngle:from endAngle:to clockwise:left].CGPath; CAShapeLayer *lit = nil;
    for (int i = 0; i < 2; i++) { CAShapeLayer *l = [CAShapeLayer layer]; l.path = p; l.fillColor = nil; l.lineWidth = 17; l.lineCap = kCALineCapRound; l.strokeColor = (i ? NCHex(left ? 0xffd257 : 0x7fe9ff, 1) : NCHex(0, .45)).CGColor; l.actions = @{ @"strokeEnd": NSNull.null }; [s.layer addSublayer:l]; lit = l; } CAShapeLayer *shine = [CAShapeLayer layer]; shine.path = [UIBezierPath bezierPathWithArcCenter:c radius:85 startAngle:from endAngle:to clockwise:left].CGPath; shine.fillColor = nil; shine.lineWidth = 2.5; shine.lineCap = kCALineCapRound; shine.strokeColor = NCHex(0xffffff, .3).CGColor; [s.layer addSublayer:shine];
    UILabel *l = left ? _sun : _vol; s.show = ^(float v) { lit.strokeEnd = MAX(.004, v); l.text = NCWhole(v); }; __weak CAShapeLayer *thick = lit; s.past = ^(CGFloat over) { thick.lineWidth = 17 + fabs(NCStretch(over, 7)); }; return s;
}
- (void)setEditing:(BOOL)e { [super setEditing:e]; [UIView animateWithDuration:.28 animations:^{ self->_play.alpha = self->_bright.alpha = self->_loud.alpha = e ? .34 : 1; }]; }
- (void)hub:(NSString *)name state:(NSString *)state { _hubName.text = name; _hubState.text = state; }
- (void)showLast { if (!_last) { _last = _out.firstObject.item; } NSNumber *on = [self.sys state:_last]; [self hub:_last.name state:on ? on.boolValue ? @"On" : @"Off" : @"Tap"]; }
- (NCButton *)part:(NSString *)name at:(CGRect)r in:(UIView *)v tap:(void (^)(void))tap { NCButton *b = [[NCButton alloc] initWithFrame:r]; b.tap = tap; b.accessibilityLabel = name; [v addSubview:b]; b.name = [self text:name size:14 bold:YES at:CGRectInset(b.bounds, 5, 0) align:NSTextAlignmentCenter in:b]; return b; }
- (void)light:(NCButton *)b on:(BOOL)on { b.name.textColor = NCHex(on ? 0x03232b : 0xffffff, 1); if (on) NCPut(b.plate, (NCPlate){ .radius = 20, .fill = { 2, { 0xd9fff4, 0x74e3c8 }, { 1, 1 }, { 0, 1 } }, .gloss = .9, .glossW = .6, .glossH = .4, .glossY = .1, .topLine = 1, .glow = 0, .glowA = .35, .glowY = 3, .glowB = 8 }, b.bounds); else b.plate.image = nil; }
- (void)soundFromLoud { if (self.openSound) self.openSound(_loud); }
- (void)lightFromBright { if (self.openLight) self.openLight(_bright); }
- (void)refresh {
    [super refresh]; __weak NCHalo *me = self; NCSystem *y = self.sys; _bright.value = y.brightness; _loud.value = y.volume; _net.text = [y detail:@"net"]; if (_extraCount != y.extras.count) { [self refill]; [super refresh]; } [self showLast];
    if (_simCount != y.sims.count) { _simCount = y.sims.count; for (UIView *v in _simRow.subviews) [v removeFromSuperview]; [_sims removeAllObjects]; CGFloat w = 186.0 / _simCount; for (NSUInteger i = 0; i < _simCount; i++) { NCButton *b = [self part:@"SIM" at:CGRectMake(w * i, 0, w, 40) in:_simRow tap:^{ [me.sys pickSim:i]; }]; b.more = ^{ [me.sys hold:[NCSwitch named:@"cell"].firstObject]; }; [_sims addObject:b]; } }
    for (NSUInteger i = 0; i < _sims.count; i++) { BOOL on = y.sims[i].data; _sims[i].name.text = _sims[i].accessibilityLabel = y.sims[i].brief; [self light:_sims[i] on:on]; }
    if (![_focusShown isEqual:y.focusNames]) { _focusShown = y.focusNames; for (UIView *v in _focusRow.subviews) [v removeFromSuperview]; [_focus removeAllObjects]; NSUInteger n = MIN(3, _focusShown.count); CGFloat w = 186.0 / n; for (NSUInteger i = 0; i < n; i++) [_focus addObject:[self part:_focusShown[i] at:CGRectMake(w * i, 0, w, 40) in:_focusRow tap:^{ [me.sys pickFocus:i]; }]]; } for (NSUInteger i = 0; i < _focus.count; i++) [self light:_focus[i] on:(NSInteger)i == y.focus];
}
- (void)tick { NCStats s = self.sys.stats; _down.text = NCSpeed(s.down); _up.text = [NCSpeed(s.up) stringByAppendingString:@" up"]; _battery.text = [@"Battery " stringByAppendingString:NCWhole(s.battery)]; _temp.text = isnan(s.temp) ? @"" : [NSString stringWithFormat:@"%.0f°", s.temp]; _cell.frame = CGRectMake(239, 101, 156 * (isnan(s.battery) ? 0 : MIN(1, s.battery)), 16); _load.text = [NSString stringWithFormat:@"CPU %@, RAM %.1f GB", NCWhole(s.cpu), isnan(s.ramUsed) ? 0 : s.ramUsed / 1073741824]; }
- (void)song { NCSystem *y = self.sys; _title.text = y.title; _artist.text = y.artist; _art.image = y.art ?: [UIImage systemImageNamed:@"waveform" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:27 weight:UIImageSymbolWeightBold]]; _art.contentMode = y.art ? UIViewContentModeScaleAspectFill : UIViewContentModeCenter; ((UIImageView *)[_play viewWithTag:7]).image = NCPlayIcon(y.playing, 27); }
@end
