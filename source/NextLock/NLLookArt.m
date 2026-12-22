#import "NLLookArt.h"

static uint32_t NLPacked(UIColor *color, uint32_t fallback) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (!color || ![color getRed:&r green:&g blue:&b alpha:&a]) return fallback;
    #define NLPart(x) ((uint32_t)lrint(MAX(0, MIN(1, (x))) * 255))
    return NLPart(r) << 16 | NLPart(g) << 8 | NLPart(b);
}
NLLookOptions NLLookOptionsFor(NLText *t) {
    const NLLookInfo *i = NLLookGet((int)t.look);
    return (NLLookOptions){(int)t.look, (float)t.lookDepth, (float)t.lookLight, (float)t.lookShadow, NLPacked(t.lookColor, i->a), NLPacked(t.lookColor2, i->b)};
}

@implementation NLLookArt { NSAttributedString *_string; NSString *_font; CGSize _box; CGFloat _pad, _scale, _tracking; NLLookOptions _look; }

static NSCache *NLPictures(void) {
    static NSCache *cache; static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.totalCostLimit = 24 << 20; });
    return cache;
}
+ (instancetype)art:(NSAttributedString *)string box:(CGSize)box size:(CGFloat)size style:(NLText *)style scale:(CGFloat)scale {
    NLLookArt *a = [self new];
    a->_string = [string copy]; a->_box = box; a->_size = size; a->_tracking = style.tracking; a->_look = NLLookOptionsFor(style);
    UIFont *font = string.length ? [string attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : nil;
    a->_font = font.fontName ?: @"";
    a->_pad = ceil(NLLookMargin(&a->_look) * size) + 2;
    a->_picture = CGSizeMake(box.width + a->_pad * 2, box.height + a->_pad * 2);
    // Very large clocks are drawn a little softer instead of slower.
    a->_scale = MIN(scale, sqrt(1500000 / MAX(1, a->_picture.width * a->_picture.height)));
    return a;
}
- (BOOL)sameLook:(NLLookArt *)o {
    return o && _look.look == o->_look.look && _look.depth == o->_look.depth && _look.light == o->_look.light && _look.shadow == o->_look.shadow && _look.a == o->_look.a && _look.b == o->_look.b && _tracking == o->_tracking;
}
- (BOOL)isEqual:(NLLookArt *)o { return self == o || ([o isKindOfClass:NLLookArt.class] && [self sameLook:o] && _scale == o->_scale && _size == o->_size && CGSizeEqualToSize(_box, o->_box) && [_string isEqualToAttributedString:o->_string]); }
- (NSUInteger)hash { return _string.string.hash ^ (NSUInteger)(_size * 16) ^ ((NSUInteger)_look.look << 20); }
- (BOOL)isJustResized:(NLLookArt *)o { return [self sameLook:o] && _size != o->_size && [_font isEqualToString:o->_font] && [_string.string isEqualToString:o->_string.string]; }
- (UIImage *)cached { return [NLPictures() objectForKey:self]; }

- (UIImage *)draw:(CGFloat)quality {
    UIImage *ready = self.cached; if (ready) return ready;
    CGFloat scale = quality >= 1 ? _scale : MAX(MIN(1, _scale), _scale * quality);
    size_t w = (size_t)ceil(_picture.width * scale), h = (size_t)ceil(_picture.height * scale);
    if (w < 2 || h < 2 || w > 6000 || h > 6000) return nil;
    uint8_t *mask = calloc(w * h, 1), *pixels = malloc(w * h * 4);
    CGContextRef c = mask && pixels ? CGBitmapContextCreate(mask, w, h, 8, w, NULL, (CGBitmapInfo)kCGImageAlphaOnly) : NULL;
    BOOL ok = NO;
    if (c) {
        CGContextTranslateCTM(c, 0, h); CGContextScaleCTM(c, scale, -scale);
        UIGraphicsPushContext(c);
        // Extra width on both sides, so rounding can never wrap a line.
        [_string drawWithRect:CGRectMake(_pad - 40, _pad, _box.width + 80, _box.height * 2 + 100) options:NSStringDrawingUsesLineFragmentOrigin context:nil];
        UIGraphicsPopContext(); CGContextRelease(c);
        ok = NLLookDraw(mask, (int)w, (int)h, (float)(_size * scale), &_look, pixels) != 0;
    }
    free(mask);
    if (!ok) { free(pixels); return nil; }
    NSData *data = [NSData dataWithBytesNoCopy:pixels length:w * h * 4 freeWhenDone:YES];
    CGDataProviderRef p = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef image = CGImageCreate(w, h, 8, 32, w * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast, p, NULL, true, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space); CGDataProviderRelease(p);
    if (!image) return nil;
    UIImage *result = [UIImage imageWithCGImage:image scale:scale orientation:UIImageOrientationUp]; CGImageRelease(image);
    if (quality >= 1) [NLPictures() setObject:result forKey:self cost:w * h * 4];
    return result;
}
- (void)prepare:(void (^)(UIImage *))done {
    static dispatch_queue_t queue; static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.nextsolution.nextlock.styles", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0)); });
    dispatch_async(queue, ^{ @autoreleasepool { UIImage *i = [self draw:1]; dispatch_async(dispatch_get_main_queue(), ^{ if (done) done(i); }); } });
}
@end
