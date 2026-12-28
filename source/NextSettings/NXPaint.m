// The glossy plates and line icons, the same as in Next Control.
#import "NX.h"
#import "NXIcons.h"

UIColor *NXHex(uint32_t c, CGFloat a) { return [UIColor colorWithRed:(c >> 16 & 255) / 255.0 green:(c >> 8 & 255) / 255.0 blue:(c & 255) / 255.0 alpha:a]; }
NXHue NXHueNamed(NSString *n) {
    if ([n isEqual:@"sky"]) return (NXHue){ 0x7fd0ff, 0x1577e6, 0x0d5cc4, 0x146ee6 }; if ([n isEqual:@"green"]) return (NXHue){ 0x8ff0b4, 0x13984f, 0x0c7a3f, 0x14a055 }; if ([n isEqual:@"amber"]) return (NXHue){ 0xffd27a, 0xc96a00, 0xa95400, 0xdc8214 };
    if ([n isEqual:@"violet"]) return (NXHue){ 0xc9a8ff, 0x7440de, 0x5a2bc0, 0x7846e1 }; if ([n isEqual:@"coral"]) return (NXHue){ 0xff9c86, 0xd8402c, 0xb52a1c, 0xe14632 }; if ([n isEqual:@"pink"]) return (NXHue){ 0xff9ec2, 0xd92f6c, 0xb81f62, 0xbe1e5f }; return (NXHue){ 0x86f0ea, 0x0b8a93, 0x066e78, 0x1496a0 };
}
UIBezierPath *NXIcon(NSString *key, CGFloat size) {
    static NSDictionary *paths; if (!paths) paths = NXIconPaths(); NSString *d = paths[key] ?: paths[@"dot"]; UIBezierPath *p = [UIBezierPath bezierPath]; const char *s = d.UTF8String; char *e; CGFloat k = size / 24;
    while (*s) {
        char c = *s++; if (c == 'Z') { [p closePath]; continue; } CGFloat v[6] = {0}; int n = c == 'C' ? 6 : 2; for (int i = 0; i < n; i++) { v[i] = strtod(s, &e) * k; s = e; }
        if (c == 'M') [p moveToPoint:CGPointMake(v[0], v[1])]; else if (c == 'L') [p addLineToPoint:CGPointMake(v[0], v[1])]; else if (c == 'C') [p addCurveToPoint:CGPointMake(v[4], v[5]) controlPoint1:CGPointMake(v[0], v[1]) controlPoint2:CGPointMake(v[2], v[3])];
    }
    return p;
}

#pragma mark - Plates

static CGGradientRef NXGradient(NXRamp r) {
    NSMutableArray *c = [NSMutableArray array]; CGFloat at[6]; for (int i = 0; i < r.n; i++) { [c addObject:(id)NXHex(r.c[i], r.a[i]).CGColor]; at[i] = r.at[i]; }
    CGColorSpaceRef s = CGColorSpaceCreateDeviceRGB(); CGGradientRef g = CGGradientCreateWithColors(s, (__bridge CFArrayRef)c, at); CGColorSpaceRelease(s); return g;
}
void NXSweep(CGContextRef c, CGRect r, NXRamp ramp) { CGGradientRef g = NXGradient(ramp); CGContextDrawLinearGradient(c, g, CGPointMake(0, CGRectGetMinY(r)), CGPointMake(0, CGRectGetMaxY(r)), kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation); CGGradientRelease(g); }
void NXBlob(CGContextRef c, CGFloat x, CGFloat y, CGFloat rx, CGFloat ry, uint32_t rgb, CGFloat alpha, CGFloat end) {
    if (rx <= 0 || ry <= 0) return; CGGradientRef g = NXGradient((NXRamp){ 2, { rgb, rgb }, { alpha, 0 }, { 0, end } });
    CGContextSaveGState(c); CGContextTranslateCTM(c, x, y); CGContextScaleCTM(c, rx, ry); CGContextDrawRadialGradient(c, g, CGPointZero, 0, CGPointZero, 1, 0); CGContextRestoreGState(c); CGGradientRelease(g);
}
CGFloat NXPadOf(NXPlate p) { return p.glowA > 0 ? ceil(p.glowB * 1.2 + fabs(p.glowY)) : 0; }
static UIBezierPath *NXAround(UIBezierPath *shape, CGRect r) { UIBezierPath *p = [UIBezierPath bezierPathWithRect:CGRectInset(r, -60, -60)]; [p appendPath:shape]; p.usesEvenOddFillRule = YES; return p; }
static void NXInner(CGContextRef c, UIBezierPath *shape, CGRect r, CGFloat dy, CGFloat blur, UIColor *color) {
    CGContextSaveGState(c); [shape addClip]; CGContextSetShadowWithColor(c, CGSizeMake(0, dy), blur, color.CGColor); [UIColor.blackColor setFill]; [NXAround(shape, r) fill]; CGContextRestoreGState(c);
}
UIImage *NXPaint(NXPlate p) {
    static NSCache *cache; if (!cache) cache = [NSCache new];
    NSMutableString *key = [NSMutableString stringWithFormat:@"%.2f %.2f %.1f|%.2f %.2f %.2f %.2f %d|%.2f %.2f %.2f %.2f|%x %.2f|%x %.2f %.1f %.1f|", p.size.width, p.size.height, p.radius, p.gloss, p.glossW, p.glossH, p.glossY, p.band, p.topLine, p.rim, p.lift, p.sink, p.edge, p.edgeA, p.glow, p.glowA, p.glowY, p.glowB];
    for (int i = 0; i < p.fill.n; i++) [key appendFormat:@"%x %.2f %.2f ", p.fill.c[i], p.fill.a[i], p.fill.at[i]];
    UIImage *have = [cache objectForKey:key]; if (have) return have;
    CGFloat pad = NXPadOf(p), w = p.size.width, h = p.size.height; UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat]; f.opaque = NO; f.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIImage *out = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w + 2 * pad, h + 2 * pad) format:f] imageWithActions:^(UIGraphicsImageRendererContext *x) {
        CGContextRef c = x.CGContext; CGRect r = CGRectMake(pad, pad, w, h); CGFloat round = MIN(p.radius, MIN(w, h) / 2); CGPathRef path = CGPathCreateWithRoundedRect(r, round, round, NULL); UIBezierPath *shape = [UIBezierPath bezierPathWithCGPath:path]; CGPathRelease(path);      // UIKit's own turns a tile with big corners into a circle
        if (p.glowA > 0) { CGContextSaveGState(c); [NXAround(shape, r) addClip]; CGContextSetShadowWithColor(c, CGSizeMake(0, p.glowY), p.glowB, NXHex(p.glow, p.glowA).CGColor); [UIColor.blackColor setFill]; [shape fill]; CGContextRestoreGState(c); }
        CGContextSaveGState(c); [shape addClip]; if (p.fill.n) NXSweep(c, r, p.fill);
        if (p.gloss > 0) NXBlob(c, pad + w / 2, pad + h * p.glossY, w * p.glossW, h * p.glossH, 0xffffff, p.gloss, 1);
        if (p.band) NXSweep(c, r, (NXRamp){ 5, { 0xffffff, 0xffffff, 0xffffff, 0xffffff, 0xffffff }, { .7, .16, .06, 0, 0 }, { 0, MIN(.4, 7 / h), .48, .5, 1 } });
        CGContextRestoreGState(c);
        if (p.lift > 0) NXInner(c, shape, r, -MIN(9, h * .12), MIN(16, h * .2), NXHex(0xffffff, p.lift)); if (p.sink > 0) NXInner(c, shape, r, 5, 10, NXHex(0, p.sink));
        if (p.topLine > 0) NXInner(c, shape, r, 1, 0, NXHex(0xffffff, p.topLine)); if (p.rim > 0) { CGContextSaveGState(c); [shape addClip]; shape.lineWidth = 2; [NXHex(0xffffff, p.rim) setStroke]; [shape stroke]; CGContextRestoreGState(c); }
        if (p.edgeA > 0) { CGContextSaveGState(c); [shape addClip]; shape.lineWidth = 2; [NXHex(p.edge, p.edgeA) setStroke]; [shape stroke]; CGContextRestoreGState(c); }
    }];
    [cache setObject:out forKey:key]; return out;
}
void NXPut(UIImageView *v, NXPlate p, CGRect r) { p.size = r.size; CGFloat pad = NXPadOf(p); v.image = NXPaint(p); v.bounds = CGRectMake(0, 0, r.size.width + 2 * pad, r.size.height + 2 * pad); v.center = CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)); }

NXPlate NXGelPlate(NSString *hue, BOOL on, BOOL flat, CGFloat radius, BOOL day) {
    NXHue h = NXHueNamed(hue);
    if (!on && day) return (NXPlate){ .radius = radius, .fill = { 4, { 0xffffff, 0xdde4ed, 0xcfd8e4, 0xedf1f6 }, { 1, 1, 1, 1 }, { 0, .52, .78, 1 } }, .gloss = 1, .glossW = .62, .glossH = .32, .glossY = .12, .topLine = 1, .edge = 0x1e2d4b, .edgeA = .1, .glow = 0x283c64, .glowA = .22, .glowY = 5, .glowB = 11 };
    if (!on) return (NXPlate){ .radius = radius, .fill = { 3, { 0xffffff, 0xffffff, 0xffffff }, { .2, .07, .14 }, { 0, .5, 1 } }, .gloss = .36, .glossW = .62, .glossH = .32, .glossY = .12, .topLine = .5, .rim = .12, .glow = 0, .glowA = .2, .glowY = 4, .glowB = 10 };
    if (flat) return (NXPlate){ .radius = radius, .fill = { 3, { h.main, h.deep, h.main }, { 1, 1, 1 }, { 0, .7, 1 } }, .band = YES, .topLine = .85, .lift = .22, .glow = h.glow, .glowA = .5, .glowY = 6, .glowB = 16 };
    return (NXPlate){ .radius = radius, .fill = { 4, { h.light, h.main, h.deep, h.main }, { 1, 1, 1, 1 }, { 0, .46, .78, 1 } }, .gloss = .8, .glossW = .62, .glossH = .34, .glossY = .14, .topLine = .85, .lift = .22, .glow = h.glow, .glowA = .5, .glowY = 6, .glowB = 16 };
}

NXPlate NXPanel(CGFloat radius, BOOL day) {
    if (day) return (NXPlate){ .radius = radius, .fill = { 3, { 0xffffff, 0xf0f3f8, 0xfafbfd }, { 1, 1, 1 }, { 0, .45, 1 } }, .topLine = 1, .edge = 0x1e2d4b, .edgeA = .1, .glow = 0x283c64, .glowA = .13, .glowY = 10, .glowB = 22 };
    return (NXPlate){ .radius = radius, .fill = { 3, { 0xffffff, 0xffffff, 0xffffff }, { .2, .07, .11 }, { 0, .4, 1 } }, .topLine = .55, .rim = .12, .glow = 0, .glowA = .24, .glowY = 12, .glowB = 26 };
}
UIFont *NXFont(CGFloat size, BOOL bold) { UIFont *f = [UIFont systemFontOfSize:size weight:bold ? UIFontWeightBold : UIFontWeightSemibold]; UIFontDescriptor *d = [f.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded]; return d ? [UIFont fontWithDescriptor:d size:size] : f; }
BOOL NXDay(UIView *v) { return (v.window ? v.traitCollection : UIScreen.mainScreen.traitCollection).userInterfaceStyle != UIUserInterfaceStyleDark; }
static UIColor *NXBoth(uint32_t day, CGFloat a, uint32_t night, CGFloat b) { return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) { return t.userInterfaceStyle == UIUserInterfaceStyleDark ? NXHex(night, b) : NXHex(day, a); }]; }
UIColor *NXInk(void) { static UIColor *c; return c ?: (c = NXBoth(0x15171d, 1, 0xffffff, 1)); }
UIColor *NXSoft(void) { static UIColor *c; return c ?: (c = NXBoth(0x4c5361, 1, 0xc9cede, 1)); }
UIColor *NXLine(void) { static UIColor *c; return c ?: (c = NXBoth(0x1e2d4b, .12, 0xffffff, .13)); }
UIColor *NXLink(void) { static UIColor *c; return c ?: (c = NXBoth(0x0b5fc2, 1, 0xa9e4ff, 1)); }
