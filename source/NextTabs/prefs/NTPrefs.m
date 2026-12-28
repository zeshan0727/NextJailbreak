// Settings for Next Tabs: a bar to try, colors, and the apps it stays out of.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <notify.h>
#define NT_DOMAIN "com.nextsolution.nexttabs"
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
static id NTPref(NSString *k) { return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k, CFSTR(NT_DOMAIN))); }
static void NTSave(NSString *k, id v) { CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)v, CFSTR(NT_DOMAIN)); CFPreferencesAppSynchronize(CFSTR(NT_DOMAIN)); notify_post(NT_DOMAIN "/reload"); }
static id NTAsk(id o, NSString *n) { SEL s = NSSelectorFromString(n); return [o respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(o, s) : nil; }

@interface NTAppsController : UITableViewController <UISearchResultsUpdating> @end
@implementation NTAppsController { NSArray<NSArray<NSString *> *> *_all, *_shown; NSMutableSet *_off; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"Apps"; id off = NTPref(@"off"); _off = [NSMutableSet setWithArray:[off isKindOfClass:NSArray.class] ? off : @[]]; NSMutableArray *a = [NSMutableArray array]; id space = NTAsk(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace");
    for (id p in NTAsk(space, @"allInstalledApplications")) { NSString *i = NTAsk(p, @"bundleIdentifier"), *n = NTAsk(p, @"localizedName"); NSArray *tags = NTAsk(p, @"appTags"); if (!i || !n.length || ([tags isKindOfClass:NSArray.class] && [tags containsObject:@"hidden"])) continue; [a addObject:@[n, i]]; }
    [a sortUsingComparator:^(NSArray *x, NSArray *y) { return [x[0] localizedCaseInsensitiveCompare:y[0]]; }]; _all = _shown = a; UISearchController *s = [[UISearchController alloc] initWithSearchResultsController:nil]; s.searchResultsUpdater = self; s.obscuresBackgroundDuringPresentation = NO; self.navigationItem.searchController = s; self.navigationItem.hidesSearchBarWhenScrolling = NO;
}
- (void)updateSearchResultsForSearchController:(UISearchController *)s { NSString *t = s.searchBar.text; _shown = t.length ? [_all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSArray *r, __unused id b) { return [r[0] localizedCaseInsensitiveContainsString:t]; }]] : _all; [self.tableView reloadData]; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _shown.count; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s { return @"Turn an app off to give it back its normal tab bar."; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"app"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"app"]; NSArray *r = _shown[p.row]; c.textLabel.text = r[0]; c.detailTextLabel.text = r[1]; c.detailTextLabel.textColor = UIColor.secondaryLabelColor; c.selectionStyle = UITableViewCellSelectionStyleNone;
    SEL s = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:"); c.imageView.image = [UIImage respondsToSelector:s] ? ((id (*)(id, SEL, id, int, CGFloat))objc_msgSend)(UIImage.class, s, r[1], 0, UIScreen.mainScreen.scale) : nil; UISwitch *w = [UISwitch new]; w.on = ![_off containsObject:r[1]]; w.accessibilityIdentifier = r[1]; [w addTarget:self action:@selector(flip:) forControlEvents:UIControlEventValueChanged]; c.accessoryView = w; return c;
}
- (void)flip:(UISwitch *)w { if (w.on) [_off removeObject:w.accessibilityIdentifier]; else [_off addObject:w.accessibilityIdentifier]; NTSave(@"off", _off.allObjects); }
@end

@interface NTRootController : PSListController @end
@implementation NTRootController { UITabBar *_try; NSMutableArray<UIButton *> *_dots; UIView *_top; }
- (NSArray *)specifiers {
    if (_specifiers) return _specifiers; PSSpecifier *(^flip)(NSString *, NSString *) = ^(NSString *n, NSString *k) { PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:n target:self set:@selector(set:for:) get:@selector(get:) detail:nil cell:6 edit:nil]; [s setProperty:k forKey:@"key"]; return s; };
    PSSpecifier *g = [PSSpecifier groupSpecifierWithName:nil], *h = [PSSpecifier groupSpecifierWithName:nil], *apps = [PSSpecifier preferenceSpecifierNamed:@"Apps" target:self set:nil get:nil detail:nil cell:13 edit:nil]; [apps setButtonAction:@selector(apps)]; [g setProperty:@"Tap a tab, or hold the bar and slide along it." forKey:@"footerText"]; [h setProperty:@"Works in apps that use iOS's own tab bar. Apps that draw their own keep theirs. If an app looks wrong, turn it off here." forKey:@"footerText"];
    _specifiers = [@[g, flip(@"Next Tabs", @"enabled"), flip(@"Haptic feedback", @"haptics"), h, apps] mutableCopy]; return _specifiers;
}
- (id)get:(PSSpecifier *)s { return NTPref([s propertyForKey:@"key"]) ?: @YES; }
- (void)set:(id)v for:(PSSpecifier *)s { NTSave([s propertyForKey:@"key"], v); }
- (void)apps { [self.navigationController pushViewController:[[NTAppsController alloc] initWithStyle:UITableViewStyleInsetGrouped] animated:YES]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"Next Tabs"; _top = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 168)]; _try = [[UITabBar alloc] initWithFrame:CGRectMake(0, 14, 320, 66)]; _try.tag = 0x4e54; _try.autoresizingMask = UIViewAutoresizingFlexibleWidth; NSMutableArray *a = [NSMutableArray array]; NSArray *names = @[@"Home", @"Search", @"Library", @"Chats", @"You"], *icons = @[@"house.fill", @"magnifyingglass", @"square.stack.fill", @"bubble.left.and.bubble.right.fill", @"person.crop.circle.fill"];
    for (NSUInteger i = 0; i < 5; i++) [a addObject:[[UITabBarItem alloc] initWithTitle:names[i] image:[UIImage systemImageNamed:icons[i]] tag:i]]; ((UITabBarItem *)a[3]).badgeValue = @"1"; _try.items = a; _try.selectedItem = a[0]; [_top addSubview:_try];
    _dots = [NSMutableArray array]; NSArray *colors = @[UIColor.clearColor, [UIColor colorWithRed:.08 green:.47 blue:.9 alpha:1], [UIColor colorWithRed:.07 green:.6 blue:.31 alpha:1], [UIColor colorWithRed:.45 green:.25 blue:.87 alpha:1], [UIColor colorWithRed:.85 green:.18 blue:.42 alpha:1], [UIColor colorWithRed:.79 green:.42 blue:0 alpha:1], [UIColor colorWithRed:.04 green:.54 blue:.58 alpha:1]], *said = @[@"Each app's own color", @"Blue", @"Green", @"Violet", @"Pink", @"Orange", @"Teal"];
    for (NSUInteger i = 0; i < 7; i++) { UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom]; b.tag = i; b.backgroundColor = colors[i]; b.layer.cornerRadius = 18; b.accessibilityLabel = said[i]; if (!i) { [b setTitle:@"App" forState:UIControlStateNormal]; b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold]; [b setTitleColor:UIColor.labelColor forState:UIControlStateNormal]; b.backgroundColor = UIColor.tertiarySystemFillColor; } [b addTarget:self action:@selector(color:) forControlEvents:UIControlEventTouchUpInside]; [_top addSubview:b]; [_dots addObject:b]; }
    self.table.tableHeaderView = _top; [self mark];
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; CGFloat w = _top.bounds.size.width, step = MIN(50, (w - 40) / 7); for (NSUInteger i = 0; i < 7; i++) _dots[i].frame = CGRectMake(w / 2 + (i - 3.0) * step - 18, 110, 36, 36); }
- (void)mark { NSInteger on = [NTPref(@"color") integerValue]; for (UIButton *b in _dots) { b.layer.borderWidth = b.tag == on ? 3 : 0; b.layer.borderColor = UIColor.labelColor.CGColor; } }
- (void)color:(UIButton *)b { NTSave(@"color", @(b.tag)); [self mark]; }
@end
