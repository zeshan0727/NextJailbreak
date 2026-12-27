#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach-o/getsect.h>
#import <mach-o/dyld.h>
static void Dump(const char *cls, const char *sel) {
    Class c = objc_getClass(cls); Method m = c ? class_getInstanceMethod(c, sel_registerName(sel)) : NULL;
    if (!m) { printf("CODE %s %s missing\n", cls, sel); return; }
    const unsigned char *p = (const unsigned char *)method_getImplementation(m);
    printf("CODE %s %s %s %p ", cls, sel, method_getTypeEncoding(m), p);
    for (int i = 0; i < 1400; i++) printf("%02x", p[i]);
    printf("\n");
}
static void List(const char *cls, NSString *filter) {
    unsigned n = 0; Method *l = class_copyMethodList(objc_getClass(cls), &n); NSRegularExpression *r = [NSRegularExpression regularExpressionWithPattern:filter options:1 error:nil];
    for (unsigned i = 0; i < n; i++) { NSString *s = NSStringFromSelector(method_getName(l[i])); if ([r firstMatchInString:s options:0 range:NSMakeRange(0, s.length)]) printf("HAS %s %s %s\n", cls, s.UTF8String, method_getTypeEncoding(l[i])); }
}
static void Strings(const char *image, NSString *filter) {
    NSRegularExpression *r = [NSRegularExpression regularExpressionWithPattern:filter options:1 error:nil];
    for (uint32_t i = 0; i < _dyld_image_count(); i++) { const char *n = _dyld_get_image_name(i); if (!strstr(n, image)) continue;
        for (int k = 0; k < 2; k++) { unsigned long size = 0; const char *s = (const char *)getsectiondata((const struct mach_header_64 *)_dyld_get_image_header(i), "__TEXT", k ? "__objc_methname" : "__cstring", &size); if (!s || k) continue;
            for (const char *p = s; p < s + size; p += strlen(p) + 1) { NSString *t = @(p); if (t.length > 3 && t.length < 120 && [r firstMatchInString:t options:0 range:NSMakeRange(0, t.length)]) printf("STR %s\n", p); } } }
}
int main(void) { @autoreleasepool {
    for (NSString *f in @[@"UserNotificationsKit", @"UserNotificationsUIKit", @"PlatterKit", @"MobileTimer", @"CoverSheet"]) printf("LOAD %s %d\n", f.UTF8String, dlopen([NSString stringWithFormat:@"/System/Library/PrivateFrameworks/%@.framework/%@", f, f].UTF8String, RTLD_NOW) != NULL);
    printf("OS %s\n", NSProcessInfo.processInfo.operatingSystemVersionString.UTF8String);
    List("NCNotificationShortLookViewController", @"presentLongLook|expandAndPlay|presentedLongLook"); List("NCNotificationViewController", @"presentLongLook|expandAndPlay");
    List("NCNotificationGroupList", @"longLookAction|cellFor|currentCell|tapToExpand"); List("NCNotificationStructuredListViewController", @"isPresentingNotificationInLongLook|expandGroup|revealNotificationHistory|deviceAuth");
    List("CSCombinedListViewController", @"requestsAuthentication|snooze|isClock|isPresentingNotif"); List("MTAlarmManager", @"^(dismiss|snooze|alarmsSync|init)"); List("NCNotificationRequest", @"action");
    Dump("NCNotificationGroupList", "_presentLongLookActionForRequest:title:identifier:"); Dump("NCNotificationShortLookViewController", "expandAndPlayMedia"); Dump("NCNotificationShortLookViewController", "presentLongLookAnimated:trigger:completion:"); Dump("NCNotificationShortLookViewController", "_presentLongLookForScrollAnimated:completion:"); Dump("CSCombinedListViewController", "_isClockSnoozeAlarmNotificationRequest:");
    Dump("NCNotificationGroupList", "supplementaryActionsForNotificationListCell:");
    Strings("MobileTimer.framework", @"action|category|snoozed? alarm|mobiletimer"); Strings("CoverSheet.framework", @"snooze|mobiletimer|alarm");
} return 0; }
