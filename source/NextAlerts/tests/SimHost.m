// Runs the real engine against stand-ins for Apple's classes, and takes the pictures.
#import "../NAL.h"
#import <notify.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result) { Method m = class_getInstanceMethod(cls, sel); IMP old = method_setImplementation(m, imp); if (result) *result = old; }
void NALSimLock(BOOL locked);
NSDictionary *NALSimState(void);

@interface FakeContent : NSObject
@property(nonatomic, copy) NSString *title, *message, *defaultHeader; @property(nonatomic, strong) UIImage *icon; @property(nonatomic) BOOL isMessagingType;
@end
@implementation FakeContent @end
@interface NCNotificationAction : NSObject @property(nonatomic, copy) NSString *title, *identifier; @property(nonatomic) NSUInteger behavior; @property(nonatomic) BOOL requiresAuthentication; @end
@implementation NCNotificationAction @end
static NCNotificationAction *Act(NSString *title, NSString *name, NSUInteger behavior) { NCNotificationAction *a = [NCNotificationAction new]; a.title = title; a.identifier = name; a.behavior = behavior; return a; }
@interface FakeOptions : NSObject @property(nonatomic) BOOL hideClearActionInList; @end
@implementation FakeOptions @end
// Stand-in for iOS's alarm service.
@interface MTAlarm : NSObject @property(nonatomic, copy) NSString *alarmIDString; @property(nonatomic) BOOL isFiring, isSnoozed; @end
@implementation MTAlarm @end
static NSMutableArray<MTAlarm *> *gAlarms; static NSUInteger gServiceStops;
static void Alarm(NSString *name) { if (!gAlarms) gAlarms = [NSMutableArray array]; MTAlarm *a = [MTAlarm new]; a.alarmIDString = name; a.isSnoozed = YES; [gAlarms addObject:a]; }
static MTAlarm *AlarmNamed(NSString *name) { for (MTAlarm *a in gAlarms) if ([a.alarmIDString isEqualToString:name]) return a; return nil; }
@interface MTAlarmManager : NSObject @end
@implementation MTAlarmManager
- (NSArray *)alarmsSyncIncludingSleepAlarm:(__unused BOOL)sleep { return [gAlarms copy] ?: @[]; }
- (id)dismissAlarmWithIdentifier:(NSString *)name { gServiceStops++; AlarmNamed(name).isSnoozed = NO; return nil; }
@end

@interface FakeRequest : NSObject
@property(nonatomic, strong) id bulletin; @property(nonatomic, copy) NSString *categoryIdentifier; @property(nonatomic, strong) FakeOptions *options; @property(nonatomic, copy) NSDictionary *supplementaryActions;
@property(nonatomic, copy) NSString *notificationIdentifier, *sectionIdentifier; @property(nonatomic, strong) NSDate *timestamp; @property(nonatomic, strong) FakeContent *content; @property(nonatomic, strong) NSObject *defaultAction; @property(nonatomic) NSUInteger interruptionLevel; @property(nonatomic, copy) NSSet *requestDestinations;
@end
@implementation FakeRequest @end
@interface FakeSection : NSObject @property(nonatomic, strong) NSMutableArray *allNotificationRequests; @end
@implementation FakeSection @end
@interface FakeMaster : NSObject @property(nonatomic, strong) NSMutableArray *notificationSections; @end
@implementation FakeMaster @end
// Stands in for iOS's notification settings.
static NSMutableSet *gOff; static BOOL gStubborn;
@interface FakeInfo : NSObject <NSCopying> @property(nonatomic) BOOL allowsNotifications; @end
@implementation FakeInfo
- (id)copyWithZone:(NSZone *)z { FakeInfo *i = [FakeInfo new]; i.allowsNotifications = self.allowsNotifications; return i; }
@end
@interface BBSettingsGateway : NSObject @end
@implementation BBSettingsGateway
- (id)initWithQueue:(id)q { return [super init]; }
- (void)getSectionInfoForSectionID:(NSString *)s withCompletion:(void (^)(id))c { FakeInfo *i = [FakeInfo new]; i.allowsNotifications = ![gOff containsObject:s]; dispatch_async(dispatch_get_main_queue(), ^{ c(i); }); }
- (void)setSectionInfo:(FakeInfo *)i forSectionID:(NSString *)s { if (!gOff) gOff = [NSMutableSet set]; if (!i.allowsNotifications && !gStubborn) [gOff addObject:s]; }
@end
@interface FakeBulletin : NSObject @property(nonatomic) NSInteger contentPreviewSetting; @end
@implementation FakeBulletin @end
@interface FakeContentView : NSObject @property(nonatomic, strong) UILabel *secondaryTextElement; @end
@implementation FakeContentView @end
@interface FakePreview : NSObject @property(nonatomic, strong) FakeContentView *notificationContentView; @end
@implementation FakePreview @end
@interface FakeLook : UIViewController @property(nonatomic, strong) FakeRequest *notificationRequest; @property(nonatomic, strong) FakePreview *viewForPreview; @end
static BOOL gLong; static long long gTrigger; static NSString *gShown;
@implementation FakeLook
- (void)presentLongLookAnimated:(__unused BOOL)a trigger:(long long)t completion:(__unused id)c { gLong = YES; gTrigger = t; gShown = self.notificationRequest.notificationIdentifier; }
@end
@interface NCNotificationListCell : UIView @property(nonatomic, strong) FakeLook *contentViewController; @end
@implementation NCNotificationListCell @end
@interface CSAdjunctItemView : UIView @end
@implementation CSAdjunctItemView @end
@interface NCNotificationStructuredListViewController : UIViewController
@property(nonatomic, strong) FakeMaster *masterList; @property(nonatomic, weak) id delegate; @property(nonatomic) BOOL deviceAuthenticated;
@end
@implementation NCNotificationStructuredListViewController
- (void)viewDidLoad { [super viewDidLoad]; self.masterList = [FakeMaster new]; FakeSection *s = [FakeSection new]; s.allNotificationRequests = [NSMutableArray array]; self.masterList.notificationSections = [@[s] mutableCopy]; }
- (NSMutableArray *)all { return [self.masterList.notificationSections[0] allNotificationRequests]; }
- (void)insertNotificationRequest:(id)r { [[self all] addObject:r]; NCNotificationListCell *c = [[NCNotificationListCell alloc] initWithFrame:CGRectMake(10, 400 + 80 * [self all].count, 380, 70)]; c.backgroundColor = UIColor.magentaColor; c.contentViewController = [FakeLook new]; c.contentViewController.notificationRequest = r; [self.view addSubview:c]; }
- (void)modifyNotificationRequest:(__unused id)r {}
- (void)removeNotificationRequest:(id)r { [[self all] removeObject:r]; }
@end
@interface CSCombinedListViewController : UIViewController @property(nonatomic, strong) NCNotificationStructuredListViewController *list; @property(nonatomic, copy) NSString *typed; @property(nonatomic) NSInteger opened, cleared, asked; @property(nonatomic, strong) NSMutableArray<NSString *> *ran; @property(nonatomic) BOOL stubborn; @end
@implementation CSCombinedListViewController
- (void)viewDidLoad { [super viewDidLoad]; self.list = [NCNotificationStructuredListViewController new]; self.list.delegate = self; [self addChildViewController:self.list]; self.list.view.frame = self.view.bounds; [self.view addSubview:self.list.view]; }
- (void)notificationStructuredListViewController:(id)l requestsExecuteAction:(id)a forNotificationRequest:(FakeRequest *)r requestAuthentication:(__unused BOOL)auth withParameters:(NSDictionary *)p completion:(void (^)(BOOL))done {
    self.typed = p[UIUserNotificationActionResponseTypedTextKey] ?: self.typed;
    if (a == r.defaultAction) self.opened++;
    else { if (!self.ran) self.ran = [NSMutableArray array]; NSString *name = [a identifier]; [self.ran addObject:name]; if ([name isEqualToString:@"MTAlarmDismissAction"] && !self.stubborn) for (MTAlarm *m in gAlarms) if ([r.notificationIdentifier containsString:m.alarmIDString]) m.isSnoozed = NO; }
    done(YES);
}
- (void)notificationStructuredListViewController:(__unused id)l requestsAuthenticationAndPerformBlock:(void (^)(void))b { self.asked++; b(); }
- (BOOL)isPresentingNotificationInLongLook { return gLong; }
- (void)notificationStructuredListViewController:(NCNotificationStructuredListViewController *)l requestsClearingNotificationRequests:(NSSet *)set { self.cleared += set.count; for (id r in set) [l removeNotificationRequest:r]; }
@end

// Next Charge's card: pinned by its bottom edge, like the real one.
@interface NCCard : UIView @property(nonatomic) BOOL onLock; @property(nonatomic, strong) NSLayoutConstraint *low, *tall; + (instancetype)cardIn:(UIView *)v; @end
@implementation NCCard
+ (instancetype)cardIn:(UIView *)v {
    NCCard *c = [self new]; c.onLock = YES; c.translatesAutoresizingMaskIntoConstraints = NO; c.backgroundColor = NALHex(@"#0B0F14"); c.layer.cornerRadius = 30; [v addSubview:c];
    c.low = [c.bottomAnchor constraintEqualToAnchor:v.bottomAnchor constant:-130]; c.tall = [c.heightAnchor constraintEqualToConstant:84];
    [NSLayoutConstraint activateConstraints:@[c.low, c.tall, [c.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:12], [c.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-12]]];
    return c;
}
@end

// A real finger: the touch goes through iOS's own event path, so every swipe handler on the page gets its say.
static UIWindow *gWindow;
static void Finger(CGPoint p, int phase) {   // 0 down, 1 move, 2 up
    typedef CFTypeRef (*Hand)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t);
    typedef CFTypeRef (*Tip)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t);
    static Hand hand; static Tip tip; static void (*whole)(CFTypeRef, uint32_t, long, uint32_t), (*part)(CFTypeRef, uint32_t, double, uint32_t), (*join)(CFTypeRef, CFTypeRef, uint32_t), (*sender)(CFTypeRef, uint64_t), (*info)(CFTypeRef, uint32_t, uint8_t, uint8_t, CFStringRef, CFTimeInterval, float);
    if (!hand) {
        void *k = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW), *b = dlopen("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", RTLD_NOW);
        hand = dlsym(k, "IOHIDEventCreateDigitizerEvent"); tip = dlsym(k, "IOHIDEventCreateDigitizerFingerEvent"); whole = dlsym(k, "IOHIDEventSetIntegerValueWithOptions"); part = dlsym(k, "IOHIDEventSetFloatValueWithOptions"); join = dlsym(k, "IOHIDEventAppendEvent"); sender = dlsym(k, "IOHIDEventSetSenderID"); info = dlsym(b, "BKSHIDEventSetDigitizerInfo");
        if (!hand || !tip || !whole || !part || !join || !sender || !info) { NSLog(@"SIMHOST FAIL no way to touch: %p %p %p %p %p %p %p", hand, tip, whole, part, join, sender, info); hand = NULL; return; }
    }
    uint64_t now = mach_absolute_time(); BOOL on = phase != 2; uint32_t mask = phase == 1 ? 4 : 3;
    CFTypeRef e = hand(NULL, now, 3, 0, 0, phase == 1 ? 4 : 2, 0, 0, 0, 0, 0, 0, 0, on, 0), t = tip(NULL, now, 1, 2, mask, p.x, p.y, 0, 0, 90, on, on, 0);
    whole(e, 720921, 1, 0xF0000000); whole(t, 720921, 1, 0xF0000000); part(t, 720916, 0.04, 0xF0000000); part(t, 720917, 0.04, 0xF0000000);
    join(e, t, 0); sender(e, 0x0000000123456789); info(e, [[gWindow valueForKey:@"_contextId"] unsignedIntValue], 0, 0, NULL, 0, 0);
    SEL send = NSSelectorFromString(@"_enqueueHIDEvent:"); ((void (*)(id, SEL, CFTypeRef))[UIApplication.sharedApplication methodForSelector:send])(UIApplication.sharedApplication, send, e);
    CFRelease(t); CFRelease(e);
}
static void Swipe(CGPoint a, CGFloat dx, CGFloat dy) {
    Finger(a, 0);
    for (int i = 1; i <= 14; i++) { CGPoint p = CGPointMake(a.x + dx * i / 14, a.y + dy * i / 14); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((0.05 + i * 0.016) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ Finger(p, 1); if (i == 14) Finger(p, 2); }); }
}
static NSInteger gWallpaper;   // how often the wallpaper editor would have opened
@interface FakePress : UILongPressGestureRecognizer @property(nonatomic) UIGestureRecognizerState fake; @end
@implementation FakePress
- (UIGestureRecognizerState)state { return self.fake; }
@end
// Stands in for the Lock Screen itself, with iOS 16's names.
@interface CSCoverSheetViewController : UIViewController <UIGestureRecognizerDelegate> @end
@implementation CSCoverSheetViewController
- (void)_handlePosterSwitcherActivation:(UIGestureRecognizer *)r { if (r.state == UIGestureRecognizerStateBegan) gWallpaper++; }
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)r { return YES; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b { return YES; }
@end
@interface AppDelegate : UIResponder <UIApplicationDelegate, UIGestureRecognizerDelegate> @property(nonatomic, strong) UIWindow *window; @property(nonatomic, strong) UIScrollView *pages; @end
static NSInteger gBad;
static void Check(BOOL ok, NSString *what) { NSLog(@"SIMHOST %@ %@", ok ? @"ok  " : @"FAIL", what); if (!ok) gBad++; }
static UIView *Find(UIView *v, Class c) { if ([v isKindOfClass:c]) return v; for (UIView *s in v.subviews) { UIView *f = Find(s, c); if (f) return f; } return nil; }
static BOOL HasText(UIView *v, NSString *t) { if (v.hidden || v.alpha < 0.05) return NO; if ([v isKindOfClass:UILabel.class] && [((UILabel *)v).text containsString:t]) return YES; for (UIView *s in v.subviews) if (HasText(s, t)) return YES; return NO; }
static void After(double s, void (^b)(void)) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), b); }
static void Set(NSDictionary *d) { for (NSString *k in d) [NALConfig write:d[k] key:k]; notify_post(NALReloadName.UTF8String); }
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments; NSUInteger i = [args indexOfObject:@"-scene"]; NSString *scene = i == NSNotFound ? @"0" : args[i + 1];
    BOOL locked = [args containsObject:@"-locked"];
    if ([scene isEqualToString:@"settings"]) {
        UIViewController *root = [NSClassFromString(@"NALRootController") new];
        self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:root]; [self.window makeKeyAndVisible]; NSLog(@"SETTINGS");
        if ([args containsObject:@"-charging"]) After(2.5, ^{ UISegmentedControl *s = (UISegmentedControl *)Find(root.view, UISegmentedControl.class); s.selectedSegmentIndex = 2; [s sendActionsForControlEvents:UIControlEventValueChanged]; });
        if ([args containsObject:@"-catalog"]) After(1.5, ^{ [(UINavigationController *)self.window.rootViewController pushViewController:[NSClassFromString(@"NALCatalog") new] animated:NO]; });
        NSUInteger at = [args indexOfObject:@"-scroll"];
        if (at != NSNotFound) After(1.5, ^{ UITableView *t = (UITableView *)Find(root.view, UITableView.class); [t setContentOffset:CGPointMake(0, [args[at + 1] doubleValue]) animated:NO]; });
        return YES;
    }
    CSCombinedListViewController *home = [CSCombinedListViewController new];
    BOOL tests = [scene isEqualToString:@"tests"]; gWindow = self.window;
    if (tests) {   // like the real Lock Screen: Today View on the left, the camera on the right, Search above
        CSCoverSheetViewController *root = [CSCoverSheetViewController new]; CGRect b = self.window.bounds; self.pages = [[UIScrollView alloc] initWithFrame:b]; self.pages.pagingEnabled = YES; self.pages.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        self.pages.contentSize = CGSizeMake(b.size.width * 3, b.size.height); self.pages.contentOffset = CGPointMake(b.size.width, 0); [root.view addSubview:self.pages]; [root addChildViewController:home];
        UIScrollView *search = [[UIScrollView alloc] initWithFrame:CGRectMake(b.size.width, 0, b.size.width, b.size.height)]; search.tag = 77; search.alwaysBounceVertical = YES; search.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever; [self.pages addSubview:search];
        home.view.frame = b; [search addSubview:home.view]; [home didMoveToParentViewController:root]; self.window.rootViewController = root;
        UILongPressGestureRecognizer *w = [[UILongPressGestureRecognizer alloc] initWithTarget:root action:@selector(_handlePosterSwitcherActivation:)]; w.minimumPressDuration = 0.4; w.delegate = root; [root.view addGestureRecognizer:w];
    } else self.window.rootViewController = home;
    [self.window makeKeyAndVisible];
    CAGradientLayer *sky = [CAGradientLayer layer]; sky.frame = self.window.bounds; sky.colors = @[(id)NALHex(@"#26405E").CGColor, (id)NALHex(@"#5B6F86").CGColor, (id)NALHex(@"#1B2A3A").CGColor]; [home.view.layer insertSublayer:sky atIndex:0];
    UILabel *time = [[UILabel alloc] initWithFrame:CGRectMake(0, 118, self.window.bounds.size.width, 104)]; time.text = @"9:41"; time.textColor = UIColor.whiteColor; time.textAlignment = NSTextAlignmentCenter; time.font = [UIFont systemFontOfSize:98 weight:UIFontWeightSemibold]; [home.view addSubview:time];
    [NALConfig write:@NO key:@"sample"]; [NALConfig write:@(locked ? 0 : 1) key:@"content"]; [NALConfig write:@(tests ? 0 : scene.integerValue) key:@"style"]; [NALConfig write:@0 key:@"starts"];
    NSUInteger n = 0;
    for (NALItem *s in NALItem.samples) {
        FakeRequest *r = [FakeRequest new]; r.notificationIdentifier = [NSString stringWithFormat:@"n%lu", (unsigned long)n++]; r.sectionIdentifier = s.section; r.timestamp = s.date; r.interruptionLevel = 1; r.defaultAction = [NSObject new];
        r.content = [FakeContent new]; r.content.title = s.title; r.content.message = s.body; r.content.defaultHeader = s.app; r.content.icon = s.icon; r.content.isMessagingType = s.messaging;
        if (s.messaging) r.supplementaryActions = @{@"UIUserNotificationActionContextDefault": @[Act(@"Reply", @"reply", 1), Act(@"Mark as Read", @"read", 0)]};
        [home.list insertNotificationRequest:r];
    }
    After(0.5, ^{ notify_post(NALReloadName.UTF8String); NALSimLock(YES); });
    if ([args containsObject:@"-dock"]) { [NALConfig write:args[[args indexOfObject:@"-dock"] + 1].integerValue ? @1 : @0 key:@"charge"]; After(1, ^{ [NCCard cardIn:home.view]; }); }
    if ([args containsObject:@"-expand"]) After(2, ^{ NALStage *st = (NALStage *)Find(home.view, NALStage.class); [st performSelector:@selector(expand:) withObject:st.groups[2].key]; });
    for (NSString *a in @[@"-full", @"-reply", @"-off"]) if ([args containsObject:a]) After(2.5, ^{ NALStage *st = (NALStage *)Find(home.view, NALStage.class); for (NALGroup *g in st.groups) if (g.lead.messaging) { [st does:[a isEqualToString:@"-full"] ? NALDoView : [a isEqualToString:@"-off"] ? NALDoOff : NALDoReply group:g]; return; } });
    if ([args containsObject:@"-ask"]) After(3, ^{ [(id)Find(home.view, NALStage.class) performSelector:@selector(askAll)]; });
    if ([args containsObject:@"-alarm"]) [home.list insertNotificationRequest:AlarmRequest(@"alarm.X")];
    if (tests) [self run:home];
    return YES;
}
static NSMutableArray *gSteps;
static void Then(double wait, void (^b)(void)) { if (!gSteps) gSteps = [NSMutableArray array]; [gSteps addObject:@[@(wait), [b copy]]]; }
static void Go(void) { if (!gSteps.count) return; NSArray *s = gSteps[0]; [gSteps removeObjectAtIndex:0]; After([s[0] doubleValue], ^{ ((void (^)(void))s[1])(); Go(); }); }
static FakeRequest *AlarmRequest(NSString *name) {
    FakeRequest *r = [FakeRequest new]; r.notificationIdentifier = name; r.sectionIdentifier = @"com.apple.mobiletimer"; r.categoryIdentifier = @"MTAlarmCategory"; r.timestamp = NSDate.date; r.defaultAction = [NSObject new];
    r.options = [FakeOptions new]; r.options.hideClearActionInList = YES; r.supplementaryActions = @{@"d": @[Act(@"Stop", @"MTAlarmDismissAction", 0), Act(@"Snooze", @"MTAlarmSnoozeAction", 0)]};
    r.content = [FakeContent new]; r.content.title = @"Alarm"; r.content.message = @"Snoozed until 7:09"; r.content.defaultHeader = @"Clock"; return r;
}
static UIButton *Button(UIView *v, NSString *title) { if (v.hidden || v.alpha < 0.05) return nil; if ([v isKindOfClass:UIButton.class] && [[(UIButton *)v titleForState:0] isEqualToString:title]) return (UIButton *)v; for (UIView *s in v.subviews) { UIButton *b = Button(s, title); if (b) return b; } return nil; }
static void Press(UIView *v, NSString *title) { UIButton *b = Button(v, title); Check(b != nil, [NSString stringWithFormat:@"there is a %@ button", title]); [b sendActionsForControlEvents:UIControlEventTouchUpInside]; }
static CGFloat gKeyboard;
static CGFloat gPulled;   // how far Search has been pulled down
- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x { gPulled = MAX(gPulled, -((UIScrollView *)o).contentOffset.y); }
- (void)run:(CSCombinedListViewController *)home {
    UIView *v = home.view; Class stage = NALStage.class, cell = NCNotificationListCell.class;
    NSArray *secrets = @[@"481", @"Sara", @"184", @"dinner", @"Omar", @"Budget"];
    [NSNotificationCenter.defaultCenter addObserverForName:UIKeyboardWillShowNotification object:nil queue:nil usingBlock:^(NSNotification *n) { gKeyboard = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue].origin.y; }];
    BOOL (^seen)(void) = ^BOOL { for (NSString *w in secrets) if (HasText(Find(v, stage), w)) return YES; return NO; };
    Then(2, ^{ Check(Find(v, stage) != nil, @"the design is up"); Check([Find(v, cell).layer.mask.name isEqualToString:@"NextAlerts"], @"Apple's cells are masked"); });
    for (int s = 0; s < 6; s++) {
        Then(0.1, ^{ Set(@{@"style": @(s), @"content": @0}); });
        Then(0.8, ^{ Check(!seen(), [NSString stringWithFormat:@"style %d gives nothing away while locked", s]); Set(@{@"content": @1}); });
        Then(0.8, ^{ Check(seen(), [NSString stringWithFormat:@"style %d shows text once unlocked", s]);
            if (s == 3) { UIView *st = Find(v, stage), *head = Find(st, NALHead.class); CGFloat top = CGFLOAT_MAX; NSUInteger n = 0; for (UIView *p in st.subviews) if ([p isKindOfClass:NSClassFromString(@"NALStone")]) { top = MIN(top, CGRectGetMinY(p.frame)); n++; } Check(n > 3 && top >= CGRectGetMaxY(head.frame), [NSString stringWithFormat:@"pebbles stay under the buttons (%.0f, buttons end %.0f)", top, CGRectGetMaxY(head.frame)]); }
            NALStage *st = (NALStage *)Find(v, stage); NSUInteger before = home.cleared; NALGroup *g = st.groups.firstObject; [st does:NALDoClear group:g]; Check(home.cleared == before + g.items.count, @"clear reaches iOS"); [st does:NALDoOpen group:st.groups.firstObject]; });
    }
    Then(0.8, ^{ NALStage *st = (NALStage *)Find(v, stage); [st performSelector:@selector(expand:) withObject:st.groups.lastObject.key]; });
    Then(0.9, ^{ CGFloat tall = 0; NSUInteger n = 0; for (UIView *b in Find(v, stage).subviews) if ([b isKindOfClass:NSClassFromString(@"NALBead")]) { tall = MAX(tall, b.bounds.size.height); n++; } Check(tall > 140 && n > 1, @"a touched bullet opens into a card"); [Find(v, stage) performSelector:@selector(expand:) withObject:nil]; });
    Then(0.9, ^{ CGFloat tall = 0; for (UIView *b in Find(v, stage).subviews) if ([b isKindOfClass:NSClassFromString(@"NALBead")]) tall = MAX(tall, b.bounds.size.height); Check(tall < 60, @"and closes back to one line"); });
    __block NSUInteger clearedBefore = 0;
    Then(0.5, ^{ Set(@{@"style": @0}); Alarm(@"AAAA-1"); [home.list insertNotificationRequest:AlarmRequest(@"alarm.AAAA-1")]; });
    for (int s = 0; s < 6; s++) {   // every style must offer the alarm's own buttons
        Then(0.3, ^{ Set(@{@"style": @(s)}); });
        Then(0.8, ^{ UIView *st = Find(v, stage); NALGroup *g = ((NALStage *)st).groups.firstObject; Check(g.lead.clock, @"the alarm comes first"); if (s == 5) [(id)st performSelector:@selector(expand:) withObject:g.key]; });
        Then(0.7, ^{ UIView *st = Find(v, stage); if (s == 0 || s == 3 || s == 4) { [(NALStage *)st setPicked:((NALStage *)st).groups.firstObject.key]; [(NALStage *)st update:NO]; } Check(Button(st, @"Stop") && Button(st, @"Snooze"), [NSString stringWithFormat:@"style %d: the alarm has Stop and Snooze", s]); });
    }
    Then(0.3, ^{ Set(@{@"style": @0}); });
    Then(0.8, ^{ NALStage *st = (NALStage *)Find(v, stage); st.picked = st.groups.firstObject.key; [st update:NO]; clearedBefore = home.cleared; gLong = NO; [st does:NALDoClear group:st.groups.firstObject]; });
    Then(1, ^{ Check(home.cleared == clearedBefore && AlarmNamed(@"AAAA-1").isSnoozed, @"Clear can't touch a running alarm"); NALFull *f = (NALFull *)Find(v, NALFull.class); Check(f.group.lead.clock && Button(f, @"Stop") && Button(f, @"Snooze"), @"it opens the alarm with Stop and Snooze instead"); [f performSelector:@selector(back)]; });
    Then(1.2, ^{ Press(Find(v, stage), @"Stop"); });
    Then(2, ^{ Check([home.ran containsObject:@"MTAlarmDismissAction"], @"Stop runs the alarm's own Stop"); Check(!AlarmNamed(@"AAAA-1").isSnoozed && gServiceStops == 0, @"the alarm is off"); Check(!((NALStage *)Find(v, stage)).groups.firstObject.lead.clock, @"and its notification is gone");
        home.stubborn = YES; Alarm(@"BBBB-2"); Alarm(@"CCCC-3"); [home.list insertNotificationRequest:AlarmRequest(@"alarm.BBBB-2")]; });
    Then(1, ^{ NALStage *st = (NALStage *)Find(v, stage); st.picked = st.groups.firstObject.key; [st update:NO]; Press(st, @"Stop"); });
    Then(3, ^{ Check(!AlarmNamed(@"BBBB-2").isSnoozed && gServiceStops == 1, @"a stubborn alarm is stopped through the alarm service"); Check(AlarmNamed(@"CCCC-3").isSnoozed, @"another alarm is left alone"); [gAlarms removeAllObjects]; });
    Then(0.5, ^{ FakeRequest *r = [FakeRequest new]; r.notificationIdentifier = @"chat"; r.sectionIdentifier = @"net.example.chat"; r.timestamp = NSDate.date; r.defaultAction = [NSObject new]; r.supplementaryActions = @{@"d": @[Act(@"Reply", @"reply", 1), Act(@"Like", @"like", 0), Act(@"Mute", @"mute", 0)]};
        r.content = [FakeContent new]; r.content.title = @"Lina"; r.content.message = @"Call me when you are up"; r.content.defaultHeader = @"Chat"; r.content.isMessagingType = YES; [home.list insertNotificationRequest:r]; });
    Then(1, ^{ NALStage *st = (NALStage *)Find(v, stage); Check(Button(st, @"Reply") && Button(st, @"Open") && Button(st, @"Clear"), @"a message has Reply, Open and Clear");
        for (UIView *c in home.list.view.subviews) if ([c isKindOfClass:cell] && [((NCNotificationListCell *)c).contentViewController.notificationRequest.notificationIdentifier isEqualToString:@"chat"]) {   // what Next Summary does to Apple's cell
            FakePreview *p = [FakePreview new]; p.notificationContentView = [FakeContentView new]; p.notificationContentView.secondaryTextElement = [UILabel new]; p.notificationContentView.secondaryTextElement.text = @"↪ AI · Lina wants a call this morning"; ((NCNotificationListCell *)c).contentViewController.viewForPreview = p; } });
    Then(3, ^{ Check(HasText(Find(v, stage), @"AI · Lina wants a call"), @"Next Summary's text appears in our design"); NSUInteger before = home.opened; Press(Find(v, stage), @"Open"); Check(home.opened == before + 1, @"Open opens the app"); home.opened = before; Press(Find(v, stage), @"Reply"); });
    NALFull *(^full)(void) = ^NALFull *{ return (NALFull *)Find(v, NALFull.class); };
    Then(1.6, ^{ UITextField *line = (UITextField *)Find(full(), UITextField.class); NSLog(@"SIMHOST reply: card %@, typing %d, first %d, key window %d, Apple's %d", full(), full().typing, line.isFirstResponder, v.window.isKeyWindow, gLong); Check(full().typing && line.isFirstResponder && !gLong, @"Reply opens our own card with a line to type, not Apple's view"); Check(HasText(full(), @"Call me when you are up"), @"it shows the whole message");
        CGRect card = [line.superview convertRect:line.superview.bounds toView:nil]; Check(gKeyboard > 100 && CGRectGetMaxY(card) <= gKeyboard && CGRectGetMinY(card) > 40, [NSString stringWithFormat:@"the card stands above the keyboard (%.0f, keyboard %.0f)", CGRectGetMaxY(card), gKeyboard]);
        Check(Find(v, cell).layer.mask != nil && Find(v, stage).alpha < 0.05, @"nothing else shows behind it"); line.text = @"Up now"; Press(full(), @"Send"); });
    Then(2.4, ^{ Check([home.typed isEqualToString:@"Up now"] && [home.ran containsObject:@"reply"], @"the typed reply reaches the app"); Check(!full() && Find(v, stage).alpha > 0.9, @"and our list comes back"); home.asked = 0; [(NALStage *)Find(v, stage) wake]; Set(@{@"content": @0}); });
    Then(0.8, ^{ Check(!HasText(Find(v, stage), @"Lina"), @"no summary while the text is hidden"); Check(!Button(Find(v, stage), @"Reply"), @"no reply before Face ID"); Press(Find(v, stage), @"View"); });
    Then(1.2, ^{ Check(home.asked == 1 && !gLong && HasText(full(), @"Call me when you are up"), @"View asks for Face ID, then shows the message in our design"); Check(Button(full(), @"Like") && Button(full(), @"Mute") && Button(full(), @"Reply") && Button(full(), @"Open"), @"with all of the app's buttons"); Press(full(), @"Like"); });
    Then(1, ^{ Check([home.ran containsObject:@"like"] && !full(), @"an app button runs and closes it"); [(NALStage *)Find(v, stage) does:NALDoView group:((NALStage *)Find(v, stage)).groups.firstObject]; });
    Then(1.2, ^{ Check(full() != nil, @"View opens again"); CGRect f = Find(full(), NALPlate.class).frame; Swipe([full() convertPoint:CGPointMake(CGRectGetMidX(f) + 80, CGRectGetMinY(f) + 30) toView:nil], -170, 4); });
    FakeRequest *(^shop)(NSString *, NSInteger) = ^FakeRequest *(NSString *k, NSInteger previews) { FakeRequest *r = [FakeRequest new]; r.notificationIdentifier = k; r.sectionIdentifier = @"net.example.shop"; r.timestamp = NSDate.date; r.interruptionLevel = 1; r.defaultAction = [NSObject new]; r.content = [FakeContent new]; r.content.title = @"Big sale"; r.content.message = @"Everything must go this weekend"; r.content.defaultHeader = @"Shop"; FakeBulletin *b = [FakeBulletin new]; b.contentPreviewSetting = previews; r.bulletin = b; return r; };
    NALGroup *(^shopGroup)(void) = ^NALGroup *{ for (NALGroup *g in ((NALStage *)Find(v, stage)).groups) if ([g.lead.section isEqualToString:@"net.example.shop"]) return g; return nil; };
    Then(1.2, ^{ Check(!full(), @"swipe left closes the full view"); [home.list insertNotificationRequest:shop(@"shop1", 3)]; });
    Then(1, ^{ Check(shopGroup() && ![shopGroup().lead.body containsString:@"must go"] && ![shopGroup().lead.title containsString:@"sale"], @"an app set to never show previews stays hidden, also when unlocked"); [home.list removeNotificationRequest:shop(@"shop1", 3)]; [home.list insertNotificationRequest:shop(@"shop2", 1)]; });
    Then(1, ^{ gStubborn = YES; [(NALStage *)Find(v, stage) does:NALDoView group:shopGroup()]; });
    Then(1.2, ^{ Check(Button(full(), @"Turn off") != nil, @"the full view has Turn off"); Press(full(), @"Turn off"); });
    Then(1, ^{ Check(HasText(full(), @"Turn off Shop?") && Button(full(), @"Keep") && gOff.count == 0, @"it asks first"); Press(full(), @"Keep"); });
    Then(1, ^{ Check(full() && HasText(full(), @"must go") && gOff.count == 0, @"Keep goes back and changes nothing"); Press(full(), @"Turn off"); });
    Then(1, ^{ Press(full(), @"Turn off"); });
    Then(1.6, ^{ Check(HasText(full(), @"did not turn it off") && shopGroup(), @"if iOS refuses, it says so and keeps the notification"); gStubborn = NO; Press(full(), @"Try again"); });
    Then(1.8, ^{ Check([gOff containsObject:@"net.example.shop"] && !full(), @"Turn off turns the app's notifications off"); Check(!shopGroup(), @"and clears what it had sent"); [home.list insertNotificationRequest:shop(@"shop3", 1)]; });
    Then(1, ^{ [(NALStage *)Find(v, stage) does:NALDoOff group:shopGroup()]; });
    Then(1.2, ^{ Check(HasText(full(), @"Turn off Shop?"), @"tap and hold can ask straight away"); Press(full(), @"Keep"); });
    Then(1.2, ^{ Check(!full() && shopGroup(), @"Keep closes it again"); [home.list removeNotificationRequest:shopGroup().lead.request]; });
    Then(1.2, ^{ Check(!full(), @"the full view is closed"); Check(fabs(self.pages.contentOffset.x - v.bounds.size.width) < 1, @"and the camera stays away from it"); });
    Then(1, ^{ Set(@{@"content": @1}); });
    __block CSAdjunctItemView *player; __block NCCard *card;
    Then(0.8, ^{ Check(home.opened == 6, @"open reaches iOS"); player = [[CSAdjunctItemView alloc] initWithFrame:CGRectMake(10, 660, 410, 150)]; [v addSubview:player]; });
    Then(0.8, ^{ Check(CGRectGetMaxY(Find(v, stage).frame) <= 651, @"makes room for the music player"); Set(@{@"charge": @1}); card = [NCCard cardIn:v]; });
    Then(1, ^{ Check(fabs(CGRectGetMaxY(card.frame) - 650) < 1, @"Next Charge docks below, above the player"); Check(CGRectGetMaxY(Find(v, stage).frame) <= CGRectGetMinY(card.frame), @"notifications end above Next Charge"); [player removeFromSuperview]; card.tall.constant = 250; });
    Then(1, ^{ Check(CGRectGetHeight(card.frame) == 250 && CGRectGetMaxY(Find(v, stage).frame) <= CGRectGetMinY(card.frame), @"notifications make room when it opens"); card.tall.constant = 84; Set(@{@"charge": @0}); });
    Then(1, ^{ Check(fabs(CGRectGetMinY(card.frame) - v.bounds.size.height * 0.345) < 1, @"Next Charge docks above"); Check(CGRectGetMinY(Find(v, stage).frame) >= CGRectGetMaxY(card.frame), @"notifications start under Next Charge"); Set(@{@"charge": @2}); });
    Then(1, ^{ Check(card.low.active && fabs(CGRectGetMaxY(card.frame) - (v.bounds.size.height - 130)) < 1, @"left alone: back at its own place"); Check(!CGRectIntersectsRect(Find(v, stage).frame, card.frame), @"left alone: still no overlap"); Set(@{@"charge": @1}); });
    Then(1, ^{ Set(@{@"enabled": @NO}); });
    Then(0.8, ^{ Check(Find(v, stage) == nil, @"switched off: design gone"); Check(card.low.active && card.layer.cornerRadius == 30, @"switched off: Next Charge has its own place again"); Check(Find(v, cell).layer.mask == nil && Find(v, cell).userInteractionEnabled, @"switched off: Apple's list is back"); [card removeFromSuperview]; Set(@{@"enabled": @YES}); });
    Then(0.8, ^{ Check(Find(v, stage) != nil && fabs(CGRectGetMaxY(Find(v, stage).frame) - v.bounds.size.height * 0.865) < 1, @"on again, charger out: full height"); NALSimLock(NO); });
    Then(1.6, ^{ Check(Find(v, stage) == nil && Find(v, cell).layer.mask == nil, @"Notification Center keeps Apple's list"); NALSimLock(YES); });
    // Swipes, with a real finger.
    __block NSUInteger cleared = 0, count = 0; __block NSString *key = nil; CGFloat W = v.bounds.size.width; UIScrollView *pages = self.pages, *search = [pages viewWithTag:77];
    UIView *(^bead)(NSString *) = ^UIView *(NSString *k) { for (UIView *b in Find(v, stage).subviews) if ([b isKindOfClass:NSClassFromString(@"NALBead")] && b.userInteractionEnabled && [NALKeyOf(b) isEqualToString:k]) return b; return nil; };
    CGPoint (^on)(NSString *) = ^CGPoint(NSString *k) { UIView *b = bead(k); return [b.superview convertPoint:CGPointMake(CGRectGetMinX(b.frame) + MIN(90, b.bounds.size.width * 0.6), CGRectGetMinY(b.frame) + 24) toView:nil]; };
    BOOL (^home0)(void) = ^BOOL { return fabs(pages.contentOffset.x - W) < 1 && fabs(search.contentOffset.y) < 1; };
    BOOL (^big)(NSString *) = ^BOOL(NSString *k) { return bead(k).bounds.size.height > 140; };
    [search addObserver:self forKeyPath:@"contentOffset" options:0 context:NULL];
    Then(0.8, ^{ Set(@{@"style": @5, @"content": @1}); [home.list insertNotificationRequest:AlarmRequest(@"alarm.DDDD-4")]; });
    Then(1.2, ^{ NALStage *st = (NALStage *)Find(v, stage); key = st.groups[1].key; count = st.groups[1].items.count; cleared = home.cleared; CGPoint p = on(key); Finger(p, 0); After(0.06, ^{ Finger(p, 2); }); });
    Then(1, ^{ Check(big(key), @"a real touch opens a bullet"); Swipe(on(key), -150, 6); });
    Then(1, ^{ Check(!big(key) && bead(key), @"swipe left on the open one closes it"); Check(home0(), @"and the camera stays away"); Check(home.cleared == cleared, @"and nothing is cleared"); Swipe(on(key), 130, 6); });
    Then(1, ^{ Check(big(key), @"swipe right opens a bullet"); Check(home0(), @"and Today View stays away"); Swipe(on(key), -150, 6); });
    Then(1, ^{ Swipe(on(key), -30, 0); });
    Then(1, ^{ Check(bead(key) && !big(key) && home.cleared == cleared && bead(key).transform.tx == 0, @"a short pull lets go again"); Swipe(on(key), -140, 6); });
    Then(1, ^{ Check(!bead(key) && home.cleared == cleared + count, @"swipe left clears a bullet"); Check(home0(), @"and the camera stays away again"); key = ((NALStage *)Find(v, stage)).groups[0].key; cleared = home.cleared; Swipe(on(key), -140, 6); });
    Then(1, ^{ Check(home.cleared == cleared && big(key) && Button(Find(v, stage), @"Stop"), @"swipe left on an alarm shows Stop instead"); Swipe(on(key), -150, 6); });
    Then(1, ^{ Swipe(CGPointMake(W - 30, 250), -260, 0); });
    Then(1.2, ^{ Check(pages.contentOffset.x > W * 1.9, @"outside the bullets the camera still opens"); [pages setContentOffset:CGPointMake(W, 0) animated:NO]; Swipe(CGPointMake(60, 250), 260, 0); });
    Then(1.2, ^{ Check(pages.contentOffset.x < W * 0.1, @"and Today View too"); [pages setContentOffset:CGPointMake(W, 0) animated:NO]; key = ((NALStage *)Find(v, stage)).groups[1].key; gWallpaper = 0; CGPoint p = on(key); Finger(p, 0); After(1.2, ^{ Finger(p, 2); });
        CSCoverSheetViewController *lock = (CSCoverSheetViewController *)self.window.rootViewController; FakePress *f = [FakePress new]; [lock.view addGestureRecognizer:f]; f.fake = UIGestureRecognizerStateBegan;   // as if iOS's handler had won, like on the iPhone
        After(0.9, ^{ Check(NALTouched(), @"the finger on the bullet is known"); Check(![lock gestureRecognizerShouldBegin:f], @"iOS's own hold may not begin there"); [lock _handlePosterSwitcherActivation:f]; Check(gWallpaper == 0, @"and its editor is stopped even if it does"); f.fake = UIGestureRecognizerStateEnded; [lock _handlePosterSwitcherActivation:f]; });
        After(1.9, ^{ f.fake = UIGestureRecognizerStateBegan; Check(!NALTouched() && [lock gestureRecognizerShouldBegin:f], @"once the finger is gone iOS has its hold back"); [lock _handlePosterSwitcherActivation:f]; Check(gWallpaper == 1, @"and its editor opens again"); gWallpaper = 0; f.fake = UIGestureRecognizerStatePossible; [lock.view removeGestureRecognizer:f]; }); });
    Then(2.2, ^{ Check(full() != nil, @"holding a bullet opens its full view"); Check(gWallpaper == 0, @"and not the wallpaper editor"); CGRect f = Find(full(), NALPlate.class).frame; CGPoint p = [full() convertPoint:CGPointMake(CGRectGetMidX(f), CGRectGetMinY(f) + 30) toView:nil]; Finger(p, 0); After(1.2, ^{ Finger(p, 2); }); });
    Then(2.2, ^{ Check(full() && gWallpaper == 0, @"nor when the full view itself is held"); [full() performSelector:@selector(back)]; });
    Then(1.2, ^{ CGPoint p = CGPointMake(W - 30, 250); Finger(p, 0); After(1.2, ^{ Finger(p, 2); }); });
    Then(2.2, ^{ Check(gWallpaper == 1, @"beside the notifications a hold still opens the wallpaper editor"); gPulled = 0; Swipe(on(key), 4, 150); });
    Then(1.2, ^{ Check(HasText(Find(v, stage), @"Clear all") && Button(Find(v, stage), @"Keep"), @"swipe down asks first"); Check(home.cleared == cleared, @"nothing is cleared before the answer"); Check(gPulled < 1, @"and Search stays away"); Press(Find(v, stage), @"Keep"); });
    Then(1, ^{ Check(!Button(Find(v, stage), @"Keep") && bead(key) && home.cleared == cleared, @"Keep keeps them all"); Swipe(on(key), 4, 150); });
    Then(1.2, ^{ count = 0; for (NALItem *i in ((NALStage *)Find(v, stage)).all) if (!i.clock) count++; Press(Find(v, stage), @"Clear all"); });
    Then(1.2, ^{ NALStage *st = (NALStage *)Find(v, stage); Check(count > 1 && home.cleared == cleared + count, [NSString stringWithFormat:@"Clear all clears all %lu", (unsigned long)count]); Check(st.groups.count == 1 && st.groups[0].lead.clock && bead(st.groups[0].key), @"the alarm stays"); Swipe(on(st.groups[0].key), 4, 150); });
    Then(1, ^{ Check(!Button(Find(v, stage), @"Keep"), @"with only an alarm left there is nothing to ask"); Swipe(CGPointMake(200, 250), 0, 200); });
    Then(1, ^{ Check(gPulled > 20, @"outside the bullets Search still opens"); });
    Then(0.8, ^{ for (id r in [[(FakeSection *)home.list.masterList.notificationSections[0] allNotificationRequests] copy]) [home.list removeNotificationRequest:r]; });
    Then(1.8, ^{ UIView *st = Find(v, stage); Check(st == nil || st.hidden, @"nothing left: nothing shown"); NSLog(@"SIMHOST %@", gBad ? @"TESTS FAILED" : @"TESTS OK"); });
    Go();
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
