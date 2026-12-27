// Runs the real engine against stand-ins for Apple's classes, and takes the pictures.
#import "../NAL.h"
#import <notify.h>
#import <objc/runtime.h>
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
@property(nonatomic, copy) NSString *categoryIdentifier; @property(nonatomic, strong) FakeOptions *options; @property(nonatomic, copy) NSDictionary *supplementaryActions;
@property(nonatomic, copy) NSString *notificationIdentifier, *sectionIdentifier; @property(nonatomic, strong) NSDate *timestamp; @property(nonatomic, strong) FakeContent *content; @property(nonatomic, strong) NSObject *defaultAction; @property(nonatomic) NSUInteger interruptionLevel; @property(nonatomic, copy) NSSet *requestDestinations;
@end
@implementation FakeRequest @end
@interface FakeSection : NSObject @property(nonatomic, strong) NSMutableArray *allNotificationRequests; @end
@implementation FakeSection @end
@interface FakeMaster : NSObject @property(nonatomic, strong) NSMutableArray *notificationSections; @end
@implementation FakeMaster @end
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
@interface CSCombinedListViewController : UIViewController @property(nonatomic, strong) NCNotificationStructuredListViewController *list; @property(nonatomic) NSInteger opened, cleared, asked; @property(nonatomic, strong) NSMutableArray<NSString *> *ran; @property(nonatomic) BOOL stubborn; @end
@implementation CSCombinedListViewController
- (void)viewDidLoad { [super viewDidLoad]; self.list = [NCNotificationStructuredListViewController new]; self.list.delegate = self; [self addChildViewController:self.list]; self.list.view.frame = self.view.bounds; [self.view addSubview:self.list.view]; }
- (void)notificationStructuredListViewController:(id)l requestsExecuteAction:(id)a forNotificationRequest:(FakeRequest *)r requestAuthentication:(__unused BOOL)auth withParameters:(__unused id)p completion:(void (^)(BOOL))done {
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

@interface AppDelegate : UIResponder <UIApplicationDelegate> @property(nonatomic, strong) UIWindow *window; @end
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
        After(2.5, ^{ UISegmentedControl *s = (UISegmentedControl *)Find(root.view, UISegmentedControl.class); s.selectedSegmentIndex = 2; [s sendActionsForControlEvents:UIControlEventValueChanged]; });
        NSUInteger at = [args indexOfObject:@"-scroll"];
        if (at != NSNotFound) After(1.5, ^{ UITableView *t = (UITableView *)Find(root.view, UITableView.class); [t setContentOffset:CGPointMake(0, [args[at + 1] doubleValue]) animated:NO]; });
        return YES;
    }
    CSCombinedListViewController *home = [CSCombinedListViewController new];
    self.window.rootViewController = home; [self.window makeKeyAndVisible];
    CAGradientLayer *sky = [CAGradientLayer layer]; sky.frame = self.window.bounds; sky.colors = @[(id)NALHex(@"#26405E").CGColor, (id)NALHex(@"#5B6F86").CGColor, (id)NALHex(@"#1B2A3A").CGColor]; [home.view.layer insertSublayer:sky atIndex:0];
    UILabel *time = [[UILabel alloc] initWithFrame:CGRectMake(0, 118, self.window.bounds.size.width, 104)]; time.text = @"9:41"; time.textColor = UIColor.whiteColor; time.textAlignment = NSTextAlignmentCenter; time.font = [UIFont systemFontOfSize:98 weight:UIFontWeightSemibold]; [home.view addSubview:time];
    BOOL tests = [scene isEqualToString:@"tests"];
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
- (void)run:(CSCombinedListViewController *)home {
    UIView *v = home.view; Class stage = NALStage.class, cell = NCNotificationListCell.class;
    NSArray *secrets = @[@"481", @"Sara", @"184", @"dinner", @"Omar", @"Budget"];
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
    Then(1, ^{ Check(home.cleared == clearedBefore && AlarmNamed(@"AAAA-1").isSnoozed, @"Clear can't touch a running alarm"); gLong = NO; });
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
    Then(1, ^{ Check(gLong && gTrigger == 1 && [gShown isEqualToString:@"chat"], @"Reply opens Apple's full view of that message"); Check(Find(v, stage).hidden && !Find(v, cell).layer.mask, @"our design steps aside"); gLong = NO; });
    Then(1, ^{ Check(!Find(v, stage).hidden && Find(v, cell).layer.mask, @"and comes back afterwards"); [(NALStage *)Find(v, stage) wake]; Set(@{@"content": @0}); });
    Then(0.8, ^{ Check(!HasText(Find(v, stage), @"Lina"), @"no summary while the text is hidden"); Check(!Button(Find(v, stage), @"Reply"), @"no reply before Face ID"); Press(Find(v, stage), @"View"); });
    Then(1, ^{ Check(home.asked >= 1 && gLong, @"View asks for Face ID, then opens"); gLong = NO; });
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
    Then(0.8, ^{ for (id r in [[(FakeSection *)home.list.masterList.notificationSections[0] allNotificationRequests] copy]) [home.list removeNotificationRequest:r]; });
    Then(0.8, ^{ UIView *st = Find(v, stage); Check(st == nil || st.hidden, @"nothing left: nothing shown"); NSLog(@"SIMHOST %@", gBad ? @"TESTS FAILED" : @"TESTS OK"); });
    Go();
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
