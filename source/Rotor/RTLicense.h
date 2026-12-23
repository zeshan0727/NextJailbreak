// Rotor license: same Device ID, registry format and salt as the other
// Next Solution paid tweaks, so NS Admin and the GitHub PayPal sync handle it unchanged.
// Shared by the SpringBoard tweak and the Settings pages.
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <dlfcn.h>
#import <notify.h>
#import <sys/sysctl.h>

#define RTL_SHARED static __attribute__((unused))
#ifndef RT_VERSION      // the license check on a Mac brings its own
#import "Rotor.h"
#endif

RTL_SHARED NSString *const RTLPackageID = @"com.nextsolution.rotor";
RTL_SHARED NSString *const RTLPath = @"/var/mobile/Library/Preferences/com.nextsolution.rotor.license.plist";
#ifndef RT_HAVOC
RTL_SHARED NSString *const RTLRegistryURL = @"https://raw.githubusercontent.com/zeshan0727/NextJailbreak/main/licenses/rotor.json";
RTL_SHARED NSString *const RTLFreshURL = @"https://api.github.com/repos/zeshan0727/NextJailbreak/contents/licenses/rotor.json?ref=main";
RTL_SHARED NSString *const RTLBuyURL = @"https://nextjailbreak.com/license/rotor/";
RTL_SHARED NSString *const RTLPriceText = @"$1.99";
#endif
RTL_SHARED NSString *const RTLSalt = @"nextsolution-license-v1";
RTL_SHARED NSString *const RTLHardwareSalt = @"nextjailbreak-hardware-id-v2";
RTL_SHARED const char *RTLChangedNotification = "com.nextsolution.rotor/license.changed";
RTL_SHARED const char *RTLCheckNotification = "com.nextsolution.rotor/license.check";

RTL_SHARED NSString *RTLSHA256(NSString *input) {
    NSData *data = [input dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

RTL_SHARED NSMutableDictionary *RTLRead(void) {
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:RTLPath];
    return [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary new];
}

RTL_SHARED BOOL RTLWrite(NSDictionary *data) { return [data writeToFile:RTLPath atomically:YES]; }

RTL_SHARED BOOL RTLValidID(NSString *value) {
    if (![value isKindOfClass:NSString.class]) return NO;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"^NJ-[A-F0-9]{4}(-[A-F0-9]{4}){5}$" options:0 error:nil];
    return [regex firstMatchInString:value options:0 range:NSMakeRange(0, value.length)] != nil;
}

RTL_SHARED NSString *RTLGestalt(CFStringRef key) {
    typedef CFTypeRef (*RTLCopyAnswer)(CFStringRef);
    static RTLCopyAnswer copyAnswer = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
    void *handle = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_LAZY);
    if (handle) copyAnswer = (RTLCopyAnswer)dlsym(handle, "MGCopyAnswer");
    });
    if (!copyAnswer) return nil;
    CFTypeRef value = copyAnswer(key);
    if (!value) return nil;
    NSString *result = CFGetTypeID(value) == CFStringGetTypeID() ? [(__bridge NSString *)value copy] : nil;
    CFRelease(value);
    return result;
}

RTL_SHARED NSString *RTLMachine(void) {
    size_t size = 0;
    sysctlbyname("hw.machine", NULL, &size, NULL, 0);
    if (!size) return @"iPhone";
    char *machine = (char *)calloc(1, size);
    if (!machine) return @"iPhone";
    sysctlbyname("hw.machine", machine, &size, NULL, 0);
    NSString *result = [NSString stringWithUTF8String:machine] ?: @"iPhone";
    free(machine);
    return result;
}

RTL_SHARED NSString *RTLSystemVersion(void) {
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    return v.patchVersion ? [NSString stringWithFormat:@"%ld.%ld.%ld", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion]
                       : [NSString stringWithFormat:@"%ld.%ld", (long)v.majorVersion, (long)v.minorVersion];
}

// NJ hardware ID: SHA-256 of salt|UDID, grouped. Identical to Module Glass, so a customer
// sees one Device ID across Next Solution tweaks. If this process can't read the UDID,
// the ID SpringBoard saved is used instead.
RTL_SHARED NSString *RTLDeviceID(void) {
    static NSString *cached = nil;
    if (cached) return cached;
    NSString *udid = RTLGestalt(CFSTR("UniqueDeviceID"));
    if (udid.length) {
    NSString *hex = [RTLSHA256([NSString stringWithFormat:@"%@|%@", RTLHardwareSalt, udid.uppercaseString]) uppercaseString];
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:@"NJ"];
    for (NSUInteger i = 0; i < 6; i++) [parts addObject:[hex substringWithRange:NSMakeRange(i * 4, 4)]];
    cached = [parts componentsJoinedByString:@"-"];
    return cached;
    }
    NSString *stored = [RTLRead()[@"deviceID"] uppercaseString];
    if (RTLValidID(stored)) cached = stored;
    return cached;
}

RTL_SHARED NSString *RTLToken(NSString *deviceID) {
    return [RTLSHA256([NSString stringWithFormat:@"%@|%@|%@", deviceID, RTLPackageID, RTLSalt]) lowercaseString];
}

#ifndef RT_SIM
// Test builds also start on the developer's own iPhone, recognized by its NextLock activation. Release builds don't.
RTL_SHARED BOOL RTLTester(NSString *deviceID) {
    static BOOL yes; static dispatch_once_t once; if (!deviceID.length || !strstr(RT_VERSION, "test")) return NO;
    dispatch_once(&once, ^{ yes = [RTLSHA256([NSString stringWithFormat:@"%@|com.nextsolution.lockglyphtime|%@", deviceID, RTLSalt]).lowercaseString isEqualToString:@"18c4b867b96471d17bbd83aa1b0b343625220278df7f0afd56ac22d264c912c3"]; }); return yes;
}
#else
RTL_SHARED BOOL RTLTester(NSString *deviceID) { return NO; }
#endif

RTL_SHARED void RTLRememberDeviceID(void) {
    NSString *deviceID = RTLDeviceID();
    if (!deviceID.length) return;
    NSMutableDictionary *saved = RTLRead();
    if ([saved[@"deviceID"] isEqual:deviceID]) return;
    saved[@"deviceID"] = deviceID;
    RTLWrite(saved);
}

RTL_SHARED NSTimeInterval RTLLastCheck(void) { return [RTLRead()[@"lastCheck"] doubleValue]; }

#ifdef RT_HAVOC
#import "havoc/RTHavoc.h"
#else
// Saved activation only counts for this device: the stored token must match its Device ID.
RTL_SHARED BOOL RTLStoredActive(void) {
    NSDictionary *saved = RTLRead();
    NSString *deviceID = RTLDeviceID();
    return RTLTester(deviceID) || (deviceID.length && [saved[@"active"] boolValue] && [saved[@"token"] isEqual:RTLToken(deviceID)]);
}

RTL_SHARED void RTLStore(BOOL active, NSString *deviceID) {
    NSMutableDictionary *saved = RTLRead();
    if (deviceID.length) saved[@"deviceID"] = deviceID;
    saved[@"active"] = @(active);
    if (active && deviceID.length) saved[@"token"] = RTLToken(deviceID); else [saved removeObjectForKey:@"token"];
    saved[@"lastCheck"] = @(NSDate.date.timeIntervalSince1970);
    RTLWrite(saved);
    notify_post(RTLChangedNotification);
}

RTL_SHARED NSURL *RTLPurchaseURL(void) {
    NSURLComponents *c = [NSURLComponents componentsWithString:RTLBuyURL];
    NSMutableArray *items = [NSMutableArray array];
    NSString *deviceID = RTLDeviceID();
    if (deviceID.length) [items addObject:[NSURLQueryItem queryItemWithName:@"device" value:deviceID]];
    [items addObject:[NSURLQueryItem queryItemWithName:@"model" value:RTLMachine()]];
    [items addObject:[NSURLQueryItem queryItemWithName:@"ios" value:RTLSystemVersion()]];
    c.queryItems = items;
    return c.URL;
}

// raw.githubusercontent.com keeps serving an old registry for up to 5 minutes after an approval,
// whatever is added to the address. GitHub's API is at most a minute behind, so it is asked first;
// the raw file is the fallback (the API allows 60 requests an hour per network).
RTL_SHARED void RTLFetch(BOOL fresh, void (^done)(NSData *data, NSURLResponse *response, NSError *error)) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:fresh ? RTLFreshURL : RTLRegistryURL] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
    [request setValue:@"Rotor/" RT_VERSION forHTTPHeaderField:@"User-Agent"];
    if (fresh) [request setValue:@"application/vnd.github.raw+json" forHTTPHeaderField:@"Accept"];
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
    BOOL good = !error && [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode == 200;
    if (fresh && !good) RTLFetch(NO, done); else done(data, response, error);
    }] resume];
}

// Checks the live registry. On a network or registry error the saved state is kept,
// so an offline device never loses its activation.
RTL_SHARED void RTLCheck(void (^completion)(BOOL active, NSError *error)) {
    NSString *deviceID = RTLDeviceID();
    if (!deviceID.length) {
    NSError *e = [NSError errorWithDomain:@"RotorLicense" code:3 userInfo:@{NSLocalizedDescriptionKey: @"Device ID is not available yet. Respring, then try again."}];
    dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(RTLStoredActive(), e); });
    return;
    }
    RTLFetch(YES, ^(NSData *data, NSURLResponse *response, NSError *error) {
    NSError *problem = error;
    BOOL active = RTLStoredActive();
    if (!problem && [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode != 200)
    problem = [NSError errorWithDomain:@"RotorLicense" code:((NSHTTPURLResponse *)response).statusCode userInfo:@{NSLocalizedDescriptionKey: @"The activation server returned an unexpected response."}];
    NSArray *entries = nil;
    if (!problem) {
    id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:&problem] : nil;
    entries = [json isKindOfClass:NSDictionary.class] ? ((NSDictionary *)json)[@"active"] : nil;
    if (!problem && ![entries isKindOfClass:NSArray.class])
    problem = [NSError errorWithDomain:@"RotorLicense" code:2 userInfo:@{NSLocalizedDescriptionKey: @"The activation registry is invalid."}];
    }
    if (!problem) {
    NSString *token = RTLToken(deviceID);
    active = NO;
    for (id entry in entries) if ([entry isKindOfClass:NSString.class] && [((NSString *)entry).lowercaseString isEqualToString:token]) { active = YES; break; }
    RTLStore(active, deviceID);
    }
    dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(active, problem); });
    });
}
#endif
