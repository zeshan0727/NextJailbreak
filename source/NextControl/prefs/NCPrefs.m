// Settings for Next Control: the four designs, drawn by the same code as Control Center, then the options.
#import "../NC.h"
#import <notify.h>

@interface PSSpecifier : NSObject
+ (instancetype)preferenceSpecifierNamed:(NSString *)name target:(id)target set:(SEL)set get:(SEL)get detail:(Class)detail cell:(NSInteger)cell edit:(Class)edit;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
- (void)setButtonAction:(SEL)action;
@end
@interface PSViewController : UIViewController @end
@interface PSListController : PSViewController { NSMutableArray *_specifiers; }
- (NSArray *)specifiers;
- (UITableView *)table;
@end
enum { CellSwitch = 6, CellButton = 13 };

@interface NCRootController : PSListController @end
@implementation NCRootController { UIView *_top; UIScrollView *_row; NSMutableArray<UIButton *> *_cards; NSMutableArray<UILabel *> *_names; }
- (NSArray *)specifiers {
    if (_specifiers) return _specifiers; NSMutableArray *a = [NSMutableArray array];
    PSSpecifier *(^flip)(NSString *, NSString *) = ^(NSString *n, NSString *k) { PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:n target:self set:@selector(set:for:) get:@selector(get:) detail:nil cell:CellSwitch edit:nil]; [s setProperty:k forKey:@"key"]; return s; };
    PSSpecifier *(^button)(NSString *, SEL) = ^(NSString *n, SEL act) { PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:n target:self set:nil get:nil detail:nil cell:CellButton edit:nil]; [s setButtonAction:act]; return s; };
    PSSpecifier *g = [PSSpecifier groupSpecifierWithName:nil]; [g setProperty:@"Turn it off to get Apple's Control Center back right away." forKey:@"footerText"]; [a addObjectsFromArray:@[g, flip(@"Next Control", @"enabled"), flip(@"Haptic feedback", @"haptics")]];
    PSSpecifier *h = [PSSpecifier groupSpecifierWithName:nil]; [h setProperty:@"In Control Center: hold a switch to open its full panel. Hold brightness for light and dark mode, Night Shift, True Tone and white light. Hold volume for ringer, calls, output and headphones. Hold an empty spot to edit: a cross removes a switch, and + brings it back from Others. Each design remembers its own. Tap an empty spot or swipe up to close. Gel is light or dark, like the phone." forKey:@"footerText"]; [a addObjectsFromArray:@[h, button(@"Copy the log", @selector(copyLog)), button(@"Respring", @selector(respring))]]; _specifiers = a; return a;
}
- (id)get:(PSSpecifier *)s { return NCPref([s propertyForKey:@"key"]) ?: @YES; }
- (void)set:(id)v for:(PSSpecifier *)s { NCSetPref([s propertyForKey:@"key"], v); notify_post(NC_RELOAD); }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"Next Control"; NCSystem.shared.sample = YES; _cards = [NSMutableArray array]; _names = [NSMutableArray array]; _top = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 432)]; _row = [[UIScrollView alloc] initWithFrame:_top.bounds]; _row.autoresizingMask = UIViewAutoresizingFlexibleWidth; _row.showsHorizontalScrollIndicator = NO; [_top addSubview:_row];
    CGFloat k = .4, w = 430 * k, h = 932 * k; for (int i = 0; i < 4; i++) {
        UIButton *b = [[UIButton alloc] initWithFrame:CGRectMake(20 + (w + 16) * i, 14, w, h)]; b.tag = i; b.layer.cornerRadius = 24; b.layer.cornerCurve = kCACornerCurveContinuous; b.clipsToBounds = YES; b.accessibilityLabel = NCFace.names[i]; [b addTarget:self action:@selector(pick:) forControlEvents:UIControlEventTouchUpInside];
        NCStage *s = [[NCStage alloc] initWithStyle:i]; s.userInteractionEnabled = NO; s.bounds = CGRectMake(0, 0, 430, 932); s.transform = CGAffineTransformMakeScale(k, k); s.center = CGPointMake(w / 2, h / 2); [b addSubview:s]; [_row addSubview:b]; [_cards addObject:b];
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(CGRectGetMinX(b.frame), CGRectGetMaxY(b.frame) + 8, w, 22)]; l.text = NCFace.names[i]; l.textAlignment = NSTextAlignmentCenter; [_row addSubview:l]; [_names addObject:l];
    }
    _row.contentSize = CGSizeMake(40 + 4 * w + 48, 432); self.table.tableHeaderView = _top; [self mark];
}
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; CFPreferencesAppSynchronize(CFSTR(NC_DOMAIN)); [self mark]; NSInteger i = MAX(0, MIN(3, [NCPref(@"style") integerValue])); [_row layoutIfNeeded]; [_row scrollRectToVisible:CGRectInset(_cards[i].frame, -40, 0) animated:NO]; }
- (void)mark { NSInteger on = MAX(0, MIN(3, [NCPref(@"style") integerValue])); for (int i = 0; i < 4; i++) { _cards[i].layer.borderWidth = i == on ? 4 : 0; _cards[i].layer.borderColor = UIColor.systemBlueColor.CGColor; _names[i].font = [UIFont systemFontOfSize:16 weight:i == on ? UIFontWeightBold : UIFontWeightRegular]; _names[i].textColor = i == on ? UIColor.systemBlueColor : UIColor.labelColor; } }
- (void)pick:(UIButton *)b { NCSetPref(@"style", @(b.tag)); notify_post(NC_RELOAD); [self mark]; }
- (void)tell:(NSString *)t { UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:t preferredStyle:UIAlertControllerStyleAlert]; [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]]; [self presentViewController:a animated:YES completion:nil]; }
- (void)copyLog { NSString *t = [NSString stringWithContentsOfFile:@"/var/mobile/Library/Logs/NextControl.log" encoding:NSUTF8StringEncoding error:nil]; if (t.length > 60000) t = [t substringFromIndex:t.length - 60000]; if (t.length) UIPasteboard.generalPasteboard.string = t; [self tell:t.length ? @"Log copied. Paste it in the chat." : @"There is no log yet."]; }
- (void)respring { notify_post("com.nextsolution.nextcontrol/respring"); }
@end
