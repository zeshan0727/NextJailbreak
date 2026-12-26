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
@interface FakeRequest : NSObject
@property(nonatomic, copy) NSString *notificationIdentifier, *sectionIdentifier; @property(nonatomic, strong) NSDate *timestamp; @property(nonatomic, strong) FakeContent *content; @property(nonatomic, strong) NSObject *defaultAction; @property(nonatomic) NSUInteger interruptionLevel; @property(nonatomic, copy) NSSet *requestDestinations;
@end
@implementation FakeRequest @end
@interface FakeSection : NSObject @property(nonatomic, strong) NSMutableArray *allNotificationRequests; @end
@implementation FakeSection @end
@interface FakeMaster : NSObject @property(nonatomic, strong) NSMutableArray *notificationSections; @end
@implementation FakeMaster @end
@interface NCNotificationListCell : UIView @end
@implementation NCNotificationListCell @end
@interface CSAdjunctItemView : UIView @end
@implementation CSAdjunctItemView @end
@interface NCNotificationStructuredListViewController : UIViewController
@property(nonatomic, strong) FakeMaster *masterList; @property(nonatomic, weak) id delegate; @property(nonatomic) BOOL deviceAuthenticated;
@end
@implementation NCNotificationStructuredListViewController
- (void)viewDidLoad { [super viewDidLoad]; self.masterList = [FakeMaster new]; FakeSection *s = [FakeSection new]; s.allNotificationRequests = [NSMutableArray array]; self.masterList.notificationSections = [@[s] mutableCopy]; }
- (NSMutableArray *)all { return [self.masterList.notificationSections[0] allNotificationRequests]; }
- (void)insertNotificationRequest:(id)r { [[self all] addObject:r]; NCNotificationListCell *c = [[NCNotificationListCell alloc] initWithFrame:CGRectMake(10, 400 + 80 * [self all].count, 380, 70)]; c.backgroundColor = UIColor.magentaColor; [self.view addSubview:c]; }
- (void)modifyNotificationRequest:(__unused id)r {}
- (void)removeNotificationRequest:(id)r { [[self all] removeObject:r]; }
@end
@interface CSCombinedListViewController : UIViewController @property(nonatomic, strong) NCNotificationStructuredListViewController *list; @property(nonatomic) NSInteger opened, cleared; @end
@implementation CSCombinedListViewController
- (void)viewDidLoad { [super viewDidLoad]; self.list = [NCNotificationStructuredListViewController new]; self.list.delegate = self; [self addChildViewController:self.list]; self.list.view.frame = self.view.bounds; [self.view addSubview:self.list.view]; }
- (void)notificationStructuredListViewController:(id)l requestsExecuteAction:(__unused id)a forNotificationRequest:(__unused id)r requestAuthentication:(__unused BOOL)auth withParameters:(__unused id)p completion:(void (^)(BOOL))done { self.opened++; done(YES); }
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
        [home.list insertNotificationRequest:r];
    }
    After(0.5, ^{ notify_post(NALReloadName.UTF8String); NALSimLock(YES); });
    if ([args containsObject:@"-dock"]) { [NALConfig write:args[[args indexOfObject:@"-dock"] + 1].integerValue ? @1 : @0 key:@"charge"]; After(1, ^{ [NCCard cardIn:home.view]; }); }
    if ([args containsObject:@"-expand"]) After(2, ^{ NALStage *st = (NALStage *)Find(home.view, NALStage.class); [st performSelector:@selector(expand:) withObject:st.groups[2].key]; });
    if (tests) [self run:home];
    return YES;
}
static NSMutableArray *gSteps;
static void Then(double wait, void (^b)(void)) { if (!gSteps) gSteps = [NSMutableArray array]; [gSteps addObject:@[@(wait), [b copy]]]; }
static void Go(void) { if (!gSteps.count) return; NSArray *s = gSteps[0]; [gSteps removeObjectAtIndex:0]; After([s[0] doubleValue], ^{ ((void (^)(void))s[1])(); Go(); }); }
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
