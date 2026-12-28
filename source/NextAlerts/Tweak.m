// Next Alerts for SpringBoard.
//
// Rules that keep it safe next to NextLock:
//  * Only the notification list is touched. The clock, date, status bar, bottom buttons and bars belong to
//    Apple and NextLock: none of their classes is hooked, masked or measured here.
//  * iOS keeps its own list. Its cells only get an empty layer mask while our design is up, so switching
//    off, or any problem, brings Apple's notifications straight back.
//  * Next Charge's card is only given a place: its own position rule is swapped for ours and handed back after.
//  * Nothing runs by itself. Work happens when a notification, the lock state or a setting changes.
#import "NAL.h"
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <notify.h>
#import <objc/message.h>
#import <objc/runtime.h>

extern void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result);

static NALConfig *gConfig;
static BOOL gUp;                                          // our design is replacing Apple's list right now
static __weak UIViewController *gList, *gHome;           // Apple's list, and the controller that holds it
static NALStage *gStage;
static NSHashTable<UIView *> *gCells, *gPlayers;
static NSMutableDictionary<NSString *, NSArray *> *gApps; // app name, icon, colour
static NSMutableSet<NSString *> *gCleared, *gSeen, *gKnown;
static BOOL gApple;                                       // Apple's own list is in front for a moment (full view, reply)
static BOOL gLocked, gOurs, gScreenOn = YES, gStandby, gResting;

#pragma mark - Log

static NSString *NALFolder(void) { return @"/var/mobile/Library/NextAlerts"; }
static void NALLog(NSString *format, ...) {
    va_list a; va_start(a, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:a];
    va_end(a);
    NSLog(@"[NextAlerts] %@", line);
    static dispatch_queue_t queue; static NSMutableString *all; static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.nextsolution.nextalerts.log", DISPATCH_QUEUE_SERIAL); all = [NSMutableString string]; });
    NSDate *now = NSDate.date;
    dispatch_async(queue, ^{
        static NSDateFormatter *f; static BOOL waiting;
        if (!f) { f = [NSDateFormatter new]; f.dateFormat = @"HH:mm:ss"; }
        [all appendFormat:@"%@ %@\n", [f stringFromDate:now], line];
        if (all.length > 40000) [all deleteCharactersInRange:NSMakeRange(0, 15000)];
        if (waiting) return;
        waiting = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), queue, ^{
            waiting = NO;
            [NSFileManager.defaultManager createDirectoryAtPath:NALFolder() withIntermediateDirectories:YES attributes:nil error:nil];
            [all writeToFile:[NALFolder() stringByAppendingPathComponent:@"log.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        });
    });
}

#pragma mark - Helpers

static id NALGet(id object, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (!object || ![object respondsToSelector:sel]) return nil;
    const char *type = [object methodSignatureForSelector:sel].methodReturnType;
    return type && type[0] == '@' ? ((id (*)(id, SEL))objc_msgSend)(object, sel) : nil;
}
static NSString *NALText(id object, NSString *name) { id v = NALGet(object, name); return [v isKindOfClass:NSString.class] && [v length] ? v : nil; }
static NSInteger NALInt(id object, NSString *name, NSInteger fallback) {
    SEL sel = NSSelectorFromString(name);
    if (![object respondsToSelector:sel]) return fallback;
    const char t = [object methodSignatureForSelector:sel].methodReturnType[0];
    if (t == 'B' || t == 'c') return ((BOOL (*)(id, SEL))objc_msgSend)(object, sel);
    if (t == 'Q' || t == 'q') return ((NSInteger (*)(id, SEL))objc_msgSend)(object, sel);
    return fallback;
}
static BOOL NALHook(Class cls, SEL sel, IMP imp, IMP *original) {
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m) return NO;
    class_addMethod(cls, sel, method_getImplementation(m), method_getTypeEncoding(m));   // only when inherited
    MSHookMessageEx(cls, sel, imp, original);
    return YES;
}
static void NALMask(UIView *view, BOOL hide) {
    static char maskKey, oldKey, touchKey;
    CALayer *mask = objc_getAssociatedObject(view, &maskKey);
    if (hide) {
        if (!mask) { mask = [CALayer layer]; mask.name = @"NextAlerts"; objc_setAssociatedObject(view, &maskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        if (view.layer.mask == mask) return;
        objc_setAssociatedObject(view, &oldKey, view.layer.mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.layer.mask = mask;
        if (view.userInteractionEnabled) { view.userInteractionEnabled = NO; objc_setAssociatedObject(view, &touchKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    } else if (mask) {
        if (view.layer.mask == mask) view.layer.mask = objc_getAssociatedObject(view, &oldKey);
        objc_setAssociatedObject(view, &oldKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (objc_getAssociatedObject(view, &touchKey)) { view.userInteractionEnabled = YES; objc_setAssociatedObject(view, &touchKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    }
}

#pragma mark - Lock state

// The same thing iOS goes by for its own previews: is the phone unlocked, also while still on the Lock Screen.
static BOOL NALUnlocked(void) {
#ifdef NAL_SIM
    return !gLocked;
#endif
    static int (*state)(CFDictionaryRef); static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *h = dlopen("/System/Library/PrivateFrameworks/MobileKeyBag.framework/MobileKeyBag", RTLD_LAZY);
        if (h) state = (int (*)(CFDictionaryRef))dlsym(h, "MKBGetDeviceLockState");
        if (!state) NALLog(@"no lock state from iOS: text stays hidden while locked");
    });
    if (!state) return !gLocked;
    int s = state(NULL);
    return s == 0 || s == 3;                              // unlocked, or no passcode set
}
static BOOL NALShown(void) { return gConfig.content == 1 ? YES : gConfig.content == 2 ? NO : NALUnlocked(); }

#pragma mark - Notifications

static UIImage *NALAppIcon(NSString *section) {
    SEL sel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if (!section || ![UIImage respondsToSelector:sel]) return nil;
    return ((UIImage *(*)(id, SEL, id, int, double))objc_msgSend)(UIImage.class, sel, section, 2, UIScreen.mainScreen.scale);
}
static NSArray *NALApp(NSString *section, id content) {
    NSArray *known = section ? gApps[section] : nil;
    if (known) return known;
    id controller = NALGet(NSClassFromString(@"SBApplicationController"), @"sharedInstance"), app = nil;
    SEL with = NSSelectorFromString(@"applicationWithBundleIdentifier:");
    if (section && [controller respondsToSelector:with]) app = ((id (*)(id, SEL, id))objc_msgSend)(controller, with, section);
    NSString *name = NALText(app, @"displayName") ?: NALText(content, @"defaultHeader") ?: NALText(content, @"header") ?: @"Notification";
    UIImage *icon = app ? NALAppIcon(section) : nil;
    if (!icon) { id small = NALGet(content, @"icon"); if ([small isKindOfClass:UIImage.class]) icon = small; }
    if (!icon && section) icon = NALAppIcon(section);
    UIColor *color = NALColorOfIcon(icon);
    NSArray *made = @[name, icon ?: (id)NSNull.null, color];
    if (section && icon) gApps[section] = made;
    return made;
}
static void NALAdd(NSMutableDictionary *out, id list, BOOL *answered) {
    if (!list) return;
    id all = NALGet(list, @"allNotificationRequests");
    if ([all isKindOfClass:NSSet.class]) all = [all allObjects];
    if ([all isKindOfClass:NSArray.class]) {
        *answered = YES;
        for (id r in all) { NSString *i = NALText(r, @"notificationIdentifier"); if (i) out[[NSString stringWithFormat:@"%@|%@", NALText(r, @"sectionIdentifier") ?: @"", i]] = r; }
        return;
    }
    id groups = NALGet(list, @"notificationGroups");
    if (![groups isKindOfClass:NSArray.class]) return;
    *answered = YES;
    for (id g in groups) {
        id rows = NALGet(g, @"orderedRequests") ?: NALGet(g, @"allNotificationRequests");
        if ([rows isKindOfClass:NSArray.class]) for (id r in rows) { NSString *i = NALText(r, @"notificationIdentifier"); if (i) out[[NSString stringWithFormat:@"%@|%@", NALText(r, @"sectionIdentifier") ?: @"", i]] = r; }
    }
}
// nil: Apple's list can't be read, so it must stay visible.
static NSDictionary *NALRequests(void) {
    id master = NALGet(gList, @"masterList");
    if (!master) return nil;
    NSMutableDictionary *out = [NSMutableDictionary dictionary]; BOOL answered = NO;
    id sections = NALGet(master, @"notificationSections");
    if ([sections isKindOfClass:NSArray.class]) for (id s in [sections copy]) NALAdd(out, s, &answered);
    for (NSString *name in @[@"incomingSectionList", @"prominentIncomingSectionList", @"historySectionList", @"missedSectionList", @"currentDigestSectionList"]) NALAdd(out, NALGet(master, name), &answered);
    return answered ? out : nil;
}
// An app that is switched off for the Lock Screen in iOS Settings stays off here too.
static BOOL NALForLockScreen(id request) {
    id places = NALGet(request, @"requestDestinations");
    if (![places isKindOfClass:NSSet.class] || ![places count]) return YES;
    static BOOL told; if (!told) { told = YES; NALLog(@"places: %@", [[places allObjects] componentsJoinedByString:@", "]); }
    BOOL center = NO;
    for (id p in places) {
        if (![p isKindOfClass:NSString.class]) return YES;
        if ([p containsString:@"LockScreen"] || [p containsString:@"CoverSheet"]) return YES;
        if ([p containsString:@"NotificationCenter"]) center = YES;
    }
    return !center;
}
// The buttons the app itself put on the notification (Reply, Mark as Read, Snooze, Stop and so on).
static NSArray<NALAct *> *NALActs(id request) {
    Class cls = NSClassFromString(@"NCNotificationAction");
    if (!cls) return @[];
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *key in @[@"defaultEnvironmentActions", @"minimalEnvironmentActions", @"supplementaryActions"]) {
        id root = NALGet(request, key);
        NSArray *lists = [root isKindOfClass:NSDictionary.class] ? [root allValues] : root ? @[root] : @[];
        for (id list in lists) if ([list isKindOfClass:NSArray.class]) for (id a in list) if ([a isKindOfClass:cls]) [found addObject:a];
    }
    NSMutableArray<NALAct *> *out = [NSMutableArray array]; NSMutableSet *names = [NSMutableSet set];
    for (id a in found) {
        NSString *title = NALText(a, @"title"), *name = NALText(a, @"identifier") ?: title;
        NSInteger kind = NALInt(a, @"behavior", 0);
        if (!title || [names containsObject:name] || kind < 0 || kind > 1) continue;
        [names addObject:name];
        NALAct *act = [NALAct title:title does:NALDoRun]; act.name = name; act.typed = kind == 1; act.action = a;
        [out addObject:act];
        if (out.count == 8) break;
    }
    return out;
}
static BOOL NALIsClock(id request) {
    for (NSString *key in @[@"topLevelSectionIdentifier", @"sectionIdentifier", @"parentSectionIdentifier"]) if ([NALText(request, key).lowercaseString hasPrefix:@"com.apple.mobiletimer"]) return YES;
    NSString *category = NALText(request, @"categoryIdentifier");
    return [category hasPrefix:@"MTAlarm"] || [category hasPrefix:@"MTWakeUpAlarm"] || [category hasPrefix:@"MTTimer"];
}
#pragma mark - Show Previews

// 1 always, 2 when unlocked, 3 never, 0 whatever is set for all apps. "Never" counts for us too, also while unlocked.
static NSInteger gPreviews; static BOOL gPreviewsNew;
static void NALSoon(void);
static id NALGateway(void) {
    static id gateway;
    if (!gateway) { Class c = NSClassFromString(@"BBSettingsGateway"); SEL s = NSSelectorFromString(@"initWithQueue:"); if ([c instancesRespondToSelector:s]) gateway = ((id (*)(id, SEL, id))objc_msgSend)([c alloc], s, dispatch_get_main_queue()); }
    return gateway;
}
static BOOL NALNeverShows(id request) {
    NSInteger own = NALInt(NALGet(request, @"bulletin"), @"contentPreviewSetting", 0);
    return own == 3 || (own == 0 && gPreviews == 3);
}
static void NALAskPreviews(void) {
    static CFTimeInterval last; if (last && CACurrentMediaTime() - last < 60) return;
    last = CACurrentMediaTime(); id g = NALGateway(); SEL s = NSSelectorFromString(@"getEffectiveGlobalContentPreviewsSettingWithCompletion:");
    if (![g respondsToSelector:s]) return;
    @try { ((void (*)(id, SEL, id))objc_msgSend)(g, s, ^(NSInteger now) { dispatch_async(dispatch_get_main_queue(), ^{ if (now == gPreviews || now < 0 || now > 3) return; gPreviews = now; gPreviewsNew = YES; NALLog(@"Show Previews for all apps: %ld", (long)now); NALSoon(); }); }); }
    @catch (NSException *e) { NALLog(@"previews: %@", e.reason); }
}

#pragma mark - Next Summary

// Next Summary writes its text onto Apple's own cells, which are hidden behind our design. It is read from there:
// no second request to the AI, and its own settings (apps, key, model) stay in charge.
static NSMutableDictionary<NSString *, NSArray *> *gSummaries;   // key -> message, summary
static NSUInteger gSummaryLooks;
static UIViewController *NALCellFor(NSString *identifier);
static BOOL NALLoaded(const char *file) { for (uint32_t i = 0; i < _dyld_image_count(); i++) { const char *n = _dyld_get_image_name(i); if (n && strstr(n, file)) return YES; } return NO; }
static BOOL NALHasSummary(void) {
#ifdef NAL_SIM
    return YES;
#endif
    static int has = -1; if (has < 0) { has = NALLoaded("/NextSummary.dylib"); if (has) NALLog(@"Next Summary found"); } return has;
}
static NSString *NALSummary(id request, NSString *key, NSString *body) {
    NSArray *known = gSummaries[key];
    if ([known[0] isEqualToString:body]) return known[1];
    id view = NALGet(NALCellFor(NALText(request, @"notificationIdentifier")), @"viewForPreview");
    NSString *text = NALText(NALGet(NALGet(view, @"notificationContentView"), @"secondaryTextElement"), @"text");
    NSRange mark = text ? [text rangeOfString:@"↪ AI · "] : NSMakeRange(NSNotFound, 0);
    if (mark.location == NSNotFound) return nil;
    NSString *summary = [text substringFromIndex:NSMaxRange(mark)];
    if (!gSummaries || gSummaries.count > 200) gSummaries = [NSMutableDictionary dictionary];
    gSummaries[key] = @[body, summary];
    return summary;
}
// The AI answers a few seconds after a message arrives: look a handful of times, then stop.
static void NALLookForSummaries(void) {
    static BOOL looking;
    if (looking || !gSummaryLooks) return;
    looking = YES; gSummaryLooks--;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ looking = NO; if (gScreenOn && gUp) NALSoon(); NALLookForSummaries(); });
}

static NSArray<NALItem *> *NALItems(NSDictionary *requests) {
    static NSMutableDictionary<NSString *, NALItem *> *kept; static NSString *names;   // what has been read once stays read
    NSString *day = NALClock([NSDate dateWithTimeIntervalSinceNow:-86400]);
    if (!kept || gPreviewsNew || ![names isEqualToString:day]) { gPreviewsNew = NO; kept = [NSMutableDictionary dictionary]; names = day; }
    for (NSString *k in kept.allKeys) if (!requests[k]) [kept removeObjectForKey:k];
    NSMutableArray *out = [NSMutableArray array];
    [gCleared intersectSet:[NSSet setWithArray:requests.allKeys]];
    static const double hours[] = {0, 1, 3, 12, 24};
    double limit = gConfig.age > 0 && gConfig.age < 5 ? hours[gConfig.age] * 3600 : 0;
    [requests enumerateKeysAndObjectsUsingBlock:^(NSString *key, id r, __unused BOOL *stop) {
        BOOL clock = NALIsClock(r);   // an alarm is never filtered out
        if (!clock && ([gCleared containsObject:key] || (gConfig.after == 1 && [gSeen containsObject:key]))) return;
        if (!clock && !NALForLockScreen(r)) return;
        id content = NALGet(r, @"content"), date = NALGet(r, @"timestamp") ?: NALGet(content, @"date");
        if (![date isKindOfClass:NSDate.class]) date = NSDate.date;
        if (!clock && limit > 0 && -[date timeIntervalSinceNow] > limit) return;
        NALItem *n = kept[key];
        if (n && n.request == r) {
            if (!n.summary && !clock && gConfig.summary && NALHasSummary()) n.summary = NALSummary(r, key, NALText(content, @"message") ?: @"");
            [out addObject:n];
            return;
        }
        n = [NALItem new]; kept[key] = n;
        n.key = key; n.request = r; n.date = date; n.section = NALText(r, @"topLevelSectionIdentifier") ?: NALText(r, @"sectionIdentifier") ?: @"";
        NSArray *app = NALApp(n.section, content);
        n.app = app[0]; n.icon = app[1] == NSNull.null ? nil : app[1]; n.color = app[2];
        n.title = NALText(content, @"title") ?: NALText(content, @"customHeader"); n.body = NALText(content, @"message") ?: NALText(content, @"subtitle"); n.hiddenLine = NALText(content, @"hiddenPreviewsBodyPlaceholder");
        n.messaging = NALInt(content, @"isMessagingType", 0) || NALInt(content, @"isCommunicationType", 0) || [n.section isEqualToString:@"com.apple.MobileSMS"];
        n.level = NALInt(r, @"interruptionLevel", 1);
        n.clock = clock; n.keep = NALInt(NALGet(r, @"options"), @"hideClearActionInList", 0) != 0; n.acts = NALActs(r);
        if (clock) {
            static NSString *last; NSString *all = [[n.acts valueForKey:@"name"] componentsJoinedByString:@", "], *now = [NSString stringWithFormat:@"clock: %@, buttons [%@], clearing %@", NALText(r, @"categoryIdentifier"), all, n.keep ? @"not allowed" : @"allowed"];
            if (![now isEqualToString:last]) { last = now; NALLog(@"%@", now); }
        }
        NSString *whole = NALText(content, @"message");
        if (!clock && NALNeverShows(r)) { n.title = n.app; n.body = n.hiddenLine.length ? n.hiddenLine : @"Notification"; whole = nil; }   // Show Previews: Never
        if (!clock && whole.length >= 20 && gConfig.summary && NALHasSummary()) {
            n.summary = NALSummary(r, key, whole);
            if (!n.summary && -[date timeIntervalSinceNow] < 120) { gSummaryLooks = 8; NALLookForSummaries(); }
        }
        [n readText];
        [out addObject:n];
    }];
    return out;
}

#pragma mark - Actions

static void NALRefresh(BOOL animated);
static void NALSoon(void);

static void NALLaunch(NSString *bundle) {
    id service = NALGet(NSClassFromString(@"FBSSystemService"), @"sharedService");
    SEL open = NSSelectorFromString(@"openApplication:options:withResult:");
    if (!bundle.length || ![service respondsToSelector:open]) { NALLog(@"open: not possible here"); return; }
    ((void (*)(id, SEL, id, id, id))objc_msgSend)(service, open, bundle, @{@"__PromptUnlockDevice": @YES, @"__UnlockDevice": @YES}, nil);
}
static void NALOpen(NALItem *n) {
    id action = NALGet(n.request, @"defaultAction");
    id target = NALGet(gList, @"delegate") ?: gHome;
    SEL sel = NSSelectorFromString(@"notificationStructuredListViewController:requestsExecuteAction:forNotificationRequest:requestAuthentication:withParameters:completion:");
    BOOL can = action && [target respondsToSelector:sel];
    NALLog(@"open %@: %@", n.section, can ? @"as iOS does" : @"the app itself");
    if (!can) { NALLaunch(n.section); return; }
    @try { ((void (*)(id, SEL, id, id, id, BOOL, id, id))objc_msgSend)(target, sel, gList, action, n.request, YES, @{}, ^(__unused BOOL done) {}); }
    @catch (NSException *e) { NALLog(@"open failed: %@", e.reason); NALLaunch(n.section); }
}
static void NALClear(NSArray<NALItem *> *items) {
    NSMutableSet *requests = [NSMutableSet set];
    for (NALItem *n in items) { if (n.clock || n.keep) continue; [gCleared addObject:n.key]; if (n.request) [requests addObject:n.request]; }
    if (!requests.count) return;
    id target = NALGet(gList, @"delegate") ?: gHome;
    SEL sel = NSSelectorFromString(@"notificationStructuredListViewController:requestsClearingNotificationRequests:");
    @try {
        if ([target respondsToSelector:sel]) { ((void (*)(id, SEL, id, id))objc_msgSend)(target, sel, gList, requests); NALLog(@"cleared %lu", (unsigned long)requests.count); return; }
        id dispatcher = NALGet(NALGet(UIApplication.sharedApplication, @"notificationDispatcher"), @"dispatcher");
        SEL other = NSSelectorFromString(@"destination:requestsClearingNotificationRequests:");
        if ([dispatcher respondsToSelector:other]) { ((void (*)(id, SEL, id, id))objc_msgSend)(dispatcher, other, nil, requests); NALLog(@"cleared %lu through the dispatcher", (unsigned long)requests.count); }
        else NALLog(@"clear: no way to tell iOS");
    } @catch (NSException *e) { NALLog(@"clear failed: %@", e.reason); }
}

static void NALRun(NALItem *n, NALAct *act) {
    id target = NALGet(gList, @"delegate") ?: gHome;
    SEL sel = NSSelectorFromString(@"notificationStructuredListViewController:requestsExecuteAction:forNotificationRequest:requestAuthentication:withParameters:completion:");
    if (!act.action || ![target respondsToSelector:sel]) { NALLog(@"%@: not possible here", act.name); return; }
    BOOL face = NALInt(act.action, @"requiresAuthentication", 0) != 0;
    NALLog(@"%@ %@%@", n.section, act.name, face ? @", asks for Face ID" : @"");
    @try { ((void (*)(id, SEL, id, id, id, BOOL, id, id))objc_msgSend)(target, sel, gList, act.action, n.request, face, @{}, ^(__unused BOOL done) {}); }
    @catch (NSException *e) { NALLog(@"%@ failed: %@", act.name, e.reason); }
}

#pragma mark - Apple's own full view

// Conversation, keyboard and every button, exactly as iOS shows them. Our design steps aside until it is closed.
static NSUInteger gAppleTurn;
static BOOL NALAppleOpen(void) { return NALInt(gHome, @"isPresentingNotificationInLongLook", 0) || NALInt(gList, @"isPresentingNotificationInLongLook", 0); }
static void NALAppleEnd(void) { if (!gApple) return; gApple = NO; gAppleTurn++; NALRefresh(NO); }
static void NALAppleWatch(NSUInteger turn, BOOL seen, double left) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (!gApple || turn != gAppleTurn) return;
        BOOL open = NALAppleOpen();
        if ((seen && !open) || (!open && left <= 0)) { NALAppleEnd(); return; }
        if (open && !seen) NALLog(@"full view is open");
        NALAppleWatch(turn, seen || open, left - 0.35);
    });
}
static UIViewController *NALCellFor(NSString *identifier) {
    for (UIView *cell in gCells.allObjects) {
        if (!cell.window || cell.hidden) continue;
        id c = NALGet(cell, @"contentViewController");
        if ([NALText(NALGet(c, @"notificationRequest"), @"notificationIdentifier") isEqualToString:identifier]) return c;
    }
    return nil;
}
static void NALPresent(NALItem *n, NSUInteger turn, int tries) {
    if (!gApple || turn != gAppleTurn) return;
    NSString *identifier = NALText(n.request, @"notificationIdentifier");
    UIViewController *cell = NALCellFor(identifier);
    SEL show = NSSelectorFromString(@"presentLongLookAnimated:trigger:completion:");
    @try {
        if ([cell respondsToSelector:show]) {   // what Apple's own View button does
            ((void (*)(id, SEL, BOOL, long long, id))objc_msgSend)(cell, show, YES, 1, nil);
            return;
        }
        if (tries > 0) {   // folded away in a stack or in the older ones: bring it out first
            SEL reveal = NSSelectorFromString(@"revealNotificationHistory:animated:"), expand = NSSelectorFromString(@"expandGroupForNotificationRequest:withCompletion:");
            if (tries == 2 && [gList respondsToSelector:expand]) ((void (*)(id, SEL, id, id))objc_msgSend)(gList, expand, n.request, ^{});
            if (tries == 1 && [gList respondsToSelector:reveal]) ((void (*)(id, SEL, BOOL, BOOL))objc_msgSend)(gList, reveal, YES, NO);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ NALPresent(n, turn, tries - 1); });
            return;
        }
    } @catch (NSException *e) { NALLog(@"full view failed: %@", e.reason); }
    NALLog(@"full view: that notification isn't on screen in Apple's list, so the list stays up for a moment");
}
static void NALAppleView(NALItem *n) {
    if (!n.request) return;
    void (^go)(void) = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            gApple = YES; NSUInteger turn = ++gAppleTurn;
            NALLog(@"view %@", n.section);
            NALRefresh(NO);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ NALPresent(n, turn, 2); });
            NALAppleWatch(turn, NO, 12);
        });
    };
    id target = NALGet(gList, @"delegate") ?: gHome;
    SEL ask = NSSelectorFromString(@"notificationStructuredListViewController:requestsAuthenticationAndPerformBlock:");
    if (NALUnlocked() || ![target respondsToSelector:ask]) { go(); return; }
    ((void (*)(id, SEL, id, id))objc_msgSend)(target, ask, gList, go);   // Face ID or passcode first
}

#pragma mark - Alarms

static void NALForget(NALItem *n) {   // an alarm that is off may leave the list
    if (!NALRequests()[n.key]) return;
    [gCleared addObject:n.key];
    id target = NALGet(gList, @"delegate") ?: gHome; SEL sel = NSSelectorFromString(@"notificationStructuredListViewController:requestsClearingNotificationRequests:");
    if ([target respondsToSelector:sel]) ((void (*)(id, SEL, id, id))objc_msgSend)(target, sel, gList, [NSSet setWithObject:n.request]);
}
// Asks iOS's alarm service which alarms are still ringing or snoozed. nil: it can't be asked.
static void NALActiveAlarms(void (^done)(id manager, NSArray *active)) {
    static dispatch_queue_t queue; static id manager; static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.nextsolution.nextalerts.alarm", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(queue, ^{
        if (!manager) { dlopen("/System/Library/PrivateFrameworks/MobileTimer.framework/MobileTimer", RTLD_LAZY); manager = [NSClassFromString(@"MTAlarmManager") new]; }
        NSMutableArray *active = nil;
        @try {
            SEL all = NSSelectorFromString(@"alarmsSyncIncludingSleepAlarm:"); id list = nil;
            if ([manager respondsToSelector:all]) list = ((id (*)(id, SEL, BOOL))objc_msgSend)(manager, all, YES); else list = NALGet(manager, @"alarmsSync");
            if ([list isKindOfClass:NSArray.class]) { active = [NSMutableArray array]; for (id a in list) if (NALInt(a, @"isFiring", 0) || NALInt(a, @"isSnoozed", 0)) [active addObject:a]; }
        } @catch (NSException *e) { NALLog(@"alarm service: %@", e.reason); }
        dispatch_async(dispatch_get_main_queue(), ^{ done(manager, active); });
    });
}
static NSArray *NALMine(NALItem *n, NSArray *active) {
    NSString *where = [NSString stringWithFormat:@"%@ %@ %@", n.key, NALText(n.request, @"threadIdentifier") ?: @"", [NALGet(n.request, @"bulletin") description] ?: @""].uppercaseString;
    NSMutableArray *mine = [NSMutableArray array];
    for (id a in active) { NSString *i = NALText(a, @"alarmIDString"); if (i && [where containsString:i.uppercaseString]) [mine addObject:a]; }
    return mine;
}
static void NALLater(double s, void (^b)(void)) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), b); }
// Runs the notification's own Stop, then checks with the alarm service that the alarm really is off.
// If that can't be confirmed, Apple's own notification is shown: never pretend an alarm is off.
static void NALStop(NALItem *n) {
    NALAct *stop = nil; for (NALAct *a in n.acts) if (a.stops && a.action) { stop = a; break; }
    if (stop) NALRun(n, stop);
    NALLater(stop ? 0.8 : 0, ^{ NALActiveAlarms(^(id manager, NSArray *active) {
        if (!active) { NALLog(@"stop: the alarm service can't be asked"); if (!stop) NALAppleView(n); return; }
        if (!active.count) { NALLog(@"stop: nothing is ringing or snoozed any more"); NALForget(n); NALRefresh(YES); return; }
        NSArray *mine = NALMine(n, active);
        if (!mine.count && !stop && active.count == 1) mine = active;   // only one alarm it can be
        SEL dismiss = NSSelectorFromString(@"dismissAlarmWithIdentifier:");
        if (!mine.count || ![manager respondsToSelector:dismiss]) {
            BOOL gone = NALRequests()[n.key] == nil;
            NALLog(@"stop: another alarm is on, this notification is %@", gone ? @"gone" : @"still here");
            if (!gone) NALAppleView(n);
            return;
        }
        for (id a in mine) ((id (*)(id, SEL, id))objc_msgSend)(manager, dismiss, NALText(a, @"alarmIDString"));
        NALLog(@"stop: still on, so the alarm service stops it");
        NALLater(1.2, ^{ NALActiveAlarms(^(__unused id m, NSArray *left) {
            NSSet *ids = [NSSet setWithArray:[mine valueForKey:@"alarmIDString"]]; BOOL on = left == nil;
            for (id a in left) if ([ids containsObject:NALText(a, @"alarmIDString") ?: @""]) on = YES;
            if (on) { NALLog(@"stop: not confirmed, showing Apple's own notification"); NALAppleView(n); return; }
            NALLog(@"stop: confirmed off"); NALForget(n); NALRefresh(YES);
        }); });
    }); });
}

#pragma mark - Turn off an app

// The same switch as Settings, Notifications, Allow Notifications. It is read back, so "off" means iOS says so.
static void NALTurnOff(NALItem *n, void (^done)(BOOL off)) {
    id g = NALGateway(); NSString *section = n.section; __block BOOL told = NO;
    void (^once)(BOOL) = ^(BOOL off) { dispatch_async(dispatch_get_main_queue(), ^{ if (told) return; told = YES; NALLog(@"turn off %@: %@", section, off ? @"off" : @"iOS did not do it"); done(off); }); };
    SEL get = NSSelectorFromString(@"getSectionInfoForSectionID:withCompletion:"), set = NSSelectorFromString(@"setSectionInfo:forSectionID:");
    if (!n.request || !section.length || ![g respondsToSelector:get] || ![g respondsToSelector:set]) { once(!n.request); return; }
    @try {
        ((void (*)(id, SEL, id, id))objc_msgSend)(g, get, section, ^(id info) {
            SEL allow = NSSelectorFromString(@"setAllowsNotifications:"); id mine = [info respondsToSelector:@selector(copyWithZone:)] ? [info copy] : info;
            if (![mine respondsToSelector:allow]) { once(NO); return; }
            ((void (*)(id, SEL, BOOL))objc_msgSend)(mine, allow, NO); ((void (*)(id, SEL, id, id))objc_msgSend)(g, set, mine, section);
            NALLater(0.5, ^{ ((void (*)(id, SEL, id, id))objc_msgSend)(g, get, section, ^(id now) { once(now && !NALInt(now, @"allowsNotifications", 1)); }); });
        });
    } @catch (NSException *e) { NALLog(@"turn off failed: %@", e.reason); once(NO); }
    NALLater(4, ^{ once(NO); });
}

#pragma mark - Our own full view

static NALFull *gFull;
static BOOL gAllowed;                                    // Face ID has let this one be read
static CGRect NALSourceOf(NALFull *f) {                  // where that notification stands in the list
    for (NALGroup *g in gStage.groups) for (NALItem *n in g.items) if ([n.key isEqualToString:f.item]) {
        for (UIView *v in gStage.subviews) if (!v.hidden && v.userInteractionEnabled && [NALKeyOf(v) isEqualToString:g.key]) return CGRectOffset(v.frame, gStage.frame.origin.x - f.frame.origin.x, gStage.frame.origin.y - f.frame.origin.y);
        return CGRectNull;
    }
    return CGRectNull;
}
static void NALFullEnd(BOOL animated) {
    NALFull *f = gFull; if (!f) return;
    gFull = nil; gAllowed = NO;
    [f closeTo:animated ? NALSourceOf(f) : CGRectNull animated:animated];
    NALRefresh(animated);
}
// Hands the typed text to the app, the way iOS's own reply line does.
static void NALSend(NALItem *n, NALAct *act, NSString *text, void (^done)(BOOL answered)) {
    id target = NALGet(gList, @"delegate") ?: gHome; __block BOOL told = NO;
    SEL sel = NSSelectorFromString(@"notificationStructuredListViewController:requestsExecuteAction:forNotificationRequest:requestAuthentication:withParameters:completion:");
    void (^once)(BOOL) = ^(BOOL answered) { dispatch_async(dispatch_get_main_queue(), ^{ if (told) return; told = YES; done(answered); }); };
    if (gConfig.sample) { once(YES); return; }
    if (!act.action || ![target respondsToSelector:sel]) { NALLog(@"reply: not possible here"); once(NO); return; }
    NSString *__unsafe_unretained *own = (NSString *__unsafe_unretained *)dlsym(RTLD_DEFAULT, "kBBResponseContextUserResponseInfoTypedTextKey");   // the name iOS's own reply line uses
    NSMutableDictionary *typed = [NSMutableDictionary dictionaryWithObject:text forKey:UIUserNotificationActionResponseTypedTextKey]; if (own && *own) typed[*own] = text;
    NALLog(@"reply through %@, %lu characters, iOS's key %@", n.section, (unsigned long)text.length, own ? @"found" : @"not there, the public one is used");
    @try { ((void (*)(id, SEL, id, id, id, BOOL, id, id))objc_msgSend)(target, sel, gList, act.action, n.request, NALInt(act.action, @"requiresAuthentication", 0) != 0, typed, ^(__unused BOOL ok) { NALLog(@"reply: iOS has taken it"); once(YES); }); }
    @catch (NSException *e) { NALLog(@"reply failed: %@", e.reason); once(NO); return; }
    NALLater(4, ^{ once(NO); });
}
static void NALFullDoes(NALDo what, NALGroup *g, NALAct *act, NSString *text) {
    NALItem *n = g.lead; NALFull *f = gFull;
    if (what != NALDoReply || text) [gStage tick];
    if (what == NALDoNothing) { NALFullEnd(YES); return; }
    if (what == NALDoView) { NALRefresh(YES); return; }                                     // another one was picked
    if (what == NALDoCopy) { UIPasteboard.generalPasteboard.string = n.code ?: @""; return; }
    if (what == NALDoReply && !text) { NALLog(@"no keyboard here, so iOS's own view takes the reply"); NALFullEnd(NO); NALAppleView(n); return; }
    if (what == NALDoReply) {
        NALSend(n, act, text, ^(BOOL answered) { if (answered) [f sent]; if (gFull == f) NALFullEnd(YES); });
        return;
    }
    if (what == NALDoOffNow) {
        NALTurnOff(n, ^(BOOL off) {
            if (!off) { if (gFull == f) [f offFailed]; return; }
            NSMutableArray *its = [NSMutableArray array]; for (NALItem *i in gStage.all) if ([i.section isEqualToString:n.section]) [its addObject:i];
            NALClear(its); if (gFull == f) NALFullEnd(YES); else NALRefresh(YES);
        });
        return;
    }
    if (what == NALDoRun && act) NALRun(n, act);
    if (what == NALDoStop) NALStop(n);
    if (what == NALDoClear) NALClear(g.items);
    NALFullEnd(what != NALDoOpen);
    if (what == NALDoOpen && n.request) NALOpen(n);
}
static void NALShowFull(NSString *item, NALDo mode, int tries) {
    BOOL reply = mode != NALDoView;                       // replying and turning off always need an unlocked iPhone
    UIView *home = gHome.viewIfLoaded; if (!home || !gUp || !gStage) return;
#ifndef NAL_SIM
    if (!NALUnlocked() && (reply || !NALShown())) {   // Face ID was turned down, or needs a moment
        if (tries > 0) NALLater(0.2, ^{ NALShowFull(item, mode, tries - 1); }); else NALLog(@"view: still locked");
        return;
    }
#endif
    gAllowed = YES; BOOL isNew = gFull == nil;
    if (isNew) { gFull = [[NALFull alloc] initWithFrame:gStage.frame]; gFull.does = ^(NALDo what, NALGroup *g, NALAct *act, NSString *text) { NALFullDoes(what, g, act, text); }; [home addSubview:gFull]; }
    gFull.item = item; gFull.key = nil;
    NALRefresh(YES);
    if (!gFull) return;
    if (isNew) [gFull openFrom:NALSourceOf(gFull)];
    NALLog(@"full view: %@", gFull.group.lead.section);
    if (mode == NALDoReply) [gFull type]; else if (mode == NALDoOff) [gFull askOff:YES];
}
static void NALView(NALItem *n, NALDo mode) {
    BOOL reply = mode != NALDoView;
    NSString *item = n.key; if (!item) return;
    id target = NALGet(gList, @"delegate") ?: gHome;
    SEL ask = NSSelectorFromString(@"notificationStructuredListViewController:requestsAuthenticationAndPerformBlock:");
    if (gConfig.sample || NALUnlocked() || (!reply && NALShown()) || ![target respondsToSelector:ask]) { NALShowFull(item, mode, 0); return; }
    ((void (*)(id, SEL, id, id))objc_msgSend)(target, ask, gList, ^{ dispatch_async(dispatch_get_main_queue(), ^{ NALShowFull(item, mode, 8); }); });   // Face ID or passcode first
}

@interface NALOwner : NSObject <NALStageDelegate> @end
@implementation NALOwner
- (void)stage:(NALStage *)stage does:(NALDo)what group:(NALGroup *)group {
    if (what == NALDoView || what == NALDoReply || what == NALDoOff) { NALView(group.lead, what); return; }
    if (what == NALDoStop) { NALStop(group.lead); return; }
    if (what == NALDoRun) { NALAct *act = stage.pressed; if (act.typed) NALView(group.lead, NALDoReply); else if (act) NALRun(group.lead, act); return; }
    if (what == NALDoCopy) { UIPasteboard.generalPasteboard.string = group.lead.code ?: @""; return; }
    if (what == NALDoOpen) { if (group.lead.request) NALOpen(group.lead); return; }
    if (what == NALDoClear) { NALClear(group.items); NALRefresh(YES); }
    if (what == NALDoClearAll) { NALClear(stage.all); NALRefresh(YES); }   // alarms are left out there
}
@end
static NALOwner *gOwner;

#pragma mark - Next Charge

// While the charger is connected, Next Charge keeps a card on the Lock Screen. It gets a section of its own.
static __weak UIView *gCharge;
static char kOurs, kTheirs, kCorner;
static BOOL NALCharging(void) { UIView *c = gCharge; return c.window && !c.hidden && c.bounds.size.height > 20; }
static void NALChargeFree(void) {
    UIView *card = gCharge; NSLayoutConstraint *ours = card ? objc_getAssociatedObject(card, &kOurs) : nil;
    if (!ours) return;
    ours.active = NO;
    if (card.superview) ((NSLayoutConstraint *)objc_getAssociatedObject(card, &kTheirs)).active = YES;
    card.layer.cornerRadius = [objc_getAssociatedObject(card, &kCorner) doubleValue];
    for (int i = 0; i < 3; i++) objc_setAssociatedObject(card, (const void *[]){&kOurs, &kTheirs, &kCorner}[i], nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void NALChargeDock(UIView *home, BOOL above, CGFloat y, BOOL animated) {
    UIView *card = gCharge, *v = card.superview;
    if (!v) return;
    CGFloat at = [v convertPoint:CGPointMake(0, y) fromView:home].y;
    NSLayoutConstraint *ours = objc_getAssociatedObject(card, &kOurs);
    if (ours && ours.firstAttribute != (above ? NSLayoutAttributeTop : NSLayoutAttributeBottom)) { NALChargeFree(); ours = nil; }
    if (!ours) {
        NSLayoutConstraint *theirs = nil;
        for (NSLayoutConstraint *c in v.constraints) if (c.firstItem == card && c.secondItem == v && c.firstAttribute == NSLayoutAttributeBottom) theirs = c;
        if (!theirs) { static BOOL told; if (!told) NALLog(@"Next Charge's card has no place of its own to swap"); told = YES; return; }
        ours = above ? [card.topAnchor constraintEqualToAnchor:v.topAnchor constant:at] : [card.bottomAnchor constraintEqualToAnchor:v.topAnchor constant:at];
        objc_setAssociatedObject(card, &kTheirs, theirs, OBJC_ASSOCIATION_RETAIN_NONATOMIC); objc_setAssociatedObject(card, &kOurs, ours, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(card, &kCorner, @(card.layer.cornerRadius), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        theirs.active = NO; ours.active = YES;
        NALLog(@"Next Charge docked %@ the notifications", above ? @"above" : @"below");
    } else if (fabs(ours.constant - at) < 0.5) return;
    ours.constant = at; card.layer.cornerRadius = MAX(14, MIN(34, gConfig.corner));
    if (animated) [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ [v layoutIfNeeded]; } completion:nil];
    else [UIView performWithoutAnimation:^{ [v layoutIfNeeded]; }];
}

#pragma mark - On screen

// Apple's player keeps its place: our design ends above it, or starts below it on iOS 15.
static CGRect NALArea(UIView *home, CGFloat *chargeAt) {
    CGSize s = home.bounds.size;
    CGFloat top = s.height * gConfig.top, bottom = s.height * gConfig.bottom, w = MIN(s.width, 460);
    for (UIView *p in gPlayers.allObjects) {
        if (!p.window || p.hidden || p.alpha < 0.05 || p.bounds.size.height < 20 || ![p isDescendantOfView:home]) continue;
        CGRect r = [p convertRect:p.bounds toView:home];
        if (CGRectGetMaxY(r) < top || CGRectGetMinY(r) > bottom) continue;
        if (CGRectGetMidY(r) < (top + bottom) / 2) top = MAX(top, CGRectGetMaxY(r) + 10); else bottom = MIN(bottom, CGRectGetMinY(r) - 10);
    }
    if (NALCharging()) {
        CGFloat h = gCharge.bounds.size.height, gap = MAX(10, gConfig.gap);
        if (gConfig.charge == 0) { if (chargeAt) *chargeAt = top; top += h + gap; }
        else if (gConfig.charge == 1) { if (chargeAt) *chargeAt = bottom; bottom -= h + gap; }
        else {   // left where you dragged it: use the larger side
            CGRect r = [gCharge convertRect:gCharge.bounds toView:home];
            if (CGRectGetMaxY(r) > top && CGRectGetMinY(r) < bottom) { if (CGRectGetMinY(r) - top > bottom - CGRectGetMaxY(r)) bottom = CGRectGetMinY(r) - gap; else top = CGRectGetMaxY(r) + gap; }
        }
    }
    return CGRectMake((s.width - w) / 2, top, w, MAX(0, bottom - top));
}
static void NALApplyMasks(BOOL hide) { for (UIView *cell in gCells.allObjects) NALMask(cell, hide); }
static BOOL gLeaving;                                    // the last bullets are still falling
static NSString *gDrawn;                                 // what our design shows right now
static void NALTakeDown(void) {
    gDrawn = nil; gLeaving = NO;
    if (gFull) { [gFull closeTo:CGRectNull animated:NO]; gFull = nil; gAllowed = NO; }
    NALApplyMasks(NO); NALChargeFree();
    if (!gStage) return;
    [gStage stop]; [gStage removeFromSuperview]; gStage = nil; [gKnown removeAllObjects];
}

static void NALRefresh(BOOL animated) {
    UIView *home = gHome.viewIfLoaded;
    BOOL want = gConfig.enabled && gOurs && !gStandby && !gResting && home.window && home.bounds.size.width > 100;
    NSDictionary *requests = want && !gConfig.sample ? NALRequests() : nil;
    if (!want || (!gConfig.sample && !requests)) {
        if (want) { static BOOL told; if (!told) NALLog(@"can't read Apple's list yet, so it stays"); told = YES; }
        if (gUp) NALLog(@"Apple's list is back");
        gUp = NO; NALTakeDown();
        return;
    }
    if (gApple) { gDrawn = nil; gLeaving = NO; NALApplyMasks(NO); [UIView animateWithDuration:0.18 animations:^{ gStage.alpha = 0; } completion:^(__unused BOOL done) { if (gApple) gStage.hidden = YES; }]; return; }
    if (!gUp) NALLog(@"up: %@ style, %@, %lu in the list", @[@"Tiles", @"Dayline", @"Sentence", @"Pebbles", @"Fan", @"Bullet"][gConfig.style], NALShown() ? @"text shown" : @"text hidden", (unsigned long)requests.count);
    gUp = YES;
    NALApplyMasks(YES);
    BOOL shown = NALShown();
    NSMutableArray<NALItem *> *items = [(gConfig.sample ? NALItem.samples : NALItems(requests)) mutableCopy];
    if (gConfig.sample) { NSSet *gone = [gCleared copy]; [items filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NALItem *n, __unused id b) { return ![gone containsObject:n.key]; }]]; }
    NSArray<NALGroup *> *groups = [NALGroup groupsFrom:items config:gConfig shown:shown];
    NSMutableArray<NALItem *> *all = [NSMutableArray array]; for (NALGroup *g in groups) [all addObjectsFromArray:g.items];
    if (groups.count > gConfig.maxShown) groups = [groups subarrayWithRange:NSMakeRange(0, gConfig.maxShown)];
    static NSInteger style = -1;
    if (gStage && style != gConfig.style) { [gStage stop]; [gStage removeFromSuperview]; gStage = nil; }
    if (!gStage) { gStage = [NALStage stageForStyle:gConfig.style]; gStage.delegate = gOwner; style = gConfig.style; animated = NO; gDrawn = nil; gLeaving = NO; }
    if (gStage.superview != home) [home addSubview:gStage];
    else if (!gFull && home.subviews.lastObject != gStage) [home bringSubviewToFront:gStage];
    CGFloat chargeAt = 0;
    CGRect area = NALArea(home, &chargeAt);
    if (NALCharging()) { if (gConfig.charge == 2) NALChargeFree(); else NALChargeDock(home, gConfig.charge == 0, chargeAt, animated && gScreenOn); }
    if (!CGRectEqualToRect(gStage.frame, area)) gStage.frame = area;
    NSMutableSet *fresh = [NSMutableSet set], *now = [NSMutableSet set];
    for (NALGroup *g in groups) { [now addObject:g.key]; if (![gKnown containsObject:g.key]) [fresh addObject:g.key]; }
    if (gStage.shown != shown) { [fresh removeAllObjects]; animated = NO; }   // the text appears or goes in place
    // Nothing new: leave a running animation alone. Drawing the same thing again is what made Clear stutter.
    NSMutableString *look = [NSMutableString stringWithFormat:@"%p %d %@ %p", gStage, shown, NSStringFromCGRect(area), gConfig];
    for (NALGroup *g in groups) [look appendFormat:@"|%@ %lu %p %lu", g.key, (unsigned long)g.items.count, g.lead, (unsigned long)g.lead.summary.length];
    [look appendFormat:@"|%lu", (unsigned long)all.count];
    if (gConfig.style == NALStyleDayline) [look appendFormat:@"|%ld", (long)(NSDate.date.timeIntervalSince1970 / 60)];
    if (gFull) {
        NALGroup *mine = nil; NSArray<NALGroup *> *open = [NALGroup groupsFrom:items config:gConfig shown:YES];
        for (NALGroup *g in open) for (NALItem *n in g.items) if ([n.key isEqualToString:gFull.item]) mine = g;
        if (!mine) for (NALGroup *g in open) if ([g.key isEqualToString:gFull.key]) mine = g;
        if (!mine || !gScreenOn || !gAllowed) { NALFull *f = gFull; gFull = nil; gAllowed = NO; [f closeTo:CGRectNull animated:gScreenOn]; }
        else {
            NSMutableArray *others = [open mutableCopy]; [others removeObject:mine]; if (others.count > 10) [others removeObjectsInRange:NSMakeRange(10, others.count - 10)];
            if (home.subviews.lastObject != gFull) [home bringSubviewToFront:gFull];
            if (!CGRectEqualToRect(gFull.frame, area)) gFull.frame = area;
            [gFull fill:mine others:others config:gConfig animated:animated];
        }
    }
    CGFloat light = gFull ? 0 : gScreenOn ? 1 : gConfig.aod == 1 ? 0 : 0.42;
    BOOL empty = groups.count == 0 || area.size.height < 110;
    BOOL gone = gStage.hidden || gLeaving;
    if ([look isEqualToString:gDrawn] && gone == empty) {
        if (fabs(gStage.alpha - light) > 0.01) [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ gStage.alpha = light; } completion:nil];
        return;
    }
    gDrawn = [look copy];
    gKnown = now;
    gStage.config = gConfig; gStage.shown = shown; gStage.groups = groups; gStage.all = all; gStage.fresh = fresh;
    if (fresh.count) gStage.picked = groups.firstObject.key;
    BOOL back = gone && !empty;
    if (!empty) { gLeaving = NO; gStage.hidden = NO; }
    else if (!gone && !groups.count && animated && gScreenOn && gConfig.style == NALStyleBullet) {
        gLeaving = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 850 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (gLeaving) { gLeaving = NO; gStage.hidden = YES; } });
    } else if (!gLeaving) gStage.hidden = YES;
    if (back) { gStage.alpha = 0; }
    if (fabs(gStage.alpha - light) > 0.01) [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ gStage.alpha = light; } completion:nil];
    [gStage update:animated && gScreenOn];
}
static void NALSoon(void) {
    static BOOL waiting;
    if (waiting) return;
    waiting = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ waiting = NO; NALRefresh(YES); });
}

#pragma mark - Hooks

static void NALWatchList(NSString *name) {
    Class cls = NSClassFromString(@"NCNotificationStructuredListViewController");
    SEL sel = NSSelectorFromString(name);
    IMP *original = calloc(1, sizeof(IMP));
    // Returned as a whole register, so it fits both the void and the BOOL versions of these methods.
    if (!NALHook(cls, sel, imp_implementationWithBlock(^uintptr_t(UIViewController *list, id request) {
        uintptr_t r = *original ? ((uintptr_t (*)(id, SEL, id))*original)(list, sel, request) : 0;
        gList = list; NALSoon();
        return r;
    }), original)) NALLog(@"no %@ on this iOS", name);
}
static void NALTrack(NSString *name, NSString *method, BOOL player) {
    SEL sel = NSSelectorFromString(method); IMP *original = calloc(1, sizeof(IMP));
    if (!NALHook(NSClassFromString(name), sel, imp_implementationWithBlock(^(UIView *view) {
        if (*original) ((void (*)(id, SEL))*original)(view, sel);
        if (player) { [gPlayers addObject:view]; if (gUp) NALSoon(); }
        else { [gCells addObject:view]; if (gApple) NALMask(view, NO); else if (gUp || (gConfig.enabled && gOurs && !gStandby && !gResting && gStage)) NALMask(view, YES); }
    }), original)) NALLog(@"no %@ on this iOS", name);
}
static void NALWatchCharge(void) {
    Class card = NSClassFromString(@"NCCard");
    if (!card) return;
    for (NSString *name in @[@"didMoveToWindow", @"layoutSubviews"]) {
        SEL sel = NSSelectorFromString(name); IMP *original = calloc(1, sizeof(IMP));
        NALHook(card, sel, imp_implementationWithBlock(^(UIView *view) {
            if (*original) ((void (*)(id, SEL))*original)(view, sel);
            if (!NALInt(view, @"onLock", 1)) return;   // the popup in apps is not our business
            if (view.window) gCharge = view;
            if (gUp) NALSoon();
        }), original);
    }
    SEL sel = @selector(setCenter:); IMP *original = calloc(1, sizeof(IMP));
    NALHook(card, sel, imp_implementationWithBlock(^(UIView *view, CGPoint p) {   // dragged by hand
        if (*original) ((void (*)(id, SEL, CGPoint))*original)(view, sel, p);
        if (gUp && view == gCharge && gConfig.charge == 2) NALSoon();
    }), original);
    NALLog(@"Next Charge found");
}
static void (*oHomeLayout)(UIViewController *, SEL);
static void hHomeLayout(UIViewController *self, SEL _cmd) {
    if (oHomeLayout) oHomeLayout(self, _cmd);
    gHome = self;
    UIView *home = self.viewIfLoaded;
    if (!gUp) { if (gOurs && home.window) NALSoon(); return; }
    if (gStage.superview == home && !CGRectEqualToRect(gStage.frame, NALArea(home, NULL))) NALSoon();
}
static void (*oHomeAppear)(UIViewController *, SEL, BOOL);
static void hHomeAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    if (oHomeAppear) oHomeAppear(self, _cmd, animated);
    gHome = self;
    NALRefresh(NO);
    NALSoon();
}
static void (*oListLoad)(UIViewController *, SEL);
static void hListLoad(UIViewController *self, SEL _cmd) { if (oListLoad) oListLoad(self, _cmd); gList = self; }
static void (*oAuth)(id, SEL, BOOL);
static void hAuth(id self, SEL _cmd, BOOL yes) { if (oAuth) oAuth(self, _cmd, yes); gList = self; NALSoon(); }

#pragma mark - System events

static void NALReload(void) {
    gConfig = [NALConfig current];
    if (!gConfig.sample) { NSMutableSet *drop = [NSMutableSet set]; for (NSString *k in gCleared) if ([k hasPrefix:@"sample."]) [drop addObject:k]; [gCleared minusSet:drop]; }
    NALRefresh(NO);
}
static void NALListen(const char *name, void (^block)(uint64_t state)) {
    int token = 0;
    void (^read)(int) = ^(int t) { uint64_t s = 0; notify_get_state(t, &s); block(s); };
    if (notify_register_dispatch(name, &token, dispatch_get_main_queue(), read) == NOTIFY_STATUS_OK && strstr(name, "lockstate")) read(token);
}
static void NALLockChanged(BOOL locked) {
    gLocked = locked;
    gApple = NO; gAppleTurn++;
    if (locked) { gOurs = YES; NALSoon(); return; }
    if (gConfig.after == 1) { NSDictionary *r = NALRequests(); if (r) [gSeen addObjectsFromArray:r.allKeys]; }
    // The Lock Screen is still sliding away: Apple's list comes back once it is gone.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 900 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (!gLocked) { gOurs = NO; NALRefresh(NO); } });
}
// Is another tweak in SpringBoard right now?
// Next Scenes draws notifications inside its own scenes, so only one of the two may be on.
static BOOL NALScenesOn(void) {
    if (!NALLoaded("/NextScenes.dylib")) return NO;
    CFStringRef domain = CFSTR("com.nextsolution.nextscenes");
    CFPreferencesAppSynchronize(domain);
    id on = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("enabled"), domain));
    return on ? [on boolValue] : YES;
}
static void NALCheckScenes(void) {
    BOOL on = NALScenesOn();
    if (on != gStandby) { gStandby = on; NALLog(on ? @"Next Scenes is on: standing by" : @"Next Scenes is off: ready"); }
    [NALConfig write:@(on) key:@"standby"];
}
// Three SpringBoard restarts within seconds of each other: rest this time, so a fault can't loop.
static void NALGuard(void) {
    NSInteger starts = [[NALConfig read:@"starts"] integerValue] + 1;
    [NALConfig write:@(starts) key:@"starts"];
    if (starts >= 4) { gResting = YES; NALLog(@"too many quick restarts: resting until the next respring"); [NALConfig write:@0 key:@"starts"]; return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [NALConfig write:@0 key:@"starts"]; });
}

// iOS 16's own "hold to edit the Lock Screen". It is stopped where iOS starts it, but only for a finger that came down on a notification.
static BOOL (*oPressBegin)(UIViewController *, SEL, UIGestureRecognizer *);
static BOOL hPressBegin(UIViewController *self, SEL _cmd, UIGestureRecognizer *r) {
    if (gUp && NALTouched() && [r isKindOfClass:UILongPressGestureRecognizer.class] && !(gStage && [r.view isDescendantOfView:gStage]) && !(gFull && [r.view isDescendantOfView:gFull])) { NALLog(@"hold: kept from iOS (%@)", NSStringFromClass(r.view.class)); return NO; }
    return oPressBegin(self, _cmd, r);
}
static void (*oEditor)(UIViewController *, SEL, id);
static void hEditor(UIViewController *self, SEL _cmd, id sender) {
    static BOOL ours; UIGestureRecognizerState at = [sender isKindOfClass:UIGestureRecognizer.class] ? [(UIGestureRecognizer *)sender state] : UIGestureRecognizerStateBegan;
    if (at == UIGestureRecognizerStateBegan) { ours = gUp && NALTouched(); NALLog(@"hold: wallpaper editor %@", ours ? @"stopped" : @"opens, not on a notification"); }
    if (!ours) { oEditor(self, _cmd, sender); return; }
    if (at == UIGestureRecognizerStateEnded || at == UIGestureRecognizerStateCancelled || at == UIGestureRecognizerStateFailed) ours = NO;   // the whole hold is ours, to its end
}

__attribute__((constructor)) static void NALStart(void) {
    @autoreleasepool {
        gCells = [NSHashTable weakObjectsHashTable]; gPlayers = [NSHashTable weakObjectsHashTable];
        gApps = [NSMutableDictionary dictionary]; gCleared = [NSMutableSet set]; gSeen = [NSMutableSet set]; gKnown = [NSMutableSet set];
        gOwner = [NALOwner new];
        gConfig = [NALConfig new];
        NALLog(@"Next Alerts " NAL_VERSION ", iOS %@", UIDevice.currentDevice.systemVersion);

        Class list = NSClassFromString(@"NCNotificationStructuredListViewController"), home = NSClassFromString(@"CSCombinedListViewController");
        if (!list || !home) { NALLog(@"this iOS has another notification list: nothing changed"); return; }
        for (NSString *name in @[@"insertNotificationRequest:", @"modifyNotificationRequest:", @"removeNotificationRequest:"]) NALWatchList(name);
        NALHook(list, @selector(viewDidLoad), (IMP)hListLoad, (IMP *)&oListLoad);
        NALHook(list, NSSelectorFromString(@"setDeviceAuthenticated:"), (IMP)hAuth, (IMP *)&oAuth);
        NALHook(home, @selector(viewDidLayoutSubviews), (IMP)hHomeLayout, (IMP *)&oHomeLayout);
        NALHook(home, @selector(viewWillAppear:), (IMP)hHomeAppear, (IMP *)&oHomeAppear);
        for (NSString *name in @[@"NCNotificationListCell", @"NCNotificationListCoalescingControlsCell", @"NCNotificationListCoalescingHeaderCell", @"NCNotificationListCountIndicatorView",
                                 @"NCNotificationListHeaderTitleView", @"NCNotificationListSectionHeaderView", @"NCNotificationListSectionRevealHintView"]) {
            if (!NSClassFromString(name)) { NALLog(@"no %@ on this iOS", name); continue; }
            NALTrack(name, @"didMoveToWindow", NO); NALTrack(name, @"layoutSubviews", NO);
        }
        Class sheet = NSClassFromString(@"CSCoverSheetViewController");
        BOOL begin = NALHook(sheet, @selector(gestureRecognizerShouldBegin:), (IMP)hPressBegin, (IMP *)&oPressBegin), editor = NALHook(sheet, NSSelectorFromString(@"_handlePosterSwitcherActivation:"), (IMP)hEditor, (IMP *)&oEditor);
        NALLog(@"hold: iOS's start %@, its editor %@", begin ? @"found" : @"not there", editor ? @"found" : @"not there");
        if (NSClassFromString(@"CSAdjunctItemView")) NALTrack(@"CSAdjunctItemView", @"didMoveToWindow", YES);

        dispatch_async(dispatch_get_main_queue(), ^{
            NALGuard(); NALCheckScenes(); NALWatchCharge();
            NALListen(NALReloadName.UTF8String, ^(__unused uint64_t s) { NALCheckScenes(); NALReload(); });
            NALListen("com.nextsolution.nextscenes/reload", ^(__unused uint64_t s) { NALCheckScenes(); NALReload(); });
            NALListen("com.apple.springboard.lockstate", ^(uint64_t s) { NALLockChanged(s != 0); });
            NALListen("com.apple.mobile.keybagd.lock_status", ^(__unused uint64_t s) { if (gFull && gConfig.content != 1 && !NALUnlocked()) gAllowed = NO; NALSoon(); });
            NALListen("com.apple.iokit.hid.displayStatus", ^(uint64_t s) {
                static CFTimeInterval off; BOOL on = s != 0, woke = on && !gScreenOn && CACurrentMediaTime() - off > 1.5;
                if (!on) off = CACurrentMediaTime();
                gScreenOn = on; if (!on) { NALAppleEnd(); NALFullEnd(NO); [gStage rest]; }
                if (on) NALAskPreviews();
                NALRefresh(NO);
                if (woke && gUp) [gStage wake];
            });
            NALReload();
        });
    }
}

#ifdef NAL_SIM
void NALSimLock(BOOL locked) { NALLockChanged(locked); }
#endif
