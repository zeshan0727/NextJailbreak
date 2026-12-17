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
#import <objc/message.h>
#import <stdbool.h>
#import <sys/sysctl.h>
#import <pthread.h>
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
// 1.1.9 discovery trace state. Only the daemon traces.
static bool TraceHold;
static NSMutableSet<NSString *> *TraceInstalled;
static NSObject *TraceLock;
static void Reload(void) {
    NWSettings s=NWGetSettings();
    __atomic_store_n(&Mode,(unsigned)(s.enabled | (s.experiment<<1) | (s.trace<<2) | (s.filter<<3)),__ATOMIC_RELEASE);
}
static BOOL Enabled(void) {
    return Supported && (__atomic_load_n(&Mode,__ATOMIC_ACQUIRE)&1);
}
static bool FilterSwitch(void) {
    return !Bridge && Supported && (__atomic_load_n(&Mode,__ATOMIC_ACQUIRE)&9u)==9u;
}

static void Append(const char *line,int count) {
    if (count<1) return;
    int fd=NWOpen(@"events.log",O_WRONLY|O_APPEND|O_CREAT);
    if (fd<0) return;
    // Both processes append. Retry briefly so a burst of lines is not silently dropped.
    bool locked=false;
    for (int tries=0;tries<20 && !locked;tries++) {
        if (flock(fd,LOCK_EX|LOCK_NB)==0) locked=true;
        else if (errno!=EWOULDBLOCK) break;
        else usleep(1000);
    }
    if (locked) {
        struct stat st;
        if (fstat(fd,&st)==0) {
            if (st.st_size+count<=512*1024 || ftruncate(fd,0)==0)
                (void)write(fd,line,(size_t)count);
        }
    }
    close(fd);
}
// Fixed event codes. Details, where present, are class or selector names, option keys,
// service UUIDs and error domains or codes. No device names, addresses, payloads or secrets.
static void Record(uint64_t attempt,const char *code) {
    if (Supported && !Enabled()) return;
    char line[196];
    int count=snprintf(line,sizeof(line),"%llu %llu %s %llu %s\n",
        (unsigned long long)NWWall(),(unsigned long long)NWTick(),
        Bridge?"Bridge":"nanoregistryd",(unsigned long long)attempt,code);
    if (count<1 || (size_t)count>=sizeof(line)) return;
    Append(line,count);
}
static void RecordDetail(uint64_t attempt,const char *code,const char *detail) {
    if (Supported && !Enabled()) return;
    char line[600];
    int count=snprintf(line,sizeof(line),"%llu %llu %s %llu %s %.440s\n",
        (unsigned long long)NWWall(),(unsigned long long)NWTick(),
        Bridge?"Bridge":"nanoregistryd",(unsigned long long)attempt,code,
        detail && *detail ? detail : "-");
    if (count<1 || (size_t)count>=sizeof(line)) return;
    Append(line,count);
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
    // A marker left by an interrupted trace pass or traced transaction holds the trace
    // off for this launch only. It is cleared after 15 stable seconds.
    struct stat marker;
    TraceHold=lstat(NWPath(@"trace.pending").fileSystemRepresentation,&marker)==0 || errno!=ENOENT;
    if (TraceHold) {
        Record(0,"TRACE_SAFETY_HOLD");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)NWRecoveryMS*NSEC_PER_MSEC),
                       dispatch_get_main_queue(),^{
            (void)unlink(NWPath(@"trace.pending").fileSystemRepresentation);
        });
    }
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

// 1.2.2: the iPhone's own NanoRegistry pairing versions, read through zero-argument
// integer getters whose names contain "ersion". Read-only.
static bool IntegerGetter(Method m) {
    if (!m || method_getNumberOfArguments(m)!=2) return false;
    char rt[8]={0};
    method_getReturnType(m,rt,sizeof(rt));
    return rt[1]==0 && strchr("qQlLiIsScCB",rt[0])!=NULL;
}
static void LogVersions(uint64_t tick,id target,Class lookup,const char *prefix) {
    unsigned count=0;
    Method *methods=class_copyMethodList(lookup,&count);
    for (unsigned i=0;methods && i<count && i<120;i++) {
        SEL sel=method_getName(methods[i]);
        const char *name=sel_getName(sel);
        if (!strstr(name,"ersion") || !IntegerGetter(methods[i]) || name[0]=='.' || name[0]=='_') continue;
        static const char *const verbs[]={"set","reset","increment","bump","update","clear","save","write","remove",NULL};
        bool mutating=false;
        for (const char *const *v=verbs;*v;v++) if (!strncmp(name,*v,strlen(*v))) mutating=true;
        if (mutating) continue;
        long long value=((long long(*)(id,SEL))objc_msgSend)(target,sel);
        char token[96],line[160];
        NWToken(name,token,sizeof(token));
        snprintf(line,sizeof(line),"%s%s=%lld",prefix,token,value);
        RecordDetail(tick,"PHONE_PAIRING_VERSION",line);
    }
    free(methods);
}
static void PhoneVersions(uint64_t tick) {
    Class cls=objc_lookUpClass("NRPairingCompatibilityVersionInfo");
    if (!cls) { Record(tick,"PHONE_VERSION_CLASS_MISSING"); return; }
    LogVersions(tick,cls,object_getClass(cls),"class.");
    SEL system=sel_registerName("systemVersions");
    if ([cls respondsToSelector:system]) {
        id info=((id(*)(id,SEL))objc_msgSend)(cls,system);
        if (info) LogVersions(tick,info,object_getClass(info),"system.");
        else Record(tick,"PHONE_VERSION_INFO_NIL");
    } else Record(tick,"PHONE_VERSION_INFO_MISSING");
}
// 1.2.1: describe the camera code handed to NanoRegistry and keep a fingerprint of its
// pairing name for this attempt. The name, key and option values are never written.
static void CameraArgs(uint64_t tick,id name,id key,id options) {
    char keys[160]={0};
    size_t used=0;
    unsigned shown=0;
    if ([options isKindOfClass:NSDictionary.class]) {
        for (id k in [(NSDictionary *)options allKeys]) {
            if (shown>=8 || ![k isKindOfClass:NSString.class]) continue;
            char one[48];
            NWToken([(NSString *)k UTF8String],one,sizeof(one));
            int n=snprintf(keys+used,sizeof(keys)-used,"%s%s",shown?",":"",one);
            if (n<0 || (size_t)n>=sizeof(keys)-used) break;
            used+=(size_t)n; shown++;
        }
    }
    const char *utf=[name isKindOfClass:NSString.class]?[(NSString *)name UTF8String]:NULL;
    const size_t len=utf?strlen(utf):0;
    char detail[260];
    snprintf(detail,sizeof(detail),"name_len=%zu key_len=%lu key_class=%s options=%s",len,
             [key isKindOfClass:NSData.class]?(unsigned long)[(NSData *)key length]:0UL,
             key?object_getClassName(key):"nil",shown?keys:"none");
    RecordDetail(tick,"CAMERA_ARGS",detail);
    // Short numeric or boolean option values only, such as the Watch's pairing version.
    if ([options isKindOfClass:NSDictionary.class]) {
        for (id k in [(NSDictionary *)options allKeys]) {
            id v=((NSDictionary *)options)[k];
            if (![k isKindOfClass:NSString.class] || ![v isKindOfClass:NSNumber.class]) continue;
            char one[48],line[96];
            NWToken([(NSString *)k UTF8String],one,sizeof(one));
            snprintf(line,sizeof(line),"%s=%lld",one,[(NSNumber *)v longLongValue]);
            RecordDetail(tick,"CAMERA_OPTION",line);
        }
    }
    PhoneVersions(tick);
    NWPairingName p={tick,len?NWHash(utf):0,(uint32_t)len};
    if (!len || !NWWrite(@"pairing.name",&p,sizeof(p))) Record(tick,"PAIRING_NAME_UNAVAILABLE");
}
static const char *WatchUUID="9AA4730F-B25C-4CC3-B821-C931559FC196";
static BOOL IsWatchUUID(id item) {
    return [item isKindOfClass:CBUUID.class] &&
        [[(CBUUID *)item UUIDString] isEqualToString:[NSString stringWithUTF8String:WatchUUID]];
}
static char OwnerKey,ScanKey;
@interface NWScanRecord : NSObject {
@public
    // Counts only. No addresses, names or advertisement payloads are kept.
    uint32_t total,apple,fe25,matched,fields,types[256];
    uint64_t firstAt,matchAt;
    // 1.2.1 Watch identification. Fingerprint only, never the name.
    uint32_t nameHash,nameLen,nameMatches,forwarded;
    BOOL hasName;
    NSMutableDictionary<NSString *,NSNumber *> *nearCount,*nearRSSI;
    NSString *nameShape;
    int nameRSSI;
    // 1.2.2 Watch candidate: the strongest connectable FE25 broadcaster.
    NSUUID *candidateID;
    int candidateRSSI;
    uint32_t candidateSeen;
    BOOL probed,candidateForwarded;
}
@property(atomic) BOOL relaxed;
@property(atomic) BOOL summarized;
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
// Report the native scan filter and option keys. Values and results are never logged.
static void ScanShape(uint64_t tick,id services,id options) {
    char list[200]={0};
    size_t used=0;
    unsigned shown=0;
    if ([services isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)services) {
            if (shown>=6) break;
            if (![item isKindOfClass:CBUUID.class]) continue;
            char one[48];
            NWToken([(CBUUID *)item UUIDString].UTF8String,one,sizeof(one));
            int n=snprintf(list+used,sizeof(list)-used,"%s%s",shown?",":"",one);
            if (n<0 || (size_t)n>=sizeof(list)-used) break;
            used+=(size_t)n; shown++;
        }
    }
    if (!shown) Record(tick,"SCAN_UNFILTERED");
    RecordDetail(tick,"SCAN_FILTER",shown?list:"none");
    char keys[200]={0};
    used=0; shown=0;
    if ([options isKindOfClass:NSDictionary.class]) {
        for (id key in [(NSDictionary *)options allKeys]) {
            if (shown>=8) break;
            if (![key isKindOfClass:NSString.class]) continue;
            char one[64];
            NWToken([(NSString *)key UTF8String],one,sizeof(one));
            int n=snprintf(keys+used,sizeof(keys)-used,"%s%s",shown?",":"",one);
            if (n<0 || (size_t)n>=sizeof(keys)-used) break;
            used+=(size_t)n; shown++;
        }
    }
    RecordDetail(tick,"SCAN_OPTIONS",shown?keys:"none");
}
static NWScanRecord *LastRelaxed;
static bool CentralHookReady;
static void FieldNames(unsigned fields,char *out,size_t cap) {
    snprintf(out,cap,"%s%s%s%s",fields&NWFieldServices?"services,":"",fields&NWFieldOverflow?"overflow,":"",
             fields&NWFieldSolicited?"solicited,":"",fields&NWFieldServiceData?"servicedata,":"");
    size_t n=strlen(out);
    if (n && out[n-1]==',') out[n-1]=0;
    if (!*out) snprintf(out,cap,"none");
}
static void NearSummary(NWScanRecord *r);
// Written once per widened scan, when it stops or the transaction ends.
static void AdvSummary(NWScanRecord *r) {
    if (!r || !r.relaxed) return;
    uint32_t total,apple,fe25,matched,fields,types[256];
    uint64_t firstAt,matchAt;
    @synchronized(r) {
        if (r.summarized) return;
        r.summarized=YES;
        total=r->total; apple=r->apple; fe25=r->fe25; matched=r->matched; fields=r->fields;
        firstAt=r->firstAt; matchAt=r->matchAt;
        memcpy(types,r->types,sizeof(types));
    }
    char names[64],detail[200];
    FieldNames(fields,names,sizeof(names));
    snprintf(detail,sizeof(detail),"total=%u apple=%u fe25=%u match=%u fields=%s",
             total,apple,fe25,matched,names);
    RecordDetail(r.tick,"ADV_SUMMARY",detail);
    if (firstAt>=r.tick && total) {
        char match[32]="none";
        if (matched && matchAt>=r.tick) snprintf(match,sizeof(match),"%llums",(unsigned long long)(matchAt-r.tick));
        snprintf(detail,sizeof(detail),"first=%llums match=%s",(unsigned long long)(firstAt-r.tick),match);
        RecordDetail(r.tick,"ADV_TIMING",detail);
    }
    // Apple manufacturer-data type byte histogram, the 16 most frequent types.
    char list[220]={0};
    size_t used=0;
    bool taken[256]={0};
    for (int k=0;k<16;k++) {
        int best=-1;
        for (int i=0;i<256;i++) if (!taken[i] && types[i] && (best<0 || types[i]>types[best])) best=i;
        if (best<0) break;
        taken[best]=true;
        int n=snprintf(list+used,sizeof(list)-used,"%s%02X:%u",used?",":"",best,types[best]);
        if (n<0 || (size_t)n>=sizeof(list)-used) break;
        used+=(size_t)n;
    }
    RecordDetail(r.tick,"ADV_APPLE_TYPES",used?list:"none");
    NearSummary(r);
}
// Structure of one advertisement: field names, UUIDs, lengths and Apple TLV types.
// No payload bytes, addresses or names.
static NSString *AdvShape(NSDictionary *d,bool nameMatch) {
    NSMutableString *s=[NSMutableString string];
    NSNumber *conn=d[CBAdvertisementDataIsConnectable];
    [s appendFormat:@"conn=%d",[conn isKindOfClass:NSNumber.class]?conn.intValue:-1];
    NSString *name=d[CBAdvertisementDataLocalNameKey];
    if ([name isKindOfClass:NSString.class])
        [s appendFormat:@" name=L%zu%@",strlen(name.UTF8String?:""),nameMatch?@"=pairing":@""];
    NSString *labels[3]={@"svc",@"ovf",@"sol"};
    NSArray *lists[3]={d[CBAdvertisementDataServiceUUIDsKey],d[CBAdvertisementDataOverflowServiceUUIDsKey],
                       d[CBAdvertisementDataSolicitedServiceUUIDsKey]};
    for (int i=0;i<3;i++) {
        if (![lists[i] isKindOfClass:NSArray.class] || ![lists[i] count]) continue;
        NSMutableArray *ids=[NSMutableArray array];
        for (id u in lists[i]) if ([u isKindOfClass:CBUUID.class] && ids.count<6) [ids addObject:[(CBUUID *)u UUIDString]];
        [s appendFormat:@" %@=%@",labels[i],[ids componentsJoinedByString:@","]];
    }
    NSDictionary *data=d[CBAdvertisementDataServiceDataKey];
    if ([data isKindOfClass:NSDictionary.class] && data.count) {
        NSMutableArray *parts=[NSMutableArray array];
        for (id k in data) {
            NSData *v=data[k];
            if (![k isKindOfClass:CBUUID.class] || parts.count>=4) continue;
            NSUInteger n=[v isKindOfClass:NSData.class]?v.length:0;
            [parts addObject:n?[NSString stringWithFormat:@"%@:L%lu:B%02X",[(CBUUID *)k UUIDString],(unsigned long)n,((const uint8_t *)v.bytes)[0]]:
                               [NSString stringWithFormat:@"%@:L0",[(CBUUID *)k UUIDString]]];
        }
        [s appendFormat:@" sd=%@",[parts componentsJoinedByString:@","]];
    }
    NSData *mfr=d[CBAdvertisementDataManufacturerDataKey];
    if ([mfr isKindOfClass:NSData.class] && mfr.length>=2) {
        const uint8_t *b=mfr.bytes;
        const unsigned company=b[0]|(b[1]<<8);
        if (company==0x004C) {
            // Apple data is a list of type, length, value entries. Types and lengths only.
            NSMutableString *tlv=[NSMutableString string];
            NSUInteger i=2;
            for (int k=0;k<6 && i+1<mfr.length;k++) {
                const unsigned type=b[i],len=b[i+1];
                [tlv appendFormat:@"%@T%02XL%u",tlv.length?@"+":@"",type,len];
                i+=2+len;
            }
            [s appendFormat:@" mfr=004C:%@ L%lu",tlv.length?tlv:@"-",(unsigned long)mfr.length];
        } else [s appendFormat:@" mfr=%04X:L%lu",company,(unsigned long)mfr.length];
    }
    NSNumber *tx=d[CBAdvertisementDataTxPowerLevelKey];
    if ([tx isKindOfClass:NSNumber.class]) [s appendFormat:@" tx=%d",tx.intValue];
    return s;
}
static bool NameMatches(NWScanRecord *r,NSDictionary *d) {
    if (!r->hasName || ![d isKindOfClass:NSDictionary.class]) return false;
    NSString *name=d[CBAdvertisementDataLocalNameKey];
    if (![name isKindOfClass:NSString.class]) return false;
    const char *utf=name.UTF8String;
    return utf && strlen(utf)==r->nameLen && NWHash(utf)==r->nameHash;
}
// Strong-signal broadcasts (the Watch held against the phone) and the name match.
static void NearSummary(NWScanRecord *r) {
    NSArray<NSString *> *shapes;
    NSDictionary<NSString *,NSNumber *> *counts,*levels;
    NSString *nameShape;
    uint32_t matches,forwarded;
    BOOL hasName;
    int nameRSSI;
    @synchronized(r) {
        counts=[r->nearCount copy]; levels=[r->nearRSSI copy];
        nameShape=r->nameShape; matches=r->nameMatches; forwarded=r->forwarded;
        hasName=r->hasName; nameRSSI=r->nameRSSI;
    }
    char detail[120];
    snprintf(detail,sizeof(detail),"fingerprint=%s matches=%u forwarded=%u",hasName?"yes":"no",matches,forwarded);
    RecordDetail(r.tick,"NAME_SUMMARY",detail);
    if (nameShape) RecordDetail(r.tick,"NAME_SHAPE",[NSString stringWithFormat:@"rssi=%d %@",nameRSSI,nameShape].UTF8String);
    shapes=[counts.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b){
        return [counts[b] compare:counts[a]];
    }];
    unsigned listed=0;
    for (NSString *shape in shapes) {
        if (listed++>=16) break;
        RecordDetail(r.tick,"NEAR_ADV",[NSString stringWithFormat:@"rssi=%@ n=%@ %@",levels[shape],counts[shape],shape].UTF8String);
    }
    if (!shapes.count) Record(r.tick,"NEAR_ADV_NONE");
}
// First three bytes of the FE25 service data (a header) for the Watch candidate only.
static void FE25Header(NSDictionary *d,char *out,size_t cap) {
    snprintf(out,cap,"none");
    NSDictionary *data=d[CBAdvertisementDataServiceDataKey];
    if (![data isKindOfClass:NSDictionary.class]) return;
    NSData *v=data[[CBUUID UUIDWithString:@"FE25"]];
    if (![v isKindOfClass:NSData.class] || !v.length) return;
    const uint8_t *b=v.bytes;
    if (v.length>=3) snprintf(out,cap,"%02X%02X%02X",b[0],b[1],b[2]);
    else if (v.length==2) snprintf(out,cap,"%02X%02X",b[0],b[1]);
    else snprintf(out,cap,"%02X",b[0]);
}
// 1.2.2 connection probe. A separate central in nanoregistryd connects to the Watch
// candidate and lists its GATT services and characteristics. No values are read.
@interface NWProbe : NSObject <CBCentralManagerDelegate,CBPeripheralDelegate>
@property(nonatomic,strong) CBCentralManager *central;
@property(nonatomic,strong) CBPeripheral *peripheral;
@property(nonatomic,strong) NSUUID *target;
@property(nonatomic) uint64_t tick;
@property(nonatomic) NSInteger pending;
@property(nonatomic) BOOL finished;
@property(nonatomic) BOOL relisting;
@property(nonatomic) BOOL listed;
@end
static NWProbe *ActiveProbe;
@implementation NWProbe
- (void)finish:(const char *)reason error:(NSError *)error {
    if (self.finished) return;
    self.finished=YES;
    char detail[160];
    if (error) {
        char domain[64];
        NWToken(error.domain.UTF8String,domain,sizeof(domain));
        snprintf(detail,sizeof(detail),"%s NSError:%s:%ld",reason,domain,(long)error.code);
    } else snprintf(detail,sizeof(detail),"%s",reason);
    RecordDetail(self.tick,"GATT_DONE",detail);
    if (self.peripheral && self.peripheral.state!=CBPeripheralStateDisconnected)
        [self.central cancelPeripheralConnection:self.peripheral];
    NWProbe *me=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        me.peripheral.delegate=nil;
        me.central.delegate=nil;
        if (ActiveProbe==me) ActiveProbe=nil;
    });
}
- (void)startWithTarget:(NSUUID *)target tick:(uint64_t)tick {
    self.target=target; self.tick=tick;
    Record(tick,"GATT_PROBE_START");
    self.central=[[CBCentralManager alloc] initWithDelegate:self queue:dispatch_get_main_queue()
                    options:@{CBCentralManagerOptionShowPowerAlertKey:@NO}];
    __weak NWProbe *weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)30*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        [weak finish:"timeout" error:nil];
    });
}
- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    if (self.finished || self.peripheral || central.state!=CBManagerStatePoweredOn) return;
    NSArray<CBPeripheral *> *list=[central retrievePeripheralsWithIdentifiers:@[self.target]];
    if (!list.count) { [self finish:"not_retrievable" error:nil]; return; }
    self.peripheral=list.firstObject;
    self.peripheral.delegate=self;
    Record(self.tick,"GATT_CONNECTING");
    [central connectPeripheral:self.peripheral options:nil];
}
- (void)centralManager:(CBCentralManager *)central didConnectPeripheral:(CBPeripheral *)peripheral {
    if (self.finished) return;
    Record(self.tick,"GATT_CONNECTED");
    [peripheral discoverServices:nil];
}
- (void)centralManager:(CBCentralManager *)central didFailToConnectPeripheral:(CBPeripheral *)peripheral error:(NSError *)error {
    [self finish:"connect_failed" error:error];
}
- (void)centralManager:(CBCentralManager *)central didDisconnectPeripheral:(CBPeripheral *)peripheral error:(NSError *)error {
    [self finish:"disconnected" error:error];
}
- (void)peripheral:(CBPeripheral *)peripheral didDiscoverServices:(NSError *)error {
    if (self.finished) return;
    if (error) { [self finish:"services_failed" error:error]; return; }
    NSArray<CBService *> *services=peripheral.services;
    char detail[120];
    if (self.relisting) {
        // Second listing after the connection has been open for 8 s.
        snprintf(detail,sizeof(detail),"count=%lu",(unsigned long)services.count);
        RecordDetail(self.tick,"GATT_SERVICES_AGAIN",detail);
        for (CBService *service in services) {
            char uuid[48];
            NWToken(service.UUID.UUIDString.UTF8String,uuid,sizeof(uuid));
            RecordDetail(self.tick,"GATT_SERVICE_AGAIN",uuid);
        }
        [self finish:"done" error:nil];
        return;
    }
    snprintf(detail,sizeof(detail),"count=%lu",(unsigned long)services.count);
    RecordDetail(self.tick,"GATT_SERVICES",detail);
    if (!services.count) { [self finish:"no_services" error:nil]; return; }
    self.pending=(NSInteger)services.count;
    for (CBService *service in services) {
        char uuid[48];
        NWToken(service.UUID.UUIDString.UTF8String,uuid,sizeof(uuid));
        snprintf(detail,sizeof(detail),"%s primary=%d",uuid,service.isPrimary);
        RecordDetail(self.tick,"GATT_SERVICE",detail);
        [peripheral discoverCharacteristics:nil forService:service];
    }
}
- (void)peripheral:(CBPeripheral *)peripheral didDiscoverCharacteristicsForService:(CBService *)service error:(NSError *)error {
    if (self.finished) return;
    char svc[48],detail[200];
    NWToken(service.UUID.UUIDString.UTF8String,svc,sizeof(svc));
    if (error) {
        char domain[64];
        NWToken(error.domain.UTF8String,domain,sizeof(domain));
        snprintf(detail,sizeof(detail),"service=%s NSError:%s:%ld",svc,domain,(long)error.code);
        RecordDetail(self.tick,"GATT_CHAR_FAILED",detail);
    } else {
        for (CBCharacteristic *c in service.characteristics) {
            char uuid[48];
            NWToken(c.UUID.UUIDString.UTF8String,uuid,sizeof(uuid));
            snprintf(detail,sizeof(detail),"service=%s char=%s props=0x%02lX",svc,uuid,(unsigned long)c.properties);
            RecordDetail(self.tick,"GATT_CHAR",detail);
        }
    }
    if (--self.pending<=0 && !self.listed) { self.listed=YES; [self afterListing:peripheral]; }
}
// Read only the model number and manufacturer strings (never the device name), watch
// for a Service Changed indication, then list the services once more.
- (void)afterListing:(CBPeripheral *)peripheral {
    for (CBService *service in peripheral.services) {
        for (CBCharacteristic *c in service.characteristics) {
            NSString *u=c.UUID.UUIDString;
            if (([u isEqualToString:@"2A24"] || [u isEqualToString:@"2A29"]) && (c.properties & CBCharacteristicPropertyRead))
                [peripheral readValueForCharacteristic:c];
            if ([u isEqualToString:@"2A05"] && (c.properties & CBCharacteristicPropertyIndicate))
                [peripheral setNotifyValue:YES forCharacteristic:c];
        }
    }
    __weak NWProbe *weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)8*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        NWProbe *me=weak;
        if (!me || me.finished || me.peripheral.state!=CBPeripheralStateConnected) return;
        me.relisting=YES;
        [me.peripheral discoverServices:nil];
    });
}
- (void)peripheral:(CBPeripheral *)peripheral didUpdateValueForCharacteristic:(CBCharacteristic *)c error:(NSError *)error {
    if (self.finished) return;
    NSString *u=c.UUID.UUIDString;
    char detail[120];
    if ([u isEqualToString:@"2A05"]) {
        snprintf(detail,sizeof(detail),"length=%lu",(unsigned long)c.value.length);
        RecordDetail(self.tick,"GATT_SERVICE_CHANGED",detail);
        return;
    }
    if (![u isEqualToString:@"2A24"] && ![u isEqualToString:@"2A29"]) return;
    if (error) {
        char domain[64];
        NWToken(error.domain.UTF8String,domain,sizeof(domain));
        snprintf(detail,sizeof(detail),"%s NSError:%s:%ld",[u isEqualToString:@"2A24"]?"model":"manufacturer",domain,(long)error.code);
        RecordDetail(self.tick,"GATT_INFO_FAILED",detail);
        return;
    }
    NSString *text=[[NSString alloc] initWithData:c.value?:[NSData data] encoding:NSUTF8StringEncoding];
    char value[40];
    NWToken(text.length<=32?text.UTF8String:"too_long",value,sizeof(value));
    snprintf(detail,sizeof(detail),"%s=%s",[u isEqualToString:@"2A24"]?"model":"manufacturer",value);
    RecordDetail(self.tick,"GATT_INFO",detail);
}
- (void)peripheral:(CBPeripheral *)peripheral didUpdateNotificationStateForCharacteristic:(CBCharacteristic *)c error:(NSError *)error {
    if (self.finished) return;
    char detail[120];
    snprintf(detail,sizeof(detail),"service_changed_notify=%d error=%ld",c.isNotifying,(long)error.code);
    RecordDetail(self.tick,"GATT_NOTIFY",detail);
}
- (void)peripheral:(CBPeripheral *)peripheral didModifyServices:(NSArray<CBService *> *)invalidated {
    if (self.finished) return;
    char detail[60];
    snprintf(detail,sizeof(detail),"invalidated=%lu",(unsigned long)invalidated.count);
    RecordDetail(self.tick,"GATT_SERVICES_MODIFIED",detail);
}
@end
static void StartProbe(NSUUID *target,uint64_t tick) {
    dispatch_async(dispatch_get_main_queue(),^{
        if (ActiveProbe && !ActiveProbe.finished) return;
        // The probe stays inside the open camera request.
        NWWindow w=NWCurrent();
        if (w.tick!=tick || w.closed) { Record(tick,"GATT_PROBE_SKIPPED"); return; }
        ActiveProbe=[NWProbe new];
        [ActiveProbe startWithTarget:target tick:tick];
    });
}
static unsigned WatchFields(id adv) {
    if (![adv isKindOfClass:NSDictionary.class]) return 0;
    NSDictionary *d=adv;
    unsigned fields=0;
    NSArray *lists[3]={d[CBAdvertisementDataServiceUUIDsKey],d[CBAdvertisementDataOverflowServiceUUIDsKey],
                       d[CBAdvertisementDataSolicitedServiceUUIDsKey]};
    const unsigned bits[3]={NWFieldServices,NWFieldOverflow,NWFieldSolicited};
    for (int i=0;i<3;i++) {
        if (![lists[i] isKindOfClass:NSArray.class]) continue;
        for (id item in lists[i]) if (IsWatchUUID(item)) { fields|=bits[i]; break; }
    }
    NSDictionary *data=d[CBAdvertisementDataServiceDataKey];
    if ([data isKindOfClass:NSDictionary.class])
        for (id key in data) if (IsWatchUUID(key)) { fields|=NWFieldServiceData; break; }
    return fields;
}
static bool HasFE25(NSDictionary *d) {
    CBUUID *fe25=[CBUUID UUIDWithString:@"FE25"];
    NSArray *list=d[CBAdvertisementDataServiceUUIDsKey];
    if ([list isKindOfClass:NSArray.class] && [list containsObject:fe25]) return true;
    NSDictionary *data=d[CBAdvertisementDataServiceDataKey];
    return [data isKindOfClass:NSDictionary.class] && data[fe25]!=nil;
}
// The widened scan delivers every nearby advertisement. EP receives those that carry
// the Watch pairing service, as the native filter would, and (1.2.1) the genuine
// broadcast whose local name matches the pairing name from the camera code.
// Returns NO when the result must not be delivered.
static BOOL ObserveAdvert(id central,id peripheral,id adv,id rssi,const char *event) {
    NWScanRecord *r=Tracked(central);
    if (!r || !r.relaxed) return YES;
    const unsigned fields=WatchFields(adv);
    const bool byName=NameMatches(r,adv);
    // Count once, at the central's own delegate.
    if (!strcmp(event,"CENTRAL_RESULT") && [adv isKindOfClass:NSDictionary.class]) {
        NSDictionary *d=adv;
        NSData *mfr=d[CBAdvertisementDataManufacturerDataKey];
        const bool fe25=HasFE25(d);
        const int level=[rssi isKindOfClass:NSNumber.class]?[(NSNumber *)rssi intValue]:127;
        const bool near=level<0 && level>=-50;
        NSString *shape=(near || byName)?AdvShape(d,byName):nil;
        bool first=false,firstMatch=false,firstName=false,firstForward=false,selected=false;
        NSNumber *connectable=d[CBAdvertisementDataIsConnectable];
        NSUUID *ident=[peripheral isKindOfClass:CBPeripheral.class]?[(CBPeripheral *)peripheral identifier]:nil;
        const bool candidate=ident && fe25 && level<0 && level>=-45 &&
                             [connectable isKindOfClass:NSNumber.class] && connectable.boolValue;
        @synchronized(r) {
            first=!r->total;
            r->total++;
            if (!r->firstAt) r->firstAt=NWTick();
            if ([mfr isKindOfClass:NSData.class] && mfr.length>=3) {
                const uint8_t *b=mfr.bytes;
                if (b[0]==0x4C && b[1]==0x00) { r->apple++; r->types[b[2]]++; }
            }
            if (fe25) r->fe25++;
            if (fields) {
                firstMatch=!r->matched;
                r->matched++;
                r->fields|=fields;
                if (!r->matchAt) r->matchAt=NWTick();
            }
            if (byName) {
                firstName=!r->nameMatches;
                r->nameMatches++;
                if (!r->nameShape || level>r->nameRSSI) { r->nameShape=shape; r->nameRSSI=level; }
                if (!fields) { firstForward=!r->forwarded; r->forwarded++; }
            }
            if (candidate) {
                if ([ident isEqual:r->candidateID]) {
                    r->candidateSeen++;
                    if (level>r->candidateRSSI) r->candidateRSSI=level;
                } else if (!r->candidateID || (!r->probed && level>r->candidateRSSI+6)) {
                    r->candidateID=ident; r->candidateRSSI=level; r->candidateSeen=1;
                }
                if (r->candidateSeen>=20 && !r->probed && [ident isEqual:r->candidateID]) {
                    r->probed=YES; selected=true;
                }
            }
            if (near && shape) {
                if (!r->nearCount) { r->nearCount=[NSMutableDictionary new]; r->nearRSSI=[NSMutableDictionary new]; }
                NSNumber *count=r->nearCount[shape];
                if (count || r->nearCount.count<48) {
                    r->nearCount[shape]=@(count.unsignedIntValue+1);
                    NSNumber *best=r->nearRSSI[shape];
                    if (!best || level>best.intValue) r->nearRSSI[shape]=@(level);
                }
            }
        }
        if (first) Record(r.tick,"ADV_FIRST");
        if (firstMatch) {
            char names[64];
            FieldNames(fields,names,sizeof(names));
            RecordDetail(r.tick,"WATCH_ADV_MATCH",names);
        }
        if (firstName) RecordDetail(r.tick,"NAME_MATCH",[NSString stringWithFormat:@"rssi=%d %@",level,shape].UTF8String);
        if (firstForward) Record(r.tick,"FORWARD_BY_NAME");
        if (selected) {
            char header[16];
            FE25Header(d,header,sizeof(header));
            RecordDetail(r.tick,"CANDIDATE_SELECTED",[NSString stringWithFormat:@"rssi=%d fe25_header=%s %@",
                         level,header,AdvShape(d,false)].UTF8String);
            StartProbe(ident,r.tick);
        }
    }
    // The selected candidate is the genuine Watch peripheral. EP may receive it too.
    bool forwardCandidate=false,firstCandidate=false;
    if ([peripheral isKindOfClass:CBPeripheral.class]) {
        @synchronized(r) {
            if (r->probed && [[(CBPeripheral *)peripheral identifier] isEqual:r->candidateID]) {
                forwardCandidate=true;
                if (!r->candidateForwarded && !strcmp(event,"CENTRAL_RESULT")) { r->candidateForwarded=YES; firstCandidate=true; }
            }
        }
    }
    if (firstCandidate) Record(r.tick,"FORWARD_CANDIDATE");
    return fields!=0 || byName || forwardCandidate;
}
// Passive observation. Every original service and scan option is forwarded, except
// in the 1.2.0 scan filter test, which widens only the camera pairing scan.
static NWScanRecord *ObserveScan(CBCentralManager *central,id services,id options) {
    if (!Enabled() || Bridge) return nil;
    NWScanRecord *old=objc_getAssociatedObject(central,&ScanKey);
    if (old && old.relaxed) AdvSummary(old);
    objc_setAssociatedObject(central,&ScanKey,nil,OBJC_ASSOCIATION_RETAIN);
    NWWindow w=NWCurrent();
    if (!w.tick || w.closed || w.kind==NWPreview ||
        !NWFresh(w,NWTick(),NWWall(),NWRequestMS)) return nil;
    if (!NativeOwner(central)) { Record(w.tick,"OWNER_UNCONFIRMED"); return nil; }
    BOOL exact=[services isKindOfClass:NSArray.class] && [(NSArray *)services count]==1 &&
               IsWatchUUID([(NSArray *)services firstObject]);
    Record(w.tick,exact?"ORIGINAL_SERVICE_FILTER":"OTHER_SERVICE_FILTER");
    ScanShape(w.tick,services,options);
    NWScanRecord *r=[NWScanRecord new];
    r.tick=w.tick;
    if (FilterSwitch()) {
        const bool owner=IsClass(central.delegate,"EPCentralManagerManager") &&
                         __atomic_load_n(&CentralHookReady,__ATOMIC_ACQUIRE);
        NWRelaxChoice choice=NWRelaxScan(true,true,TraceHold,w,NWTick(),NWWall(),exact,owner);
        static const char *const reasons[]={"applied","off","safety_hold","not_camera_request",
                                            "different_filter","owner_unconfirmed"};
        if (choice==NWRelaxApply) {
            r.relaxed=YES;
            LastRelaxed=r;
            Record(w.tick,"SCAN_FILTER_RELAXED");
            NWPairingName p={0};
            if (NWRead(@"pairing.name",&p,sizeof(p)) && p.tick==w.tick && p.length) {
                r->nameHash=p.hash; r->nameLen=p.length; r->hasName=YES;
                Record(w.tick,"PAIRING_NAME_READY");
            } else Record(w.tick,"PAIRING_NAME_MISSING");
        } else RecordDetail(w.tick,"SCAN_FILTER_NATIVE",reasons[choice]);
    }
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
    Alert, Connection, Power, Scan, ScanFlag, Stop, ScanError, Packet, Discovery, Outcome, Marker,
    Create, Note, DeviceSeen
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
    {"NRPairedDeviceRegistry","getActivePairedDevice","@16@0:8",RegistryList,NULL}
    // NRDevice.isConnected does not exist on iOS 16.0. Removed in 1.2.0.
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
    {"CBCentralManager","scanForPeripheralsWithServices:options:","v32@0:8@16@24",Scan,NULL},
    // 1.1.9: delegate registration, connection attempts and the daemon's own state callback.
    {"CBCentralManager","initWithDelegate:queue:options:","@40@0:8@16@24@32",Create,"CB_CENTRAL_CREATED"},
    {"CBCentralManager","connectPeripheral:options:","v32@0:8@16@24",Note,"CB_CONNECT"},
    {"NRPairingDaemon","centralManagerDidUpdateState:","v24@0:8@16",Power,NULL},
    // 1.2.3: how EP's device collection describes what it found.
    {"EPDiscovererManager","collection:deviceDidAppear:","v32@0:8@16@24",DeviceSeen,"EP_DEVICE_APPEARED"},
    {"EPDiscovererManager","collection:deviceDidBecomeDisplayable:","v32@0:8@16@24",DeviceSeen,"EP_DEVICE_DISPLAYABLE"}
};

// ---------------------------------------------------------------------------------
// 1.1.9 native discovery trace (daemon only).
// Each eligible method gets a forwarding stub that records the first call per pairing
// attempt and counts later calls. Arguments and return values pass through untouched.
// Methods already covered by the fixed table above are not wrapped twice.
#define NW_TRACE_MAX 96
typedef struct {
    char *name;
    IMP original;
    uint64_t attempt;
    uint32_t count,total;
} TraceSlot;
static TraceSlot TraceSlots[NW_TRACE_MAX];
static unsigned TraceUsed,TraceGeneration,InventoryLines;
static uint64_t AttemptStamp,AttemptValue,TraceGuardTag;
static bool TraceOn(void) {
    return !Bridge && Supported && !TraceHold && (__atomic_load_n(&Mode,__ATOMIC_ACQUIRE)&5u)==5u;
}
// The open request window, re-read at most every 200 ms so hot methods stay cheap.
// Cleanup after the transaction end belongs to the same attempt for a short grace period.
static uint64_t GraceTag,GraceUntil;
static uint64_t AttemptTag(void) {
    const uint64_t now=NWTick();
    const uint64_t stamp=__atomic_load_n(&AttemptStamp,__ATOMIC_ACQUIRE);
    if (stamp && now>=stamp && now-stamp<200) return __atomic_load_n(&AttemptValue,__ATOMIC_ACQUIRE);
    NWWindow w=NWCurrent();
    uint64_t tag=(w.tick && !w.closed && w.kind!=NWPreview && NWFresh(w,now,NWWall(),NWRequestMS))?w.tick:0;
    const uint64_t grace=__atomic_load_n(&GraceTag,__ATOMIC_ACQUIRE);
    if (!tag && grace && w.tick==grace && now<__atomic_load_n(&GraceUntil,__ATOMIC_ACQUIRE)) tag=grace;
    __atomic_store_n(&AttemptValue,tag,__ATOMIC_RELEASE);
    __atomic_store_n(&AttemptStamp,now?now:1,__ATOMIC_RELEASE);
    return tag;
}
// The marker exists while trace hooks are being installed or a traced transaction is
// running. If the daemon dies in that interval the next launch skips the trace.
static void TraceGuardArm(unsigned ms) {
    const unsigned gen=__atomic_add_fetch(&TraceGeneration,1,__ATOMIC_ACQ_REL);
    int fd=NWOpen(@"trace.pending",O_CREAT|O_WRONLY);
    if (fd>=0) close(fd);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)ms*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (__atomic_load_n(&TraceGeneration,__ATOMIC_ACQUIRE)==gen)
            (void)unlink(NWPath(@"trace.pending").fileSystemRepresentation);
    });
}
static void TraceCall(TraceSlot *slot) {
    if (!TraceOn()) return;
    __atomic_fetch_add(&slot->total,1,__ATOMIC_RELAXED);
    const uint64_t tag=AttemptTag();
    if (!tag) return;
    if (__atomic_exchange_n(&slot->attempt,tag,__ATOMIC_ACQ_REL)!=tag) {
        __atomic_store_n(&slot->count,1,__ATOMIC_RELAXED);
        RecordDetail(tag,"TRACE_FIRST",slot->name);
        if (__atomic_exchange_n(&TraceGuardTag,tag,__ATOMIC_ACQ_REL)!=tag) TraceGuardArm(100000);
    } else {
        __atomic_fetch_add(&slot->count,1,__ATOMIC_RELAXED);
    }
}
static void TraceSummary(uint64_t tag) {
    if (!TraceOn() || !tag) return;
    const unsigned used=__atomic_load_n(&TraceUsed,__ATOMIC_ACQUIRE);
    unsigned fired=0,idle=0,listed=0;
    char detail[256];
    for (unsigned i=0;i<used;i++) {
        TraceSlot *slot=&TraceSlots[i];
        uint32_t count=__atomic_load_n(&slot->attempt,__ATOMIC_ACQUIRE)==tag ?
                       __atomic_load_n(&slot->count,__ATOMIC_RELAXED) : 0;
        if (!count) { idle++; continue; }
        if (++fired<=64) {
            snprintf(detail,sizeof(detail),"%s %u",slot->name,(unsigned)count);
            RecordDetail(tag,"TRACE_COUNT",detail);
        }
    }
    snprintf(detail,sizeof(detail),"fired=%u idle=%u hooked=%u",fired,idle,used);
    RecordDetail(tag,"TRACE_SUMMARY",detail);
    // Installed but never executed during this attempt.
    for (unsigned i=0;i<used && listed<NW_TRACE_MAX;i++) {
        TraceSlot *slot=&TraceSlots[i];
        if (__atomic_load_n(&slot->attempt,__ATOMIC_ACQUIRE)==tag &&
            __atomic_load_n(&slot->count,__ATOMIC_RELAXED)) continue;
        RecordDetail(tag,"TRACE_IDLE",slot->name);
        listed++;
    }
}
static bool StaticCovered(const char *cls,const char *sel) {
    for (size_t i=0;i<sizeof(DaemonTargets)/sizeof(Target);i++)
        if (!strcmp(DaemonTargets[i].cls,cls) && !strcmp(DaemonTargets[i].sel,sel)) return true;
    return false;
}
// Names and encodings only, once per class per daemon launch, bounded.
static void TraceInventory(Class cls) {
    const char *cname=class_getName(cls);
    NSString *key=[NSString stringWithFormat:@"inv:%s",cname];
    if ([TraceInstalled containsObject:key]) return;
    [TraceInstalled addObject:key];
    unsigned count=0;
    Method *methods=class_copyMethodList(cls,&count);
    char cls_[96],name[160],enc[64],detail[300];
    NWToken(cname,cls_,sizeof(cls_));
    snprintf(detail,sizeof(detail),"%s methods=%u",cls_,count);
    RecordDetail(0,"INV_CLASS",detail);
    if (!methods) return;
    for (unsigned i=0;i<count && i<80 && InventoryLines<260;i++,InventoryLines++) {
        NWToken(sel_getName(method_getName(methods[i])),name,sizeof(name));
        NWToken(method_getTypeEncoding(methods[i]),enc,sizeof(enc));
        snprintf(detail,sizeof(detail),"%s.%s %s",cls_,name,enc);
        RecordDetail(0,"INV",detail);
    }
    free(methods);
}
static unsigned TraceInstallClass(Class cls,unsigned limit) {
    const char *cname=class_getName(cls);
    unsigned count=0,added=0;
    Method *methods=class_copyMethodList(cls,&count);
    if (!methods) return 0;
    for (unsigned i=0;i<count && added<limit && TraceUsed<NW_TRACE_MAX;i++) {
        SEL sel=method_getName(methods[i]);
        const char *sname=sel_getName(sel);
        unsigned args=0;
        if (!NWTraceSelector(sname) || StaticCovered(cname,sname) ||
            !NWTraceSignature(method_getTypeEncoding(methods[i]),&args)) continue;
        NSString *key=[NSString stringWithFormat:@"trace:%s.%s",cname,sname];
        if ([TraceInstalled containsObject:key]) continue;
        [TraceInstalled addObject:key];
        const unsigned index=TraceUsed;
        TraceSlot *slot=&TraceSlots[index];
        char cls_[96],sel_[160],full[260];
        NWToken(cname,cls_,sizeof(cls_));
        NWToken(sname,sel_,sizeof(sel_));
        snprintf(full,sizeof(full),"%s.%s",cls_,sel_);
        slot->name=strdup(full);
        if (!slot->name) continue;
        const SEL selector=sel;
        IMP replacement=imp_implementationWithBlock(^uintptr_t(uintptr_t receiver,uintptr_t a,uintptr_t b,
                                                               uintptr_t c,uintptr_t d,uintptr_t e,uintptr_t f){
            TraceCall(slot);
            IMP original=__atomic_load_n(&slot->original,__ATOMIC_ACQUIRE);
            // Covers the brief interval in which the hook is live but the old IMP is not yet stored.
            for (int wait=0;!original && wait<50;wait++) {
                usleep(100);
                original=__atomic_load_n(&slot->original,__ATOMIC_ACQUIRE);
            }
            if (!original) return 0;
            return ((uintptr_t(*)(uintptr_t,SEL,uintptr_t,uintptr_t,uintptr_t,uintptr_t,uintptr_t,uintptr_t))
                    original)(receiver,selector,a,b,c,d,e,f);
        });
        if (!replacement) { free(slot->name); slot->name=NULL; continue; }
        IMP previous=NULL;
        MSHookMessageEx(cls,sel,replacement,&previous);
        if (!previous) {
            Record(0,"TRACE_HOOK_FAILED");
            free(slot->name); slot->name=NULL;
            continue;
        }
        __atomic_store_n(&slot->original,previous,__ATOMIC_RELEASE);
        __atomic_store_n(&TraceUsed,index+1,__ATOMIC_RELEASE);
        added++;
    }
    free(methods);
    return added;
}
static unsigned TraceResolve(void) {
    if (!TraceOn() || !TraceLock) return 0;
    unsigned found=0;
    @synchronized(TraceLock) {
        static const char *const fixed[]={"EPDiscoverer","EPDiscovererManager",
                                          "EPCentralManagerManager","EPSagaTransactionExtensiblePairing"};
        Class classes[16];
        for (size_t i=0;i<sizeof(fixed)/sizeof(*fixed);i++) {
            Class c=objc_lookUpClass(fixed[i]);
            if (c) classes[found++]=c;
        }
        // Discovery-related EP classes from the same image, found by name only.
        const char *image=found?class_getImageName(classes[0]):NULL;
        if (image) {
            unsigned total=0;
            const char **names=objc_copyClassNamesForImage(image,&total);
            for (unsigned i=0;names && i<total && found<16;i++) {
                if (!NWTraceClass(names[i])) continue;
                Class c=objc_lookUpClass(names[i]);
                bool seen=false;
                for (unsigned j=0;j<found;j++) if (classes[j]==c) seen=true;
                if (c && !seen) classes[found++]=c;
            }
            free(names);
        }
        if (!found) return 0;
        TraceGuardArm(15000);
        unsigned added=0;
        for (unsigned i=0;i<found;i++) {
            TraceInventory(classes[i]);
            added+=TraceInstallClass(classes[i],40);
        }
        if (added) {
            char detail[80];
            snprintf(detail,sizeof(detail),"classes=%u added=%u hooked=%u",found,added,
                     __atomic_load_n(&TraceUsed,__ATOMIC_ACQUIRE));
            RecordDetail(0,"TRACE_ARMED",detail);
        }
    }
    return found;
}
static void FailureToken(id arg,char *out,size_t cap) {
    if ([arg isKindOfClass:NSError.class]) {
        NSError *error=arg;
        char domain[80];
        NWToken(error.domain.UTF8String,domain,sizeof(domain));
        snprintf(out,cap,"NSError:%s:%ld",domain,(long)error.code);
    } else {
        NWToken(arg?object_getClassName(arg):"nil",out,cap);
    }
}
static void NoteCentral(id delegate) {
    static unsigned notes;
    if (__atomic_fetch_add(&notes,1,__ATOMIC_RELAXED)>=12) return;
    char name[96];
    NWToken(delegate?object_getClassName(delegate):"nil",name,sizeof(name));
    RecordDetail(NWCurrent().tick,"CB_CENTRAL_CREATED",name);
}
typedef enum { HookOK, HookNoClass, HookNoMethod, HookABI, HookInherited, HookFailed } HookResult;
static const char *HookResultName(unsigned r) {
    static const char *const names[]={"ok","class_missing","selector_missing","signature_mismatch",
                                      "inherited_only","hook_failed"};
    return r<6?names[r]:"unknown";
}
// ---------------------------------------------------------------------------------
// 1.2.3: describe an EP device object by its declared properties. Numbers and flags are
// logged as values; strings and data only as lengths; collections as counts.
static void DescribeDevice(uint64_t tick,id device) {
    if (!device) { Record(tick,"EP_DEVICE_NIL"); return; }
    char cls[96];
    NWToken(object_getClassName(device),cls,sizeof(cls));
    RecordDetail(tick,"EP_DEVICE_CLASS",cls);
    unsigned logged=0;
    for (Class c=object_getClass(device);c && c!=NSObject.class && logged<48;c=class_getSuperclass(c)) {
        unsigned count=0;
        objc_property_t *props=class_copyPropertyList(c,&count);
        for (unsigned i=0;props && i<count && logged<48;i++) {
            const char *pname=property_getName(props[i]);
            const char *attrs=property_getAttributes(props[i]);
            if (!pname || !attrs || attrs[0]!='T') continue;
            char *getter=property_copyAttributeValue(props[i],"G");
            SEL sel=sel_registerName(getter?getter:pname);
            free(getter);
            if (![device respondsToSelector:sel]) continue;
            char value[96]={0};
            const char type=attrs[1];
            @try {
                switch (type) {
                    case 'B': snprintf(value,sizeof(value),"%d",((BOOL(*)(id,SEL))objc_msgSend)(device,sel)); break;
                    case 'c': snprintf(value,sizeof(value),"%d",((char(*)(id,SEL))objc_msgSend)(device,sel)); break;
                    case 'C': snprintf(value,sizeof(value),"%u",((unsigned char(*)(id,SEL))objc_msgSend)(device,sel)); break;
                    case 's': snprintf(value,sizeof(value),"%d",((short(*)(id,SEL))objc_msgSend)(device,sel)); break;
                    case 'S': snprintf(value,sizeof(value),"%u",((unsigned short(*)(id,SEL))objc_msgSend)(device,sel)); break;
                    case 'i': snprintf(value,sizeof(value),"%d",((int(*)(id,SEL))objc_msgSend)(device,sel)); break;
                    case 'I': snprintf(value,sizeof(value),"%u",((unsigned(*)(id,SEL))objc_msgSend)(device,sel)); break;
                    case 'l': case 'q': snprintf(value,sizeof(value),"%lld",((long long(*)(id,SEL))objc_msgSend)(device,sel)); break;
                    case 'L': case 'Q': snprintf(value,sizeof(value),"%llu",((unsigned long long(*)(id,SEL))objc_msgSend)(device,sel)); break;
                    case '@': {
                        id v=((id(*)(id,SEL))objc_msgSend)(device,sel);
                        if (!v) snprintf(value,sizeof(value),"nil");
                        else if ([v isKindOfClass:NSString.class]) snprintf(value,sizeof(value),"string(len=%lu)",(unsigned long)[(NSString *)v length]);
                        else if ([v isKindOfClass:NSData.class]) snprintf(value,sizeof(value),"data(len=%lu)",(unsigned long)[(NSData *)v length]);
                        else if ([v isKindOfClass:NSNumber.class]) snprintf(value,sizeof(value),"number(%lld)",[(NSNumber *)v longLongValue]);
                        else if ([v isKindOfClass:NSUUID.class]) snprintf(value,sizeof(value),"uuid");
                        else if ([v respondsToSelector:@selector(count)] && ([v isKindOfClass:NSArray.class] ||
                                 [v isKindOfClass:NSSet.class] || [v isKindOfClass:NSDictionary.class]))
                            snprintf(value,sizeof(value),"%s(count=%lu)",object_getClassName(v),(unsigned long)[v count]);
                        else NWToken(object_getClassName(v),value,sizeof(value));
                        break;
                    }
                    default: continue;
                }
            } @catch (__unused NSException *ex) { snprintf(value,sizeof(value),"exception"); }
            char name[80],line[220];
            NWToken(pname,name,sizeof(name));
            snprintf(line,sizeof(line),"%s=%s",name,value);
            RecordDetail(tick,"EP_DEVICE_PROP",line);
            logged++;
        }
        free(props);
    }
}
// Guard only our code. Original calls and their exceptions stay outside.
#define NW_TRY(...) @try { __VA_ARGS__ } @catch (__unused NSException *ex) { Record(0,"OBSERVER_ERROR"); }
static NSMutableDictionary<NSString *,NSNumber *> *HookResults;
static HookResult HookTarget(const Target *t) {
    NSString *key=[NSString stringWithFormat:@"%s.%s",t->cls,t->sel];
    if ([Installed containsObject:key]) {
        NSNumber *known=HookResults[key];
        return known?(HookResult)known.unsignedIntValue:HookOK;
    }
    Class cls=objc_lookUpClass(t->cls);
    if (!cls) return HookNoClass;
    SEL sel=sel_registerName(t->sel);
    Method method=class_getInstanceMethod(cls,sel);
    if (!method) return HookNoMethod;
    const char *encoding=method_getTypeEncoding(method);
    [Installed addObject:key];
    if (!encoding || strcmp(encoding,t->encoding)) {
        char found[64],detail[260];
        NWToken(encoding?encoding:"none",found,sizeof(found));
        snprintf(detail,sizeof(detail),"%s.%s found=%s",t->cls,t->sel,found);
        RecordDetail(0,"ABI_SKIP",detail);
        HookResults[key]=@(HookABI);
        return HookABI;
    }
    // Only the known UIKit lifecycle method may be inherited. Hook the narrow
    // controller subclass even then, never UIViewController itself.
    Class parent=class_getSuperclass(cls);
    if (parent && method==class_getInstanceMethod(parent,sel) && t->kind!=Screen && t->kind!=ScreenExit) {
        HookResults[key]=@(HookInherited);
        return HookInherited;
    }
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
                    if (tick) CameraArgs(tick,a,b,c);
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
                            // The native central's own reading. Recorded before the original runs.
                            if (!Bridge) {
                                CBManagerState state=((CBCentralManager *)arg).state;
                                char detail[48];
                                snprintf(detail,sizeof(detail),"state=%ld owner=%s",(long)state,
                                         IsClass(obj,"NRPairingDaemon")?"NRPairingDaemon":
                                         IsClass(obj,"EPDiscovererManager")?"EPDiscovererManager":"EPCentralManagerManager");
                                RecordDetail(tick,state==CBManagerStatePoweredOn?"BT_STATE_POWERED":
                                    (state==CBManagerStatePoweredOff || state==CBManagerStateUnauthorized ||
                                     state==CBManagerStateUnsupported)?"BT_STATE_OFF_OR_DENIED":"BT_STATE_PENDING",detail);
                            }
                        } else if (t->kind==Packet) {
                            NWScanRecord *r=Tracked(obj);
                            // On a widened scan any nearby device reaches this layer.
                            if (r && arg && !r.packet) { r.packet=YES; Record(r.tick,r.relaxed?"CB_PACKET_UNFILTERED":"CB_PACKET"); }
                        } else if (t->kind==ScanError) {
                            NWScanRecord *r=Tracked(obj);
                            if (r && arg) {
                                char detail[128];
                                FailureToken(arg,detail,sizeof(detail));
                                RecordDetail(r.tick,"SCAN_REJECTED",detail);
                            }
                        } else if (t->kind==DeviceArg) {
                            if (arg) Remember(arg,NWCurrent().tick);
                            else Record(NWCurrent().tick,"SCANNED_DEVICE_NIL");
                        } else if (t->kind==Alert || (t->kind==Outcome && arg)) {
                            uint64_t tick=NWCurrent().tick;
                            if (t->kind==Outcome && tick) {
                                char detail[128];
                                FailureToken(arg,detail,sizeof(detail));
                                RecordDetail(tick,t->code,detail);
                            } else if (t->kind==Alert) Record(tick,t->code);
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
                NW_TRY(r=ObserveScan(obj,services,options);)
                const BOOL widen=r && r.relaxed;
                // A crash during the widened scan holds the test off on the next launch.
                NW_TRY(if (widen) TraceGuardArm(100000);)
                ((void(*)(id,SEL,id,id))original)(obj,sel,widen?nil:services,options);
                NW_TRY(ReportActive(obj,r);)
            }); break;
        case ScanFlag:
            replacement=imp_implementationWithBlock(^(id obj,BOOL scanning){
                ((void(*)(id,SEL,BOOL))original)(obj,sel,scanning);
                NW_TRY(
                    NWScanRecord *r=Tracked(obj);
                    if (r && scanning) ReportActive(obj,r);
                    if (r && !scanning && ![(CBCentralManager *)obj isScanning]) {
                        r.stopped=YES; Record(r.tick,"SCAN_STOPPED"); AdvSummary(r);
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
                            if (tick) {
                                NWScanRecord *last=LastRelaxed;
                                if (last && last.tick==tick) AdvSummary(last);
                                __atomic_store_n(&GraceUntil,NWTick()+3000,__ATOMIC_RELEASE);
                                __atomic_store_n(&GraceTag,tick,__ATOMIC_RELEASE);
                                __atomic_store_n(&AttemptStamp,0,__ATOMIC_RELEASE);
                                NWCloseWindow(tick);
                                if (TraceOn()) {
                                    TraceGuardArm(6000);
                                    // Cleanup calls after the end are still counted for 3 s.
                                    const uint64_t ended=tick;
                                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)3200*NSEC_PER_MSEC),
                                                   dispatch_get_main_queue(),^{ TraceSummary(ended); });
                                }
                            } else Record(0,"UNSCOPED_TRANSACTION_END");
                        } else {
                            NWWindow active=NWCurrent();
                            if (!active.closed && active.kind!=NWPreview &&
                                NWFresh(active,NWTick(),NWWall(),NWRequestMS)) {
                                tick=active.tick;
                                objc_setAssociatedObject(obj,&TransactionKey,@(tick),OBJC_ASSOCIATION_RETAIN);
                                Record(tick,t->code);
                                // Classes that load with the saga are wrapped before it starts work.
                                TraceResolve();
                            }
                        }
                    }
                )
                ((void(*)(id,SEL))original)(obj,sel);
                NW_TRY(
                    if (r && !r.stopped && ![(CBCentralManager *)obj isScanning]) {
                        r.stopped=YES; Record(r.tick,"SCAN_STOPPED"); AdvSummary(r);
                    }
                    if (tick && t->kind==Marker && !strcmp(t->code,"EP_TRANSACTION_ENDED")) Record(tick,t->code);
                )
            }); break;
        case Create:
            // Raw forwarding keeps the +1 result of an init method out of ARC.
            replacement=imp_implementationWithBlock(^uintptr_t(uintptr_t obj,uintptr_t delegate,uintptr_t queue,uintptr_t options){
                uintptr_t result=((uintptr_t(*)(uintptr_t,SEL,uintptr_t,uintptr_t,uintptr_t))original)(obj,sel,delegate,queue,options);
                NW_TRY(if (Enabled() && !Bridge && result) NoteCentral((__bridge id)(void *)delegate);)
                return result;
            }); break;
        case Note: {
            __block uint64_t noted=0;
            replacement=imp_implementationWithBlock(^(id obj,id a,id b){
                NW_TRY(
                    if (Enabled() && !Bridge) {
                        uint64_t tick=NWCurrent().tick;
                        if (tick && tick!=noted && ![[(CBCentralManager *)obj delegate] isKindOfClass:NWProbe.class]) {
                            noted=tick; Record(tick,t->code);
                        }
                    }
                )
                ((void(*)(id,SEL,id,id))original)(obj,sel,a,b);
            }); break;
        }
        case DeviceSeen: {
            __block uint64_t described=0;
            replacement=imp_implementationWithBlock(^(id obj,id collection,id device){
                ((void(*)(id,SEL,id,id))original)(obj,sel,collection,device);
                NW_TRY(
                    if (Enabled() && !Bridge) {
                        NWWindow w=NWCurrent();
                        if (w.tick && !w.closed && w.kind==NWCameraRequest) {
                            Record(w.tick,t->code);
                            // One full description per attempt, at the first appearance.
                            if (described!=w.tick && !strcmp(t->code,"EP_DEVICE_APPEARED")) {
                                described=w.tick;
                                DescribeDevice(w.tick,device);
                            }
                        }
                    }
                )
            }); break;
        }
        case Discovery:
            replacement=imp_implementationWithBlock(^(id obj,id a,id b,id c,id d){
                BOOL deliver=YES;
                NW_TRY(
                    deliver=ObserveAdvert(a,b,c,d,t->code);
                    if (deliver) ObserveResult(a,b,t->code);
                )
                if (!deliver) return;
                ((void(*)(id,SEL,id,id,id,id))original)(obj,sel,a,b,c,d);
            }); break;
    }
    if (!replacement) { HookResults[key]=@(HookFailed); return HookFailed; }
    MSHookMessageEx(cls,sel,replacement,&original);
    if (!original) { Record(0,"HOOK_UNAVAILABLE"); HookResults[key]=@(HookFailed); return HookFailed; }
    if (t->kind==Marker) {
        if (!strcmp(t->code,"EP_DIRECT_BEGIN")) DirectReady=true;
        if (!strcmp(t->code,"EP_RELAY_BEGIN")) RelayReady=true;
        if (!strcmp(t->code,"EP_TRANSACTION_ENDED")) EndReady=true;
    }
    if (t->kind==Discovery && !strcmp(t->code,"EP_RESULT")) __atomic_store_n(&ResultReady,true,__ATOMIC_RELEASE);
    if (t->kind==Discovery && !strcmp(t->code,"CENTRAL_RESULT")) __atomic_store_n(&CentralHookReady,true,__ATOMIC_RELEASE);
    if (t->kind==Outcome && !strcmp(t->code,"EP_SUCCESS")) __atomic_store_n(&OutcomeReady,true,__ATOMIC_RELEASE);
    if (t->kind==Connection) __atomic_store_n(&ConnectionReady,true,__ATOMIC_RELEASE);
    if (t->kind==Screen) Record(0,"CAMERA_OBSERVER");
    if (t->kind==CameraRequest) Record(0,"REQUEST_OBSERVER");
    if (t->kind==Scan) Record(0,"SCAN_OBSERVER");
    HookResults[key]=@(HookOK);
    return HookOK;
}
// Selector availability is checked before every hook. After the third lookup the
// process records which fixed targets could not be installed, and why.
static unsigned ResolvePass;
static void ReportHooks(const Target *targets,size_t n,const HookResult *results) {
    unsigned ok=0;
    for (size_t i=0;i<n;i++) {
        if (results[i]==HookOK) { ok++; continue; }
        char sel[160],detail[300];
        NWToken(targets[i].sel,sel,sizeof(sel));
        snprintf(detail,sizeof(detail),"%s.%s %s",targets[i].cls,sel,HookResultName(results[i]));
        RecordDetail(0,"HOOK_PROBLEM",detail);
    }
    char detail[48];
    snprintf(detail,sizeof(detail),"ok=%u of=%u",ok,(unsigned)n);
    RecordDetail(0,"HOOKS_SUMMARY",detail);
}
static void Resolve(void) {
    @autoreleasepool {
        const Target *targets=Bridge?UITargets:DaemonTargets;
        size_t n=Bridge?sizeof(UITargets)/sizeof(Target):sizeof(DaemonTargets)/sizeof(Target);
        HookResult results[32];
        for (size_t i=0;i<n && i<32;i++) results[i]=HookTarget(&targets[i]);
        PublishEngine();
        unsigned traced=TraceResolve();
        if (++ResolvePass==3) {
            ReportHooks(targets,n<32?n:32,results);
            if (TraceOn() && !traced) Record(0,"TRACE_NO_CLASSES");
        }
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
        HookResults=[NSMutableDictionary new];
        TraceInstalled=[NSMutableSet new];
        TraceLock=[NSObject new];
        MatchLock=[NSObject new];
        Reload();
        int token=0;
        notify_register_dispatch(NW_NOTIFY,&token,dispatch_get_main_queue(),^(int unused){
            BOOL was=Enabled();
            Reload();
            if (!was && Enabled()) Record(0,Bridge?"BRIDGE_LIVE":"DAEMON_REENABLED");
            if (TraceOn()) TraceResolve();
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
