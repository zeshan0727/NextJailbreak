#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <notify.h>
@interface PGRootListController : PSListController
@end
@implementation PGRootListController
- (NSArray *)specifiers {
 if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
 return _specifiers;
}
- (id)readPreferenceValue:(PSSpecifier *)s {
 NSString *key=[s propertyForKey:@"key"];
 CFPreferencesAppSynchronize(CFSTR("com.nextsolution.processguard"));
 id v=CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,CFSTR("com.nextsolution.processguard")));
 return v ?: [s propertyForKey:@"default"];
}
- (void)setPreferenceValue:(id)v specifier:(PSSpecifier *)s {
 CFPreferencesSetAppValue((__bridge CFStringRef)[s propertyForKey:@"key"],(__bridge CFPropertyListRef)v,CFSTR("com.nextsolution.processguard"));
 CFPreferencesAppSynchronize(CFSTR("com.nextsolution.processguard"));
 notify_post("com.nextsolution.processguard.changed");
}
- (void)testAlert {
 int result=notify_post("com.nextsolution.processguard.test");
 UIAlertController *a=[UIAlertController alertControllerWithTitle:result==0?@"Test requested":@"Test request failed" message:result==0?@"The SpringBoard overlay is scheduled in 5 seconds. You can leave Settings or lock your phone and wake the screen.":@"Please respring and try again." preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
 [self presentViewController:a animated:YES completion:nil];
}
- (void)clearIgnored {
 notify_post("com.nextsolution.processguard.reset");
}
@end
