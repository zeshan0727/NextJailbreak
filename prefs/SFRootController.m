#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
static NSString *const path=@"/var/mobile/Library/Preferences/com.nextjailbreak.screenshotframe.plist";
@interface SFRootController : PSListController
@end
@implementation SFRootController
- (NSArray *)specifiers {
 if(!_specifiers) _specifiers=[self loadSpecifiersFromPlistName:@"Root" target:self];
 return _specifiers;
}
- (id)readPreferenceValue:(PSSpecifier *)s {
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:path];
 return d[[s propertyForKey:@"key"]]?:[s propertyForKey:@"default"];
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)s {
 NSString *key=[s propertyForKey:@"key"]; if(!key||!value)return;
 NSMutableDictionary *d=[[NSDictionary dictionaryWithContentsOfFile:path] mutableCopy]?:[NSMutableDictionary dictionary];
 d[key]=value;
 if(![d writeToFile:path atomically:YES]) {
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Settings not saved" message:@"Unable to write preferences. Check jailbreak settings permissions." preferredStyle:UIAlertControllerStyleAlert];
 [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
 [self presentViewController:alert animated:YES completion:nil];
 }
}
@end
