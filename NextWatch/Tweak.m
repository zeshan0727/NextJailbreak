#import <Foundation/Foundation.h>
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
static BOOL Relevant(NSString *name) {
    NSString *s=name.lowercaseString;
    return [s hasPrefix:@"nr"] || [s hasPrefix:@"nps"] || [s hasPrefix:@"bp"] ||
    [s containsString:@"nanoregistry"] || [s containsString:@"watchpair"] ||
    [s containsString:@"companionpair"] || [s containsString:@"pairing"];
}
static BOOL VoidReturn(Method m) {
    char *t=method_copyReturnType(m);
    BOOL ok=t && strcmp(t,"v")==0; free(t); return ok;
}
static BOOL ObjectArg(Method m) {
    char *t=method_copyArgumentType(m,2);
    BOOL ok=t && t[0]=='@' && t[1]!='?'; free(t); return ok;
}
static void Hook(Class cls, Method m, NSString *key) {
    SEL sel=method_getName(m);
    NSString *name=NSStringFromSelector(sel);
    static NSSet *zero,*one;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        zero=[NSSet setWithArray:@[@"startPairing",@"stopPairing",@"cancelPairing",@"beginPairing",@"pairingDidFinish",@"pairingDidComplete",@"pairingDidFail",@"pairingDidCancel"]];
        one=[NSSet setWithArray:@[@"pairingDidFailWithError:",@"pairingFailedWithError:",@"pairingDidCompleteWithError:",@"pairingDidFinishWithError:"]];
    });
    if(!VoidReturn(m))return;
    unsigned count=method_getNumberOfArguments(m);
    if(count==2 && [zero containsObject:name]) {
        __block void (*original)(id,SEL)=NULL;
        IMP replacement=imp_implementationWithBlock(^(id obj){
            Record([@"EVENT enter " stringByAppendingString:key]);
            if(original)original(obj,sel);
            Record([@"EVENT return " stringByAppendingString:key]);
        });
        MSHookMessageEx(cls,sel,replacement,(IMP *)&original);
        Record([@"HOOK " stringByAppendingString:key]);
    } else if(count==3 && [one containsObject:name] && ObjectArg(m)) {
        __block void (*original)(id,SEL,id)=NULL;
        IMP replacement=imp_implementationWithBlock(^(id obj,id value){
            // Only NSError domain/code, never userInfo, pairing keys, or device identifiers.
            if([value isKindOfClass:NSError.class]) {
                NSError *e=value;
                Record([NSString stringWithFormat:@"EVENT %@ error-domain=%@ code=%ld",key,e.domain,(long)e.code]);
            } else Record([@"EVENT " stringByAppendingString:key]);
            if(original)original(obj,sel,value);
        });
        MSHookMessageEx(cls,sel,replacement,(IMP *)&original);
        Record([@"HOOK " stringByAppendingString:key]);
    }
}
static void Scan(void) {
    @autoreleasepool {
        unsigned count=0,classes=0,methods=0;
        Class *list=objc_copyClassList(&count);
        for(unsigned i=0;i<count;i++){
            Class cls=list[i];
            NSString *cn=NSStringFromClass(cls);
            if(!Relevant(cn))continue;
            classes++;
            unsigned n=0; Method *ms=class_copyMethodList(cls,&n);
            for(unsigned j=0;j<n;j++){
                Method m=ms[j]; NSString *sel=NSStringFromSelector(method_getName(m));
                NSString *s=sel.lowercaseString;
                if(!([s containsString:@"pair"]||[s containsString:@"compatib"]||[s containsString:@"version"]||[s containsString:@"register"]||[s containsString:@"connect"]))continue;
                NSString *key=[NSString stringWithFormat:@"%@.%@",cn,sel];
                if([Seen containsObject:key])continue;
                [Seen addObject:key];
                if(methods<300)Record([NSString stringWithFormat:@"METHOD %@ signature=%s",key,method_getTypeEncoding(m)]);
                methods++;
                Hook(cls,m,key);
            }
            free(ms);
        }
        free(list);
        Record([NSString stringWithFormat:@"INVENTORY classes=%u new-methods=%u (first 300 logged per scan)",classes,methods]);
    }
}
__attribute__((constructor)) static void Start(void) {
    @autoreleasepool {
        Process=NSProcessInfo.processInfo.processName;
        NSSet *allowed=[NSSet setWithArray:@[@"nanoregistryd",@"companionappd",@"Bridge",@"watchpairingd",@"nanoprefsyncd",@"SpringBoard"]];
        if(![allowed containsObject:Process])return;
        Channel=os_log_create("com.nextsolution.nextwatch","pairing");
        Directory=jbroot(@"/var/mobile/Library/Logs/NextWatch");
        NSError *directoryError=nil;
        if(![NSFileManager.defaultManager createDirectoryAtPath:Directory withIntermediateDirectories:YES attributes:nil error:&directoryError])
            os_log_error(Channel,"directory setup failed %{public}@ %ld",directoryError.domain,(long)directoryError.code);
        Seen=[NSMutableSet new];
        Inventory=dispatch_queue_create("com.nextsolution.nextwatch.inventory",DISPATCH_QUEUE_SERIAL);
        Record([NSString stringWithFormat:@"LOADED NextWatch 1.0.1 euid=%u OS=%@",geteuid(),NSProcessInfo.processInfo.operatingSystemVersionString]);
        if([Process isEqualToString:@"SpringBoard"])return; // heartbeat only
        for(NSNumber *seconds in @[@1,@8,@25]){
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds.doubleValue*NSEC_PER_SEC)),Inventory,^{Scan();});
        }
    }
}
