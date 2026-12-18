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

#define MG_VERSION "1.2.0~beta10"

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

#pragma mark - License (same registry, salt and storage as 1.1.x)
//
// Two Device ID formats exist. Main's activation uses the hardware ID
// "NJ-xxxx-xxxx-xxxx-xxxx-xxxx-xxxx" (UDID based); 1.1.19 used the legacy
// "NS-xxxx-xxxx-xxxx-xxxx". A device counts as activated if EITHER token is in
// the live registry, so no existing customer is ever switched off.

static NSString * const MGPackageID = @"com.nextsolution.nextaura.cc-module-backgrounds";
static NSString * const MGLicenseDomain = @"com.nextsolution.moduleglass";
static NSString * const MGLicenseChangedName = @"com.nextsolution.moduleglass/license.changed";
static NSString * const MGRegistryURL = @"https://raw.githubusercontent.com/zeshan0727/NextJailbreak/main/licenses/moduleglass.json";
static NSString * const MGLicenseSalt = @"nextsolution-license-v1";
static NSString * const MGHardwareIDSalt = @"nextjailbreak-hardware-id-v2";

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

MG_SHARED BOOL MGMatches(NSString *value, NSString *pattern) {
    if (![value isKindOfClass:NSString.class]) return NO;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
    return [regex firstMatchInString:value options:0 range:NSMakeRange(0, value.length)] != nil;
}

MG_SHARED BOOL MGValidLegacyID(NSString *value) { return MGMatches(value, @"^NS-[A-F0-9]{4}(-[A-F0-9]{4}){3}$"); }
MG_SHARED BOOL MGValidHardwareID(NSString *value) { return MGMatches(value, @"^NJ-[A-F0-9]{4}(-[A-F0-9]{4}){5}$"); }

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

MG_SHARED NSString *MGGroupedID(NSString *prefix, NSString *hex, NSUInteger groups) {
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:prefix];
    for (NSUInteger i = 0; i < groups; i++) [parts addObject:[hex substringWithRange:NSMakeRange(i * 4, 4)]];
    return [parts componentsJoinedByString:@"-"];
}

// Main's hardware ID: SHA-256 of salt|UDID. Nil if the UDID can't be read.
MG_SHARED NSString *MGHardwareID(void) {
    static NSString *cached = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSUserDefaults *defaults = MGLicenseDefaults();
        for (NSString *key in @[@"licenseDeviceID", @"hardwareLicenseDeviceID"]) {
            NSString *stored = [[defaults stringForKey:key] uppercaseString];
            if (MGValidHardwareID(stored)) { cached = stored; return; }
        }
        NSString *udid = MGGestaltString(CFSTR("UniqueDeviceID"));
        if (!udid.length) return;
        NSString *hex = [MGHexSHA256([NSString stringWithFormat:@"%@|%@", MGHardwareIDSalt, udid.uppercaseString]) uppercaseString];
        cached = MGGroupedID(@"NJ", hex, 6);
    });
    return cached;
}

// 1.1.19's legacy ID, kept so activations made with it still count.
MG_SHARED NSString *MGLegacyDeviceID(void) {
    static NSString *cached = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSUserDefaults *defaults = MGLicenseDefaults();
        for (NSString *key in @[@"legacyLicenseDeviceID", @"licenseDeviceID", @"deviceIDDisplay"]) {
            NSString *stored = [[defaults stringForKey:key] uppercaseString];
            if (MGValidLegacyID(stored)) { cached = stored; return; }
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
        cached = MGGroupedID(@"NS", [MGHexSHA256(raw) uppercaseString], 4);
    });
    return cached;
}

// The ID shown in Settings and sent to checkout: main's hardware ID when available.
MG_SHARED NSString *MGDeviceID(void) {
    return MGHardwareID() ?: MGLegacyDeviceID();
}

MG_SHARED NSString *MGLicenseToken(NSString *deviceID) {
    return MGHexSHA256([NSString stringWithFormat:@"%@|%@|%@", deviceID, MGPackageID, MGLicenseSalt]);
}

MG_SHARED NSArray<NSString *> *MGLicenseTokens(void) {
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    for (NSString *deviceID in @[MGHardwareID() ?: @"", MGLegacyDeviceID() ?: @""]) {
        if (deviceID.length) [tokens addObject:MGLicenseToken(deviceID).lowercaseString];
    }
    return tokens;
}

MG_SHARED BOOL MGStoredLicenseActive(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)MGLicenseDomain);
    NSUserDefaults *defaults = MGLicenseDefaults();
    id current = [defaults objectForKey:@"licenseActive"];
    if (current) return [current boolValue];
    return [defaults boolForKey:@"licenseActivated"];
}

MG_SHARED void MGRememberDeviceIDs(NSUserDefaults *defaults) {
    NSString *deviceID = MGDeviceID();
    [defaults setObject:deviceID forKey:@"licenseDeviceID"];
    [defaults setObject:deviceID forKey:@"deviceIDDisplay"];
    if (MGHardwareID()) [defaults setObject:MGHardwareID() forKey:@"hardwareLicenseDeviceID"];
    if (MGLegacyDeviceID()) [defaults setObject:MGLegacyDeviceID() forKey:@"legacyLicenseDeviceID"];
}

MG_SHARED void MGPrepareLicenseDisplay(void) {
    NSUserDefaults *defaults = MGLicenseDefaults();
    BOOL active = MGStoredLicenseActive();
    MGRememberDeviceIDs(defaults);
    if (![defaults stringForKey:@"licenseStatusDisplay"]) {
        [defaults setObject:(active ? @"Activated" : @"Unactivated") forKey:@"licenseStatusDisplay"];
    }
    [defaults setBool:active forKey:@"licenseActive"];
    [defaults setBool:active forKey:@"licenseActivated"];
    [defaults synchronize];
}

MG_SHARED void MGStoreLicense(BOOL active) {
    NSUserDefaults *defaults = MGLicenseDefaults();
    MGRememberDeviceIDs(defaults);
    [defaults setObject:(active ? @"Activated" : @"Unactivated") forKey:@"licenseStatusDisplay"];
    [defaults setBool:active forKey:@"licenseActive"];
    [defaults setBool:active forKey:@"licenseActivated"];
    [defaults setDouble:NSDate.date.timeIntervalSince1970 forKey:@"licenseLastCheck"];
    [defaults synchronize];
    MGPostDarwin(MGLicenseChangedName);
}

// Checks the live registry. On a network or registry error the stored state is
// kept, so an offline device never loses its activation.
MG_SHARED void MGCheckLicense(void (^completion)(BOOL active, NSError *error)) {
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
            NSArray<NSString *> *wanted = MGLicenseTokens();
            for (id entry in entries) {
                if ([entry isKindOfClass:NSString.class] && [wanted containsObject:((NSString *)entry).lowercaseString]) {
                    active = YES;
                    break;
                }
            }
            MGStoreLicense(active);
        }
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(active, finalError); });
    }] resume];
}
