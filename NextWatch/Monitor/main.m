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
    else if (e.epDeviceDisplayable && !e.transaction) outcome=@"EP listed the Watch candidate as displayable, but no native pairing transaction was observed.";
    else if (e.epDeviceDisplayable) outcome=@"EP listed the Watch candidate as displayable, but the pairing transaction did not use it.";
    else if (e.gattConnected) outcome=[NSString stringWithFormat:@"Connected to the Watch candidate and listed %u Bluetooth services. EP recorded no discovery callback.",e.gattServices];
    else if (e.gattStarted) outcome=@"Tried to connect to the Watch candidate. See the connection probe for the result.";
    else if (e.candidateAdv) outcome=@"A Watch candidate broadcast was selected but no connection was attempted.";
    else if (e.nameMatch && e.forwardedByName) outcome=@"The Watch's broadcast was found by its pairing name and passed to the native pairing code. EP recorded no discovery callback.";
    else if (e.nameMatch) outcome=@"The Watch's broadcast was found by its pairing name. EP recorded no discovery callback.";
    else if (e.relaxed && e.nameReady && e.rawAny && !e.advMatch) outcome=@"No nearby broadcast carried the pairing name from the camera code or the Watch pairing ID.";
    else if (e.relaxed && e.advMatch) outcome=@"A broadcast with the Watch pairing ID arrived and was passed to the native pairing code. EP recorded no discovery callback.";
    else if (e.relaxed && e.rawAny) outcome=@"The widened scan received nearby broadcasts, but none carried the Watch pairing ID.";
    else if (e.relaxed) outcome=@"The widened scan received no broadcasts at all.";
    else if (e.central || e.routeOther) outcome=@"A central delegate received a peripheral. No EP discovery callback recorded.";
    else if (e.raw) outcome=@"CoreBluetooth handled a result. No central delegate delivery recorded.";
    else if (e.endedAt && e.endedAt>=e.startAt)
        outcome=[NSString stringWithFormat:@"Transaction ended after %.1f s with no EP discovery callback recorded.",(e.endedAt-e.startAt)/1000.0];
    else if (e.warning) outcome=@"Native discovery raised a Bluetooth warning.";
    return [NSString stringWithFormat:@"First relay query · %@\nNative path · %@\n%@",FirstRelay(e),Transport(e),outcome];
}
static NSString *Since(uint64_t at,uint64_t base) {
    if (!at) return @"Not observed";
    if (!base || at<base) return @"Observed before the request";
    return [NSString stringWithFormat:@"+%.3f s after request",(at-base)/1000.0];
}
static NSString *Verdict(NWEvidence e) {
    switch (NWPathFor(e.direct,e.relay,e.boot.first)) {
        case NWPathNativeDirect: return @"iOS chose direct Bluetooth. No relay override was applied.";
        case NWPathNativeRelay: return @"iOS chose Network Relay without an override.";
        case NWPathOverrideRelay: return @"The relay override answered ON and iOS entered Network Relay.";
        case NWPathOverrideIgnored: return @"The relay override answered ON but iOS used direct Bluetooth.";
        case NWPathBoth: return @"iOS entered both transactions.";
        default: return @"No native transaction observed";
    }
}
// Detail lines for the latest attempt and the current daemon launch. Values are copied
// from the log as written. Nothing here changes a stage result.
typedef struct {
    NSMutableArray<NSString *> *trace,*problems,*centrals,*failures;
    NSString *filter,*options,*bt,*summary;
    NSString *relax,*adv,*advTiming,*appleTypes,*advMatch;
    NSString *camera,*nameState,*nameSummary,*nameShape;
    NSMutableArray<NSString *> *near;
    NSString *candidate,*gattDone;
    NSMutableArray<NSString *> *epDevice;
    NSMutableArray<NSString *> *camOptions,*versions,*gatt;
    unsigned idle;
} NWDetails;
static NWDetails Details(NSString *log,NWEvidence e) {
    NWDetails d={[NSMutableArray array],[NSMutableArray array],[NSMutableArray array],[NSMutableArray array],
                 nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,[NSMutableArray array],
                 nil,nil,[NSMutableArray array],[NSMutableArray array],[NSMutableArray array],[NSMutableArray array],0};
    NSArray<NSString *> *lines=[log componentsSeparatedByString:@"\n"];
    NSInteger daemonLive=-1,bridgeLive=-1;
    for (NSInteger i=0;i<(NSInteger)lines.count;i++) {
        if ([lines[i] rangeOfString:@" nanoregistryd 0 DAEMON_LIVE"].location!=NSNotFound) daemonLive=i;
        if ([lines[i] rangeOfString:@" Bridge 0 BRIDGE_LIVE"].location!=NSNotFound) bridgeLive=i;
    }
    for (NSInteger i=0;i<(NSInteger)lines.count;i++) {
        const char *line=lines[i].UTF8String;
        unsigned long long wall=0,ms=0,tag=0;
        char process[20],code[48];
        int used=0;
        if (!line || sscanf(line,"%llu %llu %19s %llu %47s%n",&wall,&ms,process,&tag,code,&used)!=5) continue;
        const bool daemon=!strcmp(process,"nanoregistryd");
        const bool current=daemon?i>daemonLive:i>bridgeLive;
        NSString *detail=[[NSString stringWithUTF8String:line+used] stringByTrimmingCharactersInSet:
                          NSCharacterSet.whitespaceCharacterSet];
        if (!detail.length) detail=@"-";
        if (!strcmp(code,"HOOK_PROBLEM") && current) [d.problems addObject:[NSString stringWithFormat:@"%s · %@",process,detail]];
        if (!daemon && e.attempt && tag==e.attempt && !strcmp(code,"CAMERA_ARGS")) d.camera=detail;
        if (!daemon && e.attempt && tag==e.attempt && !strcmp(code,"CAMERA_OPTION")) [d.camOptions addObject:detail];
        if (!daemon && e.attempt && tag==e.attempt && !strcmp(code,"PHONE_PAIRING_VERSION")) [d.versions addObject:detail];
        if (!daemon && e.attempt && tag==e.attempt && !strncmp(code,"PHONE_VERSION_",14)) [d.versions addObject:[NSString stringWithUTF8String:code]];
        if (!daemon && e.attempt && tag==e.attempt && !strcmp(code,"PAIRING_NAME_UNAVAILABLE")) d.camera=@"Pairing name unavailable";
        if (!daemon || !current) continue;
        if (!strcmp(code,"CB_CENTRAL_CREATED")) [d.centrals addObject:detail];
        if (!strncmp(code,"BT_STATE_",9)) d.bt=[NSString stringWithFormat:@"%s (%@) · %@",code+9,detail,Since(ms,e.startAt)];
        if (!e.attempt || tag!=e.attempt) continue;
        if (!strcmp(code,"TRACE_FIRST")) [d.trace addObject:[NSString stringWithFormat:@"%@  %@",Since(ms,e.startAt),detail]];
        if (!strcmp(code,"TRACE_IDLE")) d.idle++;
        if (!strcmp(code,"TRACE_SUMMARY")) d.summary=detail;
        if (!strcmp(code,"SCAN_FILTER")) d.filter=detail;
        if (!strcmp(code,"SCAN_OPTIONS")) d.options=detail;
        if (!strcmp(code,"SCAN_FILTER_RELAXED")) d.relax=[NSString stringWithFormat:@"Applied · %@",Since(ms,e.startAt)];
        if (!strcmp(code,"SCAN_FILTER_NATIVE") && !d.relax) d.relax=[NSString stringWithFormat:@"Not applied (%@)",detail];
        if (!strcmp(code,"ADV_SUMMARY")) d.adv=detail;
        if (!strcmp(code,"PAIRING_NAME_READY")) d.nameState=@"Fingerprint received from Bridge";
        if (!strcmp(code,"PAIRING_NAME_MISSING")) d.nameState=@"Fingerprint missing";
        if (!strcmp(code,"NAME_SUMMARY")) d.nameSummary=detail;
        if (!strcmp(code,"NAME_SHAPE")) d.nameShape=detail;
        if (!strcmp(code,"NEAR_ADV")) [d.near addObject:detail];
        if (!strcmp(code,"CANDIDATE_SELECTED")) d.candidate=[NSString stringWithFormat:@"%@ · %@",Since(ms,e.startAt),detail];
        if (!strcmp(code,"GATT_DONE")) d.gattDone=[NSString stringWithFormat:@"%@ · %@",detail,Since(ms,e.startAt)];
        if (!strcmp(code,"GATT_PROBE_START") || !strcmp(code,"GATT_CONNECTING") || !strcmp(code,"GATT_CONNECTED") ||
            !strcmp(code,"GATT_PROBE_SKIPPED"))
            [d.gatt addObject:[NSString stringWithFormat:@"%s · %@",code,Since(ms,e.startAt)]];
        if (!strcmp(code,"EP_DEVICE_APPEARED") || !strcmp(code,"EP_DEVICE_DISPLAYABLE"))
            [d.epDevice addObject:[NSString stringWithFormat:@"%s · %@",code,Since(ms,e.startAt)]];
        if (!strcmp(code,"EP_DEVICE_CLASS") || !strcmp(code,"EP_DEVICE_PROP") || !strcmp(code,"EP_DEVICE_NIL"))
            [d.epDevice addObject:[NSString stringWithFormat:@"%s %@",code,detail]];
        if (!strncmp(code,"GATT_",5) && strcmp(code,"GATT_DONE") && strcmp(code,"GATT_PROBE_START") &&
            strcmp(code,"GATT_CONNECTING") && strcmp(code,"GATT_CONNECTED") && strcmp(code,"GATT_PROBE_SKIPPED") &&
            strcmp(code,"GATT_SERVICES") && strcmp(code,"GATT_SERVICE") && strcmp(code,"GATT_CHAR") && strcmp(code,"GATT_CHAR_FAILED"))
            [d.gatt addObject:[NSString stringWithFormat:@"%s %@",code,detail]];
        if (!strcmp(code,"GATT_SERVICES") || !strcmp(code,"GATT_SERVICE") || !strcmp(code,"GATT_CHAR") || !strcmp(code,"GATT_CHAR_FAILED"))
            [d.gatt addObject:[NSString stringWithFormat:@"%s %@",code,detail]];
        if (!strcmp(code,"ADV_TIMING")) d.advTiming=detail;
        if (!strcmp(code,"ADV_APPLE_TYPES")) d.appleTypes=detail;
        if (!strcmp(code,"WATCH_ADV_MATCH") && !d.advMatch) d.advMatch=[NSString stringWithFormat:@"%@ in %@",Since(ms,e.startAt),detail];
        if (!strcmp(code,"EP_WARNING") || !strcmp(code,"EP_FAILURE") || !strcmp(code,"SCAN_REJECTED"))
            [d.failures addObject:[NSString stringWithFormat:@"%s %@ · %@",code,detail,Since(ms,e.startAt)]];
    }
    return d;
}
static NSString *Lifecycle(NSString *log,NWEvidence e) {
    NWDetails d=Details(log,e);
    NSString *warning=e.warningAt && e.scanAt && e.warningAt>=e.scanAt ?
        [NSString stringWithFormat:@"%.3f s after scan start",(e.warningAt-e.scanAt)/1000.0] : @"Not timed";
    NSMutableString *out=[NSMutableString stringWithFormat:
        @"First pre-pairing query (original → returned) · %@\nRelay during setup · %@\nRelay after close · %@\n\n"
        @"Native transport\nPath · %@\nOverride check · %@\n\n"
        @"Native discovery lifecycle\nBluetooth (native central) · %@\nCentral managers created · %@\n"
        @"Scan started · %@\nScan filter · %@\nScan options · %@\nScan stopped · %@\n"
        @"Connection attempt · %@\nEnd · %@\n\n"
        @"First delivery at each layer\nCoreBluetooth handler · %@\nCentral delegate · %@\nNanoRegistry delegate · %@\n"
        @"EP discovery delegate · %@\nWatch candidate · %@\nWarning · %@\n",
        FirstRelay(e),Decision(e),ClosedQuery(e),Transport(e),Verdict(e),
        d.bt?:(e.daemon.btPowered?@"POWERED":@"Not observed"),
        d.centrals.count?[d.centrals componentsJoinedByString:@", "]:@"Not observed",
        Since(e.scanAt,e.startAt),d.filter?:@"Not observed",d.options?:@"Not observed",
        e.stopped?@"Yes":@"Not observed",Since(e.connectAt,e.startAt),Since(e.endedAt,e.startAt),
        Since(e.rawAt,e.startAt),Since(e.centralAt,e.startAt),Since(e.routeAt,e.startAt),
        Since(e.callbackAt,e.startAt),Since(e.candidateAt,e.startAt),warning];
    [out appendFormat:@"Native failure reason · %@\n\n",d.failures.count?[d.failures componentsJoinedByString:@"; "]:@"None reported"];
    [out appendFormat:@"Scan filter test\nWidened camera scan · %@\nBroadcasts received · %@\nTiming from scan widening · %@\n"
        @"Watch pairing ID seen · %@\nApple broadcast types (type:count) · %@\n\n",
        d.relax?:@"Not recorded",d.adv?:(e.relaxed?@"Summary not written":@"Not applicable"),d.advTiming?:@"Not recorded",
        d.advMatch?:(e.relaxed?@"Not seen":@"Not applicable"),d.appleTypes?:@"Not recorded"];
    [out appendFormat:@"Watch identification\nCamera code · %@\nPairing name fingerprint · %@\nBroadcast with the pairing name · %@\n"
        @"Name match summary · %@\nStrong-signal broadcasts (rssi ≥ -50, most frequent first)\n%@\n\n",
        d.camera?:@"Not recorded",d.nameState?:@"Not recorded",
        d.nameShape?:(e.nameMatch?@"Seen":@"Not seen"),d.nameSummary?:@"Not recorded",
        d.near.count?[d.near componentsJoinedByString:@"\n"]:@"None recorded"];
    [out appendFormat:@"Pairing versions\nWatch (camera code options) · %@\niPhone (NanoRegistry) · %@\n\n",
        d.camOptions.count?[d.camOptions componentsJoinedByString:@", "]:@"Not recorded",
        d.versions.count?[d.versions componentsJoinedByString:@", "]:@"Not recorded"];
    [out appendFormat:@"Watch connection probe\nCandidate broadcast · %@\n%@\nResult · %@\n\n",
        d.candidate?:@"Not selected",d.gatt.count?[d.gatt componentsJoinedByString:@"\n"]:@"No probe steps recorded",
        d.gattDone?:@"Not recorded"];
    [out appendFormat:@"EP device collection\n%@\n\n",
        d.epDevice.count?[d.epDevice componentsJoinedByString:@"\n"]:@"No device recorded"];
    [out appendString:@"Native methods executed (first call this attempt)\n"];
    if (e.daemon.traceHold) [out appendString:@"Trace held for this launch after an interrupted run.\n"];
    else if (!e.daemon.traceArmed) [out appendString:@"Trace not installed in this daemon launch.\n"];
    if (!d.trace.count) [out appendString:@"None observed\n"];
    for (NSString *item in d.trace) [out appendFormat:@"%@\n",item];
    [out appendFormat:@"Trace summary · %@\nInstalled but never executed · %u\n",d.summary?:@"Not written (transaction end not observed)",d.idle];
    [out appendFormat:@"\nHook availability\n%@\n\n",d.problems.count?[d.problems componentsJoinedByString:@"\n"]:@"No problems recorded"];
    return out;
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
@property(nonatomic,strong) UISwitch *trace;
@property(nonatomic,strong) UISwitch *filter;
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
    self.master=[UISwitch new]; self.experiment=[UISwitch new]; self.trace=[UISwitch new]; self.filter=[UISwitch new];
    for (UISwitch *item in @[self.master,self.experiment,self.trace,self.filter])
        [item addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];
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
    NWSettings settings=self.ready ? NWGetSettings() : (NWSettings){0,0,0,0};
    self.master.on=settings.enabled;
    self.experiment.on=settings.experiment;
    self.trace.on=settings.trace;
    self.master.enabled=self.ready;
    self.experiment.enabled=self.ready && settings.enabled;
    self.trace.enabled=self.ready && settings.enabled;
    self.filter.on=settings.filter;
    self.filter.enabled=self.ready && settings.enabled;
    NSString *log=self.ready ? ReadLog() : nil;
    NWEvidence evidence=Parse(log ?: @"");
    NWStatus status[NWStageCount];
    NWStages(&evidence,status);
    self.summary=!log ? @"Log storage unavailable. Check the RootHide install." :
        !settings.enabled ? @"Off. The last captured attempt is shown below." : Summary(evidence);
    NSArray<NSString *> *titles=StageTitles();
    NSMutableArray<NSNumber *> *items=[NSMutableArray array];
    NSMutableString *report=[NSMutableString stringWithFormat:
        @"NextWatch %@ • EP Device View\n%@\nCaptured %@\nMaster %@ • Relay experiment %@ • Discovery trace %@ • Scan filter test %@\n%@\n\n",
        NW_VERSION,NSProcessInfo.processInfo.operatingSystemVersionString,NSDate.date,
        settings.enabled?@"on":@"off",settings.experiment?@"on":@"off",settings.trace?@"on":@"off",
        settings.filter?@"on":@"off",self.summary];
    if (evidence.attempt) {
        NSString *lifecycle=nil;
        @try { lifecycle=Lifecycle(log?:@"",evidence); }
        @catch (__unused NSException *error) { lifecycle=@"Lifecycle summary unavailable. The full timeline follows.\n\n"; }
        [report appendString:lifecycle?:@""];
    }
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
    NWSettings s={self.master.isOn,self.experiment.isOn,self.trace.isOn,self.filter.isOn};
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
    return section==0?4:section==1?4:(NSInteger)self.stages.count;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (!section) return [NSString stringWithFormat:@"EP Device View  ·  %@",NW_VERSION];
    return section==1?@"Diagnostic report":@"Latest pairing attempt";
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (!section) return @"Scan filter test widens only the camera pairing scan, then passes to the native pairing code only broadcasts that carry the Watch pairing ID. Discovery trace records which native methods run. Try Network Relay stays off unless needed. Restart userspace after changing a switch.";
    if (section==1) return self.notice.length ? [NSString stringWithFormat:@"%@\n%@",self.notice,self.summary] : self.summary;
    return @"Not observed means evidence is missing. A Bluetooth result alone cannot identify your Watch. Connection checks require readings a minute apart.";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *content=[cell defaultContentConfiguration];
    content.textProperties.numberOfLines=0;
    cell.selectionStyle=UITableViewCellSelectionStyleNone;
    if (index.section==0) {
        content.text=@[@"Enable NextWatch",@"Try Network Relay",@"Trace native discovery",@"Scan filter test"][index.row];
        cell.accessoryView=@[self.master,self.experiment,self.trace,self.filter][index.row];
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
    NSString *report=self.report.length ? self.report : @"NextWatch report unavailable.";
    UIPasteboard.generalPasteboard.string=report;
    self.notice=[UIPasteboard.generalPasteboard.string isEqualToString:report] ?
        @"Entire report copied." : @"Copy failed. Use View Report and select the text.";
    [self.tableView reloadData];
}
- (void)saveLog:(NSIndexPath *)index {
    NSString *path=NWPath(@"NextWatch-1.2.3-report.txt");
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
        message:@"This removes the local 1.2.3 report and attempt history. Your settings and Watch data stay intact."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Clear Logs" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){
        BOOL ok=self.ready;
        if (ok) for (NSString *item in @[@"window",@"events.log",@"pairing.name",@"NextWatch-1.2.3-report.txt"]) {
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
