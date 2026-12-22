// Module Glass 1.2 — clean Control Center renderer (SpringBoard).
//
// Rules this file follows:
//  * One photo per compact module, inserted directly above Apple's own module
//    platter and below every glyph, label and control. No icon or label is
//    ever hidden, moved or re-parented.
//  * Brightness and Volume: the photo lives inside Apple's native slider fill,
//    so it rises and falls with the level and keeps Apple's exact shape.
//  * Expanded modules and expand/collapse animations are always fully native.
//  * Everything that is changed (platter blur, glyph glow, Volume glyph tint)
//    is recorded and restored exactly.
//  * No global hooks: only the Control Center module container is hooked.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <sys/stat.h>
#import "MGShared.h"

extern void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original);

static NSInteger const MGPhotoTag = 0x4D473201;
static NSString * const MGLogDirectory = @"/var/mobile/Library/Logs/NextSolution";
static NSString * const MGLogPath = @"/var/mobile/Library/Logs/NextSolution/module-glass.log";

#pragma mark - Logging

static BOOL MGDebugLogging = NO;

static void MGWriteLogMode(NSString *message, BOOL synchronous) {
    static dispatch_queue_t queue;
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.nextsolution.moduleglass.log", DISPATCH_QUEUE_SERIAL);
        formatter = [NSDateFormatter new];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    });
    NSString *line = [NSString stringWithFormat:@"%@ [ModuleGlass %s] %@\n", [formatter stringFromDate:NSDate.date], MG_VERSION, message];
    void (^write)(void) = ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm createDirectoryAtPath:MGLogDirectory withIntermediateDirectories:YES attributes:nil error:nil];
        if ([[fm attributesOfItemAtPath:MGLogPath error:nil] fileSize] > 512 * 1024) {
            NSString *previous = [MGLogDirectory stringByAppendingPathComponent:@"module-glass.previous.log"];
            [fm removeItemAtPath:previous error:nil];
            [fm moveItemAtPath:MGLogPath toPath:previous error:nil];
        }
        if (![fm fileExistsAtPath:MGLogPath]) [fm createFileAtPath:MGLogPath contents:nil attributes:nil];
        @try {
            NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:MGLogPath];
            [handle seekToEndOfFile];
            [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
            [handle closeFile];
        } @catch (__unused NSException *e) {}
    };
    if (synchronous) dispatch_sync(queue, write);
    else dispatch_async(queue, write);
}

static void MGWriteLog(NSString *message) { MGWriteLogMode(message, NO); }

#define MGInfo(...) MGWriteLog([NSString stringWithFormat:__VA_ARGS__])
#define MGInfoNow(...) MGWriteLogMode([NSString stringWithFormat:__VA_ARGS__], YES)
#define MGTrace(...) do { if (MGDebugLogging) MGWriteLog([NSString stringWithFormat:__VA_ARGS__]); } while (0)

#pragma mark - Settings

@interface MGlassSettings : NSObject
@property (nonatomic) BOOL licensed;
@property (nonatomic) BOOL enabled;
@property (nonatomic) BOOL removeBlur;
@property (nonatomic) BOOL glow;
@property (nonatomic) BOOL roundModules;
@property (nonatomic) NSUInteger columns;
@property (nonatomic) BOOL realToggles;
@property (nonatomic) NSUInteger connectivityWidth;
@property (nonatomic) NSUInteger connectivityHeight;
@property (nonatomic) BOOL raisedIcons;
@property (nonatomic) BOOL glassButtons;
@property (nonatomic) BOOL sliderPercent;
@property (nonatomic) CGFloat opacity;
@property (nonatomic) CGFloat glowIntensity;
@property (nonatomic) CGFloat glowWidth;
@property (nonatomic, strong) UIColor *volumeColor;
@property (nonatomic) NSUInteger revision;
@end

@implementation MGlassSettings
@end

static MGlassSettings *MGSettings;
static BOOL MGPaused = NO;          // old renderer installed, or SpringBoard crashed while drawing
static NSString *MGPauseReason = nil;
static BOOL MGCrashPaused = NO;
static NSString * const MGRenderSessionKey = @"MGRenderSession";

static BOOL MGBoolSetting(NSString *key, BOOL fallback) {
    id value = MGCopySetting(key);
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : fallback;
}

static CGFloat MGFloatSetting(NSString *key, CGFloat fallback, CGFloat minimum, CGFloat maximum) {
    id value = MGCopySetting(key);
    CGFloat result = [value respondsToSelector:@selector(doubleValue)] ? (CGFloat)[value doubleValue] : fallback;
    if (!isfinite(result)) result = fallback;
    return MIN(maximum, MAX(minimum, result));
}

static UIColor *MGColorFromHex(id input) {
    if (![input isKindOfClass:NSString.class]) return nil;
    NSString *hex = [[(NSString *)input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] uppercaseString];
    if ([hex hasPrefix:@"#"]) hex = [hex substringFromIndex:1];
    if (hex.length != 6) return nil;
    unsigned int value = 0;
    if (![[NSScanner scannerWithString:hex] scanHexInt:&value]) return nil;
    return [UIColor colorWithRed:((value >> 16) & 0xFF) / 255.0 green:((value >> 8) & 0xFF) / 255.0 blue:(value & 0xFF) / 255.0 alpha:1.0];
}

static void MGReloadSettings(void) {
    CFPreferencesAppSynchronize(MGSettingsDomain);
    MGlassSettings *s = MGSettings ?: [MGlassSettings new];
    s.licensed = MGStoredLicenseActive();
    s.enabled = s.licensed && MGBoolSetting(@"CCModuleBackgroundsEnabled", NO);
    s.removeBlur = MGBoolSetting(@"CCModuleRemoveBlur", YES);
    s.glow = MGBoolSetting(@"CCModuleControlGlowEnabled", YES);
    s.roundModules = MGBoolSetting(@"CCModuleRoundModules", NO);
    s.columns = MGBoolSetting(@"CCModuleFiveColumns", NO) ? 5 : 4;
    s.realToggles = MGBoolSetting(@"CCModuleRealToggles", NO);

    s.connectivityWidth = 2; s.connectivityHeight = 2;
    NSString *connSize = MGCopySetting(@"CCModuleConnectivitySize");
    NSArray<NSString *> *parts = [connSize isKindOfClass:NSString.class] ? [connSize componentsSeparatedByString:@"x"] : nil;
    if (parts.count == 2) {
        s.connectivityWidth = (NSUInteger)MIN(5, MAX(2, parts[0].integerValue));
        s.connectivityHeight = (NSUInteger)MIN(5, MAX(2, parts[1].integerValue));
    }
    s.raisedIcons = MGBoolSetting(@"CCModuleGlassIcons", NO);
    s.glassButtons = MGBoolSetting(@"CCModuleGlassButtons", YES);
    s.sliderPercent = MGBoolSetting(@"CCModuleSliderPercent", NO);
    s.opacity = MGFloatSetting(@"CCModuleBackgroundOpacity", 1.0, 0.25, 1.0);
    s.glowIntensity = MGFloatSetting(@"CCModuleControlGlowIntensity", 0.8, 0.1, 1.0);
    s.glowWidth = MGFloatSetting(@"CCModuleControlGlowWidth", 1.5, 0.5, 4.0);
    s.volumeColor = MGBoolSetting(@"CCModuleVolumeIconColorEnabled", NO) ? MGColorFromHex(MGCopySetting(@"CCModuleVolumeIconColor")) : nil;
    s.revision += 1;
    MGSettings = s;
    MGDebugLogging = MGBoolSetting(@"CCModuleDebugLogging", NO);
}

#pragma mark - Images

static NSMutableDictionary<NSString *, UIImage *> *MGImageCache;   // no eviction: NSCache's cost limit thrashed with many photos
static NSMutableSet<NSString *> *MGMissingImages;
static NSMutableSet<NSString *> *MGLoadingImages;
static dispatch_queue_t MGImageQueue;
static NSUInteger MGImageRevision = 1;     // bumps when any photo changes (re-draw signal)
static NSUInteger MGImageGeneration = 1;   // bumps only when photos are reset (cancels loads)
static CGFloat MGScreenScale = 0.0;
static void MGRefreshAll(NSString *reason);
static BOOL MGImageRefreshPending = NO;
static void MGScheduleImageRefresh(void) {
    if (MGImageRefreshPending) return;
    MGImageRefreshPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        MGImageRefreshPending = NO;
        MGRefreshAll(@"image-loaded");
    });
}

// Decodes a small, screen-sized copy. Full-resolution camera photos would
// otherwise cost ~48 MB each inside SpringBoard.
static UIImage *MGDecodeImage(NSString *path, CGFloat scale) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!source) return nil;
    NSDictionary *options = @{
        (__bridge id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge id)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge id)kCGImageSourceShouldCacheImmediately: @YES,
        (__bridge id)kCGImageSourceThumbnailMaxPixelSize: @640,
    };
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!image) return nil;
    UIImage *result = [UIImage imageWithCGImage:image scale:scale orientation:UIImageOrientationUp];
    CGImageRelease(image);
    return result;
}

static UIImage *MGImageForSlot(NSString *slot) {
    if (!slot.length) return nil;
    UIImage *cached = [MGImageCache objectForKey:slot];
    if (cached || [MGMissingImages containsObject:slot] || [MGLoadingImages containsObject:slot]) return cached;
    [MGLoadingImages addObject:slot];
    NSUInteger generation = MGImageGeneration;
    if (MGScreenScale <= 0) MGScreenScale = UIScreen.mainScreen.scale ?: 3.0;
    CGFloat scale = MGScreenScale;
    dispatch_async(MGImageQueue, ^{
        NSString *path = MGImagePathForSlot(slot);
        UIImage *image = [NSFileManager.defaultManager fileExistsAtPath:path] ? MGDecodeImage(path, scale) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            [MGLoadingImages removeObject:slot];
            if (generation != MGImageGeneration) return;   // photos were reset meanwhile; the refresh reloads them
            if (image) {
                MGImageCache[slot] = image;
                MGInfo(@"photo loaded slot=%@ size=%@", slot, NSStringFromCGSize(image.size));
                MGImageRevision += 1;
                MGScheduleImageRefresh();
            } else {
                [MGMissingImages addObject:slot];
                MGTrace(@"no photo file for slot=%@ (%@)", slot, MGImagePathForSlot(slot));
            }
        });
    });
    return nil;
}

static void MGResetImages(void) {
    MGImageGeneration += 1;
    [MGImageCache removeAllObjects];
    [MGMissingImages removeAllObjects];
    MGImageRevision += 1;
}

// The photo files as they are on disk (name, size, change time). Settings
// notifications arrive for many reasons, NextAura's included; photos are only
// thrown away and reloaded when this really changes.
static NSString *MGLastPhotoSignature;
static NSString *MGPhotoSignature(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray *names = [[fm contentsOfDirectoryAtPath:MGImageDirectory error:nil] sortedArrayUsingSelector:@selector(compare:)];
    NSMutableString *signature = [NSMutableString string];
    for (NSString *name in names) {
        NSDictionary *a = [fm attributesOfItemAtPath:[MGImageDirectory stringByAppendingPathComponent:name] error:nil];
        [signature appendFormat:@"%@:%llu:%.3f;", name, a.fileSize, a.fileModificationDate.timeIntervalSince1970];
    }
    return signature;
}

// Decodes every photo in the background, so opening Control Center never waits
// for a file (the module would show Apple's grey background meanwhile).
static void MGPreloadPhotos(void) {
    for (NSString *slot in MGModuleSlots()) {
        if ([NSFileManager.defaultManager fileExistsAtPath:MGImagePathForSlot(slot)]) MGImageForSlot(slot);
    }
}

static BOOL MGPhotosChanged(void) {
    NSString *now = MGPhotoSignature();
    if ([now isEqualToString:MGLastPhotoSignature ?: @""]) return NO;
    MGLastPhotoSignature = now;
    return YES;
}

#pragma mark - Module identity

static NSString *MGNormalize(NSString *input) {
    NSMutableString *result = [NSMutableString string];
    NSString *lower = input.lowercaseString ?: @"";
    NSCharacterSet *allowed = NSCharacterSet.alphanumericCharacterSet;
    for (NSUInteger i = 0; i < lower.length; i++) {
        unichar c = [lower characterAtIndex:i];
        if ([allowed characterIsMember:c]) [result appendFormat:@"%C", c];
    }
    return result;
}

static void MGAddIdentifier(id value, NSMutableArray<NSString *> *out, NSInteger depth) {
    if (!value || depth > 2) return;
    if ([value isKindOfClass:NSString.class]) {
        if ([(NSString *)value length]) [out addObject:value];
        return;
    }
    [out addObject:NSStringFromClass([value class]) ?: @""];
    for (NSString *key in @[@"bundleIdentifier", @"displayName", @"moduleIdentifier", @"identifier"]) {
        @try {
            id nested = [value valueForKey:key];
            if (nested && nested != value) MGAddIdentifier(nested, out, depth + 1);
        } @catch (__unused NSException *e) {}
    }
}

static BOOL MGContainsAny(NSString *blob, NSArray<NSString *> *needles) {
    for (NSString *needle in needles) if ([blob containsString:needle]) return YES;
    return NO;
}

// Uses only the module's own identifiers, never its parent's, so a shared
// container can't make every module look like Brightness or Volume.
static NSString *MGSlotForController(UIViewController *controller) {
    NSMutableArray<NSString *> *ids = [NSMutableArray arrayWithObject:NSStringFromClass(controller.class) ?: @""];
    for (NSString *key in @[@"moduleIdentifier", @"_moduleIdentifier", @"identifier", @"_identifier",
                            @"module", @"_module", @"contentModule", @"_contentModule"]) {
        @try {
            id value = [controller valueForKey:key];
            if (value && value != controller) MGAddIdentifier(value, ids, 0);
        } @catch (__unused NSException *e) {}
    }
    NSString *b = MGNormalize([ids componentsJoinedByString:@"|"]);
    if (MGContainsAny(b, @[@"comapplemediaremotecontrolcenteraudio", @"mediacontrolsaudiomodule", @"audiomodule", @"volume"])) return @"volume";
    if (MGContainsAny(b, @[@"comapplecontrolcenterdisplaymodule", @"ccuidisplaymodule", @"displaymodule", @"brightness"])) return @"brightness";
    if (MGContainsAny(b, @[@"comapplemediaremotecontrolcenternowplaying", @"mediacontrolsmodule", @"nowplaying"])) return @"media";
    if (MGContainsAny(b, @[@"comapplereplaykitcontrolcenterscreencapture", @"rpcontrolcentermodule", @"screencapture", @"screenrecord"])) return @"screenrecording";
    if (MGContainsAny(b, @[@"comapplemediaremotecontrolcenterairplaymirroring", @"mpavairplaymirroringmodule", @"screenmirror", @"airplaymirror"])) return @"screenmirroring";
    if (MGContainsAny(b, @[@"comapplecontrolcenterconnectivitymodule", @"ccuiconnectivitymodule"])) return @"connectivity";
    if (MGContainsAny(b, @[@"comapplecontrolcenterorientationlockmodule", @"ccuiorientationlockmodule", @"rotationlock"])) return @"orientation";
    if (MGContainsAny(b, @[@"comapplecontrolcenterlowpowermodule", @"ccuilowpowermodule", @"batterysaver"])) return @"lowpower";
    if (MGContainsAny(b, @[@"comapplecontrolcenterdarkmodemodule", @"darkmode", @"appearancemodule"])) return @"darkmode";
    if (MGContainsAny(b, @[@"comapplefocusuimodule", @"fccccontrolcentermodule", @"donotdisturb"])) return @"focus";
    if (MGContainsAny(b, @[@"comapplecontrolcenterflashlightmodule", @"ccuiflashlightmodule", @"torch"])) return @"flashlight";
    if (MGContainsAny(b, @[@"comapplemobiletimercontrolcentertimer", @"mtcctimermodule"])) return @"timer";
    if ([b containsString:@"calculator"]) return @"calculator";
    if (MGContainsAny(b, @[@"comapplecontrolcentercameramodule", @"ccuicameramodule"])) return @"camera";
    if (MGContainsAny(b, @[@"comappleaccessibilitycontrolcenterhearingdevices", @"hacccontentmodule", @"hearing"])) return @"hearing";
    if (MGContainsAny(b, @[@"quicknote", @"mobilenotes", @"notesmodule"])) return @"notes";
    if (MGContainsAny(b, @[@"homecontrol", @"homekit", @"homemodule"])) return @"home";
    return @"other";
}

static BOOL MGIsSliderSlot(NSString *slot) {
    return [slot isEqualToString:@"brightness"] || [slot isEqualToString:@"volume"];
}

#pragma mark - View helpers

static BOOL MGClassContains(UIView *view, NSArray<NSString *> *needles) {
    NSString *name = NSStringFromClass(view.class).lowercaseString;
    for (NSString *needle in needles) if ([name containsString:needle]) return YES;
    return NO;
}

// Anything a person reads or taps. These are never covered, hidden or moved.
static BOOL MGIsForeground(UIView *view) {
    if ([view isKindOfClass:UILabel.class] || [view isKindOfClass:UIImageView.class] || [view isKindOfClass:UIControl.class]) return YES;
    return MGClassContains(view, @[@"glyph", @"packageview", @"label", @"icon", @"button", @"toggle", @"slider"]);
}

static BOOL MGSubtreeHasForeground(UIView *view, NSInteger depth) {
    if (!view || depth > 12) return NO;
    if (view.tag == MGPhotoTag) return NO;
    if (MGIsForeground(view)) return YES;
    for (UIView *child in view.subviews) if (MGSubtreeHasForeground(child, depth + 1)) return YES;
    return NO;
}

static BOOL MGSizeLooksExpanded(CGSize size) {
    CGFloat w = fabs(size.width), h = fabs(size.height);
    CGSize screen = UIScreen.mainScreen.bounds.size;
    CGFloat sw = MIN(screen.width, screen.height), sh = MAX(screen.width, screen.height);
    CGFloat shortSide = MIN(w, h), longSide = MAX(w, h);
    if (w <= 1 || h <= 1) return YES;
    return (shortSide >= sw * 0.72 && longSide >= sh * 0.38) || shortSide >= sw * 0.90 || longSide >= sh * 0.68;
}

// Apple's module platter: a material/background view roughly the size of the
// whole tile that contains nothing a person reads or taps.
static NSInteger MGPlatterScore(UIView *candidate, UIView *root) {
    if (candidate == root || candidate.tag == MGPhotoTag || candidate.hidden) return NSIntegerMin;
    if (!MGClassContains(candidate, @[@"material", @"background", @"platter"])) return NSIntegerMin;
    CGRect rect = [candidate convertRect:candidate.bounds toView:root];
    CGFloat rw = CGRectGetWidth(root.bounds), rh = CGRectGetHeight(root.bounds);
    CGFloat w = CGRectGetWidth(rect), h = CGRectGetHeight(rect);
    if (rw <= 1 || rh <= 1 || w <= 1 || h <= 1) return NSIntegerMin;
    CGFloat area = (w * h) / (rw * rh);
    if (area < 0.70 || area > 1.30 || w / rw < 0.80 || h / rh < 0.80) return NSIntegerMin;
    CGFloat offset = hypot(CGRectGetMidX(rect) - CGRectGetMidX(root.bounds), CGRectGetMidY(rect) - CGRectGetMidY(root.bounds));
    if (offset > MAX(rw, rh) * 0.15) return NSIntegerMin;
    if (MGSubtreeHasForeground(candidate, 0)) return NSIntegerMin;
    NSInteger score = 10000 - (NSInteger)(fabs(area - 1.0) * 8000.0) - (NSInteger)(offset * 40.0);
    // Apple keeps some module-sized layers permanently invisible; prefer the one
    // actually drawing the grey (or the one Module Glass itself made invisible).
    if (candidate.alpha < 0.01 && !objc_getAssociatedObject(candidate, @selector(alpha))) score -= 5000;
    if (MGClassContains(candidate, @[@"module"])) score += 600;
    if ([NSStringFromClass(candidate.class) isEqualToString:@"MTMaterialView"]) score += 400;
    return score;
}

static void MGFindPlatterIn(UIView *node, UIView *root, NSInteger depth, UIView **best, NSInteger *bestScore) {
    if (!node || depth > 8) return;
    for (UIView *child in node.subviews) {
        if (child.tag == MGPhotoTag) continue;
        // Never look inside a slider: its fill material is module-sized too.
        if ([NSStringFromClass(child.class) containsString:@"Slider"]) continue;
        NSInteger score = MGPlatterScore(child, root);
        if (score > *bestScore) { *best = child; *bestScore = score; }
        MGFindPlatterIn(child, root, depth + 1, best, bestScore);
    }
}

static UIView *MGFindPlatter(UIView *root) {
    UIView *best = nil;
    NSInteger bestScore = NSIntegerMin;
    MGFindPlatterIn(root, root, 0, &best, &bestScore);
    return best;
}

// The Brightness or Volume slider inside this compact tile. Spare sliders iOS
// keeps around (alpha 0 or placed outside the tile) don't count.
static void MGCollectSliders(UIView *node, UIView *root, NSInteger depth, NSMutableArray<UIView *> *out) {
    if (!node || depth > 14 || node.tag == MGPhotoTag) return;
    static Class ccSlider, mruSlider;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ccSlider = NSClassFromString(@"CCUIContinuousSliderView");
        mruSlider = NSClassFromString(@"MRUContinuousSliderView");
    });
    if ((ccSlider && [node isKindOfClass:ccSlider]) || (mruSlider && [node isKindOfClass:mruSlider])) {
        // Only the slider's own alpha counts: iOS fades the whole module while
        // another module is open, and that must not count as "no slider".
        if (!node.hidden && node.alpha >= 0.05) {
            CGRect r = [node convertRect:node.bounds toView:root];
            CGRect overlap = CGRectIntersection(r, root.bounds);
            if (!CGRectIsNull(overlap) && overlap.size.width >= r.size.width * 0.9 && overlap.size.height >= r.size.height * 0.9) [out addObject:node];
        }
        return;
    }
    for (UIView *child in node.subviews) MGCollectSliders(child, root, depth + 1, out);
}

static UIView *MGFindActiveSlider(UIView *root) {
    NSMutableArray<UIView *> *sliders = [NSMutableArray array];
    MGCollectSliders(root, root, 0, sliders);
    UIView *best = nil;
    CGFloat bestArea = 0;
    for (UIView *slider in sliders) {
        CGFloat area = slider.bounds.size.width * slider.bounds.size.height;
        if (area > bestArea) { best = slider; bestArea = area; }
    }
    return best;
}

// Apple's slider fill: a clipping view whose full-slider-size MTMaterialView is
// shifted to show the current level. The photo goes inside that material, so
// it is clipped and moved by Apple exactly like the white fill.
static UIView *MGFindFillMaterial(UIView *slider) {
    CGFloat w = slider.bounds.size.width, h = slider.bounds.size.height;
    if (w <= 1 || h <= 1) return nil;
    UIView *best = nil;
    CGFloat bestScore = -1;
    NSMutableArray<UIView *> *hosts = [NSMutableArray arrayWithArray:slider.subviews];
    for (UIView *direct in slider.subviews) [hosts addObjectsFromArray:direct.subviews];
    for (UIView *host in hosts) {
        if (host.tag == MGPhotoTag || !host.clipsToBounds || [host isKindOfClass:UIControl.class] || [host isKindOfClass:UIImageView.class]) continue;
        if (fabs(host.bounds.size.width - w) > MAX(3.0, w * 0.12)) continue;
        for (UIView *material in host.subviews) {
            if (![NSStringFromClass(material.class) isEqualToString:@"MTMaterialView"]) continue;
            if (fabs(material.bounds.size.width - w) > MAX(3.0, w * 0.12) || fabs(material.bounds.size.height - h) > MAX(3.0, h * 0.12)) continue;
            if (material.subviews.count) continue;
            CGRect hostRect = [host convertRect:host.bounds toView:slider];
            CGFloat score = 1.0 - fabs(CGRectGetMaxY(hostRect) - h) / h;
            if (score > bestScore) { bestScore = score; best = material; }
        }
    }
    return bestScore >= 0.80 ? best : nil;
}

static void MGDescribeTreeTo(UIView *view, UIView *root, NSInteger depth, NSInteger maxDepth, NSMutableString *out) {
    if (!view || depth > maxDepth) return;
    CGColorRef bg = view.layer.backgroundColor;
    [out appendFormat:@"\n%@%@%@ frame=%@ clip=%d alpha=%.2f hidden=%d radius=%.1f bg=%.2f layers=%lu", [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0],
        view.tag == MGPhotoTag ? @"[MODULE GLASS PHOTO] " : @"", NSStringFromClass(view.class),
        NSStringFromCGRect([view convertRect:view.bounds toView:root]), view.clipsToBounds, view.alpha, view.hidden, view.layer.cornerRadius,
        bg ? CGColorGetAlpha(bg) : 0.0, (unsigned long)view.layer.sublayers.count];
    for (UIView *child in view.subviews) MGDescribeTreeTo(child, root, depth + 1, maxDepth, out);
}

static void MGDescribeTree(UIView *view, UIView *root, NSInteger depth, NSMutableString *out) {
    MGDescribeTreeTo(view, root, depth, 6, out);
}

// Copies Apple's own shape (radius, curve and any shape mask) onto the photo.
static void MGCopyShape(UIImageView *photo, UIView *source) {
    CALayer *layer = source.layer;
    CGFloat radius = layer.cornerRadius;
    photo.layer.cornerCurve = layer.cornerCurve ?: kCACornerCurveContinuous;
    photo.layer.maskedCorners = layer.maskedCorners ?: (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner);
    photo.layer.mask = nil;
    if ([layer.mask isKindOfClass:CAShapeLayer.class] && ((CAShapeLayer *)layer.mask).path && source.bounds.size.width > 0 && source.bounds.size.height > 0) {
        CAShapeLayer *sourceMask = (CAShapeLayer *)layer.mask;
        CGAffineTransform scale = CGAffineTransformMakeScale(photo.bounds.size.width / source.bounds.size.width,
                                                             photo.bounds.size.height / source.bounds.size.height);
        CGPathRef path = CGPathCreateCopyByTransformingPath(sourceMask.path, &scale);
        CAShapeLayer *mask = [CAShapeLayer layer];
        mask.frame = photo.bounds;
        mask.path = path;
        mask.fillRule = sourceMask.fillRule;
        photo.layer.mask = mask;
        if (path) CGPathRelease(path);
    }
    photo.layer.cornerRadius = MAX(0.0, radius);
    photo.clipsToBounds = YES;
}

static BOOL MGHasShape(UIView *view) {
    return view.layer.cornerRadius > 0.5 || [view.layer.mask isKindOfClass:CAShapeLayer.class];
}

// The view that actually rounds the tile: the platter itself, or the nearest
// same-sized ancestor (or child) that carries Apple's corner radius or mask.
static UIView *MGShapeSource(UIView *platter, UIView *root) {
    if (!platter) return MGHasShape(root) ? root : nil;
    if (MGHasShape(platter)) return platter;
    CGSize target = platter.bounds.size;
    BOOL (^sameSize)(UIView *) = ^BOOL(UIView *v) {
        return fabs(v.bounds.size.width - target.width) <= MAX(4.0, target.width * 0.06) &&
               fabs(v.bounds.size.height - target.height) <= MAX(4.0, target.height * 0.06);
    };
    for (UIView *v = platter.superview; v; v = v.superview) {
        if (MGHasShape(v) && sameSize(v)) return v;
        if (v == root) break;
    }
    for (UIView *child in platter.subviews) {
        if (child.tag != MGPhotoTag && MGHasShape(child) && sameSize(child)) return child;
    }
    return nil;
}

#pragma mark - Per-module state

@interface MGlassTile : NSObject
@property (nonatomic, weak) UIViewController *controller;
@property (nonatomic, copy) NSString *slot;
@property (nonatomic, strong) UIImageView *photo;
@property (nonatomic, weak) UIView *dimmedPlatter;
@property (nonatomic) CGFloat platterAlpha;
@property (nonatomic, weak) UIImageView *tintedGlyph;
@property (nonatomic, strong) UIColor *glyphTint;
@property (nonatomic) UIImageRenderingMode glyphMode;
@property (nonatomic, strong) NSHashTable<UIView *> *glowViews;
@property (nonatomic) BOOL transitioning;
@property (nonatomic, copy) NSString *signature;
@property (nonatomic) BOOL reportedMissingFill;
@property (nonatomic) CFTimeInterval retryAfter;
@property (nonatomic, weak) UIView *fillMaterial;
@property (nonatomic) BOOL failed;          // an exception happened; this module stays native
@property (nonatomic, copy) NSString *lastDecision;
@property (nonatomic) BOOL dumpedTree;
@property (nonatomic, strong) NSMapTable<UIView *, NSNumber *> *hiddenSliderBackgrounds;  // view -> Apple's alpha
@property (nonatomic, weak) UIView *roundedFillHost;
@property (nonatomic) CGFloat fillHostRadius;
@property (nonatomic, copy) NSString *fillHostCurve;
@property (nonatomic, weak) UIView *clearedSlider;          // slider whose layer background colour was cleared
@property (nonatomic, strong) id sliderBackgroundColor;     // Apple's CGColor, restored later
@property (nonatomic, strong) NSMapTable<CALayer *, NSDictionary *> *restyledGlyphLayers;
@property (nonatomic, strong) NSMapTable<UILabel *, UIColor *> *restyledLabels;
@property (nonatomic) BOOL wantsSliderPhoto;
@property (nonatomic, copy) NSString *sliderIssue;            // last logged slider problem               // photo should currently be showing on the slider
@property (nonatomic) BOOL repairScheduled;
@property (nonatomic) NSUInteger imageGeneration;          // MGImageGeneration when photo.image was set
@property (nonatomic) CFTimeInterval repairWindowStart;
@property (nonatomic) NSUInteger repairsInWindow;
@property (nonatomic, strong) NSHashTable<UIView *> *bubbleViews;
@end

@implementation MGlassTile
@end

@interface MGlassWeakTile : NSObject
@property (nonatomic, weak) MGlassTile *tile;
@end

@implementation MGlassWeakTile
@end

static char MGTileKey;
static char MGGlowSavedKey;
static NSHashTable<UIViewController *> *MGControllers;

static MGlassTile *MGTileForController(UIViewController *controller) {
    MGlassTile *tile = objc_getAssociatedObject(controller, &MGTileKey);
    if (!tile) {
        tile = [MGlassTile new];
        tile.controller = controller;
        tile.glowViews = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(controller, &MGTileKey, tile, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [MGControllers addObject:controller];
    }
    return tile;
}

static UIImageView *MGPhotoFor(MGlassTile *tile) {
    if (!tile.photo) {
        UIImageView *photo = [[UIImageView alloc] initWithFrame:CGRectZero];
        photo.tag = MGPhotoTag;
        photo.userInteractionEnabled = NO;
        photo.contentMode = UIViewContentModeScaleAspectFill;
        photo.clipsToBounds = YES;
        photo.accessibilityElementsHidden = YES;
        tile.photo = photo;
    }
    return tile.photo;
}

#pragma mark - Restorable changes

static void MGRestorePlatter(MGlassTile *tile) {
    UIView *platter = tile.dimmedPlatter;
    if (platter) {
        platter.alpha = tile.platterAlpha;
        objc_setAssociatedObject(platter, @selector(alpha), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    tile.dimmedPlatter = nil;
}

static void MGDimPlatter(MGlassTile *tile, UIView *platter) {
    if (tile.dimmedPlatter == platter) {
        if (platter.alpha != 0.0) platter.alpha = 0.0;
        return;
    }
    MGRestorePlatter(tile);
    tile.platterAlpha = platter.alpha;
    tile.dimmedPlatter = platter;
    objc_setAssociatedObject(platter, @selector(alpha), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    platter.alpha = 0.0;
}

static void MGRemoveGlow(MGlassTile *tile) {
    for (UIView *view in tile.glowViews.allObjects) {
        NSDictionary *saved = objc_getAssociatedObject(view, &MGGlowSavedKey);
        if (!saved) continue;
        CALayer *layer = view.layer;
        layer.shadowColor = (__bridge CGColorRef)saved[@"color"];
        layer.shadowOpacity = [saved[@"opacity"] floatValue];
        layer.shadowRadius = [saved[@"radius"] doubleValue];
        layer.shadowOffset = [saved[@"offset"] CGSizeValue];
        objc_setAssociatedObject(view, &MGGlowSavedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [tile.glowViews removeAllObjects];
}

static void MGCollectGlyphs(UIView *node, NSInteger depth, NSMutableArray<UIView *> *out) {
    if (!node || depth > 16 || node.tag == MGPhotoTag || node.hidden) return;
    if ([NSStringFromClass(node.class) containsString:@"Slider"]) return;
    if ([node isKindOfClass:UILabel.class] || [node isKindOfClass:UIImageView.class] || MGClassContains(node, @[@"glyph", @"packageview"])) {
        [out addObject:node];
        return;
    }
    for (UIView *child in node.subviews) MGCollectGlyphs(child, depth + 1, out);
}

// A soft white shadow on each glyph and label. Only shadow properties change;
// size, position, colour and visibility stay Apple's.
static void MGApplyGlowStyle(MGlassTile *tile, UIView *root, BOOL raised) {
    NSMutableArray<UIView *> *glyphs = [NSMutableArray array];
    MGCollectGlyphs(root, 0, glyphs);
    CGFloat opacity = MGSettings.glowIntensity, radius = MGSettings.glowWidth * 2.0;
    for (UIView *view in glyphs) {
        CALayer *layer = view.layer;
        if (!objc_getAssociatedObject(view, &MGGlowSavedKey)) {
            NSMutableDictionary *saved = [NSMutableDictionary dictionary];
            if (layer.shadowColor) saved[@"color"] = (__bridge id)layer.shadowColor;
            saved[@"opacity"] = @(layer.shadowOpacity);
            saved[@"radius"] = @(layer.shadowRadius);
            saved[@"offset"] = [NSValue valueWithCGSize:layer.shadowOffset];
            objc_setAssociatedObject(view, &MGGlowSavedKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (raised) {
            layer.shadowColor = UIColor.blackColor.CGColor;   // live icon lifted off the photo
            layer.shadowOpacity = 0.55f;
            layer.shadowRadius = 1.6;
            layer.shadowOffset = CGSizeMake(0.0, 1.5);
        } else {
            layer.shadowColor = UIColor.whiteColor.CGColor;
            layer.shadowOpacity = (float)opacity;
            layer.shadowRadius = radius;
            layer.shadowOffset = CGSizeZero;
        }
        [tile.glowViews addObject:view];
    }
}

static void MGApplyGlow(MGlassTile *tile, UIView *root) { MGApplyGlowStyle(tile, root, NO); }

static void MGRestoreGlyphTint(MGlassTile *tile) {
    UIImageView *glyph = tile.tintedGlyph;
    if (glyph) {
        if (glyph.image) glyph.image = [glyph.image imageWithRenderingMode:tile.glyphMode];
        glyph.tintColor = tile.glyphTint;
    }
    tile.tintedGlyph = nil;
    tile.glyphTint = nil;
}

static UIImageView *MGFindVolumeGlyph(UIView *slider) {
    UIImageView *best = nil;
    NSInteger bestScore = -1;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:slider];
    while (stack.count) {
        UIView *view = stack.lastObject;
        [stack removeLastObject];
        if (view.tag == MGPhotoTag) continue;
        [stack addObjectsFromArray:view.subviews];
        if (![view isKindOfClass:UIImageView.class] || view.hidden || !((UIImageView *)view).image) continue;
        CGRect r = [view convertRect:view.bounds toView:slider];
        if (r.size.width < 8 || r.size.height < 8 || r.size.width > 64 || r.size.height > 64) continue;
        NSInteger score = 1000;
        if (CGRectGetMidY(r) > slider.bounds.size.height * 0.55) score += 1800;
        if (fabs(CGRectGetMidX(r) - CGRectGetMidX(slider.bounds)) < slider.bounds.size.width * 0.35) score += 900;
        UIView *cursor = view;
        for (NSInteger i = 0; i < 4 && cursor; i++, cursor = cursor.superview) {
            if (MGClassContains(cursor, @[@"glyph", @"speaker", @"volume", @"audio", @"icon"])) { score += 3000; break; }
        }
        if (score > bestScore) { bestScore = score; best = (UIImageView *)view; }
    }
    return best;
}

static void MGApplyGlyphTint(MGlassTile *tile, UIView *slider, UIColor *color) {
    UIImageView *glyph = slider ? MGFindVolumeGlyph(slider) : nil;
    if (glyph != tile.tintedGlyph) MGRestoreGlyphTint(tile);
    if (!glyph) return;
    if (!tile.tintedGlyph) {
        tile.glyphTint = glyph.tintColor;
        tile.glyphMode = glyph.image.renderingMode;
        tile.tintedGlyph = glyph;
    }
    if (glyph.image.renderingMode != UIImageRenderingModeAlwaysTemplate) glyph.image = [glyph.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (![glyph.tintColor isEqual:color]) glyph.tintColor = color;
}

#pragma mark - Glass buttons and raised icons

static NSString * const MGGlossLayerName = @"MGGloss";
static char MGBubbleSavedKey;

static CALayer *MGNamedSublayer(CALayer *parent, NSString *name) {
    for (CALayer *layer in parent.sublayers) if ([layer.name isEqualToString:name]) return layer;
    return nil;
}

// Glass bubbles in place of Apple's flat round buttons (Wi-Fi, Bluetooth, Focus...).
static BOOL MGIsRoundButton(UIView *view) {
    NSString *name = NSStringFromClass(view.class);
    return [name hasSuffix:@"RoundButton"] && ![name containsString:@"Labeled"];
}

static void MGCollectRoundButtons(UIView *node, NSInteger depth, NSMutableArray<UIView *> *out) {
    if (!node || depth > 16 || node.tag == MGPhotoTag || node.hidden) return;
    if (MGIsRoundButton(node)) { [out addObject:node]; return; }
    for (UIView *child in node.subviews) MGCollectRoundButtons(child, depth + 1, out);
}

static CALayer *MGMakeGloss(CGRect b) {
    CALayer *gloss = [CALayer layer];
    gloss.name = MGGlossLayerName;
    gloss.frame = b;
    gloss.cornerRadius = MIN(b.size.width, b.size.height) / 2.0;
    gloss.masksToBounds = YES;
    // shiny cap over the top half
    CAGradientLayer *cap = [CAGradientLayer layer];
    cap.type = kCAGradientLayerRadial;
    cap.frame = CGRectMake(b.size.width * 0.08, -b.size.height * 0.06, b.size.width * 0.84, b.size.height * 0.62);
    cap.colors = @[(id)[UIColor colorWithWhite:1.0 alpha:0.50].CGColor, (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor];
    cap.startPoint = CGPointMake(0.5, 0.42);
    cap.endPoint = CGPointMake(1.0, 1.0);
    [gloss addSublayer:cap];
    // bright rim on top, fading out towards the bottom
    CAShapeLayer *ringMask = [CAShapeLayer layer];
    ringMask.frame = b;
    ringMask.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(b, 0.9, 0.9)].CGPath;
    ringMask.fillColor = UIColor.clearColor.CGColor;
    ringMask.strokeColor = UIColor.blackColor.CGColor;
    ringMask.lineWidth = 1.6;
    CAGradientLayer *rim = [CAGradientLayer layer];
    rim.frame = b;
    rim.colors = @[(id)[UIColor colorWithWhite:1.0 alpha:0.85].CGColor, (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor];
    rim.locations = @[@0.0, @0.62];
    rim.mask = ringMask;
    [gloss addSublayer:rim];
    return gloss;
}

static void MGApplyBubble(MGlassTile *tile, UIView *button) {
    if (!tile.bubbleViews) tile.bubbleViews = [NSHashTable weakObjectsHashTable];
    for (UIView *bg in button.subviews) {
        if (bg.tag == MGPhotoTag || MGIsForeground(bg) || bg.bounds.size.width < 16) continue;
        if (fabs(bg.bounds.size.width - bg.bounds.size.height) > 3) continue;
        NSMutableDictionary *saved = objc_getAssociatedObject(bg, &MGBubbleSavedKey);
        if (!saved) {
            saved = [NSMutableDictionary dictionary];
            if (bg.backgroundColor) saved[@"color"] = bg.backgroundColor;
            objc_setAssociatedObject(bg, &MGBubbleSavedKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        // Apple's solid green/blue becomes a tint inside clear glass.
        UIColor *original = saved[@"color"];
        CGFloat h = 0, s = 0, v = 0, a = 0;
        if (original && [original getHue:&h saturation:&s brightness:&v alpha:&a] && s > 0.3 && a > 0.5) {
            UIColor *tint = [original colorWithAlphaComponent:0.55];
            if (![bg.backgroundColor isEqual:tint]) bg.backgroundColor = tint;
        }
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        CALayer *gloss = MGNamedSublayer(bg.layer, MGGlossLayerName);
        if (!gloss || !CGRectEqualToRect(gloss.frame, bg.bounds)) {
            [gloss removeFromSuperlayer];
            gloss = MGMakeGloss(bg.bounds);
            [bg.layer addSublayer:gloss];
        } else if (bg.layer.sublayers.lastObject != gloss) {
            [gloss removeFromSuperlayer];
            [bg.layer addSublayer:gloss];
        }
        [CATransaction commit];
        [tile.bubbleViews addObject:bg];
    }
}

static void MGRemoveBubbles(MGlassTile *tile) {
    for (UIView *bg in tile.bubbleViews.allObjects) {
        [MGNamedSublayer(bg.layer, MGGlossLayerName) removeFromSuperlayer];
        NSDictionary *saved = objc_getAssociatedObject(bg, &MGBubbleSavedKey);
        if (saved) bg.backgroundColor = saved[@"color"];
        objc_setAssociatedObject(bg, &MGBubbleSavedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [tile.bubbleViews removeAllObjects];
}

static void MGApplyGlassButtons(MGlassTile *tile, UIView *root, BOOL showing) {
    if (showing && MGSettings.glassButtons) {
        NSMutableArray<UIView *> *buttons = [NSMutableArray array];
        MGCollectRoundButtons(root, 0, buttons);
        for (UIView *button in buttons) MGApplyBubble(tile, button);
    } else {
        MGRemoveBubbles(tile);
    }
}

static BOOL MGWantsRound(NSString *slot);

#pragma mark - Slider look (no grey empty part, rounded fill)

// Something a person reads in a slider: icons, labels, percentage text.
static BOOL MGSliderGlyphLike(UIView *view) {
    if ([view isKindOfClass:UILabel.class] || [view isKindOfClass:UIImageView.class] || [view isKindOfClass:UIControl.class]) return YES;
    return MGClassContains(view, @[@"glyph", @"packageview", @"label", @"icon", @"button"]);
}

static BOOL MGSliderSubtreeHasGlyph(UIView *view, NSInteger depth) {
    if (!view || depth > 12 || view.tag == MGPhotoTag) return NO;
    if (MGSliderGlyphLike(view)) return YES;
    for (UIView *child in view.subviews) if (MGSliderSubtreeHasGlyph(child, depth + 1)) return YES;
    return NO;
}

// Apple's grey "empty" layer: a slider-sized material/backdrop that is not
// the fill and holds no icon or text.
static void MGCollectSliderBackgrounds(UIView *node, UIView *slider, UIView *fillHost, NSInteger depth, NSMutableArray<UIView *> *out) {
    if (!node || depth > 5) return;
    for (UIView *child in node.subviews) {
        if (child.tag == MGPhotoTag || (fillHost && (child == fillHost || [child isDescendantOfView:fillHost]))) continue;
        BOOL holdsFill = fillHost && [fillHost isDescendantOfView:child];
        CGRect r = [child convertRect:child.bounds toView:slider];
        BOOL fullSize = r.size.width >= slider.bounds.size.width * 0.9 && r.size.height >= slider.bounds.size.height * 0.9;
        BOOL visual = MGClassContains(child, @[@"material", @"effect", @"backdrop", @"background", @"track"]);
        if (!holdsFill && fullSize && visual && !MGSliderSubtreeHasGlyph(child, 0)) {
            [out addObject:child];
            continue;
        }
        MGCollectSliderBackgrounds(child, slider, fillHost, depth + 1, out);
    }
}

static void MGRestoreFillHost(MGlassTile *tile) {
    UIView *host = tile.roundedFillHost;
    if (host) {
        host.layer.cornerRadius = tile.fillHostRadius;
        if (tile.fillHostCurve) host.layer.cornerCurve = tile.fillHostCurve;
    }
    tile.roundedFillHost = nil;
}

static void MGRestoreSliderGlyphs(MGlassTile *tile) {
    for (CALayer *layer in tile.restyledGlyphLayers.keyEnumerator.allObjects) {
        NSDictionary *saved = [tile.restyledGlyphLayers objectForKey:layer];
        layer.compositingFilter = saved[@"filter"];
        layer.filters = saved[@"filters"];
        if (saved[@"shadowSaved"]) {
            layer.shadowColor = (__bridge CGColorRef)saved[@"shadowColor"];
            layer.shadowOpacity = [saved[@"shadowOpacity"] floatValue];
            layer.shadowRadius = [saved[@"shadowRadius"] doubleValue];
            layer.shadowOffset = [saved[@"shadowOffset"] CGSizeValue];
        }
        if ([layer isKindOfClass:CAShapeLayer.class]) {
            ((CAShapeLayer *)layer).fillColor = (__bridge CGColorRef)saved[@"fill"];
            ((CAShapeLayer *)layer).strokeColor = (__bridge CGColorRef)saved[@"stroke"];
        }
    }
    [tile.restyledGlyphLayers removeAllObjects];
    for (UILabel *label in tile.restyledLabels.keyEnumerator.allObjects) {
        label.textColor = [tile.restyledLabels objectForKey:label];
    }
    [tile.restyledLabels removeAllObjects];
}

// White text with a soft dark halo: readable on bright and dark photos alike.
static void MGMakeLabelReadable(UILabel *label) {
    if (![label.textColor isEqual:UIColor.whiteColor]) label.textColor = UIColor.whiteColor;
    CALayer *layer = label.layer;
    if (layer.compositingFilter) layer.compositingFilter = nil;
    if (layer.filters.count) layer.filters = nil;
    if (layer.shadowOpacity < 0.44 || layer.shadowRadius != 3.0) {
        layer.shadowColor = UIColor.blackColor.CGColor;
        layer.shadowOpacity = 0.45;
        layer.shadowRadius = 3.0;
        layer.shadowOffset = CGSizeZero;
    }
}

static void MGRestyleGlyphLayer(MGlassTile *tile, CALayer *layer, NSInteger depth) {
    if (!layer || depth > 10) return;
    if (![tile.restyledGlyphLayers objectForKey:layer]) {
        NSMutableDictionary *saved = [NSMutableDictionary dictionary];
        if (layer.compositingFilter) saved[@"filter"] = layer.compositingFilter;
        if (layer.filters) saved[@"filters"] = layer.filters;
        if ([layer isKindOfClass:CAShapeLayer.class]) {
            CAShapeLayer *shape = (CAShapeLayer *)layer;
            if (shape.fillColor) saved[@"fill"] = (__bridge id)shape.fillColor;
            if (shape.strokeColor) saved[@"stroke"] = (__bridge id)shape.strokeColor;
        }
        [tile.restyledGlyphLayers setObject:saved forKey:layer];
    }
    if (layer.compositingFilter) layer.compositingFilter = nil;
    if (layer.filters.count) layer.filters = nil;
    if ([layer isKindOfClass:CAShapeLayer.class]) {
        CAShapeLayer *shape = (CAShapeLayer *)layer;
        if (shape.fillColor && CGColorGetAlpha(shape.fillColor) > 0.01) shape.fillColor = UIColor.whiteColor.CGColor;
        if (shape.strokeColor && CGColorGetAlpha(shape.strokeColor) > 0.01) shape.strokeColor = UIColor.whiteColor.CGColor;
    }
    for (CALayer *sub in layer.sublayers) MGRestyleGlyphLayer(tile, sub, depth + 1);
}

// Apple draws the slider icon and percentage with a blend made for its white
// fill; over a photo that turns into a grey blot. Draw them plain white there.
static void MGStyleSliderGlyphs(MGlassTile *tile, UIView *slider) {
    if (!tile.restyledGlyphLayers) tile.restyledGlyphLayers = [NSMapTable weakToStrongObjectsMapTable];
    if (!tile.restyledLabels) tile.restyledLabels = [NSMapTable weakToStrongObjectsMapTable];
    for (UIView *child in slider.subviews) {
        if (child.tag == MGPhotoTag || child.hidden || ![NSStringFromClass(child.class) containsString:@"PackageView"]) continue;
        for (UIView *part in child.subviews) {
            if ([part isKindOfClass:UILabel.class]) {
                UILabel *label = (UILabel *)part;
                if (![tile.restyledLabels objectForKey:label]) [tile.restyledLabels setObject:(label.textColor ?: UIColor.labelColor) forKey:label];
                MGRestyleGlyphLayer(tile, label.layer, 0);
                NSMutableDictionary *saved = (NSMutableDictionary *)[tile.restyledGlyphLayers objectForKey:label.layer];
                if (saved && !saved[@"shadowSaved"]) {
                    saved[@"shadowSaved"] = @YES;
                    if (label.layer.shadowColor) saved[@"shadowColor"] = (__bridge id)label.layer.shadowColor;
                    saved[@"shadowOpacity"] = @(label.layer.shadowOpacity);
                    saved[@"shadowRadius"] = @(label.layer.shadowRadius);
                    saved[@"shadowOffset"] = [NSValue valueWithCGSize:label.layer.shadowOffset];
                }
                MGMakeLabelReadable(label);
            } else {
                MGRestyleGlyphLayer(tile, part.layer, 0);
            }
        }
        MGRestyleGlyphLayer(tile, child.layer, 9);   // the package view's own blend only
    }
}

static void MGRestoreSliderLook(MGlassTile *tile) {
    MGRestoreSliderGlyphs(tile);
    UIView *cleared = tile.clearedSlider;
    if (cleared) cleared.layer.backgroundColor = (__bridge CGColorRef)tile.sliderBackgroundColor;
    tile.clearedSlider = nil;
    tile.sliderBackgroundColor = nil;
    for (UIView *view in tile.hiddenSliderBackgrounds.keyEnumerator.allObjects) {
        view.alpha = [[tile.hiddenSliderBackgrounds objectForKey:view] doubleValue];
    }
    [tile.hiddenSliderBackgrounds removeAllObjects];
    MGRestoreFillHost(tile);
}

// Apple's own module corner radius (34 pt on iOS 16), read from the content container.
static CGFloat MGModuleCornerRadius(UIView *slider) {
    for (UIView *v = slider.superview; v; v = v.superview) {
        if ([NSStringFromClass(v.class) isEqualToString:@"CCUIContentModuleContentContainerView"] && v.layer.cornerRadius > 1) return v.layer.cornerRadius;
        if ([NSStringFromClass(v.class) isEqualToString:@"CCUIContentModuleContainerView"]) break;
    }
    return MIN(slider.bounds.size.width, slider.bounds.size.height) * 0.44;
}

static BOOL MGSliderLookIntact(MGlassTile *tile) {
    for (UIView *view in tile.hiddenSliderBackgrounds.keyEnumerator) if (view.alpha > 0.001) return NO;
    return YES;
}

static void MGApplySliderLook(MGlassTile *tile, UIView *slider, UIView *fillHost) {
    if (!tile.hiddenSliderBackgrounds) tile.hiddenSliderBackgrounds = [NSMapTable weakToStrongObjectsMapTable];
    BOOL changed = NO;
    if (tile.roundedFillHost != fillHost) {
        MGRestoreFillHost(tile);
        if (fillHost) {
            tile.fillHostRadius = fillHost.layer.cornerRadius;
            tile.fillHostCurve = fillHost.layer.cornerCurve;
            tile.roundedFillHost = fillHost;
        }
        changed = YES;
    }
    NSMutableArray<UIView *> *backgrounds = [NSMutableArray array];
    MGCollectSliderBackgrounds(slider, slider, fillHost, 0, backgrounds);
    for (UIView *view in backgrounds) {
        if (![tile.hiddenSliderBackgrounds objectForKey:view]) {
            [tile.hiddenSliderBackgrounds setObject:@(view.alpha) forKey:view];
            changed = YES;
        }
        if (view.alpha != 0.0) view.alpha = 0.0;
    }
    if (tile.clearedSlider != slider) {
        CGColorRef color = slider.layer.backgroundColor;
        if (color && CGColorGetAlpha(color) > 0.01) {
            tile.sliderBackgroundColor = (__bridge id)color;
            tile.clearedSlider = slider;
            slider.layer.backgroundColor = UIColor.clearColor.CGColor;
            changed = YES;
        }
    } else if (slider.layer.backgroundColor && CGColorGetAlpha(slider.layer.backgroundColor) > 0.01) {
        slider.layer.backgroundColor = UIColor.clearColor.CGColor;
    }
    BOOL round = MGWantsRound(tile.slot);
    CGFloat radius = round ? MIN(slider.bounds.size.width, slider.bounds.size.height) / 2.0 : MGModuleCornerRadius(slider);
    NSString *curve = round ? kCACornerCurveCircular : kCACornerCurveContinuous;
    for (UIView *shape in @[fillHost ?: slider, slider]) {
        if (shape != slider || round) {
            if (fabs(shape.layer.cornerRadius - radius) > 0.5) shape.layer.cornerRadius = radius;
            if (![shape.layer.cornerCurve isEqualToString:curve]) shape.layer.cornerCurve = curve;
        }
    }
    if (changed) {
        NSMutableArray<NSString *> *names = [NSMutableArray array];
        for (UIView *view in backgrounds) [names addObject:[NSString stringWithFormat:@"%@%@", NSStringFromClass(view.class), NSStringFromCGRect(view.frame)]];
        MGTrace(@"slot=%@ slider look: hid %lu grey layer(s) [%@], slider colour cleared=%d, fill rounded r=%.1f host=%@", tile.slot, (unsigned long)backgrounds.count,
               [names componentsJoinedByString:@", "], tile.clearedSlider == slider, radius, fillHost ? NSStringFromCGRect(fillHost.frame) : @"(not found)");
    }
}

// YES when the photo sits directly above Apple's current fill material. iOS can
// swap or re-order that material (e.g. while another module expands); then a
// new white fill covers the photo even though the photo itself never moved.
static UIView *MGTileView(UIView *root);

static BOOL MGPhotoDirectlyAbove(UIView *photo, UIView *below) {
    if (!photo || !below || photo.superview != below.superview) return NO;
    NSArray *siblings = below.superview.subviews;
    NSUInteger a = [siblings indexOfObject:photo], b = [siblings indexOfObject:below];
    return a != NSNotFound && b != NSNotFound && a == b + 1;
}

static BOOL MGSliderPhotoInPlace(MGlassTile *tile, UIView *root) {
    UIImageView *photo = tile.photo;
    if (!photo || photo.hidden || !photo.superview) return NO;
    UIView *slider = MGFindActiveSlider(root);
    UIView *fill = slider ? MGFindFillMaterial(slider) : nil;
    return fill && fill == tile.fillMaterial && MGPhotoDirectlyAbove(photo, fill);
}

static BOOL MGTilePhotoInPlace(MGlassTile *tile, UIView *root) {
    UIImageView *photo = tile.photo;
    if (!photo || photo.hidden || !photo.superview || ![photo isDescendantOfView:(MGTileView(root) ?: root)]) return NO;
    UIView *platter = tile.dimmedPlatter;
    if (platter && photo.superview == platter.superview && !MGPhotoDirectlyAbove(photo, platter)) return NO;
    return YES;
}

// Returns the module to Apple's look: photo hidden, platter, glow and tint restored.
#pragma mark - Switched-on toggles

// iOS fills a switched-on toggle (Rotation Lock, Silent, ...) with an opaque
// white platter that hides the photo. Over a photo it becomes a soft glass
// tint in the module's own shape; the coloured icon still shows the state.
static CGFloat const MGHighlightTint = 0.0;   // photo only; the coloured icon shows the state
static char MGHighlightSavedKey;
static BOOL MGWantsRound(NSString *slot);

static UIView *MGHighlightView(UIView *button) {
    Ivar ivar = class_getInstanceVariable(object_getClass(button), "_highlightedBackgroundView");
    id view = ivar ? object_getIvar(button, ivar) : nil;
    return [view isKindOfClass:UIView.class] ? view : nil;
}

static void MGCollectByClass(UIView *node, NSString *name, NSMutableArray *out, NSInteger depth) {
    if (!node || depth > 8) return;
    if ([NSStringFromClass(node.class) isEqualToString:name]) { [out addObject:node]; return; }
    for (UIView *child in node.subviews) MGCollectByClass(child, name, out, depth + 1);
}

static void MGStyleHighlightView(UIView *bg, NSString *slot) {
    UIColor *tint = [UIColor colorWithWhite:1.0 alpha:MGHighlightTint];
    if (![bg.backgroundColor isEqual:tint]) bg.backgroundColor = tint;
    CGSize size = bg.bounds.size;
    if (MGWantsRound(slot) && size.width > 1.0 && size.height > 1.0) {
        bg.layer.cornerCurve = kCACornerCurveCircular;
        bg.layer.cornerRadius = MIN(size.width, size.height) / 2.0;
    }
}

static void MGSetHighlightGlass(UIView *root, NSString *slot, BOOL glass) {
    NSMutableArray<UIView *> *buttons = [NSMutableArray array];
    MGCollectByClass(root, @"CCUIButtonModuleView", buttons, 0);
    for (UIView *button in buttons) {
        UIView *bg = MGHighlightView(button);
        if (!bg) continue;
        NSArray *saved = objc_getAssociatedObject(bg, &MGHighlightSavedKey);
        if (glass) {
            if (!saved) {
                saved = @[bg.backgroundColor ?: (id)NSNull.null, @(bg.layer.cornerRadius), bg.layer.cornerCurve ?: kCACornerCurveContinuous, slot ?: @""];
                objc_setAssociatedObject(bg, &MGHighlightSavedKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            MGStyleHighlightView(bg, slot);
        } else if (saved) {
            bg.backgroundColor = saved[0] == (id)NSNull.null ? nil : saved[0];
            bg.layer.cornerRadius = [saved[1] doubleValue];
            bg.layer.cornerCurve = saved[2];
            objc_setAssociatedObject(bg, &MGHighlightSavedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

// iOS may set the platter up again when the toggle changes state or lays out.
static void (*MGOrigButtonStateChange)(UIView *, SEL);
static void (*MGOrigButtonLayout)(UIView *, SEL);
static void MGReapplyHighlight(UIView *button) {
    UIView *bg = MGHighlightView(button);
    NSArray *saved = bg ? objc_getAssociatedObject(bg, &MGHighlightSavedKey) : nil;
    if (saved) MGStyleHighlightView(bg, saved[3]);
}
static void MGHookButtonStateChange(UIView *self, SEL _cmd) {
    MGOrigButtonStateChange(self, _cmd);
    @try { MGReapplyHighlight(self); } @catch (__unused NSException *e) {}
}
static void MGHookButtonLayout(UIView *self, SEL _cmd) {
    MGOrigButtonLayout(self, _cmd);
    @try { MGReapplyHighlight(self); } @catch (__unused NSException *e) {}
}

static void MGShowNative(MGlassTile *tile) {
    UIViewController *controller = tile.controller;
    if (controller.isViewLoaded) MGSetHighlightGlass(controller.view, tile.slot, NO);
    tile.wantsSliderPhoto = NO;
    MGRestoreSliderLook(tile);
    if (tile.photo) tile.photo.hidden = YES;
    MGRestorePlatter(tile);
    MGRemoveGlow(tile);
    MGRestoreGlyphTint(tile);
    MGRemoveBubbles(tile);
}

#pragma mark - Layout extras (round modules, slider percentage)

static char MGRoundSavedKey;
static BOOL MGWantsRound(NSString *slot) {
    return MGSettings.enabled && MGSettings.roundModules && !MGPaused &&
           ![slot isEqualToString:@"media"] && ![slot isEqualToString:@"connectivity"];
}
static char MGRoundWantedKey;
static char MGRoundCurveKey;
static char MGPercentLabelKey;

static UIView *MGFindByClass(UIView *node, NSString *name, NSInteger depth) {
    if (!node || depth > 8) return nil;
    if ([NSStringFromClass(node.class) isEqualToString:name]) return node;
    for (UIView *child in node.subviews) { UIView *found = MGFindByClass(child, name, depth + 1); if (found) return found; }
    return nil;
}

// Fully rounded modules: circles for square tiles, pills for long ones. Apple's
// own radius comes back when off or when a module expands.
static void MGRoundModule(UIView *root, BOOL compact, NSString *slot) {
    UIView *container = MGFindByClass(root, @"CCUIContentModuleContentContainerView", 0);
    if (!container) return;
    NSNumber *saved = objc_getAssociatedObject(container, &MGRoundSavedKey);
    BOOL want = compact && MGSettings.enabled && MGSettings.roundModules && !MGPaused &&
                ![slot isEqualToString:@"media"] && ![slot isEqualToString:@"connectivity"];
    objc_setAssociatedObject(container, &MGRoundWantedKey, want ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (want) {
        if (!saved) {
            objc_setAssociatedObject(container, &MGRoundSavedKey, @(container.layer.cornerRadius), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(container, &MGRoundCurveKey, container.layer.cornerCurve, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (![container.layer.cornerCurve isEqualToString:kCACornerCurveCircular]) container.layer.cornerCurve = kCACornerCurveCircular;
        CGFloat r = MIN(container.bounds.size.width, container.bounds.size.height) / 2.0;
        if (r > 1 && fabs(container.layer.cornerRadius - r) > 0.5) container.layer.cornerRadius = r;
    } else if (saved) {
        container.layer.cornerRadius = saved.doubleValue;
        NSString *curve = objc_getAssociatedObject(container, &MGRoundCurveKey);
        if (curve) container.layer.cornerCurve = curve;
        objc_setAssociatedObject(container, &MGRoundSavedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// "47%" at the bottom of Brightness and Volume, following the level live.
static void MGUpdateSliderPercent(UIView *slider) {
    UILabel *label = objc_getAssociatedObject(slider, &MGPercentLabelKey);
    BOOL compact = slider.bounds.size.height > 40 && slider.bounds.size.height < 300 && slider.window;
    BOOL want = compact && MGSettings.enabled && MGSettings.sliderPercent && !MGPaused && [slider respondsToSelector:NSSelectorFromString(@"value")];
    if (!want) { label.hidden = YES; return; }
    if (!label) {
        label = [[UILabel alloc] initWithFrame:CGRectZero];
        label.tag = MGPhotoTag;
        label.userInteractionEnabled = NO;
        label.textAlignment = NSTextAlignmentCenter;
        label.font = [UIFont monospacedDigitSystemFontOfSize:13.0 weight:UIFontWeightSemibold];
        label.textColor = UIColor.whiteColor;
        label.layer.shadowColor = UIColor.blackColor.CGColor;
        label.layer.shadowOpacity = 0.6f;
        label.layer.shadowRadius = 2.0;
        label.layer.shadowOffset = CGSizeMake(0.0, 1.0);
        objc_setAssociatedObject(slider, &MGPercentLabelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (label.superview != slider || slider.subviews.lastObject != label) { [label removeFromSuperview]; [slider addSubview:label]; }
    double value = [[slider valueForKey:@"value"] doubleValue];
    if (!isfinite(value)) value = 0;
    NSString *text = [NSString stringWithFormat:@"%d%%", (int)lround(MIN(1.0, MAX(0.0, value)) * 100.0)];
    if (![label.text isEqualToString:text]) label.text = text;
    CGRect frame = CGRectMake(0, slider.bounds.size.height - 30.0, slider.bounds.size.width, 18.0);
    if (!CGRectEqualToRect(label.frame, frame)) label.frame = frame;
    label.hidden = NO;
}

#pragma mark - Apply

static BOOL MGControllerExpanded(UIViewController *controller) {
    SEL selector = NSSelectorFromString(@"isExpanded");
    if (![controller respondsToSelector:selector]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(controller, selector);
}

// On iOS 16 the module controller's view sits two plain UIViews inside
// CCUIContentModuleContainerView, which sits in the module grid. Walk far
// enough to reach the grid.
static BOOL MGInModuleCollection(UIView *view) {
    UIView *parent = view.superview;
    for (NSInteger i = 0; i < 10 && parent; i++, parent = parent.superview) {
        if ([NSStringFromClass(parent.class) containsString:@"ModuleCollectionView"]) return YES;
    }
    return NO;
}

// The tile Apple lays out in the grid: the nearest CCUIContentModuleContainerView.
static UIView *MGTileView(UIView *root) {
    UIView *view = root;
    for (NSInteger i = 0; i < 8 && view; i++, view = view.superview) {
        if ([NSStringFromClass(view.class) isEqualToString:@"CCUIContentModuleContainerView"]) return view;
    }
    return nil;
}

static BOOL MGIsCompact(MGlassTile *tile, UIView *root) {
    return root.window && !tile.transitioning && !MGControllerExpanded(tile.controller) &&
           MGInModuleCollection(root) && !MGSizeLooksExpanded(root.bounds.size);
}

static char MGSliderTileKey;

static void MGApply(UIViewController *controller, NSString *reason);

// iOS rebuilt part of a module under the photo: draw that module again on the
// next run loop (never from inside the layout pass that noticed it). Throttled
// so a fight with iOS can't spin the CPU.
static void MGScheduleRepairAfter(MGlassTile *tile, NSString *why, double delay) {
    if (!tile || tile.repairScheduled) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - tile.repairWindowStart > 10.0) { tile.repairWindowStart = now; tile.repairsInWindow = 0; }
    if (tile.repairsInWindow >= 40) return;
    tile.repairsInWindow += 1;
    tile.repairScheduled = YES;
    static NSUInteger logged = 0;
    if (logged < 60) { logged += 1; MGTrace(@"slot=%@ iOS changed the module under the photo (%@); drawing it again", tile.slot, why); }
    __weak MGlassTile *weakTile = tile;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        MGlassTile *t = weakTile;
        if (!t) return;
        t.repairScheduled = NO;
        UIViewController *controller = t.controller;
        if (!controller) return;
        t.signature = nil;
        MGApply(controller, @"repair");
    });
}

static void MGScheduleRepair(MGlassTile *tile, NSString *why) { MGScheduleRepairAfter(tile, why, 0.0); }

// Runs in the slider's own layout: keeps the photo exactly over Apple's fill
// material as the level changes, and notices when iOS swaps that material.
static void MGSyncSliderPhoto(UIView *slider) {
    MGUpdateSliderPercent(slider);
    MGlassTile *tile = ((MGlassWeakTile *)objc_getAssociatedObject(slider, &MGSliderTileKey)).tile;
    if (!tile) return;
    for (UIView *view in tile.hiddenSliderBackgrounds.keyEnumerator) if (view.alpha != 0.0) view.alpha = 0.0;
    if (!tile.wantsSliderPhoto) return;
    UIImageView *photo = tile.photo;
    UIView *material = tile.fillMaterial;
    if (!material || !material.superview) { MGScheduleRepair(tile, @"fill replaced"); return; }
    if (!photo || photo.hidden || !MGPhotoDirectlyAbove(photo, material)) { MGScheduleRepair(tile, @"fill moved above photo"); return; }
    if (!CGRectEqualToRect(photo.frame, material.frame)) photo.frame = material.frame;
    for (UILabel *label in tile.restyledLabels.keyEnumerator) MGMakeLabelReadable(label);
}

static void MGApplySlider(MGlassTile *tile, UIView *root, UIImage *image) {
    // The empty part of a slider is see-through: the module's own background goes too.
    UIView *platter = MGFindPlatter(MGTileView(root) ?: root);
    if (platter && !MGSliderSubtreeHasGlyph(platter, 0)) {
        if (tile.dimmedPlatter != platter) MGTrace(@"slot=%@ module background hidden: %@ %@", tile.slot, NSStringFromClass(platter.class), NSStringFromCGRect(platter.frame));
        MGDimPlatter(tile, platter);
    } else {
        MGRestorePlatter(tile);
    }
    UIView *slider = MGFindActiveSlider(root);
    UIView *fill = slider ? MGFindFillMaterial(slider) : nil;
    UIView *material = image ? fill : nil;
    tile.fillMaterial = fill;
    if (slider) {
        MGlassWeakTile *box = [MGlassWeakTile new];
        box.tile = tile;
        objc_setAssociatedObject(slider, &MGSliderTileKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        MGApplySliderLook(tile, slider, fill.superview);
        if (!tile.dumpedTree && MGDebugLogging) {
            tile.dumpedTree = YES;
            UIView *tileView = MGTileView(root) ?: root;
            NSMutableString *tree = [NSMutableString string];
            MGDescribeTreeTo(tileView, tileView, 0, 14, tree);
            MGInfo(@"slot=%@ slider module structure:%@", tile.slot, tree);
        }
    }
    if (image && !material) {
        // iOS is mid-change (module fading, slider rebuilding). Keep whatever is
        // on screen and look again shortly, instead of dropping the photo.
        tile.wantsSliderPhoto = YES;
        NSString *why = slider ? @"slider fill not readable yet" : @"slider not readable yet";
        if (![why isEqualToString:tile.sliderIssue]) MGTrace(@"slot=%@ %@; keeping the photo and retrying", tile.slot, why);
        tile.sliderIssue = why;
        MGScheduleRepairAfter(tile, why, 0.4);
        if (MGIsSliderSlot(tile.slot) && tile.photo && !tile.photo.hidden) return;
    }
    if (!material) {
        if (!image) tile.wantsSliderPhoto = NO;
        if (tile.photo) tile.photo.hidden = YES;
        if (image && slider && !fill && !tile.reportedMissingFill) {
            tile.reportedMissingFill = YES;
            NSMutableString *tree = [NSMutableString string];
            MGDescribeTree(slider, slider, 0, tree);
            MGInfo(@"slot=%@: native slider fill not found, keeping it native. Slider tree:%@", tile.slot, tree);
        }
    } else {
        UIView *host = material.superview;
        UIImageView *photo = MGPhotoFor(tile);
        if (!MGPhotoDirectlyAbove(photo, material)) {
            [photo removeFromSuperview];
            [host insertSubview:photo aboveSubview:material];
            MGTrace(@"slot=%@ photo placed above native slider fill: slider=%@ host=%@ fill=%@", tile.slot,
                   NSStringFromClass(slider.class), NSStringFromClass(host.class), NSStringFromCGRect(material.frame));
        }
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        photo.autoresizingMask = UIViewAutoresizingNone;
        photo.transform = CGAffineTransformIdentity;
        photo.frame = material.frame;
        MGCopyShape(photo, material);
        if (MGWantsRound(tile.slot)) { photo.layer.mask = nil; photo.layer.cornerCurve = kCACornerCurveCircular; photo.layer.cornerRadius = MIN(photo.bounds.size.width, photo.bounds.size.height) / 2.0; }
        [CATransaction commit];
        if (photo.image != image) photo.image = image;
        tile.imageGeneration = MGImageGeneration;
        photo.alpha = MGSettings.opacity;
        photo.hidden = NO;
        tile.wantsSliderPhoto = YES;
        if (tile.sliderIssue) { MGTrace(@"slot=%@ photo back on the slider", tile.slot); tile.sliderIssue = nil; }
    }
    if (slider && material) MGStyleSliderGlyphs(tile, slider);
    else MGRestoreSliderGlyphs(tile);
    if ([tile.slot isEqualToString:@"volume"] && MGSettings.volumeColor) MGApplyGlyphTint(tile, slider, MGSettings.volumeColor);
    else MGRestoreGlyphTint(tile);
}

static void MGApplyTile(MGlassTile *tile, UIView *root, UIImage *image) {
    MGRestoreGlyphTint(tile);
    if (!image) {
        if (tile.photo) tile.photo.hidden = YES;
        MGRestorePlatter(tile);
        MGSetHighlightGlass(root, tile.slot, NO);
        return;
    }
    UIView *scope = MGTileView(root) ?: root;
    UIView *platter = MGFindPlatter(scope);
    if (platter && ![platter isDescendantOfView:root]) {
        // Platter lives outside the module content. The photo can only go above it
        // if the branch holding the module content is above the platter.
        UIView *branch = root;
        while (branch && branch.superview != platter.superview) branch = branch.superview;
        NSArray *siblings = platter.superview.subviews;
        if (!branch || [siblings indexOfObject:branch] < [siblings indexOfObject:platter]) platter = nil;
    }
    UIView *parent = platter.superview ?: root;
    UIImageView *photo = MGPhotoFor(tile);
    BOOL placed = photo.superview == parent;
    if (placed && platter) placed = [parent.subviews indexOfObject:photo] == [parent.subviews indexOfObject:platter] + 1;
    if (placed && !platter) placed = parent.subviews.firstObject == photo;
    if (!placed) {
        [photo removeFromSuperview];
        if (platter) [parent insertSubview:photo aboveSubview:platter];
        else [parent insertSubview:photo atIndex:0];
        MGTrace(@"slot=%@ photo placed above %@ frame=%@ parent=%@", tile.slot,
               platter ? NSStringFromClass(platter.class) : @"(no platter found, tile root)",
               NSStringFromCGRect(platter ? platter.frame : root.bounds), NSStringFromClass(parent.class));
    }
    UIView *shapeSource = MGShapeSource(platter, scope);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    photo.autoresizingMask = UIViewAutoresizingNone;
    photo.transform = CGAffineTransformIdentity;
    photo.bounds = platter ? platter.bounds : root.bounds;
    photo.center = platter ? platter.center : CGPointMake(CGRectGetMidX(root.bounds), CGRectGetMidY(root.bounds));
    photo.transform = platter ? platter.transform : CGAffineTransformIdentity;
    if (shapeSource) MGCopyShape(photo, shapeSource);
    if (MGWantsRound(tile.slot)) {
        // Round Modules: the photo is what you see, so the photo itself becomes the circle or pill.
        photo.layer.mask = nil;
        photo.layer.cornerCurve = kCACornerCurveCircular;
        photo.layer.cornerRadius = MIN(photo.bounds.size.width, photo.bounds.size.height) / 2.0;
        photo.clipsToBounds = YES;
    } else if (photo.layer.cornerRadius <= 0.5 && !photo.layer.mask) {
        // Apple didn't expose a radius on that view; use the tile's continuous corner.
        photo.layer.cornerRadius = MIN(photo.bounds.size.width, photo.bounds.size.height) * 0.32;
        photo.layer.cornerCurve = kCACornerCurveContinuous;
    }
    [CATransaction commit];
    if (photo.image != image) photo.image = image;
    tile.imageGeneration = MGImageGeneration;
    photo.alpha = MGSettings.opacity;
    photo.hidden = NO;
    if (MGSettings.removeBlur && platter) MGDimPlatter(tile, platter);
    else MGRestorePlatter(tile);
    MGSetHighlightGlass(root, tile.slot, YES);
}

static BOOL MGApplying = NO;
static void MGMarkRendering(void);

static NSString *MGAncestry(UIView *view) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    UIView *v = view.superview;
    for (NSInteger i = 0; i < 3 && v; i++, v = v.superview) [names addObject:NSStringFromClass(v.class)];
    return names.count ? [names componentsJoinedByString:@" < "] : @"(no superview)";
}

// One line per module saying exactly why it is or isn't drawn (Debug Logging only).
static void MGLogDecision(MGlassTile *tile, UIView *root, BOOL compact, UIImage *image) {
    if (!MGDebugLogging) return;
    NSString *imageState = image ? @"ready" : ([MGMissingImages containsObject:tile.slot] ? @"no-photo-file" : @"loading");
    NSString *decision = [NSString stringWithFormat:@"slot=%@ draw=%@ | compact=%d window=%d transitioning=%d expanded=%d inCollection=%d looksExpanded=%d size=%@ | enabled=%d licensed=%d paused=%d photo=%@ | grid parents: %@",
        tile.slot, (compact && MGSettings.enabled && image) ? @"YES" : @"no",
        compact, root.window != nil, tile.transitioning, MGControllerExpanded(tile.controller), MGInModuleCollection(root),
        MGSizeLooksExpanded(root.bounds.size), NSStringFromCGSize(root.bounds.size),
        MGSettings.enabled, MGSettings.licensed, MGPaused, imageState, MGAncestry(MGTileView(root) ?: root)];
    if ([decision isEqualToString:tile.lastDecision]) return;
    tile.lastDecision = decision;
    MGTrace(@"%@", decision);
}

static void MGApplyUnsafe(UIViewController *controller, NSString *reason) {
    MGlassTile *tile = MGTileForController(controller);
    if (tile.failed) return;
    if (!tile.slot) {
        tile.slot = MGSlotForController(controller);
        MGTrace(@"module tracked slot=%@ class=%@", tile.slot, NSStringFromClass(controller.class));
    }
    UIView *root = controller.view;
    // Off screen (Control Center closed): leave the module exactly as it is.
    // Switching it to Apple's look here showed the grey background for a
    // moment the next time Control Center opened.
    if (!root.window && !MGPaused && MGSettings.enabled && !tile.transitioning && tile.photo.image) return;
    BOOL compact = !MGPaused && MGIsCompact(tile, root);
    UIImage *image = nil;
    if (compact && MGSettings.enabled) {
        image = MGImageForSlot(tile.slot);
        // iOS may empty the image cache under memory pressure; the photo that is
        // already on this module is still valid unless photos were changed.
        // While a new copy loads, keep showing the one already there instead of
        // Apple's grey background; the reload swaps it in when it's ready.
        if (!image && tile.photo.image && ![MGMissingImages containsObject:tile.slot]) {
            image = tile.photo.image;
            if (tile.imageGeneration == MGImageGeneration && ![MGLoadingImages containsObject:tile.slot]) MGImageCache[tile.slot] = image;
        }
    }
    BOOL active = compact && MGSettings.enabled;

    NSString *signature = [NSString stringWithFormat:@"%d|%lu|%lu|%@|%p",
                           active, (unsigned long)MGSettings.revision, (unsigned long)MGImageRevision,
                           NSStringFromCGSize(root.bounds.size), image];
    BOOL photoInPlace = !image || (MGIsSliderSlot(tile.slot) ? MGSliderPhotoInPlace(tile, root) : MGTilePhotoInPlace(tile, root));
    if (tile.dimmedPlatter && tile.dimmedPlatter.alpha > 0.001) photoInPlace = NO;
    if (!MGSliderLookIntact(tile)) photoInPlace = NO;
    if (!photoInPlace && image && CACurrentMediaTime() < tile.retryAfter) photoInPlace = YES;
    if (photoInPlace && [signature isEqualToString:tile.signature]) return;
    tile.signature = signature;
    if (root.window) MGLogDecision(tile, root, compact, image);

    if (!active) {
        MGShowNative(tile);
        return;
    }
    MGMarkRendering();
    if (MGIsSliderSlot(tile.slot)) MGApplySlider(tile, root, image);
    else MGApplyTile(tile, root, image);

    if (image && MGSettings.raisedIcons) MGApplyGlowStyle(tile, root, YES);
    else if (MGSettings.glow) MGApplyGlow(tile, root);
    else MGRemoveGlow(tile);
    MGApplyGlassButtons(tile, root, image != nil);

    if (image && !tile.dumpedTree && MGDebugLogging && [@[@"connectivity", @"flashlight"] containsObject:tile.slot]) {
        tile.dumpedTree = YES;
        UIView *tileView = MGTileView(root) ?: root;
        NSMutableString *tree = [NSMutableString string];
        MGDescribeTree(tileView, tileView, 0, tree);
        MGInfo(@"slot=%@ structure after drawing:%@", tile.slot, tree);
    }
    MGTrace(@"applied slot=%@ reason=%@ image=%d", tile.slot, reason, image != nil);
}

// Every entry point goes through here: never re-entered from a layout it
// caused, and an exception switches that one module back to native instead
// of taking SpringBoard down.
static void MGApply(UIViewController *controller, NSString *reason) {
    if (MGApplying || !controller.isViewLoaded) return;
    MGApplying = YES;
    @try {
        MGApplyUnsafe(controller, reason);
    } @catch (NSException *exception) {
        MGlassTile *tile = objc_getAssociatedObject(controller, &MGTileKey);
        tile.failed = YES;
        MGInfo(@"exception in slot=%@ (%@): %@ — module left native", tile.slot, reason, exception);
        @try { MGShowNative(tile); } @catch (__unused NSException *e) {}
    }
    MGApplying = NO;
}

static void MGRefreshAll(NSString *reason) {
    for (UIViewController *controller in MGControllers.allObjects) {
        MGlassTile *tile = objc_getAssociatedObject(controller, &MGTileKey);
        tile.signature = nil;
        // Control Center closed: nothing to draw now; layout/appear redraws it on open.
        if (!controller.isViewLoaded || !controller.view.window) continue;
        MGApply(controller, reason);
    }
}

#pragma mark - Crash guard

// While Control Center is being drawn the marker says "rendering". If
// SpringBoard dies in that window, the next launch finds it still set and
// keeps Module Glass paused, so the phone can't loop into Safe Mode.
static NSUInteger MGRenderGeneration = 0;
static BOOL MGRenderMarked = NO;

static void MGMarkRendering(void) {
    MGRenderGeneration += 1;
    NSUInteger generation = MGRenderGeneration;
    if (!MGRenderMarked) {
        MGRenderMarked = YES;
        CFPreferencesSetAppValue((__bridge CFStringRef)MGRenderSessionKey, CFSTR("rendering"), MGSettingsDomain);
        CFPreferencesAppSynchronize(MGSettingsDomain);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation != MGRenderGeneration || !MGRenderMarked) return;
        MGRenderMarked = NO;
        CFPreferencesSetAppValue((__bridge CFStringRef)MGRenderSessionKey, CFSTR("ok"), MGSettingsDomain);
        CFPreferencesSetAppValue(CFSTR("MGAutoRetried"), NULL, MGSettingsDomain);   // drew fine: the retry worked
        CFPreferencesAppSynchronize(MGSettingsDomain);
    });
}

#pragma mark - Hooks (CCUIContentModuleContainerViewController only)

static void (*MGOrigDidLayout)(UIViewController *, SEL);
static void (*MGOrigDidAppear)(UIViewController *, SEL, BOOL);
static void (*MGOrigWillTransition)(UIViewController *, SEL, CGSize, id<UIViewControllerTransitionCoordinator>);

static void MGHookDidLayout(UIViewController *self, SEL _cmd) {
    MGOrigDidLayout(self, _cmd);
    MGApply(self, @"layout");
    @try {
        MGlassTile *tile = MGTileForController(self);
        if (!tile.failed) MGRoundModule(self.view, !MGPaused && MGIsCompact(tile, self.view), tile.slot);
    } @catch (__unused NSException *e) {}
}

static void MGHookDidAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    MGOrigDidAppear(self, _cmd, animated);
    // First Control Center opens after a respring: photos may still be loading or
    // Apple may still be building the grid. Look again shortly instead of leaving
    // a module half drawn until the next respring.
    static NSUInteger opens = 0;
    if (opens < 3) {
        opens += 1;
        __weak UIViewController *weakSelf = self;
        for (NSNumber *delay in @[@0.6, @1.8]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UIViewController *controller = weakSelf;
                if (!controller || !controller.view.window) return;
                MGTileForController(controller).signature = nil;
                MGApply(controller, @"startup-recheck");
            });
        }
    }
    MGlassTile *tile = MGTileForController(self);
    tile.signature = nil;
    MGApply(self, @"appear");
}

static void (*MGOrigContainerLayout)(UIView *, SEL);
// iOS (and other tweaks) set the module's corners again on every layout; round
// modules are re-applied right after, so they always stay round.
static void MGHookContainerLayout(UIView *self, SEL _cmd) {
    MGOrigContainerLayout(self, _cmd);
    if (![objc_getAssociatedObject(self, &MGRoundWantedKey) boolValue]) return;
    CGFloat r = MIN(self.bounds.size.width, self.bounds.size.height) / 2.0;
    if (r > 1 && fabs(self.layer.cornerRadius - r) > 0.5) self.layer.cornerRadius = r;
    if (![self.layer.cornerCurve isEqualToString:kCACornerCurveCircular]) self.layer.cornerCurve = kCACornerCurveCircular;
}

static void (*MGOrigCCSliderLayout)(UIView *, SEL);
static void (*MGOrigMRUSliderLayout)(UIView *, SEL);

static void MGHookCCSliderLayout(UIView *self, SEL _cmd) {
    MGOrigCCSliderLayout(self, _cmd);
    @try { MGSyncSliderPhoto(self); } @catch (__unused NSException *e) {}
}

static void MGHookMRUSliderLayout(UIView *self, SEL _cmd) {
    MGOrigMRUSliderLayout(self, _cmd);
    @try { MGSyncSliderPhoto(self); } @catch (__unused NSException *e) {}
}

// Expanding or collapsing a module: show Apple's native look for the whole
// animation, then re-apply once it has finished.
// After any module expands or collapses, re-check every module: iOS doesn't
// always lay out the other modules again, and they must come back drawn.
static void MGScheduleRefreshAfterTransition(void) {
    for (NSNumber *delay in @[@0.35, @0.9]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            MGRefreshAll(@"after-transition");
        });
    }
}

// Expanding or collapsing a module: that module shows Apple's native look for
// the whole animation, then is drawn again. Modules whose size doesn't change
// (iOS notifies them too) are left alone.
static void MGHookWillTransition(UIViewController *self, SEL _cmd, CGSize size, id<UIViewControllerTransitionCoordinator> coordinator) {
    MGlassTile *tile = MGTileForController(self);
    CGSize current = self.isViewLoaded ? self.view.bounds.size : CGSizeZero;
    BOOL resizing = fabs(size.width - current.width) > 1.0 || fabs(size.height - current.height) > 1.0;
    if (resizing) {
        MGTrace(@"slot=%@ %@ (%@ -> %@)", tile.slot ?: @"?", size.height > current.height ? @"expanding" : @"collapsing", NSStringFromCGSize(current), NSStringFromCGSize(size));
        tile.transitioning = YES;
        tile.signature = nil;
        @try { MGShowNative(tile); } @catch (__unused NSException *e) {}
    }
    MGOrigWillTransition(self, _cmd, size, coordinator);
    __weak UIViewController *weakSelf = self;
    void (^finish)(void) = ^{
        UIViewController *strongSelf = weakSelf;
        MGlassTile *t = strongSelf ? objc_getAssociatedObject(strongSelf, &MGTileKey) : nil;
        if (t) {
            t.transitioning = NO;
            t.signature = nil;
            MGApply(strongSelf, @"transition-end");
        }
        MGScheduleRefreshAfterTransition();
    };
    if (coordinator) {
        [coordinator animateAlongsideTransition:nil completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) { finish(); }];
    } else {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), finish);
    }
}

// Hooks the class's own method. If the method is only inherited, a new method
// is added to this class instead of hooking the shared superclass method.
static IMP MGHook(Class cls, SEL selector, IMP replacement) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method) return NULL;
    IMP inherited = method_getImplementation(method);
    if (class_addMethod(cls, selector, replacement, method_getTypeEncoding(method))) return inherited;
    IMP original = NULL;
    MSHookMessageEx(cls, selector, replacement, &original);
    return original ?: inherited;
}


#pragma mark - Grid (5 columns, Connectivity size)

typedef struct { unsigned long long width; unsigned long long height; } MGLayoutSize;
// Read once at launch: Apple builds the grid once, so these apply after a respring.
static NSUInteger MGGridColumns = 4;
static NSUInteger MGConnWidth = 2, MGConnHeight = 2;

// Apple packs Control Center into 4 columns; every packing rule reports that
// limit through -sizeLimit, so 4 becomes 5 wherever iOS asks.
static MGLayoutSize (*MGOrigSizeLimit)(id, SEL);
static MGLayoutSize MGHookSizeLimit(id self, SEL _cmd) {
    MGLayoutSize limit = MGOrigSizeLimit(self, _cmd);
    if (MGGridColumns == 5 && limit.width == 4) limit.width = 5;
    return limit;
}

// Modules keep Apple's size; the gaps between them shrink so five fit.
static const double MGFiveColumnSpacing = 4.0;
static id (*MGOrigCollectionInit)(id, SEL, CGRect, id);
static id MGHookCollectionInit(id self, SEL _cmd, CGRect frame, id options) {
    SEL setSpacing = NSSelectorFromString(@"setItemSpacing:");
    if (MGGridColumns == 5 && [options respondsToSelector:setSpacing])
        ((void (*)(id, SEL, double))objc_msgSend)(options, setSpacing, MGFiveColumnSpacing);
    return MGOrigCollectionInit(self, _cmd, frame, options);
}

// Centre the five columns: equal left and right margins inside Control Center.
static void (*MGOrigCollectionInsets)(id, SEL, UIEdgeInsets);
static void MGHookCollectionInsets(UIView *self, SEL _cmd, UIEdgeInsets insets) {
    @try {
        Ivar ivar = class_getInstanceVariable(object_getClass(self), "_layoutOptions");
        id options = ivar ? object_getIvar(self, ivar) : nil;
        UIView *outer = self.superview.superview;
        SEL edgeSel = NSSelectorFromString(@"itemEdgeSize");
        if (MGGridColumns == 5 && options && outer && [options respondsToSelector:edgeSel]) {
            double edge = ((double (*)(id, SEL))objc_msgSend)(options, edgeSel);
            double side = (outer.frame.size.width - 5.0 * edge - 4.0 * MGFiveColumnSpacing) / 2.0;
            if (side > 0) { insets.left = side; insets.right = side; }
        }
    } @catch (__unused NSException *e) {}
    MGOrigCollectionInsets(self, _cmd, insets);
}

static NSValue *MGLayoutSizeValue(MGLayoutSize size) {
    SEL make = NSSelectorFromString(@"ccui_valueWithLayoutSize:");
    if ([NSValue respondsToSelector:make]) return ((NSValue *(*)(id, SEL, MGLayoutSize))objc_msgSend)(NSValue.class, make, size);
    return [NSValue valueWithBytes:&size objCType:@encode(MGLayoutSize)];
}

// Connectivity size (columns x rows), portrait only.
static id (*MGOrigSizesForModules)(id, SEL, NSArray *, NSDictionary *, long long);
static id MGHookSizesForModules(id self, SEL _cmd, NSArray *identifiers, NSDictionary *instances, long long orientation) {
    id sizes = MGOrigSizesForModules(self, _cmd, identifiers, instances, orientation);
    if ((MGConnWidth == 2 && MGConnHeight == 2) || orientation == 3 || orientation == 4) return sizes;
    @try {
        NSUInteger index = [identifiers indexOfObject:@"com.apple.control-center.ConnectivityModule"];
        if (index == NSNotFound || ![sizes isKindOfClass:NSArray.class] || index >= [sizes count]) return sizes;
        MGLayoutSize size = { MIN(MGConnWidth, MGGridColumns), MGConnHeight };
        NSMutableArray *copy = [sizes mutableCopy];
        copy[index] = MGLayoutSizeValue(size);
        return copy;
    } @catch (__unused NSException *e) {
        return sizes;
    }
}



#pragma mark - Bigger Connectivity: show every button

// Apple's small Connectivity module shows 4 buttons and keeps AirDrop and
// Hotspot for the expanded view. When the module is made bigger, all buttons
// are laid out evenly across it.
static void (*MGOrigConnLayout)(UIViewController *, SEL);
static void MGHookConnLayout(UIViewController *self, SEL _cmd) {
    MGOrigConnLayout(self, _cmd);
    if (MGConnWidth <= 2 && MGConnHeight <= 2) return;
    @try {
        SEL expandedSel = NSSelectorFromString(@"isExpanded");
        if ([self respondsToSelector:expandedSel] && ((BOOL (*)(id, SEL))objc_msgSend)(self, expandedSel)) return;
        SEL listSel = NSSelectorFromString(@"buttonViewControllers");
        NSArray *buttons = [self respondsToSelector:listSel] ? ((id (*)(id, SEL))objc_msgSend)(self, listSel) : nil;
        if (![buttons isKindOfClass:NSArray.class] || buttons.count < 2) return;
        UIView *host = self.view;
        CGRect b = host.bounds;
        if (b.size.width < 40 || b.size.height < 40) return;
        NSUInteger n = buttons.count, bestCols = 1;
        CGFloat bestCell = 0;
        for (NSUInteger cols = 1; cols <= n; cols++) {
            NSUInteger rows = (n + cols - 1) / cols;
            CGFloat cell = MIN(b.size.width / cols, b.size.height / rows);
            if (cell > bestCell + 0.5) { bestCell = cell; bestCols = cols; }
        }
        NSUInteger rows = (n + bestCols - 1) / bestCols;
        CGFloat cellW = b.size.width / bestCols, cellH = b.size.height / rows;
        CGSize appleSize = CGSizeZero;
        SEL sizeSel = NSSelectorFromString(@"_buttonSize");
        if ([self respondsToSelector:sizeSel]) appleSize = ((CGSize (*)(id, SEL))objc_msgSend)(self, sizeSel);
        CGFloat side = MIN(MIN(cellW, cellH) * 0.86, appleSize.width > 10 ? appleSize.width : 60.0);
        for (NSUInteger i = 0; i < n; i++) {
            UIViewController *button = buttons[i];
            if (![button isKindOfClass:UIViewController.class]) continue;
            UIView *view = button.view;
            if (!view.superview) [host addSubview:view];
            view.hidden = NO;
            view.alpha = 1.0;
            NSUInteger row = i / bestCols, col = i % bestCols;
            NSUInteger inRow = MIN(bestCols, n - row * bestCols);              // centre a short last row
            CGFloat offset = (b.size.width - inRow * cellW) / 2.0;
            CGRect cell = CGRectMake(offset + col * cellW, row * cellH, cellW, cellH);
            CGRect frame = CGRectMake(CGRectGetMidX(cell) - side / 2.0, CGRectGetMidY(cell) - side / 2.0, side, side);
            view.frame = view.superview == host ? frame : [host convertRect:frame toView:view.superview];
        }
    } @catch (__unused NSException *e) {}
}

#pragma mark - Real Wi-Fi and Bluetooth off

// Apple's Control Center buttons only disconnect Wi-Fi and Bluetooth until
// tomorrow. With "Turn Off Completely" a tap powers the radio off (or on).
static void (*MGOrigWifiTapped)(id, SEL, id);
static void (*MGOrigBluetoothTapped)(id, SEL, id);

static void MGHookWifiTapped(id self, SEL _cmd, id sender) {
    if (MGSettings.enabled && MGSettings.realToggles && !MGPaused) {
        Class managerClass = NSClassFromString(@"SBWiFiManager");
        id manager = [managerClass respondsToSelector:NSSelectorFromString(@"sharedInstance")] ? ((id (*)(id, SEL))objc_msgSend)(managerClass, NSSelectorFromString(@"sharedInstance")) : nil;
        SEL isOn = NSSelectorFromString(@"wiFiEnabled"), setOn = NSSelectorFromString(@"setWiFiEnabled:");
        if ([manager respondsToSelector:isOn] && [manager respondsToSelector:setOn]) {
            BOOL on = ((BOOL (*)(id, SEL))objc_msgSend)(manager, isOn);
            ((void (*)(id, SEL, BOOL))objc_msgSend)(manager, setOn, !on);
            MGInfo(@"Wi-Fi turned %@ from Control Center", on ? @"off" : @"on");
            return;
        }
    }
    MGOrigWifiTapped(self, _cmd, sender);
}

static void MGHookBluetoothTapped(id self, SEL _cmd, id sender) {
    if (MGSettings.enabled && MGSettings.realToggles && !MGPaused) {
        Class managerClass = NSClassFromString(@"BluetoothManager");
        id manager = [managerClass respondsToSelector:NSSelectorFromString(@"sharedInstance")] ? ((id (*)(id, SEL))objc_msgSend)(managerClass, NSSelectorFromString(@"sharedInstance")) : nil;
        SEL isOn = NSSelectorFromString(@"enabled"), setOn = NSSelectorFromString(@"setEnabled:"), setPower = NSSelectorFromString(@"setPowered:");
        if ([manager respondsToSelector:isOn] && [manager respondsToSelector:setOn]) {
            BOOL on = ((BOOL (*)(id, SEL))objc_msgSend)(manager, isOn);
            if ([manager respondsToSelector:setPower]) ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(manager, setPower, !on);
            ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(manager, setOn, !on);
            MGInfo(@"Bluetooth turned %@ from Control Center", on ? @"off" : @"on");
            return;
        }
    }
    MGOrigBluetoothTapped(self, _cmd, sender);
}

static void MGInstallRealToggles(void) {
    if (MGOrigWifiTapped || MGOrigBluetoothTapped) return;
    dlopen("/System/Library/PrivateFrameworks/BluetoothManager.framework/BluetoothManager", RTLD_LAZY);
    NSBundle *connectivity = [NSBundle bundleWithPath:@"/System/Library/ControlCenter/Bundles/ConnectivityModule.bundle"];
    if (!connectivity.loaded) [connectivity load];
    MGOrigWifiTapped = (void (*)(id, SEL, id))MGHook(NSClassFromString(@"CCUIConnectivityWifiViewController"), @selector(buttonTapped:), (IMP)MGHookWifiTapped);
    MGOrigBluetoothTapped = (void (*)(id, SEL, id))MGHook(NSClassFromString(@"CCUIConnectivityBluetoothViewController"), @selector(buttonTapped:), (IMP)MGHookBluetoothTapped);
    MGInfoNow(@"real toggles wifi=%d bluetooth=%d", MGOrigWifiTapped != NULL, MGOrigBluetoothTapped != NULL);
}

#pragma mark - Compatibility check

static NSString *MGJailbreakRoot(void) {
    Dl_info info;
    if (dladdr((const void *)&MGJailbreakRoot, &info) && info.dli_fname) {
        NSString *path = @(info.dli_fname);
        NSRange range = [path rangeOfString:@"/Library/MobileSubstrate/DynamicLibraries/"];
        if (range.location != NSNotFound) return [path substringToIndex:range.location];
    }
    return @"/var/jb";
}

// Old Module Glass renderers draw on the same modules. If one is still on disk,
// Module Glass stays paused instead of fighting it, and Settings says why.
static void MGCheckCompatibility(void) {
    NSString *tweaks = [MGJailbreakRoot() stringByAppendingPathComponent:@"Library/MobileSubstrate/DynamicLibraries"];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray<NSString *> *problems = [NSMutableArray array];
    NSString *status = @"No conflicts";

    MGPaused = NO;
    MGPauseReason = nil;
    if (MGCrashPaused) {
        MGPaused = YES;
        MGPauseReason = @"SpringBoard crashed while Module Glass was drawing";
        status = @"Paused after a crash";
        [problems addObject:@"Module Glass paused itself because SpringBoard crashed while it was starting or drawing Control Center. Please send the SpringBoard crash report and module-glass.log. Tap Resume & Respring to try again."];
    }
    NSString *oldRuntime = [tweaks stringByAppendingPathComponent:@"CCModuleBackgrounds.dylib"];
    if ([fm fileExistsAtPath:oldRuntime]) {
        MGPaused = YES;
        MGPauseReason = @"old Module Glass Runtime (CCModuleBackgrounds.dylib) is installed";
        status = @"Paused: old Runtime found";
        [problems addObject:@"Module Glass is paused because the old Module Glass Runtime (CCModuleBackgrounds.dylib) is still installed. Both draw on the same modules. Remove \"Module Glass Runtime\" in Sileo, then respring."];
    }
    for (NSString *leftover in @[@"ModuleGlassActivation.dylib", @"ModuleGlassStandalonePrefsExtension.dylib"]) {
        if ([fm fileExistsAtPath:[tweaks stringByAppendingPathComponent:leftover]]) {
            [problems addObject:[NSString stringWithFormat:@"A leftover file from Module Glass 1.1 is still installed: %@. Reinstall Module Glass 1.2 to remove it.", leftover]];
        }
    }
    NSArray<NSString *> *overrides = [fm fileExistsAtPath:[tweaks stringByAppendingPathComponent:@"ExtendedSuite.dylib"]] ? MGActiveNextAuraOverrides() : @[];
    if (overrides.count) {
        if (!MGPaused) status = @"NextAura overrides on";
        [problems addObject:[NSString stringWithFormat:@"NextAura Runtime (extended) is also changing Control Center modules (%@). These options can hide the Volume icon, labels, or change module size and opacity on top of Module Glass.", [overrides componentsJoinedByString:@", "]]];
    }
    if (problems.count && !MGPaused && !overrides.count) status = @"Leftover 1.1 files";
    NSString *detail = problems.count ? [problems componentsJoinedByString:@"\n\n"] : @"Module Glass is the only tweak drawing Control Center module backgrounds.";

    CFPreferencesSetAppValue((__bridge CFStringRef)MGCompatibilityStatusKey, (__bridge CFStringRef)status, MGSettingsDomain);
    CFPreferencesSetAppValue((__bridge CFStringRef)MGCompatibilityDetailKey, (__bridge CFStringRef)detail, MGSettingsDomain);
    CFPreferencesSetAppValue((__bridge CFStringRef)MGNextAuraOverridesKey, overrides.count ? kCFBooleanTrue : kCFBooleanFalse, MGSettingsDomain);
    CFPreferencesSetAppValue(CFSTR("MGCrashPaused"), MGCrashPaused ? kCFBooleanTrue : kCFBooleanFalse, MGSettingsDomain);
    CFPreferencesAppSynchronize(MGSettingsDomain);
    MGInfo(@"compatibility: %@ | %@", status, [detail stringByReplacingOccurrencesOfString:@"\n\n" withString:@" | "]);
}

#pragma mark - Notifications

static void MGScheduleLicenseRefresh(NSTimeInterval delay);

static void MGSettingsChanged(__unused CFNotificationCenterRef center, __unused void *observer, CFStringRef name,
                              __unused const void *object, __unused CFDictionaryRef info) {
    NSString *source = [(__bridge NSString *)name copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL wasLicensed = MGSettings.licensed;
        MGReloadSettings();
        if ([source isEqualToString:MGLicenseChangedName]) {
            // Just bought (Settings marked the purchase): look again in a minute
            // instead of waiting for the next slow check.
            NSTimeInterval pending = [MGLicenseDefaults() doubleForKey:@"licensePendingSince"];
            if (!MGSettings.licensed && pending > 0 && NSDate.date.timeIntervalSince1970 - pending < 120) MGScheduleLicenseRefresh(60.0);
            // Periodic checks post this too; only redraw when the state really changed.
            if (wasLicensed == MGSettings.licensed) return;
            MGInfo(@"license %@", MGSettings.licensed ? @"active" : @"not active");
            MGRefreshAll(source);
            return;
        }
        if (MGPhotosChanged()) {
            MGInfo(@"photos changed on disk; reloading them");
            MGResetImages();
            MGPreloadPhotos();
        }
        if ([source isEqualToString:MGLegacyChangedName]) MGCheckCompatibility();
        MGRefreshAll(source);
    });
}

// Re-reads the live registry shortly after launch, then rarely: every 12 hours
// once activated, every 3 hours before, and every 5 minutes only for the 6
// hours after a purchase. One chain at a time (a newer schedule replaces an
// older one). A network error keeps the stored state, so an offline phone
// stays activated.
static NSUInteger MGLicenseChain = 0;
static void MGScheduleLicenseRefresh(NSTimeInterval delay) {
    NSUInteger chain = ++MGLicenseChain;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (chain != MGLicenseChain) return;
        MGPrepareLicenseDisplay();   // SpringBoard can read the hardware ID; Settings shows the stored copy
        static BOOL loggedID = NO;
        if (!loggedID) {
            loggedID = YES;
            NSString *hardware = MGHardwareID();
            MGInfo(@"device id %@", hardware ? [NSString stringWithFormat:@"%@-%@-…", [hardware componentsSeparatedByString:@"-"][0], [hardware componentsSeparatedByString:@"-"][1]] : @"hardware ID unavailable (legacy ID in use)");
        }
        MGCheckLicense(^(BOOL active, NSError *error) {
            if (error) MGInfo(@"license check skipped (%@); keeping stored state licensed=%d", error.localizedDescription, MGStoredLicenseActive());
            if (chain != MGLicenseChain) return;
            NSTimeInterval pending = [MGLicenseDefaults() doubleForKey:@"licensePendingSince"];
            BOOL waiting = !active && pending > 0 && NSDate.date.timeIntervalSince1970 - pending < 6 * 3600;
            MGScheduleLicenseRefresh(waiting ? 5.0 * 60.0 : (active ? 12.0 * 3600.0 : 3.0 * 3600.0));
        });
    });
}

__attribute__((constructor)) static void MGInit(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        MGInfoNow(@"starting in SpringBoard pid=%d", getpid());

        // Launch guard: if the previous SpringBoard never got through its first
        // 12 seconds, or died while drawing Control Center, stay paused (no
        // hooks at all) until the user taps Resume & Respring in Settings.
        CFPreferencesAppSynchronize(MGSettingsDomain);
        BOOL crashedBefore = [MGCopySetting(@"MGLaunchState") isEqual:@"launching"] || [MGCopySetting(MGRenderSessionKey) isEqual:@"rendering"];
        if (crashedBefore) {
            // First time: try again on this launch by itself. Only a second crash
            // in a row pauses Module Glass and asks for Resume.
            if (![MGCopySetting(@"MGAutoRetried") boolValue] && ![MGCopySetting(@"MGPausedAfterCrash") boolValue]) {
                CFPreferencesSetAppValue(CFSTR("MGAutoRetried"), kCFBooleanTrue, MGSettingsDomain);
                MGInfoNow(@"SpringBoard stopped while Module Glass was starting or drawing; trying again once automatically");
            } else {
                CFPreferencesSetAppValue(CFSTR("MGPausedAfterCrash"), kCFBooleanTrue, MGSettingsDomain);
            }
        }
        MGCrashPaused = [MGCopySetting(@"MGPausedAfterCrash") boolValue];
        CFPreferencesSetAppValue(CFSTR("MGLaunchState"), MGCrashPaused ? CFSTR("paused") : CFSTR("launching"), MGSettingsDomain);
        CFPreferencesSetAppValue((__bridge CFStringRef)MGRenderSessionKey, CFSTR("idle"), MGSettingsDomain);
        CFPreferencesAppSynchronize(MGSettingsDomain);

        MGControllers = [NSHashTable weakObjectsHashTable];
        MGImageCache = [NSMutableDictionary dictionary];
        MGMissingImages = [NSMutableSet set];
        MGLoadingImages = [NSMutableSet set];
        MGImageQueue = dispatch_queue_create("com.nextsolution.moduleglass.images", DISPATCH_QUEUE_SERIAL);
        MGLastPhotoSignature = MGPhotoSignature();

        MGMigrateLegacySettings();
        MGReloadSettings();
        MGCheckCompatibility();
        if (MGCrashPaused) {
            MGInfoNow(@"paused after an earlier SpringBoard crash; no hooks installed");
            return;
        }
        MGInfoNow(@"settings ready enabled=%d licensed=%d paused=%d blur=%d glow=%d opacity=%.2f", MGSettings.enabled, MGSettings.licensed, MGPaused, MGSettings.removeBlur, MGSettings.glow, MGSettings.opacity);

        dlopen("/System/Library/PrivateFrameworks/ControlCenterUI.framework/ControlCenterUI", RTLD_LAZY);
        Class container = NSClassFromString(@"CCUIContentModuleContainerViewController");
        MGOrigDidLayout = (void (*)(UIViewController *, SEL))MGHook(container, @selector(viewDidLayoutSubviews), (IMP)MGHookDidLayout);
        MGOrigDidAppear = (void (*)(UIViewController *, SEL, BOOL))MGHook(container, @selector(viewDidAppear:), (IMP)MGHookDidAppear);
        MGOrigWillTransition = (void (*)(UIViewController *, SEL, CGSize, id<UIViewControllerTransitionCoordinator>))
            MGHook(container, @selector(viewWillTransitionToSize:withTransitionCoordinator:), (IMP)MGHookWillTransition);

        MGOrigContainerLayout = (void (*)(UIView *, SEL))MGHook(NSClassFromString(@"CCUIContentModuleContentContainerView"), @selector(layoutSubviews), (IMP)MGHookContainerLayout);

        // Grid options only for an active license; they take effect on respring.
        if (MGSettings.enabled) {
            MGGridColumns = MGSettings.columns;
            MGConnWidth = MGSettings.connectivityWidth;
            MGConnHeight = MGSettings.connectivityHeight;
        }
        if (MGGridColumns == 5) {
            MGOrigSizeLimit = (MGLayoutSize (*)(id, SEL))MGHook(NSClassFromString(@"CCUIControlCenterPositionProviderPackingRule"), NSSelectorFromString(@"sizeLimit"), (IMP)MGHookSizeLimit);
            Class collection = NSClassFromString(@"CCUIModuleCollectionView");
            MGOrigCollectionInit = (id (*)(id, SEL, CGRect, id))MGHook(collection, NSSelectorFromString(@"initWithFrame:layoutOptions:"), (IMP)MGHookCollectionInit);
            MGOrigCollectionInsets = (void (*)(id, SEL, UIEdgeInsets))MGHook(collection, NSSelectorFromString(@"setEdgeInsets:"), (IMP)MGHookCollectionInsets);
        }
        if (MGSettings.enabled && MGSettings.realToggles) MGInstallRealToggles();
        if (MGConnWidth != 2 || MGConnHeight != 2) {
            NSBundle *connectivity = [NSBundle bundleWithPath:@"/System/Library/ControlCenter/Bundles/ConnectivityModule.bundle"];
            if (!connectivity.loaded) [connectivity load];
            MGOrigConnLayout = (void (*)(UIViewController *, SEL))MGHook(NSClassFromString(@"CCUIConnectivityModuleViewController"), @selector(viewWillLayoutSubviews), (IMP)MGHookConnLayout);
            MGOrigSizesForModules = (id (*)(id, SEL, NSArray *, NSDictionary *, long long))
                MGHook(NSClassFromString(@"CCUIModuleCollectionViewController"), NSSelectorFromString(@"_sizesForModuleIdentifiers:moduleInstanceByIdentifier:interfaceOrientation:"), (IMP)MGHookSizesForModules);
        }
        MGInfoNow(@"grid columns=%lu connectivity=%lux%lu limit=%d init=%d insets=%d sizes=%d", (unsigned long)MGGridColumns, (unsigned long)MGConnWidth, (unsigned long)MGConnHeight,
                  MGOrigSizeLimit != NULL, MGOrigCollectionInit != NULL, MGOrigCollectionInsets != NULL, MGOrigSizesForModules != NULL);

        dlopen("/System/Library/PrivateFrameworks/MediaRemoteUI.framework/MediaRemoteUI", RTLD_LAZY);
        MGOrigCCSliderLayout = (void (*)(UIView *, SEL))MGHook(NSClassFromString(@"CCUIContinuousSliderView"), @selector(layoutSubviews), (IMP)MGHookCCSliderLayout);
        MGOrigMRUSliderLayout = (void (*)(UIView *, SEL))MGHook(NSClassFromString(@"MRUContinuousSliderView"), @selector(layoutSubviews), (IMP)MGHookMRUSliderLayout);
        Class buttonClass = NSClassFromString(@"CCUIButtonModuleView");
        MGOrigButtonStateChange = (void (*)(UIView *, SEL))MGHook(buttonClass, NSSelectorFromString(@"_updateForStateChange"), (IMP)MGHookButtonStateChange);
        MGOrigButtonLayout = (void (*)(UIView *, SEL))MGHook(buttonClass, @selector(layoutSubviews), (IMP)MGHookButtonLayout);

        CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(darwin, NULL, MGSettingsChanged, (__bridge CFStringRef)MGSettingsChangedName, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, MGSettingsChanged, (__bridge CFStringRef)MGLegacyChangedName, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, MGSettingsChanged, (__bridge CFStringRef)MGLicenseChangedName, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        MGScheduleLicenseRefresh(8.0);

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (MGSettings.enabled && !MGPaused) MGPreloadPhotos();
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            CFPreferencesSetAppValue(CFSTR("MGLaunchState"), CFSTR("stable"), MGSettingsDomain);
            CFPreferencesAppSynchronize(MGSettingsDomain);
            MGInfo(@"SpringBoard stable for 12 s");
        });
        MGInfoNow(@"loaded: container=%@ hooks=%d/%d/%d sliders=%d/%d enabled=%d licensed=%d paused=%d%@",
               container, MGOrigDidLayout != NULL, MGOrigDidAppear != NULL, MGOrigWillTransition != NULL,
               MGOrigCCSliderLayout != NULL, MGOrigMRUSliderLayout != NULL,
               MGSettings.enabled, MGSettings.licensed, MGPaused, MGPaused ? [@" reason=" stringByAppendingString:MGPauseReason] : @"");
    }
}
