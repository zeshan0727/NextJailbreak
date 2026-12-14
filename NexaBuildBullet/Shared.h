#import <UIKit/UIKit.h>
#import <notify.h>
static NSString *const NBPrefs = @"/var/mobile/Library/Preferences/com.nextsolution.nexabuildbullet.plist";
static const char *NBChanged = "com.nextsolution.nexabuildbullet.changed";
static const char *NBTest = "com.nextsolution.nexabuildbullet.test";
static const char *NBEvent = "com.nextsolution.nexabuildbullet.event";
static const char *NBMonitorChanged = "com.nextsolution.nexabuildbullet.monitor";
static NSString *const NBMonitorStatus = @"/var/mobile/Library/Preferences/com.nextsolution.nexabuildbullet.monitor.plist";
static inline NSMutableDictionary *NBRead(void) {
    NSMutableDictionary *d = [@{@"enabled":@YES,@"height":@0.70,@"width":@0.55,@"duration":@6,@"haptic":@YES,@"number":@YES,@"sound":@YES} mutableCopy];
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:NBPrefs];
    if(saved) [d addEntriesFromDictionary:saved];
    return d;
}
static inline CGFloat NBClamp(CGFloat v,CGFloat lo,CGFloat hi) { return MIN(hi,MAX(lo,v)); }
