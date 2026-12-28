// Gel and Cockpit. Everything is laid out on a 430 x 932 page.
#import "NC.h"

NCPlate NCGelPlate(NSString *hue, BOOL on, BOOL flat, CGFloat radius, BOOL day) {
    NCHue h = NCHueNamed(hue);
    if (!on && day) return (NCPlate){ .radius = radius, .fill = { 4, { 0xffffff, 0xdde4ed, 0xcfd8e4, 0xedf1f6 }, { 1, 1, 1, 1 }, { 0, .52, .78, 1 } }, .gloss = 1, .glossW = .62, .glossH = .32, .glossY = .12, .topLine = 1, .edge = 0x1e2d4b, .edgeA = .1, .glow = 0x283c64, .glowA = .22, .glowY = 5, .glowB = 11 };
    if (!on) return (NCPlate){ .radius = radius, .fill = { 3, { 0xffffff, 0xffffff, 0xffffff }, { .2, .07, .14 }, { 0, .5, 1 } }, .gloss = .36, .glossW = .62, .glossH = .32, .glossY = .12, .topLine = .5, .rim = .12, .glow = 0, .glowA = .2, .glowY = 4, .glowB = 10 };
    if (flat) return (NCPlate){ .radius = radius, .fill = { 3, { h.main, h.deep, h.main }, { 1, 1, 1 }, { 0, .7, 1 } }, .band = YES, .topLine = .85, .lift = .22, .glow = h.glow, .glowA = .5, .glowY = 6, .glowB = 16 };
    return (NCPlate){ .radius = radius, .fill = { 4, { h.light, h.main, h.deep, h.main }, { 1, 1, 1, 1 }, { 0, .46, .78, 1 } }, .gloss = .8, .glossW = .62, .glossH = .34, .glossY = .14, .topLine = .85, .lift = .22, .glow = h.glow, .glowA = .5, .glowY = 6, .glowB = 16 };
}
static NSString *NCPercent(double v) { return isnan(v) ? @"–" : [NSString stringWithFormat:@"%.0f%%", v * 100]; }

#pragma mark - Gel

@implementation NCGel { NSMutableArray<NCButton *> *_sims, *_focus; UILabel *_battery, *_title, *_artist; UIView *_cell, *_gone; UIImageView *_art; NCButton *_play, *_wifi, *_bt; NCSlide *_bright, *_loud; UIView *_simRow; UIScrollView *_grid; NSUInteger _simCount, _extraCount; NSArray *_focusShown; UIView *_focusRow; BOOL _day; }
- (BOOL)light { return _day; }
- (UIColor *)ink { return _day ? NCHex(0x15171d, 1) : UIColor.whiteColor; }
- (UIColor *)ink:(BOOL)on { return on ? UIColor.whiteColor : self.ink; }
- (void)paint:(CGContextRef)c size:(CGSize)s {
    if (_day) { NCSweep(c, (CGRect){ CGPointZero, s }, (NCRamp){ 3, { 0xffffff, 0xf3f5f9, 0xffffff }, { 1, 1, 1 }, { 0, .46, 1 } }); return; }
    [NCHex(0x10142b, 1) setFill]; CGContextFillRect(c, (CGRect){ CGPointZero, s }); CGFloat w = s.width, h = s.height, k = w / 430;
    NCBlob(c, w * .9, h * .04, 420 * k, 300 * k, 0x1f6f8f, 1, .7); NCBlob(c, 0, h * .42, 420 * k, 380 * k, 0x5a2a78, 1, .72); NCBlob(c, w, h * .88, 460 * k, 360 * k, 0x8a3350, 1, .7);
}
- (void)build {
    _day = NCIsDay(); BOOL day = _day; __weak NCGel *me = self; _sims = [NSMutableArray array]; _focus = [NSMutableArray array]; _simRow = [[UIView alloc] initWithFrame:CGRectMake(16, 58, 298, 46)]; [self addSubview:_simRow];
    [self plate:NCGelPlate(nil, NO, NO, 23, day) at:CGRectMake(322, 58, 92, 46) in:self]; UIView *shell = [[UIView alloc] initWithFrame:CGRectMake(334, 74.5, 26, 13)]; shell.layer.cornerRadius = 4; shell.layer.borderWidth = 1.5; shell.layer.borderColor = [self.ink colorWithAlphaComponent:.65].CGColor; [self addSubview:shell];
    _cell = [[UIView alloc] initWithFrame:CGRectMake(3, 3, 20, 7)]; _cell.backgroundColor = NCHex(0x6ff0a0, 1); _cell.layer.cornerRadius = 2; [shell addSubview:_cell]; _battery = [self text:@"" size:15 bold:YES at:CGRectMake(364, 58, 44, 46) align:NSTextAlignmentLeft in:self];
    [self plate:day ? (NCPlate){ .radius = 34, .fill = { 3, { 0xffffff, 0xeef1f6, 0xf8fafc }, { 1, 1, 1 }, { 0, .45, 1 } }, .topLine = 1, .edge = 0x1e2d4b, .edgeA = .1, .glow = 0x283c64, .glowA = .17, .glowY = 12, .glowB = 24 } : (NCPlate){ .radius = 34, .fill = { 3, { 0xffffff, 0xffffff, 0xffffff }, { .2, .06, .1 }, { 0, .4, 1 } }, .topLine = .55, .rim = .12, .glow = 0, .glowA = .28, .glowY = 14, .glowB = 26 } at:CGRectMake(16, 114, 398, 161) in:self];
    int i = 0; for (NCSwitch *w in [NCSwitch named:@"wifi bt"]) {
        NCButton *b = [self add:w at:CGRectMake(27 + 192.5 * i, 125, 183.5, 64) in:self dress:^(NCButton *x, BOOL on) { NCPut(x.plate, NCGelPlate(x.item.hue, on, YES, 26, day), x.bounds); UIColor *c = [me ink:on]; [x tint:c]; x.name.textColor = x.sub.textColor = c; }];
        [b icon:w.key size:28 at:CGPointMake(28, 32)]; b.name = [self text:w.name size:15 bold:YES at:CGRectMake(53, 13, 122, 19) align:NSTextAlignmentLeft in:b]; b.sub = [self text:@"" size:12 bold:NO at:CGRectMake(53, 32, 122, 17) align:NSTextAlignmentLeft in:b]; if (i++) _bt = b; else _wifi = b;
    }
    i = 0; for (NCSwitch *w in [NCSwitch named:@"plane cell hot drop"]) {
        NCButton *b = [self add:w at:CGRectMake(27 + 96.25 * i++, 198, 87.25, 66) in:self dress:^(NCButton *x, BOOL on) { NCPut(x.plate, NCGelPlate(x.item.hue, on, NO, 26, day), x.bounds); UIColor *c = [me ink:on]; [x tint:c]; x.name.textColor = c; }];
        [b icon:w.key size:26 at:CGPointMake(43.6, 25)]; b.name = [self text:w.name size:11 bold:YES at:CGRectMake(4, 42, 79.25, 15) align:NSTextAlignmentCenter in:b];
    }
    UIView *media = [[UIView alloc] initWithFrame:CGRectMake(16, 285, 226, 166)]; [self addSubview:media]; [self plate:(NCPlate){ .radius = 34, .fill = { 3, { day ? 0xf0558a : 0xff7ea6, day ? 0xd02a66 : 0xd92f6c, day ? 0xb01c5b : 0xb81f62 }, { 1, 1, 1 }, { 0, .55, 1 } }, .gloss = .6, .glossW = .66, .glossH = day ? .2 : .36, .glossY = 0, .topLine = .8, .lift = .3, .glow = 0xbe1e5f, .glowA = .4, .glowY = 12, .glowB = 24 } at:media.bounds in:media];
    _art = [[UIImageView alloc] initWithFrame:CGRectMake(14, 14, 50, 50)]; _art.layer.cornerRadius = 15; _art.layer.cornerCurve = kCACornerCurveContinuous; _art.clipsToBounds = YES; _art.backgroundColor = NCHex(0x5c0f35, 1); _art.tintColor = NCHex(0xff9fbe, 1); [media addSubview:_art];
    _title = [self text:@"" size:15 bold:YES at:CGRectMake(75, 19, 139, 20) align:NSTextAlignmentLeft in:media]; _artist = [self text:@"" size:12 bold:NO at:CGRectMake(75, 40, 139, 16) align:NSTextAlignmentLeft in:media]; _title.textColor = _artist.textColor = UIColor.whiteColor;
    UIView *track = [[UIView alloc] initWithFrame:CGRectMake(14, 84, 198, 6)]; track.backgroundColor = NCHex(0x460023, .45); track.layer.cornerRadius = 3; [media addSubview:track]; _gone = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 6)]; _gone.backgroundColor = UIColor.whiteColor; _gone.layer.cornerRadius = 3; [track addSubview:_gone];
    [self plain:@"backward.fill" size:20 color:UIColor.whiteColor at:CGRectMake(20, 104, 50, 50) in:media tap:^{ [me.sys media:5]; }]; [self plain:@"forward.fill" size:20 color:UIColor.whiteColor at:CGRectMake(156, 104, 50, 50) in:media tap:^{ [me.sys media:4]; }];
    _play = [self plain:@"play.fill" size:20 color:NCHex(0xb81f62, 1) at:CGRectMake(88, 104, 50, 50) in:media tap:^{ [me.sys media:2]; }]; NCPut(_play.plate, (NCPlate){ .radius = 25, .fill = { 2, { 0xffffff, 0xffd3e2 }, { 1, 1 }, { 0, 1 } }, .glow = 0x5a002d, .glowA = .4, .glowY = 4, .glowB = 10 }, _play.bounds);
    _bright = [self tube:CGRectMake(252, 285, 76, 166) icon:@"sun" ink:0x3d2300 fill:(NCRamp){ 3, { 0xffe9a8, 0xffc33d, 0xffb21f }, { 1, 1, 1 }, { 0, .6, 1 } }]; _bright.longer = ^{ [me lightFromBright]; }; _bright.moved = ^(float v) { me.sys.brightness = v; };
    _loud = [self tube:CGRectMake(338, 285, 76, 166) icon:@"vol" ink:0x00303a fill:(NCRamp){ 3, { 0xb6f7ff, 0x45d6ea, 0x2cc3da }, { 1, 1, 1 }, { 0, .6, 1 } }]; _loud.longer = ^{ [me soundFromLoud]; }; _loud.moved = ^(float v) { me.sys.volume = v; };
    [self plate:day ? (NCPlate){ .radius = 24, .fill = { 2, { 0x1e2d4b, 0x1e2d4b }, { .13, .09 }, { 0, 1 } }, .sink = .14 } : (NCPlate){ .radius = 24, .fill = { 2, { 0, 0 }, { .32, .26 }, { 0, 1 } }, .sink = .4 } at:CGRectMake(16, 461, 398, 48) in:self]; _focusRow = [[UIView alloc] initWithFrame:CGRectMake(20, 465, 390, 40)]; [self addSubview:_focusRow];
    _grid = [[NCGrid alloc] initWithFrame:CGRectMake(0, 511, 430, 421)]; _grid.showsVerticalScrollIndicator = NO; _grid.delaysContentTouches = NO; _grid.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever; [self addSubview:_grid]; [self refill];
}
- (void)fill {      // the round buttons, with the phone's own other modules after them. With 16 or fewer they grow.
    for (UIView *v in _grid.subviews) if ([v isKindOfClass:NCButton.class]) { [self.buttons removeObject:(id)v]; [v removeFromSuperview]; } _extraCount = self.sys.extras.count; NSArray *all = [self keep:[[NCSwitch named:@"rot mirror torch timer low bell rec cam calc home vpn loc dark night tone shot text scan music mag ai yt close safe spring"] arrayByAddingObjectsFromArray:self.sys.extras]];
    __weak NCGel *me = self; BOOL roomy = all.count <= 16, day = _day; int across = roomy ? 4 : 5; CGFloat w = roomy ? 96.5 : 76.4, d = roomy ? 64 : 52, row = roomy ? 97 : 77;
    for (NSUInteger i = 0; i < all.count; i++) {
        NCSwitch *s = all[i]; NCButton *b = [self add:s at:CGRectMake(16 + (w + 4) * (i % across), 8 + row * (i / across), w, d + 20) in:_grid dress:^(NCButton *x, BOOL on) { NCPut(x.plate, NCGelPlate(x.item.hue, on, NO, d / 2, day), CGRectMake((w - d) / 2, 0, d, d)); [x tint:[me ink:on]]; }]; b.loose = YES; b.corner = CGPointMake((w - d) / 2, 0);
        [b icon:s.key size:roomy ? 30 : 25 at:CGPointMake(w / 2, d / 2)]; [self text:s.name size:roomy ? 12.5 : 11 bold:NO at:CGRectMake(0, d + 4, w, roomy ? 16 : 14) align:NSTextAlignmentCenter in:b];
    }
    CGFloat tall = 8 + row * ((all.count + across - 1) / across); BOOL more = tall > 421; _grid.contentSize = CGSizeMake(430, tall + (more ? 34 : 0)); _grid.scrollEnabled = more; if (!more) _grid.contentOffset = CGPointZero;
}
- (NCSlide *)tube:(CGRect)r icon:(NSString *)icon ink:(uint32_t)ink fill:(NCRamp)fill {
    NCSlide *s = [[NCSlide alloc] initWithFrame:r]; s.layer.cornerRadius = 34; s.layer.cornerCurve = kCACornerCurveContinuous; s.clipsToBounds = YES; [self addSubview:s]; [self plate:_day ? (NCPlate){ .fill = { 3, { 0xdfe5ee, 0xf8fafc, 0xe6ebf2 }, { 1, 1, 1 }, { 0, .5, 1 } } } : (NCPlate){ .fill = { 2, { 0xffffff, 0xffffff }, { .1, .14 }, { 0, 1 } } } at:s.bounds in:s]; UIColor *off = self.ink; CGFloat w = r.size.width, h = r.size.height;
    UIImageView *level = [self plate:(NCPlate){ .fill = fill, .topLine = .75 } at:s.bounds in:s]; [self plate:(NCPlate){ .radius = 7.5, .fill = { 3, { 0xffffff, 0xffffff, 0xffffff }, { .6, .08, .22 }, { 0, .6, 1 } } } at:CGRectMake(9, 13, 12, h - 26) in:s]; s.layer.borderWidth = 1; s.layer.borderColor = (_day ? NCHex(0x1e2d4b, .18) : NCHex(0xffffff, .22)).CGColor;
    UILabel *l = [self text:@"" size:14 bold:YES at:CGRectMake(14, 12, w - 20, 19) align:NSTextAlignmentCenter in:s]; NCButton *i = [[NCButton alloc] initWithFrame:CGRectMake(w / 2 - 13, h - 39, 26, 26)]; i.userInteractionEnabled = NO; [i icon:icon size:26 at:CGPointMake(13, 13)]; [s addSubview:i];
    s.show = ^(float v) { level.center = CGPointMake(w / 2, h / 2 + h * (1 - v)); l.text = [NSString stringWithFormat:@"%.0f%%", v * 100]; l.textColor = v > .86 ? NCHex(ink, 1) : off; [i tint:v > .18 ? NCHex(ink, 1) : off]; }; return s;
}
- (void)soundFromLoud { if (self.openSound) self.openSound(_loud); }
- (void)lightFromBright { if (self.openLight) self.openLight(_bright); }
- (void)refresh {
    [super refresh]; __weak NCGel *me = self; NCSystem *y = self.sys; _wifi.sub.text = [y detail:@"wifi"]; _bt.sub.text = [y detail:@"bt"]; _bright.value = y.brightness; _loud.value = y.volume; if (_extraCount != y.extras.count) { [self refill]; [super refresh]; }
    if (_simCount != y.sims.count) {
        _simCount = y.sims.count; for (UIView *v in _simRow.subviews) [v removeFromSuperview]; [_sims removeAllObjects]; CGFloat w = _simCount > 1 ? 145 : 298;
        for (NSUInteger i = 0; i < _simCount; i++) { NCButton *b = [[NCButton alloc] initWithFrame:CGRectMake(153 * i, 0, w, 46)]; b.tap = ^{ [me.sys pickSim:i]; }; [_simRow addSubview:b]; b.name = [self text:@"" size:13 bold:YES at:CGRectMake(41, 7, w - 50, 17) align:NSTextAlignmentLeft in:b]; b.sub = [self text:@"" size:11 bold:NO at:CGRectMake(41, 23, w - 50, 15) align:NSTextAlignmentLeft in:b]; for (int k = 0; k < 4; k++) { UIView *v = [[UIView alloc] initWithFrame:CGRectMake(14 + 4.8 * k, 27 - 3 * k, 3.4, 5 + 3 * k)]; v.backgroundColor = UIColor.whiteColor; v.layer.cornerRadius = 1; v.tag = 20 + k; v.userInteractionEnabled = NO; [b addSubview:v]; } [_sims addObject:b]; }
    }
    for (NSUInteger i = 0; i < _sims.count && i < y.sims.count; i++) { NCSim *s = y.sims[i]; NCButton *b = _sims[i]; b.name.text = s.name; b.sub.text = s.detail; b.accessibilityLabel = s.name; UIColor *c = [self ink:s.data]; b.name.textColor = b.sub.textColor = c; for (int k = 0; k < 4; k++) { UIView *v = [b viewWithTag:20 + k]; v.backgroundColor = c; v.alpha = k < s.bars ? 1 : .32; } NCPut(b.plate, NCGelPlate(@"green", s.data, YES, 23, _day), b.bounds); }
    if (![_focusShown isEqual:y.focusNames]) { _focusShown = y.focusNames; for (UIView *v in _focusRow.subviews) [v removeFromSuperview]; [_focus removeAllObjects]; CGFloat w = (390 - 4 * (_focusShown.count - 1)) / _focusShown.count; for (NSUInteger i = 0; i < _focusShown.count; i++) { NCButton *b = [[NCButton alloc] initWithFrame:CGRectMake((w + 4) * i, 0, w, 40)]; b.tap = ^{ [me.sys pickFocus:i]; }; b.accessibilityLabel = _focusShown[i]; [_focusRow addSubview:b]; b.name = [self text:_focusShown[i] size:13 bold:YES at:CGRectMake(6, 0, w - 12, 40) align:NSTextAlignmentCenter in:b]; [_focus addObject:b]; } }
    for (NSUInteger i = 0; i < _focus.count; i++) { _focus[i].name.textColor = [self ink:(NSInteger)i == y.focus]; if ((NSInteger)i == y.focus) NCPut(_focus[i].plate, NCGelPlate(@"violet", YES, YES, 20, _day), _focus[i].bounds); else _focus[i].plate.image = nil; }
}
- (void)tick { NCStats s = self.sys.stats; _battery.text = NCPercent(s.battery); _cell.frame = CGRectMake(3, 3, 20 * (isnan(s.battery) ? 0 : s.battery), 7); _cell.backgroundColor = NCHex(s.battery < .2 && !s.charging ? (_day ? 0xd8402c : 0xff6a55) : (_day ? 0x13984f : 0x6ff0a0), 1); }
- (void)song { NCSystem *y = self.sys; _title.text = y.title; _artist.text = y.artist; _gone.frame = CGRectMake(0, 0, 198 * y.progress, 6); _art.image = y.art ?: [UIImage systemImageNamed:@"music.note" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightBold]]; _art.contentMode = y.art ? UIViewContentModeScaleAspectFill : UIViewContentModeCenter; ((UIImageView *)[_play viewWithTag:7]).image = [UIImage systemImageNamed:y.playing ? @"pause.fill" : @"play.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightBold]]; }
@end

#pragma mark - Cockpit

enum { Amber = 0xffab2e, Ice = 0x5fd4ff, Lime = 0x5df08d, Red = 0xff6a55 };
static uint32_t NCLed(NSString *k) { static NSDictionary *d; if (!d) d = @{ @"wifi": @(Ice), @"bt": @(Ice), @"cell": @(Lime), @"plane": @(Amber), @"hot": @(Lime), @"drop": @(Ice), @"rot": @(Red), @"bell": @(Red), @"moon": @(Ice), @"low": @(Amber), @"vpn": @(Lime), @"loc": @(Ice), @"dark": @(Ice), @"rec": @(Red), @"ai": @(Lime), @"mod": @(Lime), @"mirror": @(Ice), @"music": @(Ice), @"text": @(Ice), @"shot": @(Ice), @"scan": @(Lime) }; return d[k] ? [d[k] unsignedIntValue] : Amber; }
static CAShapeLayer *NCArc(UIView *v, CGFloat r, CGFloat width, UIColor *color, CGFloat from, CGFloat sweep) { CAShapeLayer *l = [CAShapeLayer layer]; l.frame = v.bounds; l.path = [UIBezierPath bezierPathWithArcCenter:CGPointMake(v.bounds.size.width / 2, v.bounds.size.height / 2) radius:r startAngle:from endAngle:from + sweep clockwise:YES].CGPath; l.fillColor = nil; l.strokeColor = color.CGColor; l.lineWidth = width; [v.layer addSublayer:l]; return l; }

@implementation NCCockpit { NSMutableArray<CAShapeLayer *> *_arcs; NSMutableArray<UILabel *> *_values; UILabel *_speed, *_title; NSMutableArray<NCButton *> *_sims; NCButton *_play; NCSlide *_bright, *_loud; UIScrollView *_keys; NSUInteger _simCount, _extraCount; UIView *_simRow; }
- (UIFont *)font:(CGFloat)size bold:(BOOL)bold { return [UIFont fontWithName:bold ? @"AvenirNextCondensed-Bold" : @"AvenirNextCondensed-DemiBold" size:size] ?: [super font:size bold:bold]; }
- (UIColor *)ink { return NCHex(0xf3f5f7, 1); }
- (void)paint:(CGContextRef)c size:(CGSize)s {
    CGRect r = { CGPointZero, s }; NCSweep(c, r, (NCRamp){ 5, { 0x3a4048, 0x15181c, 0x08090b, 0x0d0f12, 0x1c2025 }, { 1, 1, 1, 1, 1 }, { 0, .16, .4, .7, 1 } });
    CGContextSaveGState(c); UIBezierPath *p = [UIBezierPath bezierPath]; [p moveToPoint:CGPointZero]; [p addLineToPoint:CGPointMake(s.width, 0)]; [p addLineToPoint:CGPointMake(s.width, s.height * .2)]; [p addQuadCurveToPoint:CGPointMake(0, s.height * .3) controlPoint:CGPointMake(s.width * .62, s.height * .3)]; [p closePath]; [p addClip]; NCSweep(c, CGRectMake(0, 0, s.width, s.height * .3), (NCRamp){ 2, { 0xffffff, 0xffffff }, { .15, .03 }, { 0, 1 } }); CGContextRestoreGState(c);
}
- (void)gauge:(CGRect)r name:(NSString *)name color:(uint32_t)color size:(CGFloat)size {
    UIView *v = [[UIView alloc] initWithFrame:r]; [self addSubview:v]; CGFloat d = r.size.width, k = d / 120; [self plate:(NCPlate){ .radius = d, .fill = { 2, { 0xc3cad2, 0x4a5057 }, { 1, 1 }, { 0, 1 } }, .glow = 0, .glowA = .6, .glowY = 10, .glowB = 20 } at:CGRectInset(v.bounds, -4, -4) in:v]; [self plate:(NCPlate){ .radius = d, .fill = { 2, { 0x050607, 0x1b1f24 }, { 1, 1 }, { 0, 1 } } } at:CGRectInset(v.bounds, -1, -1) in:v];
    NCArc(v, 50 * k, 7 * k, NCHex(0x2b3037, 1), .75 * M_PI, 1.5 * M_PI); CAShapeLayer *a = NCArc(v, 50 * k, 7 * k, NCHex(color, 1), .75 * M_PI, 1.5 * M_PI); a.strokeEnd = 0; [_arcs addObject:a];
    CGFloat around = 1.5 * M_PI * 42 * k; NCArc(v, 42 * k, 4 * k, NCHex(0x8d96a0, 1), .75 * M_PI, 1.5 * M_PI + .02).lineDashPattern = @[@(.8), @(around / 10 - .8)];
    CAGradientLayer *g = [CAGradientLayer layer]; g.frame = v.bounds; g.colors = @[(id)NCHex(0xffffff, .2).CGColor, (id)NCHex(0xffffff, .04).CGColor]; g.endPoint = CGPointMake(.5, .42); CAShapeLayer *m = [CAShapeLayer layer]; UIBezierPath *p = [UIBezierPath bezierPathWithArcCenter:CGPointMake(d / 2, d / 2) radius:d / 2 - 2 startAngle:-.88 * M_PI endAngle:-.12 * M_PI clockwise:YES]; [p addQuadCurveToPoint:CGPointMake(d * .045, d * .34) controlPoint:CGPointMake(d / 2, d * .5)]; m.path = p.CGPath; g.mask = m; [v.layer addSublayer:g];
    [_values addObject:[self text:@"–" size:size bold:YES at:CGRectMake(d * .16, d / 2 - size * .82, d * .68, size * 1.2) align:NSTextAlignmentCenter in:v]]; UILabel *l = [self text:name size:13 bold:NO at:CGRectMake(0, d / 2 + size * .36, d, 17) align:NSTextAlignmentCenter in:v]; l.textColor = NCHex(0xb9c1ca, 1);
}
static NCPlate NCKey(CGFloat radius) { return (NCPlate){ .radius = radius, .fill = { 6, { 0x59616a, 0x2a2e33, 0x1b1e22, 0x0b0c0e, 0x0f1113, 0x15181b }, { 1, 1, 1, 1, 1, 1 }, { 0, .09, .48, .5, .7, 1 } }, .topLine = .25, .glow = 0, .glowA = .6, .glowY = 3, .glowB = 6 }; }
static void NCLight(NCButton *b, CGRect r, uint32_t color, BOOL on) { UIView *v = [b viewWithTag:31]; if (!v) { v = [[UIView alloc] initWithFrame:r]; v.tag = 31; v.userInteractionEnabled = NO; v.layer.cornerRadius = r.size.height / 2; v.layer.shadowOffset = CGSizeZero; v.layer.shadowRadius = 5; v.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:v.bounds cornerRadius:r.size.height / 2].CGPath; [b addSubview:v]; } v.backgroundColor = NCHex(on ? color : 0x3b4148, 1); v.layer.shadowColor = NCHex(color, 1).CGColor; v.layer.shadowOpacity = on ? 1 : 0; }
- (void)build {
    __weak NCCockpit *me = self; _arcs = [NSMutableArray array]; _values = [NSMutableArray array]; _sims = [NSMutableArray array];
    [self gauge:CGRectMake(18, 83, 112, 112) name:@"CPU" color:Ice size:27]; [self gauge:CGRectMake(144, 68, 142, 142) name:@"Battery" color:Lime size:38]; [self gauge:CGRectMake(300, 83, 112, 112) name:@"Temp" color:Amber size:27];
    [self plate:(NCPlate){ .radius = 12, .fill = { 2, { 0x000000, 0x060708 }, { 1, 1 }, { 0, 1 } }, .rim = .1 } at:CGRectMake(14, 228, 402, 40) in:self]; _speed = [self text:@"" size:17 bold:NO at:CGRectMake(26, 228, 204, 40) align:NSTextAlignmentLeft in:self]; _speed.textColor = NCHex(0xffb63d, 1); _simRow = [[UIView alloc] initWithFrame:CGRectMake(234, 233, 177, 30)]; [self addSubview:_simRow];
    int i = 0; for (NCSwitch *w in [NCSwitch named:@"wifi bt cell plane hot drop"]) {
        CGFloat x = 61.17; NCButton *b = [self add:w at:CGRectMake(14 + 68.17 * i++, 278, x, 126) in:self dress:^(NCButton *y, BOOL on) {
            NCPlate p = on ? (NCPlate){ .radius = 10, .fill = { 4, { 0x17191c, 0x22262a, 0x3a4047, 0x6d7680 }, { 1, 1, 1, 1 }, { 0, .46, .52, 1 } }, .sink = .8 } : (NCPlate){ .radius = 10, .fill = { 4, { 0x7b858f, 0x434a52, 0x202428, 0x0f1113 }, { 1, 1, 1, 1 }, { 0, .46, .52, 1 } }, .topLine = .75 };
            NCPut(y.plate, p, CGRectMake(4, 4, x - 8, 98)); [y tint:NCHex(on ? 0xffffff : 0xdfe4e9, 1)]; NCLight(y, CGRectMake(x / 2 - 12, 84, 24, 6), NCLed(y.item.key), on); }];
        UIImageView *well = [self plate:(NCPlate){ .radius = 14, .fill = { 2, { 0, 0 }, { 1, 1 }, { 0, 1 } }, .rim = .34 } at:CGRectMake(0, 0, x, 106) in:b]; [b sendSubviewToBack:well]; [b icon:w.key size:26 at:CGPointMake(x / 2, 28)]; [self text:w.name size:14 bold:NO at:CGRectMake(-3, 110, x + 6, 17) align:NSTextAlignmentCenter in:b];
    }
    _bright = [self knob:CGRectMake(14, 416, 132, 132) name:@"Brightness" color:Amber]; _bright.longer = ^{ [me lightFromBright]; }; _bright.moved = ^(float v) { me.sys.brightness = v; }; _loud = [self knob:CGRectMake(284, 416, 132, 132) name:@"Volume" color:Ice]; _loud.longer = ^{ [me soundFromLoud]; }; _loud.moved = ^(float v) { me.sys.volume = v; };
    _title = [self text:@"" size:16 bold:YES at:CGRectMake(152, 414, 126, 22) align:NSTextAlignmentCenter in:self]; [self plate:(NCPlate){ .radius = 40, .fill = { 2, { 0xc3cad2, 0x5a626b }, { 1, 1 }, { 0, 1 } }, .glow = 0, .glowA = .6, .glowY = 6, .glowB = 12 } at:CGRectMake(181, 439, 68, 68) in:self];
    _play = [self plain:@"play.fill" size:23 color:NCHex(0x2b1500, 1) at:CGRectMake(186, 444, 58, 58) in:self tap:^{ [me.sys media:2]; }]; NCPut(_play.plate, (NCPlate){ .radius = 29, .fill = { 2, { 0xffc65c, 0xf08a00 }, { 1, 1 }, { 0, 1 } }, .gloss = .85, .glossW = .66, .glossH = .4, .glossY = .14 }, _play.bounds);
    NCButton *back = [self plain:@"backward.fill" size:14 color:UIColor.whiteColor at:CGRectMake(164, 514, 48, 34) in:self tap:^{ [me.sys media:5]; }], *next = [self plain:@"forward.fill" size:14 color:UIColor.whiteColor at:CGRectMake(218, 514, 48, 34) in:self tap:^{ [me.sys media:4]; }]; for (NCButton *b in @[back, next]) NCPut(b.plate, NCKey(9), b.bounds);
    _keys = [[NCGrid alloc] initWithFrame:CGRectMake(0, 550, 430, 382)]; _keys.showsVerticalScrollIndicator = NO; _keys.delaysContentTouches = NO; _keys.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever; [self addSubview:_keys]; [self refill];
}
- (void)fill {      // with 16 or fewer the keys grow
    for (UIView *v in _keys.subviews) if ([v isKindOfClass:NCButton.class]) { [self.buttons removeObject:(id)v]; [v removeFromSuperview]; } _extraCount = self.sys.extras.count; NSArray *all = [self keep:[[NCSwitch named:@"rot bell moon low vpn loc dark night tone torch timer cam mirror rec shot text scan mag music calc home ai close spring"] arrayByAddingObjectsFromArray:self.sys.extras]];
    BOOL roomy = all.count <= 16; int across = roomy ? 4 : 6; CGFloat w = roomy ? 96 : 62, h = roomy ? 86 : 74;
    for (NSUInteger i = 0; i < all.count; i++) {
        NCSwitch *s = all[i]; NCButton *b = [self add:s at:CGRectMake(14 + (w + 6) * (i % across), 10 + (h + 6) * (i / across), w, h) in:_keys dress:^(NCButton *y, BOOL on) { NCPut(y.plate, NCKey(12), y.bounds); [y tint:NCHex(on ? NCLed(y.item.key) : 0xdfe4e9, 1)]; NCLight(y, CGRectMake(w / 2 - (roomy ? 14 : 10), h - 11, roomy ? 28 : 20, 4), NCLed(y.item.key), on); }]; b.loose = YES;
        [b icon:s.key size:roomy ? 28 : 24 at:CGPointMake(w / 2, roomy ? 25 : 21)]; [self text:s.name size:roomy ? 15 : 13 bold:NO at:CGRectMake(2, roomy ? 48 : 40, w - 4, roomy ? 19 : 16) align:NSTextAlignmentCenter in:b];
    }
    CGFloat tall = 10 + (h + 6) * ((all.count + across - 1) / across); BOOL more = tall > 382; _keys.contentSize = CGSizeMake(430, tall + (more ? 30 : 0)); _keys.scrollEnabled = more; if (!more) _keys.contentOffset = CGPointZero;
}
- (NCSlide *)knob:(CGRect)r name:(NSString *)name color:(uint32_t)color {
    NCSlide *s = [[NCSlide alloc] initWithFrame:r]; s.sideways = YES; s.travel = 190; [self addSubview:s]; NSArray *dash = @[@3.4, @(1.5 * M_PI * 61 / 30 - 3.4)]; NCArc(s, 61, 6, NCHex(0x2b3037, 1), .75 * M_PI, 1.5 * M_PI).lineDashPattern = dash; CAShapeLayer *lit = NCArc(s, 61, 6, NCHex(color, 1), .75 * M_PI, 1.5 * M_PI); lit.lineDashPattern = dash; lit.actions = @{ @"strokeEnd": NSNull.null };
    [self plate:(NCPlate){ .radius = 52, .fill = { 2, { 0x8a939d, 0x2a2e33 }, { 1, 1 }, { 0, 1 } }, .glow = 0, .glowA = .7, .glowY = 10, .glowB = 16 } at:CGRectMake(14, 14, 104, 104) in:s]; UIView *grip = [[UIView alloc] initWithFrame:CGRectMake(15, 15, 102, 102)]; [s addSubview:grip]; CAGradientLayer *metal = [CAGradientLayer layer]; metal.type = kCAGradientLayerConic; metal.frame = grip.bounds; metal.startPoint = CGPointMake(.5, .5); metal.endPoint = CGPointMake(.6, 0); metal.cornerRadius = 51; metal.masksToBounds = YES;
    NSMutableArray *c = [NSMutableArray array]; uint32_t tones[] = { 0x5a626b, 0x15181b, 0x3f464d, 0x0e1012, 0x6b747e, 0x15181b, 0x434a52, 0x0e1012, 0x5a626b }; for (int i = 0; i < 9; i++) [c addObject:(id)NCHex(tones[i], 1).CGColor]; metal.colors = c; [grip.layer addSublayer:metal]; UIView *mark = [[UIView alloc] initWithFrame:CGRectMake(48, 1, 6, 11)]; mark.backgroundColor = NCHex(color, 1); mark.layer.cornerRadius = 3; [grip addSubview:mark]; metal.shouldRasterize = YES; metal.rasterizationScale = UIScreen.mainScreen.scale;
    [self plate:(NCPlate){ .radius = 45, .fill = { 3, { 0x16191d, 0x0a0b0d, 0x30363d }, { 1, 1, 1 }, { 0, .45, 1 } }, .gloss = .4, .glossW = .7, .glossH = .4, .glossY = .14 } at:CGRectMake(21, 21, 90, 90) in:s]; UILabel *l = [self text:@"" size:27 bold:YES at:CGRectMake(26, 42, 80, 30) align:NSTextAlignmentCenter in:s], *n = [self text:name size:13 bold:NO at:CGRectMake(26, 71, 80, 17) align:NSTextAlignmentCenter in:s]; n.textColor = NCHex(0xc6cdd5, 1);
    s.show = ^(float v) { lit.strokeEnd = v; grip.transform = CGAffineTransformMakeRotation((v * 1.5 - .75) * M_PI); l.text = [NSString stringWithFormat:@"%.0f", v * 100]; };
    __weak NCSlide *me = s; s.past = ^(CGFloat over) { CGFloat o = NCStretch(over, 30); grip.transform = CGAffineTransformMakeRotation((me.value * 1.5 - .75) * M_PI + o * M_PI / 180 * .5); me.transform = CGAffineTransformMakeScale(1 + fabs(o) / 900, 1 + fabs(o) / 900); }; return s;      // against its stop
}
- (void)soundFromLoud { if (self.openSound) self.openSound(_loud); }
- (void)lightFromBright { if (self.openLight) self.openLight(_bright); }
- (void)refresh {
    [super refresh]; __weak NCCockpit *me = self; NCSystem *y = self.sys; _bright.value = y.brightness; _loud.value = y.volume; if (_extraCount != y.extras.count) { [self refill]; [super refresh]; }
    if (_simCount != y.sims.count) { _simCount = y.sims.count; for (UIView *v in _simRow.subviews) [v removeFromSuperview]; [_sims removeAllObjects]; for (NSUInteger i = 0; i < _simCount; i++) { NCButton *b = [[NCButton alloc] initWithFrame:CGRectMake(90 * i, 0, 87, 30)]; b.tap = ^{ [me.sys pickSim:i]; }; b.accessibilityLabel = [NSString stringWithFormat:@"SIM %lu", (unsigned long)i + 1]; [_simRow addSubview:b]; b.name = [self text:b.accessibilityLabel size:14 bold:YES at:b.bounds align:NSTextAlignmentCenter in:b]; [_sims addObject:b]; } }
    for (NSUInteger i = 0; i < _sims.count; i++) { BOOL on = y.sims[i].data; _sims[i].name.text = y.sims[i].brief; _sims[i].name.frame = CGRectInset(_sims[i].bounds, 5, 0); _sims[i].name.textColor = NCHex(on ? 0x2b1500 : 0xd5dbe1, 1); NCPut(_sims[i].plate, on ? (NCPlate){ .radius = 8, .fill = { 3, { 0xffd98d, 0xffab2e, 0xf59300 }, { 1, 1, 1 }, { 0, .5, 1 } }, .topLine = .6 } : NCKey(8), _sims[i].bounds); }
}
- (void)arrive {      // the needles sweep up from zero
    [super arrive]; for (CAShapeLayer *a in _arcs) { CABasicAnimation *s = [CABasicAnimation animationWithKeyPath:@"strokeEnd"]; s.fromValue = @0; s.duration = .7; s.beginTime = CACurrentMediaTime() + .08; s.fillMode = kCAFillModeBackwards; s.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.2 :.9 :.25 :1]; [a addAnimation:s forKey:@"sweep"]; }
}
- (void)tick { NCStats s = self.sys.stats; double part[3] = { s.cpu, s.battery, (s.temp - 15) / 35 }; for (int i = 0; i < 3; i++) _arcs[i].strokeEnd = isnan(part[i]) ? 0 : MAX(0, MIN(1, part[i])); _values[0].text = NCPercent(s.cpu); _values[1].text = NCPercent(s.battery); _values[2].text = isnan(s.temp) ? @"–" : [NSString stringWithFormat:@"%.0f°", s.temp]; _speed.text = [NSString stringWithFormat:@"Down %@    Up %@ Mb/s", NCSpeed(s.down), NCSpeed(s.up)]; }
- (void)song { _title.text = self.sys.title; ((UIImageView *)[_play viewWithTag:7]).image = [UIImage systemImageNamed:self.sys.playing ? @"pause.fill" : @"play.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:23 weight:UIImageSymbolWeightBold]]; }
@end
