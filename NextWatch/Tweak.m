#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <objc/runtime.h>
#import <substrate.h>
#import <roothide.h>
#import <errno.h>
#import <os/log.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <sys/file.h>
#import <stdlib.h>
#import <string.h>
#import <dlfcn.h>
#import <stdbool.h>
static NSString *Directory;
static NSString *Process;
static NSMutableSet<NSString *> *Seen;
static NSMutableSet<NSString *> *RegistrySeen;
static NSMutableSet<NSString *> *Installed;
static os_log_t Channel;
static void Record(NSString *message) {
    @autoreleasepool {
        os_log_info(Channel,"%{public}@",message);
        NSString *line=[NSString stringWithFormat:@"%.3f %@[%d] %@\n",NSDate.date.timeIntervalSince1970,Process,getpid(),message];
        NSData *data=[line dataUsingEncoding:NSUTF8StringEncoding];
        NSString *path=[Directory stringByAppendingPathComponent:[Process stringByAppendingString:@".log"]];
        int fd=open(path.fileSystemRepresentation,O_WRONLY|O_CREAT|O_APPEND|O_NOFOLLOW|O_NONBLOCK,0644);
        if(fd<0){int err=errno; static BOOL reported=NO; if(!reported){reported=YES;os_log_error(Channel,"file open failed errno=%d %{public}@",err,Process);}return;}
        struct stat st;
        if(flock(fd,LOCK_EX|LOCK_NB)==0) {
            if(fstat(fd,&st)==0 && S_ISREG(st.st_mode) && st.st_size+(off_t)data.length<=512*1024)
                (void)write(fd,data.bytes,data.length);
            flock(fd,LOCK_UN);
        }
        close(fd);
    }
}

typedef bool (*FeatureQuery)(const char *,const char *);
static FeatureQuery OriginalFeatureQuery;
static __thread bool InFeatureTrace;
static __thread bool SelfTest;
static unsigned DynamicQueries;
static unsigned SelfTestHits;
static bool QueryFeature(const char *domain,const char *feature) {
    bool native=OriginalFeatureQuery(domain,feature);
    if(!domain || !feature || strcmp(domain,"Bridge")!=0 || strcmp(feature,"SuppressUHPConfusion")!=0) return native;
    if(SelfTest) {
        SelfTestHits++;
        return false;
    }
    if(!InFeatureTrace && __atomic_fetch_add(&DynamicQueries,1,__ATOMIC_RELAXED)<24) {
        InFeatureTrace=true;
        Dl_info caller={0};
        void *address=__builtin_return_address(0);
        BOOL known=dladdr(address,&caller)!=0;
        NSString *image=known && caller.dli_fname ? [[NSString stringWithUTF8String:caller.dli_fname] lastPathComponent] : @"unknown";
        Record([NSString stringWithFormat:@"ACTUAL FEATURE QUERY Bridge.SuppressUHPConfusion native=%d returned=0 caller=%@",native,image]);
        InFeatureTrace=false;
    }
    return false;
}
static void InstallFeatureTest(void) {
    void *symbol=dlsym(RTLD_DEFAULT,"_os_feature_enabled_impl");
    if(!symbol){Record(@"FEATURE TEST UNAVAILABLE: _os_feature_enabled_impl not resolved");return;}
    MSHookFunction(symbol,(void *)QueryFeature,(void **)&OriginalFeatureQuery);
    if(!OriginalFeatureQuery){Record(@"FEATURE TEST FAILED: original function unavailable");return;}
    bool native=OriginalFeatureQuery("Bridge","SuppressUHPConfusion");
    Record([NSString stringWithFormat:@"FEATURE TEST installed; native SuppressUHPConfusion=%d; UI-only override",native]);
    FeatureQuery volatile entry=(FeatureQuery)symbol;
    SelfTest=true;
    bool observed=entry("Bridge","SuppressUHPConfusion");
    SelfTest=false;
    Record([NSString stringWithFormat:@"FEATURE SELFTEST %@ native=%d effective=%d hookHits=%u (synthetic check, not pairing)",SelfTestHits==1&&!observed?@"PASS":@"FAIL",native,observed,SelfTestHits]);
}

// Test 3: exact observed method signatures; preserve all original arguments/results.
typedef struct { const char *cls; const char *sel; const char *encoding; int kind; } Target;
static const Target Targets[]={
 {"WPPairing","startProximityPairingServiceScanning","v16@0:8",0},
 {"WPPairing","stopProximityPairingServiceScanning","v16@0:8",0},
 {"WPPairing","startProximityPairingServiceScanningWithRSSI:duplicates:scanMode:","v36@0:8@16B24q28",1},
 {"WPPairing","startProximityPairingServiceScanningWithRSSI:duplicates:","v28@0:8@16B24",2},
 {"NRDevicePairingManager","prepareForPairingWithCompletion:","v24@0:8@?16",3},
 {"NRDevicePairingManager","startPairingDevice:withCompletion:resultBlock:","v40@0:8@16@?24@?32",4},
 {"NRDevicePairingManager","cancelPairing","v16@0:8",0},
 {"NRSystemVersionRequest","sendVersionRequestToCompanion","v16@0:8",0},
 {"NRPairingCompatibilityVersionInfo","pairingCompatibilityVersion","q16@0:8",5},
 {"NRPairingCompatibilityVersionInfo","minPairingCompatibilityVersion","q16@0:8",5},
 {"NRPairingCompatibilityVersionInfo","maxPairingCompatibilityVersion","q16@0:8",5},
 {"NRPairingCompatibilityVersionInfo","minPairingCompatibilityVersionWithChipID","q16@0:8",5},
 {"NRWatchPairingExtendedMetadata","pairingVersion","q16@0:8",5},
 {"NRDeviceProperties","pairingProtocolVersion","Q16@0:8",6},
 {"NRDeviceMonitor","isConnected","B16@0:8",7},
 {"NRDeviceMonitor","isRegistered","B16@0:8",7},
 {"COSBuddyWatchDiscoveryMonitor","startDiscoveryCoordinator","v16@0:8",0},
 {"COSBuddyWatchDiscoveryMonitor","discoverWatchesOrShowSpinner","v16@0:8",0},
 {"COSBuddyWatchDiscoveryMonitor","discoveryDidTimeout","v16@0:8",0},
 {"COSBuddyWatchDiscoveryMonitor","discoveredWatchNearby:","v24@0:8@16",8},
 {"COSWatchDiscoveryCoordinator","startDiscoveringWatchNearby","v16@0:8",0},
 {"COSWatchDiscoveryCoordinator","stopDiscoveringWatchNearby","v16@0:8",0},
 {"COSWatchDiscoveryCoordinator","_refreshWatchDiscoveryTimer","v16@0:8",0},
 {"COSWatchDiscoveryCoordinator","_checkForDiscoveredUnpairedWatches:","v24@0:8@16",8},
 {"COSWatchDiscoveryCoordinator","discoveredWatchNearby","B16@0:8",7},
 {"COSWatchDiscoveryCoordinator","setDiscoveredWatchNearby:","v20@0:8B16",10},
 {"COSManualPairingViewController","beginDiscovery","v16@0:8",0},
 {"COSManualPairingViewController","endDiscovery","v16@0:8",0},
 {"COSManualPairingViewController","updateDiscoveredDevices","B16@0:8",7},
 {"COSSecurePairingViewController","beginDiscovery","v16@0:8",0},
 {"COSSecurePairingViewController","endDiscovery","v16@0:8",0},
 {"COSSecurePairingViewController","updateDiscoveredDevices","B16@0:8",7},
 {"COSSecurePairingViewController","_discoveredNRDeviceForAdvertisedName:","@24@0:8@16",9},
 {"COSPairingTypeSelectionViewController","discoveryOperationComplete","v16@0:8",0},
 {"COSSetupController","setScannedDevice:","v24@0:8@16",8},
 {"COSSetupController","displayCompanionTooOldPairingFailureAlertWithDismissalHandler:","v24@0:8@?16",3},
 {"COSSetupController","displayWatchAppearsPairedOrOffAlert:","v24@0:8@?16",3},
 {"NRPairedDeviceRegistry","beginDiscovery","v16@0:8",0},
 {"NRPairedDeviceRegistry","endDiscovery","v16@0:8",0},
 {"NRPairedDeviceRegistry","_getLocalDeviceCollection","@16@0:8",11},
 {"NRPairedDeviceRegistry","sendDevicesUpdatedNotification","v16@0:8",0},
 {"NRRegistry","_notifyDiffObserversWithDiff:deviceCollection:secureProperties:","v40@0:8@16@24@32",12},
 {"CBCentralManager","scanForPeripheralsWithServices:options:","v32@0:8@16@24",13},
 {"CBCentralManager","_scanForPeripheralsWithServices:options:","v32@0:8@16@24",13},
 {"CBCentralManager","scanForPeripheralsWithServices:options:completion:","v40@0:8@16@24@?32",14},
 {"CBCentralManager","stopScan","v16@0:8",0},
 {"CBCentralManager","handlePeripheralDiscovered:","v24@0:8@16",8},
 {"CBCentralManager","handleScanComplete:","v24@0:8@16",8},
 {"CBCentralManager","handleScanFailedToStartWithError:","v24@0:8@16",15},
 {"CBCentralManager","discoveredPeripherals","@16@0:8",11},
 {"CBCentralManager","setIsScanning:","v20@0:8B16",10},
 {"WPPairing","deviceDiscovered:","v24@0:8@16",8},
 {"WPPairing","scanningStartedOfType:","v20@0:8C16",16},
 {"WPPairing","scanningStoppedOfType:","v20@0:8C16",16},
 {"WPPairing","scanningFailedToStart:ofType:","v28@0:8@16C24",17},
 {"NRPairingDaemon","xpcBeginDiscoveryWithBlock:","v24@0:8@?16",3},
 {"NRPairingDaemon","xpcEndDiscoveryWithBlock:","v24@0:8@?16",3},
 {"NRPairingDaemon","initBluetoothWithBlock:","v24@0:8@?16",3},
 {"NRPairingDaemon","_beginDiscoveryForDeviceID:","v24@0:8@16",8},
 {"NRPairingDaemon","proxyWillBeginDiscovering:","v24@0:8@16",8},
 {"NRPairingDaemon","proxyWillEndDiscovering:","v24@0:8@16",8},
 {"NRPairingDaemon","isBluetoothPoweredOn","B16@0:8",7},
 {"NRPairingDaemon","bluetoothIsScanning","B16@0:8",7},
 {"NRPairingDaemon","setBluetoothIsScanning:","v20@0:8B16",10},
 {"NRPairingDaemon","centralManager:didDiscoverPeripheral:advertisementData:RSSI:","v48@0:8@16@24@32@40",18},
 {"NRPairingDaemon","createDeviceFromBluetoothDiscoveryWithAdvertisementData:withBluetoothPeer:withRSSI:withBlock:","v48@0:8@16@24@32@?40",18},
 {"NRPairingDaemon","pairingVersionFromAdvertisedName:","q24@0:8@16",19},
 {"NRPairingDaemon","minPairingCompatibilityVersion","q16@0:8",5},
 {"NRPairingDaemon","maxPairingCompatibilityVersion","q16@0:8",5},
 {"NRPairingProxy","xpcBeginDiscoveryWithBlock:","v24@0:8@?16",3},
 {"NRPairingProxy","xpcEndDiscoveryWithBlock:","v24@0:8@?16",3},
 {"NRDevicePairingManager","startDiscoveryWithCompletion:","v24@0:8@?16",3},
 {"NRDevicePairingManager","cancelDiscovery","v16@0:8",0},
 {"CBDiscovery","bluetoothState","q16@0:8",5},
 {"CBDiscovery","discoveredDevices","@16@0:8",11},
 {"CBDiscovery","needsBLEScan","B16@0:8",7},

 {"EPDiscovererManager","centralManager:didDiscoverPeripheral:advertisementData:RSSI:","v48@0:8@16@24@32@40",18},
 {"EPDiscovererManager","centralManagerDidUpdateState:","v24@0:8@16",8},
 {"NRPairingStrategyNetworkRelayPairing","discovererBluetoothMayHaveFailed:","v24@0:8@16",8},
 {"EPDiscoverer","centralManager:didDiscoverPeripheral:advertisementData:RSSI:","v48@0:8@16@24@32@40",18},
 {"NRPairedDeviceRegistry","companionOOBDiscoverAndPairWithName:withOutOfBandPairingKey:withOptions:operationHasBegun:","v48@0:8@16@24@32@?40",18},

};
static NSString *ResultSummary(id value) {
    if(!value)return @"nil";
    if([value isKindOfClass:NSArray.class] || [value isKindOfClass:NSSet.class] || [value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSOrderedSet.class])
        return [NSString stringWithFormat:@"collection count=%lu",(unsigned long)[value count]];
    return [NSString stringWithFormat:@"present class=%@",NSStringFromClass([value class])];
}
static NSString *ScanServiceSummary(id value) {
    if(![value isKindOfClass:NSArray.class])return ResultSummary(value);
    NSMutableArray *shortIDs=[NSMutableArray new];NSMutableArray *longIDs=[NSMutableArray new];NSUInteger longCount=0;
    for(id item in (NSArray *)value){if(![item isKindOfClass:CBUUID.class])continue;NSString *uuid=[(CBUUID *)item UUIDString];if(uuid.length==4 || uuid.length==8)[shortIDs addObject:uuid];else {longCount++;[longIDs addObject:uuid];}}
    return [NSString stringWithFormat:@"%@ short services=%@ 128bit count=%lu serviceUUIDs=%@",ResultSummary(value),[shortIDs componentsJoinedByString:@","],(unsigned long)longCount,[[shortIDs arrayByAddingObjectsFromArray:longIDs] componentsJoinedByString:@","]];
}
static void HookTarget(const Target *t){
    Class cls=objc_getClass(t->cls); if(!cls)return;
    SEL sel=sel_registerName(t->sel);
    Method m=class_getInstanceMethod(cls,sel); if(!m)return;
    NSString *key=[NSString stringWithFormat:@"%s.%s",t->cls,t->sel];
    if([Seen containsObject:key])return;
    [Seen addObject:key];
    const char *encoding=method_getTypeEncoding(m);
    if(!encoding || strcmp(encoding,t->encoding)!=0){
        Record([NSString stringWithFormat:@"SKIP %@ ABI mismatch",key]); return;
    }
    // Do not hook inherited methods or touch callback payloads.
    unsigned n=0; Method *own=class_copyMethodList(cls,&n); BOOL found=NO;
    for(unsigned i=0;i<n;i++)if(method_getName(own[i])==sel){found=YES;break;}
    free(own); if(!found){Record([@"SKIP inherited " stringByAppendingString:key]);return;}
    IMP replacement=NULL;
    __block IMP original=NULL;
    switch(t->kind){
      case 0: { replacement=imp_implementationWithBlock(^(id obj){
        Record([@"EVENT " stringByAppendingString:key]);
        ((void(*)(id,SEL))original)(obj,sel);
      });break; }
      case 1: { replacement=imp_implementationWithBlock(^(id obj,id rssi,BOOL duplicates,long long mode){
        Record([@"EVENT " stringByAppendingString:key]);
        ((void(*)(id,SEL,id,BOOL,long long))original)(obj,sel,rssi,duplicates,mode);
      });break; }
      case 2: { replacement=imp_implementationWithBlock(^(id obj,id rssi,BOOL duplicates){
        Record([@"EVENT " stringByAppendingString:key]);
        ((void(*)(id,SEL,id,BOOL))original)(obj,sel,rssi,duplicates);
      });break; }
      case 3: { replacement=imp_implementationWithBlock(^(id obj,id completion){
        Record([@"EVENT " stringByAppendingString:key]);
        ((void(*)(id,SEL,id))original)(obj,sel,completion);
      });break; }
      case 4: { replacement=imp_implementationWithBlock(^(id obj,id device,id completion,id result){
        Record([@"EVENT " stringByAppendingString:key]);
        ((void(*)(id,SEL,id,id,id))original)(obj,sel,device,completion,result);
      });break; }
      case 5: { replacement=imp_implementationWithBlock(^long long(id obj){
        long long value=((long long(*)(id,SEL))original)(obj,sel);
        Record([NSString stringWithFormat:@"VALUE %@ = %lld",key,value]);return value;
      });break; }
      case 6: { replacement=imp_implementationWithBlock(^unsigned long long(id obj){
        unsigned long long value=((unsigned long long(*)(id,SEL))original)(obj,sel);
        Record([NSString stringWithFormat:@"VALUE %@ = %llu",key,value]);return value;
      });break; }
      case 7: { replacement=imp_implementationWithBlock(^BOOL(id obj){
        BOOL value=((BOOL(*)(id,SEL))original)(obj,sel);
        Record([NSString stringWithFormat:@"VALUE %@ = %d",key,value]);return value;
      });break; }
      case 8: { replacement=imp_implementationWithBlock(^(id obj,id arg){
        Record([NSString stringWithFormat:@"EVENT %@ argPresent=%d",key,arg!=nil]);
        ((void(*)(id,SEL,id))original)(obj,sel,arg);
      });break; }
      case 9: { replacement=imp_implementationWithBlock(^id(id obj,id arg){
        id value=((id(*)(id,SEL,id))original)(obj,sel,arg);
        Record([NSString stringWithFormat:@"VALUE %@ %@",key,ResultSummary(value)]);return value;
      });break; }
      case 10: { replacement=imp_implementationWithBlock(^(id obj,BOOL value){
        Record([NSString stringWithFormat:@"EVENT %@ flag=%d",key,value]);
        ((void(*)(id,SEL,BOOL))original)(obj,sel,value);
      });break; }
      case 11: { replacement=imp_implementationWithBlock(^id(id obj){
        id value=((id(*)(id,SEL))original)(obj,sel);
        Record([NSString stringWithFormat:@"REGISTRY %@ %@",key,ResultSummary(value)]);return value;
      });break; }
      case 12: { replacement=imp_implementationWithBlock(^(id obj,id diff,id collection,id props){
        Record([NSString stringWithFormat:@"REGISTRY DIFF %@ collection=%@",key,ResultSummary(collection)]);
        ((void(*)(id,SEL,id,id,id))original)(obj,sel,diff,collection,props);
      });break; }
      case 13: { replacement=imp_implementationWithBlock(^(id obj,id services,id options){
        Record([NSString stringWithFormat:@"SCAN %@ services=%@",key,ScanServiceSummary(services)]);
        ((void(*)(id,SEL,id,id))original)(obj,sel,services,options);
      });break; }
      case 14: { replacement=imp_implementationWithBlock(^(id obj,id services,id options,id completion){
        Record([NSString stringWithFormat:@"SCAN %@ services=%@",key,ScanServiceSummary(services)]);
        ((void(*)(id,SEL,id,id,id))original)(obj,sel,services,options,completion);
      });break; }
      case 15: { replacement=imp_implementationWithBlock(^(id obj,id err){
        if([err isKindOfClass:NSError.class]){NSError *e=err;Record([NSString stringWithFormat:@"SCAN FAILURE %@ domain=%@ code=%ld",key,e.domain,(long)e.code]);}
        else Record([NSString stringWithFormat:@"SCAN FAILURE %@ objectPresent=%d",key,err!=nil]);
        ((void(*)(id,SEL,id))original)(obj,sel,err);
      });break; }
      case 16: { replacement=imp_implementationWithBlock(^(id obj,unsigned char type){
        Record([NSString stringWithFormat:@"SCAN %@ type=%u",key,(unsigned)type]);
        ((void(*)(id,SEL,unsigned char))original)(obj,sel,type);
      });break; }
      case 17: { replacement=imp_implementationWithBlock(^(id obj,id err,unsigned char type){
        if([err isKindOfClass:NSError.class]){NSError *e=err;Record([NSString stringWithFormat:@"SCAN FAILURE %@ type=%u domain=%@ code=%ld",key,(unsigned)type,e.domain,(long)e.code]);}
        else Record([NSString stringWithFormat:@"SCAN FAILURE %@ type=%u objectPresent=%d",key,(unsigned)type,err!=nil]);
        ((void(*)(id,SEL,id,unsigned char))original)(obj,sel,err,type);
      });break; }
      case 18: { replacement=imp_implementationWithBlock(^(id obj,id a,id b,id c,id d){
        Record([NSString stringWithFormat:@"DISCOVERY CALLBACK %@ argsPresent=%d%d%d%d",key,a!=nil,b!=nil,c!=nil,d!=nil]);
        ((void(*)(id,SEL,id,id,id,id))original)(obj,sel,a,b,c,d);
      });break; }
      case 19: { replacement=imp_implementationWithBlock(^long long(id obj,id arg){
        long long value=((long long(*)(id,SEL,id))original)(obj,sel,arg);
        Record([NSString stringWithFormat:@"VERSION %@ = %lld",key,value]);return value;
      });break; }
    }
    if(replacement){MSHookMessageEx(cls,sel,replacement,&original);[Installed addObject:key];Record([@"HOOK " stringByAppendingString:key]);}
}
static void ScanRegistry(void) {
    // Read-only inventory. Only hook explicitly named getters with verified return/argument encodings.
    const char *classes[]={"NRPairedDeviceRegistry","NRDeviceRegistry","NRRegistry","NRDeviceManager","NRDeviceDiscovery","NRDeviceDiscoveryManager","NRDeviceDiscoveryClient","NRDeviceDiscoveryMonitor","CBCentralManager","WPPairing"};
    NSSet *objectGetters=[NSSet setWithArray:@[@"getDevices",@"getAllDevices",@"getPairedDevices",@"getUnpairedDevices",@"getDiscoveredDevices",@"getDiscoveredUnpairedDevices",@"devices",@"allDevices",@"pairedDevices",@"unpairedDevices",@"discoveredDevices",@"discoveredUnpairedDevices",@"getActivePairedDevice",@"activePairedDevice"]];
    NSSet *predicates=[NSSet setWithArray:@[@"getDevicesMatching:",@"getDevicesWithPredicate:",@"devicesMatchingPredicate:"]];
    NSSet *boolGetters=[NSSet setWithArray:@[@"isScanning",@"isBluetoothEnabled",@"isBluetoothPoweredOn",@"bluetoothEnabled",@"bluetoothPoweredOn",@"isDiscoveryActive"]];
    for(unsigned i=0;i<sizeof(classes)/sizeof(classes[0]);i++){
        Class cls=objc_getClass(classes[i]);if(!cls)continue;
        unsigned n=0;Method *methods=class_copyMethodList(cls,&n);
        for(unsigned j=0;j<n;j++){
            Method m=methods[j];const char *sel=sel_getName(method_getName(m));const char *enc=method_getTypeEncoding(m);
            if(!sel || !enc)continue;
            NSString *name=[NSString stringWithUTF8String:sel],*lower=name.lowercaseString;
            NSString *key=[NSString stringWithFormat:@"%s.%s",classes[i],sel];
            if(![RegistrySeen containsObject:key] && RegistrySeen.count<220 &&
               ([lower containsString:@"discover"]||[lower containsString:@"device"]||[lower containsString:@"bluetooth"]||[lower containsString:@"scan"]||[lower isEqualToString:@"state"])){
                [RegistrySeen addObject:key];
                Record([NSString stringWithFormat:@"REGISTRY METHOD %@ ABI=%s",key,enc]);
            }
            int kind=-1;
            if([objectGetters containsObject:name] && strcmp(enc,"@16@0:8")==0)kind=11;
            if([predicates containsObject:name] && (strcmp(enc,"@24@0:8@16")==0 || strcmp(enc,"@24@0:8@?16")==0))kind=9;
            if([boolGetters containsObject:name] && strcmp(enc,"B16@0:8")==0)kind=7;
            if(strcmp(classes[i],"CBCentralManager")==0 && [name isEqualToString:@"state"] && strcmp(enc,"q16@0:8")==0)kind=5;
            if(kind>=0){Target t={classes[i],sel,enc,kind};HookTarget(&t);}
        }
        free(methods);
    }
}

static void ScanDiscoveryClasses(void) {
    if(![Process isEqualToString:@"nanoregistryd"])return;
    const char *names[]={"EPDiscovererManager","EPDiscoverer","EPCentralManagerManager","NRPairingStrategyNetworkRelayPairing","EPSagaTransactionExtensiblePairing","NRExtensiblePairing","EPPeripheralObserver"};
    for(unsigned i=0;i<sizeof(names)/sizeof(names[0]);i++){
        Class cls=objc_getClass(names[i]);if(!cls)continue;
        NSString *classKey=[NSString stringWithFormat:@"DISCOVERY CLASS %s",names[i]];
        if(![RegistrySeen containsObject:classKey]){
            [RegistrySeen addObject:classKey];Record(classKey);
        }
        unsigned n=0;Method *methods=class_copyMethodList(cls,&n);
        for(unsigned j=0;j<n;j++){
            const char *sel=sel_getName(method_getName(methods[j]));
            const char *enc=method_getTypeEncoding(methods[j]);
            if(!sel||!enc)continue;
            NSString *name=[NSString stringWithUTF8String:sel],*lower=name.lowercaseString;
            if(!([lower containsString:@"discover"]||[lower containsString:@"scan"]||[lower containsString:@"bluetooth"]||[lower containsString:@"centralmanager"]||[lower containsString:@"pairing"]||[lower containsString:@"timeout"]))continue;
            NSString *key=[NSString stringWithFormat:@"EP %s.%s",names[i],sel];
            if(![RegistrySeen containsObject:key]&&RegistrySeen.count<500){
                [RegistrySeen addObject:key];Record([NSString stringWithFormat:@"DISCOVERY METHOD %@ ABI=%s",key,enc]);
            }
            // Observe selected callbacks only. Never inspect pairing keys, names, or payload contents.
            int kind=-1;
            if([name isEqualToString:@"centralManager:didDiscoverPeripheral:advertisementData:RSSI:"]&&strcmp(enc,"v48@0:8@16@24@32@40")==0)kind=18;
            if(([name isEqualToString:@"centralManagerDidUpdateState:"]||[name isEqualToString:@"discovererBluetoothMayHaveFailed:"])&&strcmp(enc,"v24@0:8@16")==0)kind=8;
            if(kind>=0){Target t={names[i],sel,enc,kind};HookTarget(&t);}
        }
        free(methods);
    }
}

static void Scan(void){
    @autoreleasepool {
        for(unsigned i=0;i<sizeof(Targets)/sizeof(Targets[0]);i++)HookTarget(&Targets[i]);
        ScanRegistry();
        ScanDiscoveryClasses();

        Record([NSString stringWithFormat:@"TRACE installed=%lu resolved=%lu registry-methods=%lu",(unsigned long)Installed.count,(unsigned long)Seen.count,(unsigned long)RegistrySeen.count]);
    }
}

static void (*OriginalAppear)(UIViewController *,SEL,BOOL);
static BOOL (*OriginalAction)(UIApplication *,SEL,SEL,id,id,UIEvent *);
static void WatchAppear(UIViewController *vc, SEL cmd, BOOL animated) {
    OriginalAppear(vc,cmd,animated);
    NSString *name=NSStringFromClass(vc.class);
    if([name hasPrefix:@"COS"] || [name containsString:@"Pairing"] || [name containsString:@"Watch"])
        Record([@"SCREEN " stringByAppendingString:name]);
    if([name isEqualToString:@"COSScanWatchViewController"])Record(@"SCANNER CHECK: NATIVE CAMERA CONTROLLER APPEARED");
    if([name isEqualToString:@"COSScanWatchDynamicHelpViewController"] || [name isEqualToString:@"COSAppleWatchPairingDiscoveryNoWatchViewController"])Record(@"SCANNER CHECK: DISCOVERY UI STILL PRESENT");
}
static BOOL WatchAction(UIApplication *app,SEL cmd,SEL action,id target,id sender,UIEvent *event) {
    NSString *name=target?NSStringFromClass([target class]):@"(responder chain)";
    NSString *selector=action?NSStringFromSelector(action):@"(null)";
    if([name hasPrefix:@"COS"] || [selector.lowercaseString containsString:@"pair"] || [selector.lowercaseString containsString:@"setup"])
        Record([NSString stringWithFormat:@"ACTION %@.%@",name,selector]);
    Scan(); // resolve newly loaded discovery classes before forwarding the user action
    return OriginalAction(app,cmd,action,target,sender,event);
}
static void InstallUI(void) {
    MSHookMessageEx(UIViewController.class,@selector(viewDidAppear:),(IMP)WatchAppear,(IMP *)&OriginalAppear);
    MSHookMessageEx(UIApplication.class,@selector(sendAction:to:from:forEvent:),(IMP)WatchAction,(IMP *)&OriginalAction);
    Record(@"UI TRACE installed (class and action names only)");
}
__attribute__((constructor)) static void Start(void) {
    @autoreleasepool {
        Process=NSProcessInfo.processInfo.processName;
        NSSet *allowed=[NSSet setWithArray:@[@"Bridge",@"nanoregistryd"]];
        if(![allowed containsObject:Process])return;
        Channel=os_log_create("com.nextsolution.nextwatch","pairing");
        Directory=jbroot(@"/var/mobile/Library/Logs/NextWatchDiscovery113");
        NSError *directoryError=nil;
        if(![NSFileManager.defaultManager createDirectoryAtPath:Directory withIntermediateDirectories:YES attributes:nil error:&directoryError])
            os_log_error(Channel,"directory setup failed %{public}@ %ld",directoryError.domain,(long)directoryError.code);
        Seen=[NSMutableSet new];RegistrySeen=[NSMutableSet new];Installed=[NSMutableSet new];
        Record([NSString stringWithFormat:@"LOADED NextWatch 1.1.3 euid=%u OS=%@",geteuid(),NSProcessInfo.processInfo.operatingSystemVersionString]);
        BOOL bridge=[Process isEqualToString:@"Bridge"];
        BOOL registry=[Process isEqualToString:@"nanoregistryd"];
        if(!bridge && !registry)return;
        if(bridge)InstallFeatureTest();
        // Resolve already-loaded, ABI-checked targets early; defer UI and inventory to main queue.
        if(registry){Record(@"DAEMON CHECK: observation only; native scan and authentication preserved");}
        dispatch_async(dispatch_get_main_queue(),^{Scan();if(bridge)InstallUI();});
        for(NSNumber *seconds in @[@0.05,@0.2,@0.5,@1,@2,@3,@5,@10,@20,@40,@60]){
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{Scan();});
        }
    }
}
