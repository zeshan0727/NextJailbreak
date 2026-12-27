// Rotor's settings: a live preview on top, then every option. Changes reach the home screen at once.
#import "RTSettings.h"
#import "../RTLicense.h"
#import <LocalAuthentication/LocalAuthentication.h>

static void RTSend(NSString *what) { CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge CFStringRef)[@RT_DOMAIN "/" stringByAppendingString:what], NULL, NULL, YES); }
static UIColor *RTPageBack(void) { return RTBase; }
static UIColor *RTCard(void) { return RTSolid; }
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
@interface RTSlider : UISlider
@property(nonatomic, copy) void (^moved)(double value, BOOL done);
@end
@implementation RTSlider
- (double)step { return round(self.value * 4) / 4; }
- (void)slide { if (_moved) _moved([self step], NO); }
- (void)stop { self.value = [self step]; if (_moved) _moved([self step], YES); }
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
- (void)viewDidLoad { [super viewDidLoad]; self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag; [self rebuild]; [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(back) name:UIApplicationWillEnterForegroundNotification object:nil]; }
- (void)back { if (!self.view.window || self.presentedViewController) return; [RTData.shared loadPrefs]; [self rebuild]; }      // the dial may have been rearranged meanwhile
- (UINavigationItem *)bar { UIViewController *p = self.parentViewController; return p && ![p isKindOfClass:UINavigationController.class] ? p.navigationItem : self.navigationItem; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self paint]; }
- (void)viewWillDisappear:(BOOL)a { [super viewWillDisappear:a]; self.navigationController.navigationBar.tintColor = nil; }
- (void)paint {
    self.overrideUserInterfaceStyle = RTLightPage() ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark; self.view.backgroundColor = self.tableView.backgroundColor = RTPageBack(); self.view.tintColor = RTWheel;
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
- (UITableViewCell *)toggle:(NSString *)title symbol:(NSString *)symbol on:(BOOL)on moved:(void (^)(BOOL))moved { UITableViewCell *c = [self row:title symbol:symbol value:nil]; c.selectionStyle = UITableViewCellSelectionStyleNone; RTSwitch *s = [[RTSwitch alloc] initWithOn:on moved:moved]; s.accessibilityLabel = title; c.accessoryView = c.editingAccessoryView = s; return c; }
- (UITableViewCell *)option:(NSString *)title symbol:(NSString *)symbol key:(NSString *)key { __weak typeof(self) me = self; return [self toggle:title symbol:symbol on:[RTData.shared on:key] moved:^(BOOL on) { RTSetPref(key, @(on)); [me changed]; }]; }
- (UITableViewCell *)link:(NSString *)title symbol:(NSString *)symbol value:(NSString *)value tap:(void (^)(void))tap { UITableViewCell *c = [self row:title symbol:symbol value:value]; UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold]]]; arrow.tintColor = RTDim; c.accessoryView = c.editingAccessoryView = arrow; objc_setAssociatedObject(c, @selector(tap), tap, OBJC_ASSOCIATION_COPY_NONATOMIC); return c; }
- (UITableViewCell *)button:(NSString *)title symbol:(NSString *)symbol tap:(void (^)(void))tap { UITableViewCell *c = [self row:title symbol:symbol value:nil]; c.textLabel.textColor = RTWheel; objc_setAssociatedObject(c, @selector(tap), tap, OBJC_ASSOCIATION_COPY_NONATOMIC); return c; }
- (UITableViewCell *)choice:(NSArray<NSString *> *)titles at:(NSInteger)at label:(NSString *)label moved:(void (^)(NSInteger))moved {
    UITableViewCell *c = [self row:nil symbol:nil value:nil]; c.selectionStyle = UITableViewCellSelectionStyleNone; RTSegments *s = [[RTSegments alloc] initWithItems:titles]; s.selectedSegmentIndex = at; s.moved = moved; s.selectedSegmentTintColor = RTWheel; s.backgroundColor = RTLine; [s addTarget:s action:@selector(go) forControlEvents:UIControlEventValueChanged]; s.accessibilityLabel = label;
    [s setTitleTextAttributes:@{ NSForegroundColorAttributeName: RTText, NSFontAttributeName: RTFont(15, UIFontWeightSemibold) } forState:UIControlStateNormal]; [s setTitleTextAttributes:@{ NSForegroundColorAttributeName: RTInk, NSFontAttributeName: RTFont(15, UIFontWeightBold) } forState:UIControlStateSelected];
    UILabel *l = RTText2(label, RTFont(15, UIFontWeightMedium), RTDim); UIStackView *v = [[UIStackView alloc] initWithArrangedSubviews:@[l, s]]; v.axis = UILayoutConstraintAxisVertical; v.spacing = 8; v.translatesAutoresizingMaskIntoConstraints = NO; [c.contentView addSubview:v];
    [NSLayoutConstraint activateConstraints:@[[v.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor constant:16], [v.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor constant:-16], [v.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:12], [v.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-14], [s.heightAnchor constraintEqualToConstant:38]]]; return c;
}
- (UITableViewCell *)slider:(NSString *)title from:(double)low to:(double)high at:(double)at moved:(void (^)(double))moved {      // in quarter steps, saved when the finger lifts
    UITableViewCell *c = [self row:nil symbol:nil value:nil]; c.selectionStyle = UITableViewCellSelectionStyleNone; UILabel *name = RTText2(title, RTFont(15, UIFontWeightMedium), RTDim), *value = RTText2(@"", RTFont(15, UIFontWeightBold), RTText); value.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightBold];
    void (^show)(double) = ^(double v) { value.text = v == 1 ? @"Normal" : [NSString stringWithFormat:@"%g× speed", v]; }; show(at); RTSlider *s = [RTSlider new]; s.minimumValue = low; s.maximumValue = high; s.value = at; s.minimumTrackTintColor = RTWheel; s.maximumTrackTintColor = RTLine; s.tintColor = RTDim; s.accessibilityLabel = title;
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]; s.minimumValueImage = [UIImage systemImageNamed:@"tortoise.fill" withConfiguration:size]; s.maximumValueImage = [UIImage systemImageNamed:@"hare.fill" withConfiguration:size];
    s.moved = ^(double v, BOOL done) { show(v); if (done) moved(v); }; [s addTarget:s action:@selector(slide) forControlEvents:UIControlEventValueChanged]; [s addTarget:s action:@selector(stop) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [value setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal]; UIStackView *top = [[UIStackView alloc] initWithArrangedSubviews:@[name, value]], *v = [[UIStackView alloc] initWithArrangedSubviews:@[top, s]]; v.axis = UILayoutConstraintAxisVertical; v.spacing = 6; v.translatesAutoresizingMaskIntoConstraints = NO; [c.contentView addSubview:v];
    [NSLayoutConstraint activateConstraints:@[[v.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor constant:16], [v.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor constant:-16], [v.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:12], [v.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-10]]]; return c;
}
- (void)changed { [RTData.shared loadPrefs]; RTSend(@"reload"); }
- (void)ask:(NSString *)title text:(NSString *)text button:(NSString *)button run:(void (^)(void))run { UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert]; if (run) [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]]; [a addAction:[UIAlertAction actionWithTitle:button style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { if (run) run(); }]]; [self presentViewController:a animated:YES completion:nil]; }
@end

#pragma mark - Pictures of the themes

static NSArray *RTWallColors(void) { NSMutableArray *all = [NSMutableArray new]; for (UIColor *c in RTSampleWall()) [all addObject:(id)c.CGColor]; return all; }
static UIImage *RTStylePicture(NSString *key, CGFloat width) {      // the numbers and three shelves
    NSArray<UIColor *> *c = RTSwatch(key); int glass = (int)[@[@"", @"frosted", @"crystal", @"stained", @"planks"] indexOfObject:key]; if (glass < 0 || glass > 4) glass = 0; BOOL neon = [key isEqual:@"neon"]; CGFloat k = width / 64; CGSize z = CGSizeMake(width, 88 * k); UIBezierPath *(^box)(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) = ^(CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat r) { return [UIBezierPath bezierPathWithRoundedRect:CGRectMake(x * k, y * k, w * k, h * k) cornerRadius:r * k]; };
    return [[[UIGraphicsImageRenderer alloc] initWithSize:z] imageWithActions:^(UIGraphicsImageRendererContext *x) {
        [box(0, 0, 64, 88, 14) addClip]; [c[0] setFill]; UIRectFill(CGRectMake(0, 0, z.width, z.height)); if (glass) { CGColorSpaceRef s = CGColorSpaceCreateDeviceRGB(); CGGradientRef g = CGGradientCreateWithColors(s, (__bridge CFArrayRef)RTWallColors(), NULL); CGContextDrawLinearGradient(x.CGContext, g, CGPointZero, CGPointMake(z.width, z.height), 0); CGGradientRelease(g); CGColorSpaceRelease(s); }
        if (glass) {      // the same wallpaper four times, seen through another glass
            UIColor *(^light)(CGFloat) = ^(CGFloat a) { return [UIColor colorWithWhite:1 alpha:a]; }; NSArray<UIColor *> *panes = @[RTHex(0x2b8eff), RTHex(0x10b8a6), RTHex(0x8a52f0), RTHex(0xd8458f)]; UIColor *smoke = [RTHex(0x0a0e3c) colorWithAlphaComponent:.3]; void (^pane)(UIBezierPath *, int) = ^(UIBezierPath *p, int n) { [glass == RTGlassFrosted ? light(.72) : glass == RTGlassStained ? [panes[n] colorWithAlphaComponent:.86] : smoke setFill]; [p fill]; [light(glass == RTGlassCrystal ? .95 : .6) setStroke]; p.lineWidth = (glass == RTGlassCrystal ? 1.5 : .8) * k; [p stroke]; };
            for (int i = 0; i < 4; i++) pane(box(8 + i * 12.4, 9, 10.8, 15, 3), i);
            for (int i = 0; i < 3; i++) { CGFloat y = 30 + i * 18; if (glass != RTGlassPlanks) pane(box(6, y, 52, 15, 5), i); else { [[RTHex(0xdffff8) colorWithAlphaComponent:.4] setFill]; UIBezierPath *t = [UIBezierPath bezierPath]; [t moveToPoint:CGPointMake(9 * k, (y + 7) * k)]; [t addLineToPoint:CGPointMake(55 * k, (y + 7) * k)]; [t addLineToPoint:CGPointMake(59 * k, (y + 11) * k)]; [t addLineToPoint:CGPointMake(5 * k, (y + 11) * k)]; [t closePath]; [t fill]; [RTHex(0xe6fffa) setFill]; [box(5, y + 11, 54, 3.4, 1) fill]; } [glass == RTGlassFrosted ? [RTHex(0x101a44) colorWithAlphaComponent:.55] : light(.9) setFill]; for (int n = 0; n < 4; n++) [box(10 + n * 11.6, y + (glass == RTGlassPlanks ? 1.6 : 4), 8, glass == RTGlassPlanks ? 8 : 7, 2.4) fill]; } return;
        }
        [c[4] setFill]; for (int i = 0; i < 4; i++) [box(8 + i * 12.4, 9, 10.8, 15, 3) fill];
        for (int i = 0; i < 3; i++) {
            UIBezierPath *shelf = box(6, 30 + i * 18, 52, 15, 5); [c[i + 1] set]; if (neon) { shelf.lineWidth = 1.4 * k; [shelf stroke]; } else [shelf fill];
            UIColor *key = neon ? c[i + 1] : RTReadable(c[i + 1]); [[key colorWithAlphaComponent:.55] setFill]; for (int n = 0; n < 4; n++) [box(10 + n * 11.6, 34 + i * 18, 8, 7, 2.4) fill];
        }
    }];
}

static UIImage *RTLayoutPicture(NSString *key, CGFloat width) {     // a home style in the colors of the theme
    CGFloat k = width / 64; CGSize z = CGSizeMake(width, 88 * k); NSMutableArray<UIColor *> *c = [NSMutableArray new]; for (NSInteger i = 0; i < 4; i++) [c addObject:RTTrail(i, 6)]; UIColor *back = RTBase; UIBezierPath *(^box)(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) = ^(CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat r) { return [UIBezierPath bezierPathWithRoundedRect:CGRectMake(x * k, y * k, w * k, h * k) cornerRadius:r * k]; };
    UIBezierPath *(^line)(NSArray<NSNumber *> *) = ^(NSArray<NSNumber *> *p) { UIBezierPath *b = [UIBezierPath bezierPath]; for (NSUInteger i = 0; i + 1 < p.count; i += 2) { CGPoint q = CGPointMake(p[i].doubleValue * k, p[i + 1].doubleValue * k); if (i) [b addLineToPoint:q]; else [b moveToPoint:q]; } b.lineJoinStyle = kCGLineJoinRound; return b; };
    return [[[UIGraphicsImageRenderer alloc] initWithSize:z] imageWithActions:^(UIGraphicsImageRendererContext *x) {
        [box(0, 0, 64, 88, 14) addClip]; BOOL flaps = [key isEqual:@"flaps"]; [flaps ? c[0] : back setFill]; UIRectFill(CGRectMake(0, 0, z.width, z.height)); UIColor *dark = RTFlapBack();
        if (![key isEqual:@"flaps"]) { [[RTText colorWithAlphaComponent:.85] setFill]; [box(8, 10, 27, 9, 2.5) fill]; }
        if ([key isEqual:@"rings"]) { static const CGFloat r[3] = { 53, 40, 27 }; for (int i = 0; i < 3; i++) { [c[i] setFill]; [[UIBezierPath bezierPathWithArcCenter:CGPointMake(58 * k, 82 * k) radius:r[i] * k startAngle:0 endAngle:2 * M_PI clockwise:YES] fill]; } [back setFill]; [[UIBezierPath bezierPathWithArcCenter:CGPointMake(58 * k, 82 * k) radius:14 * k startAngle:0 endAngle:2 * M_PI clockwise:YES] fill]; }
        else if ([key isEqual:@"shelves"]) for (int i = 0; i < 4; i++) { [c[i] setFill]; [box(6, 26 + i * 14.5, 52, 12, 4) fill]; [[RTReadable(c[i]) colorWithAlphaComponent:.6] setFill]; for (int n = 0; n < 4; n++) [box(10 + n * 11.6, 29 + i * 14.5, 8, 6, 2) fill]; }
        else if ([key isEqual:@"track"]) {
            UIBezierPath *(^run)(int) = ^(int part) { UIBezierPath *b = [UIBezierPath bezierPath]; CGFloat a = 18 * k, e = 46 * k, r = 9 * k; if (part == 0) { [b moveToPoint:CGPointMake(70 * k, 31 * k)]; [b addLineToPoint:CGPointMake(a, 31 * k)]; [b addArcWithCenter:CGPointMake(a, 40 * k) radius:r startAngle:-M_PI_2 endAngle:M_PI_2 clockwise:NO]; } else if (part == 1) { [b moveToPoint:CGPointMake(a, 49 * k)]; [b addLineToPoint:CGPointMake(e, 49 * k)]; [b addArcWithCenter:CGPointMake(e, 58 * k) radius:r startAngle:-M_PI_2 endAngle:M_PI_2 clockwise:YES]; } else { [b moveToPoint:CGPointMake(e, 67 * k)]; [b addLineToPoint:CGPointMake(-6 * k, 67 * k)]; } b.lineWidth = 11 * k; return b; };
            for (int i = 0; i < 3; i++) { [c[i] setStroke]; [run(i) stroke]; } [[RTReadable(c[0]) colorWithAlphaComponent:.6] setFill]; for (int i = 0; i < 9; i++) [[UIBezierPath bezierPathWithArcCenter:CGPointMake((22 + i % 3 * 11) * k, (31 + i / 3 * 18) * k) radius:3 * k startAngle:0 endAngle:2 * M_PI clockwise:YES] fill];
        } else if ([key isEqual:@"lines"]) {
            UIBezierPath *v = line(@[@52, @24, @52, @84]); v.lineWidth = 3.6 * k; [c[3] setStroke]; [v stroke]; for (int i = 0; i < 3; i++) { CGFloat y = 31 + i * 17, b = 26 - i * 7; UIBezierPath *l = line(@[@-2, @(y), @(b), @(y), @(b + 10), @(y + 10), @70, @(y + 10)]); l.lineWidth = 3.6 * k; [c[i] setStroke]; [l stroke]; for (int n = 0; n < 2; n++) { UIBezierPath *s = [UIBezierPath bezierPathWithArcCenter:CGPointMake((n ? 43 : b - 11 + i * 2) * k, (n ? y + 10 : y) * k) radius:3.6 * k startAngle:0 endAngle:2 * M_PI clockwise:YES]; s.lineWidth = 1.8 * k; [back setFill]; [s fill]; [s stroke]; } }
        } else if ([key isEqual:@"pads"]) { for (int i = 0; i < 12; i++) { [i < 4 ? [RTText colorWithAlphaComponent:.3] : c[0] setFill]; [box(6 + i % 4 * 13.3, 25 + i / 4 * 12, 11.6, 10, 3) fill]; } [RTLine setFill]; [box(7, 65, 8, 17, 3) fill]; [box(18, 65, 8, 17, 3) fill]; UIBezierPath *o = box(37, 63, 20, 20, 10); [[RTText colorWithAlphaComponent:.3] setFill]; [o fill]; [RTWheel setFill]; [box(45.6, 65, 2.8, 8, 1.4) fill]; }
        else { [dark setFill]; for (int i = 0; i < 4; i++) [box(7 + i * 12.8, 9, 11, 17, 3) fill]; for (int i = 0; i < 12; i++) [box(7 + i % 4 * 12.8, 32 + i / 4 * 17, 11, 15, 2.6) fill]; [c[0] setFill]; UIRectFill(CGRectMake(0, 17 * k, z.width, 1 * k)); for (int i = 0; i < 3; i++) UIRectFill(CGRectMake(0, (39 + i * 17) * k, z.width, 1 * k)); }
    }];
}

#pragma mark - Main page

@interface RTSettings () <UIColorPickerViewControllerDelegate>
@end
@implementation RTSettings { UIView *_head, *_phone; RTHome *_home; NSTimer *_timer; NSString *_scene, *_seen; BOOL _filled, _licensed, _checking; NSUInteger _beats; }
- (void)viewDidLoad { _scene = @"home"; [self sampleNotes]; [super viewDidLoad]; [RTData.shared reloadApps]; [RTData.shared reloadReminders]; __weak typeof(self) me = self; RTData.shared.changed = ^{ [me dataChanged]; }; }
- (void)viewDidAppear:(BOOL)a { [super viewDidAppear:a]; __weak typeof(self) me = self; [_timer invalidate]; _timer = [NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *t) { [me beat]; }]; [self beat]; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self bar].title = @"Rotor"; if (_home) [self rebuild]; }
- (void)viewWillDisappear:(BOOL)a { [super viewWillDisappear:a]; [_timer invalidate]; _timer = nil; }
- (void)beat {         // while this page waits for a payment, it looks once a minute
    [_home tick]; if (_seen && ![_seen isEqual:RTLook()] && !self.presentedViewController) [self rebuild]; BOOL now = RTLicensed(); if (now != _licensed) { [self rebuild]; if (now) [self ask:@"Rotor is activated" text:@"Go to your home screen to use it." button:@"OK" run:nil]; }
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
    _head = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 932 * k + 34)]; _phone = [[UIView alloc] initWithFrame:CGRectMake(left, 16, 430 * k, 932 * k)]; _phone.layer.cornerRadius = 24; _phone.layer.borderWidth = 2; _phone.layer.borderColor = RTLine.CGColor; _phone.clipsToBounds = YES; _phone.backgroundColor = RTPageBack(); [_head addSubview:_phone]; if (CGColorGetAlpha(RTBack.CGColor) < 1) { CAGradientLayer *wall = [CAGradientLayer layer]; wall.frame = _phone.bounds; wall.colors = RTWallColors(); wall.startPoint = CGPointZero; wall.endPoint = CGPointMake(1, 1); [_phone.layer addSublayer:wall]; }
    _home = [RTHome new]; [self addChildViewController:_home]; UIView *v = _home.view; v.autoresizingMask = 0; v.bounds = CGRectMake(0, 0, 430, 932); v.center = CGPointMake(215 * k, 466 * k); v.transform = CGAffineTransformMakeScale(k, k); v.userInteractionEnabled = NO; v.accessibilityElementsHidden = YES; [_phone addSubview:v]; [_home didMoveToParentViewController:self]; [v layoutIfNeeded]; [_home refresh]; [_home tick]; if (![_scene isEqual:@"home"]) [_home scene:_scene];
    CGFloat x = CGRectGetMaxX(_phone.frame) + 18, w = W - x - 18; UILabel *name = RTText2(@"Rotor", RTFont(34, UIFontWeightHeavy), RTWheel), *text = RTText2(@"Every change shows here and on your home screen right away.", RTFont(15, UIFontWeightRegular), RTDim), *version = RTText2([@"Version " stringByAppendingString:[@RT_VERSION stringByReplacingOccurrencesOfString:@"~" withString:@" "]], RTFont(13, UIFontWeightMedium), RTDim);
    name.frame = CGRectMake(x, 22, w, 42); CGFloat h = ceil([text sizeThatFits:CGSizeMake(w, 300)].height); text.frame = CGRectMake(x, 68, w, h); for (UIView *l in @[name, text, version]) [_head addSubview:l]; CGFloat y = 68 + h + 20; __weak typeof(self) me = self;
    for (NSArray *s in @[@[@"home", @"Home"], @[@"social", RTData.shared.shelves ? [RTData.shared.style isEqual:@"shelves"] ? @"Move the shelves" : @"Move it" : @"Spin the rings"], @[@"all", @"All apps"], @[@"tools", @"Safe"]]) { NSString *key = s[0]; BOOL on = [_scene isEqual:key]; UIButton *b = RTButton(s[1], nil, 15, on ? RTInk : RTText, ^{ if ([key isEqual:@"tools"]) [me proveSafe:^{ [me showScene:key]; }]; else [me showScene:key]; }); b.frame = CGRectMake(x, y, w, 44); b.layer.cornerRadius = 22; b.backgroundColor = on ? RTWheel : RTCard(); [_head addSubview:b]; y += 51; }
    version.frame = CGRectMake(x, CGRectGetMaxY(_phone.frame) - 20, w, 18); self.tableView.tableHeaderView = _head;
}
- (void)showScene:(NSString *)scene { _scene = scene; [self buildHead]; }
- (void)rebuild { RTLoadTheme(); _seen = RTLook(); [super rebuild]; [self buildHead]; }
- (void)look { [self changed]; CGPoint at = self.tableView.contentOffset; [UIView transitionWithView:self.view duration:.25 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction animations:^{ [self rebuild]; [self.tableView layoutIfNeeded]; self.tableView.contentOffset = at; } completion:nil]; }

- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; RTData *d = RTData.shared; NSUInteger shown = d.shownSections.count, locked = [[d valueForKey:@"locked"] count]; NSArray *grounds = @[@"tinted", @"black", @"wallpaper"]; NSUInteger ground = [grounds indexOfObject:RTPref(@"background") ?: @"tinted"]; NSString *face = RTTouchID() ? @"Touch ID" : @"Face ID"; _licensed = RTLicensed();
    NSString *own = @{ @"track": @"First section", @"flaps": @"First section", @"lines": @"Line from top to bottom", @"pads": @"Pads that stay" }[d.style];
    NSArray *all = @[
        @{ @"rows": @[[self toggle:@"Rotor home screen" symbol:@"circle.grid.cross.fill" on:d.enabled moved:^(BOOL on) { RTSetPref(@"enabled", @(on)); [me changed]; }]], @"note": _licensed ? @"Off brings Apple's home screen back at once." : @"Starts as soon as this iPhone is activated. Until then you can set everything up here." },
        [self styleGroup],
        own ? @{ @"title": @"Apps and sections", @"rows": @[[self link:@"Sections and folders" symbol:@"books.vertical.fill" value:[NSString stringWithFormat:@"%lu sections", (unsigned long)d.shelfKeys.count] tap:^{ [me push:[RTShelfPage new] title:@"Sections"]; }], [self link:own symbol:@"pin.fill" value:[RTFixedPage nameOf:d.fixedShelf] tap:^{ [me push:[RTFixedPage new] title:own]; }]], @"note": @"Shelves, Track, Lines, Pads and Flaps share this order. A swipe up from the bottom of the home screen brings you back to the start. Hold an app or folder for its menu, or keep moving to drag it. Drop an app on another one to make a folder." } :
        d.shelves ? @{ @"title": @"Apps on the shelves", @"rows": @[[self link:@"Shelves and folders" symbol:@"books.vertical.fill" value:[NSString stringWithFormat:@"%lu shelves", (unsigned long)d.shelfKeys.count] tap:^{ [me push:[RTShelfPage new] title:@"Shelves"]; }], [self link:@"Fixed shelf" symbol:@"pin.fill" value:[RTFixedPage nameOf:d.fixedShelf] tap:^{ [me push:[RTFixedPage new] title:@"Fixed shelf"]; }], [self option:@"New and recent apps" symbol:@"clock.fill" key:@"showLive"], [self choice:@[@"1", @"2", @"3", @"4", @"5", @"6", @"7", @"8"] at:d.liveRecents - 1 label:@"Recent apps to show" moved:^(NSInteger i) { d.liveRecents = i + 1; [me changed]; }]], @"note": @"The shelf with new and recent apps fills itself: new apps until you open them, for a week at most, then the last ones you opened. The fixed shelf stays at the bottom, next to your thumb, while you move the others up and down. A swipe up from the bottom of the home screen brings all shelves back to this order. On the home screen, hold an app or folder for its menu, or keep moving to drag it. Drop an app on another one to make a folder." } :
        @{ @"title": @"Apps on the rings", @"rows": @[[self link:@"Rings and folders" symbol:@"circle.circle.fill" value:[NSString stringWithFormat:@"%lu sections", (unsigned long)shown] tap:^{ [me push:[RTSectionsPage new] title:@"Rings"]; }], [self button:@"Reset the rings" symbol:@"arrow.counterclockwise" tap:^{ [me ask:@"Reset the rings?" text:@"All sections go back to Rotor's own choice of apps, and your folders are removed." button:@"Reset" run:^{ RTSetPref(@"sections", nil); RTSetPref(@"sets", nil); RTSend(@"reset"); [d resetSections]; [me rebuild]; }]; }]], @"note": @"Choose what sits on each ring, add apps and make folders. On the home screen, hold an app for its menu." },
        [self themeGroup], @{ @"title": @"Classic themes", @"rows": @[[self themes]], @"note": @"One color for everything." },
        @{ @"title": @"Look", @"rows": @[[self choice:@[@"Theme", @"Black", @"Wallpaper"] at:ground == NSNotFound ? 0 : ground label:@"Background" moved:^(NSInteger i) { RTSetPref(@"background", grounds[i]); [me look]; }], [self choice:@[@"Line", @"Round", @"Original"] at:d.icons label:@"App icons" moved:^(NSInteger i) { d.icons = i; [me look]; }]] },
        d.shelves ? @{ @"title": @"Movement", @"rows": @[[self option:@"Swipe up for App Data" symbol:@"arrow.up.circle.fill" key:@"flickUp"], [self option:@"Fade apps in and out" symbol:@"circle.lefthalf.filled" key:@"fade"], [self slider:@"Folder animation" from:.5 to:3 at:d.folderSpeed moved:^(double v) { d.folderSpeed = v; [me changed]; }]], @"note": @"A short, quick swipe up on an app opens App Data, or another tweak that listens to it on Apple's icons. A longer swipe moves the sections." } :
        @{ @"title": @"Dial", @"rows": @[[self toggle:@"Dial on the left" symbol:@"hand.point.left.fill" on:d.leftHand moved:^(BOOL on) { d.leftHand = on; [me look]; }], [self option:@"Swipe up for App Data" symbol:@"arrow.up.circle.fill" key:@"flickUp"], [self option:@"Fade apps in and out" symbol:@"circle.lefthalf.filled" key:@"fade"], [self slider:@"Folder animation" from:.5 to:3 at:d.folderSpeed moved:^(double v) { d.folderSpeed = v; [me changed]; }]], @"note": @"A short, quick swipe up on an app opens App Data, or another tweak that listens to it on Apple's icons. A longer swipe turns the ring." },
        @{ @"title": @"Live indicators", @"rows": @[[self option:@"Show next to the clock" symbol:@"gauge" key:@"showGauges"], [self link:@"Choose indicators" symbol:@"slider.horizontal.3" value:[NSString stringWithFormat:@"%lu of 4", (unsigned long)d.indicators.count] tap:^{ [me push:[RTIndicatorsPage new] title:@"Indicators"]; }]] },
        d.shelves ? @{ @"title": @"Internet speed", @"rows": @[[self option:@"Download and upload" symbol:@"arrow.up.arrow.down" key:@"showSpeed"]], @"note": @"Both speeds and the name of your Wi-Fi or mobile network." } : @{ @"rows": @[] },
        @{ @"title": d.shelves ? @"Behind the clock" : @"In the middle of the dial", @"rows": @[[self link:@"Safe" symbol:@"lock.square.fill" value:nil tap:^{ [me proveSafe:^{ [me push:[RTSafePage new] title:@"Safe"]; }]; }]], @"note": [NSString stringWithFormat:@"%@ to open it. Choose the shortcuts and apps you want there. Apps in the safe show nowhere else on Rotor.", d.shelves ? @"Tap the clock" : @"Tap the middle of the dial"] },
        @{ @"title": @"App lock", @"rows": @[[self toggle:[@"Ask for " stringByAppendingString:face] symbol:RTTouchID() ? @"touchid" : @"faceid" on:[d on:@"lockApps"] moved:^(BOOL on) { [me lock:on]; }], [self link:@"Locked apps" symbol:@"lock.fill" value:locked ? @(locked).stringValue : @"None" tap:^{ [me proveThen:^{ [me push:[RTLockedPage new] title:@"Locked apps"]; }]; }]], @"note": [NSString stringWithFormat:@"Locked apps opened from Rotor need %@. If it doesn't match, the app stays closed. Spotlight, the app switcher and notification banners can still open them.", face] },
        @{ @"title": @"Show on Rotor", @"rows": @[[self option:@"Notifications and reminders" symbol:@"bell.fill" key:@"showFeed"], [self option:@"Next calendar event" symbol:@"calendar" key:@"showEvent"], [self option:@"App names" symbol:@"textformat.abc" key:@"showNames"], [self option:@"Settings button" symbol:@"gearshape.fill" key:@"showSettings"]] },
        @{ @"title": @"Hide Apple's items", @"rows": @[[self option:@"App icons and widgets" symbol:@"square.grid.3x3.fill" key:@"hideIcons"], [self option:@"Dock" symbol:@"dock.rectangle" key:@"hideDock"], [self option:@"Page dots and Search button" symbol:@"ellipsis" key:@"hideDots"], [self option:@"Status bar" symbol:@"battery.100" key:@"hideStatusBar"]], @"note": d.shelves ? @"Keeps Apple's home screen from flashing or showing through. With the status bar hidden, Rotor shows its own on the home screen: battery around the Dynamic Island, both SIMs beside it, and Wi-Fi along the top. Without Wi-Fi you see 4G or 5G. Apps and the lock screen keep Apple's." : @"Keeps Apple's home screen from flashing or showing through. The status bar is hidden only on the home screen." },
        @{ @"title": @"Help", @"rows": @[[self button:@"Copy log" symbol:@"doc.on.doc.fill" tap:^{ RTSend(@"log"); [me ask:@"Log copied" text:@"Paste it in a message to support. It lists what Rotor found on this iPhone, without your notifications or messages." button:@"OK" run:nil]; }], [self button:@"Respring" symbol:@"arrow.clockwise" tap:^{ RTSend(@"respring"); }]] }];
    NSMutableArray *out = [NSMutableArray new]; for (NSDictionary *g in all) if ([g[@"rows"] count]) [out addObject:g]; [out insertObject:[self license] atIndex:_licensed ? out.count : 0]; return out;
}
- (NSDictionary *)themeGroup {
    __weak typeof(self) me = self; NSArray *modes = @[@"off", @"wallpaper", @"time"]; NSUInteger at = [modes indexOfObject:RTPref(@"themeAuto") ?: @"off"]; if (at == NSNotFound) at = 0;
    return @{ @"title": @"Theme", @"rows": @[[self styles], [self choice:@[@"Off", @"Wallpaper", @"Time of day"] at:at label:@"Change colors automatically" moved:^(NSInteger i) { RTSetPref(@"themeAuto", i ? modes[i] : nil); [me look]; }], [self link:@"My colors" symbol:@"paintpalette.fill" value:nil tap:^{ [me push:[RTColorsPage new] title:@"My colors"]; }]],
        @"note": at == 1 ? @"Rotor takes its colors from your wallpaper and changes when you change it. Choosing a theme turns this off." : at == 2 ? @"Pastel from 5, Daylight from 10, Sunset from 16 and Carbon from 20. Choosing a theme turns this off." : @"Swipe the themes for more. In My colors you mix your own." };
}
- (void)use:(NSString *)theme { RTSetPref(@"theme", theme); RTSetPref(@"themeAuto", nil); [self look]; }
- (UITableViewCell *)styles { __weak typeof(self) me = self; return [self pictures:[RTStyles() arrayByAddingObject:@[@"mine", @"My colors"]] now:RTThemeNow() draw:^UIImage *(NSString *key) { return RTStylePicture(key, 64); } pick:^(NSString *key) { [me use:key]; }]; }
- (UITableViewCell *)pictures:(NSArray<NSArray<NSString *> *> *)all now:(NSString *)now draw:(UIImage *(^)(NSString *key))draw pick:(void (^)(NSString *key))pick {      // a row of small pictures to choose from
    UITableViewCell *c = [self row:nil symbol:nil value:nil]; c.selectionStyle = UITableViewCellSelectionStyleNone; UIScrollView *s = [UIScrollView new]; s.showsHorizontalScrollIndicator = NO; s.translatesAutoresizingMaskIntoConstraints = NO; [c.contentView addSubview:s];
    [NSLayoutConstraint activateConstraints:@[[s.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor], [s.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor], [s.topAnchor constraintEqualToAnchor:c.contentView.topAnchor], [s.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor], [s.heightAnchor constraintEqualToConstant:138]]];
    CGFloat x = 14, at = 0; for (NSArray *t in all) {
        NSString *key = t[0]; BOOL on = [key isEqual:now]; UIButton *b = RTButton(nil, nil, 15, RTText, ^{ pick(key); }); b.frame = CGRectMake(x, 14, 64, 88); [b setImage:draw(key) forState:UIControlStateNormal]; b.imageEdgeInsets = UIEdgeInsetsZero; b.layer.cornerRadius = 14; b.layer.borderWidth = on ? 3 : 1; b.layer.borderColor = (on ? RTText : RTLine).CGColor; b.accessibilityLabel = t[1]; b.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0); if (on) at = x; [s addSubview:b];
        UILabel *l = RTText2(t[1], RTFont(13, on ? UIFontWeightBold : UIFontWeightMedium), on ? RTText : RTDim); l.textAlignment = NSTextAlignmentCenter; l.frame = CGRectMake(x - 5, 109, 74, 18); [s addSubview:l]; x += 78;
    }
    s.contentSize = CGSizeMake(x, 138); dispatch_async(dispatch_get_main_queue(), ^{ CGFloat max = s.contentSize.width - s.bounds.size.width; if (max > 0) s.contentOffset = CGPointMake(MAX(0, MIN(max, at - 120)), 0); }); return c;
}
- (NSDictionary *)styleGroup {
    __weak typeof(self) me = self; RTData *d = RTData.shared;
    NSString *about = @""; for (NSArray *s in RTData.styles) if ([s[0] isEqual:d.style]) about = s[2]; NSString *note = [about stringByAppendingString:@" All six use the same apps, folders, theme, locks and indicators. The rings keep an order of their own."];
    return @{ @"title": @"Home style", @"rows": @[[self pictures:RTData.styles now:d.style draw:^UIImage *(NSString *key) { return RTLayoutPicture(key, 64); } pick:^(NSString *key) { d.style = key; [me look]; }]], @"note": note };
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
    NSString *now = RTThemeNow(); CGFloat x = 12, at = 0; NSArray *all = [RTThemes() arrayByAddingObject:@[@"custom", @"Custom", RTString(RTPref(@"customColor")) ?: @"ffffff"]];
    for (NSArray *t in all) {
        NSString *key = t[0]; BOOL on = [key isEqual:now], custom = [key isEqual:@"custom"]; UIButton *b = RTButton(nil, on ? @"checkmark" : custom ? @"eyedropper" : nil, 19, RTHex(0x14100a), ^{ if (custom) [me pickColor]; else [me use:key]; });
        b.frame = CGRectMake(x + 6, 12, 52, 52); b.layer.cornerRadius = 26; b.backgroundColor = RTFromHex(t[2]); b.imageEdgeInsets = UIEdgeInsetsZero; b.accessibilityLabel = t[1]; if (on) { b.layer.borderWidth = 3; b.layer.borderColor = RTText.CGColor; at = x; } [s addSubview:b];
        UILabel *l = RTText2(t[1], RTFont(13, on ? UIFontWeightBold : UIFontWeightMedium), on ? RTText : RTDim); l.textAlignment = NSTextAlignmentCenter; l.frame = CGRectMake(x, 70, 64, 18); [s addSubview:l]; x += 68;
    }
    s.contentSize = CGSizeMake(x + 8, 102); dispatch_async(dispatch_get_main_queue(), ^{ CGFloat max = s.contentSize.width - s.bounds.size.width; if (max > 0) s.contentOffset = CGPointMake(MAX(0, MIN(max, at - 120)), 0); }); return c;
}
- (void)pickColor { UIColorPickerViewController *p = [UIColorPickerViewController new]; p.supportsAlpha = NO; p.selectedColor = RTWheel; p.delegate = self; p.title = @"Dial color"; [self presentViewController:p animated:YES completion:nil]; }
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)p { [self useColor:p.selectedColor]; }
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)p { [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(useColor:) object:nil]; [NSObject cancelPreviousPerformRequestsWithTarget:self]; [self performSelector:@selector(useColor:) withObject:p.selectedColor afterDelay:.35]; }
- (void)useColor:(UIColor *)c { NSString *hex = RTToHex(c); if ([RTThemeNow() isEqual:@"custom"] && [RTPref(@"customColor") isEqual:hex]) return; RTSetPref(@"customColor", hex); [self use:@"custom"]; }

- (void)proveThen:(void (^)(void))go {      // once something is locked, changing the lock needs Face ID or the passcode
    if (![RTData.shared on:@"lockApps"] || ![[RTData.shared valueForKey:@"locked"] count]) { go(); return; }
    LAContext *c = [LAContext new]; NSError *e = nil; if (![c canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&e]) { [self ask:@"App lock" text:@"Set a passcode on this iPhone to change locked apps." button:@"OK" run:nil]; return; }
    [c evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:@"Change locked apps" reply:^(BOOL ok, NSError *error) { dispatch_async(dispatch_get_main_queue(), ^{ if (ok) go(); else [self rebuild]; }); }];
}
- (void)proveSafe:(void (^)(void))go {
    if (![RTData.shared on:@"safeFace"]) { go(); return; } LAContext *c = [LAContext new]; NSError *e = nil; if (![c canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&e]) { go(); return; }      // no passcode on this iPhone: nothing to ask for
    [c evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:@"Open the safe" reply:^(BOOL ok, NSError *error) { if (ok) dispatch_async(dispatch_get_main_queue(), go); }];
}
- (void)lock:(BOOL)on { void (^set)(void) = ^{ RTSetPref(@"lockApps", @(on)); [self changed]; [self rebuild]; }; if (on) set(); else [self proveThen:set]; }
@end

#pragma mark - My colors

@interface RTColorsPage () <UIColorPickerViewControllerDelegate>
@end
@implementation RTColorsPage { UIImageView *_picture; NSString *_key; }
- (void)viewDidLoad {
    UIView *head = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 236)]; _picture = [[UIImageView alloc] initWithFrame:CGRectMake(85, 16, 150, 206)]; _picture.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin; _picture.layer.cornerRadius = 33; _picture.layer.borderWidth = 2; _picture.isAccessibilityElement = NO; [head addSubview:_picture]; self.tableView.tableHeaderView = head; [super viewDidLoad];
}
- (void)rebuild { RTLoadTheme(); _picture.image = RTStylePicture(@"mine", 150); _picture.layer.borderColor = RTLine.CGColor; [super rebuild]; }
- (UITableViewCell *)color:(NSString *)title key:(NSString *)key {
    __weak typeof(self) me = self; UITableViewCell *c = [self link:title symbol:nil value:nil tap:^{ [me pick:key title:title]; }]; UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 44, 30)]; dot.backgroundColor = RTFromHex(RTMyColors()[key]); dot.layer.cornerRadius = 10; dot.layer.borderWidth = 1.5; dot.layer.borderColor = RTDim.CGColor; c.accessoryView = dot; c.accessibilityTraits = UIAccessibilityTraitButton; return c;
}
- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; BOOL shelves = RTData.shared.shelves, on = [RTThemeNow() isEqual:@"mine"]; NSMutableArray *out = [NSMutableArray new]; if (!on) [out addObject:@{ @"rows": @[[self button:@"Use my colors" symbol:@"checkmark" tap:^{ [me set:nil key:nil]; }]], @"note": @"Changing a color below turns them on too." }];
    [out addObject:@{ @"title": @"Colors", @"rows": @[[self color:shelves ? @"Top shelf" : @"Outer ring" key:@"top"], [self color:shelves ? @"Bottom shelf" : @"Inner ring" key:@"low"], [self color:@"Background" key:@"back"], [self color:@"Keys" key:@"keys"]], @"note": @"Everything in between blends from the first color to the second. Text turns light or dark by itself. The background color shows when Look, Background is set to Theme." }];
    UITableViewCell *round = [self toggle:@"Rounded shelves" symbol:@"app.fill" on:[RTMyColors()[@"round"] boolValue] moved:^(BOOL v) { [me set:@(v) key:@"round"]; }], *reset = [self button:@"Reset my colors" symbol:@"arrow.counterclockwise" tap:^{ RTSetPref(@"myColors", nil); [me set:nil key:nil]; }]; [out addObject:@{ @"rows": shelves ? @[round, reset] : @[reset] }]; return out;
}
- (void)set:(id)value key:(NSString *)key { if (key) { NSMutableDictionary *all = [RTMyColors() mutableCopy]; if ([all[key] isEqual:value] && [RTThemeNow() isEqual:@"mine"]) return; all[key] = value; RTSetPref(@"myColors", all); } RTSetPref(@"theme", @"mine"); RTSetPref(@"themeAuto", nil); [self changed]; [self rebuild]; }
- (void)pick:(NSString *)key title:(NSString *)title { _key = key; UIColorPickerViewController *p = [UIColorPickerViewController new]; p.supportsAlpha = NO; p.selectedColor = RTFromHex(RTMyColors()[key]); p.delegate = self; p.title = title; p.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent]; [self presentViewController:p animated:YES completion:nil]; }
- (void)save:(UIColor *)c { [self set:RTToHex(c) key:_key]; }
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)p { [NSObject cancelPreviousPerformRequestsWithTarget:self]; [self save:p.selectedColor]; }
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)p { [NSObject cancelPreviousPerformRequestsWithTarget:self]; [self performSelector:@selector(save:) withObject:p.selectedColor afterDelay:.3]; }
@end

#pragma mark - Sections

static UIImage *RTPicture(NSArray<RTApp *> *apps) {      // up to three app icons, one over the other
    NSUInteger n = MIN(3, apps.count); return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(66, 32)] imageWithActions:^(UIGraphicsImageRendererContext *x) {
        for (NSInteger i = n - 1; i >= 0; i--) { [RTCard() setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(i * 17, 0, 32, 32)] fill]; RTHole *h = [[RTHole alloc] initWithSize:28 back:RTLine tint:RTWheel]; [h showApp:apps[i]]; CGContextSaveGState(x.CGContext); CGContextTranslateCTM(x.CGContext, i * 17 + 2, 2); [h.layer renderInContext:x.CGContext]; CGContextRestoreGState(x.CGContext); }
    }];
}
static NSString *RTCleanName(NSString *t) { t = [t stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; return t.length > 14 ? [t substringToIndex:14] : t; }

@implementation RTPage (Names)
- (void)askName:(NSString *)title now:(NSString *)now then:(void (^)(NSString *name))done {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert]; [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.text = now; f.placeholder = @"Name"; f.autocapitalizationType = UITextAutocapitalizationTypeWords; }]; [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]]; __weak UIAlertController *box = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { NSString *t = RTCleanName(box.textFields.firstObject.text ?: @""); if (t.length) done(t); }]]; [self presentViewController:a animated:YES completion:nil];
}
@end

// Three groups for the three rings, and one for what isn't shown. Rows move freely between them.
@implementation RTSectionsPage { NSArray<NSMutableArray *> *_cells; NSArray<NSMutableArray<NSString *> *> *_keys; }
- (void)viewDidLoad { [super viewDidLoad]; self.tableView.editing = YES; self.tableView.allowsSelectionDuringEditing = YES; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self rebuild]; }
- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; NSMutableArray *cells = [NSMutableArray new], *keys = [NSMutableArray new]; for (int i = 0; i < 4; i++) { [cells addObject:[NSMutableArray new]]; [keys addObject:[NSMutableArray new]]; }
    for (RTSection *n in RTData.shared.sections) {
        NSArray *apps = [RTData.shared appsIn:n]; UITableViewCell *c = [self row:n.name symbol:nil value:n.folder ? [NSString stringWithFormat:@"Folder, %lu", (unsigned long)apps.count] : @(apps.count).stringValue]; c.imageView.image = RTPicture(apps); NSInteger g = n.on ? n.ring : 3; [cells[g] addObject:c]; [keys[g] addObject:n.key];
    }
    _cells = cells; _keys = keys;
    return @[@{ @"rows": @[[self button:@"New folder" symbol:@"folder.badge.plus" tap:^{ [me make:YES]; }], [self button:@"New section" symbol:@"plus" tap:^{ [me make:NO]; }]] },
        @{ @"title": @"Inner ring, closest to your thumb", @"rows": cells[0] }, @{ @"title": @"Middle ring", @"rows": cells[1] }, @{ @"title": @"Outer ring", @"rows": cells[2], @"note": @"Drag a section or folder to another ring. Tap it to choose its apps, rename it or make it a folder." },
        @{ @"title": @"Not shown", @"rows": cells[3], @"note": @"Drag here what you don’t want on the wheel." }];
}
- (void)save { [RTData.shared saveSections]; RTSend(@"reload"); }
- (void)make:(BOOL)folder { __weak typeof(self) me = self; [self askName:folder ? @"New folder" : @"New section" now:nil then:^(NSString *name) { RTSection *n = [RTData.shared makeSection:name folder:folder]; [me save]; [me rebuild]; [me openKey:n.key]; }]; }
- (void)openKey:(NSString *)key { RTSection *n = [RTData.shared section:key]; if (!n) return; RTAppsPage *page = [RTAppsPage new]; page.key = key; page.title = n.name; [self.navigationController pushViewController:page animated:YES]; }
- (BOOL)has:(NSIndexPath *)p { NSInteger g = p.section - 1; return g >= 0 && g < (NSInteger)_keys.count && p.row < (NSInteger)_keys[g].count; }
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p { if ([self has:p]) { [t deselectRowAtIndexPath:p animated:YES]; [self openKey:_keys[p.section - 1][p.row]]; } else [super tableView:t didSelectRowAtIndexPath:p]; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p { return [self has:p]; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p { return [self has:p]; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)p { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)t shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)p { return NO; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to {
    if (to.section < 1) return [NSIndexPath indexPathForRow:0 inSection:1]; return to.section == 4 && [self has:from] && [_keys[from.section - 1][from.row] isEqual:@"fav"] ? from : to;      // Favorites stays, because the stars in All apps fill it
}
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSInteger a = from.section - 1, b = to.section - 1; if (![self has:from] || b < 0 || b >= (NSInteger)_keys.count) return; id cell = _cells[a][from.row]; NSString *key = _keys[a][from.row]; [_cells[a] removeObjectAtIndex:from.row]; [_keys[a] removeObjectAtIndex:from.row];      // the table counts these rows itself, so they move first
    NSUInteger row = MIN(to.row, (NSInteger)_keys[b].count); [_cells[b] insertObject:cell atIndex:row]; [_keys[b] insertObject:key atIndex:row]; NSMutableArray<RTSection *> *all = RTData.shared.sections, *order = [NSMutableArray new];
    for (NSInteger g = 0; g < 4; g++) for (NSString *k in _keys[g]) { RTSection *n = [RTData.shared section:k]; if (!n) continue; if (g < 3) n.ring = g; n.on = g < 3; [order addObject:n]; } for (RTSection *n in all) if (![order containsObject:n]) [order addObject:n];
    [all setArray:order]; [self save];
}
@end

#pragma mark - Shelves

// The shelves from top to bottom, the folders on the Folders shelf, and what isn't shown.
@implementation RTShelfPage { NSArray<NSMutableArray *> *_cells; NSArray<NSMutableArray<NSString *> *> *_keys; }
- (void)viewDidLoad { [super viewDidLoad]; self.tableView.editing = YES; self.tableView.allowsSelectionDuringEditing = YES; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self rebuild]; }
- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; RTData *d = RTData.shared; NSMutableArray *cells = [NSMutableArray new], *keys = [NSMutableArray new]; for (int i = 0; i < 3; i++) { [cells addObject:[NSMutableArray new]]; [keys addObject:[NSMutableArray new]]; }
    void (^put)(NSInteger, RTSection *) = ^(NSInteger g, RTSection *n) { NSArray *apps = [d appsIn:n]; UITableViewCell *c = [me row:n.name symbol:nil value:g == 2 && n.folder ? @"Folder" : g == 1 && [d shelfOf:n] ? [@"On " stringByAppendingString:[d shelfOf:n].name] : @(apps.count).stringValue]; c.imageView.image = RTPicture(apps); [cells[g] addObject:c]; [keys[g] addObject:n.key]; };
    for (NSString *k in d.shelfKeys) { BOOL live = [k isEqual:RTLiveShelf]; if (!live && ![k isEqual:RTFolderShelf]) { put(0, [d section:k]); continue; } UITableViewCell *c = [self row:live ? @"New and recent" : @"Folders" symbol:live ? @"clock.fill" : @"folder.fill" value:live ? @"Automatic" : nil]; c.selectionStyle = UITableViewCellSelectionStyleNone; [cells[0] addObject:c]; [keys[0] addObject:k]; }
    for (RTSection *n in d.sections) if (!n.on) put(2, n); else if (n.folder) put(1, n); _cells = cells; _keys = keys;
    return @[@{ @"rows": @[[self button:@"New folder" symbol:@"folder.badge.plus" tap:^{ [me make:YES]; }], [self button:@"New shelf" symbol:@"plus" tap:^{ [me make:NO]; }]] },
        @{ @"title": @"Shelves, top to bottom", @"rows": cells[0], @"note": ![d.fixedShelf isEqual:@"none"] ? @"Drag to change the order. Tap a shelf to choose its apps or rename it. The fixed shelf stays at the bottom, wherever it is in this list." : @"Drag to change the order. Tap a shelf to choose its apps or rename it." },
        @{ @"title": @"Folders", @"rows": cells[1], @"note": [cells[1] count] ? @"Tap a folder to choose its apps. On the home screen you can drag it to any shelf." : @"No folders yet. On the home screen, drag an app onto another one to make a folder." },
        @{ @"title": @"Not shown", @"rows": cells[2], @"note": @"Drag a shelf or folder here to hide it. This hides it on the rings too." }];
}
- (void)make:(BOOL)folder { __weak typeof(self) me = self; [self askName:folder ? @"New folder" : @"New shelf" now:nil then:^(NSString *name) { RTSection *n = [RTData.shared makeSection:name folder:folder]; RTSend(@"reload"); [me rebuild]; [me openKey:n.key]; }]; }
- (void)openKey:(NSString *)key { RTSection *n = [RTData.shared section:key]; if (!n) return; RTAppsPage *page = [RTAppsPage new]; page.key = key; page.title = n.name; [self.navigationController pushViewController:page animated:YES]; }
- (NSString *)keyAt:(NSIndexPath *)p { NSInteger g = p.section - 1; return g >= 0 && g < (NSInteger)_keys.count && p.row < (NSInteger)_keys[g].count ? _keys[g][p.row] : nil; }
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p { NSString *k = [self keyAt:p]; if (k) { [t deselectRowAtIndexPath:p animated:YES]; [self openKey:k]; } else [super tableView:t didSelectRowAtIndexPath:p]; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p { return [self keyAt:p] != nil; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p { return [self keyAt:p] != nil; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)p { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)t shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)p { return NO; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to {
    NSString *k = [self keyAt:from]; BOOL folder = [RTData.shared section:k].folder, stays = [k isEqual:@"fav"] || [k isEqual:RTFolderShelf] || [k isEqual:RTLiveShelf]; NSInteger home = folder ? 2 : 1; return to.section == home || (to.section == 3 && !stays) ? to : from;      // folders stay among folders, Favorites always shows
}
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSString *key = [self keyAt:from]; NSInteger a = from.section - 1, b = to.section - 1; if (!key || b < 0 || b > 2) return; id cell = _cells[a][from.row]; [_cells[a] removeObjectAtIndex:from.row]; [_keys[a] removeObjectAtIndex:from.row]; NSUInteger row = MIN(to.row, (NSInteger)_keys[b].count); [_cells[b] insertObject:cell atIndex:row]; [_keys[b] insertObject:key atIndex:row];
    RTData *d = RTData.shared; RTSection *n = [d section:key]; BOOL on = b < 2; if (n && n.on != on) { n.on = on; [d saveSections]; }
    if (b == 1 || a == 1) { NSMutableArray<RTSection *> *order = [NSMutableArray new]; for (NSString *k in _keys[1]) { RTSection *f = [d section:k]; if (f) [order addObject:f]; } NSUInteger at = 0; for (NSUInteger i = 0; i < d.sections.count && at < order.count; i++) if ([order containsObject:d.sections[i]]) d.sections[i] = order[at++]; [d saveSections]; }      // folders trade places among themselves
    d.shelfKeys = _keys[0]; RTSend(@"reload"); if (a != b) dispatch_async(dispatch_get_main_queue(), ^{ [self rebuild]; });
}
@end

@implementation RTFixedPage
+ (NSString *)nameOf:(NSString *)key { return [key isEqual:RTFolderShelf] ? @"Folders" : [RTData.shared section:key].name ?: @"None"; }
- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; RTData *d = RTData.shared; NSMutableArray *rows = [NSMutableArray new]; NSString *now = [d.shelfKeys containsObject:d.fixedShelf] ? d.fixedShelf : @"none";
    for (NSString *key in [d.shelfKeys arrayByAddingObject:@"none"]) { if ([key isEqual:RTLiveShelf]) continue; BOOL on = [key isEqual:now]; UITableViewCell *c = [self link:[RTFixedPage nameOf:key] symbol:nil value:nil tap:^{ RTData.shared.fixedShelf = key; [me changed]; [me rebuild]; }]; UIImageView *mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold]]]; mark.tintColor = RTWheel; c.accessoryView = on ? mark : nil; c.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0); [rows addObject:c]; }
    return @[@{ @"title": [RTData.shared.style isEqual:@"shelves"] ? @"This shelf stays at the bottom" : @"Choose a section", @"rows": rows, @"note": @{ @"track": @"The belt starts with it.", @"flaps": @"The board starts with it.", @"lines": @"It crosses all other lines, so it is always in reach.", @"pads": @"Its first four apps stay on top. The others are on the knob." }[RTData.shared.style] ?: @"It never moves up or down. You can still swipe it sideways." }];
}
@end

#pragma mark - Live indicators

@interface RTPickSheet : UIViewController       // "Replace which one?", in Rotor's colors
@property(nonatomic, copy) NSString *name;
@property(nonatomic, copy) void (^picked)(NSString *key);
@end
@implementation RTPickSheet { UIView *_card; }
- (instancetype)init { if ((self = [super init])) { self.modalPresentationStyle = UIModalPresentationOverFullScreen; self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve; } return self; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:.6]; __weak typeof(self) me = self; UIButton *back = RTButton(nil, nil, 15, RTText, ^{ [me close]; }); back.frame = self.view.bounds; back.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; back.accessibilityLabel = @"Cancel"; [self.view addSubview:back];
    UILabel *head = RTText2(@"Replace which one?", RTFont(22, UIFontWeightBold), RTText), *text = RTText2([NSString stringWithFormat:@"Four indicators fit at a time. %@ takes the place you choose.", self.name], RTFont(16, UIFontWeightRegular), RTDim); head.textAlignment = text.textAlignment = NSTextAlignmentCenter;
    UIStackView *list = [[UIStackView alloc] initWithArrangedSubviews:@[head, text]]; list.axis = UILayoutConstraintAxisVertical; list.spacing = 8; [list setCustomSpacing:18 afterView:text]; NSUInteger place = 0;
    for (NSString *key in RTData.shared.indicators) {
        RTMeter *k = [RTMeter key:key]; UIButton *b = RTButton(k.name, k.symbol, 17, RTText, ^{ [me choose:key]; }); b.backgroundColor = RTLine; b.layer.cornerRadius = 25; b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading; b.contentEdgeInsets = UIEdgeInsetsMake(0, 20, 0, 20); [b.heightAnchor constraintEqualToConstant:50].active = YES;
        UILabel *n = RTText2([NSString stringWithFormat:@"Place %lu", (unsigned long)++place], RTFont(15, UIFontWeightMedium), RTDim); n.translatesAutoresizingMaskIntoConstraints = NO; [b addSubview:n]; [NSLayoutConstraint activateConstraints:@[[n.trailingAnchor constraintEqualToAnchor:b.trailingAnchor constant:-20], [n.centerYAnchor constraintEqualToAnchor:b.centerYAnchor]]]; [list addArrangedSubview:b];
    }
    UIButton *keep = RTButton(@"Cancel", nil, 17, RTWheel, ^{ [me close]; }); [keep.heightAnchor constraintEqualToConstant:48].active = YES; [list addArrangedSubview:keep];
    _card = [UIView new]; _card.backgroundColor = RTCard(); _card.layer.cornerRadius = 30; _card.layer.borderWidth = 1.5; _card.layer.borderColor = RTLine.CGColor; _card.translatesAutoresizingMaskIntoConstraints = list.translatesAutoresizingMaskIntoConstraints = NO; [_card addSubview:list]; [self.view addSubview:_card]; NSLayoutConstraint *wide = [_card.widthAnchor constraintEqualToAnchor:self.view.widthAnchor constant:-24]; wide.priority = 900;
    [NSLayoutConstraint activateConstraints:@[wide, [_card.widthAnchor constraintLessThanOrEqualToConstant:460], [_card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor], [_card.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-8], [list.topAnchor constraintEqualToAnchor:_card.topAnchor constant:24], [list.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:18], [list.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-18], [list.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-10]]];
}
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; _card.transform = CGAffineTransformMakeTranslation(0, 320); [UIView animateWithDuration:.38 delay:0 usingSpringWithDamping:.84 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_card.transform = CGAffineTransformIdentity; } completion:nil]; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)choose:(NSString *)key { if (self.picked) self.picked(key); [self close]; }
@end

@implementation RTIndicatorsPage { NSMutableArray *_cells; NSMutableArray<NSString *> *_keys; }
- (void)viewDidLoad { [super viewDidLoad]; self.tableView.editing = YES; self.tableView.allowsSelectionDuringEditing = YES; }
- (UITableViewCell *)cell:(RTMeter *)k about:(NSString *)about {
    UITableViewCell *c = [self row:nil symbol:k.symbol value:nil]; NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:k.name attributes:@{ NSFontAttributeName: RTFont(17, UIFontWeightMedium), NSForegroundColorAttributeName: RTText }];
    [t appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\n" stringByAppendingString:about] attributes:@{ NSFontAttributeName: RTFont(13, UIFontWeightRegular), NSForegroundColorAttributeName: RTDim }]]; c.textLabel.attributedText = t; c.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", k.name, about]; return c;
}
- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; RTData *d = RTData.shared; _cells = [NSMutableArray new]; _keys = [d.indicators mutableCopy]; NSMutableArray *free = [NSMutableArray new], *gone = [NSMutableArray new]; UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold];
    for (NSString *key in _keys) { RTMeter *k = [RTMeter key:key]; UITableViewCell *c = [self cell:k about:[d.missing containsObject:key] ? @"Not on this iPhone, so it stays hidden" : k.about]; c.selectionStyle = UITableViewCellSelectionStyleNone; [_cells addObject:c]; }
    for (RTMeter *k in RTMeter.all) {
        if ([_keys containsObject:k.key]) continue; BOOL no = [d.missing containsObject:k.key]; UITableViewCell *c = [self cell:k about:no ? @"Not on this iPhone" : k.about]; [no ? gone : free addObject:c]; if (no) { c.selectionStyle = UITableViewCellSelectionStyleNone; c.contentView.alpha = .45; continue; }
        UIImageView *plus = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"plus" withConfiguration:size]]; plus.tintColor = RTWheel; c.accessoryView = c.editingAccessoryView = plus; c.accessibilityTraits = UIAccessibilityTraitButton; NSString *key = k.key; objc_setAssociatedObject(c, @selector(tap), ^{ [me add:key]; }, OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    NSUInteger n = _keys.count; [free addObjectsFromArray:gone];
    return @[@{ @"title": [NSString stringWithFormat:@"On the home screen, %lu of 4", (unsigned long)n], @"rows": _cells, @"note": n == 4 ? @"Drag to change the order. Tap one below to put it in place of another." : n ? @"Drag to change the order. Tap one below to add it." : @"None yet. Tap one below to add it." }, @{ @"title": @"Available", @"rows": free }];
}
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)p { return 60; }
- (void)keep:(NSArray<NSString *> *)keys { RTData.shared.indicators = keys; RTSend(@"reload"); }
- (void)add:(NSString *)key {
    if (_keys.count < 4) { [self keep:[_keys arrayByAddingObject:key]]; [self refresh]; return; }
    __weak typeof(self) me = self; RTPickSheet *s = [RTPickSheet new]; s.name = [RTMeter key:key].name; s.picked = ^(NSString *old) { [me put:key over:old]; }; [self presentViewController:s animated:YES completion:nil];
}
- (void)put:(NSString *)key over:(NSString *)old { NSMutableArray *now = [_keys mutableCopy]; NSUInteger i = [now indexOfObject:old]; if (i == NSNotFound || [now containsObject:key]) return; now[i] = key; [self keep:now]; [self refresh]; }
- (void)refresh { [UIView transitionWithView:self.tableView duration:.25 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction animations:^{ [self rebuild]; } completion:nil]; }
- (BOOL)mine:(NSIndexPath *)p { return p.section == 0 && p.row < (NSInteger)_keys.count; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p { return [self mine:p]; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p { return [self mine:p]; }
- (NSString *)tableView:(UITableView *)t titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)p { return @"Remove"; }
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)s forRowAtIndexPath:(NSIndexPath *)p { if (![self mine:p]) return; NSMutableArray *now = [_keys mutableCopy]; [now removeObjectAtIndex:p.row]; [self keep:now]; [self rebuild]; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to { return to.section == 0 ? to : [NSIndexPath indexPathForRow:_keys.count - 1 inSection:0]; }
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    if (![self mine:from]) return; id cell = _cells[from.row]; NSString *key = _keys[from.row]; [_cells removeObjectAtIndex:from.row]; [_keys removeObjectAtIndex:from.row]; NSUInteger row = MIN(to.row, (NSInteger)_keys.count); [_cells insertObject:cell atIndex:row]; [_keys insertObject:key atIndex:row]; [self keep:_keys.copy];
}
@end

#pragma mark - Apps in a section or folder

@implementation RTAppsPage { NSMutableArray *_cells; NSMutableArray<NSString *> *_bids; }
- (RTSection *)section { return [RTData.shared section:self.key]; }
- (void)viewDidLoad { [super viewDidLoad]; self.tableView.editing = YES; self.tableView.allowsSelectionDuringEditing = YES; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self rebuild]; }
- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; RTSection *n = [self section]; if (!n) return @[]; _cells = [NSMutableArray new]; _bids = [NSMutableArray new]; NSString *what = n.folder ? @"folder" : @"section";
    for (RTApp *a in [RTData.shared appsIn:n]) {
        UITableViewCell *c = [self row:a.name symbol:nil value:nil]; c.selectionStyle = UITableViewCellSelectionStyleNone; RTHole *h = [[RTHole alloc] initWithSize:34 back:RTLine tint:RTWheel]; [h showApp:a];
        c.imageView.image = [[[UIGraphicsImageRenderer alloc] initWithSize:h.bounds.size] imageWithActions:^(UIGraphicsImageRendererContext *x) { [h.layer renderInContext:x.CGContext]; }]; [_cells addObject:c]; [_bids addObject:a.bid];
    }
    NSMutableArray *out = [@[
        @{ @"rows": @[[self toggle:@"Show as a folder" symbol:@"folder.fill" on:n.folder moved:^(BOOL on) { [me section].folder = on; [me keep]; [me rebuild]; }], [self link:@"Name" symbol:@"pencil" value:n.name tap:^{ [me rename]; }], [self choice:@[@"Inner", @"Middle", @"Outer"] at:n.ring label:@"Ring" moved:^(NSInteger i) { RTSection *s = [me section]; s.ring = i; s.on = YES; [me keep]; }]], @"note": n.folder ? @"It sits on the ring as one icon and opens as a wheel of its own." : @"Its apps sit on the ring next to each other." },
        @{ @"rows": @[[self button:@"Add apps" symbol:@"plus" tap:^{ [me add]; }], [self button:@"Sort A to Z" symbol:@"textformat" tap:^{ [RTData.shared sort:[me section]]; RTSend(@"reload"); [me rebuild]; }]] },
        @{ @"title": @"Apps", @"rows": _cells, @"note": _cells.count ? @"Drag to reorder." : @"No apps here yet." }] mutableCopy];
    if (![n.key isEqual:@"fav"]) [out addObject:@{ @"rows": @[[self button:[@"Delete this " stringByAppendingString:what] symbol:@"trash.fill" tap:^{ [me erase]; }]], @"note": @"The apps themselves stay on your iPhone." }]; return out;
}
- (void)keep { [RTData.shared saveSections]; RTSend(@"reload"); }
- (void)add { RTAddPage *page = [RTAddPage new]; page.key = self.key; page.title = [@"Add to " stringByAppendingString:[self section].name ?: @"section"]; [self.navigationController pushViewController:page animated:YES]; }
- (void)rename { __weak typeof(self) me = self; [self askName:@"Rename" now:[self section].name then:^(NSString *name) { [me section].name = name; me.title = name; [me keep]; [me rebuild]; }]; }
- (void)erase {
    RTSection *n = [self section]; if (!n) return; __weak typeof(self) me = self; NSString *key = self.key;
    [self ask:[NSString stringWithFormat:@"Delete “%@”?", n.name] text:@"Its apps stay on your iPhone and in All apps." button:@"Delete" run:^{ RTSection *old = [RTData.shared section:key]; if (old) [RTData.shared.sections removeObject:old]; [me keep]; [me.navigationController popViewControllerAnimated:YES]; }];
}
- (BOOL)app:(NSIndexPath *)p { return p.section == 2 && p.row < (NSInteger)_bids.count; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p { return [self app:p]; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p { return [self app:p]; }
- (NSString *)tableView:(UITableView *)t titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)p { return @"Take out"; }
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)s forRowAtIndexPath:(NSIndexPath *)p { if (![self app:p]) return; [RTData.shared remove:_bids[p.row] from:[self section]]; RTSend(@"reload"); [self rebuild]; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to { return to.section == 2 ? to : [NSIndexPath indexPathForRow:to.section < 2 ? 0 : _bids.count - 1 inSection:2]; }
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    if (![self app:from]) return; id cell = _cells[from.row]; NSString *bid = _bids[from.row]; [_cells removeObjectAtIndex:from.row]; [_bids removeObjectAtIndex:from.row]; NSUInteger row = MIN(to.row, (NSInteger)_bids.count); [_cells insertObject:cell atIndex:row]; [_bids insertObject:bid atIndex:row]; [RTData.shared place:bid from:self.key to:self.key at:row]; RTSend(@"reload");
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
    for (RTApp *a in [self apps]) {
        if (_find.length && [a.name rangeOfString:_find options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location == NSNotFound) continue;
        BOOL has = [self has:a.bid]; UITableViewCell *c = [self toggle:a.name symbol:nil on:has moved:^(BOOL now) { [me set:now bid:a.bid]; RTSend(@"reload"); }]; RTHole *h = [[RTHole alloc] initWithSize:34 back:RTLine tint:RTWheel]; [h showApp:a];
        c.imageView.image = [[[UIGraphicsImageRenderer alloc] initWithSize:h.bounds.size] imageWithActions:^(UIGraphicsImageRendererContext *x) { [h.layer renderInContext:x.CGContext]; }]; [has ? on : off addObject:c];
    }
    NSMutableArray *out = [NSMutableArray new]; NSArray *titles = [self titles]; if (on.count) [out addObject:@{ @"title": titles[0], @"rows": on }]; if (off.count) [out addObject:@{ @"title": titles[1], @"rows": off }]; return out;
}
- (NSArray<RTApp *> *)apps { return RTData.shared.apps; }
- (BOOL)has:(NSString *)bid { return [[RTData.shared valueForKey:@"locked"] containsObject:bid]; }
- (void)set:(BOOL)on bid:(NSString *)bid { [RTData.shared setLocked:on bid:bid]; }
- (NSArray<NSString *> *)titles { return @[@"Locked", @"Not locked"]; }
@end

#pragma mark - The safe

static UIImage *RTRowPicture(RTApp *a) { RTHole *h = [[RTHole alloc] initWithSize:34 back:RTLine tint:RTWheel]; [h showApp:a]; return [[[UIGraphicsImageRenderer alloc] initWithSize:h.bounds.size] imageWithActions:^(UIGraphicsImageRendererContext *x) { [h.layer renderInContext:x.CGContext]; }]; }

@implementation RTSafePage { NSMutableArray *_cells; NSMutableArray<NSString *> *_keys; }
- (void)viewDidLoad { [super viewDidLoad]; self.tableView.editing = YES; self.tableView.allowsSelectionDuringEditing = YES; [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(leave) name:UIApplicationDidEnterBackgroundNotification object:nil]; }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self rebuild]; }
- (void)leave { UINavigationController *n = self.navigationController; NSUInteger i = [n.viewControllers indexOfObject:self]; if (i != NSNotFound && i) [n popToViewController:n.viewControllers[i - 1] animated:NO]; }      // Settings doesn't stay open on it
- (UITableViewCell *)cell:(NSString *)key {
    RTData *d = RTData.shared; UITableViewCell *c = nil;
    if ([key hasPrefix:@"app:"]) { RTApp *a = [d safeApp:[key substringFromIndex:4]]; c = [self row:a.name ?: @"App that was deleted" symbol:a ? nil : @"questionmark" value:nil]; if (a) c.imageView.image = RTRowPicture(a); }
    else if ([key hasPrefix:@"run:"]) c = [self row:[key substringFromIndex:4] symbol:@"square.stack.3d.up.fill" value:@"Shortcut"];
    else if ([key hasPrefix:@"url:"]) c = [self row:[[key substringFromIndex:4] componentsSeparatedByString:@"|"].firstObject symbol:@"link" value:@"Link"];
    else for (NSArray<NSString *> *t in RTData.tools) if ([t[0] isEqual:key]) c = [self row:t[1] symbol:t[2] value:[key isEqual:@"hand"] && d.shelves ? @"Rings only" : nil];
    c.selectionStyle = UITableViewCellSelectionStyleNone; return c;
}
- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; RTData *d = RTData.shared; _cells = [NSMutableArray new]; _keys = [NSMutableArray new]; for (NSString *k in d.safeKeys) { UITableViewCell *c = [self cell:k]; if (c) { [_cells addObject:c]; [_keys addObject:k]; } }
    NSString *face = RTTouchID() ? @"Touch ID" : @"Face ID";
    return @[@{ @"rows": @[[self link:@"Add apps" symbol:@"plus.app.fill" value:nil tap:^{ [me open:[RTSafeAppsPage new] title:@"Apps in the safe"]; }], [self link:@"Add shortcuts" symbol:@"plus" value:nil tap:^{ [me open:[RTSafeKeysPage new] title:@"Shortcuts"]; }]] },
        @{ @"title": @"In the safe", @"rows": _cells, @"note": !_cells.count ? @"Empty. Add apps or shortcuts above." : d.shelves ? @"Drag to change the order. Seven fit over the clock; with more, the last key turns the page." : @"Drag to change the order. Six fit in the dial; with more, the last key turns the page." },
        @{ @"rows": @[[self option:[@"Open with " stringByAppendingString:face] symbol:RTTouchID() ? @"touchid" : @"faceid" key:@"safeFace"]], @"note": @"Apps in the safe leave the sections, folders, All apps, search, New and recent, and Rotor's notifications. Take one out and it goes back to its old place. Apple's app switcher, Spotlight, lock screen notifications and the Settings app still show them." }];
}
- (void)open:(UIViewController *)page title:(NSString *)title { page.title = title; [self.navigationController pushViewController:page animated:YES]; }
- (void)keep { RTData.shared.safeKeys = _keys; RTSend(@"reload"); }
- (BOOL)mine:(NSIndexPath *)p { return p.section == 1 && p.row < (NSInteger)_keys.count; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p { return [self mine:p]; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p { return [self mine:p]; }
- (NSString *)tableView:(UITableView *)t titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)p { return @"Take out"; }
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)s forRowAtIndexPath:(NSIndexPath *)p { if (![self mine:p]) return; [_keys removeObjectAtIndex:p.row]; [self keep]; [self rebuild]; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to { return to.section == 1 ? to : [NSIndexPath indexPathForRow:to.section < 1 ? 0 : _keys.count - 1 inSection:1]; }
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    if (![self mine:from]) return; id cell = _cells[from.row]; NSString *key = _keys[from.row]; [_cells removeObjectAtIndex:from.row]; [_keys removeObjectAtIndex:from.row]; NSUInteger row = MIN(to.row, (NSInteger)_keys.count); [_cells insertObject:cell atIndex:row]; [_keys insertObject:key atIndex:row]; [self keep];
}
@end

@implementation RTSafeAppsPage
- (NSArray<RTApp *> *)apps { return RTData.shared.every; }
- (BOOL)has:(NSString *)bid { return [RTData.shared inSafe:bid]; }
- (void)set:(BOOL)on bid:(NSString *)bid { [RTData.shared setSafe:on bid:bid]; }
- (NSArray<NSString *> *)titles { return @[@"In the safe", @"Other apps"]; }
@end

@implementation RTSafeKeysPage
- (NSArray<NSDictionary *> *)groups {
    __weak typeof(self) me = self; RTData *d = RTData.shared; NSMutableArray *own = [NSMutableArray new], *phone = [NSMutableArray new], *mine = [NSMutableArray new]; NSUInteger i = 0;
    for (NSArray<NSString *> *t in RTData.tools) { NSString *key = t[0]; UITableViewCell *c = [self toggle:t[1] symbol:t[2] on:[d.safeKeys containsObject:key] moved:^(BOOL on) { [me set:on key:key]; }]; [i++ < 10 ? own : phone addObject:c]; }
    [mine addObject:[self button:@"Run a shortcut" symbol:@"square.stack.3d.up.fill" tap:^{ [me askShortcut]; }]]; [mine addObject:[self button:@"Open a link" symbol:@"link" tap:^{ [me askLink]; }]];
    for (NSString *k in d.safeKeys) if ([k hasPrefix:@"run:"] || [k hasPrefix:@"url:"]) { NSString *key = k; [mine addObject:[self toggle:[[k substringFromIndex:4] componentsSeparatedByString:@"|"].firstObject symbol:[k hasPrefix:@"run:"] ? @"square.stack.3d.up.fill" : @"link" on:YES moved:^(BOOL on) { [me set:on key:key]; }]]; }
    return @[@{ @"title": @"Your own", @"rows": mine, @"note": @"Any shortcut from Apple's Shortcuts app, by its exact name, or a web address. Each switch on this page puts a key in the safe or takes it out." }, @{ @"title": @"iPhone", @"rows": phone }, @{ @"title": @"Rotor and jailbreak", @"rows": own }];
}
- (void)set:(BOOL)on key:(NSString *)key { NSMutableArray *all = [RTData.shared.safeKeys mutableCopy]; [all removeObject:key]; if (on) [all addObject:key]; RTData.shared.safeKeys = all; RTSend(@"reload"); }
- (void)ask:(NSString *)title text:(NSString *)text hints:(NSArray<NSString *> *)hints then:(void (^)(NSArray<NSString *> *))done {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert]; for (NSString *h in hints) [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.placeholder = h; BOOL web = [h hasPrefix:@"https"]; if (web) { f.keyboardType = UIKeyboardTypeURL; f.autocapitalizationType = UITextAutocapitalizationTypeNone; } f.autocorrectionType = UITextAutocorrectionTypeNo; }];
    __weak UIAlertController *box = a; __weak typeof(self) me = self; [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { NSMutableArray *said = [NSMutableArray new]; for (UITextField *f in box.textFields) { NSString *t = [f.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; if (!t.length) return; [said addObject:t]; } done(said); [me rebuild]; }]]; [self presentViewController:a animated:YES completion:nil];
}
- (void)askShortcut { __weak typeof(self) me = self; [self ask:@"Run a shortcut" text:@"Its name, exactly as in the Shortcuts app" hints:@[@"Name"] then:^(NSArray<NSString *> *t) { [me set:YES key:[@"run:" stringByAppendingString:t[0]]]; }]; }
- (void)askLink { __weak typeof(self) me = self; [self ask:@"Open a link" text:nil hints:@[@"Name on the key", @"https://"] then:^(NSArray<NSString *> *t) { NSString *to = [t[1] containsString:@":"] ? t[1] : [@"https://" stringByAppendingString:t[1]]; [me set:YES key:[NSString stringWithFormat:@"url:%@|%@", [t[0] stringByReplacingOccurrencesOfString:@"|" withString:@" "], to]]; }]; }
@end
