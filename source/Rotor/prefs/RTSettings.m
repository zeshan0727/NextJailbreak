// Rotor's settings: a live preview on top, then every option. Changes reach the home screen at once.
#import "RTSettings.h"
#import "../RTLicense.h"
#import <LocalAuthentication/LocalAuthentication.h>

static void RTSend(NSString *what) { CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge CFStringRef)[@RT_DOMAIN "/" stringByAppendingString:what], NULL, NULL, YES); }
static UIColor *RTPageBack(void) { CGFloat w, a = 1; [RTBack getWhite:&w alpha:&a]; return a < 1 ? RTInk : RTBack; }
static UIColor *RTCard(void) { return [RTPanel colorWithAlphaComponent:1]; }
static UILabel *RTText2(NSString *t, UIFont *f, UIColor *c) { UILabel *l = [UILabel new]; l.text = t; l.font = f; l.textColor = c; l.numberOfLines = 0; return l; }

#ifdef RT_SIM
static BOOL RTLicensed(void) { return ![RTPref(@"simBuy") boolValue]; }
#else
static BOOL RTLicensed(void) { return RTLStoredActive(); }
#endif
static BOOL RTTouchID(void) { static BOOL touch; static dispatch_once_t once; dispatch_once(&once, ^{ LAContext *c = [LAContext new]; [c canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:nil]; touch = c.biometryType == LABiometryTypeTouchID; }); return touch; }

@interface RTSwitch : UISwitch
@property(nonatomic, copy) void (^moved)(BOOL on);
@end
@implementation RTSwitch
- (instancetype)initWithOn:(BOOL)on moved:(void (^)(BOOL))moved { if ((self = [super init])) { self.on = on; self.onTintColor = RTWheel; _moved = [moved copy]; [self addTarget:self action:@selector(go) forControlEvents:UIControlEventValueChanged]; } return self; }
- (void)go { if (_moved) _moved(self.on); }
@end
@interface RTSegments : UISegmentedControl
@property(nonatomic, copy) void (^moved)(NSInteger index);
@end
@implementation RTSegments
- (void)go { if (_moved) _moved(self.selectedSegmentIndex); }
@end

#pragma mark - Page

@implementation RTPage { NSArray<NSDictionary *> *_groups; }
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark; self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag; [self rebuild]; [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(back) name:UIApplicationWillEnterForegroundNotification object:nil]; }
- (void)back { if (!self.view.window || self.presentedViewController) return; [RTData.shared loadPrefs]; [self rebuild]; }      // the dial may have been rearranged meanwhile
- (UINavigationItem *)bar { UIViewController *p = self.parentViewController; return p && ![p isKindOfClass:UINavigationController.class] ? p.navigationItem : self.navigationItem; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self paint]; }
- (void)viewWillDisappear:(BOOL)a { [super viewWillDisappear:a]; self.navigationController.navigationBar.tintColor = nil; }
- (void)paint {
    self.view.backgroundColor = self.tableView.backgroundColor = RTPageBack(); self.view.tintColor = RTWheel;
    UINavigationBarAppearance *look = [UINavigationBarAppearance new]; [look configureWithOpaqueBackground]; look.backgroundColor = RTPageBack(); look.shadowColor = UIColor.clearColor; look.titleTextAttributes = @{ NSForegroundColorAttributeName: RTText }; look.largeTitleTextAttributes = look.titleTextAttributes;
    UINavigationItem *bar = [self bar]; bar.standardAppearance = bar.scrollEdgeAppearance = bar.compactAppearance = look; bar.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever; self.navigationController.navigationBar.tintColor = RTWheel;
}
- (NSArray<NSDictionary *> *)groups { return @[]; }
- (void)rebuild { _groups = [self groups]; [self paint]; [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return _groups.count; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return [_groups[s][@"rows"] count]; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p { return _groups[p.section][@"rows"][p.row]; }
- (UIView *)tableView:(UITableView *)t viewForHeaderInSection:(NSInteger)s { return [self words:_groups[s][@"title"] font:RTFont(17, UIFontWeightBold) color:RTWheel top:14 bottom:8]; }
- (UIView *)tableView:(UITableView *)t viewForFooterInSection:(NSInteger)s { return [self words:_groups[s][@"note"] font:RTFont(14, UIFontWeightRegular) color:RTDim top:8 bottom:6]; }
- (CGFloat)tableView:(UITableView *)t heightForHeaderInSection:(NSInteger)s { return _groups[s][@"title"] ? 44 : 14; }
- (CGFloat)tableView:(UITableView *)t heightForFooterInSection:(NSInteger)s { NSString *n = _groups[s][@"note"]; if (!n) return 4;      // measured here, because the automatic height can come out one line short
    CGFloat w = t.bounds.size.width - t.layoutMargins.left - t.layoutMargins.right - 20; return ceil([n boundingRectWithSize:CGSizeMake(MAX(w, 200), 1000) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{ NSFontAttributeName: RTFont(14, UIFontWeightRegular) } context:nil].size.height) + 18; }
- (UIView *)words:(NSString *)text font:(UIFont *)f color:(UIColor *)c top:(CGFloat)top bottom:(CGFloat)bottom {
    UIView *v = [UIView new]; if (!text) return v; UILabel *l = RTText2(text, f, c); l.translatesAutoresizingMaskIntoConstraints = NO; [v addSubview:l];
    [NSLayoutConstraint activateConstraints:@[[l.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:6], [l.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-6], [l.topAnchor constraintEqualToAnchor:v.topAnchor constant:top], [l.bottomAnchor constraintLessThanOrEqualToAnchor:v.bottomAnchor constant:-MIN(bottom, 4)]]]; return v;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p { [t deselectRowAtIndexPath:p animated:YES]; void (^tap)(void) = objc_getAssociatedObject([t cellForRowAtIndexPath:p], @selector(tap)); if (tap) tap(); }
- (void)tap {}

- (UITableViewCell *)row:(NSString *)title symbol:(NSString *)symbol value:(NSString *)value {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil]; c.backgroundColor = RTCard(); c.textLabel.text = title; c.textLabel.textColor = RTText; c.textLabel.font = RTFont(17, UIFontWeightMedium); c.textLabel.numberOfLines = 2; c.detailTextLabel.text = value; c.detailTextLabel.textColor = RTDim; UIView *on = [UIView new]; on.backgroundColor = RTLine; c.selectedBackgroundView = on;
    if (symbol) {
        CGSize size = CGSizeMake(30, 30); UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]] imageWithTintColor:RTInk renderingMode:UIImageRenderingModeAlwaysOriginal];
        c.imageView.image = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *x) { [RTWheel setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, 30, 30)] fill]; [glyph drawAtPoint:CGPointMake((30 - glyph.size.width) / 2, (30 - glyph.size.height) / 2)]; }];
    }
    return c;
}
- (UITableViewCell *)toggle:(NSString *)title symbol:(NSString *)symbol on:(BOOL)on moved:(void (^)(BOOL))moved { UITableViewCell *c = [self row:title symbol:symbol value:nil]; c.selectionStyle = UITableViewCellSelectionStyleNone; RTSwitch *s = [[RTSwitch alloc] initWithOn:on moved:moved]; s.accessibilityLabel = title; c.accessoryView = s; return c; }
- (UITableViewCell *)option:(NSString *)title symbol:(NSString *)symbol key:(NSString *)key { __weak typeof(self) me = self; return [self toggle:title symbol:symbol on:[RTData.shared on:key] moved:^(BOOL on) { RTSetPref(key, @(on)); [me changed]; }]; }
- (UITableViewCell *)link:(NSString *)title symbol:(NSString *)symbol value:(NSString *)value tap:(void (^)(void))tap { UITableViewCell *c = [self row:title symbol:symbol value:value]; UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold]]]; arrow.tintColor = RTDim; c.accessoryView = arrow; objc_setAssociatedObject(c, @selector(tap), tap, OBJC_ASSOCIATION_COPY_NONATOMIC); return c; }
- (UITableViewCell *)button:(NSString *)title symbol:(NSString *)symbol tap:(void (^)(void))tap { UITableViewCell *c = [self row:title symbol:symbol value:nil]; c.textLabel.textColor = RTWheel; objc_setAssociatedObject(c, @selector(tap), tap, OBJC_ASSOCIATION_COPY_NONATOMIC); return c; }
- (UITableViewCell *)choice:(NSArray<NSString *> *)titles at:(NSInteger)at label:(NSString *)label moved:(void (^)(NSInteger))moved {
    UITableViewCell *c = [self row:nil symbol:nil value:nil]; c.selectionStyle = UITableViewCellSelectionStyleNone; RTSegments *s = [[RTSegments alloc] initWithItems:titles]; s.selectedSegmentIndex = at; s.moved = moved; s.selectedSegmentTintColor = RTWheel; s.backgroundColor = RTLine; [s addTarget:s action:@selector(go) forControlEvents:UIControlEventValueChanged]; s.accessibilityLabel = label;
    [s setTitleTextAttributes:@{ NSForegroundColorAttributeName: RTText, NSFontAttributeName: RTFont(15, UIFontWeightSemibold) } forState:UIControlStateNormal]; [s setTitleTextAttributes:@{ NSForegroundColorAttributeName: RTInk, NSFontAttributeName: RTFont(15, UIFontWeightBold) } forState:UIControlStateSelected];
    UILabel *l = RTText2(label, RTFont(15, UIFontWeightMedium), RTDim); UIStackView *v = [[UIStackView alloc] initWithArrangedSubviews:@[l, s]]; v.axis = UILayoutConstraintAxisVertical; v.spacing = 8; v.translatesAutoresizingMaskIntoConstraints = NO; [c.contentView addSubview:v];
    [NSLayoutConstraint activateConstraints:@[[v.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor constant:16], [v.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor constant:-16], [v.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:12], [v.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-14], [s.heightAnchor constraintEqualToConstant:38]]]; return c;
}
- (void)changed { [RTData.shared loadPrefs]; RTSend(@"reload"); }
- (void)ask:(NSString *)title text:(NSString *)text button:(NSString *)button run:(void (^)(void))run { UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert]; if (run) [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]]; [a addAction:[UIAlertAction actionWithTitle:button style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { if (run) run(); }]]; [self presentViewController:a animated:YES completion:nil]; }
@end

#pragma mark - Main page

@interface RTSettings () <UIColorPickerViewControllerDelegate>
@end
@implementation RTSettings { UIView *_head, *_phone; RTHome *_home; NSTimer *_timer; NSString *_scene; BOOL _filled, _licensed, _checking; NSUInteger _beats; }
- (void)viewDidLoad { _scene = @"home"; [self sampleNotes]; [super viewDidLoad]; [RTData.shared reloadApps]; [RTData.shared reloadReminders]; __weak typeof(self) me = self; RTData.shared.changed = ^{ [me dataChanged]; }; }
- (void)viewDidAppear:(BOOL)a { [super viewDidAppear:a]; __weak typeof(self) me = self; [_timer invalidate]; _timer = [NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *t) { [me beat]; }]; [self beat]; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self bar].title = @"Rotor"; if (_home) [self rebuild]; }
- (void)viewWillDisappear:(BOOL)a { [super viewWillDisappear:a]; [_timer invalidate]; _timer = nil; }
- (void)beat {         // while this page waits for a payment, it looks once a minute
    [_home tick]; BOOL now = RTLicensed(); if (now != _licensed) { [self rebuild]; if (now) [self ask:@"Rotor is activated" text:@"Go to your home screen to use it." button:@"OK" run:nil]; }
#ifndef RT_SIM
    else if (!now && ++_beats % 21 == 0) RTLCheck(nil);
#endif
}
- (void)dataChanged { if (!_filled && RTData.shared.sections) { _filled = YES; [self rebuild]; } else [_home refresh]; }
- (void)sampleNotes {
    NSMutableArray *list = [NSMutableArray new]; NSInteger i = 0;
    for (NSArray *n in @[@[@"net.whatsapp.WhatsApp", @"WhatsApp", @"2 chats waiting"], @[@"com.apple.mobilemail", @"Mail", @"3 unread"], @[@"com.apple.mobilecal", @"Calendar", @"Team call at 17:30"]]) { RTNote *x = [RTNote new]; x.key = n[1]; x.bid = n[0]; x.title = n[1]; x.text = n[2]; x.date = [NSDate dateWithTimeIntervalSinceNow:-420.0 * ++i]; [list addObject:x]; }
    [RTData.shared setValue:list forKey:@"posted"];
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; if (_head && fabs(_head.bounds.size.width - self.view.bounds.size.width) > 1) [self buildHead]; }
- (void)buildHead {        // the real home screen, small
    [_home willMoveToParentViewController:nil]; [_home.view removeFromSuperview]; [_home removeFromParentViewController]; CGFloat k = .4, W = self.view.bounds.size.width, left = MAX(16, W * .06);
    _head = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 932 * k + 34)]; _phone = [[UIView alloc] initWithFrame:CGRectMake(left, 16, 430 * k, 932 * k)]; _phone.layer.cornerRadius = 24; _phone.layer.borderWidth = 2; _phone.layer.borderColor = RTLine.CGColor; _phone.clipsToBounds = YES; _phone.backgroundColor = RTPageBack(); [_head addSubview:_phone];
    _home = [RTHome new]; [self addChildViewController:_home]; UIView *v = _home.view; v.autoresizingMask = 0; v.bounds = CGRectMake(0, 0, 430, 932); v.center = CGPointMake(215 * k, 466 * k); v.transform = CGAffineTransformMakeScale(k, k); v.userInteractionEnabled = NO; v.accessibilityElementsHidden = YES; [_phone addSubview:v]; [_home didMoveToParentViewController:self]; [v layoutIfNeeded]; [_home refresh]; [_home tick]; if (![_scene isEqual:@"home"]) [_home scene:_scene];
    CGFloat x = CGRectGetMaxX(_phone.frame) + 18, w = W - x - 18; UILabel *name = RTText2(@"Rotor", RTFont(34, UIFontWeightHeavy), RTWheel), *text = RTText2(@"Every change shows here and on your home screen right away.", RTFont(15, UIFontWeightRegular), RTDim), *version = RTText2([@"Version " stringByAppendingString:[@RT_VERSION stringByReplacingOccurrencesOfString:@"~" withString:@" "]], RTFont(13, UIFontWeightMedium), RTDim);
    name.frame = CGRectMake(x, 22, w, 42); CGFloat h = ceil([text sizeThatFits:CGSizeMake(w, 300)].height); text.frame = CGRectMake(x, 68, w, h); for (UIView *l in @[name, text, version]) [_head addSubview:l]; CGFloat y = 68 + h + 20; __weak typeof(self) me = self;
    for (NSArray *s in @[@[@"home", @"Home"], @[@"social", @"Spin the dial"], @[@"all", @"All apps"], @[@"tools", @"Quick tools"]]) { NSString *key = s[0]; BOOL on = [_scene isEqual:key]; UIButton *b = RTButton(s[1], nil, 15, on ? RTInk : RTText, ^{ [me showScene:key]; }); b.frame = CGRectMake(x, y, w, 44); b.layer.cornerRadius = 22; b.backgroundColor = on ? RTWheel : RTCard(); [_head addSubview:b]; y += 51; }
    version.frame = CGRectMake(x, CGRectGetMaxY(_phone.frame) - 20, w, 18); self.tableView.tableHeaderView = _head;
}
- (void)showScene:(NSString *)scene { _scene = scene; [self buildHead]; }
- (void)rebuild { RTLoadTheme(); [super rebuild]; [self buildHead]; }
- (void)look { [self changed]; CGPoint at = self.tableView.contentOffset; [UIView transitionWithView:self.view duration:.25 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction animations:^{ [self rebuild]; [self.tableView layoutIfNeeded]; self.tableView.contentOffset = at; } completion:nil]; }

- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; RTData *d = RTData.shared; NSUInteger shown = d.shownSections.count, locked = [[d valueForKey:@"locked"] count]; NSArray *grounds = @[@"tinted", @"black", @"wallpaper"]; NSUInteger ground = [grounds indexOfObject:RTPref(@"background") ?: @"tinted"]; NSString *face = RTTouchID() ? @"Touch ID" : @"Face ID"; _licensed = RTLicensed();
    NSArray *all = @[
        @{ @"rows": @[[self toggle:@"Rotor home screen" symbol:@"circle.grid.cross.fill" on:d.enabled moved:^(BOOL on) { RTSetPref(@"enabled", @(on)); [me changed]; }]], @"note": _licensed ? @"Off brings Apple's home screen back at once." : @"Starts as soon as this iPhone is activated. Until then you can set everything up here." },
        @{ @"title": @"Apps on the dial", @"rows": @[[self link:@"Arrange and add apps" symbol:@"square.grid.2x2.fill" value:[NSString stringWithFormat:@"%lu sections", (unsigned long)shown] tap:^{ [me push:[RTSectionsPage new] title:@"Sections"]; }], [self button:@"Reset apps on the dial" symbol:@"arrow.counterclockwise" tap:^{ [me ask:@"Reset the dial?" text:@"All sections go back to Rotor's own choice of apps." button:@"Reset" run:^{ RTSetPref(@"sections", nil); RTSetPref(@"sets", nil); RTSend(@"reset"); [d resetSections]; [me rebuild]; }]; }]], @"note": @"To take an app off the dial, you can also hold it on the home screen and tap the red button." },
        @{ @"title": @"Look", @"rows": @[[self themes], [self choice:@[@"Tinted", @"Black", @"Wallpaper"] at:ground == NSNotFound ? 0 : ground label:@"Background" moved:^(NSInteger i) { RTSetPref(@"background", grounds[i]); [me look]; }], [self choice:@[@"Line", @"Round", @"Original"] at:d.icons label:@"App icons" moved:^(NSInteger i) { d.icons = i; [me look]; }]] },
        @{ @"title": @"Dial", @"rows": @[[self toggle:@"Dial on the left" symbol:@"hand.point.left.fill" on:d.leftHand moved:^(BOOL on) { d.leftHand = on; [me look]; }], [self option:@"Fade apps in and out" symbol:@"circle.lefthalf.filled" key:@"fade"]] },
        @{ @"title": @"App lock", @"rows": @[[self toggle:[@"Ask for " stringByAppendingString:face] symbol:RTTouchID() ? @"touchid" : @"faceid" on:[d on:@"lockApps"] moved:^(BOOL on) { [me lock:on]; }], [self link:@"Locked apps" symbol:@"lock.fill" value:locked ? @(locked).stringValue : @"None" tap:^{ [me proveThen:^{ [me push:[RTLockedPage new] title:@"Locked apps"]; }]; }]], @"note": [NSString stringWithFormat:@"Locked apps opened from Rotor need %@. If it doesn't match, the app stays closed. Spotlight, the app switcher and notification banners can still open them.", face] },
        @{ @"title": @"Show on Rotor", @"rows": @[[self option:@"Notifications and reminders" symbol:@"bell.fill" key:@"showFeed"], [self option:@"System gauges" symbol:@"gauge" key:@"showGauges"], [self option:@"Next calendar event" symbol:@"calendar" key:@"showEvent"], [self option:@"Settings button" symbol:@"gearshape.fill" key:@"showSettings"]] },
        @{ @"title": @"Hide Apple's items", @"rows": @[[self option:@"App icons and widgets" symbol:@"square.grid.3x3.fill" key:@"hideIcons"], [self option:@"Dock" symbol:@"dock.rectangle" key:@"hideDock"], [self option:@"Page dots and Search button" symbol:@"ellipsis" key:@"hideDots"], [self option:@"Status bar" symbol:@"battery.100" key:@"hideStatusBar"]], @"note": @"Keeps Apple's home screen from flashing or showing through. The status bar is hidden only on the home screen." },
        @{ @"title": @"Help", @"rows": @[[self button:@"Copy log" symbol:@"doc.on.doc.fill" tap:^{ RTSend(@"log"); [me ask:@"Log copied" text:@"Paste it in a message to support. It lists what Rotor found on this iPhone, without your notifications or messages." button:@"OK" run:nil]; }], [self button:@"Respring" symbol:@"arrow.clockwise" tap:^{ RTSend(@"respring"); }]] }];
    NSMutableArray *out = [all mutableCopy]; [out insertObject:[self license] atIndex:_licensed ? out.count : 0]; return out;
}
- (NSString *)deviceID {
#ifdef RT_SIM
    return @"NJ-0000-1111-2222-3333-4444-5555";
#else
    return RTLDeviceID();
#endif
}
- (NSDictionary *)license {
    __weak typeof(self) me = self; NSString *device = [self deviceID]; UITableViewCell *copy = [self link:@"Device ID" symbol:@"iphone" value:device ? [device substringToIndex:7] : @"Not ready" tap:^{ [me copyDevice]; }]; ((UIImageView *)copy.accessoryView).image = [UIImage systemImageNamed:@"doc.on.doc" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightBold]]; [copy.accessoryView sizeToFit]; copy.accessibilityHint = @"Copies it";
    if (_licensed) { UITableViewCell *on = [self row:@"License" symbol:@"checkmark.seal.fill" value:@"Activated"]; on.selectionStyle = UITableViewCellSelectionStyleNone; return @{ @"title": @"License", @"rows": @[on, copy], @"note": @"Yours for good on this iPhone, updates included." }; }
    return @{ @"title": @"Activate Rotor", @"rows": @[[self link:@"Buy license" symbol:@"cart.fill" value:RTLPriceText tap:^{ [me buy]; }], [self button:_checking ? @"Checking…" : @"Check activation" symbol:@"checkmark.seal.fill" tap:^{ [me checkNow]; }], copy], @"note": @"Pay once for this iPhone. Rotor turns on by itself after your PayPal payment arrives. Try the themes and the dial in the preview first." };
}
- (void)copyDevice { NSString *d = [self deviceID]; if (d) UIPasteboard.generalPasteboard.string = d; [self ask:d ? @"Device ID copied" : @"Device ID isn't ready" text:d ?: @"Respring, then open this page again." button:@"OK" run:nil]; }
- (void)buy { NSURL *u = RTLPurchaseURL(); if (![self deviceID]) { [self copyDevice]; return; } [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil]; }
- (void)checkNow {
    if (_checking) return; _checking = YES; [self rebuild]; __weak typeof(self) me = self;
    RTLCheck(^(BOOL active, NSError *e) { [me checked:active error:e]; });
}
- (void)checked:(BOOL)active error:(NSError *)e {
    _checking = NO; [self rebuild];
    if (active) [self ask:@"Rotor is activated" text:@"Go to your home screen to use it." button:@"OK" run:nil]; else if (e) [self ask:@"Couldn't check activation" text:e.localizedDescription button:@"OK" run:nil];
    else [self ask:@"Not activated yet" text:@"If you just paid, give it a few minutes and check again. Otherwise send support your Device ID and PayPal receipt." button:@"OK" run:nil];
}
- (void)changed { [super changed]; [_home refresh]; }
- (void)push:(UIViewController *)page title:(NSString *)title { page.title = title; [self.navigationController pushViewController:page animated:YES]; }

- (UITableViewCell *)themes {
    UITableViewCell *c = [self row:nil symbol:nil value:nil]; c.selectionStyle = UITableViewCellSelectionStyleNone; UIScrollView *s = [UIScrollView new]; s.showsHorizontalScrollIndicator = NO; s.translatesAutoresizingMaskIntoConstraints = NO; [c.contentView addSubview:s]; __weak typeof(self) me = self;
    [NSLayoutConstraint activateConstraints:@[[s.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor], [s.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor], [s.topAnchor constraintEqualToAnchor:c.contentView.topAnchor], [s.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor], [s.heightAnchor constraintEqualToConstant:102]]];
    NSString *now = RTString(RTPref(@"theme")) ?: @"amber"; CGFloat x = 12, at = 0; NSArray *all = [RTThemes() arrayByAddingObject:@[@"custom", @"Custom", RTString(RTPref(@"customColor")) ?: @"ffffff"]];
    for (NSArray *t in all) {
        NSString *key = t[0]; BOOL on = [key isEqual:now], custom = [key isEqual:@"custom"]; UIButton *b = RTButton(nil, on ? @"checkmark" : custom ? @"eyedropper" : nil, 19, RTHex(0x14100a), ^{ if (custom) [me pickColor]; else { RTSetPref(@"theme", key); [me look]; } });
        b.frame = CGRectMake(x + 6, 12, 52, 52); b.layer.cornerRadius = 26; b.backgroundColor = RTFromHex(t[2]); b.imageEdgeInsets = UIEdgeInsetsZero; b.accessibilityLabel = t[1]; if (on) { b.layer.borderWidth = 3; b.layer.borderColor = RTText.CGColor; at = x; } [s addSubview:b];
        UILabel *l = RTText2(t[1], RTFont(13, on ? UIFontWeightBold : UIFontWeightMedium), on ? RTText : RTDim); l.textAlignment = NSTextAlignmentCenter; l.frame = CGRectMake(x, 70, 64, 18); [s addSubview:l]; x += 68;
    }
    s.contentSize = CGSizeMake(x + 8, 102); dispatch_async(dispatch_get_main_queue(), ^{ CGFloat max = s.contentSize.width - s.bounds.size.width; if (max > 0) s.contentOffset = CGPointMake(MAX(0, MIN(max, at - 120)), 0); }); return c;
}
- (void)pickColor { UIColorPickerViewController *p = [UIColorPickerViewController new]; p.supportsAlpha = NO; p.selectedColor = RTWheel; p.delegate = self; p.title = @"Dial color"; [self presentViewController:p animated:YES completion:nil]; }
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)p { [self useColor:p.selectedColor]; }
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)p { [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(useColor:) object:nil]; [NSObject cancelPreviousPerformRequestsWithTarget:self]; [self performSelector:@selector(useColor:) withObject:p.selectedColor afterDelay:.35]; }
- (void)useColor:(UIColor *)c { NSString *hex = RTToHex(c); if ([RTPref(@"theme") isEqual:@"custom"] && [RTPref(@"customColor") isEqual:hex]) return; RTSetPref(@"customColor", hex); RTSetPref(@"theme", @"custom"); [self look]; }

- (void)proveThen:(void (^)(void))go {      // once something is locked, changing the lock needs Face ID or the passcode
    if (![RTData.shared on:@"lockApps"] || ![[RTData.shared valueForKey:@"locked"] count]) { go(); return; }
    LAContext *c = [LAContext new]; NSError *e = nil; if (![c canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&e]) { [self ask:@"App lock" text:@"Set a passcode on this iPhone to change locked apps." button:@"OK" run:nil]; return; }
    [c evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:@"Change locked apps" reply:^(BOOL ok, NSError *error) { dispatch_async(dispatch_get_main_queue(), ^{ if (ok) go(); else [self rebuild]; }); }];
}
- (void)lock:(BOOL)on { void (^set)(void) = ^{ RTSetPref(@"lockApps", @(on)); [self changed]; [self rebuild]; }; if (on) set(); else [self proveThen:set]; }
@end

#pragma mark - Sections

@implementation RTSectionsPage
- (void)viewDidLoad { [super viewDidLoad]; self.tableView.editing = YES; self.tableView.allowsSelectionDuringEditing = YES; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self rebuild]; }
- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; NSMutableArray *rows = [NSMutableArray new];
    for (RTSection *n in RTData.shared.sections) {
        UITableViewCell *c = [self row:n.name symbol:nil value:[NSString stringWithFormat:@"%lu apps", (unsigned long)[RTData.shared appsIn:n].count]]; BOOL fav = [n.key isEqual:@"fav"];
        if (!fav) { NSString *key = n.key; RTSwitch *s = [[RTSwitch alloc] initWithOn:n.on moved:^(BOOL on) { [RTData.shared section:key].on = on; [me save]; }]; s.accessibilityLabel = [@"Show " stringByAppendingString:n.name]; c.editingAccessoryView = s; }
        [rows addObject:c];
    }
    return @[@{ @"title": @"Order on the dial", @"rows": rows, @"note": @"Tap a section to arrange, add or remove its apps, or to rename it. Drag to change the order." }, @{ @"rows": @[[self button:@"Add a section" symbol:@"plus" tap:^{ [me name:nil]; }]] }];
}
- (void)save { [RTData.shared saveSections]; RTSend(@"reload"); }
- (void)name:(RTSection *)n {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:n ? @"Rename section" : @"New section" message:nil preferredStyle:UIAlertControllerStyleAlert]; [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.text = n.name; f.placeholder = @"Name"; f.autocapitalizationType = UITextAutocapitalizationTypeWords; }]; [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]]; __weak UIAlertController *box = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *t = [box.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]; if (!t.length) return; if (t.length > 14) t = [t substringToIndex:14];
        if (n) n.name = t; else { RTSection *s = [RTSection new]; s.key = NSUUID.UUID.UUIDString; s.name = t; s.on = YES; s.bids = [NSMutableArray new]; [RTData.shared.sections addObject:s]; } [self save]; [self rebuild];
    }]]; [self presentViewController:a animated:YES completion:nil];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p { if (p.section == 0) { [t deselectRowAtIndexPath:p animated:YES]; if (p.row >= (NSInteger)RTData.shared.sections.count) return; RTSection *n = RTData.shared.sections[p.row]; RTAppsPage *page = [RTAppsPage new]; page.key = n.key; page.title = n.name; [self.navigationController pushViewController:page animated:YES]; } else [super tableView:t didSelectRowAtIndexPath:p]; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p { return p.section == 0; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p { return p.section == 0; }
- (BOOL)own:(NSIndexPath *)p { return p.section == 0 && RTData.shared.sections[p.row].key.length == 36; }       // sections the user added can be deleted
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)p { return [self own:p] ? UITableViewCellEditingStyleDelete : UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)t shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)p { return [self own:p]; }
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)s forRowAtIndexPath:(NSIndexPath *)p { if (![self own:p]) return; [RTData.shared.sections removeObjectAtIndex:p.row]; [self save]; [self rebuild]; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to { return to.section == 0 ? to : [NSIndexPath indexPathForRow:RTData.shared.sections.count - 1 inSection:0]; }
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to { NSMutableArray *all = RTData.shared.sections; RTSection *n = all[from.row]; [all removeObjectAtIndex:from.row]; [all insertObject:n atIndex:to.row]; [self save]; dispatch_async(dispatch_get_main_queue(), ^{ [self rebuild]; }); }
@end

#pragma mark - Apps in a section

// One group for each ring of the dial, in the order the apps sit there.
@implementation RTAppsPage { NSArray<NSMutableArray *> *_rings; NSArray<NSMutableArray<NSString *> *> *_bids; }
- (RTSection *)section { return [RTData.shared section:self.key]; }
- (void)viewDidLoad { [super viewDidLoad]; self.tableView.editing = YES; self.tableView.allowsSelectionDuringEditing = YES; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self rebuild]; }
- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; RTSection *n = [self section]; NSArray<RTApp *> *apps = n ? [RTData.shared appsIn:n] : @[]; NSMutableArray *groups = [NSMutableArray new], *rings = [NSMutableArray new], *bids = [NSMutableArray new]; NSArray *names = @[@"Closest to your thumb", @"Middle ring", @"Outer ring"]; NSUInteger sizes[3] = { 3, 5, 6 }, at = 0;
    [groups addObject:@{ @"rows": @[[self button:@"Add apps" symbol:@"plus" tap:^{ [me add]; }], [self button:@"Sort A to Z" symbol:@"textformat" tap:^{ [RTData.shared sort:[me section]]; [me save]; [me rebuild]; }], [self button:@"Rename" symbol:@"pencil" tap:^{ [me rename]; }]] }];
    for (NSUInteger g = 0; at < apps.count; g++) {
        NSMutableArray *rows = [NSMutableArray new], *ids = [NSMutableArray new];
        for (NSUInteger i = 0; i < sizes[g % 3] && at < apps.count; i++, at++) {
            RTApp *a = apps[at]; UITableViewCell *c = [self row:a.name symbol:nil value:nil]; c.selectionStyle = UITableViewCellSelectionStyleNone; RTHole *h = [[RTHole alloc] initWithSize:34 back:RTLine tint:RTWheel]; [h showApp:a];
            c.imageView.image = [[[UIGraphicsImageRenderer alloc] initWithSize:h.bounds.size] imageWithActions:^(UIGraphicsImageRendererContext *x) { [h.layer renderInContext:x.CGContext]; }]; [rows addObject:c]; [ids addObject:a.bid];
        }
        [groups addObject:@{ @"title": g < 3 ? names[g] : [NSString stringWithFormat:@"%@, part %lu", names[g % 3], (unsigned long)g / 3 + 1], @"rows": rows }]; [rings addObject:rows]; [bids addObject:ids];
    }
    _rings = rings; _bids = bids; if (!apps.count) [groups addObject:@{ @"rows": @[], @"note": @"No apps here yet." }]; else { NSMutableDictionary *last = [groups.lastObject mutableCopy]; last[@"note"] = apps.count > RT_SLOTS ? @"Drag to reorder. A section with more than 14 apps continues on the next turn of the dial." : @"Drag to reorder. The first three sit closest to your thumb."; groups[groups.count - 1] = last; }
    return groups;
}
- (void)save { RTSend(@"reload"); }
- (void)add { RTAddPage *page = [RTAddPage new]; page.key = self.key; page.title = [@"Add to " stringByAppendingString:[self section].name ?: @"section"]; [self.navigationController pushViewController:page animated:YES]; }
- (void)rename { __weak typeof(self) me = self; UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Rename section" message:nil preferredStyle:UIAlertControllerStyleAlert]; NSString *old = [self section].name; [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.text = old; f.autocapitalizationType = UITextAutocapitalizationTypeWords; }]; [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]]; __weak UIAlertController *box = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { NSString *t = [box.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]; if (!t.length) return; if (t.length > 14) t = [t substringToIndex:14]; [me section].name = t; me.title = t; [RTData.shared saveSections]; [me save]; }]]; [self presentViewController:a animated:YES completion:nil];
}
- (BOOL)app:(NSIndexPath *)p { NSInteger g = p.section - 1; return g >= 0 && g < (NSInteger)_bids.count && p.row < (NSInteger)_bids[g].count; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p { return [self app:p]; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p { return [self app:p]; }
- (NSString *)tableView:(UITableView *)t titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)p { return @"Remove"; }
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)s forRowAtIndexPath:(NSIndexPath *)p { if (![self app:p]) return; [RTData.shared remove:_bids[p.section - 1][p.row] from:[self section]]; [self save]; [self rebuild]; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to { return to.section >= 1 ? to : [NSIndexPath indexPathForRow:0 inSection:1]; }
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSInteger a = from.section - 1, b = to.section - 1; if (![self app:from] || b < 0 || b >= (NSInteger)_rings.count) return;
    id cell = _rings[a][from.row]; NSString *bid = _bids[a][from.row]; [_rings[a] removeObjectAtIndex:from.row]; [_bids[a] removeObjectAtIndex:from.row];      // the table counts these rows itself, so they move first
    NSUInteger row = MIN(to.row, (NSInteger)_rings[b].count); [_rings[b] insertObject:cell atIndex:row]; [_bids[b] insertObject:bid atIndex:row];
    NSUInteger index = row; for (NSInteger i = 0; i < b; i++) index += _bids[i].count; [RTData.shared place:bid from:self.key to:self.key at:index]; [self save];
    dispatch_async(dispatch_get_main_queue(), ^{ CGPoint at = t.contentOffset; [self rebuild]; [t layoutIfNeeded]; t.contentOffset = at; });       // every ring gets its own number of apps back
}
@end

@implementation RTAddPage
- (BOOL)has:(NSString *)bid { return [[RTData.shared section:self.key].bids containsObject:bid]; }
- (void)set:(BOOL)on bid:(NSString *)bid { RTSection *n = [RTData.shared section:self.key]; if (on) [RTData.shared add:bid to:n]; else [RTData.shared remove:bid from:n]; }
- (NSArray<NSString *> *)titles { return @[@"Already there", @"Other apps"]; }
@end

#pragma mark - Locked apps

@interface RTLockedPage () <UISearchBarDelegate>
@end
@implementation RTLockedPage { NSString *_find; }
- (void)viewDidLoad { [super viewDidLoad]; UISearchBar *b = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 320, 56)]; b.searchBarStyle = UISearchBarStyleMinimal; b.placeholder = @"Find an app"; b.delegate = self; b.tintColor = RTWheel; b.searchTextField.textColor = RTText; b.autocapitalizationType = UITextAutocapitalizationTypeNone; self.tableView.tableHeaderView = b; }
- (void)searchBar:(UISearchBar *)b textDidChange:(NSString *)t { _find = t; [self rebuild]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)b { [b resignFirstResponder]; }
- (NSArray<NSDictionary *> *)groups {
    NSMutableArray *on = [NSMutableArray new], *off = [NSMutableArray new]; __weak typeof(self) me = self;
    for (RTApp *a in RTData.shared.apps) {
        if (_find.length && [a.name rangeOfString:_find options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location == NSNotFound) continue;
        BOOL has = [self has:a.bid]; UITableViewCell *c = [self toggle:a.name symbol:nil on:has moved:^(BOOL now) { [me set:now bid:a.bid]; RTSend(@"reload"); }]; RTHole *h = [[RTHole alloc] initWithSize:34 back:RTLine tint:RTWheel]; [h showApp:a];
        c.imageView.image = [[[UIGraphicsImageRenderer alloc] initWithSize:h.bounds.size] imageWithActions:^(UIGraphicsImageRendererContext *x) { [h.layer renderInContext:x.CGContext]; }]; [has ? on : off addObject:c];
    }
    NSMutableArray *out = [NSMutableArray new]; NSArray *titles = [self titles]; if (on.count) [out addObject:@{ @"title": titles[0], @"rows": on }]; if (off.count) [out addObject:@{ @"title": titles[1], @"rows": off }]; return out;
}
- (BOOL)has:(NSString *)bid { return [[RTData.shared valueForKey:@"locked"] containsObject:bid]; }
- (void)set:(BOOL)on bid:(NSString *)bid { [RTData.shared setLocked:on bid:bid]; }
- (NSArray<NSString *> *)titles { return @[@"Locked", @"Not locked"]; }
@end
