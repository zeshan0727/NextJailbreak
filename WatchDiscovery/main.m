#import <UIKit/UIKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <dlfcn.h>
#import <errno.h>
#import <stdlib.h>
#import <stdint.h>
#import <objc/runtime.h>
#import <unistd.h>
#import <string.h>
#import <notify.h>
#import <WatchConnectivity/WatchConnectivity.h>

@interface WatchDiagnostics : UIViewController <CBCentralManagerDelegate>
@property(nonatomic,strong) CBCentralManager *central;
@property(nonatomic,strong) NSMutableDictionary<NSUUID *, NSMutableDictionary *> *devices;
@property(nonatomic,strong) UITextView *report;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,strong) UIButton *scanButton;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) NSString *systemReport;
@property(nonatomic,strong) NSDate *started;
@property(nonatomic) BOOL requested;
@property(nonatomic,strong) NSMutableArray<NSString *> *events;
@property(nonatomic,strong) NSString *nativeReport;
@property(nonatomic,strong) NSDictionary *baseline;
@property(nonatomic) BOOL nativeBusy;
@property(nonatomic) NSUInteger nativeGeneration;
@property(nonatomic) int registryToken;
@property(nonatomic) int activeToken;
@property(nonatomic,strong) NSString *preAttemptReport;
@property(nonatomic,strong) NSString *connectedReport;
@property(nonatomic,strong) id localNotificationObserver;
@property(nonatomic,strong) NSMutableArray<NSNumber *> *darwinTokens;
@property(nonatomic) UIBackgroundTaskIdentifier traceTask;
@property(nonatomic,strong) NSDate *traceStart;
@property(nonatomic,strong) dispatch_queue_t discoveryQueue;
@property(nonatomic,strong) id discoveryRegistry;
@property(nonatomic,strong) NSString *discoveryStatus;
@property(nonatomic) BOOL discoveryPending;
@property(nonatomic) BOOL discoveryStopping;
@property(nonatomic) NSUInteger discoverySession;
@property(nonatomic,strong) NSDate *discoveryDeadline;
@property(nonatomic,strong) NSDate *scanEnded;
@property(nonatomic,strong) UIButton *stepOne;
@property(nonatomic,strong) UIButton *stepTwo;
@property(nonatomic,strong) UIButton *stepThree;
@property(nonatomic) NSInteger guidedStage;
@property(nonatomic,strong) NSDate *guidedDeadline;
@property(nonatomic,strong) NSString *guidedMessage;
@property(nonatomic,strong) NSString *firstNativeReport;
@property(nonatomic,strong) NSString *metadataSummary;
@property(nonatomic,strong) NSMutableArray<NSString *> *callbackEvents;
@property(nonatomic) BOOL observerInstalled;
@property(nonatomic,strong) NSString *clientReport;
@end

@implementation WatchDiagnostics
- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *c=[UIButtonConfiguration tintedButtonConfiguration];
    c.title=title; c.cornerStyle=UIButtonConfigurationCornerStyleLarge;
    b.configuration=c;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [b.heightAnchor constraintGreaterThanOrEqualToConstant:44].active=YES;
    return b;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=UIColor.systemBackgroundColor;
    self.devices=[NSMutableDictionary dictionary];
    self.events=[NSMutableArray array];self.callbackEvents=[NSMutableArray array];self.clientReport=@"Not checked.";
    self.nativeReport=@"Not checked."; self.guidedMessage=@"Keep the Watch in pairing mode. Tap 1 to begin."; self.metadataSummary=@"FE25 metadata not observed.";
    self.registryToken=-1; self.activeToken=-1; self.traceTask=UIBackgroundTaskInvalid;
    self.connectedReport=@"Connected-peripheral query not run.";
    self.discoveryQueue=dispatch_queue_create("com.nextsolution.watchdiscovery.native",DISPATCH_QUEUE_SERIAL);
    self.discoveryStatus=@"Native discovery not started.";
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(willResign:) name:UIApplicationWillResignActiveNotification object:nil];
    [self registerEvents];
    self.systemReport=@"Tap System check to inspect local service visibility.";
    UILabel *heading=[UILabel new]; heading.text=@"Watch Discovery";
    heading.font=[UIFont systemFontOfSize:30 weight:UIFontWeightBold];
    UILabel *sub=[UILabel new]; sub.text=@"Guided diagnostics · Test 6";
    sub.textColor=UIColor.secondaryLabelColor; sub.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.status=[UILabel new]; self.status.numberOfLines=0;
    self.status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.stepOne=[self button:@"1. Check system" action:@selector(guidedOne)];
    self.stepTwo=[self button:@"2. Test native discovery" action:@selector(guidedTwo)];
    self.stepThree=[self button:@"3. Copy complete report" action:@selector(guidedThree)];
    self.stepTwo.enabled=NO; self.stepThree.enabled=NO;
    for(UIButton *b in @[self.stepOne,self.stepTwo,self.stepThree]){
        UIButtonConfiguration *cfg=b.configuration;
        cfg.contentInsets=NSDirectionalEdgeInsetsMake(12,12,12,12);
        b.configuration=cfg;
    }
    self.report=[UITextView new]; self.report.editable=NO; self.report.selectable=YES;
    self.report.font=[UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.report.backgroundColor=UIColor.secondarySystemBackgroundColor;
    self.report.layer.cornerRadius=12;
    self.report.textContainerInset=UIEdgeInsetsMake(12,10,12,10);
    UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[heading,sub,self.status,self.stepOne,self.stepTwo,self.stepThree,self.report]];
    stack.axis=UILayoutConstraintAxisVertical; stack.spacing=9; stack.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:stack];
    UILayoutGuide *g=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:g.topAnchor constant:12],[stack.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-12],[stack.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:16],[stack.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-16]]];
    self.central=[[CBCentralManager alloc] initWithDelegate:self queue:dispatch_get_main_queue() options:@{CBCentralManagerOptionShowPowerAlertKey:@NO}];
    self.timer=[NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
    [self refresh];
}
- (NSString *)stateName {
    switch(self.central.state) {
        case CBManagerStatePoweredOn:return @"Powered on";
        case CBManagerStatePoweredOff:return @"Powered off";
        case CBManagerStateUnauthorized:return @"Unauthorized";
        case CBManagerStateUnsupported:return @"Unsupported";
        case CBManagerStateResetting:return @"Resetting";
        default:return @"Unknown";
    }
}
- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    [self event:[NSString stringWithFormat:@"CoreBluetooth: %@",self.stateName]];
    if(central.state==CBManagerStatePoweredOn && self.requested && !central.isScanning)
        [central scanForPeripheralsWithServices:nil options:@{CBCentralManagerScanOptionAllowDuplicatesKey:@YES}];
    [self refresh];
}
- (void)toggleScan {
    if(self.discoveryPending){[self event:@"Stop native discovery before BLE scanning"];return;}
    if(self.requested){self.requested=NO;self.scanEnded=[NSDate date];[self.central stopScan];[self event:@"BLE scan stopped"];}
    else {
        [self.devices removeAllObjects]; self.scanEnded=nil;
        self.requested=YES; self.started=[NSDate date]; [self event:@"New BLE scan started; previous results cleared"];
        if(self.central.state==CBManagerStatePoweredOn)
            [self.central scanForPeripheralsWithServices:nil options:@{CBCentralManagerScanOptionAllowDuplicatesKey:@YES}];
    }
    [self refresh];
}
- (void)clearScan {
    [self.devices removeAllObjects]; [self event:@"BLE window cleared (baseline retained)"]; self.started=self.requested?[NSDate date]:nil; self.scanEnded=nil; [self refresh];
}
- (void)centralManager:(CBCentralManager *)central didDiscoverPeripheral:(CBPeripheral *)p advertisementData:(NSDictionary<NSString *,id> *)ad RSSI:(NSNumber *)rssi {
    if(!self.requested)return;
    NSString *name=ad[CBAdvertisementDataLocalNameKey] ?: p.name ?: @"Unnamed";
    NSData *m=ad[CBAdvertisementDataManufacturerDataKey];
    uint16_t company=0; if(m.length>=2){const uint8_t *bytes=m.bytes;company=bytes[0]|(bytes[1]<<8);}
    NSString *manufacturer=m.length>=2?[NSString stringWithFormat:@"0x%04X%@",company,company==0x004c?@" (Apple)":@""]:@"not exposed";
    NSMutableArray *services=[NSMutableArray array];
    for(CBUUID *u in ad[CBAdvertisementDataServiceUUIDsKey] ?: @[]) [services addObject:u.UUIDString];
    for(CBUUID *u in ad[CBAdvertisementDataOverflowServiceUUIDsKey] ?: @[]) [services addObject:u.UUIDString];
    for(CBUUID *u in [ad[CBAdvertisementDataServiceDataKey] allKeys] ?: @[]) if(![services containsObject:u.UUIDString]) [services addObject:u.UUIDString];
    BOOL named=[name rangeOfString:@"watch" options:NSCaseInsensitiveSearch].location!=NSNotFound;
    NSMutableDictionary *d=self.devices[p.identifier];
    if(!d){
        if(self.devices.count>=200)return;
        d=[@{@"index":@(self.devices.count+1),@"count":@0,@"first":[NSDate date],@"apple":@NO,@"watch":@NO} mutableCopy];
        self.devices[p.identifier]=d;
    }
    d[@"name"]=name; if(rssi.integerValue!=127)d[@"rssi"]=rssi; else if(!d[@"rssi"])d[@"rssi"]=@(-127); d[@"last"]=[NSDate date]; d[@"count"]=@([d[@"count"] integerValue]+1);
    if(m.length>=2){d[@"manufacturer"]=manufacturer;d[@"apple"]=@([d[@"apple"] boolValue]||company==0x004c);}
    if(services.count){
        NSMutableOrderedSet *all=[NSMutableOrderedSet orderedSetWithArray:d[@"uuidList"]?:@[]];
        for(NSString *uuid in services)[all addObject:uuid.uppercaseString];
        d[@"uuidList"]=all.array; d[@"services"]=[all.array componentsJoinedByString:@", "];
        if([all containsObject:@"FE25"]){
            NSDictionary *serviceData=ad[CBAdvertisementDataServiceDataKey];
            NSMutableArray *lengths=[NSMutableArray array];
            for(CBUUID *u in serviceData){NSData *data=serviceData[u];[lengths addObject:[NSString stringWithFormat:@"%@: %lu bytes",u.UUIDString,(unsigned long)data.length]];}
            self.metadataSummary=[NSString stringWithFormat:@"Advertisement keys: %@\nService data lengths: %@\nManufacturer length: %lu bytes\nTX power: %@\nNo raw identifiers or payload contents exported.",[[ad.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "],lengths.count?[lengths componentsJoinedByString:@", "]:@"not exposed",(unsigned long)m.length,ad[CBAdvertisementDataTxPowerLevelKey]?:@"not exposed"];
        }
        if([all containsObject:@"FE25"] && ![d[@"fe25"] boolValue]){
            d[@"fe25"]=@YES; [self event:[NSString stringWithFormat:@"FE25 first observed · RSSI %@ dBm",rssi]];
        }
        if([all containsObject:@"FE25"]||[all containsObject:@"FCB2"])d[@"appleService"]=@YES;
    }
    if(rssi.integerValue!=127){
        if(!d[@"peak"]||rssi.integerValue>[d[@"peak"] integerValue])d[@"peak"]=rssi;
        d[@"rssiSum"]=@([d[@"rssiSum"] doubleValue]+rssi.doubleValue);
        d[@"rssiSamples"]=@([d[@"rssiSamples"] unsignedIntegerValue]+1);
    }
    d[@"watch"]=@([d[@"watch"] boolValue]||named);
    if(ad[CBAdvertisementDataIsConnectable])d[@"connectable"]=ad[CBAdvertisementDataIsConnectable];
}
- (NSString *)processReport {
    typedef int (*ListPids)(uint32_t,uint32_t,void *,int);
    typedef int (*ProcName)(int,void *,uint32_t);
    ListPids list=(ListPids)dlsym(RTLD_DEFAULT,"proc_listpids");
    ProcName name=(ProcName)dlsym(RTLD_DEFAULT,"proc_name");
    if(!list||!name)return @"Process API unavailable on this device.";
    int bytes=list(1,0,NULL,0);
    if(bytes<=0||bytes>4000000)return [NSString stringWithFormat:@"Process enumeration unavailable/restricted (errno %d).\n",errno];
    int cap=bytes+8192; int *pids=calloc(1,(size_t)cap);
    if(!pids)return @"Process enumeration allocation failed.";
    int got=list(1,0,pids,cap);
    if(got<=0){int code=errno;free(pids);return [NSString stringWithFormat:@"Process enumeration denied/unavailable (errno %d).\n",code];}
    NSMutableSet *found=[NSMutableSet set];
    NSArray *targets=@[@"bluetoothd",@"nanoregistryd",@"wcd",@"sharingd",@"rapportd",@"watchlistd",@"bridge"];
    int readable=0;
    for(int i=0;i<MIN(got,cap)/(int)sizeof(int);i++){
        if(pids[i]<=0)continue;
        char buf[256]={0};
        if(name(pids[i],buf,sizeof(buf))>0){
            readable++;NSString *s=[[NSString stringWithUTF8String:buf] lowercaseString];
            if(s && [targets containsObject:s])[found addObject:s];
        }
    }
    free(pids);
    NSMutableString *out=[NSMutableString stringWithFormat:@"Readable process names: %d\n",readable];
    for(NSString *s in targets)[out appendFormat:@"%@: %@\n",s,[found containsObject:s]?@"visible":@"not visible (not proof of stopped service)"];
    return out;
}
- (void)systemCheck {
    NSMutableString *s=[NSMutableString stringWithFormat:@"SYSTEM CHECK · %@\n",[NSDate date]];
    [s appendString:[self processReport]];
    NSArray *paths=@[
      @"/System/Library/PrivateFrameworks/NanoRegistry.framework",
      @"/System/Library/PrivateFrameworks/NanoPreferencesSync.framework",
      @"/Applications/Bridge.app",
      @"/var/mobile/Library/DeviceRegistry",
      @"/var/mobile/Library/Preferences/com.apple.NanoRegistry.plist",
      @"/var/mobile/Library/Preferences/com.apple.NanoRegistry.daemon.plist"];
    NSFileManager *fm=[NSFileManager defaultManager];
    for(NSString *p in paths){
        NSError *e=nil;NSDictionary *attrs=[fm attributesOfItemAtPath:p error:&e];
        [s appendFormat:@"%@\n  %@\n",p,attrs?([fm isReadableFileAtPath:p]?@"visible / readable":@"visible / read access unavailable"):[NSString stringWithFormat:@"unavailable (%@:%ld)",e.domain?:@"unknown",(long)e.code]];
        if(attrs && [p hasSuffix:@".plist"] && [fm isReadableFileAtPath:p]){
            NSNumber *size=attrs[NSFileSize];
            if(size.unsignedLongLongValue<1048576){
                NSData *data=[NSData dataWithContentsOfFile:p options:0 error:nil];
                id plist=data?[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:nil]:nil;
                if([plist isKindOfClass:NSDictionary.class]){
                    NSArray *keys=[[(NSDictionary *)plist allKeys] sortedArrayUsingSelector:@selector(compare:)];
                    NSMutableArray *safe=[NSMutableArray array];
                    for(id k in keys)if([k isKindOfClass:NSString.class]&&([k rangeOfString:@"version" options:NSCaseInsensitiveSearch].location!=NSNotFound||[k rangeOfString:@"compatib" options:NSCaseInsensitiveSearch].location!=NSNotFound||[k rangeOfString:@"pair" options:NSCaseInsensitiveSearch].location!=NSNotFound))[safe addObject:k];
                    [s appendFormat:@"  Dictionary keys: %lu; pairing/version-related key names: %@ (values omitted)\n",(unsigned long)keys.count,[safe componentsJoinedByString:@", "]];
                } else [s appendString:@"  Plist not readable as dictionary.\n"];
            }
        }
    }
    [s appendString:@"Read-only visibility check; no daemon commands, pairing requests, or file changes. Private service health and logs are not directly verified."];
    self.systemReport=s; [self refresh];
}
- (void)refresh {
    NSString *scan=self.central.isScanning?@"Scanning":self.requested?@"Waiting for Bluetooth":@"Stopped";
    self.status.text=[NSString stringWithFormat:@"Bluetooth: %@ · %@\n%lu unique advertisements observed",self.stateName,scan,(unsigned long)self.devices.count];
    UIButtonConfiguration *c=self.scanButton.configuration;c.title=self.requested?@"Stop scan":@"Start BLE scan";self.scanButton.configuration=c;
    NSString *auth=@"Unknown";
    switch(CBManager.authorization){case CBManagerAuthorizationAllowedAlways:auth=@"Allowed";break;case CBManagerAuthorizationDenied:auth=@"Denied";break;case CBManagerAuthorizationRestricted:auth=@"Restricted";break;case CBManagerAuthorizationNotDetermined:auth=@"Not determined";break;}
    NSMutableString *s=[NSMutableString stringWithFormat:@"Watch Discovery 1.5 (6)\niOS %@ · Bluetooth %@ · permission %@\nScan: %@ · elapsed %.0fs\n\n",UIDevice.currentDevice.systemVersion,self.stateName,auth,scan,self.started?MAX(0,[(self.scanEnded?:[NSDate date]) timeIntervalSinceDate:self.started]):0];
    [s appendFormat:@"GUIDED TEST\n%@\n\nNATIVE DISCOVERY SESSION\n%@\n\nCLIENT / CALLBACK OBSERVATIONS\n%@\n%@\n\nFE25 METADATA\n%@\n\n",self.guidedMessage,self.discoveryStatus,self.clientReport,[self.callbackEvents componentsJoinedByString:@"\n"],self.metadataSummary];
    NSArray *rows=[self.devices.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){
        if([a[@"fe25"] boolValue]!=[b[@"fe25"] boolValue])return [a[@"fe25"] boolValue]?NSOrderedAscending:NSOrderedDescending;
        if([a[@"watch"] boolValue]!=[b[@"watch"] boolValue])return [a[@"watch"] boolValue]?NSOrderedAscending:NSOrderedDescending;
        if([a[@"apple"] boolValue]!=[b[@"apple"] boolValue])return [a[@"apple"] boolValue]?NSOrderedAscending:NSOrderedDescending;
        return [b[@"rssi"] compare:a[@"rssi"]];
    }];
    NSUInteger apples=0,watches=0,fe25=0,appleServices=0;
    for(NSDictionary *d in rows){apples+=[d[@"apple"] boolValue];watches+=[d[@"watch"] boolValue];fe25+=[d[@"fe25"] boolValue];appleServices+=[d[@"appleService"] boolValue];}
    [s appendFormat:@"FE25 candidates: %lu · Apple service candidates: %lu\n%@\n\n",(unsigned long)fe25,(unsigned long)appleServices,[self comparison]];
    [s appendFormat:@"BLE RESULTS\nNamed watch candidates: %lu\nApple manufacturer candidates: %lu\nTotal: %lu (max 200)\nApple manufacturer data alone is NOT proof of an Apple Watch. iOS may hide Watch pairing advertisements.\n\n",(unsigned long)watches,(unsigned long)apples,(unsigned long)rows.count];
    for(NSDictionary *d in rows){
        [s appendFormat:@"#%@ %@%@ · %@ dBm\n  %@ · %@ packets · last %.0fs ago\n  Services: %@\n  Connectable: %@\n",d[@"index"],d[@"name"],[d[@"watch"] boolValue]?@" [name match]":@"",([d[@"rssi"] integerValue]==-127?@"unknown":d[@"rssi"]),d[@"manufacturer"]?:@"manufacturer not exposed",d[@"count"],MAX(0,-[d[@"last"] timeIntervalSinceNow]),d[@"services"]?:@"not exposed",d[@"connectable"]?:@"unknown"];
    }
    for(NSDictionary *d in rows)if([d[@"fe25"] boolValue]){
        NSUInteger samples=[d[@"rssiSamples"] unsignedIntegerValue];
        [s appendFormat:@"FE25 #%@ peak %@ dBm · mean %.1f dBm · %@ advertisements total\n",d[@"index"],d[@"peak"]?:@"n/a",samples?[d[@"rssiSum"] doubleValue]/samples:0.0,d[@"count"]];
    }
    [s appendFormat:@"\n%@\n\n%@\n\n%@\n\nBEFORE ATTEMPT SNAPSHOT\n%@\n\nEVENT TIMELINE (app and selected notifications; not daemon logs)\n%@\n",self.systemReport,self.nativeReport,self.connectedReport,self.preAttemptReport?:@"Not marked",[self.events componentsJoinedByString:@"\n"]];
    [self guidedUI];
    if(![self.report.text isEqualToString:s]){
        CGPoint old=self.report.contentOffset; self.report.text=s; [self.report setContentOffset:old animated:NO];
    }
}

- (void)event:(NSString *)message {
    if(!self.events)return;
    [self.events addObject:[NSString stringWithFormat:@"%@ · %@",[NSDate date],message]];
    if(self.events.count>100)[self.events removeObjectAtIndex:0];
}
- (void)appBackground:(NSNotification *)n {
    [self event:@"App backgrounded; BLE scanning and notification delivery can be suspended by iOS."];
}
- (void)appForeground:(NSNotification *)n {
    [self event:@"App foregrounded; run Native check again to compare."];
}
- (void)registerEvents {
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appBackground:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appForeground:) name:UIApplicationWillEnterForegroundNotification object:nil];
    self.darwinTokens=[NSMutableArray array];
    __weak typeof(self) weakSelf=self;
    self.localNotificationObserver=[[NSNotificationCenter defaultCenter] addObserverForName:nil object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
        NSString *name=n.name;
        NSString *lower=name.lowercaseString;
        if([lower hasPrefix:@"nr"]||[lower containsString:@"nanoregistry"]||[lower containsString:@"watchpair"]){
            [weakSelf event:[NSString stringWithFormat:@"Local notification: %@",name]];
        }
    }];
    NSArray *names=@[@"com.apple.nanoregistry.paireddevicedidchangeversion",
                     @"com.apple.nanoregistry.devicedidpair",
                     @"com.apple.nanoregistry.devicedidunpair",
                     @"com.apple.nanoregistry.devicedidbecomeactive"];
    for(NSString *name in names){
        int token=0;
        uint32_t result=notify_register_dispatch(name.UTF8String,&token,dispatch_get_main_queue(),^(int t){
            [weakSelf event:[NSString stringWithFormat:@"Darwin notification: %@",name]];
        });
        if(result==NOTIFY_STATUS_OK)[self.darwinTokens addObject:@(token)];
        [self event:[NSString stringWithFormat:@"Darwin observer %@ registration status %u (some names are probes; registration does not validate publisher)",name,result]];
    }
}

- (void)markAttempt {
    if(self.discoveryPending){[self event:@"Stop native discovery before marking a Watch app attempt"];return;}
    self.preAttemptReport=self.nativeReport;
    [self saveBaseline];
    if(self.central.isScanning)[self.central stopScan];
    self.requested=NO; self.scanEnded=[NSDate date];
    [self event:@"Marked native pairing attempt; stopped ordinary BLE scan to avoid competing with Watch app."];
    if(self.traceTask==UIBackgroundTaskInvalid){
        self.traceStart=[NSDate date];
        __weak typeof(self) weakSelf=self;
        self.traceTask=[[UIApplication sharedApplication] beginBackgroundTaskWithName:@"WatchDiscoveryTrace" expirationHandler:^{
            [weakSelf event:@"iOS background trace time expired; events may be missed."];
            [weakSelf endTrace];
        }];
        [self event:self.traceTask==UIBackgroundTaskInvalid?@"Background trace unavailable":@"Temporary background trace requested (duration controlled by iOS)."];
    }
    [self refresh];
}
- (void)endTrace {
    if(self.traceTask!=UIBackgroundTaskInvalid){
        UIBackgroundTaskIdentifier task=self.traceTask;self.traceTask=UIBackgroundTaskInvalid;
        [[UIApplication sharedApplication] endBackgroundTask:task];
        [self event:@"Temporary background trace ended"];
    }
    [self refresh];
}
- (BOOL)relevantName:(NSString *)name {
    NSString *n=name.lowercaseString;
    for(NSString *k in @[@"pair",@"discover",@"compatib",@"watch",@"support",@"bluetooth",@"advertis",@"scan",@"error",@"connect",@"registry"])
        if([n containsString:k])return YES;
    return NO;
}
- (void)inventoryClass:(Class)c output:(NSMutableString *)out {
    if(!c)return;
    [out appendFormat:@"\n%@ (selector inventory only)\n",NSStringFromClass(c)];
    for(int pass=0;pass<2;pass++){
        unsigned int count=0;
        Method *list=class_copyMethodList(pass?object_getClass(c):c,&count);
        NSMutableArray *names=[NSMutableArray array];
        for(unsigned int i=0;i<count;i++){
            NSString *name=NSStringFromSelector(method_getName(list[i]));
            if([self relevantName:name]){
                const char *encoding=method_getTypeEncoding(list[i]);
                [names addObject:[NSString stringWithFormat:@"%@%@ [%s]",pass?@"+":@"-",name,encoding?:"?"]];
            }
        }
        free(list);
        [names sortUsingSelector:@selector(compare:)];
        NSUInteger limit=MIN(names.count,(NSUInteger)100);
        for(NSUInteger j=0;j<limit;j++)[out appendFormat:@"  %@\n",names[j]];
        if(names.count>limit)[out appendFormat:@"  %lu additional matching methods omitted\n",(unsigned long)(names.count-limit)];
    }
}
- (NSString *)discoveryDetails:(id)reg {
    NSMutableString *out=[NSMutableString stringWithString:@"\nDISCOVERY GATE INSPECTOR\n"];
    [out appendFormat:@"WCSession.isSupported = %@ (public WatchConnectivity capability; not proof of pairing compatibility)\n",[WCSession isSupported]?@"YES":@"NO"];
    for(NSString *name in @[@"supportsWatch",@"supportsPairedDevice",@"compatibilityState",@"pairingCompatibilityVersion",@"minPairingCompatibilityVersion",@"maxPairingCompatibilityVersion",@"minQuickSwitchCompatibilityVersion",@"pairedDeviceCountIsLessThanMaxPairedDevices",@"maxPairedDeviceCount",@"isWatchSetupPushActive",@"isAppleWatchSupported",@"isWatchSupported",@"isPairingSupported",@"isDeviceDiscoverySupported",@"isDiscoveryActive",@"isDiscovering",@"isPaired",@"isPairing",@"isBluetoothPoweredOn"]){
        @try {
            id val=[self safeGetter:reg name:name];
            [out appendFormat:@"Registry %@ = %@\n",name,[val isKindOfClass:NSNumber.class]?val:@"not exposed"];
        } @catch(NSException *e) {[out appendFormat:@"Registry %@ = exception %@\n",name,e.name];}
    }
    [out appendString:@"Raw compatibilityState is an undocumented enum; do not interpret it as a specific error without corroboration.\n"];
    [out appendString:@"\nRuntime classes and available private selectors (not called unless listed above):\n"];
    int total=objc_getClassList(NULL,0);
    if(total>0&&total<100000){
        Class *classes=(__unsafe_unretained Class *)calloc((size_t)total,sizeof(Class));
        if(classes){
            int n=MIN(objc_getClassList(classes,total),total);
            NSMutableArray<NSString *> *matched=[NSMutableArray array];
            for(int i=0;i<n;i++){
                NSString *name=NSStringFromClass(classes[i]);
                if(![name hasPrefix:@"NR"])continue;
                NSString *l=name.lowercaseString;
                if([l containsString:@"discover"]||[l containsString:@"pairing"]||[l containsString:@"registry"]||[l containsString:@"compatib"])
                    [matched addObject:name];
            }
            free(classes);[matched sortUsingSelector:@selector(compare:)];
            [out appendFormat:@"Loaded NanoRegistry matching classes: %@\n",[matched componentsJoinedByString:@", "]];
        }
    }
    for(NSString *name in @[@"NRPairedDeviceRegistry",@"NRDeviceDiscoveryController",@"NRPairingCompatibilityVersionInfo",@"NRDevice",@"NRRegistry",@"NRDeviceDiscoveryObserver",@"NRPairedDeviceRegistryXPCFrameworkDelegate"]){
        Class c=NSClassFromString(name);
        if(c)[self inventoryClass:c output:out];
        else [out appendFormat:@"%@: not loaded\n",name];
    }
    [out appendString:@"\nWATCH APP / ASSET VISIBILITY (no changes)\n"];
    NSFileManager *fm=NSFileManager.defaultManager;
    for(NSString *p in @[@"/System/Applications/Bridge.app",@"/Applications/Bridge.app",@"/System/Library/PrivateFrameworks/NanoRegistry.framework/Info.plist",@"/var/MobileAsset/AssetsV2/com_apple_MobileAsset_NanoRegistryPairingCompatibilityIndex",@"/var/mobile/Library/AssetsV2/com_apple_MobileAsset_NanoRegistryPairingCompatibilityIndex"]){
        NSError *e=nil;NSDictionary *a=[fm attributesOfItemAtPath:p error:&e];
        [out appendFormat:@"%@: %@\n",p,a?@"visible":[NSString stringWithFormat:@"not accessible (%@:%ld)",e.domain?:@"unknown",(long)e.code]];
    }
    [out appendString:@"Compatibility-index MobileAsset was introduced after iOS 16; its absence is expected and is not a fault. No assets downloaded.\n"];
    return out;
}
- (void)checkConnected {
    if(self.central.state!=CBManagerStatePoweredOn){self.connectedReport=@"Connected-peripheral query unavailable: Bluetooth not powered on.";return;}
    NSArray *peripherals=[self.central retrieveConnectedPeripheralsWithServices:@[[CBUUID UUIDWithString:@"FE25"]]];
    self.connectedReport=[NSString stringWithFormat:@"CoreBluetooth connected FE25 peripherals: %lu (system connections visible via public API only; zero does not prove native discovery failed). No connection attempted.",(unsigned long)peripherals.count];
}

- (NSDictionary *)snapshot {
    NSUInteger count=0,packets=0; NSInteger peak=-127;
    for(NSDictionary *d in self.devices.allValues)if([d[@"fe25"] boolValue]){
        count++;packets+=[d[@"count"] unsignedIntegerValue];
        if(d[@"peak"])peak=MAX(peak,[d[@"peak"] integerValue]);
    }
    return @{@"count":@(count),@"packets":@(packets),@"peak":@(peak),@"total":@(self.devices.count),@"elapsed":@(self.started?MAX(0,[(self.scanEnded?:[NSDate date]) timeIntervalSinceDate:self.started]):0)};
}
- (void)saveBaseline {
    self.baseline=[self snapshot];
    [self event:@"Baseline saved; clear the scan to begin comparison."];
    [self refresh];
}
- (NSString *)comparison {
    if(!self.baseline)return @"Baseline not saved.";
    NSDictionary *b=self.baseline,*c=[self snapshot];
    return [NSString stringWithFormat:@"BASELINE (%.0fs): %@ FE25 device(s), %@ advertisements, peak %@ dBm\nCURRENT (%.0fs): %@ FE25 device(s), %@ advertisements, peak %@ dBm",
        [b[@"elapsed"] doubleValue],b[@"count"],b[@"packets"],[b[@"count"] integerValue]?b[@"peak"]:@"n/a",
        [c[@"elapsed"] doubleValue],c[@"count"],c[@"packets"],[c[@"count"] integerValue]?c[@"peak"]:@"n/a"];
}
- (id)safeGetter:(id)obj name:(NSString *)name {
    if(!obj)return nil;
    SEL sel=NSSelectorFromString(name);
    NSMethodSignature *sig=[obj methodSignatureForSelector:sel];
    if(!sig||sig.numberOfArguments!=2)return nil;
    const char *t=sig.methodReturnType;
    if(!t)return nil;
    NSInvocation *inv=[NSInvocation invocationWithMethodSignature:sig];
    inv.target=obj;inv.selector=sel;
    if(t[0]=='@'){
        [inv invoke]; __unsafe_unretained id value=nil;[inv getReturnValue:&value];return value;
    }
    if(strchr("cCsSiIlLqQB",t[0])&&sig.methodReturnLength<=sizeof(uint64_t)){
        uint64_t value=0;[inv invoke];[inv getReturnValue:&value];return @(value);
    }
    return nil;
}

- (void)callbackEvent:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.callbackEvents addObject:[NSString stringWithFormat:@"%@ · %@",[NSDate date],message]];
        if(self.callbackEvents.count>100)[self.callbackEvents removeObjectAtIndex:0];
        [self refresh];
    });
}
// Inspect the original block's compiler-emitted signature; never manufacture a callback
// for an unknown signature or invoke an undocumented XPC method directly.
- (NSString *)blockEncoding:(id)block {
    if(!block)return nil;
    NSString *className=NSStringFromClass(object_getClass(block));
    if(![className containsString:@"Block"])return nil;
    struct BlockLayout {const void *isa; int32_t flags; int32_t reserved; const void *invoke; const void *descriptor;};
    const struct BlockLayout *layout=(const struct BlockLayout *)(__bridge const void *)block;
    const uint32_t flags=(uint32_t)layout->flags;
    if(!(flags&(1U<<30))||!layout->descriptor)return nil;
    const uint8_t *cursor=(const uint8_t *)layout->descriptor+2*sizeof(unsigned long);
    if(flags&(1U<<25))cursor+=2*sizeof(void *);
    const char *encoding=NULL;memcpy(&encoding,cursor,sizeof(encoding));
    return encoding?[NSString stringWithUTF8String:encoding]:nil;
}
- (id)observedCallback:(id)original label:(NSString *)label {
    NSString *encoding=[self blockEncoding:original];
    [self callbackEvent:[NSString stringWithFormat:@"%@ supplied callback signature: %@",label,encoding?:@"unavailable"]];
    if(!encoding.length)return original;
    NSMethodSignature *sig=nil;
    @try{sig=[NSMethodSignature signatureWithObjCTypes:encoding.UTF8String];}@catch(NSException *e){return original;}
    if(!sig||strcmp(sig.methodReturnType,@encode(void))!=0)return original;
    __weak typeof(self) weakSelf=self;
    if(sig.numberOfArguments==1){
        void (^next)(void)=original;
        return [^{
            [weakSelf callbackEvent:[NSString stringWithFormat:@"%@ callback invoked (no arguments)",label]];
            next();
        } copy];
    }
    if(sig.numberOfArguments==2){
        const char *type=[sig getArgumentTypeAtIndex:1];
        if(type&&type[0]=='@'&&type[1]!='?'){
            void (^next)(id)=original;
            return [^(id value){
                NSString *detail=value?NSStringFromClass([value class]):@"nil";
                if([value isKindOfClass:NSError.class])detail=[NSString stringWithFormat:@"NSError domain=%@ code=%ld",[(NSError *)value domain],(long)[(NSError *)value code]];
                [weakSelf callbackEvent:[NSString stringWithFormat:@"%@ callback invoked: %@",label,detail]];
                next(value);
            } copy];
        }
        if(type&&strcmp(type,@encode(BOOL))==0){
            void (^next)(BOOL)=original;
            return [^(BOOL value){
                [weakSelf callbackEvent:[NSString stringWithFormat:@"%@ callback invoked: BOOL=%d",label,value]];
                next(value);
            } copy];
        }
    }
    [self callbackEvent:[NSString stringWithFormat:@"%@ callback ABI not supported; original passed through unchanged",label]];
    return original;
}
- (void)installDiscoveryObservers {
    if(self.observerInstalled)return;
    Class c=NSClassFromString(@"NRPairingProxy");
    if(!c){[self callbackEvent:@"NRPairingProxy class unavailable"];return;}
    self.observerInstalled=YES;
    for(NSString *name in @[@"xpcBeginDiscoveryWithBlock:",@"xpcEndDiscoveryWithBlock:"]){
        SEL sel=NSSelectorFromString(name);
        Method method=class_getInstanceMethod(c,sel);
        if(!method){[self callbackEvent:[NSString stringWithFormat:@"%@ unavailable",name]];continue;}
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if(!sig||sig.numberOfArguments!=3||strcmp(sig.methodReturnType,@encode(void))||strcmp([sig getArgumentTypeAtIndex:2],"@?")){
            [self callbackEvent:[NSString stringWithFormat:@"%@ unexpected method signature; skipped",name]];continue;
        }
        IMP original=method_getImplementation(method);
        __weak typeof(self) weakSelf=self;
        IMP replacement=imp_implementationWithBlock(^(id target,id callback){
            [weakSelf callbackEvent:[NSString stringWithFormat:@"Local proxy called %@",name]];
            id forwarded=callback;
            @try { if(weakSelf&&callback)forwarded=[weakSelf observedCallback:callback label:name]; }
            @catch(NSException *e){[weakSelf callbackEvent:[NSString stringWithFormat:@"Observer exception %@; using original callback",e.name]];}
            ((void(*)(id,SEL,id))original)(target,sel,forwarded);
        });
        method_setImplementation(method,replacement);
        [self callbackEvent:[NSString stringWithFormat:@"App-local observer installed for %@",name]];
    }
}
- (NSString *)clientDetails:(id)reg {
    NSMutableString *out=[NSMutableString stringWithString:@"CLIENT OBJECT VISIBILITY (read only, not proof of daemon connectivity)\n"];
    NSMutableArray *objects=[NSMutableArray array];
    if(reg)[objects addObject:reg];
    NSMutableSet *seen=[NSMutableSet set];
    for(NSUInteger i=0;i<objects.count&&i<12;i++){
        id obj=objects[i];NSString *cn=NSStringFromClass([obj class]);
        if([seen containsObject:cn])continue;
        [seen addObject:cn];[out appendFormat:@"Object class: %@\n",cn];
        for(Class c=object_getClass(obj);c&&c!=NSObject.class;c=class_getSuperclass(c)){
            unsigned int n=0;Ivar *ivars=class_copyIvarList(c,&n);
            for(unsigned int j=0;j<n;j++){
                Ivar iv=ivars[j];const char *type=ivar_getTypeEncoding(iv);const char *raw=ivar_getName(iv);
                if(!raw||!type||type[0]!='@'||type[1]=='?')continue;
                NSString *name=[NSString stringWithUTF8String:raw];
                NSString *lower=name.lowercaseString;
                if(!([lower containsString:@"client"]||[lower containsString:@"proxy"]||[lower containsString:@"connection"]||[lower containsString:@"registry"]||[lower containsString:@"delegate"]))continue;
                id value=object_getIvar(obj,iv);
                [out appendFormat:@"  %@: %@\n",name,value?NSStringFromClass(object_getClass(value)):@"nil"];
                if(value&&objects.count<12&&[NSStringFromClass(object_getClass(value)) hasPrefix:@"NR"])[objects addObject:value];
            }
            free(ivars);
        }
        if([cn containsString:@"RegistryClient"]){
            for(NSString *key in @[@"connection",@"rawConnection"]){
                @try{
                    id v=[self safeGetter:obj name:key];
                    [out appendFormat:@"  getter %@: %@\n",key,v?NSStringFromClass(object_getClass(v)):@"nil or unavailable"];
                }@catch(NSException *e){[out appendFormat:@"  getter %@: exception %@\n",key,e.name];}
            }
        }
    }
    [out appendString:@"No connection credentials, identifiers or payload contents exported. Existing objects only; no direct XPC request or entitlement changes."];
    return out;
}

- (NSString *)nativeDetails {
    NSMutableString *out=[NSMutableString stringWithFormat:@"NATIVE CHECK · %@\nEffective UID: %d\n",[NSDate date],geteuid()];
    NSArray *keys=@[@"minPairingCompatibilityVersion",@"maxPairingCompatibilityVersion",@"minPairingCompatibilityVersionWithChipID",@"minQuickSwitchCompatibilityVersion",@"IOS_PAIRING_EOL_MIN_PAIRING_COMPATIBILITY_VERSION_CHIPIDS"];
    [out appendString:@"COMPATIBILITY PREFERENCES (read only)\n"];
    for(NSString *key in keys){
        id v=CFBridgingRelease(CFPreferencesCopyValue((__bridge CFStringRef)key,CFSTR("com.apple.NanoRegistry"),CFSTR("mobile"),kCFPreferencesAnyHost));
        if([v isKindOfClass:NSNumber.class]||[v isKindOfClass:NSString.class])[out appendFormat:@"%@ = %@\n",key,v];
        else [out appendFormat:@"%@ = %@\n",key,v?@"present (non-scalar)":@"unset or inaccessible"];
    }
    [out appendString:@"Overrides are evidence of modified settings, not proof that Zomigle specifically installed them.\n"];
    void *handle=dlopen("/System/Library/PrivateFrameworks/NanoRegistry.framework/NanoRegistry",RTLD_LAZY|RTLD_LOCAL);
    if(!handle){
        const char *err=dlerror();
        [out appendFormat:@"NanoRegistry load failed: %s\n",err?: "unknown"];return out;
    }
    [out appendString:@"NanoRegistry loaded in this process.\n"];
    [self installDiscoveryObservers];
    @try {
        Class version=NSClassFromString(@"NRPairingCompatibilityVersionInfo");
        Class registry=NSClassFromString(@"NRPairedDeviceRegistry");
        [out appendFormat:@"Version class: %@ · Registry class: %@\n",version?@"present":@"unavailable",registry?@"present":@"unavailable"];
        id versions=[self safeGetter:version name:@"systemVersions"];
        [out appendFormat:@"systemVersions: %@\n",versions?NSStringFromClass([versions class]):@"no accessible value"];
        NSArray *getters=@[@"minPairingCompatibilityVersion",@"maxPairingCompatibilityVersion",@"minQuickSwitchCompatibilityVersion",@"pairingCompatibilityVersion",@"minVersion",@"maxVersion"];
        for(NSString *k in getters){
            id v=[self safeGetter:versions name:k];
            if([v isKindOfClass:NSNumber.class]||[v isKindOfClass:NSString.class])[out appendFormat:@"Runtime %@ = %@\n",k,v];
        }
        if(versions){
            unsigned int count=0;Method *methods=class_copyMethodList([versions class],&count);
            NSMutableArray *names=[NSMutableArray array];
            for(unsigned int i=0;i<count;i++){
                NSString *n=NSStringFromSelector(method_getName(methods[i]));
                if([n rangeOfString:@"version" options:NSCaseInsensitiveSearch].location!=NSNotFound&&![n containsString:@":"]) [names addObject:n];
            }
            free(methods);
            [out appendFormat:@"Available version selectors (not invoked): %@\n",[names componentsJoinedByString:@", "]];
        }
        [out appendString:@"REGISTRY QUERY (no discovery or pairing request)\n"];
        id reg=[self safeGetter:registry name:@"sharedInstance"];
        [out appendFormat:@"Registry instance: %@\n",reg?@"obtained":@"unavailable"];
        for(NSString *k in @[@"isPaired",@"isPairing",@"isDiscoveryActive",@"isBluetoothPoweredOn"]){
            id val=[self safeGetter:reg name:k];
            [out appendFormat:@"%@ = %@\n",k,[val isKindOfClass:NSNumber.class]?val:@"unavailable"];
        }
        id devices=[self safeGetter:reg name:@"getPairedDevices"];
        if([devices isKindOfClass:NSArray.class]||[devices isKindOfClass:NSSet.class])
            [out appendFormat:@"Paired device count: %lu (no identifiers exported)\n",(unsigned long)[devices count]];
        else [out appendString:@"Paired device count unavailable; not proof of zero devices.\n"];
        NSString *client=[self clientDetails:reg];
        dispatch_async(dispatch_get_main_queue(), ^{self.clientReport=client;[self refresh];});
        [out appendString:[self discoveryDetails:reg]];
        [out appendString:@"\nADDITIONAL CLIENT / CALLBACK INVENTORY (not invoked)\n"];
        for(NSString *n in @[@"NRRegistryClient",@"NRRegistryProxy",@"NRPairingProxy",@"NRMockRegistryClient",@"NRDeviceDiscoveryController"]){
            Class c=NSClassFromString(n);
            if(c)[self inventoryClass:c output:out];
        }
    } @catch(NSException *e) {
        [out appendFormat:@"Private API exception: %@\n",e.name];
    }
    [out appendString:@"Native getters are best effort; missing selectors or permission-restricted results do not establish daemon failure. No system logs are collected."];
    return out;
}
- (void)nativeCheck {
    if(self.discoveryPending){[self event:@"Finish native discovery before running Native check"];return;}
    if(self.nativeBusy){[self event:@"Native check already running"];return;}
    [self checkConnected];
    self.nativeBusy=YES; NSUInteger generation=++self.nativeGeneration;
    self.nativeReport=@"Native registry query running (12-second UI timeout)…";
    [self event:@"Native read-only check started"];[self refresh];
    dispatch_async(self.discoveryQueue, ^{
        @autoreleasepool {
            NSString *result=[self nativeDetails];
            dispatch_async(dispatch_get_main_queue(), ^{
                if(self.nativeGeneration!=generation)return;
                self.nativeBusy=NO;self.nativeReport=result;[self event:@"Native query returned"];
                if(self.guidedStage==2){self.firstNativeReport=result;self.preAttemptReport=result;self.guidedStage=5;self.guidedMessage=@"1. Complete. Tap 2 for the native discovery test.";}
                else if(self.guidedStage==4){self.guidedStage=6;self.guidedMessage=@"2. Complete. Tap 3 to copy the report.";}
                [self refresh];
            });
        }
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,12*NSEC_PER_SEC),dispatch_get_main_queue(), ^{
        if(self.nativeBusy&&self.nativeGeneration==generation){
            self.nativeReport=@"Native query has not returned after 12 seconds. This may be an IPC or permission restriction. Do not infer the daemon is stopped. Reopen app if necessary.";
            [self event:@"Native query timed out at UI"];self.guidedMessage=@"Native check timed out. Tap 3 to copy the partial report; restart the app before retrying.";[self refresh];
        }
    });
}


- (BOOL)invokeDiscoveryMethod:(NSString *)name registry:(id)reg {
    SEL selector=NSSelectorFromString(name);
    NSMethodSignature *signature=[reg methodSignatureForSelector:selector];
    if(!signature||signature.numberOfArguments!=2||strcmp(signature.methodReturnType,@encode(void))!=0)return NO;
    NSInvocation *inv=[NSInvocation invocationWithMethodSignature:signature];
    inv.target=reg;inv.selector=selector;[inv invoke];return YES;
}
- (void)startNativeDiscovery {
    if(self.discoveryPending||self.nativeBusy){[self event:@"Native operation already running"];return;}
    if(self.central.state!=CBManagerStatePoweredOn){[self event:@"Native discovery requires Bluetooth powered on"];return;}
    [self endTrace];
    if(self.requested){self.baseline=[self snapshot];self.scanEnded=[NSDate date];}
    [self.central stopScan];self.requested=NO;
    self.discoveryPending=YES;self.discoveryStopping=NO;
    NSUInteger session=++self.discoverySession;
    self.discoveryDeadline=[NSDate dateWithTimeIntervalSinceNow:20];
    self.discoveryStatus=@"Requesting native discovery (20-second stop requested automatically). Keep this app in the foreground.";
    [self event:@"Native discovery start requested; ordinary BLE scan stopped"];[self refresh];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC),dispatch_get_main_queue(), ^{
        if(self.discoveryPending&&self.discoverySession==session&&!self.discoveryStopping){
            [self event:@"Native discovery timer elapsed"];[self stopNativeDiscovery];
        }
    });
    dispatch_async(self.discoveryQueue, ^{
        @autoreleasepool{
            NSMutableString *details=[NSMutableString string];
            @try{
                void *handle=dlopen("/System/Library/PrivateFrameworks/NanoRegistry.framework/NanoRegistry",RTLD_LAZY|RTLD_LOCAL);
                if(!handle){[details appendString:@"NanoRegistry could not load."]; }
                else{
                    id reg=[self safeGetter:NSClassFromString(@"NRPairedDeviceRegistry") name:@"sharedInstance"];
                    if(!reg){[details appendString:@"Native registry unavailable."];}
                    else{
                        id support=[self safeGetter:reg name:@"supportsWatch"];
                        id paired=[self safeGetter:reg name:@"supportsPairedDevice"];
                        id compatibility=[self safeGetter:reg name:@"compatibilityState"];
                        [details appendFormat:@"supportsWatch=%@; supportsPairedDevice=%@; compatibilityState=%@ (raw). ",support?:@"unavailable",paired?:@"unavailable",compatibility?:@"unavailable"];
                        NSMethodSignature *stop=[reg methodSignatureForSelector:NSSelectorFromString(@"endDiscovery")];
                        if(!stop||stop.numberOfArguments!=2||strcmp(stop.methodReturnType,@encode(void))!=0){
                            [details appendString:@"Not started: matching endDiscovery unavailable."];
                        }else if([support isKindOfClass:NSNumber.class]&&![support boolValue]){
                            [details appendString:@"Not started: registry reports supportsWatch=NO."];
                        }else{
                            self.discoveryRegistry=reg;
                            BOOL returned=[self invokeDiscoveryMethod:@"beginDiscovery" registry:reg];
                            [details appendString:returned?@"beginDiscovery returned normally (void; does not prove daemon accepted or found a Watch).":@"beginDiscovery selector unavailable or unexpected signature."];
                            if(!returned)self.discoveryRegistry=nil;
                        }
                    }
                }
            }@catch(NSException *e){[details appendFormat:@"Native discovery exception: %@",e.name];}
            dispatch_async(dispatch_get_main_queue(), ^{
                if(self.discoverySession!=session)return;
                [self event:details];
                if(!self.discoveryStopping)self.discoveryStatus=details;
                else self.discoveryStatus=[NSString stringWithFormat:@"%@\nStop requested; awaiting endDiscovery.",details];
                [self refresh];
            });
        }
    });
}
- (void)stopNativeDiscovery {
    if(!self.discoveryPending||self.discoveryStopping)return;
    self.discoveryStopping=YES;NSUInteger session=self.discoverySession;
    self.discoveryStatus=@"Stop requested; waiting for native call to return. If it hangs, close the app.";
    [self event:@"Native discovery stop requested"];[self refresh];
    dispatch_async(self.discoveryQueue, ^{
        @autoreleasepool{
            NSString *result=@"No native discovery instance was retained; no stop call needed.";
            @try{
                if(self.discoveryRegistry){
                    BOOL returned=[self invokeDiscoveryMethod:@"endDiscovery" registry:self.discoveryRegistry];
                    result=returned?@"endDiscovery returned normally (void; daemon cleanup not independently verified).":@"endDiscovery unavailable; cleanup not verified.";
                }
            }@catch(NSException *e){result=[NSString stringWithFormat:@"endDiscovery exception: %@; cleanup not verified.",e.name];}
            self.discoveryRegistry=nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if(self.discoverySession!=session)return;
                self.discoveryPending=NO;self.discoveryStopping=NO;self.discoveryDeadline=nil;
                self.discoveryStatus=result;[self event:result];[self checkConnected];
                if(self.guidedStage==3){self.guidedStage=4;self.guidedMessage=@"2. Discovery ended. Checking final registry state…";[self nativeCheck];}
                [self refresh];
            });
        }
    });
}
- (void)willResign:(NSNotification *)note {
    if(self.discoveryPending){[self event:@"App leaving foreground; requesting native stop"];[self stopNativeDiscovery];}
}


- (void)guidedOne {
    if(self.guidedStage!=0 && self.guidedStage!=6)return;
    if(self.nativeBusy||self.discoveryPending)return;
    if(self.central.state!=CBManagerStatePoweredOn){
        self.guidedMessage=@"Turn Bluetooth on and allow Bluetooth access, then tap 1 again.";
        [self refresh];return;
    }
    [self.callbackEvents removeAllObjects]; self.clientReport=@"Checking existing native client objects…";
    self.guidedStage=1;self.guidedDeadline=[NSDate dateWithTimeIntervalSinceNow:5];
    self.guidedMessage=@"1. Checking system and Bluetooth briefly. Keep Watch nearby.";
    self.baseline=nil; self.preAttemptReport=nil;self.firstNativeReport=nil;self.metadataSummary=@"FE25 metadata not observed.";
    self.discoveryStatus=@"Not started.";self.nativeReport=@"Not checked.";
    [self toggleScan];[self systemCheck];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(), ^{
        if(self.guidedStage!=1)return;
        if(self.requested)[self toggleScan];
        self.baseline=[self snapshot];self.guidedStage=2;self.guidedDeadline=nil;
        self.guidedMessage=@"1. Bluetooth complete. Checking system registry…";
        [self nativeCheck];[self refresh];
    });
    [self refresh];
}
- (void)guidedTwo {
    if(self.guidedStage!=5||self.nativeBusy||self.discoveryPending)return;
    if(self.central.state!=CBManagerStatePoweredOn){self.guidedMessage=@"Bluetooth is off. Turn it on and tap 2 again.";[self refresh];return;}
    self.guidedStage=3;
    self.guidedMessage=@"2. Testing native discovery for 20 seconds. Stay in this app.";
    [self startNativeDiscovery];[self refresh];
}
- (void)guidedThree {
    [self copyReport];
    if(self.guidedStage==6)self.guidedMessage=@"Report copied. Paste it into our chat.";
    [self refresh];
}
- (void)guidedUI {
    if(!self.stepOne)return;
    self.stepOne.enabled=(self.guidedStage==0||self.guidedStage==6)&&!self.nativeBusy&&!self.discoveryPending;
    self.stepTwo.enabled=self.guidedStage==5&&!self.nativeBusy&&!self.discoveryPending;
    self.stepThree.enabled=self.guidedStage!=0;
    NSString *message=self.guidedMessage?:@"";
    if(self.guidedStage==1&&self.guidedDeadline)message=[NSString stringWithFormat:@"1. Bluetooth check · %.0fs remaining\nKeep the Watch nearby.",MAX(0,self.guidedDeadline.timeIntervalSinceNow)];
    if(self.guidedStage==3&&self.discoveryDeadline&&!self.discoveryStopping)message=[NSString stringWithFormat:@"2. Native discovery · %.0fs remaining\nStay in this app.",MAX(0,self.discoveryDeadline.timeIntervalSinceNow)];
    if(self.guidedStage==3&&self.discoveryStopping)message=@"2. Ending native discovery…";
    self.status.text=message;
}

- (void)copyReport { [self refresh]; UIPasteboard.generalPasteboard.string=self.report.text; }
- (void)shareReport {
    [self refresh];
    NSURL *url=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"WatchDiscovery-report.txt"]];
    NSError *e=nil;
    if(![self.report.text writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:&e])return;
    UIActivityViewController *v=[[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    v.popoverPresentationController.sourceView=self.view;v.popoverPresentationController.sourceRect=CGRectMake(self.view.bounds.size.width/2,100,1,1);
    [self presentViewController:v animated:YES completion:nil];
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController=[WatchDiagnostics new];
    [self.window makeKeyAndVisible];return YES;
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(AppDelegate.class));}}
