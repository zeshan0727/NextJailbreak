// Module Glass 1.2 — definitions shared by the SpringBoard renderer and the
// Settings bundle. Everything here is static so each binary owns its copy.
#pragma once

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <dlfcn.h>
#import <stdlib.h>
#import <sys/sysctl.h>

#define MG_SHARED static __attribute__((unused))

#define MG_VERSION "1.2.0~beta2"

// Module Glass now owns its own settings file. 1.1.x and older stored these
// keys inside NextAura's domain, which NextAura's own runtimes also read.
static CFStringRef const MGSettingsDomain = CFSTR("com.nextsolution.moduleglass.settings");
static CFStringRef const MGLegacyDomain = CFSTR("com.nextsolution.unlockvibrate");
static NSString * const MGSettingsChangedName = @"com.nextsolution.moduleglass/settings.changed";
static NSString * const MGLegacyChangedName = @"com.nextsolution.unlockvibrate/preferences.changed";
static NSString * const MGImageDirectory = @"/var/mobile/Library/Preferences/NextSolutionTweaks/CCBackgrounds";

// Status written by SpringBoard, shown read-only in Settings.
static NSString * const MGCompatibilityStatusKey = @"MGCompatibilityStatus";
static NSString * const MGCompatibilityDetailKey = @"MGCompatibilityDetail";
static NSString * const MGNextAuraOverridesKey = @"MGNextAuraOverridesActive";

// NextAura ControlKit (runtime.extended) keys that also change Control Center modules.
MG_SHARED NSArray<NSString *> *MGNextAuraControlCenterKeys(void) {
    return @[@"HideCCVolumeIcon", @"HideCCModuleLabels", @"CCModuleOpacity", @"CCModuleScale"];
}

MG_SHARED NSArray<NSString *> *MGSettingKeys(void) {
    return @[@"CCModuleBackgroundsEnabled", @"CCModuleRemoveBlur", @"CCModuleBackgroundOpacity",
             @"CCModuleControlGlowEnabled", @"CCModuleControlGlowIntensity", @"CCModuleControlGlowWidth",
             @"CCModuleVolumeIconColorEnabled", @"CCModuleVolumeIconColor", @"CCModuleDebugLogging"];
}

MG_SHARED NSArray<NSString *> *MGModuleSlots(void) {
    return @[@"connectivity", @"media", @"brightness", @"volume", @"screenmirroring", @"focus",
             @"flashlight", @"timer", @"calculator", @"camera", @"orientation", @"screenrecording",
             @"lowpower", @"darkmode", @"hearing", @"notes", @"home", @"other"];
}

MG_SHARED NSString *MGImagePathForSlot(NSString *slot) {
    return [MGImageDirectory stringByAppendingPathComponent:[slot stringByAppendingString:@".jpg"]];
}

MG_SHARED id MGCopySetting(NSString *key) {
    CFPropertyListRef value = CFPreferencesCopyAppValue((__bridge CFStringRef)key, MGSettingsDomain);
    return value ? CFBridgingRelease(value) : nil;
}

MG_SHARED id MGCopyLegacySetting(NSString *key) {
    CFPropertyListRef value = CFPreferencesCopyAppValue((__bridge CFStringRef)key, MGLegacyDomain);
    return value ? CFBridgingRelease(value) : nil;
}

MG_SHARED void MGPostDarwin(NSString *name) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)name, NULL, NULL, true);
}

// One-time copy of the user's existing Module Glass settings. The old keys are
// left in NextAura's domain untouched, because NextAura may still use them.
MG_SHARED void MGMigrateLegacySettings(void) {
    CFPreferencesAppSynchronize(MGSettingsDomain);
    if (MGCopySetting(@"MGMigratedFromLegacy")) return;
    CFPreferencesAppSynchronize(MGLegacyDomain);
    for (NSString *key in MGSettingKeys()) {
        if (MGCopySetting(key)) continue;
        id legacy = MGCopyLegacySetting(key);
        if (legacy) CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)legacy, MGSettingsDomain);
    }
    CFPreferencesSetAppValue(CFSTR("MGMigratedFromLegacy"), kCFBooleanTrue, MGSettingsDomain);
    CFPreferencesAppSynchronize(MGSettingsDomain);
}

// Returns which NextAura Control Center overrides are switched on, if any.
MG_SHARED NSArray<NSString *> *MGActiveNextAuraOverrides(void) {
    CFPreferencesAppSynchronize(MGLegacyDomain);
    NSMutableArray<NSString *> *active = [NSMutableArray array];
    for (NSString *key in MGNextAuraControlCenterKeys()) {
        id value = MGCopyLegacySetting(key);
        if (![value respondsToSelector:@selector(doubleValue)]) continue;
        BOOL isScaleOrOpacity = [key isEqualToString:@"CCModuleOpacity"] || [key isEqualToString:@"CCModuleScale"];
        if (isScaleOrOpacity ? fabs([value doubleValue] - 1.0) > 0.001 : [value boolValue]) [active addObject:key];
    }
    return active;
}

#pragma mark - License (unchanged formula, registry and storage from 1.1.x)

static NSString * const MGPackageID = @"com.nextsolution.nextaura.cc-module-backgrounds";
static NSString * const MGLicenseDomain = @"com.nextsolution.moduleglass";
static NSString * const MGLicenseChangedName = @"com.nextsolution.moduleglass/license.changed";
static NSString * const MGRegistryURL = @"https://raw.githubusercontent.com/zeshan0727/NextSolution/main/licenses/moduleglass.json";
static NSString * const MGLicenseSalt = @"nextsolution-license-v1";

MG_SHARED NSString *MGHexSHA256(NSString *input) {
    NSData *data = [input dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

MG_SHARED NSUserDefaults *MGLicenseDefaults(void) {
    return [[NSUserDefaults alloc] initWithSuiteName:MGLicenseDomain];
}

MG_SHARED BOOL MGValidDeviceID(NSString *value) {
    if (![value isKindOfClass:NSString.class]) return NO;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"^NS-[A-F0-9]{4}-[A-F0-9]{4}-[A-F0-9]{4}-[A-F0-9]{4}$" options:0 error:nil];
    return [regex firstMatchInString:value options:0 range:NSMakeRange(0, value.length)] != nil;
}

MG_SHARED NSString *MGGestaltString(CFStringRef key) {
    typedef CFTypeRef (*MGCopyAnswerFn)(CFStringRef);
    static MGCopyAnswerFn function = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_LAZY);
        if (handle) function = (MGCopyAnswerFn)dlsym(handle, "MGCopyAnswer");
    });
    if (!function) return nil;
    CFTypeRef value = function(key);
    if (!value) return nil;
    NSString *result = nil;
    if (CFGetTypeID(value) == CFStringGetTypeID()) result = [(__bridge NSString *)value copy];
    CFRelease(value);
    return result;
}

MG_SHARED NSString *MGMachine(void) {
    size_t size = 0;
    sysctlbyname("hw.machine", NULL, &size, NULL, 0);
    if (!size) return @"iPhone";
    char *machine = calloc(1, size);
    if (!machine) return @"iPhone";
    sysctlbyname("hw.machine", machine, &size, NULL, 0);
    NSString *result = [NSString stringWithUTF8String:machine] ?: @"iPhone";
    free(machine);
    return result;
}

// Same Device ID derivation as 1.1.x. identifierForVendor is only a last
// resort when MobileGestalt gives nothing, exactly as before.
MG_SHARED NSString *MGDeviceID(void) {
    static NSString *cached = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSUserDefaults *defaults = MGLicenseDefaults();
        NSString *stored = [[defaults stringForKey:@"licenseDeviceID"] uppercaseString];
        if (!MGValidDeviceID(stored)) stored = [[defaults stringForKey:@"deviceIDDisplay"] uppercaseString];
        if (MGValidDeviceID(stored)) {
            cached = stored;
            return;
        }
        NSString *udid = MGGestaltString(CFSTR("UniqueDeviceID"));
        NSString *serial = MGGestaltString(CFSTR("SerialNumber"));
        NSString *raw = [NSString stringWithFormat:@"%@|%@|%@|%@", udid ?: @"", serial ?: @"", MGMachine(), MGPackageID];
        if (!(udid.length || serial.length)) {
            NSString *vendor = nil;
            @try {
                id device = [NSClassFromString(@"UIDevice") valueForKey:@"currentDevice"];
                vendor = [[device valueForKey:@"identifierForVendor"] valueForKey:@"UUIDString"];
            } @catch (__unused NSException *e) {}
            if (![vendor isKindOfClass:NSString.class] || !vendor.length) vendor = [NSUUID UUID].UUIDString;
            raw = [NSString stringWithFormat:@"%@|%@|%@", vendor, MGMachine(), MGPackageID];
        }
        NSString *hex = [MGHexSHA256(raw) uppercaseString];
        cached = [NSString stringWithFormat:@"NS-%@-%@-%@-%@",
                  [hex substringWithRange:NSMakeRange(0, 4)],
                  [hex substringWithRange:NSMakeRange(4, 4)],
                  [hex substringWithRange:NSMakeRange(8, 4)],
                  [hex substringWithRange:NSMakeRange(12, 4)]];
    });
    return cached;
}

MG_SHARED NSString *MGLicenseToken(NSString *deviceID) {
    return MGHexSHA256([NSString stringWithFormat:@"%@|%@|%@", deviceID, MGPackageID, MGLicenseSalt]);
}

MG_SHARED BOOL MGStoredLicenseActive(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)MGLicenseDomain);
    NSUserDefaults *defaults = MGLicenseDefaults();
    id current = [defaults objectForKey:@"licenseActive"];
    if (current) return [current boolValue];
    return [defaults boolForKey:@"licenseActivated"];
}

MG_SHARED void MGPrepareLicenseDisplay(NSString *deviceID) {
    NSUserDefaults *defaults = MGLicenseDefaults();
    BOOL active = MGStoredLicenseActive();
    [defaults setObject:deviceID forKey:@"licenseDeviceID"];
    [defaults setObject:deviceID forKey:@"deviceIDDisplay"];
    if (![defaults stringForKey:@"licenseStatusDisplay"]) {
        [defaults setObject:(active ? @"Activated" : @"Unactivated") forKey:@"licenseStatusDisplay"];
    }
    [defaults setBool:active forKey:@"licenseActive"];
    [defaults setBool:active forKey:@"licenseActivated"];
    [defaults synchronize];
}

MG_SHARED void MGStoreLicense(NSString *deviceID, BOOL active) {
    NSUserDefaults *defaults = MGLicenseDefaults();
    [defaults setObject:deviceID forKey:@"licenseDeviceID"];
    [defaults setObject:deviceID forKey:@"deviceIDDisplay"];
    [defaults setObject:(active ? @"Activated" : @"Unactivated") forKey:@"licenseStatusDisplay"];
    [defaults setBool:active forKey:@"licenseActive"];
    [defaults setBool:active forKey:@"licenseActivated"];
    [defaults setDouble:NSDate.date.timeIntervalSince1970 forKey:@"licenseLastCheck"];
    [defaults synchronize];
    MGPostDarwin(MGLicenseChangedName);
}

// Checks the live registry. On a network or registry error the stored state is
// kept, so an offline device never loses its activation.
MG_SHARED void MGCheckLicense(NSString *deviceID, void (^completion)(BOOL active, NSError *error)) {
    NSString *urlText = [NSString stringWithFormat:@"%@?t=%.0f", MGRegistryURL, NSDate.date.timeIntervalSince1970];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlText]
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:15.0];
    [request setValue:@"ModuleGlass/" MG_VERSION forHTTPHeaderField:@"User-Agent"];
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSError *finalError = error;
        BOOL active = MGStoredLicenseActive();
        NSArray *entries = nil;
        if (!finalError && [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode != 200) {
            finalError = [NSError errorWithDomain:@"ModuleGlassLicense" code:((NSHTTPURLResponse *)response).statusCode
                                         userInfo:@{NSLocalizedDescriptionKey: @"The activation server returned an unexpected response."}];
        }
        if (!finalError && !data.length) {
            finalError = [NSError errorWithDomain:@"ModuleGlassLicense" code:1
                                         userInfo:@{NSLocalizedDescriptionKey: @"The activation server returned no data."}];
        }
        if (!finalError) {
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&finalError];
            entries = [json isKindOfClass:NSDictionary.class] ? ((NSDictionary *)json)[@"active"] : nil;
            if (!finalError && ![entries isKindOfClass:NSArray.class]) {
                finalError = [NSError errorWithDomain:@"ModuleGlassLicense" code:2
                                             userInfo:@{NSLocalizedDescriptionKey: @"The activation registry is invalid."}];
            }
        }
        if (!finalError) {
            active = NO;
            NSString *wanted = MGLicenseToken(deviceID).lowercaseString;
            for (id entry in entries) {
                if ([entry isKindOfClass:NSString.class] && [((NSString *)entry).lowercaseString isEqualToString:wanted]) {
                    active = YES;
                    break;
                }
            }
            MGStoreLicense(deviceID, active);
        }
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(active, finalError); });
    }] resume];
}
