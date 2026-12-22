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
                    [self fuzz:0];
                });
            });
        });
    });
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

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o {
    NSArray *args = NSProcessInfo.processInfo.arguments; NSString *scene = [NSUserDefaults.standardUserDefaults stringForKey:@"scene"] ?: @"lock";
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    (void)args;
    if ([scene isEqualToString:@"lock"]) [self lockScreen:NO];
    else if ([scene isEqualToString:@"widgets"]) [self lockScreen:YES];
    else if ([scene isEqualToString:@"tests"]) { [self lockScreen:NO]; After(1, ^{ [self tests]; }); }
    else {
        self.window.tintColor = nil; self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        NSDictionary *map = @{@"root": @"NLRootController", @"time": @"NLTimeController", @"date": @"NLDateController", @"photos": @"NLPhotosController", @"icon": @"NLIconController", @"battery": @"NLBatteryController", @"hide": @"NLHideController", @"font": @"NLFontController", @"arrange": @"NLArrangeController"};
        UIViewController *page = [NSClassFromString(map[scene]) new];
        Check(page != nil, [scene stringByAppendingString:@" page exists"]);
        if ([scene isEqualToString:@"font"]) { PSSpecifier *s = [NSClassFromString(@"PSSpecifier") emptyGroupSpecifier]; [s setProperty:@"time" forKey:@"nlPrefix"]; [(PSViewController *)page setSpecifier:s]; }
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[UIViewController new]];
        self.window.rootViewController = [scene isEqualToString:@"arrange"] ? page : nav; [self.window makeKeyAndVisible];
        if (![scene isEqualToString:@"arrange"]) [nav pushViewController:page animated:NO];
        CGFloat y = [NSUserDefaults.standardUserDefaults floatForKey:@"scroll"];
        if (y > 0) After(1, ^{ UITableView *t = [(PSListController *)page table]; [t setContentOffset:CGPointMake(0, MIN(y, t.contentSize.height - t.bounds.size.height + t.adjustedContentInset.bottom)) animated:NO]; });
    }
    After(2, ^{ NSLog(@"SIMHOST scene %@ alive", scene); });
    return YES;
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"SimDelegate"); } }
