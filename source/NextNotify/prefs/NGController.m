// Plist-driven settings pages from Notify Glow, unchanged apart from the page list.
#import "NNPrefs.h"
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <PhotosUI/PhotosUI.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>
static CFStringRef const Domain=CFSTR("com.nextsolution.unlockvibrate");
static void Post(NSString *name){CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),(__bridge CFStringRef)name,NULL,NULL,YES);}
static void Sync(void){CFPreferencesAppSynchronize(Domain);Post(@"com.nextsolution.unlockvibrate/preferences.changed");}
static NSString *Dir(void){return @"/var/mobile/Library/Preferences/NextSolutionTweaks/NotifyGlow";}
#include "NGAppPicker.inc"
@interface NGController () <PHPickerViewControllerDelegate>
@property(nonatomic,copy) NSString *photoName;
@end
@implementation NGController
- (NSArray *)specifiers {if(!_specifiers) _specifiers=[self loadSpecifiersFromPlistName:self.page?:@"Testing" target:self];return _specifiers;}
- (void)viewDidLoad {[super viewDidLoad]; self.navigationItem.title=self.page?@{@"Motion":@"Motion",@"Locked":@"Locked Effect",@"Fire":@"Burning Effects",@"Icon":@"Notification Icon",@"Lighting":@"Colors & Lighting",@"Timing":@"Timing & Behavior",@"Apps":@"Screen & Applications",@"Testing":@"Testing Studio",@"Recovery":@"Advanced & Recovery"}[self.page]:@"Notify Glow";}
- (id)readPreferenceValue:(PSSpecifier *)s {NSString *key=[s propertyForKey:@"key"]; if(!key)return nil;CFPreferencesAppSynchronize(Domain);return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,Domain))?:[s propertyForKey:@"default"];}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)s {NSString *key=[s propertyForKey:@"key"]; if(!key.length)return;CFPreferencesSetAppValue((__bridge CFStringRef)key,(__bridge CFPropertyListRef)value,Domain);Sync();}
- (void)selectFloatingApps:(PSSpecifier *)s {NGFloatingAppsController *picker=[[NGFloatingAppsController alloc]initWithStyle:UITableViewStyleInsetGrouped];[self.navigationController pushViewController:picker animated:YES];}
- (void)openPage:(PSSpecifier *)s {NGController *c=[NGController new];c.page=[s propertyForKey:@"page"];[self.navigationController pushViewController:c animated:YES];}
- (void)test:(PSSpecifier *)s {Sync();NSString *event=[s propertyForKey:@"event"];if(event)Post(event);}
- (void)pickPhoto:(PSSpecifier *)s {self.photoName=[s propertyForKey:@"photo"];PHPickerConfiguration *config=[[PHPickerConfiguration alloc] init];config.filter=[PHPickerFilter imagesFilter];config.selectionLimit=1;PHPickerViewController *picker=[[PHPickerViewController alloc] initWithConfiguration:config];picker.delegate=self;[self presentViewController:picker animated:YES completion:nil];}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];NSString *name=[self.photoName copy];self.photoName=nil;
    NSItemProvider *provider=results.firstObject.itemProvider;if(!provider||!name)return;
    if(![provider canLoadObjectOfClass:UIImage.class])return;
    [provider loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> object,NSError *error){
        UIImage *image=[object isKindOfClass:UIImage.class]?(UIImage *)object:nil;
        if(!image||error||image.size.width<=0||image.size.height<=0)return;
        dispatch_async(dispatch_get_main_queue(),^{CGFloat max=[name isEqualToString:@"icon.png"]?512:1400;CGFloat scale=MIN(1,max/MAX(image.size.width,image.size.height));CGSize size=CGSizeMake(MAX(1,floor(image.size.width*scale)),MAX(1,floor(image.size.height*scale)));
            UIGraphicsBeginImageContextWithOptions(size,NO,1);[image drawInRect:(CGRect){CGPointZero,size}];NSData *data=UIImagePNGRepresentation(UIGraphicsGetImageFromCurrentImageContext());UIGraphicsEndImageContext();NSError *err=nil;
            [[NSFileManager defaultManager] createDirectoryAtPath:Dir() withIntermediateDirectories:YES attributes:@{NSFileProtectionKey:NSFileProtectionNone} error:&err];NSString *path=[Dir() stringByAppendingPathComponent:name];BOOL ok=!err&&data&&[data writeToFile:path options:NSDataWritingAtomic error:&err];if(ok){[[NSFileManager defaultManager] setAttributes:@{NSFileProtectionKey:NSFileProtectionNone} ofItemAtPath:path error:nil];Sync();}
            UIAlertController *a=[UIAlertController alertControllerWithTitle:ok?@"Image saved":@"Unable to save" message:ok?@"Select Custom Photo mode to use it.":err.localizedDescription preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];[self presentViewController:a animated:YES completion:nil];});}];
}
- (void)removePhoto:(PSSpecifier *)s {NSString *name=[s propertyForKey:@"photo"];if(name){[[NSFileManager defaultManager] removeItemAtPath:[Dir() stringByAppendingPathComponent:name] error:nil];Sync();}}
- (void)resetGlow:(PSSpecifier *)s {UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Reset Notify Glow?" message:@"Only Notify Glow settings will be reset. Your images and other tweaks will be kept." preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];[a addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){NSArray *keys=CFBridgingRelease(CFPreferencesCopyKeyList(Domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost));for(NSString *key in keys)if([key hasPrefix:@"NotificationGlow"])CFPreferencesSetAppValue((__bridge CFStringRef)key,NULL,Domain);Sync();[self reloadSpecifiers];}]];[self presentViewController:a animated:YES completion:nil];}
@end

UIViewController *NNGlowPage(NSString *name) {NGController *c=[NGController new];c.page=name;return c;}
UIViewController *NNFloatingAppsPicker(void) {return [[NGFloatingAppsController alloc]initWithStyle:UITableViewStyleInsetGrouped];}
