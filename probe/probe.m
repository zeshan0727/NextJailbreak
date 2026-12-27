// What do iOS's numbers for "Show Previews" mean, and is the switch for an app's notifications where we expect it?
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
int main(void) { @autoreleasepool {
    void *k = NULL, *b = NULL;
    for (NSString *f in @[@"BulletinBoard", @"UserNotificationsKit", @"UserNotificationsUIKit"]) { void *h = dlopen([NSString stringWithFormat:@"/System/Library/PrivateFrameworks/%@.framework/%@", f, f].UTF8String, RTLD_NOW); if ([f isEqualToString:@"BulletinBoard"]) b = h; if ([f isEqualToString:@"UserNotificationsKit"]) k = h; }
    printf("OS %s\n", NSProcessInfo.processInfo.operatingSystemVersionString.UTF8String);
    for (int i = 0; i < 5; i++) {
        @try { id s = [NSClassFromString(@"BBSectionInfoSettings") new]; ((void (*)(id, SEL, long long))objc_msgSend)(s, sel_registerName("setContentPreviewSetting:"), i); printf("BB %d %s\n", i, [[s performSelector:sel_registerName("_contentPreviewSettingDescription")] description].UTF8String); } @catch (NSException *e) { printf("BB %d failed %s\n", i, e.reason.UTF8String); }
        @try { id o = [NSClassFromString(@"NCMutableNotificationOptions") new]; ((void (*)(id, SEL, unsigned long long))objc_msgSend)(o, sel_registerName("setContentPreviewSetting:"), i); NSString *d = [o debugDescription] ?: [o description]; NSRange r = [d rangeOfString:@"review"]; printf("NC %d %s\n", i, r.length ? [d substringWithRange:NSMakeRange(r.location > 12 ? r.location - 12 : 0, MIN(70, d.length - (r.location > 12 ? r.location - 12 : 0)))].UTF8String : "no word"); } @catch (NSException *e) { printf("NC %d failed %s\n", i, e.reason.UTF8String); }
    }
    for (NSString *n in @[@"NSStringFromBBContentPreviewSetting", @"NSStringFromNCNotificationContentPreviewSetting", @"NCNotificationContentPreviewSettingFromBBContentPreviewSetting"]) { NSString *(*f)(long long) = dlsym(RTLD_DEFAULT, n.UTF8String); printf("%s %s\n", n.UTF8String, f ? "there" : "missing"); if (f && [n hasPrefix:@"NSString"]) for (int i = 0; i < 5; i++) printf("   %d %s\n", i, [f(i) description].UTF8String); }
    for (NSString *c in @[@"BBSettingsGateway", @"BBSectionInfo"]) for (NSString *m in @[@"initWithQueue:", @"getSectionInfoForSectionID:withCompletion:", @"setSectionInfo:forSectionID:", @"setSectionInfo:forSectionID:withCompletion:", @"setAllowsNotifications:"]) { Method x = class_getInstanceMethod(NSClassFromString(c), NSSelectorFromString(m)); if (x) printf("%s %s %s\n", c.UTF8String, m.UTF8String, method_getTypeEncoding(x)); }
} return 0; }
