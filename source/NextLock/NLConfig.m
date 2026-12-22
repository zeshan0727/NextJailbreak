#import "NLConfig.h"
#import "NLLook.h"
#import <notify.h>

NSString *const NLDomain = @"com.nextsolution.lockglyphtime";
NSString *const NLReloadName = @"com.nextsolution.lockglyphtime/ReloadPrefs";
NSString *const NLStateName = @"com.nextsolution.lockglyphtime/StateChanged";

@implementation NLText @end
@implementation NLPhoto @end

#pragma mark - Storage

NSDictionary *NLDefaults(void) {
    static NSDictionary *defaults;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *d = [@{
            @"enabled": @YES, @"keepOnScreen": @YES,
            @"customTimeEnabled": @NO, @"timeFont": @"Original", @"timeFontWeight": @5, @"timeFontFace": @"", @"timeItalic": @NO,
            @"timeScale": @1, @"timeTracking": @0, @"timeOpacity": @1, @"timeRotation": @0,
            @"timeOffsetX": @0, @"timeOffsetY": @0, @"timeColor": @"", @"timeMinuteColor": @"",
            @"timeOutline": @0, @"timeOutlineWidth": @3, @"timeOutlineColor": @"#000000FF",
            @"timeShadowEnabled": @NO, @"timeShadowColor": @"#000000FF", @"timeShadowOpacity": @0.45,
            @"timeShadowRadius": @6, @"timeShadowOffsetX": @0, @"timeShadowOffsetY": @2,
            @"timeLook": @0, @"timeLookDepth": @1, @"timeLookLight": @(-40), @"timeLookShadow": @0.45, @"timeLookColor": @"", @"timeLookColor2": @"",
            @"dateLook": @0, @"dateLookDepth": @1, @"dateLookLight": @(-40), @"dateLookShadow": @0.45, @"dateLookColor": @"", @"dateLookColor2": @"",
            @"customClockTimeMode": @"system", @"customClockShowSeconds": @NO, @"timeLeadingZero": @NO,
            @"timeShowAMPM": @NO, @"timeLayout": @0, @"timeLineSpacing": @0.82,
            @"customDateEnabled": @NO, @"dateFont": @"Original", @"dateFontWeight": @5, @"dateFontFace": @"", @"dateItalic": @NO,
            @"dateScale": @1, @"dateTracking": @0, @"dateOpacity": @1, @"dateRotation": @0,
            @"dateOffsetX": @0, @"dateOffsetY": @0, @"dateColor": @"",
            @"dateOutline": @0, @"dateOutlineWidth": @3, @"dateOutlineColor": @"#000000FF",
            @"dateShadowEnabled": @NO, @"dateShadowColor": @"#000000FF", @"dateShadowOpacity": @0.45,
            @"dateShadowRadius": @4, @"dateShadowOffsetX": @0, @"dateShadowOffsetY": @1,
            @"dateFormat": @"system", @"customDateFormat": @"EEEE, MMMM d", @"dateCase": @0,
            @"iconEnabled": @NO, @"iconName": @"sparkles", @"iconSize": @26, @"iconColor": @"#FFFFFFFF",
            @"anchorTarget": @0, @"iconPosition": @0, @"iconRotation": @0, @"iconOffsetX": @0, @"iconOffsetY": @0,
            @"customBatteryIconEnabled": @NO, @"customBatteryPercentEnabled": @NO, @"batterySize": @17, @"batteryRotation": @0,
            @"batteryColor": @"#FFFFFFFF", @"batteryOffsetX": @0, @"batteryOffsetY": @0,
            @"hideLockScreenTime": @NO, @"hideLockScreenDate": @NO, @"hideLockScreenCamera": @NO,
            @"hideLockScreenFlashlight": @NO, @"hideLockScreenStatusBar": @NO, @"hideLockScreenOtherText": @NO,
            @"hideLockScreenBars": @NO
        } mutableCopy];
        for (int i = 1; i <= 4; i++) {
            NSString *p = [NSString stringWithFormat:@"photoFrame%d", i];
            [d addEntriesFromDictionary:@{
                [p stringByAppendingString:@"Enabled"]: @NO, [p stringByAppendingString:@"OffsetX"]: @0, [p stringByAppendingString:@"OffsetY"]: @0,
                [p stringByAppendingString:@"AnchorTarget"]: @2, [p stringByAppendingString:@"Position"]: @3, [p stringByAppendingString:@"ContentMode"]: @0,
                [p stringByAppendingString:@"Corner"]: @22, [p stringByAppendingString:@"Opacity"]: @1, [p stringByAppendingString:@"Rotation"]: @0, [p stringByAppendingString:@"Shadow"]: @YES,
                [p stringByAppendingString:@"Border"]: @0, [p stringByAppendingString:@"BorderColor"]: @"#FFFFFFFF"
            }];
            // Frame 1 kept the original key names from the single-photo versions.
            d[i == 1 ? @"photoFrameWidth" : [p stringByAppendingString:@"Width"]] = @140;
            d[i == 1 ? @"photoFrameHeight" : [p stringByAppendingString:@"Height"]] = @140;
        }
        defaults = [d copy];
    });
    return defaults;
}

NSDictionary *NLReadAll(void) {
    CFStringRef domain = (__bridge CFStringRef)NLDomain;
    CFPreferencesAppSynchronize(domain);
    CFDictionaryRef all = CFPreferencesCopyMultiple(NULL, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    NSMutableDictionary *values = [(all ? CFBridgingRelease(all) : @{}) mutableCopy];
    // The bulk copy can miss values that a single read finds, so every known key is read on its own too.
    NSMutableArray *keys = [NLDefaults().allKeys mutableCopy];
    [keys addObjectsFromArray:@[@"migrated12", @"timeStyle", @"dateStyle", @"customPhotoData", @"customPhotoData2", @"customPhotoData3", @"customPhotoData4"]];
    for (NSString *key in keys) values[key] = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, domain));
    return values;
}
id NLRead(NSString *key) {
    id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)NLDomain));
    return value ?: NLDefaults()[key];
}
void NLWrite(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)NLDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)NLDomain);
}
void NLNotify(NSString *name) { notify_post(name.UTF8String); }

NSString *NLOffsetKey(NLElement e, BOOL vertical) {
    NSString *axis = vertical ? @"OffsetY" : @"OffsetX";
    switch (e) {
        case NLElementTime: return [@"time" stringByAppendingString:axis];
        case NLElementDate: return [@"date" stringByAppendingString:axis];
        case NLElementIcon: return [@"icon" stringByAppendingString:axis];
        case NLElementBattery: return [@"battery" stringByAppendingString:axis];
        default: return [NSString stringWithFormat:@"photoFrame%ld%@", (long)(e - NLElementPhoto1 + 1), axis];
    }
}

#pragma mark - Files

// Same folder Test 20.2 used, so photos chosen there keep working.
#ifdef NL_SIM
NSString *NLStoreFolder(void) { return @"/tmp/NextLockPhotos"; }
#else
NSString *NLStoreFolder(void) { return @"/var/mobile/Library/NextLockPhotos"; }
#endif
NSString *NLPhotoPath(NSInteger frame) { return [NLStoreFolder() stringByAppendingFormat:@"/frame%ld.png", (long)frame]; }
NSString *NLFontFolder(void) { return [NLStoreFolder() stringByAppendingPathComponent:@"Fonts"]; }
NSString *NLStatePath(void) { return [NLStoreFolder() stringByAppendingPathComponent:@"state.plist"]; }

static NSString *const NLInbox = @"inbox";

static BOOL NLWriteFile(NSData *data, NSString *path) {
    [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    return [data writeToFile:path options:NSDataWritingAtomic error:nil];
}
BOOL NLStoreData(NSData *data, NSString *path) {
    if (!data.length) return NO;
    if (NLWriteFile(data, path)) return YES;
    if (data.length > 3500000) return NO;   // too big to hand over through preferences
    NSMutableDictionary *box = [([NLRead(NLInbox) isKindOfClass:NSDictionary.class] ? NLRead(NLInbox) : @{}) mutableCopy];
    box[path] = data;
    NLWrite(NLInbox, box);
    return YES;
}
void NLDrainInbox(void) {
    NSDictionary *box = NLRead(NLInbox);
    if (![box isKindOfClass:NSDictionary.class]) return;
    for (NSString *path in box) if ([path hasPrefix:NLStoreFolder()] && ![path containsString:@".."]) NLWriteFile(box[path], path);
    NLWrite(NLInbox, nil);
}

#pragma mark - Colors

UIColor *NLColor(NSString *hex) {
    if (![hex isKindOfClass:NSString.class]) return nil;
    NSString *s = [hex stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([s hasPrefix:@"#"]) s = [s substringFromIndex:1];
    if (s.length != 6 && s.length != 8) return nil;
    unsigned long long v = 0;
    NSScanner *scanner = [NSScanner scannerWithString:s];
    if (![scanner scanHexLongLong:&v] || !scanner.isAtEnd) return nil;
    if (s.length == 6) v = (v << 8) | 0xFF;
    return [UIColor colorWithRed:((v >> 24) & 255) / 255.0 green:((v >> 16) & 255) / 255.0 blue:((v >> 8) & 255) / 255.0 alpha:(v & 255) / 255.0];
}
NSString *NLHex(UIColor *color) {
    CGFloat r = 1, g = 1, b = 1, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) { CGFloat w = 1; if ([color getWhite:&w alpha:&a]) r = g = b = w; }
    #define NLByte(x) (int)lrint(MAX(0, MIN(1, (x))) * 255)
    return [NSString stringWithFormat:@"#%02X%02X%02X%02X", NLByte(r), NLByte(g), NLByte(b), NLByte(a)];
}

#pragma mark - Model

@interface NLValues : NSObject
@property(nonatomic, copy) NSDictionary *stored;
@end
@implementation NLValues
- (id)raw:(NSString *)key { return self.stored[key] ?: NLDefaults()[key]; }
- (BOOL)yes:(NSString *)key { id v = [self raw:key]; return [v respondsToSelector:@selector(boolValue)] && [v boolValue]; }
- (CGFloat)number:(NSString *)key min:(CGFloat)min max:(CGFloat)max {
    id v = [self raw:key];
    if (![v respondsToSelector:@selector(doubleValue)]) v = NLDefaults()[key];
    CGFloat n = [v doubleValue];
    if (!isfinite(n)) n = [NLDefaults()[key] doubleValue];
    return MAX(min, MIN(max, n));
}
- (NSString *)string:(NSString *)key { id v = [self raw:key]; return [v isKindOfClass:NSString.class] && [v length] ? v : (NLDefaults()[key] ?: @""); }
- (CGPoint)offset:(NSString *)prefix {
    return CGPointMake([self number:[prefix stringByAppendingString:@"OffsetX"] min:-1400 max:1400], [self number:[prefix stringByAppendingString:@"OffsetY"] min:-1400 max:1400]);
}
@end

@implementation NLConfig
+ (instancetype)load { return [self configWithValues:NLReadAll()]; }

+ (NLText *)text:(NSString *)p values:(NLValues *)v {
    NSString *(^k)(NSString *) = ^(NSString *s) { return [p stringByAppendingString:s]; };
    NLText *t = [NLText new];
    BOOL date = [p isEqualToString:@"date"];
    t.enabled = [v yes:date ? @"customDateEnabled" : @"customTimeEnabled"];
    t.font = [v string:k(@"Font")];
    t.face = [v string:k(@"FontFace")];
    t.weight = (NSInteger)[v number:k(@"FontWeight") min:0 max:8];
    t.italic = [v yes:k(@"Italic")];
    t.scale = [v number:k(@"Scale") min:0.2 max:4];
    t.tracking = [v number:k(@"Tracking") min:-20 max:60];
    t.opacity = [v number:k(@"Opacity") min:0.05 max:1];
    t.rotation = [v number:k(@"Rotation") min:-180 max:180];
    t.offset = [v offset:p];
    t.color = NLColor([v string:k(@"Color")]);
    t.outline = (NSInteger)[v number:k(@"Outline") min:0 max:2];
    t.outlineWidth = [v number:k(@"OutlineWidth") min:0.5 max:12];
    t.outlineColor = NLColor([v string:k(@"OutlineColor")]) ?: UIColor.blackColor;
    t.shadow = [v yes:k(@"ShadowEnabled")];
    t.shadowColor = NLColor([v string:k(@"ShadowColor")]) ?: UIColor.blackColor;
    t.shadowOpacity = [v number:k(@"ShadowOpacity") min:0 max:1];
    t.shadowRadius = [v number:k(@"ShadowRadius") min:0 max:40];
    t.shadowOffset = CGSizeMake([v number:k(@"ShadowOffsetX") min:-40 max:40], [v number:k(@"ShadowOffsetY") min:-40 max:40]);
    t.look = (NSInteger)[v number:k(@"Look") min:0 max:NLLookCount - 1];
    t.lookDepth = [v number:k(@"LookDepth") min:0 max:2];
    t.lookLight = [v number:k(@"LookLight") min:-180 max:180];
    t.lookShadow = [v number:k(@"LookShadow") min:0 max:1];
    t.lookColor = NLColor([v string:k(@"LookColor")]);
    t.lookColor2 = NLColor([v string:k(@"LookColor2")]);
    return t;
}

+ (instancetype)configWithValues:(NSDictionary *)values {
    NLValues *v = [NLValues new]; v.stored = values ?: @{};
    NLConfig *c = [self new];
    c.enabled = [v yes:@"enabled"];
    c.keepOnScreen = [v yes:@"keepOnScreen"];
    c.time = [self text:@"time" values:v];
    c.date = [self text:@"date" values:v];
    c.timeMode = [v string:@"customClockTimeMode"];
    c.showSeconds = [v yes:@"customClockShowSeconds"];
    c.leadingZero = [v yes:@"timeLeadingZero"];
    c.showAMPM = [v yes:@"timeShowAMPM"];
    c.stacked = [v number:@"timeLayout" min:0 max:1] > 0.5;
    c.lineSpacing = [v number:@"timeLineSpacing" min:0.5 max:1.6];
    c.minuteColor = NLColor([v string:@"timeMinuteColor"]);
    c.dateFormat = [v string:@"dateFormat"];
    c.customDateFormat = [v string:@"customDateFormat"];
    c.dateCase = (NSInteger)[v number:@"dateCase" min:0 max:2];
    c.iconEnabled = [v yes:@"iconEnabled"];
    c.iconName = [v string:@"iconName"];
    c.iconSize = [v number:@"iconSize" min:8 max:200];
    c.iconRotation = [v number:@"iconRotation" min:-180 max:180];
    c.iconColor = NLColor([v string:@"iconColor"]) ?: UIColor.whiteColor;
    c.iconOffset = [v offset:@"icon"];
    c.iconAttach = (NSInteger)[v number:@"anchorTarget" min:0 max:2];
    c.iconPlace = (NSInteger)[v number:@"iconPosition" min:0 max:3];
    c.batteryIcon = [v yes:@"customBatteryIconEnabled"];
    c.batteryPercent = [v yes:@"customBatteryPercentEnabled"];
    c.batterySize = [v number:@"batterySize" min:8 max:80];
    c.batteryRotation = [v number:@"batteryRotation" min:-180 max:180];
    c.batteryOffset = [v offset:@"battery"];
    c.batteryColor = NLColor([v string:@"batteryColor"]) ?: UIColor.whiteColor;
    NSMutableArray *photos = [NSMutableArray array];
    for (int i = 1; i <= 4; i++) {
        NSString *p = [NSString stringWithFormat:@"photoFrame%d", i];
        NSString *(^k)(NSString *) = ^(NSString *s) { return [p stringByAppendingString:s]; };
        NLPhoto *f = [NLPhoto new];
        f.enabled = [v yes:k(@"Enabled")];
        f.size = CGSizeMake([v number:i == 1 ? @"photoFrameWidth" : k(@"Width") min:20 max:1000], [v number:i == 1 ? @"photoFrameHeight" : k(@"Height") min:20 max:1000]);
        f.offset = [v offset:p];
        f.attach = (NSInteger)[v number:k(@"AnchorTarget") min:0 max:2];
        f.place = (NSInteger)[v number:k(@"Position") min:0 max:3];
        f.mode = (NSInteger)[v number:k(@"ContentMode") min:0 max:3];
        f.corner = [v number:k(@"Corner") min:0 max:50];
        f.opacity = [v number:k(@"Opacity") min:0.05 max:1];
        f.rotation = [v number:k(@"Rotation") min:-180 max:180];
        f.shadow = [v yes:k(@"Shadow")];
        f.border = [v number:k(@"Border") min:0 max:60];
        f.borderColor = NLColor([v string:k(@"BorderColor")]) ?: UIColor.whiteColor;
        [photos addObject:f];
    }
    c.photos = photos;
    c.hideTime = [v yes:@"hideLockScreenTime"];
    c.hideDate = [v yes:@"hideLockScreenDate"];
    c.hideCamera = [v yes:@"hideLockScreenCamera"];
    c.hideFlashlight = [v yes:@"hideLockScreenFlashlight"];
    c.hideStatusBar = [v yes:@"hideLockScreenStatusBar"];
    c.hideOtherText = [v yes:@"hideLockScreenOtherText"];
    c.hideBars = [v yes:@"hideLockScreenBars"];
    return c;
}
- (BOOL)anythingVisible {
    if (self.time.enabled || self.date.enabled || self.iconEnabled || self.batteryIcon || self.batteryPercent) return YES;
    for (NLPhoto *p in self.photos) if (p.enabled) return YES;
    return NO;
}
@end

#pragma mark - Migration

// 1.1.x drew the custom time and date unless they were switched off, and kept photos inside
// the preferences file. Both are brought over once, so an update looks the same as before.
void NLMigrate(void) {
    NSDictionary *old = NLReadAll();
    for (int i = 1; i <= 4; i++) {
        NSString *key = i == 1 ? @"customPhotoData" : [NSString stringWithFormat:@"customPhotoData%d", i];
        NSData *data = old[key];
        if (![data isKindOfClass:NSData.class]) continue;
        BOOL have = [NSFileManager.defaultManager fileExistsAtPath:NLPhotoPath(i)];
        if (have || NLWriteFile(data, NLPhotoPath(i))) NLWrite(key, nil);
    }
    if ([old[@"migrated12"] boolValue]) return;
    for (NSString *p in @[@"time", @"date"]) {
        NSString *enabled = [p isEqualToString:@"time"] ? @"customTimeEnabled" : @"customDateEnabled";
        NSInteger style = [old[[p stringByAppendingString:@"Style"]] respondsToSelector:@selector(integerValue)] ? [old[[p stringByAppendingString:@"Style"]] integerValue] : 0;
        BOOL styled = style != 0;
        for (NSString *suffix in @[@"Font", @"Color", @"Scale", @"OffsetX", @"OffsetY", @"FontWeight", @"ShadowEnabled"]) styled |= old[[p stringByAppendingString:suffix]] != nil;
        if (!old[enabled] && styled) NLWrite(enabled, @YES);
        BOOL date = [p isEqualToString:@"date"];
        if (style == 2 || style == 4) NLWrite([p stringByAppendingString:@"FontWeight"], @6);
        if (style == 3 || style == 4) NLWrite([p stringByAppendingString:@"Italic"], @YES);
        if (date && (style == 5 || style == 6)) NLWrite(@"dateCase", @(style - 4));
        NSInteger effect = date ? style - 2 : style;   // date styles 7, 8, 9 are time styles 5, 6, 7
        if (effect == 5) NLWrite([p stringByAppendingString:@"Outline"], @2);
        if (effect == 6 || effect == 7) {
            NLWrite([p stringByAppendingString:@"ShadowEnabled"], @YES);
            if (effect == 7) { NLWrite([p stringByAppendingString:@"ShadowRadius"], @10); NLWrite([p stringByAppendingString:@"ShadowOpacity"], @0.9); NLWrite([p stringByAppendingString:@"ShadowOffsetY"], @0);
                NLWrite([p stringByAppendingString:@"ShadowColor"], old[[p stringByAppendingString:@"Color"]] ?: @"#FFFFFFFF"); }
        }
        NLWrite([p stringByAppendingString:@"Style"], nil);
    }
    // Photos attached to the time by default before 1.2; keep that for frames already set up.
    for (int i = 1; i <= 4; i++) {
        NSString *p = [NSString stringWithFormat:@"photoFrame%d", i];
        if (![old[[p stringByAppendingString:@"Enabled"]] boolValue]) continue;
        if (!old[[p stringByAppendingString:@"AnchorTarget"]]) NLWrite([p stringByAppendingString:@"AnchorTarget"], @0);
        if (!old[[p stringByAppendingString:@"Position"]]) NLWrite([p stringByAppendingString:@"Position"], @1);
    }
    NLWrite(@"migrated12", @YES);
}
