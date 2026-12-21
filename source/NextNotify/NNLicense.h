// Next Notify license: same Device ID, registry format and salt as the other
// Next Solution paid tweaks, so NS Admin and the GitHub PayPal sync handle it unchanged.
// Shared by the SpringBoard engine and the Settings page.
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <dlfcn.h>
#import <notify.h>
#import "NNBridge.h"
#import <sys/sysctl.h>

#define NNL_SHARED static __attribute__((unused))

NNL_SHARED NSString *const NNLPackageID = @"com.nextsolution.nextnotify";
NNL_SHARED NSString *const NNLPath = @"/var/mobile/Library/Preferences/com.nextsolution.nextnotify.license.plist";
NNL_SHARED NSString *const NNLRegistryURL = @"https://raw.githubusercontent.com/zeshan0727/NextJailbreak/main/licenses/nextnotify.json";
NNL_SHARED NSString *const NNLBuyURL = @"https://nextjailbreak.com/license/nextnotify/";
NNL_SHARED NSString *const NNLPriceText = @"$2.99";
NNL_SHARED NSString *const NNLSalt = @"nextsolution-license-v1";
NNL_SHARED NSString *const NNLHardwareSalt = @"nextjailbreak-hardware-id-v2";
NNL_SHARED const char *NNLChangedNotification = "com.nextsolution.nextnotify/license.changed";
NNL_SHARED const char *NNLCheckNotification = "com.nextsolution.nextnotify/license.check";

NNL_SHARED NSString *NNLSHA256(NSString *input) {
 NSData *data = [input dataUsingEncoding:NSUTF8StringEncoding];
 unsigned char digest[CC_SHA256_DIGEST_LENGTH];
 CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
 NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
 for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
 return hex;
}

NNL_SHARED NSMutableDictionary *NNLRead(void) {
 NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:NNLPath];
 return [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary new];
}

NNL_SHARED BOOL NNLWrite(NSDictionary *data) { return [data writeToFile:NNLPath atomically:YES]; }

NNL_SHARED BOOL NNLValidID(NSString *value) {
 if (![value isKindOfClass:NSString.class]) return NO;
 NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"^NJ-[A-F0-9]{4}(-[A-F0-9]{4}){5}$" options:0 error:nil];
 return [regex firstMatchInString:value options:0 range:NSMakeRange(0, value.length)] != nil;
}

NNL_SHARED NSString *NNLGestalt(CFStringRef key) {
 typedef CFTypeRef (*NNLCopyAnswer)(CFStringRef);
 static NNLCopyAnswer copyAnswer = NULL;
 static dispatch_once_t once;
 dispatch_once(&once, ^{
 void *handle = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_LAZY);
 if (handle) copyAnswer = (NNLCopyAnswer)dlsym(handle, "MGCopyAnswer");
 });
 if (!copyAnswer) return nil;
 CFTypeRef value = copyAnswer(key);
 if (!value) return nil;
 NSString *result = CFGetTypeID(value) == CFStringGetTypeID() ? [(__bridge NSString *)value copy] : nil;
 CFRelease(value);
 return result;
}

NNL_SHARED NSString *NNLMachine(void) {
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

NNL_SHARED NSString *NNLSystemVersion(void) {
 NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
 return v.patchVersion ? [NSString stringWithFormat:@"%ld.%ld.%ld", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion]
                       : [NSString stringWithFormat:@"%ld.%ld", (long)v.majorVersion, (long)v.minorVersion];
}

// NJ hardware ID: SHA-256 of salt|UDID, grouped. Identical to Module Glass, so a customer
// sees one Device ID across Next Solution tweaks. If this process can't read the UDID,
// the ID SpringBoard saved is used instead.
NNL_SHARED NSString *NNLDeviceID(void) {
 static NSString *cached = nil;
 if (cached) return cached;
 NSString *udid = NNLGestalt(CFSTR("UniqueDeviceID"));
 if (udid.length) {
 NSString *hex = [NNLSHA256([NSString stringWithFormat:@"%@|%@", NNLHardwareSalt, udid.uppercaseString]) uppercaseString];
 NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:@"NJ"];
 for (NSUInteger i = 0; i < 6; i++) [parts addObject:[hex substringWithRange:NSMakeRange(i * 4, 4)]];
 cached = [parts componentsJoinedByString:@"-"];
 return cached;
 }
 NSString *stored = [NNLRead()[@"deviceID"] uppercaseString];
 if (NNLValidID(stored)) cached = stored;
 return cached;
}

NNL_SHARED NSString *NNLToken(NSString *deviceID) {
 return [NNLSHA256([NSString stringWithFormat:@"%@|%@|%@", deviceID, NNLPackageID, NNLSalt]) lowercaseString];
}

// Saved activation only counts for this device: the stored token must match its Device ID.
NNL_SHARED BOOL NNLStoredActive(void) {
 NSDictionary *saved = NNLRead();
 NSString *deviceID = NNLDeviceID();
 return deviceID.length && [saved[@"active"] boolValue] && [saved[@"token"] isEqual:NNLToken(deviceID)];
}

NNL_SHARED void NNLRememberDeviceID(void) {
 NSString *deviceID = NNLDeviceID();
 if (!deviceID.length) return;
 NSMutableDictionary *saved = NNLRead();
 if ([saved[@"deviceID"] isEqual:deviceID]) return;
 saved[@"deviceID"] = deviceID;
 NNLWrite(saved);
}

NNL_SHARED void NNLStore(BOOL active, NSString *deviceID) {
 NSMutableDictionary *saved = NNLRead();
 if (deviceID.length) saved[@"deviceID"] = deviceID;
 saved[@"active"] = @(active);
 if (active && deviceID.length) saved[@"token"] = NNLToken(deviceID); else [saved removeObjectForKey:@"token"];
 saved[@"lastCheck"] = @(NSDate.date.timeIntervalSince1970);
 NNLWrite(saved);
 notify_post(NNLChangedNotification);
}

NNL_SHARED NSTimeInterval NNLLastCheck(void) { return [NNLRead()[@"lastCheck"] doubleValue]; }

NNL_SHARED NSURL *NNLPurchaseURL(void) {
 NSURLComponents *c = [NSURLComponents componentsWithString:NNLBuyURL];
 NSMutableArray *items = [NSMutableArray array];
 NSString *deviceID = NNLDeviceID();
 if (deviceID.length) [items addObject:[NSURLQueryItem queryItemWithName:@"device" value:deviceID]];
 [items addObject:[NSURLQueryItem queryItemWithName:@"model" value:NNLMachine()]];
 [items addObject:[NSURLQueryItem queryItemWithName:@"ios" value:NNLSystemVersion()]];
 c.queryItems = items;
 return c.URL;
}

// Checks the live registry. On a network or registry error the saved state is kept,
// so an offline device never loses its activation.
NNL_SHARED void NNLCheck(void (^completion)(BOOL active, NSError *error)) {
 NSString *deviceID = NNLDeviceID();
 if (!deviceID.length) {
 NSError *e = [NSError errorWithDomain:@"NextNotifyLicense" code:3 userInfo:@{NSLocalizedDescriptionKey: @"Device ID is not available yet. Respring, then try again."}];
 dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(NNLStoredActive(), e); });
 return;
 }
 NSString *urlText = [NSString stringWithFormat:@"%@?t=%.0f", NNLRegistryURL, NSDate.date.timeIntervalSince1970];
 NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlText] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
 [request setValue:@"NextNotify/" NN_VERSION forHTTPHeaderField:@"User-Agent"];
 [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
 NSError *problem = error;
 BOOL active = NNLStoredActive();
 if (!problem && [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode != 200)
 problem = [NSError errorWithDomain:@"NextNotifyLicense" code:((NSHTTPURLResponse *)response).statusCode userInfo:@{NSLocalizedDescriptionKey: @"The activation server returned an unexpected response."}];
 NSArray *entries = nil;
 if (!problem) {
 id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:&problem] : nil;
 entries = [json isKindOfClass:NSDictionary.class] ? ((NSDictionary *)json)[@"active"] : nil;
 if (!problem && ![entries isKindOfClass:NSArray.class])
 problem = [NSError errorWithDomain:@"NextNotifyLicense" code:2 userInfo:@{NSLocalizedDescriptionKey: @"The activation registry is invalid."}];
 }
 if (!problem) {
 NSString *token = NNLToken(deviceID);
 active = NO;
 for (id entry in entries) if ([entry isKindOfClass:NSString.class] && [((NSString *)entry).lowercaseString isEqualToString:token]) { active = YES; break; }
 NNLStore(active, deviceID);
 }
 dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(active, problem); });
 }] resume];
}
