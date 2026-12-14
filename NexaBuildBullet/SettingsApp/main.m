#import "../Shared.h"
@interface NBSettings : UIViewController
@property(nonatomic,strong) NSMutableDictionary *config;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,strong) UILabel *monitorStatus;
@end
@implementation NBSettings
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"NexaBuild Bullet"; self.view.backgroundColor=UIColor.systemGroupedBackgroundColor; self.config=NBRead();
    UIScrollView *scroll=[UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:scroll];
    UIStackView *stack=[UIStackView new]; stack.axis=UILayoutConstraintAxisVertical; stack.spacing=16; stack.translatesAutoresizingMaskIntoConstraints=NO; [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[[scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],[scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:20],[stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-20],[stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-20],[stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40]]];
    UILabel *heading=[UILabel new]; heading.text=@"RootHide · 0.1.2"; heading.font=[UIFont systemFontOfSize:23 weight:UIFontWeightBold]; [stack addArrangedSubview:heading];
    [self addSwitch:@"Enable bullet" key:@"enabled" to:stack]; [self addSwitch:@"Play notification sounds" key:@"sound" to:stack]; [self addSwitch:@"Haptic feedback" key:@"haptic" to:stack]; [self addSwitch:@"Show build number" key:@"number" to:stack];
    [self addSlider:@"Screen height" key:@"height" min:.30 max:.85 to:stack]; [self addSlider:@"Bullet width" key:@"width" min:.35 max:.65 to:stack];
    UILabel *l=[UILabel new]; l.text=@"Auto hide"; [stack addArrangedSubview:l];
    UISegmentedControl *duration=[[UISegmentedControl alloc] initWithItems:@[@"Tap only",@"3s",@"6s",@"10s",@"15s"]];
    NSArray *values=@[@0,@3,@6,@10,@15]; NSUInteger idx=[values indexOfObject:self.config[@"duration"]]; duration.selectedSegmentIndex=idx==NSNotFound?2:idx;
    [duration addTarget:self action:@selector(duration:) forControlEvents:UIControlEventValueChanged]; [stack addArrangedSubview:duration];
    UIButton *test=[UIButton buttonWithType:UIButtonTypeSystem]; test.configuration=[UIButtonConfiguration filledButtonConfiguration]; [test setTitle:@"Test all 3 bullets in 5 seconds" forState:UIControlStateNormal]; [test addTarget:self action:@selector(test) forControlEvents:UIControlEventTouchUpInside]; [stack addArrangedSubview:test];
    UIButton *check=[UIButton buttonWithType:UIButtonTypeSystem]; [check setTitle:@"Refresh monitoring status" forState:UIControlStateNormal]; [check addTarget:self action:@selector(refreshMonitor) forControlEvents:UIControlEventTouchUpInside]; [stack addArrangedSubview:check];
    self.monitorStatus=[UILabel new]; self.monitorStatus.numberOfLines=0; self.monitorStatus.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; [stack addArrangedSubview:self.monitorStatus]; [self refreshMonitor];
    self.status=[UILabel new]; self.status.numberOfLines=0; self.status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; self.status.textColor=UIColor.secondaryLabelColor; self.status.text=@"Switch to another app after tapping Test. Tap any bullet to dismiss with droplets. Use NexaBuild 1.0.10 → Settings → Background monitoring → Independent RootHide bullet monitor. Tones are selected in NexaBuild."; [stack addArrangedSubview:self.status];
}
- (void)refreshMonitor {
    NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:NBMonitorStatus];
    NSString *status=d[@"status"]?:@"No monitor status yet — open NexaBuild and enable background monitoring.";
    NSNumber *last=d[@"lastChecked"];
    if([last isKindOfClass:NSNumber.class]) {
        NSDate *date=[NSDate dateWithTimeIntervalSince1970:last.doubleValue];
        NSString *formatted=[NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterMediumStyle];
        status=[status stringByAppendingFormat:@"\nLast checked: %@",formatted];
    }
    self.monitorStatus.text=status;
}
- (void)addSwitch:(NSString *)title key:(NSString *)key to:(UIStackView *)stack {
    UISwitch *sw=[UISwitch new]; sw.accessibilityIdentifier=key; sw.on=[self.config[key] boolValue]; [sw addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
    UILabel *l=[UILabel new];l.text=title; UIStackView *row=[[UIStackView alloc] initWithArrangedSubviews:@[l,sw]];row.alignment=UIStackViewAlignmentCenter;row.distribution=UIStackViewDistributionEqualSpacing;[stack addArrangedSubview:row];
}
- (void)addSlider:(NSString *)title key:(NSString *)key min:(float)lo max:(float)hi to:(UIStackView *)stack {
    UILabel *l=[UILabel new];l.text=[NSString stringWithFormat:@"%@ · %.0f%%",title,[self.config[key] doubleValue]*100]; l.accessibilityIdentifier=title; [stack addArrangedSubview:l];
    UISlider *s=[UISlider new];s.minimumValue=lo;s.maximumValue=hi;s.value=[self.config[key] floatValue];s.accessibilityIdentifier=key;[s addTarget:self action:@selector(slide:) forControlEvents:UIControlEventValueChanged];[stack addArrangedSubview:s];
}
- (void)save { if([self.config writeToFile:NBPrefs atomically:YES]) notify_post(NBChanged); else self.status.text=@"Settings could not be saved."; }
- (void)toggle:(UISwitch *)s { self.config[s.accessibilityIdentifier]=@(s.on);[self save]; }
- (void)slide:(UISlider *)s { self.config[s.accessibilityIdentifier]=@(s.value); UIStackView *stack=(UIStackView *)s.superview; NSUInteger i=[stack.arrangedSubviews indexOfObject:s]; if(i>0 && [stack.arrangedSubviews[i-1] isKindOfClass:UILabel.class]) {UILabel *l=(UILabel *)stack.arrangedSubviews[i-1];l.text=[NSString stringWithFormat:@"%@ · %.0f%%",l.accessibilityIdentifier,s.value*100];} [self save]; }
- (void)duration:(UISegmentedControl *)s { self.config[@"duration"]=(@[@0,@3,@6,@10,@15])[s.selectedSegmentIndex];[self save]; }
- (void)test { [self save]; notify_post(NBTest); self.status.text=@"Test requested. Switch apps now. The first bullet appears after 5 seconds."; }
@end
@interface NBApp : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation NBApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds]; self.window.rootViewController=[[UINavigationController alloc] initWithRootViewController:[NBSettings new]]; [self.window makeKeyAndVisible]; return YES;
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(NBApp.class));}}
