// QuickFloat Folders license: same Device ID, registry format and salt as the other
// Next Solution paid tweaks, so NS Admin and the GitHub PayPal sync handle it unchanged.
// Shared by the SpringBoard tweak, the QuickFloat app and the Settings pane.
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <dlfcn.h>
#import <notify.h>
#import <sys/sysctl.h>

#define QFL_SHARED static __attribute__((unused))
#define QFL_VERSION "1.2.1"

QFL_SHARED NSString *const QFLPackageID = @"com.nextsolution.quickfloatfolders";
QFL_SHARED NSString *const QFLPath = @"/var/mobile/Library/Preferences/com.nextsolution.quickfloatfolders.license.plist";
QFL_SHARED NSString *const QFLRegistryURL = @"https://raw.githubusercontent.com/zeshan0727/NextJailbreak/main/licenses/quickfloat.json";
QFL_SHARED NSString *const QFLBuyURL = @"https://nextjailbreak.com/license/quickfloat/";
QFL_SHARED NSString *const QFLPriceText = @"$0.99";
QFL_SHARED NSString *const QFLSalt = @"nextsolution-license-v1";
QFL_SHARED NSString *const QFLHardwareSalt = @"nextjailbreak-hardware-id-v2";
QFL_SHARED const char *QFLChangedNotification = "com.nextsolution.quickfloatfolders/license.changed";
QFL_SHARED const char *QFLCheckNotification = "com.nextsolution.quickfloatfolders/license.check";

QFL_SHARED NSString *QFLSHA256(NSString *input) {
 NSData *data = [input dataUsingEncoding:NSUTF8StringEncoding];
 unsigned char digest[CC_SHA256_DIGEST_LENGTH];
 CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
 NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
 for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
 return hex;
}

QFL_SHARED NSMutableDictionary *QFLRead(void) {
 NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:QFLPath];
 return [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary new];
}

QFL_SHARED BOOL QFLWrite(NSDictionary *data) { return [data writeToFile:QFLPath atomically:YES]; }

QFL_SHARED BOOL QFLValidID(NSString *value) {
 if (![value isKindOfClass:NSString.class]) return NO;
 NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"^NJ-[A-F0-9]{4}(-[A-F0-9]{4}){5}$" options:0 error:nil];
 return [regex firstMatchInString:value options:0 range:NSMakeRange(0, value.length)] != nil;
}

QFL_SHARED NSString *QFLGestalt(CFStringRef key) {
 typedef CFTypeRef (*QFLCopyAnswer)(CFStringRef);
 static QFLCopyAnswer copyAnswer = NULL;
 static dispatch_once_t once;
 dispatch_once(&once, ^{
 void *handle = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_LAZY);
 if (handle) copyAnswer = (QFLCopyAnswer)dlsym(handle, "MGCopyAnswer");
 });
 if (!copyAnswer) return nil;
 CFTypeRef value = copyAnswer(key);
 if (!value) return nil;
 NSString *result = CFGetTypeID(value) == CFStringGetTypeID() ? [(__bridge NSString *)value copy] : nil;
 CFRelease(value);
 return result;
}

QFL_SHARED NSString *QFLMachine(void) {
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

QFL_SHARED NSString *QFLSystemVersion(void) {
 NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
 return v.patchVersion ? [NSString stringWithFormat:@"%ld.%ld.%ld", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion]
                       : [NSString stringWithFormat:@"%ld.%ld", (long)v.majorVersion, (long)v.minorVersion];
}

// NJ hardware ID: SHA-256 of salt|UDID, grouped. Identical to Module Glass, so a customer
// sees one Device ID across Next Solution tweaks. If this process can't read the UDID,
// the ID SpringBoard saved is used instead.
QFL_SHARED NSString *QFLDeviceID(void) {
 static NSString *cached = nil;
 if (cached) return cached;
 NSString *udid = QFLGestalt(CFSTR("UniqueDeviceID"));
 if (udid.length) {
 NSString *hex = [QFLSHA256([NSString stringWithFormat:@"%@|%@", QFLHardwareSalt, udid.uppercaseString]) uppercaseString];
 NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:@"NJ"];
 for (NSUInteger i = 0; i < 6; i++) [parts addObject:[hex substringWithRange:NSMakeRange(i * 4, 4)]];
 cached = [parts componentsJoinedByString:@"-"];
 return cached;
 }
 NSString *stored = [QFLRead()[@"deviceID"] uppercaseString];
 if (QFLValidID(stored)) cached = stored;
 return cached;
}

QFL_SHARED NSString *QFLToken(NSString *deviceID) {
 return [QFLSHA256([NSString stringWithFormat:@"%@|%@|%@", deviceID, QFLPackageID, QFLSalt]) lowercaseString];
}

// Saved activation only counts for this device: the stored token must match its Device ID.
QFL_SHARED BOOL QFLStoredActive(void) {
 NSDictionary *saved = QFLRead();
 NSString *deviceID = QFLDeviceID();
 return deviceID.length && [saved[@"active"] boolValue] && [saved[@"token"] isEqual:QFLToken(deviceID)];
}

QFL_SHARED void QFLRememberDeviceID(void) {
 NSString *deviceID = QFLDeviceID();
 if (!deviceID.length) return;
 NSMutableDictionary *saved = QFLRead();
 if ([saved[@"deviceID"] isEqual:deviceID]) return;
 saved[@"deviceID"] = deviceID;
 QFLWrite(saved);
}

QFL_SHARED void QFLStore(BOOL active, NSString *deviceID) {
 NSMutableDictionary *saved = QFLRead();
 if (deviceID.length) saved[@"deviceID"] = deviceID;
 saved[@"active"] = @(active);
 if (active && deviceID.length) saved[@"token"] = QFLToken(deviceID); else [saved removeObjectForKey:@"token"];
 saved[@"lastCheck"] = @(NSDate.date.timeIntervalSince1970);
 QFLWrite(saved);
 notify_post(QFLChangedNotification);
}

QFL_SHARED NSTimeInterval QFLLastCheck(void) { return [QFLRead()[@"lastCheck"] doubleValue]; }

QFL_SHARED NSURL *QFLPurchaseURL(void) {
 NSURLComponents *c = [NSURLComponents componentsWithString:QFLBuyURL];
 NSMutableArray *items = [NSMutableArray array];
 NSString *deviceID = QFLDeviceID();
 if (deviceID.length) [items addObject:[NSURLQueryItem queryItemWithName:@"device" value:deviceID]];
 [items addObject:[NSURLQueryItem queryItemWithName:@"model" value:QFLMachine()]];
 [items addObject:[NSURLQueryItem queryItemWithName:@"ios" value:QFLSystemVersion()]];
 c.queryItems = items;
 return c.URL;
}

// Checks the live registry. On a network or registry error the saved state is kept,
// so an offline device never loses its activation.
QFL_SHARED void QFLCheck(void (^completion)(BOOL active, NSError *error)) {
 NSString *deviceID = QFLDeviceID();
 if (!deviceID.length) {
 NSError *e = [NSError errorWithDomain:@"QuickFloatLicense" code:3 userInfo:@{NSLocalizedDescriptionKey: @"Device ID is not available yet. Respring, then try again."}];
 dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(QFLStoredActive(), e); });
 return;
 }
 NSString *urlText = [NSString stringWithFormat:@"%@?t=%.0f", QFLRegistryURL, NSDate.date.timeIntervalSince1970];
 NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlText] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
 [request setValue:@"QuickFloat/" QFL_VERSION forHTTPHeaderField:@"User-Agent"];
 [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
 NSError *problem = error;
 BOOL active = QFLStoredActive();
 if (!problem && [response isKindOfClass:NSHTTPURLResponse.class] && ((NSHTTPURLResponse *)response).statusCode != 200)
 problem = [NSError errorWithDomain:@"QuickFloatLicense" code:((NSHTTPURLResponse *)response).statusCode userInfo:@{NSLocalizedDescriptionKey: @"The activation server returned an unexpected response."}];
 NSArray *entries = nil;
 if (!problem) {
 id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:&problem] : nil;
 entries = [json isKindOfClass:NSDictionary.class] ? ((NSDictionary *)json)[@"active"] : nil;
 if (!problem && ![entries isKindOfClass:NSArray.class])
 problem = [NSError errorWithDomain:@"QuickFloatLicense" code:2 userInfo:@{NSLocalizedDescriptionKey: @"The activation registry is invalid."}];
 }
 if (!problem) {
 NSString *token = QFLToken(deviceID);
 active = NO;
 for (id entry in entries) if ([entry isKindOfClass:NSString.class] && [((NSString *)entry).lowercaseString isEqualToString:token]) { active = YES; break; }
 QFLStore(active, deviceID);
 }
 dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(active, problem); });
 }] resume];
}
