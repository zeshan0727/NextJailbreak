// Settings page of one tweak. PREFS_CLASS is different in each tweak, so the pages never share code.
#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

static void Post(NSString *name) {
    if (name.length) CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge CFStringRef)name, NULL, NULL, YES);
}

@interface PREFS_CLASS : PSListController
@end

@implementation PREFS_CLASS
- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Settings" target:self];
        NSString *label = [self.specifier propertyForKey:@"label"] ?: self.specifier.name;
        self.title = label.length ? label : @"Settings";
    }
    return _specifiers;
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
    Post([specifier propertyForKey:@"PostNotification"]);
}
- (void)refreshBatteryReading:(id)sender { Post(@"com.nextsolution.unlockvibrate/refresh-battery-reading"); }
- (void)testSweat:(id)sender { Post(@"com.nextsolution.unlockvibrate/test-sweat"); }
@end
