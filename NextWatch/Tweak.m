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
static bool SawCamera, SawFeature, ResultReady, OutcomeReady, ConnectionReady;
static bool DirectReady, RelayReady, EndReady, RelayObserver, RelayEngine;
static char TransactionKey;
static int EngineDescriptor=-1;
static uint64_t DaemonStart;
static bool LaunchABI,RecoveryLaunch,FirstReadConsumed;
static unsigned LaunchProbes,LaunchGuard; // 0 idle, 1 reserving, 2 armed, 3 held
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
// Check metadata before the first real feature query. Do not send messages to
// pairing objects, run the pairing methods, wait for main or install hooks here.
static bool CheckLaunchABI(void) {
    if (Bridge || !Supported) return false;
    if (__atomic_load_n(&LaunchABI,__ATOMIC_ACQUIRE)) return true;
    if (__atomic_fetch_add(&LaunchProbes,1,__ATOMIC_RELAXED)>=3) return false;
    Class cls=objc_lookUpClass("EPSagaTransactionExtensiblePairing");
    if (!cls) return false;
    unsigned count=0,mask=0;
    Method *methods=class_copyMethodList(cls,&count);
    if (!methods) return false;
    for (unsigned i=0;i<count && mask!=7u;i++) {
        NWTransactionMethod(sel_getName(method_getName(methods[i])),
                            method_getTypeEncoding(methods[i]),&mask);
    }
    free(methods);
    if (mask!=7u) return false;
    if (!__atomic_exchange_n(&LaunchABI,true,__ATOMIC_ACQ_REL)) Record(0,"BOOT_ABI_VERIFIED");
    return true;
}
static bool HoldRelay(void) {
    return !Bridge && (RecoveryLaunch || __atomic_load_n(&LaunchGuard,__ATOMIC_ACQUIRE)==3);
}
// Measure the recovery interval from the actual override, even if the daemon
// has been idle for minutes. A recovery launch stays held for its lifetime.
static void ScheduleGuardRelease(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)NWRecoveryMS*NSEC_PER_MSEC),
                   dispatch_get_main_queue(),^{
        if (RecoveryLaunch || __atomic_load_n(&LaunchGuard,__ATOMIC_ACQUIRE)==2) {
            int fd=NWOpen(@"startup.pending",O_RDONLY);
            if (fd>=0) {
                if (unlink(NWPath(@"startup.pending").fileSystemRepresentation)==0)
                    Record(0,RecoveryLaunch?"BOOT_RECOVERY_STABLE":"BOOT_STABLE");
                close(fd);
            }
        }
    });
}
static bool ReserveStartup(void) {
    unsigned expected=0;
    if (!__atomic_compare_exchange_n(&LaunchGuard,&expected,1,false,__ATOMIC_ACQ_REL,__ATOMIC_ACQUIRE))
        return expected==2;
    int fd=NWOpen(@"startup.pending",O_CREAT|O_EXCL|O_WRONLY);
    if (fd>=0) close(fd);
    __atomic_store_n(&LaunchGuard,fd>=0?2u:3u,__ATOMIC_RELEASE);
    if (fd>=0) ScheduleGuardRelease();
    return fd>=0;
}
static void PrepareStartup(void) {
    DaemonStart=NWTick();
    struct stat st;
    RecoveryLaunch=lstat(NWPath(@"startup.pending").fileSystemRepresentation,&st)==0 || errno!=ENOENT;
    if (RecoveryLaunch) Record(0,"BOOT_SAFETY_HOLD");
    if (Enabled() && !RecoveryLaunch) CheckLaunchABI();
    if (RecoveryLaunch) ScheduleGuardRelease();
}
static bool HandleFirstRelay(const char *domain,const char *key,bool native,NWSettings s,
                             bool experiment,NWWindow w,bool *result) {
    if (Bridge || !NWRelayKey(domain,key)) return false;
    const uint64_t now=NWTick();
    const bool consumed=__atomic_exchange_n(&FirstReadConsumed,true,__ATOMIC_ACQ_REL);
    if (!NWBeforeAttempt(consumed,w,DaemonStart,now)) return false;
    bool ready=__atomic_load_n(&LaunchABI,__ATOMIC_ACQUIRE) ||
               __atomic_load_n(&RelayEngine,__ATOMIC_ACQUIRE);
    if (!native && !ready && !HoldRelay() && s.enabled && experiment) ready=CheckLaunchABI();
    NWBootChoice decision=NWFirstRelay(domain,key,native,!Bridge,Supported,Enabled() && s.enabled,
        experiment,ready,HoldRelay(),consumed,w,DaemonStart,now);
    if (decision==NWBootSelected && !ReserveStartup()) decision=NWBootHeld;
    const char *event=NULL;
    switch (decision) {
        case NWBootSkip: return false;
        case NWBootSelected: event="FIRST_RELAY_OFF_TO_ON"; break;
        case NWBootNativeOn: event="FIRST_RELAY_ALREADY_ON"; break;
        case NWBootDisabled: event="FIRST_RELAY_OFF_DISABLED"; break;
        case NWBootNoABI: event="FIRST_RELAY_OFF_ABI_MISSING"; break;
        case NWBootHeld: event="FIRST_RELAY_OFF_HELD"; break;
    }
    Record(0,event);
    *result=native || decision==NWBootSelected;
    return true;
}
// An exclusive advisory lock lives only for the verified daemon's lifetime.
// Bridge will not opt in based on an old file left behind after a restart.
static void PublishEngine(void) {
    if (Bridge || HoldRelay() || EngineDescriptor>=0 || !DirectReady || !RelayReady || !EndReady || !RelayObserver) return;
    int fd=NWOpen(@"relay.ready",O_RDWR|O_CREAT);
    if (fd<0) return;
    if (flock(fd,LOCK_EX|LOCK_NB)!=0) { close(fd); return; }
    EngineDescriptor=fd;
    __atomic_store_n(&RelayEngine,true,__ATOMIC_RELEASE);
    Record(0,"EP_ROUTES_VERIFIED");
}
static bool EnginePresent(void) {
    if (!Bridge) return !HoldRelay() && __atomic_load_n(&RelayEngine,__ATOMIC_ACQUIRE);
    int fd=NWOpen(@"relay.ready",O_RDONLY);
    if (fd<0) return false;
    bool held=flock(fd,LOCK_SH|LOCK_NB)<0 && errno==EWOULDBLOCK;
    close(fd);
    return held;
}
static bool RelayQuery(const char *domain,const char *key,bool native) {
    NWSettings s=NWGetSettings();
    bool experiment=s.experiment && (__atomic_load_n(&Mode,__ATOMIC_ACQUIRE)&2);
    bool effective=native;
    NWWindow w=NWCurrent();
    if (HandleFirstRelay(domain,key,native,s,experiment,w,&effective)) return effective;
    NWChoice choice=NWChoose(domain,key,native,Supported,Enabled() && s.enabled,
        experiment,EnginePresent(),w,NWTick(),NWWall());
    const bool preview=w.kind==NWPreview;
    const char *event=NULL;
    switch (choice) {
        case NWSelect: event=preview?"PREVIEW_RELAY_SELECTED":"RELAY_SELECTED"; break;
        case NWNative: event=preview?"PREVIEW_RELAY_NATIVE":"RELAY_NATIVE"; break;
        case NWNoEngine: event=preview?"PREVIEW_RELAY_UNAVAILABLE":"RELAY_UNAVAILABLE"; break;
        case NWDisabled: event="RELAY_DISABLED"; break;
        case NWOutside:
            event=w.closed ? (native?"RELAY_CLOSED_ON":"RELAY_CLOSED_OFF") :
                             (native?"RELAY_IDLE_ON":"RELAY_IDLE_OFF");
            break;
        case NWOther: return native;
    }
    // Only feature decisions are logged. No broad feature inventory.
    static uint64_t lastDecision=0;
    uint64_t token=(w.tick<<5)|(w.closed?16u:0u)|(native?8u:0u)|(uint64_t)choice;
    if (__atomic_exchange_n(&lastDecision,token,__ATOMIC_RELAXED)!=token)
        Record(w.tick,event);
    return native || choice==NWSelect;
}
static bool QueryFeature(const char *domain,const char *feature) {
    bool native=OriginalFeatureQuery(domain,feature);
    if (!domain || !feature || InFeatureTrace || !Enabled()) return native;
    if (!SelfTest && NWRelayKey(domain,feature)) {
        bool result=native;
        InFeatureTrace=true;
        @try { result=RelayQuery(domain,feature,native); }
        @catch (__unused NSException *error) { result=native; }
        @finally { InFeatureTrace=false; }
        return result;
    }
    if (!Bridge || strcmp(domain,"Bridge") || strcmp(feature,"SuppressUHPConfusion")) return native;
    if (SelfTest) { SelfTestHits++; return false; }
    if (!__atomic_exchange_n(&SawFeature,true,__ATOMIC_RELAXED)) {
        InFeatureTrace=true;
        Record(0,native?"FEATURE_NATIVE_ON":"FEATURE_NATIVE_OFF");
        Record(0,"FEATURE_QUERY");
        InFeatureTrace=false;
    }
    return false;
}
static void InstallFeatureTest(void) {
    void *symbol=dlsym(RTLD_DEFAULT,"_os_feature_enabled_impl");
    if (!symbol) { Record(0,Bridge?"FEATURE_MISSING":"RELAY_HOOK_MISSING"); return; }
    MSHookFunction(symbol,(void *)QueryFeature,(void **)&OriginalFeatureQuery);
    if (!OriginalFeatureQuery) { Record(0,Bridge?"FEATURE_FAILED":"RELAY_HOOK_MISSING"); return; }
    RelayObserver=true;
    Record(0,"RELAY_OBSERVER");
    // Exercise only the known UI flag. Never manufacture a relay query.
    if (!Bridge || !Enabled()) return;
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
static uint64_t Begin(const char *code,uint32_t kind) {
    if (!Enabled()) return 0;
    NWWindow w={NWTick(),NWWall(),kind,0};
    if (!NWWrite(@"window",&w,sizeof(w))) {
        Record(0,"WINDOW_UNAVAILABLE"); return 0;
    }
    Record(w.tick,code);
    if (kind!=NWPreview) {
        if (__atomic_load_n(&ConnectionReady,__ATOMIC_ACQUIRE)) Record(w.tick,"CONNECTION_HOOK");
        Record(w.tick,EnginePresent()?"DAEMON_ROUTES_READY":"DAEMON_ROUTES_UNCONFIRMED");
    }
    return w.tick;
}

static const char *WatchUUID="9AA4730F-B25C-4CC3-B821-C931559FC196";
static BOOL IsWatchUUID(id item) {
    return [item isKindOfClass:CBUUID.class] &&
        [[(CBUUID *)item UUIDString] isEqualToString:[NSString stringWithUTF8String:WatchUUID]];
}
static char OwnerKey,ScanKey;
@interface NWScanRecord : NSObject
@property(nonatomic) uint64_t tick;
@property(atomic) BOOL stopped;
@property(atomic) BOOL raw;
@property(atomic) BOOL callback;
@property(atomic) BOOL packet;
@property(atomic) BOOL daemonResult;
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
// Passive observation. Every original service and scan option is forwarded.
// A different native transport may use a different filter. We only report its shape.
static NWScanRecord *ObserveScan(CBCentralManager *central,id services) {
    if (!Enabled() || Bridge) return nil;
    objc_setAssociatedObject(central,&ScanKey,nil,OBJC_ASSOCIATION_RETAIN);
    NWWindow w=NWCurrent();
    if (!w.tick || w.closed || w.kind==NWPreview ||
        !NWFresh(w,NWTick(),NWWall(),NWRequestMS)) return nil;
    if (!NativeOwner(central)) { Record(w.tick,"OWNER_UNCONFIRMED"); return nil; }
    BOOL exact=[services isKindOfClass:NSArray.class] && [(NSArray *)services count]==1 &&
               IsWatchUUID([(NSArray *)services firstObject]);
    Record(w.tick,exact?"ORIGINAL_SERVICE_FILTER":"OTHER_SERVICE_FILTER");
    NWScanRecord *r=[NWScanRecord new];
    r.tick=w.tick;
    objc_setAssociatedObject(central,&ScanKey,r,OBJC_ASSOCIATION_RETAIN);
    CBManagerState state=central.state;
    if (state==CBManagerStatePoweredOn) Record(w.tick,"BT_POWERED");
    else if (state==CBManagerStatePoweredOff || state==CBManagerStateUnauthorized ||
             state==CBManagerStateUnsupported) Record(w.tick,"BT_OFF_OR_DENIED");
    else Record(w.tick,"BT_PENDING");
    if (__atomic_load_n(&OutcomeReady,__ATOMIC_ACQUIRE)) Record(w.tick,"EP_OUTCOME_AVAILABLE");
    if (!__atomic_load_n(&ResultReady,__ATOMIC_ACQUIRE)) Record(w.tick,"EP_HOOK_MISSING");
    return r;
}
static void ObserveResult(id central,id peripheral,const char *event) {
    NWScanRecord *r=Tracked(central);
    if (!r || ![peripheral isKindOfClass:CBPeripheral.class]) return;
    if (!strcmp(event,"CENTRAL_RESULT") && !r.raw) { r.raw=YES; Record(r.tick,event); }
    if (!strcmp(event,"EP_RESULT") && !r.callback) { r.callback=YES; Record(r.tick,event); }
    if (!strcmp(event,"DAEMON_RESULT") && !r.daemonResult) { r.daemonResult=YES; Record(r.tick,event); }
}

// Reduced 1.1.4 target table. No process-wide action hook or method inventory.
// The selector string, encoding and implementing class are matched as a unit.
typedef enum {
    Screen, ScreenExit, Manual, CameraRequest, ManualRequest, DeviceArg, DeviceResult, RegistryList,
    Alert, Connection, Power, Scan, ScanFlag, Stop, ScanError, Packet, Discovery, Outcome, Marker
} Kind;
typedef struct {
    const char *cls,*sel,*encoding;
    Kind kind;
    const char *code;
} Target;
static const Target UITargets[]={
    {"COSScanWatchViewController","viewDidAppear:","v20@0:8B16",Screen,NULL},
    {"COSScanWatchViewController","viewDidDisappear:","v20@0:8B16",ScreenExit,NULL},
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
    {"EPCentralManagerManager","centralManager:didDiscoverPeripheral:advertisementData:RSSI:","v48@0:8@16@24@32@40",Discovery,"CENTRAL_RESULT"},
    {"NRPairingDaemon","centralManager:didDiscoverPeripheral:advertisementData:RSSI:","v48@0:8@16@24@32@40",Discovery,"DAEMON_RESULT"},
    {"CBCentralManager","handlePeripheralDiscovered:","v24@0:8@16",Packet,NULL},
    {"EPDiscovererManager","centralManager:didDiscoverPeripheral:advertisementData:RSSI:","v48@0:8@16@24@32@40",Discovery,"EP_RESULT"},
    {"EPDiscoverer","discovererBluetoothMayHaveFailed:","v24@0:8@16",Outcome,"EP_WARNING"},
    {"EPDiscovererManager","collectionPairingSuccess:","v24@0:8@16",Outcome,"EP_SUCCESS"},
    {"EPDiscovererManager","collectionPairingFailure:","v24@0:8@16",Outcome,"EP_FAILURE"},
    {"EPSagaTransactionExtensiblePairing","_beginDirectBluetoothPairingTransaction","v16@0:8",Marker,"EP_DIRECT_BEGIN"},
    {"EPSagaTransactionExtensiblePairing","_beginNetworkRelayBluetoothPairingTransaction","v16@0:8",Marker,"EP_RELAY_BEGIN"},
    {"EPSagaTransactionExtensiblePairing","pairingCompleted","v16@0:8",Marker,"EP_TRANSACTION_ENDED"},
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
    if (parent && method==class_getInstanceMethod(parent,sel) && t->kind!=Screen && t->kind!=ScreenExit) return;
    __block IMP original=NULL;
    IMP replacement=NULL;
    switch (t->kind) {
        case ScreenExit:
        case Screen:
            replacement=imp_implementationWithBlock(^(id obj,BOOL animated){
                ((void(*)(id,SEL,BOOL))original)(obj,sel,animated);
                NW_TRY(
                    if (Enabled() && t->kind==ScreenExit) {
                        NWWindow current=NWCurrent();
                        if (current.kind==NWPreview) NWCloseWindow(current.tick);
                    } else if (Enabled() && [(UIViewController *)obj viewIfLoaded].window) {
                        __atomic_store_n(&SawCamera,true,__ATOMIC_RELEASE);
                        NWWindow previous=NWCurrent();
                        if (previous.kind!=NWCameraRequest || previous.closed ||
                            !NWFresh(previous,NWTick(),NWWall(),NWRequestMS))
                            Begin("CAMERA_VISIBLE",NWPreview);
                        else Record(0,"CAMERA_VISIBLE");
                    }
                )
            }); break;
        case Manual:
            replacement=imp_implementationWithBlock(^(id obj){
                NW_TRY(__atomic_store_n(&SawCamera,false,__ATOMIC_RELEASE); Begin("MANUAL_BEGIN",NWManual);)
                ((void(*)(id,SEL))original)(obj,sel);
            }); break;
        case CameraRequest:
            replacement=imp_implementationWithBlock(^(id obj,id a,id b,id c,id d){
                uint64_t tick=0;
                NW_TRY(
                    BOOL visible=__atomic_load_n(&SawCamera,__ATOMIC_ACQUIRE);
                    tick=Begin("CAMERA_REQUEST",visible && a!=nil && b!=nil ? NWCameraRequest : NWManual);
                )
                ((void(*)(id,SEL,id,id,id,id))original)(obj,sel,a,b,c,d);
                NW_TRY(if (tick) Record(tick,"REQUEST_RETURNED");)
            }); break;
        case ManualRequest:
            replacement=imp_implementationWithBlock(^(id obj,id a,id b,id c){
                uint64_t tick=0;
                NW_TRY(tick=Begin("MANUAL_REQUEST",NWManual); Remember(a,tick);)
                ((void(*)(id,SEL,id,id,id))original)(obj,sel,a,b,c);
                NW_TRY(if (tick) Record(tick,"REQUEST_RETURNED");)
            }); break;
        case DeviceArg:
        case Alert:
        case Outcome:
        case ScanError:
        case Packet:
        case Power:
            replacement=imp_implementationWithBlock(^(id obj,id arg){
                NW_TRY(
                    if (Enabled()) {
                        if (t->kind==Power && [arg isKindOfClass:CBCentralManager.class]) {
                            uint64_t tick=NWCurrent().tick;
                            if (tick) objc_setAssociatedObject(arg,&OwnerKey,@(tick),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        } else if (t->kind==Packet) {
                            NWScanRecord *r=Tracked(obj);
                            if (r && arg && !r.packet) { r.packet=YES; Record(r.tick,"CB_PACKET"); }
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
                NW_TRY(r=ObserveScan(obj,services);)
                ((void(*)(id,SEL,id,id))original)(obj,sel,services,options);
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
                // A native route or completion permanently ends pre-pairing eligibility,
                // including when the shared attempt file has been cleared or expired.
                if (t->kind==Marker) __atomic_store_n(&FirstReadConsumed,true,__ATOMIC_RELEASE);
                NWScanRecord *r=nil;
                uint64_t tick=0;
                NW_TRY(
                    if (Enabled()) {
                        if (t->kind==Stop) r=Tracked(obj);
                        else if (!strcmp(t->code,"EP_TRANSACTION_ENDED")) {
                            NSNumber *owner=objc_getAssociatedObject(obj,&TransactionKey);
                            tick=owner.unsignedLongLongValue;
                            if (tick) NWCloseWindow(tick);
                            else Record(0,"UNSCOPED_TRANSACTION_END");
                        } else {
                            NWWindow active=NWCurrent();
                            if (!active.closed && active.kind!=NWPreview &&
                                NWFresh(active,NWTick(),NWWall(),NWRequestMS)) {
                                tick=active.tick;
                                objc_setAssociatedObject(obj,&TransactionKey,@(tick),OBJC_ASSOCIATION_RETAIN);
                                Record(tick,t->code);
                            }
                        }
                    }
                )
                ((void(*)(id,SEL))original)(obj,sel);
                NW_TRY(
                    if (r && !r.stopped && ![(CBCentralManager *)obj isScanning]) {
                        r.stopped=YES; Record(r.tick,"SCAN_STOPPED");
                    }
                    if (tick && t->kind==Marker && !strcmp(t->code,"EP_TRANSACTION_ENDED")) Record(tick,t->code);
                )
            }); break;
        case Discovery:
            replacement=imp_implementationWithBlock(^(id obj,id a,id b,id c,id d){
                NW_TRY(ObserveResult(a,b,t->code);)
                ((void(*)(id,SEL,id,id,id,id))original)(obj,sel,a,b,c,d);
            }); break;
    }
    if (!replacement) return;
    MSHookMessageEx(cls,sel,replacement,&original);
    if (!original) { Record(0,"HOOK_UNAVAILABLE"); return; }
    if (t->kind==Marker) {
        if (!strcmp(t->code,"EP_DIRECT_BEGIN")) DirectReady=true;
        if (!strcmp(t->code,"EP_RELAY_BEGIN")) RelayReady=true;
        if (!strcmp(t->code,"EP_TRANSACTION_ENDED")) EndReady=true;
    }
    if (t->kind==Discovery && !strcmp(t->code,"EP_RESULT")) __atomic_store_n(&ResultReady,true,__ATOMIC_RELEASE);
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
        PublishEngine();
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
            if (!was && Enabled()) Record(0,Bridge?"BRIDGE_LIVE":"DAEMON_REENABLED");
            if (!Enabled()) {
                __atomic_store_n(&SawCamera,false,__ATOMIC_RELEASE);
                __atomic_store_n(&SawFeature,false,__ATOMIC_RELAXED);
            }
        });
        Record(0,Bridge?"BRIDGE_LIVE":"DAEMON_LIVE");
        if (!Bridge) PrepareStartup();
        InstallFeatureTest();
        dispatch_async(dispatch_get_main_queue(),^{ Resolve(); });
        // A bounded second and third lookup for classes loaded after launch.
        for (NSNumber *delay in @[@1,@5]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),
                            dispatch_get_main_queue(),^{ Resolve(); });
        }
    }
}
