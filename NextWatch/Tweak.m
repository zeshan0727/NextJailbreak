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
#import <sys/sysctl.h>
#import "Shared.h"

static BOOL Bridge, Supported;
static unsigned Mode;
static bool SawCamera, SawFeature, StopReady, ResultReady, OutcomeReady, ConnectionReady;
static NSMutableSet<NSString *> *Installed;
static void Reload(void) {
    NWSettings s=NWGetSettings();
    __atomic_store_n(&Mode,(unsigned)(s.enabled | (s.experiment<<1)),__ATOMIC_RELEASE);
}
static BOOL Enabled(void) {
    return Supported && (__atomic_load_n(&Mode,__ATOMIC_ACQUIRE)&1);
}

// Only fixed codes. No arguments, user strings, device identifiers or payloads.
static void Record(uint64_t attempt,const char *code) {
    if (Supported && !Enabled()) return;
    char line[196];
    int count=snprintf(line,sizeof(line),"%llu %llu %s %llu %s\n",
        (unsigned long long)NWWall(),(unsigned long long)NWTick(),
        Bridge?"Bridge":"nanoregistryd",(unsigned long long)attempt,code);
    if (count<1 || (size_t)count>=sizeof(line)) return;
    int fd=NWOpen(@"events.log",O_WRONLY|O_APPEND|O_CREAT);
    if (fd<0) return;
    if (flock(fd,LOCK_EX|LOCK_NB)==0) {
        struct stat st;
        if (fstat(fd,&st)==0) {
            if (st.st_size+count<=512*1024 || ftruncate(fd,0)==0)
                (void)write(fd,line,(size_t)count);
        }
    }
    close(fd);
}
static BOOL IsClass(id obj,const char *name) {
    Class c=objc_lookUpClass(name);
    return c && [obj isKindOfClass:c];
}
static BOOL TargetOS(void) {
    NSOperatingSystemVersion v=NSProcessInfo.processInfo.operatingSystemVersion;
    char build[64]={0};
    size_t n=sizeof(build);
    return v.majorVersion==16 && v.minorVersion==0 && v.patchVersion==0 &&
           sysctlbyname("kern.osversion",build,&n,NULL,0)==0 && !strcmp(build,"20A362");
}

typedef bool (*FeatureQuery)(const char *,const char *);
static FeatureQuery OriginalFeatureQuery;
static __thread bool InFeatureTrace;
static __thread bool SelfTest;
static unsigned SelfTestHits;
static bool QueryFeature(const char *domain,const char *feature) {
    bool native=OriginalFeatureQuery(domain,feature);
    if (!domain || !feature || strcmp(domain,"Bridge") ||
        strcmp(feature,"SuppressUHPConfusion") || !Enabled()) return native;
    if (SelfTest) { SelfTestHits++; return false; }
    if (!InFeatureTrace && !__atomic_exchange_n(&SawFeature,true,__ATOMIC_RELAXED)) {
        InFeatureTrace=true;
        Record(0,native?"FEATURE_NATIVE_ON":"FEATURE_NATIVE_OFF");
        Record(0,"FEATURE_QUERY");
        InFeatureTrace=false;
    }
    return false;
}
static void InstallFeatureTest(void) {
    void *symbol=dlsym(RTLD_DEFAULT,"_os_feature_enabled_impl");
    if (!symbol) { Record(0,"FEATURE_MISSING"); return; }
    MSHookFunction(symbol,(void *)QueryFeature,(void **)&OriginalFeatureQuery);
    if (!OriginalFeatureQuery) { Record(0,"FEATURE_FAILED"); return; }
    if (!Enabled()) return;
    FeatureQuery volatile entry=(FeatureQuery)symbol;
    SelfTest=true;
    bool observed=entry("Bridge","SuppressUHPConfusion");
    SelfTest=false;
    Record(0,SelfTestHits==1 && !observed?"SELFTEST_OK":"FEATURE_FAILED");
}

// An in-memory, weak reference checks native object identity. We never keep the
// Watch alive, compare user data or save an identifier. Replacement objects
// intentionally leave the later stages unconfirmed.
static __weak id WatchMatch;
static uint64_t MatchTick;
static NSObject *MatchLock;
static void Remember(id device,uint64_t tick) {
    if (!tick || !IsClass(device,"NRDevice")) return;
    @synchronized(MatchLock) {
        if (MatchTick==tick && WatchMatch!=device) return;
        MatchTick=tick; WatchMatch=device;
    }
    Record(tick,"NATIVE_WATCH_MATCH");
}
static id CurrentMatch(uint64_t tick) {
    @synchronized(MatchLock) { return tick && tick==MatchTick ? WatchMatch : nil; }
}
static void RegistryResult(SEL sel,id value) {
    if (!value || !Enabled()) return;
    uint64_t tick=NWCurrent().tick;
    id match=CurrentMatch(tick);
    if (!match) return;
    const char *name=sel_getName(sel);
    if (!strcmp(name,"getActivePairedDevice")) {
        if (value==match) Record(tick,"MATCH_ACTIVE");
        return;
    }
    if (![value isKindOfClass:NSArray.class] && ![value isKindOfClass:NSSet.class]) return;
    for (id item in value) {
        if (item==match) {
            Record(tick,!strcmp(name,"getPairedDevices")?"MATCH_PAIRED":"MATCH_SETUP_COMPLETE");
            return;
        }
    }
}
static uint64_t Begin(const char *code,BOOL eligible) {
    if (!Enabled()) return 0;
    NWWindow w={NWTick(),NWWall(),eligible?1u:0u,0};
    if (!NWWrite(@"window",&w,sizeof(w))) {
        Record(0,"WINDOW_UNAVAILABLE"); return 0;
    }
    Record(w.tick,code);
    if (__atomic_load_n(&ConnectionReady,__ATOMIC_ACQUIRE)) Record(w.tick,"CONNECTION_HOOK");
    return w.tick;
}

static const char *WatchUUID="9AA4730F-B25C-4CC3-B821-C931559FC196";
static BOOL IsWatchUUID(id item) {
    return [item isKindOfClass:CBUUID.class] &&
        [[(CBUUID *)item UUIDString] isEqualToString:[NSString stringWithUTF8String:WatchUUID]];
}
static BOOL ContainsWatch(id services) {
    if (![services isKindOfClass:NSArray.class]) return NO;
    for (id service in services) if (IsWatchUUID(service)) return YES;
    return NO;
}

static char OwnerKey,ScanKey;
@interface NWScanRecord : NSObject
@property(nonatomic) uint64_t tick;
@property(atomic) BOOL stopped;
@property(atomic) BOOL raw;
@property(atomic) BOOL callback;
@property(atomic) BOOL solicited;
@property(atomic) BOOL reported;
@end
@implementation NWScanRecord
@end
static NWScanRecord *Tracked(id central) {
    if (!Enabled() || !central) return nil;
    NWScanRecord *r=objc_getAssociatedObject(central,&ScanKey);
    if (!r || r.stopped || NWTick()-r.tick>NWObserveMS) return nil;
    return r;
}
static void ReportActive(CBCentralManager *central,NWScanRecord *r) {
    if (r && !r.stopped && !r.reported && central.isScanning) {
        r.reported=YES;
        Record(r.tick,"SCAN_ACTIVE");
    }
}
static BOOL NativeOwner(CBCentralManager *central) {
    id delegate=central.delegate;
    if (IsClass(delegate,"EPCentralManagerManager") || IsClass(delegate,"EPDiscovererManager") ||
        IsClass(delegate,"NRPairingDaemon")) return YES;
    // Some versions forward the update through a proxy. Accept only the same
    // central object delivered to an ABI-verified EP state callback this window.
    NSNumber *tick=objc_getAssociatedObject(central,&OwnerKey);
    return tick && tick.unsignedLongLongValue==NWCurrent().tick;
}
static id ScanOptions(CBCentralManager *central,id services,id options,NWScanRecord **record) {
    if (!Enabled() || Bridge) return options;
    objc_setAssociatedObject(central,&ScanKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (![services isKindOfClass:NSArray.class] || [(NSArray *)services count]!=1 ||
        !IsWatchUUID([(NSArray *)services firstObject])) return options;
    NWWindow w=NWCurrent();
    if (!w.tick) return options;
    if (!NativeOwner(central)) { Record(w.tick,"OWNER_UNCONFIRMED"); return options; }
    NWScanRecord *r=[NWScanRecord new];
    r.tick=w.tick;
    *record=r;
    objc_setAssociatedObject(central,&ScanKey,r,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CBManagerState state=central.state;
    if (state==CBManagerStatePoweredOn) Record(w.tick,"BT_POWERED");
    else if (state==CBManagerStatePoweredOff || state==CBManagerStateUnauthorized ||
             state==CBManagerStateUnsupported) Record(w.tick,"BT_OFF_OR_DENIED");
    else Record(w.tick,"BT_PENDING");
    if (__atomic_load_n(&OutcomeReady,__ATOMIC_ACQUIRE)) Record(w.tick,"EP_OUTCOME_AVAILABLE");
    BOOL results=__atomic_load_n(&ResultReady,__ATOMIC_ACQUIRE);
    if (!results) Record(w.tick,"EP_HOOK_MISSING");
    NWSettings s=NWGetSettings();
    BOOL valid=(!options || [options isKindOfClass:NSDictionary.class]);
    id previous=valid ? [(NSDictionary *)options objectForKey:CBCentralManagerScanOptionSolicitedServiceUUIDsKey] : nil;
    if (previous && ![previous isKindOfClass:NSArray.class]) valid=NO;
    if (valid) for (id item in previous) if (![item isKindOfClass:CBUUID.class]) valid=NO;
    NWContext context={
        .daemon=!Bridge, .supportedBuild=Supported, .master=s.enabled && Enabled(),
        .experiment=s.experiment, .nativeOwner=true, .powered=state==CBManagerStatePoweredOn,
        .idle=!central.isScanning, .exactSingleService=true, .optionsValid=valid,
        .alreadySoliciting=ContainsWatch(previous),
        .hasStopHook=__atomic_load_n(&StopReady,__ATOMIC_ACQUIRE), .canObserve=results
    };
    if (NWEligible(context,w,NWTick(),NWWall())) {
        NSMutableDictionary *next=options ? [options mutableCopy] : [NSMutableDictionary dictionary];
        NSArray *prior=previous ?: @[];
        next[CBCentralManagerScanOptionSolicitedServiceUUIDsKey]=
            [prior arrayByAddingObject:[(NSArray *)services firstObject]];
        NSDictionary *frozen=[next copy];
        if (frozen && NWClaim(w,context)) {
            Record(w.tick,"SOLICITATION_ADDED");
            return frozen;
        }
    }
    Record(w.tick,"NATIVE_OPTIONS");
    if (!context.experiment) Record(w.tick,"EXPERIMENT_OFF");
    else if (context.alreadySoliciting) Record(w.tick,"ALREADY_SOLICITING");
    else if (w.claimed) Record(w.tick,"WINDOW_CONSUMED");
    else if (!w.cameraRequest) Record(w.tick,"OBSERVE_ONLY");
    else if (!NWFresh(w,NWTick(),NWWall(),NWArmMS)) Record(w.tick,"OUTSIDE_WINDOW");
    else if (!context.idle) Record(w.tick,"ALREADY_SCANNING");
    else Record(w.tick,"GUARD_SKIPPED");
    return options;
}
static void ObserveResult(id central,id peripheral,id advertisement,BOOL ep) {
    NWScanRecord *r=Tracked(central);
    if (!r || ![peripheral isKindOfClass:CBPeripheral.class] ||
        ![advertisement isKindOfClass:NSDictionary.class]) return;
    if (!r.raw) { r.raw=YES; Record(r.tick,"CENTRAL_RESULT"); }
    if (ep && !r.callback) { r.callback=YES; Record(r.tick,"EP_RESULT"); }
    // We inspect membership of the one service only. No packet data leaves this call.
    if (!r.solicited && ContainsWatch(advertisement[CBAdvertisementDataSolicitedServiceUUIDsKey])) {
        r.solicited=YES; Record(r.tick,"SOLICITED_MATCH");
    }
}

// Reduced 1.1.4 target table. No process-wide action hook or method inventory.
// The selector string, encoding and implementing class are matched as a unit.
typedef enum {
    Screen, Manual, CameraRequest, ManualRequest, DeviceArg, DeviceResult, RegistryList,
    Alert, Connection, Power, Scan, ScanFlag, Stop, ScanError, Discovery, Outcome, Marker
} Kind;
typedef struct {
    const char *cls,*sel,*encoding;
    Kind kind;
    const char *code;
} Target;
static const Target UITargets[]={
    {"COSScanWatchViewController","viewDidAppear:","v20@0:8B16",Screen,NULL},
    {"COSSecurePairingViewController","beginDiscovery","v16@0:8",Manual,NULL},
    {"COSManualPairingViewController","beginDiscovery","v16@0:8",Manual,NULL},
    {"NRPairedDeviceRegistry","companionOOBDiscoverAndPairWithName:withOutOfBandPairingKey:withOptions:operationHasBegun:","v48@0:8@16@24@32@?40",CameraRequest,NULL},
    {"NRPairedDeviceRegistry","companionPasscodePairWithDevice:withOptions:operationHasBegun:","v40@0:8@16@24@?32",ManualRequest,NULL},
    {"COSSecurePairingViewController","_discoveredNRDeviceForAdvertisedName:","@24@0:8@16",DeviceResult,NULL},
    {"COSSetupController","setScannedDevice:","v24@0:8@16",DeviceArg,NULL},
    {"COSSetupController","displayCompanionTooOldPairingFailureAlertWithDismissalHandler:","v24@0:8@?16",Alert,"COMPANION_TOO_OLD"},
    {"COSSetupController","displayWatchAppearsPairedOrOffAlert:","v24@0:8@?16",Alert,"PAIRED_OR_OFF_ALERT"},
    {"NRPairedDeviceRegistry","getPairedDevices","@16@0:8",RegistryList,NULL},
    {"NRPairedDeviceRegistry","getSetupCompletedDevices","@16@0:8",RegistryList,NULL},
    {"NRPairedDeviceRegistry","getActivePairedDevice","@16@0:8",RegistryList,NULL},
    {"NRDevice","isConnected","B16@0:8",Connection,NULL}
};
static const Target DaemonTargets[]={
    {"EPCentralManagerManager","centralManagerDidUpdateState:","v24@0:8@16",Power,NULL},
    {"EPDiscovererManager","centralManagerDidUpdateState:","v24@0:8@16",Power,NULL},
    {"EPCentralManagerManager","centralManager:didDiscoverPeripheral:advertisementData:RSSI:","v48@0:8@16@24@32@40",Discovery,NULL},
    {"EPDiscovererManager","centralManager:didDiscoverPeripheral:advertisementData:RSSI:","v48@0:8@16@24@32@40",Discovery,"EP_RESULT"},
    {"EPDiscoverer","discovererBluetoothMayHaveFailed:","v24@0:8@16",Outcome,"EP_WARNING"},
    {"EPDiscovererManager","collectionPairingSuccess:","v24@0:8@16",Outcome,"EP_SUCCESS"},
    {"EPDiscovererManager","collectionPairingFailure:","v24@0:8@16",Outcome,"EP_FAILURE"},
    {"EPSagaTransactionExtensiblePairing","_beginDirectBluetoothPairingTransaction","v16@0:8",Marker,"EP_TRANSACTION"},
    {"EPSagaTransactionExtensiblePairing","_beginNetworkRelayBluetoothPairingTransaction","v16@0:8",Marker,"EP_TRANSACTION"},
    {"EPSagaTransactionExtensiblePairing","pairingCompleted","v16@0:8",Marker,"EP_COMPLETED"},
    {"CBCentralManager","handleScanFailedToStartWithError:","v24@0:8@16",ScanError,NULL},
    {"CBCentralManager","setIsScanning:","v20@0:8B16",ScanFlag,NULL},
    {"CBCentralManager","stopScan","v16@0:8",Stop,NULL},
    {"CBCentralManager","scanForPeripheralsWithServices:options:","v32@0:8@16@24",Scan,NULL}
};
// Guard only our code. Original calls and their exceptions stay outside.
#define NW_TRY(...) @try { __VA_ARGS__ } @catch (__unused NSException *ex) { Record(0,"OBSERVER_ERROR"); }
static void HookTarget(const Target *t) {
    NSString *key=[NSString stringWithFormat:@"%s.%s",t->cls,t->sel];
    if ([Installed containsObject:key]) return;
    Class cls=objc_lookUpClass(t->cls);
    if (!cls) return;
    SEL sel=sel_registerName(t->sel);
    Method method=class_getInstanceMethod(cls,sel);
    if (!method) return;
    const char *encoding=method_getTypeEncoding(method);
    [Installed addObject:key];
    if (!encoding || strcmp(encoding,t->encoding)) { Record(0,"ABI_SKIP"); return; }
    // Only the known UIKit lifecycle method may be inherited. Hook the narrow
    // controller subclass even then, never UIViewController itself.
    Class parent=class_getSuperclass(cls);
    if (parent && method==class_getInstanceMethod(parent,sel) && t->kind!=Screen) return;
    __block IMP original=NULL;
    IMP replacement=NULL;
    switch (t->kind) {
        case Screen:
            replacement=imp_implementationWithBlock(^(id obj,BOOL animated){
                ((void(*)(id,SEL,BOOL))original)(obj,sel,animated);
                NW_TRY(
                    if (Enabled() && [(UIViewController *)obj viewIfLoaded].window) {
                        __atomic_store_n(&SawCamera,true,__ATOMIC_RELEASE);
                        Record(0,"CAMERA_VISIBLE");
                    }
                )
            }); break;
        case Manual:
            replacement=imp_implementationWithBlock(^(id obj){
                NW_TRY(Begin("MANUAL_BEGIN",NO);)
                ((void(*)(id,SEL))original)(obj,sel);
            }); break;
        case CameraRequest:
            replacement=imp_implementationWithBlock(^(id obj,id a,id b,id c,id d){
                uint64_t tick=0;
                NW_TRY(
                    BOOL visible=__atomic_load_n(&SawCamera,__ATOMIC_ACQUIRE);
                    tick=Begin("CAMERA_REQUEST",visible && a!=nil && b!=nil);
                )
                ((void(*)(id,SEL,id,id,id,id))original)(obj,sel,a,b,c,d);
                NW_TRY(if (tick) Record(tick,"REQUEST_RETURNED");)
            }); break;
        case ManualRequest:
            replacement=imp_implementationWithBlock(^(id obj,id a,id b,id c){
                uint64_t tick=0;
                NW_TRY(tick=Begin("MANUAL_REQUEST",NO); Remember(a,tick);)
                ((void(*)(id,SEL,id,id,id))original)(obj,sel,a,b,c);
                NW_TRY(if (tick) Record(tick,"REQUEST_RETURNED");)
            }); break;
        case DeviceArg:
        case Alert:
        case Outcome:
        case ScanError:
        case Power:
            replacement=imp_implementationWithBlock(^(id obj,id arg){
                NW_TRY(
                    if (Enabled()) {
                        if (t->kind==Power && [arg isKindOfClass:CBCentralManager.class]) {
                            uint64_t tick=NWCurrent().tick;
                            if (tick) objc_setAssociatedObject(arg,&OwnerKey,@(tick),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        } else if (t->kind==ScanError) {
                            NWScanRecord *r=Tracked(obj);
                            if (r && arg) Record(r.tick,"SCAN_REJECTED");
                        } else if (t->kind==DeviceArg) {
                            if (arg) Remember(arg,NWCurrent().tick);
                            else Record(NWCurrent().tick,"SCANNED_DEVICE_NIL");
                        } else if (t->kind==Alert || (t->kind==Outcome && arg)) {
                            uint64_t tick=NWCurrent().tick;
                            if (tick || t->kind==Alert) Record(tick,t->code);
                        }
                    }
                )
                ((void(*)(id,SEL,id))original)(obj,sel,arg);
            }); break;
        case DeviceResult:
            replacement=imp_implementationWithBlock(^id(id obj,id arg){
                id result=((id(*)(id,SEL,id))original)(obj,sel,arg);
                NW_TRY(if (Enabled() && arg && result) Remember(result,NWCurrent().tick);)
                return result;
            }); break;
        case RegistryList:
            replacement=imp_implementationWithBlock(^id(id obj){
                id result=((id(*)(id,SEL))original)(obj,sel);
                NW_TRY(RegistryResult(sel,result);)
                return result;
            }); break;
        case Connection:
            replacement=imp_implementationWithBlock(^BOOL(id obj){
                BOOL result=((BOOL(*)(id,SEL))original)(obj,sel);
                NW_TRY(
                    if (Enabled()) {
                        uint64_t tick=NWCurrent().tick;
                        if (obj==CurrentMatch(tick)) Record(tick,result?"MATCH_ONLINE":"MATCH_OFFLINE");
                    }
                )
                return result;
            }); break;
        case Scan:
            replacement=imp_implementationWithBlock(^(id obj,id services,id options){
                NWScanRecord *r=nil;
                id effective=options;
                NW_TRY(effective=ScanOptions(obj,services,options,&r);)
                ((void(*)(id,SEL,id,id))original)(obj,sel,services,effective);
                NW_TRY(ReportActive(obj,r);)
            }); break;
        case ScanFlag:
            replacement=imp_implementationWithBlock(^(id obj,BOOL scanning){
                ((void(*)(id,SEL,BOOL))original)(obj,sel,scanning);
                NW_TRY(
                    NWScanRecord *r=Tracked(obj);
                    if (r && scanning) ReportActive(obj,r);
                    if (r && !scanning && ![(CBCentralManager *)obj isScanning]) {
                        r.stopped=YES; Record(r.tick,"SCAN_STOPPED");
                    }
                )
            }); break;
        case Stop:
        case Marker:
            replacement=imp_implementationWithBlock(^(id obj){
                NWScanRecord *r=nil;
                uint64_t tick=0;
                NW_TRY(
                    if (Enabled()) {
                        if (t->kind==Stop) r=Tracked(obj);
                        else tick=NWCurrent().tick;
                    }
                )
                ((void(*)(id,SEL))original)(obj,sel);
                NW_TRY(
                    if (r && !r.stopped && ![(CBCentralManager *)obj isScanning]) {
                        r.stopped=YES; Record(r.tick,"SCAN_STOPPED");
                    }
                    if (tick) Record(tick,t->code);
                )
            }); break;
        case Discovery:
            replacement=imp_implementationWithBlock(^(id obj,id a,id b,id c,id d){
                NW_TRY(ObserveResult(a,b,c,t->code!=NULL);)
                ((void(*)(id,SEL,id,id,id,id))original)(obj,sel,a,b,c,d);
            }); break;
    }
    if (!replacement) return;
    MSHookMessageEx(cls,sel,replacement,&original);
    if (!original) { Record(0,"HOOK_UNAVAILABLE"); return; }
    if (t->kind==Stop) __atomic_store_n(&StopReady,true,__ATOMIC_RELEASE);
    if (t->kind==Discovery && t->code) __atomic_store_n(&ResultReady,true,__ATOMIC_RELEASE);
    if (t->kind==Outcome && !strcmp(t->code,"EP_SUCCESS")) __atomic_store_n(&OutcomeReady,true,__ATOMIC_RELEASE);
    if (t->kind==Connection) __atomic_store_n(&ConnectionReady,true,__ATOMIC_RELEASE);
    if (t->kind==Screen) Record(0,"CAMERA_OBSERVER");
    if (t->kind==CameraRequest) Record(0,"REQUEST_OBSERVER");
    if (t->kind==Scan) Record(0,"SCAN_OBSERVER");
}
static void Resolve(void) {
    @autoreleasepool {
        const Target *targets=Bridge?UITargets:DaemonTargets;
        size_t n=Bridge?sizeof(UITargets)/sizeof(Target):sizeof(DaemonTargets)/sizeof(Target);
        for (size_t i=0;i<n;i++) HookTarget(&targets[i]);
    }
}
__attribute__((constructor)) static void Start(void) {
    @autoreleasepool {
        NSString *name=NSProcessInfo.processInfo.processName;
        Bridge=[name isEqualToString:@"Bridge"];
        if (!Bridge && ![name isEqualToString:@"nanoregistryd"]) return;
        if (!NWPrepare()) return;
        Supported=TargetOS();
        if (!Supported) { Record(0,"UNSUPPORTED"); return; }
        Installed=[NSMutableSet new];
        MatchLock=[NSObject new];
        Reload();
        int token=0;
        notify_register_dispatch(NW_NOTIFY,&token,dispatch_get_main_queue(),^(int unused){
            BOOL was=Enabled();
            Reload();
            if (!was && Enabled()) Record(0,Bridge?"BRIDGE_LIVE":"DAEMON_LIVE");
            if (!Enabled()) {
                __atomic_store_n(&SawCamera,false,__ATOMIC_RELEASE);
                __atomic_store_n(&SawFeature,false,__ATOMIC_RELAXED);
            }
        });
        Record(0,Bridge?"BRIDGE_LIVE":"DAEMON_LIVE");
        if (Bridge) InstallFeatureTest();
        dispatch_async(dispatch_get_main_queue(),^{ Resolve(); });
        // A bounded second and third lookup for classes loaded after launch.
        for (NSNumber *delay in @[@1,@5]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),
                            dispatch_get_main_queue(),^{ Resolve(); });
        }
    }
}
