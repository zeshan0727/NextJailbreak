// Which key does iOS use for the text typed into a notification's reply?
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach/mach.h>
static BOOL Read(const void *a, void *to, size_t n) { vm_size_t got = 0; return vm_read_overwrite(mach_task_self(), (vm_address_t)a, n, (vm_address_t)to, &got) == KERN_SUCCESS && got == n; }
static void Refs(const char *cls, SEL sel) {
    Method m = class_getInstanceMethod(objc_getClass(cls), sel); if (!m) { printf("MISSING %s %s\n", cls, sel_getName(sel)); return; }
    const unsigned char *p = (const unsigned char *)method_getImplementation(m); Dl_info me; dladdr(p, &me); printf("CODE %s %s\n", cls, sel_getName(sel));
    for (int i = 0; i < 900; i++) {
        Dl_info at; if (i % 16 == 0 && dladdr(p + i, &at) && at.dli_saddr != me.dli_saddr && at.dli_saddr > (void *)p) break;
        if ((p[i] == 0x48 || p[i] == 0x4c) && (p[i + 1] == 0x8b || p[i + 1] == 0x8d) && (p[i + 2] & 0xC7) == 5) {
            int d; memcpy(&d, p + i + 3, 4); const unsigned char *a = p + i + 7 + d; void *v = NULL; if (p[i + 1] == 0x8b) { if (!Read(a, &v, 8)) continue; } else v = (void *)a;
            Dl_info s; char text[90] = {0}; if (dladdr(v, &s) && s.dli_sname && s.dli_saddr == v) printf("  %d %s", i, s.dli_sname); else if (Read(v, text, 80)) { BOOL ok = text[0] != 0; for (int k = 0; k < 80 && text[k]; k++) if (text[k] < 32 || text[k] > 126) ok = NO; if (ok) printf("  %d \"%s\"", i, text); else continue; } else continue;
            printf("\n");
        }
    }
}
int main(void) { @autoreleasepool {
    for (NSString *f in @[@"UserNotificationsKit", @"UserNotificationsUIKit", @"CoverSheet"]) dlopen([NSString stringWithFormat:@"/System/Library/PrivateFrameworks/%@.framework/%@", f, f].UTF8String, RTLD_NOW);
    void *k = dlopen("/System/Library/Frameworks/UIKit.framework/UIKit", RTLD_NOW); NSString *__unsafe_unretained *key = (NSString *__unsafe_unretained *)dlsym(k, "UIUserNotificationActionResponseTypedTextKey"); printf("KEY %s\n", key ? (*key).UTF8String : "missing");
    printf("OS %s\n", NSProcessInfo.processInfo.operatingSystemVersionString.UTF8String);
    SEL sel = sel_registerName("notificationTextInputView:didConfirmText:forAction:"); unsigned n = 0; Class *all = objc_copyClassList(&n);
    for (unsigned i = 0; i < n; i++) { unsigned c = 0; Method *l = class_copyMethodList(all[i], &c); for (unsigned j = 0; j < c; j++) if (method_getName(l[j]) == sel) Refs(class_getName(all[i]), sel); free(l); }
    Refs("NCBulletinActionRunner", sel_registerName("executeAction:fromOrigin:endpoint:withParameters:completion:"));
    Refs("NCBulletinActionRunner", sel_registerName("executeAction:fromOrigin:withParameters:completion:"));
} return 0; }
// run 2
