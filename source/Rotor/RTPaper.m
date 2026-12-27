// Colors from the wallpaper. Only SpringBoard can see it; what is found goes into the settings, so the preview has it too.
// iOS 16 keeps a clean picture of the home poster, iOS 15 has the picture in its wallpaper view. The average color is the last resort.
#import "Rotor.h"
#import "RTPalette.h"

static id RTField(id o, const char *name) { Ivar v = o ? class_getInstanceVariable([o class], name) : NULL; const char *type = v ? ivar_getTypeEncoding(v) : NULL; return type && type[0] == '@' ? object_getIvar(o, v) : nil; }
static id RTAsk(id o, NSString *name, NSInteger n) { SEL s = NSSelectorFromString(name); return [o respondsToSelector:s] ? ((id (*)(id, SEL, NSInteger))objc_msgSend)(o, s, n) : nil; }
static UIImage *RTPicture(id x) { return [x isKindOfClass:UIImage.class] && ((UIImage *)x).size.width > 1 ? x : nil; }

@interface RTAsker : NSObject                  // stands in for the view that iOS expects to ask for the picture
- (long long)effectiveStyle;                   // 0: without blur or tint
- (void)setNeedsSourceUpdate;
@end
@implementation RTAsker
- (long long)effectiveStyle { return 0; }
- (void)setNeedsSourceUpdate {}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)s { return [super methodSignatureForSelector:s] ?: [NSMethodSignature signatureWithObjCTypes:"@@:"]; }
- (void)forwardInvocation:(NSInvocation *)i { __unsafe_unretained id none = nil; if (i.methodSignature.methodReturnLength == sizeof(id)) [i setReturnValue:&none]; }
@end

static UIImage *RTWallpaper(NSString **from, UIColor **average) {
    id keeper = RTGet(NSClassFromString(@"SBWallpaperController"), @"sharedInstance"); if (!keeper) return nil; NSMutableArray *all = [NSMutableArray new]; UIImage *i = nil;
    for (id o in @[RTField(keeper, "_wallpaperPresenter") ?: NSNull.null, RTField(keeper, "_wallpaperViewController") ?: NSNull.null, keeper]) { id in = RTField(o, "_viewController"); if (in && ![all containsObject:in]) [all addObject:in]; if (o != NSNull.null && ![all containsObject:o]) [all addObject:o]; }
    for (id o in all) {                        // iOS 16
        id home = RTField(RTField(o, "_posterController"), "_homeViewController"); if ((i = RTPicture(RTGet(home, @"snapshot")))) { *from = @"home poster"; return i; }
        static RTAsker *asker; if (!asker) asker = [RTAsker new]; id source = RTAsk(o, @"snapshotSourceProviderForVariant:", 1); SEL s = NSSelectorFromString(@"snapshotSourceForObserver:"); if ([source respondsToSelector:s]) source = ((id (*)(id, SEL, id))objc_msgSend)(source, s, asker);
        if ((i = RTPicture(RTGet(source, @"snapshot")))) { *from = @"poster source"; return i; }
        if ((i = RTPicture(RTGet(RTField(RTField(o, "_posterController"), "_lockViewController"), @"snapshot")))) { *from = @"lock poster"; return i; }
    }
    for (id o in all) for (NSString *k in @[@"wallpaperViewForVariant:", @"_wallpaperViewForVariant:"]) { id v = RTAsk(o, k, 1); for (NSString *p in @[@"wallpaperImage", @"_displayedImage", @"untreatedWallpaperImage"]) if ((i = RTPicture(RTGet(v, p)))) { *from = @"wallpaper view"; return i; } }      // iOS 15
    for (id o in all) { UIColor *c = RTAsk(o, @"averageColorForVariant:", 1); if ([c isKindOfClass:UIColor.class]) { *from = @"average color"; *average = c; return nil; } } return nil;
}
static NSString *RTName(RTShade c) { return RTToHex([UIColor colorWithRed:c.r green:c.g blue:c.b alpha:1]); }

void RTReadPaper(NSTimeInterval rest, void (^changed)(void)) {      // on the main thread; the picture is looked at in the background, and only when it is a new one
    static BOOL busy; static __weak UIImage *last; static CFTimeInterval before; if (busy || (before && CACurrentMediaTime() - before < rest)) return; before = CACurrentMediaTime(); NSString *from = nil; UIColor *average = nil; UIImage *i = nil; @try { i = RTWallpaper(&from, &average); } @catch (NSException *e) { RTLog(@"wallpaper: %@", e.reason); }
    static NSString *said; NSString *line = i ? [NSString stringWithFormat:@"%@, %.0f x %.0f", from, i.size.width, i.size.height] : from ?: @"not found"; if (![line isEqual:said]) { said = line; RTLog(@"wallpaper: %@", line); }
    if (i && i == last) return; if (!i && !average) return; last = i; busy = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        enum { W = 32, H = 64 }; unsigned char *px = calloc(W * H, 4); CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB(); CGContextRef c = CGBitmapContextCreate(px, W, H, 8, W * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast); CGColorSpaceRelease(space);
        if (c) { CGContextSetInterpolationQuality(c, kCGInterpolationMedium); if (i) { UIGraphicsPushContext(c); CGContextTranslateCTM(c, 0, H); CGContextScaleCTM(c, 1, -1); [i drawInRect:CGRectMake(0, 0, W, H)]; UIGraphicsPopContext(); } else { CGContextSetFillColorWithColor(c, average.CGColor); CGContextFillRect(c, CGRectMake(0, 0, W, H)); } }
        BOOL empty = YES; for (int k = 3; k < W * H * 4; k += 4) if (px[k] > 8) { empty = NO; break; } RTPalette p = RTFindPalette(px, W * H); if (c) CGContextRelease(c); free(px); NSArray *now = @[RTName(p.top), RTName(p.low), RTName(p.back)];
        dispatch_async(dispatch_get_main_queue(), ^{ busy = NO; if (empty) { RTLog(@"wallpaper: the picture was empty"); return; } if ([now isEqual:RTPref(@"paper")]) return; RTLog(@"wallpaper colors: %@", [now componentsJoinedByString:@" "]); RTSetPref(@"paper", now); if (changed) changed(); });
    });
}
void RTReadWall(NSTimeInterval rest) {      // the picture itself, for glass
    static __weak UIImage *last; static CFTimeInterval before; if (!RTGlass() || (before && CACurrentMediaTime() - before < rest)) return; before = CACurrentMediaTime(); NSString *from = nil; UIColor *average = nil; UIImage *i = nil; @try { i = RTWallpaper(&from, &average); } @catch (NSException *e) { RTLog(@"glass: %@", e.reason); }
    if (i && i == last) return; static NSString *said; if (![from ?: @"not found" isEqual:said]) { said = from ?: @"not found"; RTLog(@"glass: %@", said); } last = i; RTGlassTake(i);
}
