// NS Admin Helper 1.0.0 — runs inside SpringBoard on the admin iPhone only.
//
// Every minute it reads licenses/feed.json (written by the "License PayPal
// Sync" GitHub workflow). Each new event — an automatic activation, a refund,
// a payment that needs review, or a test purchase — becomes a notification
// shown as NS Admin. Tapping it opens the request in NS Admin through
// nextsolutionlicense://request?….
//
// NS Admin is a TrollStore app, so Apple's push service can't reach it; this
// helper delivers the alert locally through SpringBoard's bulletin server.

#import <UIKit/UIKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <substrate.h>

#define NAH_VERSION "1.0.1"

static NSString * const NAHDomain = @"com.nextsolution.nsadminhelper";
static NSString * const NAHFeedURL = @"https://raw.githubusercontent.com/zeshan0727/NextJailbreak/main/licenses/feed.json";
static NSString * const NAHAdminBundle = @"com.nextsolution.licenseadmin";
static NSString * const NAHLogPath = @"/var/mobile/Library/Logs/NextSolution/ns-admin-helper.log";
static CFStringRef const NAHCheckNow = CFSTR("com.nextsolution.nsadminhelper/check-now");
static CFStringRef const NAHTestAlert = CFSTR("com.nextsolution.nsadminhelper/test");

#pragma mark - Log

static void NAHLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void NAHLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    static dispatch_queue_t queue;
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.nextsolution.nsadminhelper.log", DISPATCH_QUEUE_SERIAL);
        formatter = [NSDateFormatter new];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    });
    NSString *line = [NSString stringWithFormat:@"%@ [NSAdminHelper %s] %@\n", [formatter stringFromDate:NSDate.date], NAH_VERSION, message];
    dispatch_async(queue, ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm createDirectoryAtPath:NAHLogPath.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        NSDictionary *attributes = [fm attributesOfItemAtPath:NAHLogPath error:nil];
        if ([attributes fileSize] > 512 * 1024) [fm removeItemAtPath:NAHLogPath error:nil];
        if (![fm fileExistsAtPath:NAHLogPath]) [fm createFileAtPath:NAHLogPath contents:nil attributes:nil];
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:NAHLogPath];
        [handle seekToEndOfFile];
        [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [handle closeFile];
    });
}

#pragma mark - Settings (seen events)

static id NAHCopy(NSString *key) {
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)NAHDomain));
}

static void NAHSet(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)NAHDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)NAHDomain);
}

#pragma mark - SpringBoard bulletin server

static id NAHServer;   // BBServer, captured when SpringBoard creates it
static NSMutableDictionary<NSString *, NSValue *> *NAHOrigInits;

// BBServer's initializer has a different number of arguments on each iOS
// version, and all of them are object pointers. This pass-through forwards up
// to 12 pointer arguments unchanged (arm64 calling convention) and only keeps
// the resulting instance.
typedef void *(*NAHInitFn)(void *, SEL, void *, void *, void *, void *, void *, void *, void *, void *, void *, void *, void *, void *);

static void *NAHHookedInit(void *self, SEL _cmd, void *a1, void *a2, void *a3, void *a4, void *a5, void *a6,
                           void *a7, void *a8, void *a9, void *a10, void *a11, void *a12) {
    NAHInitFn original = (NAHInitFn)[NAHOrigInits[NSStringFromSelector(_cmd)] pointerValue];
    void *result = original ? original(self, _cmd, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12) : NULL;
    if (result) NAHServer = (__bridge id)result;
    return result;
}

static void (*NAHOrigPublish)(id, SEL, id, unsigned long long);
static void NAHHookedPublish(id self, SEL _cmd, id bulletin, unsigned long long destinations) {
    if (!NAHServer) NAHServer = self;   // any app's notification reveals the server too
    NAHOrigPublish(self, _cmd, bulletin, destinations);
}

static dispatch_queue_t NAHServerQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void **pointer = (void **)dlsym(RTLD_DEFAULT, "__BBServerQueue");
        if (pointer && *pointer) queue = (__bridge dispatch_queue_t)(*pointer);
    });
    return queue;
}

static void NAHSetIfPossible(id object, NSString *key, id value) {
    if (!value) return;
    NSString *setter = [NSString stringWithFormat:@"set%@%@:", [[key substringToIndex:1] uppercaseString], [key substringFromIndex:1]];
    if ([object respondsToSelector:NSSelectorFromString(setter)]) {
        @try { [object setValue:value forKey:key]; } @catch (__unused NSException *e) {}
    }
}

static BOOL NAHAppInstalled(NSString *bundleID) {
    Class controllerClass = NSClassFromString(@"SBApplicationController");
    SEL shared = NSSelectorFromString(@"sharedInstance");
    id controller = [controllerClass respondsToSelector:shared] ? ((id (*)(id, SEL))objc_msgSend)(controllerClass, shared) : nil;
    SEL lookup = NSSelectorFromString(@"applicationWithBundleIdentifier:");
    return controller && [controller respondsToSelector:lookup] && ((id (*)(id, SEL, id))objc_msgSend)(controller, lookup, bundleID) != nil;
}

static BOOL NAHPublishBulletin(NSString *sectionID, NSString *title, NSString *message, NSURL *url) {
    Class bulletinClass = NSClassFromString(@"BBBulletin");
    Class actionClass = NSClassFromString(@"BBAction");
    SEL publish = NSSelectorFromString(@"publishBulletin:destinations:");
    if (!NAHServer || !bulletinClass || ![NAHServer respondsToSelector:publish]) return NO;

    id bulletin = [bulletinClass new];
    NSString *identifier = NSUUID.UUID.UUIDString;
    NAHSetIfPossible(bulletin, @"title", title);
    NAHSetIfPossible(bulletin, @"message", message);
    NAHSetIfPossible(bulletin, @"sectionID", sectionID);
    NAHSetIfPossible(bulletin, @"recordID", identifier);
    NAHSetIfPossible(bulletin, @"publisherBulletinID", identifier);
    NAHSetIfPossible(bulletin, @"bulletinID", identifier);
    NAHSetIfPossible(bulletin, @"date", NSDate.date);
    NAHSetIfPossible(bulletin, @"clearable", @YES);
    NAHSetIfPossible(bulletin, @"turnsOnDisplay", @YES);

    id action = nil;
    SEL byURL = NSSelectorFromString(@"actionWithLaunchURL:callblock:");
    SEL byBundle = NSSelectorFromString(@"actionWithLaunchBundleID:callblock:");
    if (url && [actionClass respondsToSelector:byURL]) {
        action = ((id (*)(id, SEL, id, id))objc_msgSend)(actionClass, byURL, url, nil);
    } else if ([actionClass respondsToSelector:byBundle]) {
        action = ((id (*)(id, SEL, id, id))objc_msgSend)(actionClass, byBundle, sectionID, nil);
    }
    NAHSetIfPossible(bulletin, @"defaultAction", action);

    id server = NAHServer;
    void (^post)(void) = ^{
        @try {
            ((void (*)(id, SEL, id, unsigned long long))objc_msgSend)(server, publish, bulletin, 14);
        } @catch (NSException *exception) {
            NAHLog(@"publishBulletin failed: %@", exception);
        }
    };
    dispatch_queue_t queue = NAHServerQueue();
    if (queue) dispatch_async(queue, post); else dispatch_async(dispatch_get_main_queue(), post);
    return YES;
}

// Second route, used only if the bulletin server was not captured.
static BOOL NAHPostThroughDispatcher(NSString *sectionID, NSString *title, NSString *message) {
    Class requestClass = NSClassFromString(@"NCNotificationRequest");
    SEL make = NSSelectorFromString(@"notificationRequestWithSectionId:notificationId:threadId:title:message:timestamp:destinations:");
    if (![requestClass respondsToSelector:make]) return NO;
    NSSet *destinations = [NSSet setWithObjects:@"BulletinDestinationCoverSheet", @"BulletinDestinationBanner",
                           @"BulletinDestinationNotificationCenter", @"BulletinDestinationLockScreen", nil];
    id request = ((id (*)(id, SEL, id, id, id, id, id, id, id))objc_msgSend)(requestClass, make, sectionID, NSUUID.UUID.UUIDString,
                                                                              sectionID, title, message, NSDate.date, destinations);
    id app = UIApplication.sharedApplication;
    id dispatcher = nil;
    @try { dispatcher = [[app valueForKey:@"notificationDispatcher"] valueForKey:@"dispatcher"]; } @catch (__unused NSException *e) {}
    SEL post = NSSelectorFromString(@"postNotificationWithRequest:");
    if (!request || ![dispatcher respondsToSelector:post]) return NO;
    ((void (*)(id, SEL, id))objc_msgSend)(dispatcher, post, request);
    return YES;
}

static void NAHNotify(NSString *title, NSString *message, NSURL *url) {
    NSString *section = NAHAppInstalled(NAHAdminBundle) ? NAHAdminBundle : @"com.apple.Preferences";
    NSString *route = nil;
    if (NAHPublishBulletin(section, title, message, url)) route = @"bulletin";
    else if (NAHPostThroughDispatcher(section, title, message)) route = @"dispatcher";
    if (route) AudioServicesPlayAlertSound(1007);
    NAHLog(@"notify via %@ (%@): %@ — %@", route ?: @"NOTHING (no route available)", section, title, message);
}

#pragma mark - License feed

static NSString *NAHMasked(NSString *device) {
    NSArray<NSString *> *parts = [device componentsSeparatedByString:@"-"];
    if (parts.count < 3) return device ?: @"";
    return [NSString stringWithFormat:@"%@-%@…%@", parts[0], parts[1], parts.lastObject];
}

static NSString *NAHQuery(NSString *value) {
    NSMutableCharacterSet *allowed = [NSCharacterSet.URLQueryAllowedCharacterSet mutableCopy];
    [allowed removeCharactersInString:@"&=+?#"];
    return [value ?: @"" stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

static void NAHAnnounce(NSDictionary *event) {
    NSString *kind = [event[@"kind"] description] ?: @"";
    NSString *product = [event[@"productName"] description] ?: @"License";
    NSString *device = [event[@"device"] description] ?: @"";
    NSString *amount = [event[@"amount"] description];
    NSString *model = [event[@"model"] description];
    NSString *ios = [event[@"ios"] description];
    NSString *note = [event[@"note"] description] ?: @"";
    BOOL test = [event[@"test"] boolValue] || [kind isEqualToString:@"test"];

    NSMutableArray<NSString *> *details = [NSMutableArray array];
    if (device.length) [details addObject:NAHMasked(device)];
    if (model.length) [details addObject:model];
    if (ios.length) [details addObject:[@"iOS " stringByAppendingString:ios]];

    NSString *title, *message, *state;
    if ([kind isEqualToString:@"paid"]) {
        title = [NSString stringWithFormat:@"%@ sold%@", product, amount.length ? [@" · $" stringByAppendingString:amount] : @""];
        message = [NSString stringWithFormat:@"Activated automatically · %@", [details componentsJoinedByString:@" · "]];
        state = @"activated";
    } else if ([kind isEqualToString:@"test"]) {
        title = [NSString stringWithFormat:@"TEST · %@ purchase", product];
        message = [NSString stringWithFormat:@"Test device %@ activated automatically. Tap to open it in NS Admin.", NAHMasked(device)];
        state = @"activated";
    } else if ([kind isEqualToString:@"revoked"]) {
        title = [NSString stringWithFormat:@"%@ license revoked", product];
        message = [NSString stringWithFormat:@"%@ %@", NAHMasked(device), note];
        state = @"revoked";
    } else {
        title = [NSString stringWithFormat:@"%@ payment needs review", product];
        message = [NSString stringWithFormat:@"%@%@", note, device.length ? [@" · " stringByAppendingString:NAHMasked(device)] : @""];
        state = @"pending";
    }

    NSURL *url = nil;
    if (device.length) {
        NSString *text = [NSString stringWithFormat:@"nextsolutionlicense://request?product=%@&device=%@&package=%@&payment=%@&model=%@&ios=%@&state=%@&event=%@&note=%@%@",
                          NAHQuery(product), NAHQuery(device), NAHQuery([event[@"package"] description]), NAHQuery([event[@"payment"] description]),
                          NAHQuery(model), NAHQuery(ios), state, NAHQuery([event[@"id"] description]), NAHQuery(note), test ? @"&test=1" : @""];
        url = [NSURL URLWithString:text];
    }
    NAHNotify(title, message, url);
}

static BOOL NAHFetching = NO;
static NSUInteger NAHFailures = 0;

static void NAHHandleFeed(NSArray *events) {
    NSMutableArray<NSString *> *seen = [NSMutableArray arrayWithArray:([NAHCopy(@"seen") isKindOfClass:NSArray.class] ? NAHCopy(@"seen") : @[])];
    BOOL initialized = [NAHCopy(@"initialized") boolValue];
    NSMutableArray<NSDictionary *> *fresh = [NSMutableArray array];
    for (NSDictionary *event in events) {
        if (![event isKindOfClass:NSDictionary.class]) continue;
        NSString *identifier = [event[@"id"] description];
        if (!identifier.length || [seen containsObject:identifier]) continue;
        [seen addObject:identifier];
        [fresh addObject:event];
    }
    if (seen.count > 300) [seen removeObjectsInRange:NSMakeRange(0, seen.count - 300)];
    NAHSet(@"seen", seen);
    if (!initialized) {
        // First run: older events are history, not news.
        NAHSet(@"initialized", @YES);
        NAHLog(@"first run: %lu existing event(s) marked as seen", (unsigned long)fresh.count);
        NAHNotify(@"NS Admin alerts are on", @"You'll get a notification here for every new license purchase, refund or test purchase.",
                  [NSURL URLWithString:@"nextsolutionlicense://"]);
        return;
    }
    // Feed lists newest first; announce oldest first, at most 5 at once.
    NSArray *ordered = fresh.reverseObjectEnumerator.allObjects;
    for (NSUInteger i = 0; i < ordered.count && i < 5; i++) NAHAnnounce(ordered[i]);
    if (ordered.count > 5) NAHNotify(@"More license events", [NSString stringWithFormat:@"%lu more — open NS Admin.", (unsigned long)(ordered.count - 5)], [NSURL URLWithString:@"nextsolutionlicense://"]);
}

static NSUInteger NAHPolls = 0;

static void NAHPoll(NSString *reason) {
    if (NAHFetching) { NAHLog(@"poll (%@) skipped: previous check still running", reason); return; }
    NAHFetching = YES;
    NAHPolls += 1;
    BOOL verbose = NAHPolls <= 20 || NAHPolls % 30 == 0 || ![reason isEqualToString:@"timer"];
    if (verbose) NAHLog(@"poll #%lu (%@) starting", (unsigned long)NAHPolls, reason);
    NSString *text = [NSString stringWithFormat:@"%@?t=%.0f", NAHFeedURL, NSDate.date.timeIntervalSince1970];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:text]
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20];
    [request setValue:@"NSAdminHelper/" NAH_VERSION forHTTPHeaderField:@"User-Agent"];
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration]; });
    NSUInteger pollNumber = NAHPolls;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (NAHFetching && NAHPolls == pollNumber) { NAHFetching = NO; NAHLog(@"poll #%lu never returned; unblocking", (unsigned long)pollNumber); }
    });
    [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        id json = (data.length && status == 200) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            NAHFetching = NO;
            if (verbose) NAHLog(@"poll #%lu finished: HTTP %ld, %lu bytes%@", (unsigned long)NAHPolls, (long)status, (unsigned long)data.length,
                                error ? [@", error " stringByAppendingString:error.localizedDescription] : @"");
            NSArray *events = [json isKindOfClass:NSDictionary.class] ? json[@"events"] : nil;
            if (![events isKindOfClass:NSArray.class]) {
                NAHFailures += 1;
                if (NAHFailures == 1 || NAHFailures % 30 == 0) NAHLog(@"feed check failed (%@, HTTP %ld): %@", reason, (long)status, error.localizedDescription ?: @"no events list");
                return;
            }
            if (NAHFailures) NAHLog(@"feed reachable again after %lu failure(s)", (unsigned long)NAHFailures);
            NAHFailures = 0;
            NAHHandleFeed(events);
        });
    }] resume];
}

#pragma mark - Schedule

static dispatch_source_t NAHTimer;
static CFAbsoluteTime NAHFastUntil = 0;

static BOOL NAHTimerFast = NO;

static void NAHScheduleNext(void) {
    BOOL fast = CFAbsoluteTimeGetCurrent() < NAHFastUntil;
    if (fast == NAHTimerFast) return;
    NAHTimerFast = fast;
    uint64_t interval = (uint64_t)(fast ? 15 : 60) * NSEC_PER_SEC;
    dispatch_source_set_timer(NAHTimer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)interval), interval, 5 * NSEC_PER_SEC);
}

static void NAHCheckNowReceived(__unused CFNotificationCenterRef center, __unused void *observer, __unused CFStringRef name,
                                __unused const void *object, __unused CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NAHFastUntil = CFAbsoluteTimeGetCurrent() + 180;   // NS Admin just sent a test purchase: check every 15 s for 3 minutes
        NAHLog(@"check-now from NS Admin");
        NAHTimerFast = NO;
        NAHScheduleNext();
        NAHPoll(@"check-now");
    });
}

static void NAHTestAlertReceived(__unused CFNotificationCenterRef center, __unused void *observer, __unused CFStringRef name,
                                 __unused const void *object, __unused CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NAHNotify(@"TEST · NS Admin Helper", @"This alert came from NS Admin Helper inside SpringBoard.", [NSURL URLWithString:@"nextsolutionlicense://"]);
    });
}

#pragma mark - Init

static void NAHHookServer(void) {
    Class server = NSClassFromString(@"BBServer");
    if (!server) {
        dlopen("/System/Library/PrivateFrameworks/BulletinBoard.framework/BulletinBoard", RTLD_LAZY);
        server = NSClassFromString(@"BBServer");
    }
    if (!server) { NAHLog(@"BBServer class not found"); return; }
    NAHOrigInits = [NSMutableDictionary dictionary];
    unsigned int count = 0;
    Method *methods = class_copyMethodList(server, &count);
    for (unsigned int i = 0; i < count; i++) {
        SEL selector = method_getName(methods[i]);
        NSString *name = NSStringFromSelector(selector);
        if (![name hasPrefix:@"initWithQueue"] || method_getNumberOfArguments(methods[i]) > 14) continue;
        IMP original = NULL;
        MSHookMessageEx(server, selector, (IMP)NAHHookedInit, &original);
        if (original) NAHOrigInits[name] = [NSValue valueWithPointer:(const void *)original];
    }
    free(methods);
    SEL publish = NSSelectorFromString(@"publishBulletin:destinations:");
    if (class_getInstanceMethod(server, publish)) MSHookMessageEx(server, publish, (IMP)NAHHookedPublish, (IMP *)&NAHOrigPublish);
    NAHLog(@"hooked %lu BBServer initializer(s): %@; publish=%d", (unsigned long)NAHOrigInits.count,
           [NAHOrigInits.allKeys componentsJoinedByString:@", "], NAHOrigPublish != NULL);
}

__attribute__((constructor)) static void NAHInit(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        NAHLog(@"starting in SpringBoard pid=%d", getpid());
        NAHHookServer();

        CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(darwin, NULL, NAHCheckNowReceived, NAHCheckNow, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(darwin, NULL, NAHTestAlertReceived, NAHTestAlert, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);

        NAHTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(NAHTimer, ^{
            NAHPoll(@"timer");
            NAHScheduleNext();
        });
        dispatch_source_set_timer(NAHTimer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(25 * NSEC_PER_SEC)), 60 * NSEC_PER_SEC, 5 * NSEC_PER_SEC);
        dispatch_resume(NAHTimer);

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NAHLog(@"bulletin server %@, queue %@, NS Admin %@", NAHServer ? @"captured" : @"NOT captured yet",
                   NAHServerQueue() ? @"found" : @"missing", NAHAppInstalled(NAHAdminBundle) ? @"installed" : @"not installed");
            NAHPoll(@"startup");
        });
    }
}
