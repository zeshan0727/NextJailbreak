// NextLock license: same Device ID, registry format and salt as the other
// Next Solution paid tweaks, so NS Admin and the GitHub PayPal sync handle it unchanged.
// Shared by the SpringBoard tweak and the Settings pages.
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <dlfcn.h>
#import <notify.h>
#import <sys/sysctl.h>

#define NLL_SHARED static __attribute__((unused))
#import "NLVersion.h"

NLL_SHARED NSString *const NLLPackageID = @"com.nextsolution.lockglyphtime";
NLL_SHARED NSString *const NLLPath = @"/var/mobile/Library/Preferences/com.nextsolution.lockglyphtime.license.plist";
NLL_SHARED NSString *const NLLRegistryURL = @"https://raw.githubusercontent.com/zeshan0727/NextJailbreak/main/licenses/nextlock.json";
NLL_SHARED NSString *const NLLFreshURL = @"https://api.github.com/repos/zeshan0727/NextJailbreak/contents/licenses/nextlock.json?ref=main";
NLL_SHARED NSString *const NLLBuyURL = @"https://nextjailbreak.com/license/nextlock/";
NLL_SHARED NSString *const NLLPriceText = @"$1.99";
NLL_SHARED NSString *const NLLSalt = @"nextsolution-license-v1";
NLL_SHARED NSString *const NLLHardwareSalt = @"nextjailbreak-hardware-id-v2";
NLL_SHARED const char *NLLChangedNotification = "com.nextsolution.lockglyphtime/license.changed";
NLL_SHARED const char *NLLCheckNotification = "com.nextsolution.lockglyphtime/license.check";

NLL_SHARED NSString *NLLSHA256(NSString *input) {
 NSData *data = [input dataUsingEncoding:NSUTF8StringEncoding];
 unsigned char digest[CC_SHA256_DIGEST_LENGTH];
 CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
 NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
 for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
 return hex;
}

NLL_SHARED NSMutableDictionary *NLLRead(void) {
 NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:NLLPath];
 return [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary new];
}

NLL_SHARED BOOL NLLWrite(NSDictionary *data) { return [data writeToFile:NLLPath atomically:YES]; }

NLL_SHARED BOOL NLLValidID(NSString *value) {
 if (![value isKindOfClass:NSString.class]) return NO;
 NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"^NJ-[A-F0-9]{4}(-[A-F0-9]{4}){5}$" options:0 error:nil];
 return [regex firstMatchInString:value options:0 range:NSMakeRange(0, value.length)] != nil;
}

NLL_SHARED NSString *NLLGestalt(CFStringRef key) {
 typedef CFTypeRef (*NLLCopyAnswer)(CFStringRef);
 static NLLCopyAnswer copyAnswer = NULL;
 static dispatch_once_t once;
 dispatch_once(&once, ^{
 void *handle = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_LAZY);
 if (handle) copyAnswer = (NLLCopyAnswer)dlsym(handle, "MGCopyAnswer");
 });
 if (!copyAnswer) return nil;
 CFTypeRef value = copyAnswer(key);
 if (!value) return nil;
 NSString *result = CFGetTypeID(value) == CFStringGetTypeID() ? [(__bridge NSString *)value copy] : nil;
 CFRelease(value);
 return result;
}

NLL_SHARED NSString *NLLMachine(void) {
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

NLL_SHARED NSString *NLLSystemVersion(void) {
 NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
 return v.patchVersion ? [NSString stringWithFormat:@"%ld.%ld.%ld", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion]
                       : [NSString stringWithFormat:@"%ld.%ld", (long)v.majorVersion, (long)v.minorVersion];
}

// NJ hardware ID: SHA-256 of salt|UDID, grouped. Identical to Module Glass, so a customer
// sees one Device ID across Next Solution tweaks. If this process can't read the UDID,
// the ID SpringBoard saved is used instead.
NLL_SHARED NSString *NLLDeviceID(void) {
 static NSString *cached = nil;
 if (cached) return cached;
 NSString *udid = NLLGestalt(CFSTR("UniqueDeviceID"));
 if (udid.length) {
 NSString *hex = [NLLSHA256([NSString stringWithFormat:@"%@|%@", NLLHardwareSalt, udid.uppercaseString]) uppercaseString];
 NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:@"NJ"];
 for (NSUInteger i = 0; i < 6; i++) [parts addObject:[hex substringWithRange:NSMakeRange(i * 4, 4)]];
 cached = [parts componentsJoinedByString:@"-"];
 return cached;
 }
 NSString *stored = [NLLRead()[@"deviceID"] uppercaseString];
 if (NLLValidID(stored)) cached = stored;
 return cached;
}

NLL_SHARED NSString *NLLToken(NSString *deviceID) {
 return [NLLSHA256([NSString stringWithFormat:@"%@|%@|%@", deviceID, NLLPackageID, NLLSalt]) lowercaseString];
}

// Saved activation only counts for this device: the stored token must match its Device ID.
NLL_SHARED BOOL NLLStoredActive(void) {
 NSDictionary *saved = NLLRead();
 NSString *deviceID = NLLDeviceID();
 return deviceID.length && [saved[@"active"] boolValue] && [saved[@"token"] isEqual:NLLToken(deviceID)];
}

NLL_SHARED void NLLRememberDeviceID(void) {
 NSString *deviceID = NLLDeviceID();
 if (!deviceID.length) return;
 NSMutableDictionary *saved = NLLRead();
 if ([saved[@"deviceID"] isEqual:deviceID]) return;
 saved[@"deviceID"] = deviceID;
 NLLWrite(saved);
}

NLL_SHARED void NLLStore(BOOL active, NSString *deviceID) {
 NSMutableDictionary *saved = NLLRead();
 if (deviceID.length) saved[@"deviceID"] = deviceID;
 saved[@"active"] = @(active);
 if (active && deviceID.length) saved[@"token"] = NLLToken(deviceID); else [saved removeObjectForKey:@"token"];
 saved[@"lastCheck"] = @(NSDate.date.timeIntervalSince1970);
 NLLWrite(saved);
 notify_post(NLLChangedNotification);
}

NLL_SHARED NSTimeInterval NLLLastCheck(void) { return [NLLRead()[@"lastCheck"] doubleValue]; }

NLL_SHARED NSURL *NLLPurchaseURL(void) {
 NSURLComponents *c = [NSURLComponents componentsWithString:NLLBuyURL];
 NSMutableArray *items = [NSMutableArray array];
 NSString *deviceID = NLLDeviceID();
 if (deviceID.length) [items addObject:[NSURLQueryItem queryItemWithName:@"device" value:deviceID]];
 [items addObject:[NSURLQueryItem queryItemWithName:@"model" value:NLLMachine()]];
 [items addObject:[NSURLQueryItem queryItemWithName:@"ios" value:NLLSystemVersion()]];
 c.queryItems = items;
 return c.URL;
}

// raw.githubusercontent.com keeps serving an old registry for up to 5 minutes after an approval,
// whatever is added to the address. GitHub's API is at most a minute behind, so it is asked first;
// the raw file is the fallback (the API allows 60 requests an hour per network).
NLL_SHARED void NLLFetch(BOOL fresh, void (^done)(NSData *data, NSURLResponse *response, NSError *error)) {
 NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:fresh ? NLLFreshURL : NLLRegistryURL] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
 [request setValue:@"NextLock/" NL_VERSION forHTTPHeaderField:@"User-Agent"];
 if (fresh) [request setValue:@"application/vnd.github.raw+json" forHTTPHeaderField:@"Accept"];
 [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
 BOOL good = !error && [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode == 200;
 if (fresh && !good) NLLFetch(NO, done); else done(data, response, error);
 }] resume];
}

// Checks the live registry. On a network or registry error the saved state is kept,
// so an offline device never loses its activation.
NLL_SHARED void NLLCheck(void (^completion)(BOOL active, NSError *error)) {
 NSString *deviceID = NLLDeviceID();
 if (!deviceID.length) {
 NSError *e = [NSError errorWithDomain:@"NextLockLicense" code:3 userInfo:@{NSLocalizedDescriptionKey: @"Device ID is not available yet. Respring, then try again."}];
 dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(NLLStoredActive(), e); });
 return;
 }
 NLLFetch(YES, ^(NSData *data, NSURLResponse *response, NSError *error) {
 NSError *problem = error;
 BOOL active = NLLStoredActive();
 if (!problem && [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode != 200)
 problem = [NSError errorWithDomain:@"NextLockLicense" code:((NSHTTPURLResponse *)response).statusCode userInfo:@{NSLocalizedDescriptionKey: @"The activation server returned an unexpected response."}];
 NSArray *entries = nil;
 if (!problem) {
 id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:&problem] : nil;
 entries = [json isKindOfClass:NSDictionary.class] ? ((NSDictionary *)json)[@"active"] : nil;
 if (!problem && ![entries isKindOfClass:NSArray.class])
 problem = [NSError errorWithDomain:@"NextLockLicense" code:2 userInfo:@{NSLocalizedDescriptionKey: @"The activation registry is invalid."}];
 }
 if (!problem) {
 NSString *token = NLLToken(deviceID);
 active = NO;
 for (id entry in entries) if ([entry isKindOfClass:NSString.class] && [((NSString *)entry).lowercaseString isEqualToString:token]) { active = YES; break; }
 NLLStore(active, deviceID);
 }
 dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(active, problem); });
 });
}
