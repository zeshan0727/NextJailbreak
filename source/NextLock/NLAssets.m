#import "NLAssets.h"
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>

#pragma mark - Fonts

static const CGFloat NLWeights[9] = {-0.8, -0.6, -0.4, 0, 0.23, 0.3, 0.4, 0.56, 0.62};

static UIFont *NLWithTraits(UIFont *font, UIFontDescriptorSymbolicTraits traits, CGFloat size) {
    UIFontDescriptor *d = [font.fontDescriptor fontDescriptorWithSymbolicTraits:font.fontDescriptor.symbolicTraits | traits];
    return d ? [UIFont fontWithDescriptor:d size:size] : font;
}

// The face of a family closest to the requested weight and slant.
static UIFont *NLFamilyFont(NSString *family, NSInteger weight, BOOL italic, CGFloat size) {
    UIFont *best = nil; CGFloat bestScore = CGFLOAT_MAX;
    for (NSString *name in [UIFont fontNamesForFamilyName:family]) {
        UIFont *font = [UIFont fontWithName:name size:size];
        NSDictionary *traits = [font.fontDescriptor objectForKey:UIFontDescriptorTraitsAttribute];
        CGFloat score = fabs([traits[UIFontWeightTrait] doubleValue] - NLWeights[weight]);
        if (((font.fontDescriptor.symbolicTraits & UIFontDescriptorTraitItalic) != 0) != italic) score += 2;
        if (font && score < bestScore) { best = font; bestScore = score; }
    }
    return best;
}

NSArray<NSDictionary *> *NLFaces(NSString *family) {
    NSMutableArray *faces = [NSMutableArray array];
    for (NSString *name in [UIFont fontNamesForFamilyName:family]) {
        UIFontDescriptor *d = [UIFont fontWithName:name size:20].fontDescriptor;
        NSDictionary *traits = [d objectForKey:UIFontDescriptorTraitsAttribute];
        if (d) [faces addObject:@{@"name": name, @"title": [d objectForKey:UIFontDescriptorFaceAttribute] ?: name,
                                  @"order": @([traits[UIFontWeightTrait] doubleValue] + (d.symbolicTraits & UIFontDescriptorTraitItalic ? 0.01 : 0))}];
    }
    return [faces sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"order" ascending:YES]]];
}

UIFont *NLResolveFont(NLText *style, UIFont *nativeFont, CGFloat size, BOOL steadyDigits) {
    size = MAX(4, size);
    NSString *name = style.font;
    UIFontWeight weight = NLWeights[MAX(0, MIN(8, style.weight))];
    UIFont *font = nil;
    if ([name isEqualToString:@"Original"]) {
        font = nativeFont ? [nativeFont fontWithSize:size] : [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
        if (style.italic) font = NLWithTraits(font, UIFontDescriptorTraitItalic, size);
    } else if ([name hasPrefix:@"System"]) {
        font = [UIFont systemFontOfSize:size weight:weight];
        UIFontDescriptorSystemDesign design = nil;
        if ([name containsString:@"Rounded"]) design = UIFontDescriptorSystemDesignRounded;
        else if ([name containsString:@"Serif"]) design = UIFontDescriptorSystemDesignSerif;
        else if ([name containsString:@"Mono"]) design = UIFontDescriptorSystemDesignMonospaced;
        UIFontDescriptor *d = design ? [font.fontDescriptor fontDescriptorWithDesign:design] : nil;
        if (d) font = [UIFont fontWithDescriptor:d size:size];
        if (style.italic) font = NLWithTraits(font, UIFontDescriptorTraitItalic, size);
    } else {
        if (style.face.length && [[UIFont fontNamesForFamilyName:name] containsObject:style.face]) font = [UIFont fontWithName:style.face size:size];
        if (!font) font = NLFamilyFont(name, MAX(0, MIN(8, style.weight)), style.italic, size) ?: [UIFont fontWithName:name size:size];
        if (!font) font = [UIFont systemFontOfSize:size weight:weight];   // an imported font was deleted
        else if (style.italic && !(font.fontDescriptor.symbolicTraits & UIFontDescriptorTraitItalic)) {
            // No italic face: slant the regular one.
            CGAffineTransform slant = CGAffineTransformMake(1, 0, 0.21, 1, 0, 0);
            font = [UIFont fontWithDescriptor:[font.fontDescriptor fontDescriptorWithMatrix:slant] size:size] ?: font;
        }
    }
    if (steadyDigits) {
        UIFontDescriptor *d = [font.fontDescriptor fontDescriptorByAddingAttributes:@{UIFontDescriptorFeatureSettingsAttribute: @[@{
            UIFontFeatureTypeIdentifierKey: @(kNumberSpacingType), UIFontFeatureSelectorIdentifierKey: @(kMonospacedNumbersSelector)}]}];
        font = [UIFont fontWithDescriptor:d size:size] ?: font;
    }
    return font;
}

static NSDictionary *NLFontInfo(NSString *path) {
    NSArray *list = CFBridgingRelease(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)[NSURL fileURLWithPath:path]));
    if (!list.count) return nil;
    CTFontDescriptorRef d = (__bridge CTFontDescriptorRef)list.firstObject;
    NSString *family = CFBridgingRelease(CTFontDescriptorCopyAttribute(d, kCTFontFamilyNameAttribute));
    NSString *name = CFBridgingRelease(CTFontDescriptorCopyAttribute(d, kCTFontNameAttribute));
    NSString *title = CFBridgingRelease(CTFontDescriptorCopyAttribute(d, kCTFontDisplayNameAttribute));
    if (!name.length && !family.length) return nil;
    return @{@"name": name ?: family, @"title": title ?: family ?: name, @"path": path};
}
NSArray<NSDictionary *> *NLImportedFonts(void) {
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *file in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:NLFontFolder() error:nil] sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
        NSDictionary *info = NLFontInfo([NLFontFolder() stringByAppendingPathComponent:file]);
        if (info) [found addObject:info];
    }
    return found;
}
void NLRegisterImportedFonts(void) {
    static NSMutableSet *registered;
    if (!registered) registered = [NSMutableSet set];
    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:NLFontFolder() error:nil]) {
        if ([registered containsObject:file]) continue;
        NSURL *url = [NSURL fileURLWithPath:[NLFontFolder() stringByAppendingPathComponent:file]];
        if (CTFontManagerRegisterFontsForURL((__bridge CFURLRef)url, kCTFontManagerScopeProcess, NULL)) [registered addObject:file];
    }
}
NSString *NLImportFont(NSURL *file, NSString **problem) {
    BOOL scoped = [file startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:file];
    if (scoped) [file stopAccessingSecurityScopedResource];
    NSString *extension = file.pathExtension.lowercaseString;
    if (!data.length || ![@[@"ttf", @"otf", @"ttc"] containsObject:extension]) { if (problem) *problem = @"Choose a .ttf, .otf or .ttc font file."; return nil; }
    NSString *temporary = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:extension]];
    [data writeToFile:temporary atomically:YES];
    NSDictionary *info = NLFontInfo(temporary);
    [NSFileManager.defaultManager removeItemAtPath:temporary error:nil];
    if (!info) { if (problem) *problem = @"iOS can't read this font file."; return nil; }
    NSCharacterSet *unsafe = [NSCharacterSet characterSetWithCharactersInString:@"/:\\"];
    NSString *clean = [[info[@"name"] componentsSeparatedByCharactersInSet:unsafe] componentsJoinedByString:@"-"];
    if (!NLStoreData(data, [NLFontFolder() stringByAppendingPathComponent:[clean stringByAppendingPathExtension:extension]])) { if (problem) *problem = @"The font couldn't be saved."; return nil; }
    NLRegisterImportedFonts();
    return info[@"name"];
}

#pragma mark - Photos

@interface NLDecoded : NSObject
@property(nonatomic, copy) NSString *stamp;
@property(nonatomic, strong) UIImage *image;
@property(nonatomic) BOOL sticker;
@end
@implementation NLDecoded @end

static NSString *NLStamp(NSInteger frame) {
    NSDictionary *a = [NSFileManager.defaultManager attributesOfItemAtPath:NLPhotoPath(frame) error:nil];
    return a ? [NSString stringWithFormat:@"%.3f-%llu", a.fileModificationDate.timeIntervalSince1970, a.fileSize] : nil;
}
BOOL NLHasPhoto(NSInteger frame) { return [NSFileManager.defaultManager fileExistsAtPath:NLPhotoPath(frame)]; }

static CGImageRef NLThumbnail(CGImageSourceRef source, CGFloat pixels) CF_RETURNS_RETAINED {
    return CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{
        (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES, (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (id)kCGImageSourceShouldCacheImmediately: @YES, (id)kCGImageSourceThumbnailMaxPixelSize: @(pixels)});
}
// Real see-through pixels, not just an alpha channel.
static BOOL NLSeeThrough(CGImageRef image) {
    CGImageAlphaInfo info = CGImageGetAlphaInfo(image);
    if (info == kCGImageAlphaNone || info == kCGImageAlphaNoneSkipFirst || info == kCGImageAlphaNoneSkipLast) return NO;
    enum { side = 48 };
    unsigned char pixels[side * side * 4];
    memset(pixels, 0, sizeof pixels);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, side, side, 8, side * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return NO;
    CGContextDrawImage(context, CGRectMake(0, 0, side, side), image);
    CGContextRelease(context);
    // The outermost ring can be soft from scaling, so look one pixel in.
    for (int y = 1; y < side - 1; y++) for (int x = 1; x < side - 1; x++) if (pixels[(y * side + x) * 4 + 3] < 245) return YES;
    return NO;
}

void NLLoadPhoto(NSInteger frame, CGSize points, void (^done)(UIImage *, BOOL)) {
    static NSMutableDictionary<NSNumber *, NLDecoded *> *cache;
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; queue = dispatch_queue_create("com.nextsolution.nextlock.photos", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0)); });
    CGFloat need = MAX(points.width, points.height) * UIScreen.mainScreen.scale;
    CGFloat bucket = need <= 512 ? 768 : (need <= 1024 ? 1280 : 2048);   // slack so "crop" stays sharp
    NSString *file = NLStamp(frame);
    if (!file) { [cache removeObjectForKey:@(frame)]; done(nil, NO); return; }
    NSString *stamp = [file stringByAppendingFormat:@"-%.0f", bucket];
    NLDecoded *hit = cache[@(frame)];
    if ([hit.stamp isEqualToString:stamp]) { done(hit.image, hit.sticker); return; }
    dispatch_async(queue, ^{
        CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:NLPhotoPath(frame)], NULL);
        CGImageRef image = source ? NLThumbnail(source, bucket) : NULL;
        if (source) CFRelease(source);
        NLDecoded *decoded = [NLDecoded new];
        decoded.stamp = stamp;
        if (image) { decoded.sticker = NLSeeThrough(image); decoded.image = [UIImage imageWithCGImage:image]; CGImageRelease(image); }
        dispatch_async(dispatch_get_main_queue(), ^{
            cache[@(frame)] = decoded;
            done(decoded.image, decoded.sticker);
        });
    });
}

BOOL NLSavePhoto(NSData *original, NSInteger frame) {
    CGImageSourceRef source = original.length ? CGImageSourceCreateWithData((__bridge CFDataRef)original, NULL) : NULL;
    if (!source) return NO;
    CGImageRef image = NLThumbnail(source, 2048);   // the whole photo, upright, never cropped
    CFRelease(source);
    if (!image) return NO;
    UIImage *photo = [UIImage imageWithCGImage:image];
    NSData *data = NLSeeThrough(image) ? UIImagePNGRepresentation(photo) : UIImageJPEGRepresentation(photo, 0.9);
    CGImageRelease(image);
    return NLStoreData(data, NLPhotoPath(frame));
}
BOOL NLIsSticker(NSInteger frame) {
    static NSMutableDictionary *known;   // stamp -> answer, so a page can ask freely
    NSString *stamp = NLStamp(frame);
    if (!stamp) return NO;
    if (!known) known = [NSMutableDictionary dictionary];
    if (known[stamp]) return [known[stamp] boolValue];
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:NLPhotoPath(frame)], NULL);
    CGImageRef image = source ? NLThumbnail(source, 200) : NULL;
    if (source) CFRelease(source);
    BOOL sticker = image && NLSeeThrough(image);
    if (image) CGImageRelease(image);
    known[stamp] = @(sticker);
    return sticker;
}
void NLRemovePhoto(NSInteger frame) { [NSFileManager.defaultManager removeItemAtPath:NLPhotoPath(frame) error:nil]; }
