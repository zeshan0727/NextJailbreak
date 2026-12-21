// Next Notify license state for SpringBoard. Everything the engines draw asks NNLicensed().
#import "NNLicense.h"
#import <UIKit/UIKit.h>

static BOOL NNActive = NO;
static BOOL NNChecking = NO;

BOOL NNLicensed(void) { return NNActive; }

static void NNApply(BOOL active) {
    if (active == NNActive) return;
    NNActive = active;
    NSLog(@"[Next Notify] license active=%d", active);
    // Both engines reload on this, so they start or disappear at once.
    notify_post("com.nextsolution.unlockvibrate/preferences.changed");
}
static void NNRefresh(void) {
    if (NNChecking) return;
    NNChecking = YES;
    NNLCheck(^(BOOL active, NSError *error) { NNChecking = NO; NNApply(active); });
}

__attribute__((constructor)) static void NNLicenseInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NNLRememberDeviceID();
        NNApply(NNLStoredActive());
        static int changed, check;
        notify_register_dispatch(NNLChangedNotification, &changed, dispatch_get_main_queue(), ^(__unused int t) { NNApply(NNLStoredActive()); });
        notify_register_dispatch(NNLCheckNotification, &check, dispatch_get_main_queue(), ^(__unused int t) { NNRefresh(); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ NNRefresh(); });
        // Not activated: look every 10 minutes, so a purchase unlocks by itself. Activated: twice a day.
        NSTimer *timer = [NSTimer timerWithTimeInterval:600 repeats:YES block:^(__unused NSTimer *t) {
            if (!NNActive || NSDate.date.timeIntervalSince1970 - NNLLastCheck() > 43200) NNRefresh();
        }];
        timer.tolerance = 60;
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    });
}
