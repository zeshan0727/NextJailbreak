#import <UIKit/UIKit.h>
#import <notify.h>
static CFStringRef const Domain=CFSTR("com.nextsolution.processguard");
static id PGReadPreference(NSString *k,id d){CFPreferencesAppSynchronize(Domain);return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k,Domain))?:d;}
static void PGWritePreference(NSString *k,id v){CFPreferencesSetAppValue((__bridge CFStringRef)k,(__bridge CFPropertyListRef)v,Domain);CFPreferencesAppSynchronize(Domain);notify_post("com.nextsolution.processguard.changed");}
static NSDictionary *sw(NSString *title,NSString *key,BOOL d,NSString *icon){return @{@"title":title,@"key":key,@"default":@(d),@"kind":@"switch",@"icon":icon};}
static NSDictionary *choice(NSString *title,NSString *key,id d,NSArray *values,NSArray *labels,NSString *icon){return @{@"title":title,@"key":key,@"default":d,@"values":values,@"labels":labels,@"kind":@"choice",@"icon":icon};}
static NSDictionary *act(NSString *title,NSString *key,NSString *icon){return @{@"title":title,@"key":key,@"kind":@"action",@"icon":icon};}
@interface PGSettings : UITableViewController
@property(nonatomic,strong) NSArray *sections;
@property(nonatomic,copy) NSString *connection;
@property(nonatomic) int ackToken;
@property(nonatomic) int visibleToken;
@end
@implementation PGSettings
- (void)viewDidLoad {
 [super viewDidLoad]; self.title=@"Process Guard"; self.connection=@"Checking SpringBoard…";
 self.navigationController.navigationBar.prefersLargeTitles=YES;self.tableView.backgroundColor=UIColor.systemGroupedBackgroundColor;
 self.sections=@[
 @{@"title":@"SYSTEM OVERLAY",@"footer":@"Alerts are drawn by the jailbreak tweak in SpringBoard. The settings app does not need to remain open.",@"rows":@[
 sw(@"Enable Process Guard",@"Enabled",YES,@"power"),sw(@"Show on lock screen",@"LockScreen",YES,@"lock"),sw(@"Haptic feedback",@"Haptics",YES,@"waveform"),sw(@"Temperature glow",@"Glow",YES,@"thermometer"),sw(@"Start expanded",@"StartExpanded",NO,@"arrow.up.left.and.arrow.down.right"),
 choice(@"Auto-dismiss",@"DismissSeconds",@0,@[@0,@10,@20,@30],@[@"Manual",@"10 seconds",@"20 seconds",@"30 seconds"],@"timer")]},
 @{@"title":@"TEST FLOATING ALERT",@"footer":@"The five-second countdown runs inside SpringBoard. All values and process actions are simulated in this build.",@"rows":@[
 choice(@"Temperature grade",@"Grade",@"critical",@[@"cool",@"warm",@"hot",@"critical"],@[@"Green · Cool",@"Yellow · Warm",@"Orange · Hot",@"Red · Critical"],@"thermometer.sun"),act(@"Show test alert after 5 seconds",@"test",@"play.circle.fill"),act(@"Check tweak connection",@"ping",@"antenna.radiowaves.left.and.right")]},
 @{@"title":@"DETECTION & ALERTS · PREVIEW",@"footer":@"These detection preferences are saved for the future monitoring engine. Test 2 does not sample real processes or estimate per-process battery drain.",@"rows":@[
 sw(@"Monitor sustained CPU usage",@"MonitorCPU",YES,@"cpu"),sw(@"Monitor battery impact",@"MonitorBattery",YES,@"battery.75"),sw(@"Monitor thermal pressure",@"MonitorThermal",YES,@"flame"),
 choice(@"CPU threshold",@"CPUThreshold",@50,@[@20,@30,@40,@50,@60,@70,@80],@[@"20%",@"30%",@"40%",@"50%",@"60%",@"70%",@"80%"],@"speedometer"),
 choice(@"Battery impact threshold",@"BatteryThreshold",@"high",@[@"moderate",@"high",@"veryhigh"],@[@"Moderate",@"High",@"Very high"],@"battery.25"),
 choice(@"Minimum sustained usage",@"MinimumDuration",@60,@[@15,@30,@60,@120,@300,@600],@[@"15 seconds",@"30 seconds",@"1 minute",@"2 minutes",@"5 minutes",@"10 minutes"],@"clock"),
 choice(@"Alert cooldown",@"Cooldown",@300,@[@60,@300,@600,@900],@[@"1 minute",@"5 minutes",@"10 minutes",@"15 minutes"],@"hourglass")]},
 @{@"title":@"PROCESS CONTROL",@"footer":@"Buttons can be enabled or hidden on the floating test card. Real CPU limiting and killing remain disabled.",@"rows":@[
 sw(@"Show limit to 10%",@"Limit10",YES,@"gauge.with.dots.needle.33percent"),sw(@"Show limit to 5%",@"Limit5",YES,@"gauge.with.dots.needle.0percent"),sw(@"Show kill process",@"Kill",YES,@"xmark.octagon"),sw(@"Confirm before kill",@"ConfirmKill",YES,@"checkmark.shield"),sw(@"Show ignore option",@"Ignore",YES,@"bell.slash")]},
 @{@"title":@"IGNORED PROCESSES",@"footer":@"The demo exclusion is persistent. Manual test alerts bypass exclusions so they can always be tested.",@"rows":@[act(@"Ignored processes",@"ignored",@"list.bullet"),act(@"Reset ignored demo process",@"reset",@"arrow.counterclockwise")]},
 @{@"title":@"ABOUT",@"footer":@"Process Guard 0.1.1 · RootHide · Test 2. No standard iOS notification delivery.",@"rows":@[act(@"Tweak connection status",@"status",@"info.circle")]}
 ];
 UIView *header=[[UIView alloc] initWithFrame:CGRectMake(0,0,self.tableView.bounds.size.width,126)];
 UIImageView *iv=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"cpu"]];iv.tintColor=UIColor.whiteColor;iv.backgroundColor=UIColor.systemIndigoColor;iv.layer.cornerRadius=18;iv.contentMode=UIViewContentModeCenter;iv.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:32 weight:UIImageSymbolWeightSemibold];iv.translatesAutoresizingMaskIntoConstraints=NO;
 UILabel *title=[UILabel new];title.text=@"System protection";title.font=[UIFont systemFontOfSize:21 weight:UIFontWeightBold];title.translatesAutoresizingMaskIntoConstraints=NO;
 UILabel *sub=[UILabel new];sub.text=@"Independent floating alerts\nROOT HIDE · UI TEST";sub.numberOfLines=2;sub.font=[UIFont systemFontOfSize:13];sub.textColor=UIColor.secondaryLabelColor;sub.translatesAutoresizingMaskIntoConstraints=NO;
 [header addSubview:iv];[header addSubview:title];[header addSubview:sub];
 [NSLayoutConstraint activateConstraints:@[[iv.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:22],[iv.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],[iv.widthAnchor constraintEqualToConstant:68],[iv.heightAnchor constraintEqualToConstant:68],[title.leadingAnchor constraintEqualToAnchor:iv.trailingAnchor constant:14],[title.topAnchor constraintEqualToAnchor:iv.topAnchor constant:5],[title.trailingAnchor constraintLessThanOrEqualToAnchor:header.trailingAnchor constant:-15],[sub.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],[sub.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:5],[sub.trailingAnchor constraintLessThanOrEqualToAnchor:header.trailingAnchor constant:-15]]];
 self.tableView.tableHeaderView=header;
 __weak typeof(self) weak=self; int a=0,v=0;
 notify_register_dispatch("com.nextsolution.processguard.ack",&a,dispatch_get_main_queue(),^(int t){PGSettings *s=weak;if(s){s.connection=@"SpringBoard connected";[s.tableView reloadData];}});
 notify_register_dispatch("com.nextsolution.processguard.visible",&v,dispatch_get_main_queue(),^(int t){PGSettings *s=weak;if(s){s.connection=@"Overlay displayed";[s.tableView reloadData];}});
 self.ackToken=a;self.visibleToken=v;[self ping];
}
- (void)viewWillAppear:(BOOL)a{[super viewWillAppear:a];[self.tableView reloadData];}
- (void)dealloc{if(_ackToken)notify_cancel(_ackToken);if(_visibleToken)notify_cancel(_visibleToken);}
- (void)ping{self.connection=@"Checking SpringBoard…";notify_post("com.nextsolution.processguard.ping");__weak typeof(self) weak=self;dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{PGSettings *s=weak;if([s.connection isEqualToString:@"Checking SpringBoard…"]){s.connection=@"No response · respring";[s.tableView reloadData];}});}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return self.sections.count;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return [self.sections[s][@"rows"] count];}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return self.sections[s][@"title"];}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return self.sections[s][@"footer"];}
- (NSDictionary *)row:(NSIndexPath *)p{return self.sections[p.section][@"rows"][p.row];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 NSDictionary *r=[self row:p]; NSString *key=r[@"key"],*kind=r[@"kind"];
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];c.textLabel.text=r[@"title"];c.textLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightMedium];c.textLabel.numberOfLines=2;
 c.imageView.image=[UIImage systemImageNamed:r[@"icon"]] ?: [UIImage systemImageNamed:@"gearshape"];c.imageView.tintColor=UIColor.systemIndigoColor;
 if([kind isEqual:@"switch"]){UISwitch *s=[UISwitch new];s.on=[PGReadPreference(key,r[@"default"]) boolValue];[s addAction:[UIAction actionWithHandler:^(__kindof UIAction *a){UISwitch *sender=(UISwitch *)a.sender;PGWritePreference(key,@(sender.on));}] forControlEvents:UIControlEventValueChanged];c.accessoryView=s;c.selectionStyle=UITableViewCellSelectionStyleNone;}
 else if([kind isEqual:@"choice"]){NSUInteger i=[r[@"values"] indexOfObject:PGReadPreference(key,r[@"default"])];c.detailTextLabel.text=i<[r[@"labels"] count]?r[@"labels"][i]:@"Default";c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;}
 else{c.textLabel.textColor=UIColor.systemBlueColor;if([key isEqual:@"ignored"]){c.detailTextLabel.text=[PGReadPreference(@"IgnoredDemo",@NO) boolValue]?@"1 ignored":@"None";c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;}if([key isEqual:@"status"]||[key isEqual:@"ping"])c.detailTextLabel.text=self.connection;}
 return c;
}
- (void)message:(NSString *)title text:(NSString *)text{UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];[self presentViewController:a animated:YES completion:nil];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];NSDictionary *r=[self row:p];NSString *key=r[@"key"];
 if([r[@"kind"] isEqual:@"choice"]){UIAlertController *a=[UIAlertController alertControllerWithTitle:r[@"title"] message:nil preferredStyle:UIAlertControllerStyleAlert];NSArray *values=r[@"values"],*labels=r[@"labels"];for(NSUInteger i=0;i<values.count;i++){id v=values[i];NSString *title=labels[i];if([PGReadPreference(key,r[@"default"]) isEqual:v])title=[@"✓ " stringByAppendingString:title];[a addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){PGWritePreference(key,v);[t reloadData];}]];}[a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];return;}
 if([key isEqual:@"test"]){if(![PGReadPreference(@"Enabled",@YES) boolValue]){[self message:@"Process Guard is disabled" text:@"Enable it first."];return;}self.connection=@"Test requested…";int n=notify_post("com.nextsolution.processguard.test");[self message:n==0?@"Test scheduled":@"IPC error" text:n==0?@"Leave the app now. The tweak will attempt to display its overlay in 5 seconds.":@"Respring and check the tweak connection."];[t reloadData];}
 if([key isEqual:@"ping"]||[key isEqual:@"status"]){[self ping];[t reloadData];}
 if([key isEqual:@"reset"]){PGWritePreference(@"IgnoredDemo",@NO);notify_post("com.nextsolution.processguard.reset");[t reloadData];}
 if([key isEqual:@"ignored"]){BOOL ignored=[PGReadPreference(@"IgnoredDemo",@NO) boolValue];UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Ignored processes" message:ignored?@"demo.worker":@"No ignored processes." preferredStyle:UIAlertControllerStyleAlert];if(ignored)[a addAction:[UIAlertAction actionWithTitle:@"Remove demo.worker" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){PGWritePreference(@"IgnoredDemo",@NO);notify_post("com.nextsolution.processguard.reset");[t reloadData];}]];[a addAction:[UIAlertAction actionWithTitle:@"Done" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];}
}
@end
@interface PGDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation PGDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts{
 self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];self.window.rootViewController=[[UINavigationController alloc]initWithRootViewController:[[PGSettings alloc]initWithStyle:UITableViewStyleInsetGrouped]];[self.window makeKeyAndVisible];return YES;
}
@end
int main(int argc,char *argv[]){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(PGDelegate.class));}}
