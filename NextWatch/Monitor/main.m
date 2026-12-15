#import <UIKit/UIKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <unistd.h>
#import <roothide.h>
#import <errno.h>
#import <sys/sysctl.h>
#import <sys/proc.h>
#import <stdlib.h>
#import <string.h>
static NSString *ProcessSnapshot(void) {
 int mib[4]={CTL_KERN,KERN_PROC,KERN_PROC_ALL,0};
 size_t size=0;
 if(sysctl(mib,4,NULL,&size,NULL,0)!=0)return [NSString stringWithFormat:@"Process query unavailable errno=%d\n",errno];
 if(size==0 || size>32*1024*1024)return @"Process query returned unexpected size\n";
 size+=size/4+4096;
 struct kinfo_proc *items=malloc(size);
 if(!items)return @"Process query allocation failed\n";
 if(sysctl(mib,4,items,&size,NULL,0)!=0){int e=errno;free(items);return [NSString stringWithFormat:@"Process query unavailable errno=%d\n",e];}
 NSMutableString *out=[NSMutableString stringWithString:@"Process snapshot (visible to monitor):\n"];
 NSArray *names=@[@"nanoregistryd",@"companionappd",@"watchpairingd",@"nanoprefsyncd",@"bluetoothd",@"sharingd",@"rapportd",@"Bridge"];
 for(NSString *name in names){
 BOOL found=NO;
 for(size_t i=0;i<size/sizeof(struct kinfo_proc);i++){
 if(strncmp(items[i].kp_proc.p_comm,name.UTF8String,sizeof(items[i].kp_proc.p_comm))==0){found=YES;break;}
 }
 [out appendFormat:@"%@: %@\n",name,found?@"RUNNING":@"NOT VISIBLE"];
 }
 free(items);return out;
}
static NSString *Directory(void){return jbroot(@"/var/mobile/Library/Logs/NextWatchDiscovery114");}
@interface Monitor : UIViewController <CBCentralManagerDelegate>
@property(nonatomic,strong) UITextView *output;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,copy) NSString *report;
@property(nonatomic,strong) CBCentralManager *ble;
@property(nonatomic,strong) NSMutableSet<NSUUID *> *bleSeen;
@property(nonatomic,strong) NSMutableSet<NSUUID *> *bleApple;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSMutableSet<NSUUID *> *> *bleServices;
@property(nonatomic,strong) UIButton *scanButton;
@property(nonatomic,strong) NSTimer *scanTimer;
@property(nonatomic) BOOL scanRequested;
@property(nonatomic) NSUInteger callbacks;
@property(nonatomic) BOOL baselineMode;
@property(nonatomic) NSUInteger phase;
@property(nonatomic,strong) NSSet<NSUUID *> *baselineDevices;
@property(nonatomic,strong) NSSet<NSUUID *> *baselineApple;
@property(nonatomic,strong) NSMutableArray<NSArray<CBUUID *> *> *filters;
@property(nonatomic,strong) NSMutableArray<NSString *> *phaseLabels;
@property(nonatomic,strong) NSMutableString *suiteLog;
@property(nonatomic,strong) UIButton *baselineButton;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSDictionary *> *baselinePhases;
@property(nonatomic,strong) NSMutableSet<NSUUID *> *otherLongServiceDevices;
@end
@implementation Monitor
- (void)viewDidLoad {
 [super viewDidLoad]; self.view.backgroundColor=UIColor.systemBackgroundColor;
 UILabel *title=[UILabel new];title.text=@"NextWatch";title.font=[UIFont systemFontOfSize:30 weight:UIFontWeightBold];
 UILabel *subtitle=[UILabel new];subtitle.text=@"RootHide · Native UUID comparison";subtitle.textColor=UIColor.secondaryLabelColor;
 self.status=[UILabel new];self.status.numberOfLines=0;self.status.font=[UIFont systemFontOfSize:13];
 UIStackView *actions=[UIStackView new];actions.axis=UILayoutConstraintAxisHorizontal;actions.spacing=8;actions.distribution=UIStackViewDistributionFillEqually;
 NSArray *names=@[@"Refresh",@"Mark test",@"3. Copy log"];
 SEL selectors[]={@selector(refresh),@selector(mark),@selector(copyLog)};
 for(NSUInteger i=0;i<names.count;i++){
  UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];UIButtonConfiguration *c=[UIButtonConfiguration tintedButtonConfiguration];c.title=names[i];b.configuration=c;
  [b addTarget:self action:selectors[i] forControlEvents:UIControlEventTouchUpInside];[actions addArrangedSubview:b];
 }
 UIButton *save=[UIButton buttonWithType:UIButtonTypeSystem];[save setTitle:@"Export to file" forState:UIControlStateNormal];[save addTarget:self action:@selector(saveLog) forControlEvents:UIControlEventTouchUpInside];
 self.output=[UITextView new];self.output.editable=NO;self.output.font=[UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];self.output.backgroundColor=UIColor.secondarySystemBackgroundColor;self.output.layer.cornerRadius=10;
 self.scanButton=[UIButton buttonWithType:UIButtonTypeSystem];[self.scanButton setTitle:@"2. Watch ON · comparison" forState:UIControlStateNormal];[self.scanButton addTarget:self action:@selector(beginBLE) forControlEvents:UIControlEventTouchUpInside];
 self.baselineButton=[UIButton buttonWithType:UIButtonTypeSystem];[self.baselineButton setTitle:@"1. Watch OFF · baseline" forState:UIControlStateNormal];[self.baselineButton addTarget:self action:@selector(beginBaseline) forControlEvents:UIControlEventTouchUpInside];
 UIStackView *stack=[[UIStackView alloc]initWithArrangedSubviews:@[title,subtitle,self.baselineButton,self.scanButton,actions,save,self.status,self.output]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=10;stack.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:stack];
 UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
 [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:14],[stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:14],[stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-14],[stack.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-14]]];
 [self refresh];
}
- (void)viewDidAppear:(BOOL)animated {[super viewDidAppear:animated];[self refresh];}
- (void)refresh {
 NSMutableString *report=[NSMutableString stringWithFormat:@"NextWatch 1.1.4 · %@\nOS: %@ · UID: %u\n",NSDate.date,NSProcessInfo.processInfo.operatingSystemVersionString,geteuid()];
 NSString *dir=Directory();
 NSError *setup=nil;
 BOOL made=[NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&setup];
 [report appendFormat:@"\nResolved path: %@\nDirectory creation: %@\n",dir,made?@"PASS":@"FAIL"];
 if(setup)[report appendFormat:@"Setup error: %@ (%ld) %@\n",setup.domain,(long)setup.code,setup.localizedDescription];
 NSError *probeError=nil;
 NSString *probe=[dir stringByAppendingPathComponent:@"monitor-probe.txt"];
 BOOL wrote=[@"NextWatch write probe" writeToFile:probe atomically:YES encoding:NSUTF8StringEncoding error:&probeError];
 [report appendFormat:@"App write probe: %@\n",wrote?@"PASS":@"FAIL"];
 if(probeError)[report appendFormat:@"Probe error: %@ (%ld) %@\n",probeError.domain,(long)probeError.code,probeError.localizedDescription];
 if(wrote)[NSFileManager.defaultManager removeItemAtPath:probe error:NULL];
 NSString *bridge=[NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"Bridge.log"] encoding:NSUTF8StringEncoding error:NULL]?:@"";
 NSRange last=[bridge rangeOfString:@"LOADED NextWatch 1.1.4" options:NSBackwardsSearch];
 NSString *session=last.location==NSNotFound?@"":[bridge substringFromIndex:last.location];
 NSArray *checks=@[@"LOADED NextWatch 1.1.4",@"FEATURE TEST installed",@"FEATURE SELFTEST PASS",@"ACTUAL FEATURE QUERY Bridge.SuppressUHPConfusion",@"SCANNER CHECK: NATIVE CAMERA CONTROLLER APPEARED"];
 NSArray *labels=@[@"Tweak injection",@"Feature hook installed",@"Hook self-test",@"Real feature query intercepted",@"Native camera controller appeared"];
 [report appendString:@"\n===== LATEST BRIDGE SESSION CHECKS =====\n"];
 for(NSUInteger i=0;i<checks.count;i++){
  BOOL yes=[session containsString:checks[i]];
  [report appendFormat:@"%@: %@\n",labels[i],yes?@"PASS":@"NOT OBSERVED"];
 }
 if([session containsString:@"FEATURE SELFTEST FAIL"])[report appendString:@"Hook self-test explicitly FAILED\n"];
 if([session containsString:@"SCANNER CHECK: DISCOVERY UI STILL PRESENT"])[report appendString:@"Discovery UI observed; camera success not implied.\n"];
 NSString *daemon=[NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"nanoregistryd.log"] encoding:NSUTF8StringEncoding error:NULL]?:@"";
 NSRange dlast=[daemon rangeOfString:@"LOADED NextWatch 1.1.4" options:NSBackwardsSearch];
 NSString *ds=dlast.location==NSNotFound?@"":[daemon substringFromIndex:dlast.location];
 [report appendString:@"\n===== DISCOVERY SESSION CHECKS =====\n"];
 NSArray *dm=@[@"DAEMON CHECK:",@"DISCOVERY CLASS EPDiscovererManager",@"SCAN CBCentralManager.scanForPeripheralsWithServices:",@"DISCOVERY CALLBACK EPDiscovererManager.centralManager:didDiscoverPeripheral:advertisementData:RSSI:"];
 NSArray *dl=@[@"NanoRegistry injection",@"EP discovery manager resolved",@"Native BLE scan observed",@"EP discovery delegate callback"];
 for(NSUInteger i=0;i<dm.count;i++)[report appendFormat:@"%@: %@\n",dl[i],[ds containsString:dm[i]]?@"OBSERVED":@"NOT OBSERVED"];
 [report appendFormat:@"Pairing request from Bridge: %@\n",[session containsString:@"DISCOVERY CALLBACK NRPairedDeviceRegistry.companionOOBDiscoverAndPairWithName:"]?@"OBSERVED":@"NOT OBSERVED"];
 [report appendString:@"Callbacks do not prove Watch identity or completed pairing. No compatibility values or scan parameters changed by this build.\n"];
 NSError *error=nil;NSArray *files=[[NSFileManager.defaultManager contentsOfDirectoryAtPath:Directory() error:&error] sortedArrayUsingSelector:@selector(compare:)];NSUInteger count=0;
 for(NSString *name in files){
  if(![name hasSuffix:@".log"])continue;
  NSString *path=[Directory() stringByAppendingPathComponent:name];
  NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
  if(![attrs[NSFileType] isEqual:NSFileTypeRegular] || [attrs[NSFileSize] unsignedLongLongValue]>1024*1024)continue;
  NSString *body=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];if(!body)continue;
  [report appendFormat:@"\n===== %@ =====\n%@\n",name,body];count++;
 }
 if(error)[report appendFormat:@"\nDirectory error: %@ (%ld)\n",error.domain,(long)error.code];
 [report appendFormat:@"\n%@\n",ProcessSnapshot()];
 [report appendString:@"\nInjection checks (log file present):\n"];
 for(NSString *p in @[@"Bridge",@"nanoregistryd"]){
  NSString *f=[p stringByAppendingString:@".log"];
  [report appendFormat:@"%@: %@\n",p,[files containsObject:f]?@"DETECTED":@"NOT OBSERVED"];
 }
 if(!count)[report appendString:@"\nNo file logs yet. Open the Watch app and attempt pairing. If no logs appear, injection or sandbox restrictions may prevent file output. Collect sysdiagnose for unified logs.\n"];
 self.report=report;self.status.text=[NSString stringWithFormat:@"%lu log files · local only",(unsigned long)count];self.output.text=report;
}

- (void)beginBaseline { [self startSuite:YES]; }
- (void)beginBLE { [self startSuite:NO]; }
- (void)startSuite:(BOOL)baseline {
 if(self.scanRequested)return;
 self.baselineMode=baseline;self.phase=0;
 // Same independent, passive scan phases with Watch off and on; never modify native pairing.
 self.filters=[NSMutableArray arrayWithArray:@[@[],@[[CBUUID UUIDWithString:@"9AA4730F-B25C-4CC3-B821-C931559FC196"]],@[[CBUUID UUIDWithString:@"FE25"]]]];
 self.phaseLabels=[NSMutableArray arrayWithArray:@[@"Unfiltered",@"Native 128-bit Watch service",@"FE25"]];
 if(baseline){self.baselineDevices=nil;self.baselineApple=nil;[self.baselinePhases removeAllObjects];self.baselinePhases=[NSMutableDictionary new];}
 self.suiteLog=[NSMutableString stringWithFormat:@"\n%.3f BLE SUITE %@ (baseline in memory=%@)\n",NSDate.date.timeIntervalSince1970,baseline?@"WATCH OFF":@"WATCH ON",self.baselineDevices?@"YES":@"NO"];
 self.scanRequested=YES;self.scanButton.enabled=NO;self.baselineButton.enabled=NO;
 [self resetPhase];
 self.status.text=@"Waiting for Bluetooth… keep NextWatch open.";
 self.scanTimer=[NSTimer scheduledTimerWithTimeInterval:35 target:self selector:@selector(scanExpired:) userInfo:nil repeats:NO];
 self.ble=[[CBCentralManager alloc]initWithDelegate:self queue:dispatch_get_main_queue() options:@{CBCentralManagerOptionShowPowerAlertKey:@NO}];
}
- (void)resetPhase {
 self.callbacks=0;self.bleSeen=[NSMutableSet new];self.bleApple=[NSMutableSet new];self.bleServices=[NSMutableDictionary new];self.otherLongServiceDevices=[NSMutableSet new];
}
- (void)startPhase {
 [self.scanTimer invalidate];
 NSArray *filter=self.filters[self.phase];
 [self.ble scanForPeripheralsWithServices:filter.count?filter:nil options:@{CBCentralManagerScanOptionAllowDuplicatesKey:@YES}];
 self.status.text=[NSString stringWithFormat:@"Phase %lu/%lu: %@ · stay on this screen",(unsigned long)(self.phase+1),(unsigned long)self.filters.count,self.phaseLabels[self.phase]];
 self.scanTimer=[NSTimer scheduledTimerWithTimeInterval:25 target:self selector:@selector(scanExpired:) userInfo:nil repeats:NO];
}
- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
 if(!self.scanRequested || central!=self.ble)return;
 if(central.state==CBManagerStatePoweredOn){
  if(central.isScanning)return;
  [self startPhase];
 }else if(central.state!=CBManagerStateUnknown && central.state!=CBManagerStateResetting){
  [self finishBLE:[NSString stringWithFormat:@"Bluetooth unavailable state=%ld",(long)central.state]];
 }
}
- (void)centralManager:(CBCentralManager *)central didDiscoverPeripheral:(CBPeripheral *)peripheral advertisementData:(NSDictionary<NSString *,id> *)advertisementData RSSI:(NSNumber *)RSSI {
 if(!self.scanRequested || central!=self.ble)return;
 NSUUID *identifier=peripheral.identifier;if(!identifier)return;
 self.callbacks++;[self.bleSeen addObject:identifier];
 NSData *manufacturer=advertisementData[CBAdvertisementDataManufacturerDataKey];
 if([manufacturer isKindOfClass:NSData.class] && manufacturer.length>=2){const uint8_t *b=manufacturer.bytes;if(b[0]==0x4c && b[1]==0x00)[self.bleApple addObject:identifier];}
 NSMutableArray *services=[NSMutableArray new];
 for(NSString *key in @[CBAdvertisementDataServiceUUIDsKey,CBAdvertisementDataOverflowServiceUUIDsKey,CBAdvertisementDataSolicitedServiceUUIDsKey]){
  id values=advertisementData[key];if([values isKindOfClass:NSArray.class])[services addObjectsFromArray:values];
 }
 id serviceData=advertisementData[CBAdvertisementDataServiceDataKey];if([serviceData isKindOfClass:NSDictionary.class])[services addObjectsFromArray:[serviceData allKeys]];
 for(id value in services){if(![value isKindOfClass:CBUUID.class])continue;NSString *uuid=[(CBUUID *)value UUIDString];if(uuid.length!=4 && uuid.length!=8 && [uuid caseInsensitiveCompare:@"9AA4730F-B25C-4CC3-B821-C931559FC196"]!=NSOrderedSame){[self.otherLongServiceDevices addObject:identifier];continue;}
  NSMutableSet *set=self.bleServices[uuid];if(!set){set=[NSMutableSet new];self.bleServices[uuid]=set;}[set addObject:identifier];
 }
 self.status.text=[NSString stringWithFormat:@"%@ · %lu devices · %lu Apple candidates",self.phaseLabels[self.phase],(unsigned long)self.bleSeen.count,(unsigned long)self.bleApple.count];
}
- (void)scanExpired:(NSTimer *)timer {
 if(!self.ble.isScanning){[self finishBLE:@"Scan did not start or stopped early"];return;}
 [self recordPhase:@"25-second scan complete"];
 [self.ble stopScan];
 if(++self.phase<self.filters.count){[self resetPhase];[self startPhase];}
 else [self finishBLE:@"All phases complete"];
}
- (void)recordPhase:(NSString *)reason {
 NSMutableString *log=[NSMutableString stringWithFormat:@"%.3f INDEPENDENT BLE %@\nBluetooth state=%ld\nUnique peripherals=%lu\nCallbacks=%lu\nApple manufacturer candidates=%lu\nFE25 advertised candidates=%lu\n",NSDate.date.timeIntervalSince1970,reason,(long)self.ble.state,(unsigned long)self.bleSeen.count,(unsigned long)self.callbacks,(unsigned long)self.bleApple.count,(unsigned long)[self.bleServices[@"FE25"] count]];
 [log appendFormat:@"Known native service advertised candidates=%lu\nOther 128-bit service candidates=%lu\n",(unsigned long)[self.bleServices[@"9AA4730F-B25C-4CC3-B821-C931559FC196"] count],(unsigned long)self.otherLongServiceDevices.count];
 for(NSString *uuid in [[self.bleServices allKeys] sortedArrayUsingSelector:@selector(compare:)])[log appendFormat:@"Advertised service %@ count=%lu\n",uuid,(unsigned long)[self.bleServices[uuid] count]];
 NSString *phaseName=self.phaseLabels[self.phase];
 [log appendFormat:@"Phase: %@\n",phaseName];
 if(self.baselineMode && [reason isEqualToString:@"25-second scan complete"]){
   self.baselinePhases[phaseName]=@{@"devices":[self.bleSeen copy],@"apple":[self.bleApple copy],@"long":[self.otherLongServiceDevices copy]};
   if(self.phase==0){self.baselineDevices=[self.bleSeen copy];self.baselineApple=[self.bleApple copy];}
 }else if(!self.baselineMode){
   NSDictionary *base=self.baselinePhases[phaseName];
   if(base){
     NSMutableSet *newDevices=[self.bleSeen mutableCopy];[newDevices minusSet:base[@"devices"]];
     NSMutableSet *newApple=[self.bleApple mutableCopy];[newApple minusSet:base[@"apple"]];
     NSMutableSet *newLong=[self.otherLongServiceDevices mutableCopy];[newLong minusSet:base[@"long"]];
     [log appendFormat:@"Matched OFF baseline: %lu devices; %lu Apple candidates\nNew ON observations: %lu devices; %lu Apple candidates; %lu other-long-service candidates (not Watch identity)\n",(unsigned long)[base[@"devices"] count],(unsigned long)[base[@"apple"] count],(unsigned long)newDevices.count,(unsigned long)newApple.count,(unsigned long)newLong.count];
   }else [log appendString:@"No completed matching OFF phase in memory. Repeat baseline without closing monitor.\n"];
 }
 [self.suiteLog appendString:log];
}
- (void)finishBLE:(NSString *)reason {
 if(!self.scanRequested)return;
 if(self.phase<self.filters.count)[self recordPhase:reason];
 self.scanRequested=NO;[self.scanTimer invalidate];self.scanTimer=nil;[self.ble stopScan];
 [self.suiteLog appendFormat:@"Suite result: %@\nOnly aggregate counts, short service UUIDs and the known native scan UUID; no device IDs, names or raw payloads saved.\n",reason];
 NSString *log=self.suiteLog;
 NSString *path=[Directory() stringByAppendingPathComponent:@"independent-ble.log"];
 NSString *old=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL]?:@"";
 NSError *error=nil;BOOL ok=[[old stringByAppendingString:log] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&error];
 self.ble=nil;self.scanButton.enabled=YES;self.baselineButton.enabled=YES;[self refresh];
 self.status.text=ok?(self.baselineMode?@"Baseline ended. Turn Watch on, enter pairing mode, and tap 2 without closing NextWatch.":@"Comparison saved. Tap 3. Copy log."):@"Bluetooth report could not be saved.";
}
- (void)viewWillDisappear:(BOOL)animated {[super viewWillDisappear:animated];if(self.scanRequested)[self finishBLE:@"Scan interrupted by leaving monitor"];}

- (void)mark {
 NSString *path=[Directory() stringByAppendingPathComponent:@"test-markers.log"];NSString *line=[NSString stringWithFormat:@"%.3f USER starts pairing attempt\n",NSDate.date.timeIntervalSince1970];
 if(![NSFileManager.defaultManager fileExistsAtPath:path]) [@"" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
 NSFileHandle *h=[NSFileHandle fileHandleForWritingAtPath:path];if(h){[h seekToEndOfFile];[h writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];[h closeFile];}
 [self refresh];
}
- (void)copyLog {
 [self refresh]; if(!self.report.length)return;
 UIPasteboard.generalPasteboard.string=self.report;
 self.status.text=@"Full log copied. Paste it into ChatGPT.";
}
- (void)saveLog {
 [self refresh]; NSString *path=[Directory() stringByAppendingPathComponent:@"NextWatch-report.txt"]; NSError *error=nil;
 BOOL ok=[self.report writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&error];
 self.status.text=ok?@"Report saved. Find NextWatch-report.txt in the log directory shown below.":[NSString stringWithFormat:@"Save failed: %@",error.localizedDescription];
}
@end
@interface Delegate : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation Delegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
 self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];self.window.rootViewController=[Monitor new];[self.window makeKeyAndVisible];return YES;
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(Delegate.class));}}
