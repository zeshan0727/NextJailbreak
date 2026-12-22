// Rotor's page in Settings. Switches live in Root.plist; Rotor picks changes up at once, without a respring.
#import <UIKit/UIKit.h>

@interface PSListController : UIViewController { NSArray *_specifiers; }
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
@end

@interface RTPrefsController : PSListController
@end
@implementation RTPrefsController
- (NSArray *)specifiers { if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self]; return _specifiers; }
- (void)send:(NSString *)what { CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge CFStringRef)[@"com.nextsolution.rotor/" stringByAppendingString:what], NULL, NULL, YES); }
- (void)ask:(NSString *)title text:(NSString *)text button:(NSString *)button run:(dispatch_block_t)run {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    if (run) [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:button style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { if (run) run(); }]]; [self presentViewController:a animated:YES completion:nil];
}
- (void)resetApps { [self ask:@"Reset the dial?" text:@"All four sets go back to Rotor's own choice of apps." button:@"Reset" run:^{ [self send:@"reset"]; }]; }
- (void)copyLog { [self send:@"log"]; [self ask:@"Test log copied" text:@"Paste it in a message to share what Rotor found on this iPhone." button:@"OK" run:nil]; }
- (void)respring { [self send:@"respring"]; }
@end
