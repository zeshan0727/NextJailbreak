// SpringBoard side of NextWatch Link: hands new notifications to nwlinkd and rings when asked.
// All Bluetooth work happens in nwlinkd, not here.
#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>
#import <notify.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <roothide.h>
#import <sys/socket.h>
#import <sys/un.h>

static dispatch_queue_t NWLQueue(void) {
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.nextsolution.nwlink.out", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); });
    return q;
}

static BOOL NWLWrite(NSDictionary *message) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:message options:0 error:NULL];
    const char *path = jbroot(@"/var/mobile/Library/NWLink/s").fileSystemRepresentation;
    struct sockaddr_un address = { .sun_family = AF_UNIX };
    if (!data.length || !path || strlen(path) >= sizeof(address.sun_path)) return NO;
    strlcpy(address.sun_path, path, sizeof(address.sun_path));
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return NO;
    int on = 1; struct timeval wait = { .tv_sec = 1 };
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof(on));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &wait, sizeof(wait));
    BOOL ok = connect(fd, (struct sockaddr *)&address, sizeof(address)) == 0;
    size_t sent = 0;
    while (ok && sent < data.length) {
        ssize_t n = write(fd, (const char *)data.bytes + sent, data.length - sent);
        if (n <= 0) ok = NO; else sent += (size_t)n;
    }
    close(fd);
    return ok;
}

static id NWLGet(id object, NSString *key) {
    if (!object) return nil;
    @try { return [object valueForKey:key]; } @catch (__unused NSException *e) { return nil; }
}

static NSString *NWLText(id object, NSString *key) {
    id value = NWLGet(object, key);
    if ([value isKindOfClass:NSAttributedString.class]) value = [value string];
    if (![value isKindOfClass:NSString.class]) return @"";
    value = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [value length] > 1000 ? [value substringWithRange:[value rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, 1000)]] : value;
}

static NSString *NWLAppName(NSString *bundle) {
    static NSMutableDictionary *names; // main thread only
    if (!names) names = [NSMutableDictionary new];
    if (names[bundle]) return names[bundle];
    NSString *name = nil;
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    SEL make = NSSelectorFromString(@"applicationProxyForIdentifier:");
    if ([proxyClass respondsToSelector:make]) {
        name = NWLText(((id (*)(id, SEL, id))objc_msgSend)(proxyClass, make, bundle), @"localizedName");
    }
    return names[bundle] = name.length ? name : bundle;
}

static void NWLObserve(id request) {
    @try {
        NSString *bundle = NWLText(request, @"sectionIdentifier");
        id content = NWLGet(request, @"content");
        if (!bundle.length || !content) return;

        // SpringBoard posts old notifications again after a respring or an unlock.
        NSDate *when = NWLGet(request, @"timestamp");
        if (![when isKindOfClass:NSDate.class]) when = NSDate.date;
        if (when.timeIntervalSinceNow < -60) return;

        NSString *title = NWLText(content, @"title"), *subtitle = NWLText(content, @"subtitle"), *body = NWLText(content, @"message");
        if (subtitle.length) body = body.length ? [NSString stringWithFormat:@"%@\n%@", subtitle, body] : subtitle;
        if (!title.length && !body.length) return;

        static NSMutableArray *recent; // main thread only
        if (!recent) recent = [NSMutableArray new];
        NSString *mark = [NSString stringWithFormat:@"%@|%@|%@|%@", bundle, NWLText(request, @"notificationIdentifier"), title, body];
        if ([recent containsObject:mark]) return;
        [recent addObject:mark];
        if (recent.count > 30) [recent removeObjectAtIndex:0];

        NSDictionary *message = @{ @"type": @"alert", @"app": NWLAppName(bundle), @"title": title, @"body": body, @"time": @(when.timeIntervalSince1970) };
        dispatch_async(NWLQueue(), ^{ NWLWrite(message); });
    } @catch (NSException *e) {
        NSLog(@"[NextWatchLink] skipped a notification: %@", e.name);
    }
}

static void NWLObserveOnMain(id request) {
    if (!request) return;
    if (NSThread.isMainThread) NWLObserve(request);
    else dispatch_async(dispatch_get_main_queue(), ^{ NWLObserve(request); });
}

static void NWLRing(int left) {
    AudioServicesPlayAlertSound(1005);
    AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
    if (left > 1) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ NWLRing(left - 1); });
}

static void NWLHello(int tries) {
    dispatch_async(NWLQueue(), ^{
        if (NWLWrite(@{ @"type": @"hello" }) || tries <= 0) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ NWLHello(tries - 1); });
    });
}

%group Accepted
%hook NCNotificationDispatcher
- (void)_didPostNotificationRequest:(id)request { %orig; NWLObserveOnMain(request); }
%end
%end

%group Posted
%hook NCNotificationDispatcher
- (void)postNotificationWithRequest:(id)request { %orig; NWLObserveOnMain(request); }
%end
%end

static BOOL NWLTakesOneObject(Class c, SEL s) {
    Method m = c ? class_getInstanceMethod(c, s) : NULL;
    if (!m || method_getNumberOfArguments(m) != 3) return NO;
    char type[8] = {0};
    method_getArgumentType(m, 2, type, sizeof(type));
    return type[0] == '@';
}

%ctor {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        Class dispatcher = NSClassFromString(@"NCNotificationDispatcher");
        if (NWLTakesOneObject(dispatcher, @selector(_didPostNotificationRequest:))) { %init(Accepted); }
        else if (NWLTakesOneObject(dispatcher, @selector(postNotificationWithRequest:))) { %init(Posted); }
        else { NSLog(@"[NextWatchLink] no notification hook on this iOS version"); return; }
        static int token;
        notify_register_dispatch("com.nextsolution.nextwatchlink.ring", &token, dispatch_get_main_queue(), ^(__unused int t) { NWLRing(4); });
        NWLHello(12);
    }
}
