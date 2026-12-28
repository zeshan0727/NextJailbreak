// The page for Next Settings itself: which first page, and the basics. Changes show right away.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#define NX_HOME CFSTR("com.nextsolution.nextsettings")

@interface PSSpecifier : NSObject
+ (instancetype)preferenceSpecifierNamed:(NSString *)name target:(id)target set:(SEL)set get:(SEL)get detail:(Class)detail cell:(NSInteger)cell edit:(Class)edit;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
- (void)setButtonAction:(SEL)action;
@end
@interface PSViewController : UIViewController @end
@interface PSListController : PSViewController { NSMutableArray *_specifiers; }
- (UITableView *)table;
@end
static id Get(NSString *k) { return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k, NX_HOME)); }
static void Set(NSString *k, id v) { CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)v, NX_HOME); CFPreferencesAppSynchronize(NX_HOME); }

@interface NXRootController : PSListController @end
@implementation NXRootController { UIView *_top; NSMutableArray<UIButton *> *_cards; NSMutableArray<UILabel *> *_names; }
- (NSArray *)specifiers {
    if (_specifiers) return _specifiers; PSSpecifier *(^flip)(NSString *, NSString *) = ^(NSString *n, NSString *k) { PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:n target:self set:@selector(set:for:) get:@selector(get:) detail:nil cell:6 edit:nil]; [s setProperty:k forKey:@"key"]; return s; }; PSSpecifier *(^button)(NSString *, SEL) = ^(NSString *n, SEL a) { PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:n target:self set:nil get:nil detail:nil cell:13 edit:nil]; [s setButtonAction:a]; return s; };
    PSSpecifier *g = [PSSpecifier groupSpecifierWithName:nil], *h = [PSSpecifier groupSpecifierWithName:nil]; [g setProperty:@"Turning Next Settings off or on closes Settings. Open it again to see the change." forKey:@"footerText"]; [h setProperty:@"On Tiles: tap Wi-Fi, Bluetooth, Airplane or Data to switch it, hold it to open its page." forKey:@"footerText"];
    _specifiers = [@[g, flip(@"Next Settings", @"enabled"), flip(@"Haptic feedback", @"haptics"), h, button(@"Copy the log", @selector(copyLog))] mutableCopy]; return _specifiers;
}
- (id)get:(PSSpecifier *)s { return Get([s propertyForKey:@"key"]) ?: @YES; }
- (void)set:(id)v for:(PSSpecifier *)s { NSString *k = [s propertyForKey:@"key"]; Set(k, v); if ([k isEqual:@"enabled"]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ Set(@"starts", @0); SEL p = NSSelectorFromString(@"suspend"); if ([UIApplication.sharedApplication respondsToSelector:p]) ((void (*)(id, SEL))objc_msgSend)(UIApplication.sharedApplication, p); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ exit(0); }); }); }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"Next Settings"; _cards = [NSMutableArray array]; _names = [NSMutableArray array]; _top = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 414)]; NSBundle *b = [NSBundle bundleForClass:self.class];
    for (int i = 0; i < 2; i++) { UIButton *c = [UIButton buttonWithType:UIButtonTypeCustom]; c.tag = i; [c setImage:[UIImage imageNamed:i ? @"rail" : @"tiles" inBundle:b compatibleWithTraitCollection:nil] forState:UIControlStateNormal]; c.imageView.contentMode = UIViewContentModeScaleAspectFill; c.contentHorizontalAlignment = UIControlContentHorizontalAlignmentFill; c.contentVerticalAlignment = UIControlContentVerticalAlignmentFill; c.layer.cornerRadius = 24; c.layer.cornerCurve = kCACornerCurveContinuous; c.clipsToBounds = YES; c.accessibilityLabel = i ? @"Side rail" : @"Tiles"; [c addTarget:self action:@selector(pick:) forControlEvents:UIControlEventTouchUpInside]; [_top addSubview:c]; [_cards addObject:c]; UILabel *l = [UILabel new]; l.text = c.accessibilityLabel; l.textAlignment = NSTextAlignmentCenter; [_top addSubview:l]; [_names addObject:l]; }
    self.table.tableHeaderView = _top; [self mark];
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; CGFloat w = self.view.bounds.size.width, k = MIN(168, (w - 56) / 2), h = k * 932 / 430, x = (w - 2 * k - 20) / 2; for (int i = 0; i < 2; i++) { _cards[i].frame = CGRectMake(x + (k + 20) * i, 10, k, h); _names[i].frame = CGRectMake(x + (k + 20) * i, h + 18, k, 22); } if (fabs(_top.bounds.size.height - h - 46) > 1) { _top.frame = CGRectMake(0, 0, w, h + 46); self.table.tableHeaderView = _top; } }
- (void)mark { NSInteger on = [Get(@"style") integerValue] == 1; for (int i = 0; i < 2; i++) { _cards[i].layer.borderWidth = i == on ? 4 : 0; _cards[i].layer.borderColor = [UIColor colorWithRed:.18 green:.59 blue:1 alpha:1].CGColor; _names[i].font = [UIFont systemFontOfSize:16 weight:i == on ? UIFontWeightBold : UIFontWeightMedium]; } }
- (void)pick:(UIButton *)b { Set(@"style", @(b.tag)); [self mark]; [NSNotificationCenter.defaultCenter postNotificationName:@"NextSettingsReload" object:nil]; }
- (void)copyLog { NSString *t = [NSString stringWithContentsOfFile:@"/var/mobile/Library/Logs/NextSettings.log" encoding:NSUTF8StringEncoding error:nil]; if (t.length > 60000) t = [t substringFromIndex:t.length - 60000]; if (t.length) UIPasteboard.generalPasteboard.string = t; UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:t.length ? @"Log copied. Paste it in the chat." : @"There is no log yet." preferredStyle:UIAlertControllerStyleAlert]; [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]]; [self presentViewController:a animated:YES completion:nil]; }
@end
