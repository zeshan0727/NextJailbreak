// Havoc edition (make HAVOC=1): Havoc sells Rotor, so nothing here sells, prices or links to a shop.
// Havoc's rules: the DRM token stays on our own server, no check on a respring or a timer, HTTPS only,
// a signed license that works offline, and at most one check a month after activation.
// The first check runs only when the customer taps Activate, because it sends the UDID.
#import <Security/Security.h>
#import "public-key.h"

RTL_SHARED NSString *const RTLServerURL = @"https://license.nextjailbreak.com/v1/check";
RTL_SHARED const char *RTLDoneNotification = "com.nextsolution.rotor/license.done";
RTL_SHARED const NSTimeInterval RTLRecheckAfter = 30 * 86400;

RTL_SHARED NSError *RTLProblem(NSString *text) { return [NSError errorWithDomain:@"RotorLicense" code:1 userInfo:@{NSLocalizedDescriptionKey: text}]; }

// License text: nj-havoc-1|package|Device ID|day it was issued. The Device ID is a salted hash, never the UDID.
RTL_SHARED BOOL RTLSigned(NSString *text, NSString *signature, NSString *deviceID) {
    if (![text isKindOfClass:NSString.class] || ![signature isKindOfClass:NSString.class] || !deviceID.length) return NO;
    NSArray<NSString *> *part = [text componentsSeparatedByString:@"|"];
    if (part.count != 4 || ![part[0] isEqualToString:@"nj-havoc-1"] || ![part[1] isEqualToString:RTLPackageID] || ![part[2] isEqualToString:deviceID]) return NO;
    NSData *point = [[NSData alloc] initWithBase64EncodedString:@RTL_PUBLIC_KEY options:0], *sig = [[NSData alloc] initWithBase64EncodedString:signature options:0];
    if (point.length != 65 || !sig.length) return NO;
    SecKeyRef key = SecKeyCreateWithData((__bridge CFDataRef)point, (__bridge CFDictionaryRef)@{(__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeECSECPrimeRandom, (__bridge id)kSecAttrKeyClass: (__bridge id)kSecAttrKeyClassPublic}, NULL);
    if (!key) return NO;
    BOOL good = SecKeyVerifySignature(key, kSecKeyAlgorithmECDSASignatureMessageX962SHA256, (__bridge CFDataRef)[text dataUsingEncoding:NSUTF8StringEncoding], (__bridge CFDataRef)sig, NULL);
    CFRelease(key); return good;
}

RTL_SHARED BOOL RTLStoredActive(void) {
    NSString *deviceID = RTLDeviceID(); if (RTLTester(deviceID)) return YES;
    NSDictionary *saved = RTLRead(); NSString *text = saved[@"license"], *signature = saved[@"signature"];
    static NSString *known; static BOOL good;      // the Settings page asks every few seconds; the signature is checked once
    NSString *now = [NSString stringWithFormat:@"%@ %@ %@", text, signature, deviceID];
    @synchronized (RTLPackageID) { if (![now isEqualToString:known]) { known = now; good = RTLSigned(text, signature, deviceID); } return good; }
}

RTL_SHARED BOOL RTLRecheckDue(void) { return RTLRead()[@"license"] && fabs(NSDate.date.timeIntervalSince1970 - RTLLastCheck()) > RTLRecheckAfter; }

RTL_SHARED void RTLKeep(NSString *text, NSString *signature) {
    NSMutableDictionary *saved = RTLRead(); NSString *deviceID = RTLDeviceID();
    if (deviceID.length) saved[@"deviceID"] = deviceID;
    if (text) { saved[@"license"] = text; saved[@"signature"] = signature; } else [saved removeObjectsForKeys:@[@"license", @"signature"]];
    saved[@"lastCheck"] = @(NSDate.date.timeIntervalSince1970);
    RTLWrite(saved); notify_post(RTLChangedNotification);
}

// Only a clear "not bought" answer removes a license. Offline, or with the server or Havoc down, it stays.
RTL_SHARED void RTLAsk(NSString *udid, void (^completion)(BOOL active, NSError *error)) {
    void (^done)(NSError *) = ^(NSError *e) { dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(RTLStoredActive(), e); }); };
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:RTLServerURL] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
    r.HTTPMethod = @"POST"; [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"]; [r setValue:@"Rotor/" RT_VERSION forHTTPHeaderField:@"User-Agent"];
    r.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"udid": udid, @"model": RTLMachine(), @"package": RTLPackageID} options:0 error:nil];
    NSURLSession *session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
    [[session dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) { done(RTLProblem(@"No connection to the license server. Check your internet and try again.")); return; }
        NSDictionary *a = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (((NSHTTPURLResponse *)response).statusCode != 200 || ![a isKindOfClass:NSDictionary.class] || ![a[@"active"] isKindOfClass:NSNumber.class]) { done(RTLProblem(@"Havoc couldn't be reached. Try again in a few minutes.")); return; }
        if (![a[@"active"] boolValue]) { RTLKeep(nil, nil); done(nil); return; }
        if (!RTLSigned(a[@"license"], a[@"signature"], RTLDeviceID())) { done(RTLProblem(@"The license couldn't be verified. Update Rotor and try again.")); return; }
        RTLKeep(a[@"license"], a[@"signature"]); done(nil);
    }] resume];
    [session finishTasksAndInvalidate];
}

// Settings may not be allowed to read the UDID. Then SpringBoard, which can, asks for it.
RTL_SHARED void RTLCheck(void (^completion)(BOOL active, NSError *error)) {
    NSString *udid = RTLGestalt(CFSTR("UniqueDeviceID")); if (udid.length) { RTLAsk(udid, completion); return; }
    void (^answer)(NSError *) = ^(NSError *e) { if (completion) completion(RTLStoredActive(), e); };
    if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) { dispatch_async(dispatch_get_main_queue(), ^{ answer(RTLProblem(@"This iPhone's ID isn't available yet. Respring, then try again.")); }); return; }
    __block BOOL over = NO; int token = 0;
    notify_register_dispatch(RTLDoneNotification, &token, dispatch_get_main_queue(), ^(int t) { if (over) return; over = YES; notify_cancel(t); NSString *p = RTLRead()[@"problem"]; answer(p.length ? RTLProblem(p) : nil); });
    notify_post(RTLCheckNotification);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (over) return; over = YES; notify_cancel(token); answer(RTLProblem(@"Rotor didn't answer. Respring, then try again.")); });
}
