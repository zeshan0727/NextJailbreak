#import <UIKit/UIKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <dlfcn.h>
#import <errno.h>
#import <stdlib.h>
#import <stdint.h>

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
    self.systemReport=@"Tap System check to inspect local service visibility.";
    UILabel *heading=[UILabel new]; heading.text=@"Watch Discovery";
    heading.font=[UIFont systemFontOfSize:30 weight:UIFontWeightBold];
    UILabel *sub=[UILabel new]; sub.text=@"Read-only diagnostics · Test 1";
    sub.textColor=UIColor.secondaryLabelColor; sub.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.status=[UILabel new]; self.status.numberOfLines=0;
    self.status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.scanButton=[self button:@"Start BLE scan" action:@selector(toggleScan)];
    UIStackView *r1=[[UIStackView alloc] initWithArrangedSubviews:@[self.scanButton,[self button:@"System check" action:@selector(systemCheck)]]];
    r1.axis=UILayoutConstraintAxisHorizontal; r1.distribution=UIStackViewDistributionFillEqually; r1.spacing=8;
    UIStackView *r2=[[UIStackView alloc] initWithArrangedSubviews:@[[self button:@"Clear" action:@selector(clearScan)],[self button:@"Copy report" action:@selector(copyReport)],[self button:@"Share" action:@selector(shareReport)]]];
    r2.axis=UILayoutConstraintAxisHorizontal; r2.distribution=UIStackViewDistributionFillEqually; r2.spacing=8;
    self.report=[UITextView new]; self.report.editable=NO; self.report.selectable=YES;
    self.report.font=[UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.report.backgroundColor=UIColor.secondarySystemBackgroundColor;
    self.report.layer.cornerRadius=12;
    self.report.textContainerInset=UIEdgeInsetsMake(12,10,12,10);
    UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[heading,sub,self.status,r1,r2,self.report]];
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
    if(central.state==CBManagerStatePoweredOn && self.requested && !central.isScanning)
        [central scanForPeripheralsWithServices:nil options:@{CBCentralManagerScanOptionAllowDuplicatesKey:@YES}];
    [self refresh];
}
- (void)toggleScan {
    if(self.requested){self.requested=NO;[self.central stopScan];}
    else {
        self.requested=YES; self.started=[NSDate date];
        if(self.central.state==CBManagerStatePoweredOn)
            [self.central scanForPeripheralsWithServices:nil options:@{CBCentralManagerScanOptionAllowDuplicatesKey:@YES}];
    }
    [self refresh];
}
- (void)clearScan {
    [self.devices removeAllObjects]; self.started=self.requested?[NSDate date]:nil; [self refresh];
}
- (void)centralManager:(CBCentralManager *)central didDiscoverPeripheral:(CBPeripheral *)p advertisementData:(NSDictionary<NSString *,id> *)ad RSSI:(NSNumber *)rssi {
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
    d[@"name"]=name; d[@"rssi"]=rssi; d[@"last"]=[NSDate date]; d[@"count"]=@([d[@"count"] integerValue]+1);
    if(m.length>=2){d[@"manufacturer"]=manufacturer;d[@"apple"]=@([d[@"apple"] boolValue]||company==0x004c);}
    if(services.count)d[@"services"]=[services componentsJoinedByString:@", "];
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
    if(bytes<=0||bytes>4000000)return @"Process enumeration unavailable/restricted.";
    int cap=bytes+8192; int *pids=calloc(1,(size_t)cap);
    if(!pids)return @"Process enumeration allocation failed.";
    int got=list(1,0,pids,cap);
    if(got<=0){free(pids);return @"Process enumeration denied/unavailable.";}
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
    NSMutableString *s=[NSMutableString stringWithFormat:@"Watch Discovery 1.0 (1)\niOS %@ · Bluetooth %@ · permission %@\nScan: %@ · elapsed %.0fs\n\n",UIDevice.currentDevice.systemVersion,self.stateName,auth,scan,self.started?MAX(0,-self.started.timeIntervalSinceNow):0];
    NSArray *rows=[self.devices.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){
        if([a[@"watch"] boolValue]!=[b[@"watch"] boolValue])return [a[@"watch"] boolValue]?NSOrderedAscending:NSOrderedDescending;
        if([a[@"apple"] boolValue]!=[b[@"apple"] boolValue])return [a[@"apple"] boolValue]?NSOrderedAscending:NSOrderedDescending;
        return [b[@"rssi"] compare:a[@"rssi"]];
    }];
    NSUInteger apples=0,watches=0;
    for(NSDictionary *d in rows){apples+=[d[@"apple"] boolValue];watches+=[d[@"watch"] boolValue];}
    [s appendFormat:@"BLE RESULTS\nNamed watch candidates: %lu\nApple manufacturer candidates: %lu\nTotal: %lu (max 200)\nApple manufacturer data alone is NOT proof of an Apple Watch. iOS may hide Watch pairing advertisements.\n\n",(unsigned long)watches,(unsigned long)apples,(unsigned long)rows.count];
    for(NSDictionary *d in rows){
        [s appendFormat:@"#%@ %@%@ · %@ dBm\n  %@ · %@ packets · last %.0fs ago\n  Services: %@\n  Connectable: %@\n",d[@"index"],d[@"name"],[d[@"watch"] boolValue]?@" [name match]":@"",d[@"rssi"],d[@"manufacturer"]?:@"manufacturer not exposed",d[@"count"],MAX(0,-[d[@"last"] timeIntervalSinceNow]),d[@"services"]?:@"not exposed",d[@"connectable"]?:@"unknown"];
    }
    [s appendFormat:@"\n%@\n",self.systemReport];
    if(![self.report.text isEqualToString:s]){
        CGPoint old=self.report.contentOffset; self.report.text=s; [self.report setContentOffset:old animated:NO];
    }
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
