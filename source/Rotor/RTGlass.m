// Real glass for four themes: Frosted, Crystal, Stained glass and Glass shelves.
// Nothing here blurs live. The wallpaper is made into small blurred pictures once, and every pane shows its own part of them,
// so a pane that moves only has to look at another part.
#import "Rotor.h"

static NSString *const kWall = @"RTWallChanged"; static UIImage *gLens, *gFrost, *gHaze; static CGFloat gBright = .4; static BOOL gNone;
static NSDictionary *RTStill(void) { static NSDictionary *d; if (!d) { NSMutableDictionary *m = [NSMutableDictionary new]; for (NSString *k in @[@"contents", @"contentsRect", @"position", @"bounds", @"transform", @"colors", @"path", @"hidden"]) m[k] = NSNull.null; d = m; } return d; }

#pragma mark - Pictures of the wallpaper

static void RTSmear(float *p, int w, int h, int r) {      // a soft blur: three plain ones, the edges go on outside
    float *t = malloc(sizeof(float) * MAX(w, h) * 3); if (!t) return;
    for (int turn = 0; turn < 3; turn++) for (int way = 0; way < 2; way++) {
        int n = way ? h : w, lines = way ? w : h, step = (way ? w : 1) * 3, next = (way ? 1 : w) * 3;
        for (int l = 0; l < lines; l++) { float *a = p + l * next; for (int c = 0; c < 3; c++) {
            float sum = 0; for (int i = -r; i <= r; i++) sum += a[MAX(0, MIN(n - 1, i)) * step + c];
            for (int i = 0; i < n; i++) { t[i] = sum / (2 * r + 1); sum += a[MIN(n - 1, i + r + 1) * step + c] - a[MAX(0, i - r) * step + c]; } for (int i = 0; i < n; i++) a[i * step + c] = t[i];
        } }
    }
    free(t);
}
static UIImage *RTPaned(UIImage *i, int w, int h, int blur, float color, float light, CGFloat *bright) {      // fills the screen like the wallpaper does
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB(); unsigned char *px = calloc((size_t)w * h, 4); CGContextRef c = px ? CGBitmapContextCreate(px, w, h, 8, w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast) : NULL; CGColorSpaceRelease(space); if (!c) { free(px); return nil; }
    CGFloat k = MAX(w / i.size.width, h / i.size.height); CGSize z = CGSizeMake(i.size.width * k, i.size.height * k); CGContextSetInterpolationQuality(c, kCGInterpolationHigh); UIGraphicsPushContext(c); CGContextTranslateCTM(c, 0, h); CGContextScaleCTM(c, 1, -1); [i drawInRect:CGRectMake((w - z.width) / 2, (h - z.height) / 2, z.width, z.height)]; UIGraphicsPopContext();
    size_t n = (size_t)w * h, seen = 0; for (size_t j = 0; j < n; j++) seen += px[j * 4 + 3] > 8; float *f = seen > n / 2 ? malloc(sizeof(float) * n * 3) : NULL; UIImage *out = nil;
    if (f) {
        for (size_t j = 0; j < n; j++) for (int b = 0; b < 3; b++) f[j * 3 + b] = px[j * 4 + b]; if (blur) RTSmear(f, w, h, blur); double all = 0;
        for (size_t j = 0; j < n; j++) { float *v = f + j * 3, y = .299f * v[0] + .587f * v[1] + .114f * v[2]; all += y; for (int b = 0; b < 3; b++) px[j * 4 + b] = (unsigned char)MAX(0, MIN(255, (y + (v[b] - y) * color) * light)); px[j * 4 + 3] = 255; }
        if (bright) *bright = all / n / 255; CGImageRef g = CGBitmapContextCreateImage(c); if (g) { out = [UIImage imageWithCGImage:g]; CGImageRelease(g); } free(f);
    }
    CGContextRelease(c); free(px); return out;
}
void RTGlassTake(UIImage *i) {                 // nil: there is no picture, so panes blur what is behind them
    if (!i) { if (gHaze || gNone) return; gNone = YES; [NSNotificationCenter.defaultCenter postNotificationName:kWall object:nil]; return; } CGSize z = UIScreen.mainScreen.bounds.size; CGFloat tall = MAX(z.width, z.height) / MAX(1, MIN(z.width, z.height));
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CGFloat bright = .4; UIImage *frost = RTPaned(i, 108, (int)lround(108 * tall), 4, 1.15f, 1, &bright), *haze = RTPaned(i, 108, (int)lround(108 * tall), 2, 1.1f, 1, NULL), *lens = RTPaned(i, 430, (int)lround(430 * tall), 0, 1.25f, 1.18f, NULL);
        dispatch_async(dispatch_get_main_queue(), ^{ if (frost && haze) { gFrost = frost; gHaze = haze; gLens = lens; gBright = bright; RTLog(@"glass: wallpaper %.0f x %.0f, brightness %.2f", i.size.width, i.size.height, bright); } else if (!gHaze) { gNone = YES; RTLog(@"glass: the wallpaper picture was empty"); } [NSNotificationCenter.defaultCenter postNotificationName:kWall object:nil]; });
    });
}
void RTGlassMoved(void) { if (RTGlass()) [NSNotificationCenter.defaultCenter postNotificationName:kWall object:nil]; }
NSArray<UIColor *> *RTSampleWall(void) { return @[RTHex(0x3aa0ff), RTHex(0x9a5cf5), RTHex(0xf0609f), RTHex(0xff9d4d)]; }      // stands in for the wallpaper in Settings
static void RTGlassSample(void) {              // only SpringBoard can see the wallpaper
    static BOOL done; if (done || [NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.springboard"]) return; done = YES; CGSize z = CGSizeMake(215, 466); UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat new]; f.scale = 1;
    RTGlassTake([[[UIGraphicsImageRenderer alloc] initWithSize:z format:f] imageWithActions:^(UIGraphicsImageRendererContext *x) { NSMutableArray *c = [NSMutableArray new]; for (UIColor *u in RTSampleWall()) [c addObject:(id)u.CGColor]; CGColorSpaceRef s = CGColorSpaceCreateDeviceRGB(); CGGradientRef g = CGGradientCreateWithColors(s, (__bridge CFArrayRef)c, NULL); CGContextDrawLinearGradient(x.CGContext, g, CGPointZero, CGPointMake(z.width, z.height), 0); CGGradientRelease(g); CGColorSpaceRelease(s); }]);
}

#pragma mark - The light on the edge

static void RTShine(CGContextRef c, UIBezierPath *path, NSArray<UIColor *> *colors, const CGFloat *at, CGPoint from, CGPoint to) { NSMutableArray *all = [NSMutableArray new]; for (UIColor *u in colors) [all addObject:(id)u.CGColor]; CGContextSaveGState(c); [path addClip]; CGColorSpaceRef s = CGColorSpaceCreateDeviceRGB(); CGGradientRef g = CGGradientCreateWithColors(s, (__bridge CFArrayRef)all, at); CGContextDrawLinearGradient(c, g, from, to, 3); CGGradientRelease(g); CGColorSpaceRelease(s); CGContextRestoreGState(c); }
static UIColor *RTGlow(CGFloat a) { return [UIColor colorWithRed:1 green:1 blue:1 alpha:a]; }
static UIImage *RTEdgeOf(CGSize z, CGFloat r, UIColor *tint, BOOL small, CGFloat bend) {      // drawn once for each size
    static NSCache *cache; if (!cache) { cache = [NSCache new]; cache.countLimit = 40; } int kind = RTGlass(); NSString *key = [NSString stringWithFormat:@"%d %.1f %.1f %.1f %d %@", kind, z.width, z.height, r, small, tint ? RTToHex(tint) : @""]; UIImage *i = [cache objectForKey:key]; if (i) return i;
    i = [[[UIGraphicsImageRenderer alloc] initWithSize:z] imageWithActions:^(UIGraphicsImageRendererContext *x) {
        CGContextRef c = x.CGContext; CGRect b = CGRectMake(0, 0, z.width, z.height); CGFloat w = small ? 1.2 : 1.6; UIBezierPath *edge = [UIBezierPath bezierPathWithRoundedRect:b cornerRadius:r]; [edge appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectInset(b, w, w) cornerRadius:MAX(0, r - w)]]; edge.usesEvenOddFillRule = YES; CGPoint top = CGPointZero, low = CGPointMake(0, z.height);
        if (kind == RTGlassFrosted) { const CGFloat at[3] = { 0, .45, 1 }; RTShine(c, edge, @[RTGlow(1), RTGlow(.35), RTGlow(.6)], at, top, low); }
        else if (kind == RTGlassCrystal) {
            const CGFloat at[4] = { .02, .28, .66, .98 }; CGFloat s = MIN(z.width, z.height * 2.6); if (bend) { UIBezierPath *in = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(b, bend, bend) cornerRadius:MAX(4, r - bend)]; in.lineWidth = 1; [[RTHex(0x080832) colorWithAlphaComponent:.24] setStroke]; [in stroke]; }
            RTShine(c, edge, @[RTGlow(1), RTGlow(.26), RTGlow(.14), RTGlow(.95)], at, CGPointMake((z.width - s) / 2, 0), CGPointMake((z.width + s) / 2, z.height)); if (!small) { const CGFloat run[2] = { 0, 1 }; RTShine(c, [UIBezierPath bezierPathWithRoundedRect:CGRectMake(r, 3, z.width * .55 - r, 2) cornerRadius:1], @[RTGlow(.9), RTGlow(0)], run, CGPointMake(r, 0), CGPointMake(z.width * .55, 0)); }
        } else if (kind == RTGlassStained) { const CGFloat at[3] = { 0, .5, 1 }; RTShine(c, edge, @[RTGlow(.95), tint ? [RTBlend(tint, UIColor.whiteColor, .25) colorWithAlphaComponent:.6] : RTGlow(.3), RTGlow(.45)], at, top, low); }
        else { const CGFloat at[3] = { 0, .6, 1 }; UIColor *mint = RTHex(0xd6fff7); RTShine(c, edge, @[[mint colorWithAlphaComponent:.95], [mint colorWithAlphaComponent:.22], [mint colorWithAlphaComponent:.6]], at, top, low); }
    }]; [cache setObject:i forKey:key]; return i;
}

#pragma mark - A pane

@implementation RTPane { CGFloat _r, _bend; BOOL _small; CALayer *_wall, *_lens, *_edge; CAShapeLayer *_cut; CAGradientLayer *_color, *_gloss; UIVisualEffectView *_live; __weak UIView *_root; CGRect _part; CGSize _drawn; }
- (instancetype)initWithRadius:(CGFloat)r small:(BOOL)small tint:(NSArray<UIColor *> *)tint {
    if ((self = [super initWithFrame:CGRectZero])) {
        RTGlassSample(); _r = r; _small = small; _tint = tint; self.userInteractionEnabled = NO; self.clipsToBounds = YES; self.layer.cornerRadius = r; CALayer *(^add)(CALayer *) = ^(CALayer *l) { l.actions = RTStill(); [self.layer addSublayer:l]; return l; };
        _wall = add([CALayer layer]); if (RTGlass() == RTGlassCrystal && !small) { _lens = add([CALayer layer]); _cut = [CAShapeLayer layer]; _cut.actions = RTStill(); _cut.fillRule = kCAFillRuleEvenOdd; _lens.mask = _cut; _lens.transform = CATransform3DMakeScale(1, -1, 1); }
        _color = (CAGradientLayer *)add([CAGradientLayer layer]); if (RTGlass() == RTGlassStained) { _gloss = (CAGradientLayer *)add([CAGradientLayer layer]); _gloss.colors = @[(id)RTGlow(.26).CGColor, (id)RTGlow(0).CGColor]; _gloss.locations = @[@0, @.42]; } _edge = add([CALayer layer]);
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(fill) name:kWall object:nil]; [self fill];
    }
    return self;
}
- (void)setTint:(NSArray<UIColor *> *)t { if (_tint == t || [_tint isEqual:t]) return; _tint = t; _drawn = CGSizeZero; [self fill]; [self setNeedsLayout]; }
- (void)setSolid:(BOOL)v { if (_solid == v) return; _solid = v; [self fill]; }
- (void)didMoveToWindow { [super didMoveToWindow]; _root = nil; if (self.window) [self fill]; }
- (void)fill {      // the picture and the color of the glass
    int kind = RTGlass(); BOOL see = kind == RTGlassCrystal && !_solid; UIImage *i = see ? nil : kind == RTGlassFrosted ? gFrost : gHaze; _wall.contents = (__bridge id)i.CGImage; _lens.contents = (__bridge id)gLens.CGImage; _lens.hidden = !gLens || _solid;
    BOOL live = gNone && !gHaze && !see; if (live != (_live != nil)) { [_live removeFromSuperview]; _live = live ? [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:kind == RTGlassFrosted ? UIBlurEffectStyleSystemUltraThinMaterialLight : UIBlurEffectStyleSystemUltraThinMaterialDark]] : nil; if (_live) { [self insertSubview:_live atIndex:0]; _live.frame = self.bounds; } }
    CGFloat more = .5 * MAX(0, gBright - .5); UIColor *a, *b, *night = RTHex(0x0a0e3c); BOOL side = NO;      // white text needs more color under it on a bright wallpaper
    if (kind == RTGlassFrosted) { a = RTGlow(_solid ? .9 : .76); b = RTGlow(_solid ? .8 : .56); }
    else if (_solid) { a = [RTHex(0x141a4c) colorWithAlphaComponent:.6 + more * .6]; b = [RTHex(0x10143e) colorWithAlphaComponent:.72 + more * .6]; }
    else if (kind == RTGlassStained && _tint.count) { a = _tint[0]; b = _tint.lastObject; side = YES; }
    else if (kind == RTGlassStained) { a = [RTHex(0x3a3f8f) colorWithAlphaComponent:.46 + more]; b = [RTHex(0x2b2f78) colorWithAlphaComponent:.42 + more]; }
    else { a = [night colorWithAlphaComponent:.27 + more]; b = [night colorWithAlphaComponent:.41 + more]; }
    _color.colors = @[(id)a.CGColor, (id)b.CGColor]; _color.startPoint = side ? CGPointMake(0, .35) : CGPointMake(.5, 0); _color.endPoint = side ? CGPointMake(1, .65) : CGPointMake(.5, 1); _part = CGRectNull; [self place];
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGRect b = self.bounds; if (b.size.width < 2 || b.size.height < 2) return; _live.frame = b;
    if (!CGSizeEqualToSize(_drawn, b.size)) {
        _drawn = b.size; for (CALayer *l in @[_wall, _color, _edge]) l.frame = CGRectMake(0, 0, b.size.width, b.size.height); _gloss.frame = _wall.frame; _bend = !_lens ? 0 : b.size.height < 44 ? 3.5 : b.size.width > 300 ? 4.5 : b.size.height > 60 ? 11 : 7;      // never through a name
        if (_lens) { _lens.bounds = _wall.bounds; _lens.position = CGPointMake(b.size.width / 2, b.size.height / 2); _cut.frame = _wall.bounds; UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:_wall.bounds cornerRadius:_r]; [p appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectInset(_wall.bounds, _bend, _bend) cornerRadius:MAX(4, _r - _bend)]]; _cut.path = p.CGPath; }
        UIImage *i = RTEdgeOf(b.size, _r, _tint.firstObject, _small, _solid ? 0 : _bend); _edge.contents = (__bridge id)i.CGImage; _edge.contentsScale = i.scale;
    }
    [self place];
}
- (void)place {      // the part of the wallpaper behind it
    UIView *root = _root; if (!root) { root = self.superview; while (root && root.tag != RTStageTag) root = root.superview; _root = root; } CGSize z = root.bounds.size; if (z.width < 2 || z.height < 2 || self.bounds.size.width < 2) return;
    CGRect r = [self convertRect:self.bounds toView:root], part = CGRectMake(r.origin.x / z.width, r.origin.y / z.height, r.size.width / z.width, r.size.height / z.height); if (CGRectEqualToRect(part, _part)) return; _part = part; _wall.contentsRect = part;
    if (_lens) { part.origin.y = MAX(0, part.origin.y - 46 / z.height); _lens.contentsRect = part; }
}
@end

#pragma mark - A glass shelf that apps stand on

UIImage *RTPlank(void) {                       // 430 wide: the top of the glass, its bright front edge with room for the names, and a shadow
    static UIImage *i; if (i) return i; return i = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(430, 52)] imageWithActions:^(UIGraphicsImageRendererContext *x) {
        CGContextRef c = x.CGContext; UIBezierPath *(^shape)(const CGFloat *, int) = ^(const CGFloat *p, int n) { UIBezierPath *b = [UIBezierPath bezierPath]; for (int k = 0; k < n; k++) { CGPoint q = CGPointMake(p[k * 2], p[k * 2 + 1]); if (k) [b addLineToPoint:q]; else [b moveToPoint:q]; } [b closePath]; return b; };
        const CGFloat under[8] = { 12, 42, 418, 42, 412, 51, 18, 51 }, face[8] = { 26, 0, 404, 0, 424, 23, 6, 23 }, two[2] = { 0, 1 }, four[4] = { 0, .3, .62, 1 }; UIColor *mint = RTHex(0xdffff8);
        RTShine(c, shape(under, 4), @[[RTHex(0x06092e) colorWithAlphaComponent:.3], [RTHex(0x06092e) colorWithAlphaComponent:.05]], two, CGPointMake(0, 42), CGPointMake(0, 51)); RTShine(c, shape(face, 4), @[[mint colorWithAlphaComponent:.1], [mint colorWithAlphaComponent:.5]], two, CGPointZero, CGPointMake(0, 23)); [RTGlow(.55) setFill]; UIRectFillUsingBlendMode(CGRectMake(26, 0, 378, 1.2), kCGBlendModeNormal);
        UIBezierPath *front = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(6, 23, 418, 19) cornerRadius:3]; NSMutableArray *g = [NSMutableArray new]; for (NSNumber *n in @[@0xa5f5e3, @0xf4fffd, @0xb4f3e5, @0xedfffb]) [g addObject:[RTHex(n.unsignedIntValue) colorWithAlphaComponent:.9]]; RTShine(c, front, g, four, CGPointMake(6, 0), CGPointMake(424, 0));
        CGContextSaveGState(c); [front addClip]; [RTGlow(1) setFill]; UIRectFill(CGRectMake(6, 23, 418, 1.6)); [[RTHex(0x0f6e68) colorWithAlphaComponent:.6] setFill]; UIRectFillUsingBlendMode(CGRectMake(6, 40.2, 418, 1.8), kCGBlendModeNormal); CGContextRestoreGState(c);
    }];
}
