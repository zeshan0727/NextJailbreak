#import <UIKit/UIKit.h>
#import "../Shared.h"

static NSArray<NSString *> *StageTitles(void) {
    return @[@"Tweak injection · Bridge",@"Native feature response",@"Native pairing camera",
        @"Bluetooth available",@"Native discovery started",@"Watch candidate matched",
        @"EP discovery callback",@"Pairing request initiated",@"Authenticated handshake progress",
        @"Compatibility negotiation",@"Device registration",@"Pairing complete",@"Persistent connection"];
}
static NSString *ReadLog(void) {
    int fd=NWOpen(@"events.log",O_RDONLY);
    if (fd<0) return errno==ENOENT ? @"" : nil;
    struct stat st;
    NSString *log=nil;
    if (fstat(fd,&st)==0 && st.st_size>=0 && st.st_size<=512*1024) {
        NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)st.st_size];
        if (read(fd,data.mutableBytes,data.length)==(ssize_t)data.length)
            log=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    }
    close(fd);
    return log;
}
static NWEvidence Parse(NSString *log) {
    NWEvidence e={0};
    for (NSString *line in [log componentsSeparatedByString:@"\n"]) {
        unsigned long long wall=0,ms=0,tag=0;
        char process[20],code[48];
        if (sscanf(line.UTF8String,"%llu %llu %19s %llu %47s",&wall,&ms,process,&tag,code)!=5) continue;
        if (strcmp(process,"Bridge") && strcmp(process,"nanoregistryd")) continue;
        NWConsume(&e,tag,ms,code);
    }
    return e;
}
static NSString *Transport(NWEvidence e) {
    if (e.direct && e.relay) return @"Both native paths entered";
    if (e.relay) return @"Network Relay";
    if (e.direct) return @"Direct Bluetooth";
    return @"Not observed";
}
static NSString *LaunchValue(NWBootChoice choice) {
    switch (choice) {
        case NWBootSelected: return @"OFF → ON";
        case NWBootNativeOn: return @"ON → ON (native)";
        case NWBootNoABI: return @"OFF → OFF (method check incomplete)";
        case NWBootHeld: return @"OFF → OFF (safety hold)";
        case NWBootDisabled: return @"OFF → OFF (switch off)";
        default: return @"No query observed";
    }
}
static NSString *FirstRelay(NWEvidence e) {
    NWBootReport b=e.boot;
    if (!b.started) return @"NanoRegistry launch not recorded";
    if (!b.firstQuery) return b.recovery?@"Safety hold":@"No pre-pairing query recorded";
    NSString *value=LaunchValue(b.first);
    if (b.firstQuery<b.started) return value;
    NSString *time=[NSString stringWithFormat:@"%@, %.3f s after daemon launch",
                    value,(b.firstQuery-b.started)/1000.0];
    if (b.bridgeAtQuery && b.firstQuery>=b.bridgeAtQuery)
        return [time stringByAppendingFormat:@", %llu ms after Bridge",
                (unsigned long long)(b.firstQuery-b.bridgeAtQuery)];
    return time;
}
static NSString *ClosedQuery(NWEvidence e) {
    if (!e.lateQuery) return @"Not observed";
    NSString *value=e.lateNative?@"ON":@"OFF";
    if (!e.endedAt || e.lateAt<e.endedAt) return [value stringByAppendingString:@" (unchanged)"];
    return [NSString stringWithFormat:@"%@ (unchanged), %llu ms after end",value,
            (unsigned long long)(e.lateAt-e.endedAt)];
}
static NSString *Decision(NWEvidence e) {
    if (e.selected) return @"Relay option enabled for a real query";
    if (e.nativeRelay) return @"Already enabled by iOS";
    if (e.unavailable) return @"Native methods unconfirmed, left unchanged";
    if (e.query) return @"Experiment disabled for this query";
    if (e.earlyQuery) return @"No query during pairing. An idle read was left unchanged.";
    return @"No query during pairing";
}
static NSString *Summary(NWEvidence e) {
    if (e.unsupported) return @"Inactive on this build. This test requires iOS 16.0 (20A362).";
    if (!e.live) return [NSString stringWithFormat:@"First relay query · %@\nPair normally in the Watch app.",FirstRelay(e)];
    if (!e.attempt) return e.camera ? @"Camera opened. No pairing request recorded yet." :
                                      @"Bridge loaded. Waiting for the native pairing camera.";
    NWStatus s[NWStageCount]; NWStages(&e,s);
    NSString *outcome=@"Waiting for native discovery.";
    if (e.incompatible) outcome=@"The Watch app reported that the iPhone software is too old.";
    else if (e.epFailure) outcome=@"Native pairing reported a failure.";
    else if (s[NWCompletion]==NWPass) outcome=@"The paired Watch was active and setup was confirmed.";
    else if (e.scanFailed) outcome=@"CoreBluetooth rejected the scan.";
    else if (e.callback && e.candidate) outcome=@"Native discovery and a Watch match were observed. Pairing is unconfirmed.";
    else if (e.callback) outcome=@"EP received a peripheral. No Watch match confirmed.";
    else if (e.central || e.routeOther) outcome=@"A central delegate received a peripheral. No EP discovery callback recorded.";
    else if (e.raw) outcome=@"CoreBluetooth handled a result. No central delegate delivery recorded.";
    else if (e.endedAt && e.endedAt>=e.startAt)
        outcome=[NSString stringWithFormat:@"Transaction ended after %.1f s with no EP discovery callback recorded.",(e.endedAt-e.startAt)/1000.0];
    else if (e.warning) outcome=@"Native discovery raised a Bluetooth warning.";
    return [NSString stringWithFormat:@"First relay query · %@\nNative path · %@\n%@",FirstRelay(e),Transport(e),outcome];
}
static NSString *Delivery(NWEvidence e) {
    NSString *warning=e.warningAt && e.scanAt && e.warningAt>=e.scanAt ?
        [NSString stringWithFormat:@"%.3f s after scan start",(e.warningAt-e.scanAt)/1000.0] : @"Not timed";
    NSString *end=e.endedAt && e.endedAt>=e.startAt ?
        [NSString stringWithFormat:@"%.3f s after request",(e.endedAt-e.startAt)/1000.0] : @"Not timed";
    return [NSString stringWithFormat:@"First pre-pairing query (original → returned) · %@\n"
        @"Relay during setup · %@\nNative path · %@\nRelay after close · %@\n"
        @"First delivery observed at each layer\nCoreBluetooth handler · %@\nCentral delegate · %@\n"
        @"NanoRegistry delegate · %@\nEP discovery delegate · %@\nWarning · %@\nEnd · %@\n\n",
        FirstRelay(e),Decision(e),Transport(e),ClosedQuery(e),e.raw?@"Yes":@"Not observed",e.central?@"Yes":@"Not observed",
        e.routeOther?@"Yes":@"Not observed",e.callback?@"Yes":@"Not observed",warning,end];
}
static UIColor *StatusColor(NWStatus s) {
    switch (s) {
        case NWPass: return UIColor.systemGreenColor;
        case NWFailed: return UIColor.systemRedColor;
        case NWNotObserved: return UIColor.systemOrangeColor;
        default: return UIColor.secondaryLabelColor;
    }
}
@interface Monitor : UITableViewController
@property(nonatomic,strong) UISwitch *master;
@property(nonatomic,strong) UISwitch *experiment;
@property(nonatomic,copy) NSString *report;
@property(nonatomic,copy) NSString *summary;
@property(nonatomic,copy) NSString *notice;
@property(nonatomic,copy) NSArray<NSNumber *> *stages;
@property(nonatomic) BOOL ready;
@end
@implementation Monitor
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"NextWatch";
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(refresh)];
    self.master=[UISwitch new]; self.experiment=[UISwitch new];
    [self.master addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];
    [self.experiment addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];
    self.tableView.estimatedRowHeight=54;
    self.tableView.rowHeight=UITableViewAutomaticDimension;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(activated:)
          name:UIApplicationDidBecomeActiveNotification object:nil];
    [self refresh];
}
- (void)activated:(NSNotification *)notification { [self refresh]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refresh]; }
- (void)refresh {
    self.ready=NWPrepare();
    NWSettings settings=self.ready ? NWGetSettings() : (NWSettings){0,0};
    self.master.on=settings.enabled;
    self.experiment.on=settings.experiment;
    self.master.enabled=self.ready;
    self.experiment.enabled=self.ready && settings.enabled;
    NSString *log=self.ready ? ReadLog() : nil;
    NWEvidence evidence=Parse(log ?: @"");
    NWStatus status[NWStageCount];
    NWStages(&evidence,status);
    self.summary=!log ? @"Log storage unavailable. Check the RootHide install." :
        !settings.enabled ? @"Off. The last captured attempt is shown below." : Summary(evidence);
    NSArray<NSString *> *titles=StageTitles();
    NSMutableArray<NSNumber *> *items=[NSMutableArray array];
    NSMutableString *report=[NSMutableString stringWithFormat:
        @"NextWatch %@ • Relay First Query Test\n%@\nCaptured %@\nMaster %@ • Experiment %@\n%@\n\n",
        NW_VERSION,NSProcessInfo.processInfo.operatingSystemVersionString,NSDate.date,
        settings.enabled?@"on":@"off",settings.experiment?@"on":@"off",self.summary];
    if (evidence.attempt) [report appendString:Delivery(evidence)];
    for (unsigned i=0;i<NWStageCount;i++) {
        NWStatus s=log ? status[i] : NWUnavailable;
        [items addObject:@(s)];
        [report appendFormat:@"%02u  %@   %s\n",i+1,titles[i],NWStatusName(s)];
    }
    [report appendString:@"\nA Watch candidate needs a native match backed by a discovery callback or a confirmed paired registry entry. "
        @"Handshake progress requires an EP success outcome and a paired device match. Compatibility success requires confirmed setup. "
        @"Persistence requires positive connection readings at least 60 seconds apart after setup. "
        @"The relay response and the actual transport are separate. A transaction ending alone never proves pairing. The log omits device names, discovery payloads and pairing codes.\n\n"];
    [report appendString:@"Timeline • Unix ms / monotonic ms / process / attempt / event\n"];
    [report appendString:log ?: @"UNAVAILABLE\n"];
    self.stages=items;
    self.report=report;
    [self.tableView reloadData];
}
- (void)change:(UISwitch *)sender {
    NWSettings s={self.master.isOn,self.experiment.isOn};
    if (!NWWrite(@"mode",&s,sizeof(s))) self.notice=@"Couldn’t save settings. Previous values restored.";
    else {
        if (!s.enabled) unlink(NWPath(@"window").fileSystemRepresentation);
        else if (!s.experiment) NWCloseWindow(NWCurrent().tick);
        uint32_t result=notify_post(NW_NOTIFY);
        self.notice=result==NOTIFY_STATUS_OK ? @"Saved. Restart userspace to apply the change from the first query." :
            @"Saved. Restart userspace before pairing to pick up these settings.";
    }
    [self refresh];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section==0?2:section==1?4:(NSInteger)self.stages.count;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (!section) return [NSString stringWithFormat:@"Relay First Query Test  ·  %@",NW_VERSION];
    return section==1?@"Diagnostic report":@"Latest pairing attempt";
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (!section) return @"Try Network Relay applies to native requests on the first NanoRegistry relay query before pairing and during camera pairing. Restart userspace after changing a switch. An ON response does not guarantee the relay path.";
    if (section==1) return self.notice.length ? [NSString stringWithFormat:@"%@\n%@",self.notice,self.summary] : self.summary;
    return @"Not observed means evidence is missing. A Bluetooth result alone cannot identify your Watch. Connection checks require readings a minute apart.";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *content=[cell defaultContentConfiguration];
    content.textProperties.numberOfLines=0;
    cell.selectionStyle=UITableViewCellSelectionStyleNone;
    if (index.section==0) {
        content.text=index.row==0?@"Enable NextWatch":@"Try Network Relay";
        cell.accessoryView=index.row==0?self.master:self.experiment;
        cell.accessoryView.accessibilityLabel=content.text;
    } else if (index.section==1) {
        content.text=@[@"Copy Entire Log",@"Export Log",@"View Report",@"Clear Logs"][index.row];
        content.image=[UIImage systemImageNamed:@[@"doc.on.doc",@"square.and.arrow.up",@"doc.text.magnifyingglass",@"trash"][index.row]];
        content.textProperties.color=index.row==3?UIColor.systemRedColor:self.view.tintColor;
        content.imageProperties.tintColor=content.textProperties.color;
        cell.selectionStyle=UITableViewCellSelectionStyleDefault;
    } else {
        NWStatus state=(NWStatus)self.stages[index.row].intValue;
        content.text=[NSString stringWithFormat:@"%02ld   %@",(long)index.row+1,StageTitles()[index.row]];
        content.secondaryText=[NSString stringWithUTF8String:NWStatusName(state)];
        content.secondaryTextProperties.color=StatusColor(state);
        content.secondaryTextProperties.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        content.image=[UIImage systemImageNamed:state==NWPass?@"checkmark.circle.fill":
                       state==NWFailed?@"xmark.circle.fill":state==NWNotObserved?@"eye.slash":@"circle"];
        content.imageProperties.tintColor=StatusColor(state);
    }
    cell.contentConfiguration=content;
    return cell;
}
- (void)copyLog {
    UIPasteboard.generalPasteboard.string=self.report;
    self.notice=@"Entire report copied.";
    [self.tableView reloadData];
}
- (void)saveLog:(NSIndexPath *)index {
    NSString *path=NWPath(@"NextWatch-1.1.8-report.txt");
    if (!self.ready || ![self.report writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]) {
        self.notice=@"Couldn’t export. Copy Entire Log is still available.";
        [self.tableView reloadData]; return;
    }
    @try {
        NSURL *url=[NSURL fileURLWithPath:path];
        UIActivityViewController *sheet=[[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
        UIPopoverPresentationController *pop=sheet.popoverPresentationController;
        pop.sourceView=self.tableView;
        pop.sourceRect=[self.tableView rectForRowAtIndexPath:index];
        if (!self.presentedViewController && self.view.window) [self presentViewController:sheet animated:YES completion:nil];
    } @catch (__unused NSException *exception) {
        self.notice=@"Sharing unavailable. The report was saved locally. Copy Entire Log remains available.";
        [self.tableView reloadData];
    }
}
- (void)showReport {
    UIViewController *vc=[UIViewController new]; vc.title=@"Pairing report";
    UITextView *view=[[UITextView alloc] initWithFrame:CGRectZero];
    view.editable=NO; view.alwaysBounceVertical=YES;
    view.backgroundColor=UIColor.systemBackgroundColor;
    view.font=[UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    view.textContainerInset=UIEdgeInsetsMake(12,12,24,12);
    view.text=self.report; vc.view=view;
    [self.navigationController pushViewController:vc animated:YES];
}
- (void)clearLogs {
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Clear NextWatch logs?"
        message:@"This removes the local 1.1.8 report and attempt history. Your settings and Watch data stay intact."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Clear Logs" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){
        BOOL ok=self.ready;
        if (ok) for (NSString *item in @[@"window",@"events.log",@"NextWatch-1.1.8-report.txt"]) {
            if (unlink(NWPath(item).fileSystemRepresentation)!=0 && errno!=ENOENT) ok=NO;
        }
        self.notice=ok ? @"Local logs cleared." : @"Some log files could not be cleared.";
        [self refresh];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES];
    if (index.section!=1) return;
    [self refresh];
    switch (index.row) {
        case 0: [self copyLog]; break;
        case 1: [self saveLog:index]; break;
        case 2: [self showReport]; break;
        case 3: [self clearLogs]; break;
    }
}
@end

@interface Delegate : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation Delegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    Monitor *monitor=[[Monitor alloc] initWithStyle:UITableViewStyleInsetGrouped];
    self.window.rootViewController=[[UINavigationController alloc] initWithRootViewController:monitor];
    [self.window makeKeyAndVisible]; return YES;
}
@end
int main(int argc,char **argv) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(Delegate.class)); }
}
