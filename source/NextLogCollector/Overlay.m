#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>
#if __has_feature(ptrauth_calls)
#import <ptrauth.h>
#endif
#import <dlfcn.h>
#import <sys/time.h>
#import <math.h>
#import <os/log.h>
#import "Shared.h"

#import <spawn.h>
#import <mach-o/dyld.h>
#import <mach/mach.h>
#import <sys/wait.h>
#import <fcntl.h>
#import <unistd.h>
#import <signal.h>
#import <errno.h>
extern char **environ;
static BOOL NLCLocked(void) {
    Class c=NSClassFromString(@"SBLockScreenManager");
    SEL shared=NSSelectorFromString(@"sharedInstance"), locked=NSSelectorFromString(@"isUILocked");
    if(![c respondsToSelector:shared]) return NO;
    id m=((id(*)(id,SEL))objc_msgSend)(c,shared);
    return [m respondsToSelector:locked] && ((BOOL(*)(id,SEL))objc_msgSend)(m,locked);
}
@interface NLCWindow : UIWindow
@end
@implementation NLCWindow
- (BOOL)_isSystemWindow { return YES; }
- (BOOL)_canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeKeyWindow { return NO; }
@end
@interface NLCOverlay : NSObject
@property(nonatomic,strong) NLCWindow *window;
@property(nonatomic,strong) UILabel *heading;
@property(nonatomic,strong) UILabel *handle;
@property(nonatomic,strong) UITextView *console;
@property(nonatomic,strong) UIButton *collapse;
@property(nonatomic,strong) NSFileHandle *file;
@property(nonatomic,copy) NSString *lastCommand;
@property(nonatomic,copy) NSString *session;
@property(nonatomic,copy) NSString *status;
@property(nonatomic,strong) NSDictionary *target;
@property(nonatomic,strong) NSMutableArray<NSString *> *pending;
@property(nonatomic,strong) NSMutableArray<NSString *> *tail;
@property(nonatomic) NSUInteger dropped;
@property(nonatomic) NSUInteger lines;
@property(nonatomic) NSUInteger attributed;
@property(nonatomic) NSUInteger extensionEntries;
@property(nonatomic) NSTimeInterval lastPreview;
@property(nonatomic) NSUInteger references;
@property(nonatomic) NSUInteger context;
@property(nonatomic) NSUInteger errors;
@property(nonatomic) NSUInteger markers;
@property(nonatomic) NSUInteger runtimeSamples;
@property(nonatomic) NSUInteger runtimeChanges;
@property(nonatomic) NSUInteger runtimeStates;
@property(nonatomic) NSUInteger runtimeObserved;
@property(nonatomic) NSUInteger runtimeMissing;
@property(nonatomic) NSUInteger runtimeLimited;
@property(nonatomic) NSUInteger runtimeNextID;
@property(nonatomic) NSTimeInterval lastRuntime;
@property(nonatomic,strong) NSMapTable<UIView *,NSNumber *> *runtimeIDs;
@property(nonatomic,strong) NSMutableDictionary<NSNumber *,NSString *> *runtimePrevious;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *runtimeClassMatches;
@property(nonatomic) NSTimeInterval lastSnapshot;
@property(nonatomic,copy) NSString *workerStats;
@property(nonatomic) NSUInteger bytes;
@property(nonatomic) NSTimeInterval started;
@property(nonatomic) NSTimeInterval lastHeartbeat;
@property(nonatomic) pid_t worker;
@property(nonatomic) int readFD;
@property(nonatomic,strong) NSMutableData *pipeBuffer;
@property(nonatomic) BOOL workerReady;
@property(nonatomic,copy) NSString *workerError;
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL minimized;
@property(nonatomic) CGFloat expandedHeight;
@property(nonatomic) int token;
@end
@implementation NLCOverlay
- (void)boot {
    if(!NLCPrepare()) return;
    self.lastCommand=NLCRead(@"command.plist")[@"id"];
    self.status=@"Ready • select a target";
    self.tail=[NSMutableArray array]; self.token=-1; self.readFD=-1;
    __weak typeof(self) weak=self; int token=0;
    if(notify_register_dispatch(NLCNotify,&token,dispatch_get_main_queue(),^(__unused int t){ [weak command]; })==NOTIFY_STATUS_OK) self.token=token;
    [self publish];
    [NSTimer scheduledTimerWithTimeInterval:0.35 target:self selector:@selector(tick) userInfo:nil repeats:YES];
}
- (void)publish {
    self.lastHeartbeat=NSDate.date.timeIntervalSince1970;
    NLCWrite(@{@"heartbeat":@(self.lastHeartbeat),@"status":self.status?:@"Ready",@"active":@(self.active),@"lines":@(self.lines),@"session":self.session?:@""},@"state.plist");
}
- (void)command {
    NSDictionary *c=NLCRead(@"command.plist"); NSString *i=c[@"id"];
    if(![i isKindOfClass:NSString.class] || [i isEqual:self.lastCommand])return;
    self.lastCommand=i;
    if(fabs(NSDate.date.timeIntervalSince1970-[c[@"time"] doubleValue])>20)return;
    if([c[@"action"] isEqual:@"stop"]) { [self finish:@"Stopped from app"]; return; }
    if(![c[@"action"] isEqual:@"start"])return;
    NSDictionary *t=c[@"target"];
    if(![t isKindOfClass:NSDictionary.class])return;
    for(NSString *k in @[@"name",@"kind",@"image",@"path"]) if(![t[k] isKindOfClass:NSString.class] || ![t[k] length])return;
    if(![@[@"app",@"tweak"] containsObject:t[@"kind"]])return;
    [self begin:t];
}
- (void)begin:(NSDictionary *)t {
    if(self.active) [self finish:@"Replaced by new session"];
    self.target=[t copy]; self.lines=0; self.bytes=0; self.dropped=0; self.attributed=0; self.extensionEntries=0; self.lastPreview=0; self.references=0; self.context=0; self.errors=0; self.workerStats=nil; self.markers=0; self.lastSnapshot=0; self.minimized=NO; self.expandedHeight=260;
    self.started=NSDate.date.timeIntervalSince1970;
    self.session=NSUUID.UUID.UUIDString;
    self.pending=[NSMutableArray array]; [self.tail removeAllObjects];
    self.runtimeSamples=0;self.runtimeChanges=0;self.runtimeStates=0;self.runtimeObserved=0;self.runtimeMissing=0;self.runtimeLimited=0;self.runtimeNextID=0;self.lastRuntime=0;
    self.runtimeIDs=[NSMapTable weakToStrongObjectsMapTable];self.runtimePrevious=[NSMutableDictionary dictionary];self.runtimeClassMatches=[NSMutableDictionary dictionary];
    NSString *name=[[t[@"name"] componentsSeparatedByCharactersInSet:[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"] invertedSet]] componentsJoinedByString:@"_"];
    if(name.length>65) name=[name substringToIndex:65];
    NSDateFormatter *date=[NSDateFormatter new]; date.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; date.dateFormat=@"yyyyMMdd-HHmmss";
    NSString *f=[NSString stringWithFormat:@"%@-%@-%@.log",name,[date stringFromDate:NSDate.date],[self.session substringToIndex:8]];
    NSString *path=[NLCPath(@"Saved") stringByAppendingPathComponent:f];
    if(![NSFileManager.defaultManager createFileAtPath:path contents:nil attributes:@{NSFilePosixPermissions:@0600}]){ self.status=@"Cannot create log file"; [self publish]; return; }
    self.file=[NSFileHandle fileHandleForWritingAtPath:path];
    if(!self.file){ self.status=@"Cannot open log file"; [self publish]; return; }
    self.active=YES; self.status=@"Starting log stream…";
    [self write:[NSString stringWithFormat:@"Next Log Collector 0.2.0\nTarget: %@ (%@)\nStarted: %@\nSelected-target unified logs; private data not requested.\n",t[@"name"],t[@"kind"],NSDate.date]];
    [self write:[NSString stringWithFormat:@"Host context: %@; mode: %@ (context is not proof of tweak attribution)\n\n",t[@"host"]?:@"off",t[@"captureMode"]?:@"direct"]];
    if([t[@"kind"] isEqual:@"tweak"]){
        NSArray *parts=[t[@"components"] isKindOfClass:NSArray.class]?t[@"components"]:@[];
        NSMutableArray *names=[NSMutableArray array]; for(NSDictionary *p in parts)if([p[@"image"] isKindOfClass:NSString.class])[names addObject:p[@"image"]];
        [self write:[NSString stringWithFormat:@"Package: %@ %@\nComponents: %@\n\n",t[@"id"]?:@"",t[@"version"]?:@"",names.count?[names componentsJoinedByString:@", "]:t[@"image"]]];
    }
    [self write:[NSString stringWithFormat:@"Executable: %@\nTarget identifier: %@\nDevice OS: %@\n",t[@"image"],t[@"id"]?:@"unknown",UIDevice.currentDevice.systemVersion]];
    if([t[@"extensions"] isKindOfClass:NSArray.class]){
        for(NSDictionary *ext in t[@"extensions"])if([ext[@"image"] isKindOfClass:NSString.class])[self write:[NSString stringWithFormat:@"Extension executable: %@\n",ext[@"image"]]];
    }
    [self write:@"\n"];
    [self showWindow]; [self publish];
    if([@[@"advanced",@"automatic",@"runtime"] containsObject:t[@"captureMode"]?:@""])[self snapshot:@"Session start"];
    if([t[@"captureMode"] isEqual:@"runtime"]){
        [self write:[NSString stringWithFormat:@"[runtime] Read-only SpringBoard UI sampling; scope=%@. No view text, accessibility labels, screenshots, inputs or remote-process memory. Observations are not proof of cause.\n",t[@"runtimeScope"]?:@"owned"]];
        [self sampleRuntime:@"Session start" force:YES];
    }
    self.workerReady=NO; self.workerError=nil; self.pipeBuffer=[NSMutableData data];
    int fds[2];
    if(pipe(fds)!=0){[self failWorker:@"Could not create worker pipe"];return;}
    fcntl(fds[0],F_SETFL,O_NONBLOCK);
    fcntl(fds[0],F_SETFD,FD_CLOEXEC);
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions,fds[1],STDOUT_FILENO);
    posix_spawn_file_actions_addclose(&actions,fds[0]);
    posix_spawn_file_actions_addclose(&actions,fds[1]);
    NSString *exe=jbroot(@"/usr/bin/NextLogWorker");
    NSString *host=[t[@"host"] isKindOfClass:NSString.class]?t[@"host"]:@"";
    NSData *cfgData=[NSJSONSerialization dataWithJSONObject:t options:0 error:nil];
    NSString *cfg=[[NSString alloc] initWithData:cfgData encoding:NSUTF8StringEncoding]?:@"{}";
    if(cfg.length>50000)cfg=@"{}";
    char *args[]={(char *)exe.fileSystemRepresentation,(char *)[t[@"kind"] UTF8String],(char *)[t[@"path"] UTF8String],(char *)[t[@"image"] UTF8String],(char *)host.UTF8String,(char *)cfg.UTF8String,NULL};
    pid_t child=0;
    int rc=posix_spawn(&child,exe.fileSystemRepresentation,&actions,NULL,args,environ);
    posix_spawn_file_actions_destroy(&actions);
    close(fds[1]);
    if(rc){close(fds[0]);[self failWorker:[NSString stringWithFormat:@"Worker launch failed: %s (%d)",strerror(rc),rc]];return;}
    self.worker=child; self.readFD=fds[0];
    self.status=@"Connecting signed log worker…"; [self publish];
}
- (void)failWorker:(NSString *)error {
    self.workerError=error; self.status=error;
    [self write:[NSString stringWithFormat:@"[collector error] %@\n",error]];
    self.console.text=error; self.heading.text=@"● Capture error"; self.heading.textColor=UIColor.systemRedColor;
    [self publish];
}
- (void)pollWorker {
    if(self.readFD<0)return;
    unsigned char bytes[8192]; ssize_t n; NSUInteger total=0;
    while(total<256*1024 && (n=read(self.readFD,bytes,sizeof(bytes)))>0){
        [self.pipeBuffer appendBytes:bytes length:(NSUInteger)n]; total+=(NSUInteger)n;
    }
    const unsigned char *p=self.pipeBuffer.bytes;
    NSUInteger length=self.pipeBuffer.length,start=0;
    for(NSUInteger i=0;i<length;i++){
        if(p[i]!='\n')continue;
        NSData *line=[NSData dataWithBytes:p+start length:i-start]; start=i+1;
        id obj=[NSJSONSerialization JSONObjectWithData:line options:0 error:nil];
        if(![obj isKindOfClass:NSDictionary.class] || ![obj[@"message"] isKindOfClass:NSString.class])continue;
        NSString *kind=obj[@"kind"],*msg=obj[@"message"];
        if([kind isEqual:@"log"]){if(self.pending.count<800)[self.pending addObject:msg];else self.dropped++;}
        else if([kind isEqual:@"ready"]){self.workerReady=YES; self.status=msg; if(!self.lines)self.console.text=msg; [self write:[NSString stringWithFormat:@"[collector ready] %@\n",msg]]; [self publish];}
        else if([kind isEqual:@"status"]){self.status=msg; self.console.text=msg; [self write:[NSString stringWithFormat:@"[collector status] %@\n",msg]];}
        else if([kind isEqual:@"stats"]){self.workerStats=msg; if(!self.lines && !self.workerError && !self.minimized)self.console.text=msg;}
        else if([kind isEqual:@"error"]){[self failWorker:msg];}
    }
    if(start)[self.pipeBuffer replaceBytesInRange:NSMakeRange(0,start) withBytes:NULL length:0];
    if(self.pipeBuffer.length>256*1024)[self.pipeBuffer setLength:0];
    if(self.worker>0){
        int status=0; pid_t done=waitpid(self.worker,&status,WNOHANG);
        if(done==self.worker || (done<0 && errno==ECHILD)){
            self.worker=0; close(self.readFD); self.readFD=-1;
            if(!self.workerError)[self failWorker:[NSString stringWithFormat:@"Worker exited (status %d)",status]];
        }
    }
}
- (void)write:(NSString *)s {
    NSData *d=[s dataUsingEncoding:NSUTF8StringEncoding];
    if(!self.file || !d)return;
    @try {[self.file writeData:d]; self.bytes+=d.length;} @catch(__unused NSException *e){ self.status=@"Log write error"; }
}
- (void)drain {
    NSArray *batch; @synchronized(self.pending){batch=[self.pending copy]; [self.pending removeAllObjects];}
    if(!batch.count)return;
    NSString *text=[[batch componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
    [self write:text]; self.lines+=batch.count;
    for(NSString *line in batch){
        NSArray *fields=[line componentsSeparatedByString:@"] ["];
        NSString *source=fields.count>1?fields[1]:@"";
        if([source isEqual:@"TWEAK_REFERENCE"])self.references++;
        else if([source isEqual:@"HOST_CONTEXT"])self.context++;
        else if([source isEqual:@"APP_EXTENSION"]){self.attributed++;self.extensionEntries++;}
        else if([@[@"TWEAK_IMAGE",@"TWEAK_UUID",@"TWEAK_TAG",@"APP"] containsObject:source])self.attributed++;
        NSString *severity=fields.count>2?fields[2]:@"";
        if([severity hasPrefix:@"ERROR]"]||[severity hasPrefix:@"FAULT]"])self.errors++;
    }
    [self.tail addObjectsFromArray:batch];
    if(self.tail.count>120)[self.tail removeObjectsInRange:NSMakeRange(0,self.tail.count-120)];
    if(!self.workerError)self.status=[NSString stringWithFormat:@"Recording • %lu logs",(unsigned long)self.lines];
    if(!self.minimized && !self.workerError) {
        NSTimeInterval now=NSDate.date.timeIntervalSince1970;
        if(now-self.lastPreview>=0.8){
            self.lastPreview=now;
            NSString *preview=[self.tail componentsJoinedByString:@"\n\n"];
            if(preview.length>24000)preview=[preview substringFromIndex:preview.length-24000];
            self.console.text=preview;
            if(preview.length)[self.console scrollRangeToVisible:NSMakeRange(preview.length-1,1)];
        }
    }
}
- (void)finish:(NSString *)reason {
    if(!self.active)return;
    if([self.target[@"captureMode"] isEqual:@"runtime"] && !NLCLocked())[self sampleRuntime:@"Session end" force:YES];
    self.active=NO;
    [self pollWorker];
    if(self.worker>0){pid_t p=self.worker; self.worker=0; kill(p,SIGTERM); dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{while(waitpid(p,NULL,0)<0 && errno==EINTR){} });}
    if(self.readFD>=0){close(self.readFD);self.readFD=-1;}
    [self drain];
    if([@[@"advanced",@"automatic",@"runtime"] containsObject:self.target[@"captureMode"]?:@""])[self snapshot:@"Session end"];
    [self write:[NSString stringWithFormat:@"\nUser markers: %lu\nApp extension entries (included in attributed count): %lu\n",(unsigned long)self.markers,(unsigned long)self.extensionEntries]];
    if([self.target[@"captureMode"] isEqual:@"runtime"])[self write:[NSString stringWithFormat:@"Runtime samples: %lu; changed properties: %lu; first observations: %lu; not observed: %lu; unchanged forced states: %lu; incomplete samples: %lu\n",(unsigned long)self.runtimeSamples,(unsigned long)self.runtimeChanges,(unsigned long)self.runtimeObserved,(unsigned long)self.runtimeMissing,(unsigned long)self.runtimeStates,(unsigned long)self.runtimeLimited]];
    if(!self.attributed && [self.target[@"kind"] isEqual:@"tweak"])[self write:@"[collector note] No directly attributed emitted logs. The tweak may be silent or messages may lack source metadata. Context alone is not proof of internal behavior; instrument the source for deeper diagnostics.\n"];
    if(self.dropped)[self write:[NSString stringWithFormat:@"[collector note] %lu entries dropped at buffer limit.\n",(unsigned long)self.dropped]];
    [self write:[NSString stringWithFormat:@"\n--- Session summary ---\nAttributed (image/UUID/tag or app): %lu\nPackage references: %lu\nHost context entries: %lu\nError/fault entries: %lu\nBuffer drops: %lu\n%@\nWorker statistics are the latest periodic snapshot; counts above reflect saved entries.\n", (unsigned long)self.attributed,(unsigned long)self.references,(unsigned long)self.context,(unsigned long)self.errors,(unsigned long)self.dropped,self.workerStats?:@"Worker statistics unavailable"]];
    [self write:[NSString stringWithFormat:@"\nStopped: %@\nReason: %@\nCaptured: %lu entries\n",NSDate.date,reason,(unsigned long)self.lines]];
    @try {[self.file synchronizeFile]; [self.file closeFile];} @catch(__unused NSException *e){}
    self.runtimeIDs=nil;self.runtimePrevious=nil;self.runtimeClassMatches=nil;
    self.file=nil; self.window.hidden=YES; self.window=nil; self.console=nil; self.heading=nil; self.collapse=nil; self.handle=nil;
    self.status=[NSString stringWithFormat:@"%@ • %lu saved",reason,(unsigned long)self.lines]; [self publish];
}
- (void)tick {
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    if(now-self.lastHeartbeat>1.5){[self command]; [self publish];}
    if(!self.active)return;
    if(NLCLocked()){[self finish:@"Stopped on device lock"];return;}
    [self pollWorker];
    [self drain];
    if([self.target[@"captureMode"] isEqual:@"runtime"] && now-self.lastRuntime>=0.75 && self.bytes<32*1024*1024)[self sampleRuntime:@"Periodic" force:NO];
    if(self.workerError){if(now-self.started>900)[self finish:@"Session limit reached"];return;}
    if(!self.workerReady && now-self.started>20){[self failWorker:@"Timed out waiting for log service"];return;}
    self.heading.text=[NSString stringWithFormat:@"● %@ · %lu",self.target[@"name"],(unsigned long)self.lines];
    if([@[@"advanced",@"automatic",@"runtime"] containsObject:self.target[@"captureMode"]?:@""] && now-self.lastSnapshot>=10)[self snapshot:@"Periodic"];
    NSUInteger limit=[@[@"advanced",@"automatic",@"runtime"] containsObject:self.target[@"captureMode"]?:@""]?32*1024*1024:10*1024*1024;
    if(now-self.started>900 || self.bytes>=limit) [self finish:@"Session limit reached"];
}
- (void)snapshot:(NSString *)reason {
    // Inspect only this process (SpringBoard), never task ports of other processes.
    self.lastSnapshot=NSDate.date.timeIntervalSince1970;
    NSString *host=self.target[@"host"];
    NSArray *hosts=[self.target[@"captureHosts"] isKindOfClass:NSArray.class]?self.target[@"captureHosts"]:@[];
    if(![host isEqual:@"SpringBoard"] && ![hosts containsObject:@"SpringBoard"])return;
    NSMutableSet *wanted=[NSMutableSet set];
    for(NSDictionary *part in self.target[@"components"])if([part[@"image"] isKindOfClass:NSString.class])[wanted addObject:part[@"image"]];
    NSMutableSet *loaded=[NSMutableSet set];
    for(uint32_t i=0;i<_dyld_image_count();i++){
        const char *name=_dyld_get_image_name(i);if(!name)continue;
        NSString *leaf=[NSString stringWithUTF8String:name].lastPathComponent;
        if(leaf && [wanted containsObject:leaf])[loaded addObject:leaf];
    }
    NSMutableSet *missing=[wanted mutableCopy];[missing minusSet:loaded];
    mach_task_basic_info_data_t info;mach_msg_type_number_t count=MACH_TASK_BASIC_INFO_COUNT;
    kern_return_t rc=task_info(mach_task_self(),MACH_TASK_BASIC_INFO,(task_info_t)&info,&count);
    NSString *rss=rc==KERN_SUCCESS?[NSString stringWithFormat:@"%.1f MiB",(double)info.resident_size/1048576.0]:@"unavailable";
    [self write:[NSString stringWithFormat:@"[%@] [SNAPSHOT] %@; SpringBoard PID=%d; resident memory=%@; loaded target images=%@; not observed=%@ (may belong to other hosts)\n",NSDate.date,reason,getpid(),rss,[[loaded allObjects] componentsJoinedByString:@", "],[[missing allObjects] componentsJoinedByString:@", "]]];
}
- (NSNumber *)runtimeID:(UIView *)view {
    if(!view)return @0;
    NSNumber *n=[self.runtimeIDs objectForKey:view];
    if(!n){n=@(++self.runtimeNextID);[self.runtimeIDs setObject:n forKey:view];}
    return n;
}
- (BOOL)runtimeOwnsClass:(Class)cls images:(NSSet *)images {
    if(!cls || !images.count)return NO;
    NSString *key=NSStringFromClass(cls);
    NSNumber *cached=self.runtimeClassMatches[key];if(cached)return cached.boolValue;
    BOOL owned=NO;
    const char *image=class_getImageName(cls);
    if(image){NSString *leaf=[NSString stringWithUTF8String:image].lastPathComponent;owned=leaf && [images containsObject:leaf];}
    // Only resolve known UIKit lifecycle selectors, not arbitrary method invocations or hooks.
    if(!owned)for(NSString *name in @[@"layoutSubviews",@"didMoveToSuperview",@"didMoveToWindow",@"setHidden:",@"setAlpha:",@"setFrame:"]){
        Method method=class_getInstanceMethod(cls,NSSelectorFromString(name));if(!method)continue;
        IMP imp=method_getImplementation(method);Dl_info info={0};
        const void *address=(const void *)imp;
#if __has_feature(ptrauth_calls)
        address=ptrauth_strip(address,ptrauth_key_function_pointer);
#endif
        if(address && dladdr(address,&info) && info.dli_fname){
            NSString *leaf=[NSString stringWithUTF8String:info.dli_fname].lastPathComponent;
            if(leaf && [images containsObject:leaf]){owned=YES;break;}
        }
    }
    if(self.runtimeClassMatches.count<2048)self.runtimeClassMatches[key]=@(owned);
    return owned;
}
- (BOOL)runtimeExcluded:(UIView *)v name:(NSString *)lower {
    return [v isKindOfClass:UITextField.class] || [v isKindOfClass:UITextView.class] ||
        [lower containsString:@"keyboard"] || [lower containsString:@"passcode"] ||
        [lower containsString:@"biometric"] || [lower containsString:@"authentication"] ||
        [lower containsString:@"lockscreen"] || [lower containsString:@"statusbar"] ||
        [lower containsString:@"sensorattribution"];
}
- (void)sampleRuntime:(NSString *)reason force:(BOOL)force {
    self.lastRuntime=NSDate.date.timeIntervalSince1970;
    if(NLCLocked() || !NSThread.isMainThread || ![self.target[@"host"] isEqual:@"SpringBoard"])return;
    @try {
        self.runtimeSamples++;
        BOOL controlCenter=[self.target[@"runtimeScope"] isEqual:@"controlcenter"];
        NSMutableSet *images=[NSMutableSet set];
        for(NSDictionary *part in self.target[@"components"])if([part[@"image"] isKindOfClass:NSString.class])[images addObject:part[@"image"]];
        if([self.target[@"image"] isKindOfClass:NSString.class])[images addObject:self.target[@"image"]];
        NSMutableOrderedSet<UIWindow *> *windows=[NSMutableOrderedSet orderedSet];
        for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
            if([scene isKindOfClass:UIWindowScene.class] &&
               (scene.activationState==UISceneActivationStateForegroundActive ||
                scene.activationState==UISceneActivationStateForegroundInactive))
                [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
        }
        // In CC scope, start at the actual CC window rather than searching every SpringBoard view.
        NSMutableArray *queue=[NSMutableArray array];
        for(UIWindow *w in windows){
            if(w==self.window || [w isKindOfClass:NLCWindow.class] || w.hidden || w.alpha<=0.01)continue;
            NSString *name=NSStringFromClass(object_getClass(w)).lowercaseString;
            if(controlCenter && ![name containsString:@"controlcenter"])continue;
            [queue addObject:@[w,@NO,@0,@1.0,@NO,@0]];
        }
        if(!windows.count){self.runtimeLimited++;[self write:@"[runtime] No eligible window scene; sample unavailable.\n"];return;}
        NSUInteger rootCount=queue.count;
        NSMutableDictionary<NSNumber *,NSString *> *current=[NSMutableDictionary dictionary];
        NSUInteger visited=0,index=0,ownedCount=0;
        CFTimeInterval deadline=CACurrentMediaTime()+0.045;
        BOOL limited=NO;
        while(index<queue.count){
            if(visited>=3000 || CACurrentMediaTime()>deadline){limited=YES;break;}
            NSArray *node=queue[index++];UIView *v=node[0];
            BOOL inherited=[node[1] boolValue];NSUInteger depth=[node[2] unsignedIntegerValue];
            double parentAlpha=[node[3] doubleValue];BOOL parentHidden=[node[4] boolValue];
            NSNumber *module=node[5];visited++;
            NSString *cls=NSStringFromClass(object_getClass(v));NSString *lower=cls.lowercaseString;
            if([self runtimeExcluded:v name:lower])continue;
            BOOL owned=[self runtimeOwnsClass:object_getClass(v) images:images];
            BOOL moduleRoot=controlCenter && ([lower containsString:@"contentmodulecontainerview"] || [lower containsString:@"contentmodulecontentcontainerview"] || [lower containsString:@"brightnessmodule"] || [lower containsString:@"volumemodule"]);
            BOOL semantic=controlCenter && ([lower containsString:@"slider"] || [lower containsString:@"brightness"] || [lower containsString:@"volume"] || [lower containsString:@"modulebackground"] || [lower containsString:@"modulecollection"] || [lower containsString:@"controlcenterwindow"] || [lower containsString:@"contentmodule"] || [lower containsString:@"materialview"]);
            BOOL moduleScope=inherited || moduleRoot || owned;
            CALayer *layer=v.layer;
            // UIView.alpha normally mirrors layer.opacity; do not multiply the two.
            double effectiveAlpha=parentAlpha*MIN((double)v.alpha,(double)layer.opacity);
            BOOL effectiveHidden=parentHidden || v.hidden || layer.hidden;
            if(moduleRoot && [module isEqual:@0])module=[self runtimeID:v];
            BOOL imageView=[v isKindOfClass:UIImageView.class];
            BOOL relevant=owned || semantic || (moduleScope && (imageView || layer.contents!=nil || [lower containsString:@"background"] || [lower containsString:@"fill"] || [lower containsString:@"glyph"] || [lower isEqual:@"uiview"]));
            if(relevant){
                if(current.count>=700){limited=YES;}
                else {
                    NSNumber *identity=[self runtimeID:v],*parent=[self runtimeID:v.superview];
                    CGRect f=v.frame,b=v.bounds;NSArray *siblings=v.superview.subviews;
                    NSUInteger z=siblings?[siblings indexOfObjectIdenticalTo:v]:NSNotFound;
                    NSString *kind=owned?@"TARGET_CLASS_OR_IMP":@"UI_CONTEXT";
                    if(owned)ownedCount++;
                    int imagePresent=imageView?(((UIImageView *)v).image!=nil):-1;
                    // Presence only: never read pixel buffers, image names, text, or accessibility data.
                    NSString *state=[NSString stringWithFormat:@"%@ %@ parent=%@ module=%@ z=%ld frame=(%.1f,%.1f,%.1f,%.1f) bounds=(%.1f,%.1f,%.1f,%.1f) hidden=%d alpha=%.2f layerHidden=%d opacity=%.2f inheritedHidden=%d effectiveHidden=%d effectiveAlpha=%.3f zeroBounds=%d imagePresent=%d layerContents=%d backgroundColor=%d masks=%d layerMask=%d corner=%.1f subviews=%lu attached=%d",kind,cls,parent,module,z==NSNotFound?-1L:(long)z,f.origin.x,f.origin.y,f.size.width,f.size.height,b.origin.x,b.origin.y,b.size.width,b.size.height,v.hidden,v.alpha,layer.hidden,layer.opacity,parentHidden,effectiveHidden,effectiveAlpha,CGRectIsEmpty(b),imagePresent,layer.contents!=nil,layer.backgroundColor!=NULL,layer.masksToBounds,layer.mask!=nil,layer.cornerRadius,(unsigned long)v.subviews.count,v.window!=nil];
                    current[identity]=state;
                }
            }
            if(depth>=35){if(v.subviews.count)limited=YES;continue;}
            for(UIView *child in v.subviews){
                if(queue.count>=3000){limited=YES;break;}
                [queue addObject:@[child,@(moduleScope),@(depth+1),@(effectiveAlpha),@(effectiveHidden),module]];
            }
        }
        if(limited)self.runtimeLimited++;
        NSMutableString *out=[NSMutableString string];NSUInteger changed=0,observed=0,states=0,missing=0;
        for(NSNumber *identity in [[current allKeys] sortedArrayUsingSelector:@selector(compare:)]){
            NSString *state=current[identity],*previous=self.runtimePrevious[identity];
            if(!previous){
                [out appendFormat:@"[%@] [RUNTIME_OBSERVED] id=%@ %@\n",NSDate.date,identity,state];observed++;
            }else if(![previous isEqual:state]){
                [out appendFormat:@"[%@] [RUNTIME_CHANGE] id=%@ %@\n    previous=%@\n",NSDate.date,identity,state,previous];changed++;
            }else if(force){
                [out appendFormat:@"[%@] [RUNTIME_STATE] id=%@ %@\n",NSDate.date,identity,state];states++;
            }
        }
        // No absence inference from a capped scan. A closed window is not proof of removal.
        if(!limited)for(NSNumber *identity in self.runtimePrevious){
            if(!current[identity]){
                [out appendFormat:@"[%@] [RUNTIME_NOT_OBSERVED] id=%@ %@ (detached, outside scope, or window closed; not proof of removal)\n",NSDate.date,identity,self.runtimePrevious[identity]];missing++;
            }
        }
        if(!limited)self.runtimePrevious=[current mutableCopy];
        else {for(NSNumber *identity in current)if(self.runtimePrevious.count<1400 || self.runtimePrevious[identity])self.runtimePrevious[identity]=current[identity];}
        self.runtimeChanges+=changed;self.runtimeObserved+=observed;self.runtimeStates+=states;self.runtimeMissing+=missing;
        if(force || changed || observed || missing || limited){
            [self write:[NSString stringWithFormat:@"[%@] [RUNTIME_SAMPLE] %@; windows=%lu; inspected=%lu; relevant=%lu; targetOwned=%lu; changed=%lu; observed=%lu; unchangedStates=%lu; notObserved=%lu; complete=%@\n",NSDate.date,reason,(unsigned long)rootCount,(unsigned long)visited,(unsigned long)current.count,(unsigned long)ownedCount,(unsigned long)changed,(unsigned long)observed,(unsigned long)states,(unsigned long)missing,limited?@"NO":@"YES"]];
            [self write:out];
        }
    } @catch(__unused NSException *e){self.runtimeLimited++;[self write:@"[runtime] Snapshot failed; continuing normal log collection.\n"];}
}
- (void)markEvent {
    if(!self.active)return;
    [self pollWorker];[self drain];
    self.markers++;
    NSString *line=[NSString stringWithFormat:@"[%@] [USER_MARKER] Reproduced issue #%lu",NSDate.date,(unsigned long)self.markers];
    [self write:[line stringByAppendingString:@"\n"]];
    [self.tail addObject:line];if(self.tail.count>120)[self.tail removeObjectAtIndex:0];
    if(!self.minimized)self.console.text=[self.tail componentsJoinedByString:@"\n\n"];
    if([@[@"advanced",@"automatic",@"runtime"] containsObject:self.target[@"captureMode"]?:@""])[self snapshot:@"User marker"];
    if([self.target[@"captureMode"] isEqual:@"runtime"]){
        [self sampleRuntime:@"User marker" force:YES];
        NSString *session=[self.session copy];NSUInteger marker=self.markers;
        __weak typeof(self) weak=self;
        for(NSNumber *delay in @[@0.25,@0.65]){
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                __strong typeof(weak) strong=weak;
                if(!strong.active || ![strong.session isEqual:session] || strong.markers!=marker || strong.bytes>=32*1024*1024)return;
                if(NSDate.date.timeIntervalSince1970-strong.lastRuntime<0.15)return;
                [strong sampleRuntime:[NSString stringWithFormat:@"Marker %lu +%.2fs",(unsigned long)marker,delay.doubleValue] force:NO];
            });
        }
    }
}
- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal]; b.titleLabel.font=[UIFont boldSystemFontOfSize:13]; [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside]; return b;
}
- (void)showWindow {
    CGRect screen=UIScreen.mainScreen.bounds;
    CGRect frame=CGRectMake(12,MAX(80,screen.size.height-340),MIN(360,screen.size.width-24),260);
    NLCWindow *w=[[NLCWindow alloc] initWithFrame:frame];
    // Prefer SpringBoard's foreground window scene; never make the overlay key.
    for(UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if([s isKindOfClass:UIWindowScene.class] && s.activationState==UISceneActivationStateForegroundActive){w.windowScene=(UIWindowScene *)s; break;}
    }
    w.frame=frame; w.windowLevel=UIWindowLevelAlert+500; w.backgroundColor=UIColor.clearColor;
    UIViewController *vc=[UIViewController new]; w.rootViewController=vc;
    UIView *v=vc.view; v.backgroundColor=[UIColor colorWithWhite:0.08 alpha:0.94]; v.layer.cornerRadius=16; v.layer.masksToBounds=YES; v.layer.borderColor=[UIColor colorWithWhite:0.4 alpha:0.65].CGColor; v.layer.borderWidth=1;
    self.window=w;
    self.heading=[UILabel new]; self.heading.text=@"● Next Jailbreak"; self.heading.textColor=UIColor.systemGreenColor; self.heading.font=[UIFont boldSystemFontOfSize:13]; self.heading.lineBreakMode=NSLineBreakByTruncatingTail; self.heading.userInteractionEnabled=YES;
    [self.heading addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(move:)]];
    self.collapse=[self button:@"−" action:@selector(minimize)]; [self.collapse setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    UIButton *mark=[self button:@"Mark" action:@selector(markEvent)]; [mark setTitleColor:UIColor.systemYellowColor forState:UIControlStateNormal];
    UIButton *stop=[self button:@"Stop" action:@selector(stopButton)]; [stop setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
    self.console=[UITextView new]; self.console.backgroundColor=UIColor.clearColor; self.console.textColor=[UIColor colorWithWhite:0.92 alpha:1]; self.console.font=[UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular]; self.console.editable=NO; self.console.text=@"Waiting for matching logs…";
    self.handle=[UILabel new]; self.handle.text=@"◢"; self.handle.textColor=UIColor.lightGrayColor; self.handle.textAlignment=NSTextAlignmentRight; self.handle.userInteractionEnabled=YES;
    [self.handle addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(resize:)]];
    for(UIView *x in @[self.heading,self.collapse,mark,stop,self.console,self.handle]){x.translatesAutoresizingMaskIntoConstraints=NO; [v addSubview:x];}
    [NSLayoutConstraint activateConstraints:@[
        [self.heading.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:12],[self.heading.topAnchor constraintEqualToAnchor:v.topAnchor],[self.heading.heightAnchor constraintEqualToConstant:40],
        [stop.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-8],[stop.topAnchor constraintEqualToAnchor:v.topAnchor],[stop.widthAnchor constraintEqualToConstant:54],[stop.heightAnchor constraintEqualToConstant:40],
        [self.collapse.trailingAnchor constraintEqualToAnchor:stop.leadingAnchor],[self.collapse.widthAnchor constraintEqualToConstant:38],[self.collapse.heightAnchor constraintEqualToConstant:40],[self.collapse.topAnchor constraintEqualToAnchor:v.topAnchor],
        [mark.trailingAnchor constraintEqualToAnchor:self.collapse.leadingAnchor],[mark.topAnchor constraintEqualToAnchor:v.topAnchor],[mark.widthAnchor constraintEqualToConstant:44],[mark.heightAnchor constraintEqualToConstant:40],
        [self.heading.trailingAnchor constraintEqualToAnchor:mark.leadingAnchor constant:-4],
        [self.console.topAnchor constraintEqualToAnchor:self.heading.bottomAnchor],[self.console.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:7],[self.console.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-7],
        [self.handle.bottomAnchor constraintEqualToAnchor:v.bottomAnchor],[self.handle.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-5],[self.handle.widthAnchor constraintEqualToConstant:36],[self.handle.heightAnchor constraintEqualToConstant:24],
        [self.console.bottomAnchor constraintEqualToAnchor:self.handle.topAnchor]
    ]];
    w.hidden=NO;
}
- (CGRect)clamp:(CGRect)f {
    CGRect b=UIScreen.mainScreen.bounds; CGFloat top=60,bottom=35;
    f.size.width=MIN(MAX(210,f.size.width),b.size.width-12);
    f.size.height=MIN(MAX(self.minimized?66:130,f.size.height),b.size.height-top-bottom);
    f.origin.x=MIN(MAX(6,f.origin.x),b.size.width-f.size.width-6);
    f.origin.y=MIN(MAX(top,f.origin.y),b.size.height-f.size.height-bottom);
    return f;
}
- (void)move:(UIPanGestureRecognizer *)g { CGPoint p=[g translationInView:nil]; CGRect f=self.window.frame; f.origin.x+=p.x; f.origin.y+=p.y; self.window.frame=[self clamp:f]; [g setTranslation:CGPointZero inView:nil]; }
- (void)resize:(UIPanGestureRecognizer *)g { if(self.minimized)return; CGPoint p=[g translationInView:nil]; CGRect f=self.window.frame; f.size.width+=p.x; f.size.height+=p.y; self.window.frame=[self clamp:f]; [g setTranslation:CGPointZero inView:nil]; }
- (void)minimize {
    CGRect f=self.window.frame; self.minimized=!self.minimized;
    if(self.minimized){self.expandedHeight=f.size.height;f.size.height=66;}else{f.size.height=self.expandedHeight;self.console.text=[self.tail componentsJoinedByString:@"\n\n"];}
    self.console.hidden=self.minimized; self.handle.hidden=self.minimized;
    [self.collapse setTitle:self.minimized?@"+":@"−" forState:UIControlStateNormal]; self.window.frame=[self clamp:f];
}
- (void)stopButton { [self finish:@"Stopped from overlay"]; }
@end
static NLCOverlay *collector;
__attribute__((constructor)) static void NLCInit(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if(![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.springboard"])return;
        collector=[NLCOverlay new]; [collector boot];
    });
}
