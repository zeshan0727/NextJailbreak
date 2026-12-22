// Runs the real NextLock engine and settings in the iOS Simulator.
// The engine attaches to stand-ins that follow Apple's iOS 16 clock classes: same class names,
// view tree and accessors as SBFLockScreenDateView and CSProminentDisplayView.
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import "../prefs/NLPrefs.h"
#import <notify.h>

void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *old) { Method m = class_getInstanceMethod(cls, sel); IMP o = method_setImplementation(m, imp); if (old) *old = o; }

@interface CSProminentTimeView : UIView
@property(nonatomic, readonly) UILabel *textLabel;
@end
@implementation CSProminentTimeView
- (instancetype)initWithFrame:(CGRect)f { if ((self = [super initWithFrame:f])) { _textLabel = [UILabel new]; _textLabel.textAlignment = NSTextAlignmentCenter; [self addSubview:_textLabel]; } return self; }
- (void)layoutSubviews { [super layoutSubviews]; _textLabel.frame = self.bounds; }
@end
@interface CSProminentSubtitleView : CSProminentTimeView
@property(nonatomic, readonly) CSProminentTimeView *dateView;
@end
@implementation CSProminentSubtitleView
- (instancetype)initWithFrame:(CGRect)f { if ((self = [super initWithFrame:f])) { _dateView = [CSProminentTimeView new]; [self addSubview:_dateView]; } return self; }
- (void)layoutSubviews { [super layoutSubviews]; _dateView.frame = self.bounds; }
@end
static NSUInteger gLayouts;
@interface CSProminentDisplayView : UIView
@property(nonatomic, strong) CSProminentTimeView *timeView;
@property(nonatomic, strong) CSProminentSubtitleView *subtitleView;
@property(nonatomic, strong) UIView *complicationRowView, *customSubtitleView, *transientSubtitleView;
@end
@implementation CSProminentDisplayView
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    self.subtitleView.frame = CGRectMake(0, 0, w, 28);
    CGSize t = [self.timeView.textLabel sizeThatFits:self.bounds.size];
    self.timeView.frame = CGRectMake((w - t.width) / 2, 24, t.width, t.height);
    self.complicationRowView.frame = CGRectMake(10, 24 + t.height + 6, w - 20, 72);
}
@end
@interface SimProminent : UIViewController @end
@implementation SimProminent - (void)loadView { self.view = [CSProminentDisplayView new]; } @end
@interface SBFLockScreenDateView : UIView
@property(nonatomic, strong) UIViewController *prominentDisplayViewController;
@property(nonatomic, strong) NSDate *date;
@property(nonatomic) CGRect restingFrame;
@property(nonatomic) double timeAlpha, subtitleAlpha;
@end
@implementation SBFLockScreenDateView
- (void)layoutSubviews { [super layoutSubviews]; gLayouts++; self.prominentDisplayViewController.view.frame = self.bounds; }
- (void)setDate:(NSDate *)d {
    _date = d; CSProminentDisplayView *v = (id)self.prominentDisplayViewController.view;
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"H:mm"; v.timeView.textLabel.text = [f stringFromDate:d];
    f.dateFormat = @"EEEE, MMMM d"; v.subtitleView.dateView.textLabel.text = [f stringFromDate:d]; [v setNeedsLayout];
}
- (void)setTimeAlpha:(double)t subtitleAlpha:(double)s { _timeAlpha = t; _subtitleAlpha = s; }
@end

static void After(double s, void (^b)(void)) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), b); }
static void Check(BOOL ok, NSString *what) { NSLog(@"SIMHOST %@ %@", ok ? @"ok  " : @"FAIL", what); if (!ok) { fflush(stderr); _exit(9); } }

@interface SimDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@property(nonatomic, strong) SBFLockScreenDateView *clock;
@end
@implementation SimDelegate
- (void)lockScreen:(BOOL)widgets {
    UIViewController *root = [UIViewController new]; self.window.rootViewController = root; [self.window makeKeyAndVisible];
    NLBackdrop *b = [[NLBackdrop alloc] initWithFrame:self.window.bounds]; [root.view addSubview:b];
    CGFloat w = self.window.bounds.size.width, top = self.window.safeAreaInsets.top + 26;
    SBFLockScreenDateView *c = [[SBFLockScreenDateView alloc] initWithFrame:CGRectMake(16, top, w - 32, 150)];
    c.restingFrame = c.frame; [c setTimeAlpha:1 subtitleAlpha:1];
    SimProminent *p = [SimProminent new]; c.prominentDisplayViewController = p;
    CSProminentDisplayView *v = (id)p.view;
    v.subtitleView = [CSProminentSubtitleView new]; v.timeView = [CSProminentTimeView new];
    v.timeView.textLabel.font = [UIFont systemFontOfSize:100 weight:UIFontWeightSemibold]; v.subtitleView.dateView.textLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightSemibold];
    v.timeView.textLabel.textColor = v.subtitleView.dateView.textLabel.textColor = UIColor.whiteColor;
    [v addSubview:v.subtitleView]; [v addSubview:v.timeView]; [c addSubview:v];
    if (widgets) { v.complicationRowView = [UIView new]; v.complicationRowView.backgroundColor = [UIColor colorWithWhite:1 alpha:0.18]; v.complicationRowView.layer.cornerRadius = 16; [v addSubview:v.complicationRowView]; }
    NSDateComponents *d = [NSDateComponents new]; d.year = 2026; d.month = 12; d.day = 22; d.hour = 9; d.minute = 41;
    c.date = [NSCalendar.currentCalendar dateFromComponents:d];
    [root.view addSubview:c]; self.clock = c;
}
- (NLCanvas *)canvas { for (UIView *v in self.clock.subviews) if ([v isKindOfClass:NLCanvas.class]) return (NLCanvas *)v; return nil; }
static NSData *Picture(UIView *v);
static int Difference(NSData *a, NSData *b);
static void Spin(double s);
- (void)tests {
    SBFLockScreenDateView *c = self.clock; CSProminentDisplayView *v = (id)c.prominentDisplayViewController.view;
    // 1. Settled: no layout may keep feeding itself.
    NSUInteger before = gLayouts;
    After(2, ^{
        Check(gLayouts - before <= 1, [NSString stringWithFormat:@"idle for 2 s caused %lu layouts", (unsigned long)(gLayouts - before)]);
        Check(self.canvas != nil, @"canvas is on the clock");
        Check(v.timeView.layer.mask != nil && !v.timeView.hidden && v.timeView.alpha == 1, @"Apple's time is masked, its own state untouched");
        Check(v.timeView.textLabel.font.pointSize == 100, @"Apple's font untouched");
        // 2. Minute change.
        c.date = [c.date dateByAddingTimeInterval:60]; [c layoutIfNeeded];
        // 3. Off and on again.
        NLWrite(@"enabled", @NO); NLNotify(NLReloadName);
        After(0.6, ^{
            Check(self.canvas == nil && v.timeView.layer.mask == nil && v.subtitleView.layer.mask == nil, @"master switch off gives Apple's clock back");
            NLWrite(@"enabled", @YES); NLWrite(@"customTimeEnabled", @NO); NLNotify(NLReloadName);
            After(0.6, ^{
                Check(v.timeView.layer.mask == nil, @"Custom Time off always shows Apple's time");
                NLWrite(@"customTimeEnabled", @YES);
                // 4. Keep On Screen with an absurd size and position.
                NLWrite(@"timeScale", @4); NLWrite(@"timeOffsetY", @(-900)); NLNotify(NLReloadName);
                After(0.6, ^{
                    CGRect r = [self.canvas convertRect:[self.canvas frameOf:NLElementTime] toView:nil];
                    Check(CGRectGetMinX(r) >= 0 && CGRectGetMaxX(r) <= self.window.bounds.size.width && CGRectGetMinY(r) >= self.window.safeAreaInsets.top - 9, [@"huge clock stays on screen " stringByAppendingString:NSStringFromCGRect(r)]);
                    // 5. Scrolling: the drawing moves with the clock and does not drift.
                    CGPoint o = [self.canvas offsetOf:NLElementTime]; c.center = CGPointMake(c.center.x, c.center.y - 200); [c setNeedsLayout]; [c layoutIfNeeded];
                    CGPoint n = [self.canvas offsetOf:NLElementTime];
                    Check(fabs(o.y - n.y) < 0.5, @"position is stable while the Lock Screen scrolls"); c.center = CGPointMake(c.center.x, c.center.y + 200);
                    // 6. Hammer it.
                    CFTimeInterval t0 = CACurrentMediaTime();
                    for (int i = 0; i < 2000; i++) { [c setNeedsLayout]; [c layoutIfNeeded]; }
                    double each = (CACurrentMediaTime() - t0) / 2000 * 1e6;
                    Check(each < 1500, [NSString stringWithFormat:@"2000 forced layouts, %.0f microseconds each", each]);
                    [self performSelector:@selector(styles) withObject:nil afterDelay:0.1];
                });
            });
        });
    });
}
// Started by a timer, not the main queue, so pictures finished elsewhere can arrive while it waits.
- (void)styles {   // every 3D style, drawn at the size of a real clock
    double slowest = 0, sum = 0; int worst = 0;
    for (int look = 1; look < NLLookCount; look++) {
        NLText *t = [NLText new]; const NLLookInfo *i = NLLookGet(look); t.font = @(i->font); t.weight = i->weight; t.look = look; t.lookDepth = 1; t.lookLight = -40; t.lookShadow = 0.45;
        UIFont *f = NLResolveFont(t, nil, 100, NO); NSAttributedString *s = [[NSAttributedString alloc] initWithString:@"22:48" attributes:@{NSFontAttributeName: f}];
        CGSize box = CGSizeMake(ceil(s.size.width), ceil(s.size.height)); NLLookArt *art = [NLLookArt art:s box:box size:100 style:t scale:3];
        CFTimeInterval t0 = CACurrentMediaTime(); UIImage *image = [art draw:1]; double ms = (CACurrentMediaTime() - t0) * 1000; sum += ms; if (ms > slowest) { slowest = ms; worst = look; }
        if (!image || image.size.width < box.width || !art.cached) Check(NO, [NSString stringWithFormat:@"3D style %s draws", i->name]);
    }
    Check(YES, [NSString stringWithFormat:@"20 3D styles drawn, %.0f ms on average, slowest %s %.0f ms", sum / (NLLookCount - 1), NLLookGet(worst)->name, slowest]);
    // A minute change has to reach the screen, also when the next picture isn't ready.
    NLWrite(@"enabled", @YES); NLWrite(@"timeScale", @1); NLWrite(@"timeOffsetY", @0); NLWrite(@"timeLook", @5); NLNotify(NLReloadName); Spin(0.8);
    NSData *before = Picture(self.window); self.clock.date = [self.clock.date dateByAddingTimeInterval:60 * 7]; [self.clock layoutIfNeeded]; Spin(0.05); int now = Difference(before, Picture(self.window));
    Spin(0.4); Check(now > 60 && Difference(before, Picture(self.window)) > 60, [NSString stringWithFormat:@"a 3D clock follows the minutes (%d pixels at once)", now]);
    NLWrite(@"timeLook", @0); NLNotify(NLReloadName); Spin(0.3); int off = Difference(before, Picture(self.window)); Check(off > 60, @"Classic brings the plain clock back");
    [self fuzz:0];
}
- (void)fuzz:(int)round {
    if (round == 60) { [c_window(self) removeFromSuperview]; After(0.5, ^{ NSLog(@"SIMHOST TESTS OK"); }); return; }
    NSArray *fonts = [@[@"Original", @"System Rounded", @"No Such Font"] arrayByAddingObjectsFromArray:UIFont.familyNames];
    for (NSString *k in NLDefaults()) {
        id d = NLDefaults()[k]; if ([k isEqualToString:@"enabled"]) continue;
        if ([k hasSuffix:@"Font"]) NLWrite(k, fonts[arc4random_uniform((uint32_t)fonts.count)]);
        else if ([d isKindOfClass:NSNumber.class]) NLWrite(k, @((double)arc4random_uniform(4000) / 10 - 100));
        else if (arc4random_uniform(4) == 0) NLWrite(k, @[@"", @"garbage", @"#12", @"#FF00FF80", @"custom", @"'"][arc4random_uniform(6)]);
        else if (arc4random_uniform(9) == 0) NLWrite(k, @[@1]);   // wrong type
    }
    NLNotify(NLReloadName); After(0.09, ^{ [self fuzz:round + 1]; });
}
static UIView *c_window(SimDelegate *d) { return d.clock; }

// Every slider on every page, end to end: each step has to change the picture, and a finger has to reach it.
static NSData *Picture(UIView *v) {
    enum { w = 215, h = 466 };
    NSMutableData *d = [NSMutableData dataWithLength:w * h * 4];
    CGColorSpaceRef s = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(d.mutableBytes, w, h, 8, w * 4, s, (CGBitmapInfo)kCGImageAlphaPremultipliedLast); CGColorSpaceRelease(s);
    UIGraphicsPushContext(c); [v drawViewHierarchyInRect:CGRectMake(0, 0, w, h) afterScreenUpdates:YES]; UIGraphicsPopContext(); CGContextRelease(c);
    return d;
}
static int Difference(NSData *a, NSData *b) { const uint8_t *x = a.bytes, *y = b.bytes; int n = 0; for (NSUInteger i = 0; i < a.length; i += 4) if (abs(x[i] - y[i]) + abs(x[i + 1] - y[i + 1]) + abs(x[i + 2] - y[i + 2]) > 7) n++; return n; }
static void Spin(double s) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:s]]; }
- (void)sliders {
    UIApplication.sharedApplication.idleTimerDisabled = YES;   // a sleeping simulator gives blank pictures
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[UIViewController new]];
    self.window.rootViewController = nav; [self.window makeKeyAndVisible];
    UIWindow *stage = [[UIWindow alloc] initWithFrame:self.window.bounds]; stage.windowLevel = 5; stage.rootViewController = [UIViewController new];
    NLBackdrop *back = [[NLBackdrop alloc] initWithFrame:stage.bounds]; NLCanvas *canvas = [[NLCanvas alloc] initWithFrame:stage.bounds]; [back addSubview:canvas]; [stage.rootViewController.view addSubview:back];
    int dead = 0, checked = 0, unreachable = 0, touched = 0;
    NSArray *plan = @[@[@"NLTimeController", @{}], @[@"NLTimeController", @{@"timeFont": @"Avenir Next", @"timeLayout": @0, @"timeOutline": @2}], @[@"NLTimeController", @{@"timeLook": @1}], @[@"NLTimeController", @{@"timeLook": @5, @"timeLayout": @0}], @[@"NLTimeController", @{@"timeLook": @20}], @[@"NLDateController", @{@"dateLook": @10}], @[@"NLDateController", @{}], @[@"NLPhotosController", @{}], @[@"NLPhotosController", @{@"nlFrame": @2}], @[@"NLIconController", @{}], @[@"NLBatteryController", @{}]];
    for (NSArray *step in plan) {
        NSDictionary *base = @{@"customTimeEnabled": @YES, @"timeFont": @"System Rounded", @"timeLayout": @1, @"timeOutline": @1, @"timeOutlineWidth": @3, @"timeShadowEnabled": @YES, @"timeShadowOpacity": @0.9, @"timeShadowColor": @"#FFE080FF", @"timeScale": @0.9, @"customDateEnabled": @YES, @"dateFont": @"System Rounded", @"dateOutline": @1, @"dateShadowEnabled": @YES, @"dateShadowOpacity": @0.9, @"dateShadowColor": @"#FFE080FF", @"dateScale": @1.4, @"dateOffsetY": @400,
            @"photoFrame1Enabled": @YES, @"photoFrame2Enabled": @YES, @"photoFrame1Border": @6, @"photoFrame2Border": @4, @"photoFrame1OffsetY": @60, @"photoFrame2OffsetX": @90, @"photoFrame2OffsetY": @200, @"iconEnabled": @YES, @"iconSize": @40, @"iconOffsetY": @350, @"customBatteryIconEnabled": @YES, @"customBatteryPercentEnabled": @YES, @"batterySize": @26, @"batteryOffsetY": @450};
        for (NSString *k in NLDefaults()) NLWrite(k, nil);
        for (NSString *k in base) NLWrite(k, base[k]);
        for (NSString *k in step[1]) if (![k isEqualToString:@"nlFrame"]) NLWrite(k, step[1][k]);
        NLPage *page = [NSClassFromString(step[0]) new]; [nav pushViewController:page animated:NO]; Spin(0.5);
        if (step[1][@"nlFrame"]) { UISegmentedControl *s = [page valueForKey:@"headerExtraControl"]; s.selectedSegmentIndex = 1; [s sendActionsForControlEvents:UIControlEventValueChanged]; Spin(0.4); }
        UITableView *t = page.table;
        for (CGFloat y = 0; y < t.contentSize.height; y += 300) {   // reach
            [t setContentOffset:CGPointMake(0, MIN(y, MAX(0, t.contentSize.height - t.bounds.size.height)) - t.adjustedContentInset.top) animated:NO]; [t layoutIfNeeded];
            CGRect cover = [page.preview.superview convertRect:page.preview.superview.bounds toView:nil];
            for (UITableViewCell *cell in t.visibleCells) for (UIView *v in cell.contentView.subviews) if ([v isKindOfClass:UISlider.class] || [v isKindOfClass:UIButton.class]) {
                touched++;
                CGPoint p = [v convertPoint:CGPointMake(CGRectGetMidX(v.bounds), CGRectGetMidY(v.bounds)) toView:nil];
                if (p.y < CGRectGetMaxY(cover) + 20 || p.y > self.window.bounds.size.height - 50) continue;
                UIView *hit = [self.window hitTest:p withEvent:nil];
                if (hit != v && ![hit isDescendantOfView:v]) { unreachable++; NSLog(@"SIMHOST FAIL touch at %@ goes to %@", NSStringFromCGPoint(p), hit.class); }
            }
        }
        for (PSSpecifier *spec in page.specifiers.copy) {
            if ([spec propertyForKey:@"cellClass"] != NLSliderCell.class) continue;
            NSString *key = [spec propertyForKey:@"nlKey"], *also = [spec propertyForKey:@"nlAlso"]; id was = NLRead(key), wasAlso = also ? NLRead(also) : nil;
            double min, max; NLSliderRange(spec, &min, &max);
            NSMutableString *steps = [NSMutableString string]; NSData *last = nil; BOOL bad = max <= min;
            NSDate *today = NSDate.date;   // the limits are worked out for the date on show
            for (int i = 0; i <= 8; i++) {
                double v = min + (max - min) * i / 8; NLWrite(key, @(v)); if (also) NLWrite(also, @(v));
                [canvas showConfig:[NLConfig configWithValues:NLReadAll()] anchors:page.preview.canvas.anchors]; [canvas showDate:today]; Spin(i ? 0.02 : 0.15);
                NSData *now = Picture(back);
                if (last) { int n = Difference(last, now); [steps appendFormat:@" %d", n]; if (n < 5) bad = YES; }
                last = now;
            }
            checked++; if (bad) dead++;
            NSLog(@"SIMHOST %@ %@ %.1f...%.1f:%@", bad ? @"DEAD" : @"ok  ", key, min, max, steps);
            NLWrite(key, was); if (also) NLWrite(also, wasAlso);
        }
        // The slider itself drives the preview and the saved value.
        [t setContentOffset:CGPointMake(0, -t.adjustedContentInset.top) animated:NO]; Spin(0.2);
        for (UITableViewCell *cell in t.visibleCells) { UISlider *s = nil; for (UIView *v in cell.contentView.subviews) if ([v isKindOfClass:UISlider.class]) s = (UISlider *)v; if (!s) continue;
            [page.preview reload]; NSString *key = [[cell valueForKey:@"_spec"] propertyForKey:@"nlKey"]; s.value = s.minimumValue + (s.maximumValue - s.minimumValue) * 0.62f; float want = s.value; [s sendActionsForControlEvents:UIControlEventValueChanged];
            double waited = 0; do { Spin(0.1); waited += 0.1; } while (waited < 1.5 && fabs([NLRead(key) doubleValue] - want) >= 1.01);   // a busy test machine may need a moment
            Check(fabs([NLRead(key) doubleValue] - want) < 1.01, [NSString stringWithFormat:@"dragging %@ saves %.2f after %.1f s", key, [NLRead(key) doubleValue], waited]); break; }
        [nav popViewControllerAnimated:NO]; Spin(0.2);
    }
    NSLog(@"SIMHOST sliders checked %d, dead %d, controls touched %d, unreachable %d", checked, dead, touched, unreachable);
    Check(dead == 0 && unreachable == 0 && checked > 40, @"every slider works along its whole range");
    NSLog(@"SIMHOST TESTS OK");
}

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o {
    NSArray *args = NSProcessInfo.processInfo.arguments; NSString *scene = [NSUserDefaults.standardUserDefaults stringForKey:@"scene"] ?: @"lock";
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    (void)args;
    if ([scene isEqualToString:@"lock"]) [self lockScreen:NO];
    else if ([scene isEqualToString:@"widgets"]) [self lockScreen:YES];
    else if ([scene isEqualToString:@"sliders"]) [self performSelector:@selector(sliders) withObject:nil afterDelay:1];   // not on the main queue: photos arrive there
    else if ([scene isEqualToString:@"tests"]) { [self lockScreen:NO]; After(1, ^{ [self tests]; }); }
    else {
        self.window.tintColor = nil; self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        NSDictionary *map = @{@"root": @"NLRootController", @"time": @"NLTimeController", @"date": @"NLDateController", @"photos": @"NLPhotosController", @"icon": @"NLIconController", @"battery": @"NLBatteryController", @"hide": @"NLHideController", @"font": @"NLFontController", @"looks": @"NLLookController", @"arrange": @"NLArrangeController"};
        UIViewController *page = [NSClassFromString(map[scene]) new];
        Check(page != nil, [scene stringByAppendingString:@" page exists"]);
        if ([scene isEqualToString:@"font"] || [scene isEqualToString:@"looks"]) { PSSpecifier *s = [NSClassFromString(@"PSSpecifier") emptyGroupSpecifier]; [s setProperty:@"time" forKey:@"nlPrefix"]; [(PSViewController *)page setSpecifier:s]; }
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[UIViewController new]];
        self.window.rootViewController = [scene isEqualToString:@"arrange"] ? page : nav; [self.window makeKeyAndVisible];
        if (![scene isEqualToString:@"arrange"]) [nav pushViewController:page animated:NO];
        CGFloat y = [NSUserDefaults.standardUserDefaults floatForKey:@"scroll"];
        if (y > 0) After(1, ^{ UITableView *t = [page isKindOfClass:NLLookController.class] ? [page valueForKey:@"_grid"] : [(PSListController *)page table]; [t setContentOffset:CGPointMake(0, MIN(y, t.contentSize.height - t.bounds.size.height + t.adjustedContentInset.bottom)) animated:NO]; });
    }
    After(2, ^{ NSLog(@"SIMHOST scene %@ alive", scene); });
    return YES;
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"SimDelegate"); } }
