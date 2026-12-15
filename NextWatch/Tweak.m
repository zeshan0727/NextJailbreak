#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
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
static NSString *Directory;
static NSString *Process;
static NSMutableSet<NSString *> *Seen;
static dispatch_queue_t Inventory;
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
};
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
    }
    if(replacement){MSHookMessageEx(cls,sel,replacement,&original);Record([@"HOOK " stringByAppendingString:key]);}
}
static void Scan(void){
    @autoreleasepool {
        for(unsigned i=0;i<sizeof(Targets)/sizeof(Targets[0]);i++)HookTarget(&Targets[i]);
        Record([NSString stringWithFormat:@"TARGET SCAN tracked keys=%lu (includes UI inventory; targets=%lu)",(unsigned long)Seen.count,(unsigned long)(sizeof(Targets)/sizeof(Targets[0]))]);
    }
}

static void (*OriginalAppear)(UIViewController *,SEL,BOOL);
static BOOL (*OriginalAction)(UIApplication *,SEL,SEL,id,id,UIEvent *);
static void WatchAppear(UIViewController *vc, SEL cmd, BOOL animated) {
    OriginalAppear(vc,cmd,animated);
    NSString *name=NSStringFromClass(vc.class);
    if([name hasPrefix:@"COS"] || [name containsString:@"Pairing"] || [name containsString:@"Watch"])
        Record([@"SCREEN " stringByAppendingString:name]);
}
static BOOL WatchAction(UIApplication *app,SEL cmd,SEL action,id target,id sender,UIEvent *event) {
    NSString *name=target?NSStringFromClass([target class]):@"(responder chain)";
    NSString *selector=action?NSStringFromSelector(action):@"(null)";
    if([name hasPrefix:@"COS"] || [selector.lowercaseString containsString:@"pair"] || [selector.lowercaseString containsString:@"setup"])
        Record([NSString stringWithFormat:@"ACTION %@.%@",name,selector]);
    return OriginalAction(app,cmd,action,target,sender,event);
}
static void InstallUI(void) {
    MSHookMessageEx(UIViewController.class,@selector(viewDidAppear:),(IMP)WatchAppear,(IMP *)&OriginalAppear);
    MSHookMessageEx(UIApplication.class,@selector(sendAction:to:from:forEvent:),(IMP)WatchAction,(IMP *)&OriginalAction);
    Record(@"UI TRACE installed (class and action names only)");
}
static void InventoryCOS(void) {
    unsigned count=0, written=0;
    Class *classes=objc_copyClassList(&count);
    for(unsigned i=0;i<count && written<180;i++){
        Class cls=classes[i]; NSString *cn=NSStringFromClass(cls);
        if(![cn hasPrefix:@"COS"] || !([cn.lowercaseString containsString:@"pair"] || [cn.lowercaseString containsString:@"setup"] || [cn.lowercaseString containsString:@"discover"]))continue;
        unsigned n=0; Method *methods=class_copyMethodList(cls,&n);
        for(unsigned j=0;j<n && written<180;j++){
            NSString *sn=NSStringFromSelector(method_getName(methods[j]));
            NSString *lower=sn.lowercaseString;
            if(!([lower containsString:@"pair"]||[lower containsString:@"scan"]||[lower containsString:@"discover"]||[lower containsString:@"setup"]||[lower containsString:@"error"]||[lower containsString:@"fail"]))continue;
            NSString *key=[NSString stringWithFormat:@"%@.%@",cn,sn];
            if([Seen containsObject:key])continue;
            [Seen addObject:key];
            Record([NSString stringWithFormat:@"UI METHOD %@ signature=%s",key,method_getTypeEncoding(methods[j])]);written++;
        }
        free(methods);
    }
    free(classes);
    Record([NSString stringWithFormat:@"UI inventory new methods=%u",written]);
}

__attribute__((constructor)) static void Start(void) {
    @autoreleasepool {
        Process=NSProcessInfo.processInfo.processName;
        NSSet *allowed=[NSSet setWithArray:@[@"nanoregistryd",@"companionappd",@"Bridge",@"watchpairingd",@"nanoprefsyncd",@"SpringBoard"]];
        if(![allowed containsObject:Process])return;
        Channel=os_log_create("com.nextsolution.nextwatch","pairing");
        Directory=jbroot(@"/var/mobile/Library/Logs/NextWatchTest4");
        NSError *directoryError=nil;
        if(![NSFileManager.defaultManager createDirectoryAtPath:Directory withIntermediateDirectories:YES attributes:nil error:&directoryError])
            os_log_error(Channel,"directory setup failed %{public}@ %ld",directoryError.domain,(long)directoryError.code);
        Seen=[NSMutableSet new];
        Inventory=dispatch_queue_create("com.nextsolution.nextwatch.inventory",DISPATCH_QUEUE_SERIAL);
        Record([NSString stringWithFormat:@"LOADED NextWatch 1.0.3 euid=%u OS=%@",geteuid(),NSProcessInfo.processInfo.operatingSystemVersionString]);
        if(![Process isEqualToString:@"Bridge"])return; // other processes heartbeat only
        Scan();
        dispatch_async(dispatch_get_main_queue(),^{InstallUI();});
        for(NSNumber *seconds in @[@0.05,@0.2,@0.5,@1,@2,@3,@5,@10,@20,@40,@60]){
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds.doubleValue*NSEC_PER_SEC)),Inventory,^{Scan(); if(seconds.doubleValue==5 || seconds.doubleValue==20) InventoryCOS();});
        }
    }
}
