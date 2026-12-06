#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <unistd.h>
#import <signal.h>
#import <os/log.h>
#import <objc/message.h>
#import <mach-o/loader.h>
#import <mach-o/fat.h>
#import <libkern/OSByteOrder.h>

typedef struct { uint32_t type; } NLCEntry;
typedef void *NLCStream;
typedef bool (^NLCBlock)(NLCEntry *,int);
typedef void (^NLCEvent)(NLCStream,uint32_t);
@interface NSObject (NLCActivityEvent)
- (instancetype)initWithEntry:(NLCEntry *)entry;
@end
static id value(id o,NSString *key) {
    @try { return [o valueForKey:key]; } @catch(__unused NSException *e) {return nil;}
}
static NSString *str(id o,NSString *key) {
    id v=value(o,key); return [v isKindOfClass:NSString.class]?v:@"";
}
static NSObject *outputLock;
static void emit(NSString *kind,NSString *message) {
    if(message.length>12000)message=[[message substringToIndex:12000] stringByAppendingString:@" [collector: message truncated]"];
    NSData *d=[NSJSONSerialization dataWithJSONObject:@{@"kind":kind,@"message":message?:@""} options:0 error:nil];
    if(!d)return;
    @synchronized(outputLock) {
        fwrite(d.bytes,1,d.length,stdout); fputc('\n',stdout); fflush(stdout);
    }
}
static NSString *normalizedImage(NSString *s) {
    NSString *n=s.lastPathComponent.lowercaseString;
    return [n hasSuffix:@".dylib"] ? n.stringByDeletingPathExtension : n;
}
static void addUUID(const uint8_t *bytes,NSUInteger size,NSMutableSet *uuids) {
    if(size<sizeof(struct mach_header_64))return;
    struct mach_header_64 h; memcpy(&h,bytes,sizeof(h));
    if(h.magic!=MH_MAGIC_64 || h.sizeofcmds>size-sizeof(h))return;
    NSUInteger offset=sizeof(h),end=offset+h.sizeofcmds;
    for(uint32_t i=0;i<h.ncmds && end-offset>=sizeof(struct load_command);i++){
        struct load_command cmd; memcpy(&cmd,bytes+offset,sizeof(cmd));
        if(cmd.cmdsize<sizeof(cmd)||cmd.cmdsize>end-offset)break;
        if(cmd.cmd==LC_UUID && cmd.cmdsize>=sizeof(struct uuid_command)){
            struct uuid_command uc; memcpy(&uc,bytes+offset,sizeof(uc));
            NSUUID *u=[[NSUUID alloc]initWithUUIDBytes:uc.uuid];
            if(u)[uuids addObject:u.UUIDString.lowercaseString];
        }
        offset+=cmd.cmdsize;
    }
}
static NSSet *imageUUIDs(NSString *path) {
    NSMutableSet *out=[NSMutableSet set];
    NSData *d=[NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if(d.length<8)return out;
    const uint8_t *p=d.bytes; uint32_t magic=0,count=0; memcpy(&magic,p,4);memcpy(&count,p+4,4);
    if(magic==MH_MAGIC_64){addUUID(p,d.length,out);return out;}
    BOOL wide=magic==FAT_CIGAM_64, fat=wide||magic==FAT_CIGAM;
    if(!fat)return out;
    count=OSSwapBigToHostInt32(count);
    NSUInteger stride=wide?sizeof(struct fat_arch_64):sizeof(struct fat_arch);
    if(count>32 || count>(d.length-8)/stride)return out;
    for(uint32_t i=0;i<count;i++){
        uint64_t offset=0,size=0;
        if(wide){struct fat_arch_64 a;memcpy(&a,p+8+i*stride,sizeof(a));offset=OSSwapBigToHostInt64(a.offset);size=OSSwapBigToHostInt64(a.size);}
        else{struct fat_arch a;memcpy(&a,p+8+i*stride,sizeof(a));offset=OSSwapBigToHostInt32(a.offset);size=OSSwapBigToHostInt32(a.size);}
        if(offset<=d.length && size<=d.length-offset)addUUID(p+offset,(NSUInteger)size,out);
    }
    return out;
}
static NSString *uuidString(id v) {
    if([v isKindOfClass:NSUUID.class])return [v UUIDString].lowercaseString;
    if([v isKindOfClass:NSString.class])return [v lowercaseString];
    if([v isKindOfClass:NSData.class] && [v length]==16)return [[[NSUUID alloc]initWithUUIDBytes:[v bytes]] UUIDString].lowercaseString;
    return @"";
}
static BOOL namedToken(NSString *field,NSString *name) {
    if(name.length<4 || !field.length)return NO;
    // Match whole namespace/category components, not arbitrary substrings.
    NSArray *parts=[field.lowercaseString componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]];
    return [parts containsObject:name];
}
static BOOL matchesExecutable(NSString *actual, NSString *path, NSString *image) {
    if(!actual.length || !path.length || !image.length)return NO;
    NSString *suffix=[NSString stringWithFormat:@"/%@/%@",path.stringByDeletingLastPathComponent.lastPathComponent,image];
    return [actual isEqual:path] || [actual hasSuffix:suffix];
}
static NSString *attribution(NSString *kind,NSString *path,NSString *image,NSSet *names,NSSet *uuids,NSSet *tags,NSArray *extensions,BOOL includeExtensions,id event) {
    NSString *actual=str(event,@"processImagePath");
    if([kind isEqual:@"app"]){
        if(matchesExecutable(actual,path,image))return @"APP";
        if(includeExtensions){
            NSString *bundle=path.stringByDeletingLastPathComponent.lastPathComponent;
            for(NSDictionary *ext in extensions){
                NSString *ep=ext[@"path"],*ei=ext[@"image"];
                if(![ep isKindOfClass:NSString.class]||![ei isKindOfClass:NSString.class])continue;
                NSString *suffix=[NSString stringWithFormat:@"/%@/PlugIns/%@/%@",bundle,ep.stringByDeletingLastPathComponent.lastPathComponent,ei];
                if([actual isEqual:ep]||[actual hasSuffix:suffix])return @"APP_EXTENSION";
            }
        }
        return nil;
    }
    for(NSString *key in @[@"senderImagePath",@"sender",@"imagePath",@"imageName"]){
        NSString *name=normalizedImage(str(event,key));
        if(name.length && [names containsObject:name])return @"TWEAK_IMAGE";
    }
    for(NSString *key in @[@"senderImageUUID",@"imageUUID"]){
        NSString *uuid=uuidString(value(event,key));
        if(uuid.length && [uuids containsObject:uuid])return @"TWEAK_UUID";
    }
    NSString *sub=str(event,@"subsystem").lowercaseString, *cat=str(event,@"category").lowercaseString;
    for(NSString *tag in tags){
        if([sub isEqual:tag] || [sub hasPrefix:[tag stringByAppendingString:@"."]] || namedToken(sub,tag) || namedToken(cat,tag))return @"TWEAK_TAG";
    }
    return nil;
}
static NSString *compactTag(NSString *s) { return [[s.lowercaseString componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@""]; }
static BOOL containsReference(NSString *body,NSSet *tags) {
    NSString *lower=body.lowercaseString;
    NSArray *tokens=[lower componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]];
    NSSet *tokenSet=[NSSet setWithArray:tokens];
    for(NSString *tag in tags){
        if(tag.length<5)continue;
        if([tokenSet containsObject:tag])return YES;
        if([tag containsString:@"."] && [lower containsString:tag])return YES;
    }
    return NO;
}
static NSString *severity(id event){
    id raw=value(event,@"logType");
    if(![raw isKindOfClass:NSNumber.class])raw=value(event,@"messageType");
    if(![raw isKindOfClass:NSNumber.class])return @"UNKNOWN";
    switch([raw integerValue]){
        case 0:return @"DEFAULT"; case 1:return @"INFO";case 2:return @"DEBUG";
        case 16:return @"ERROR";case 17:return @"FAULT";default:return @"UNKNOWN";
    }
}
static BOOL uiErrorContext(id event,NSString *level){
    if(![@[@"ERROR",@"FAULT"] containsObject:level])return NO;
    NSString *sender=normalizedImage(str(event,@"sender"));
    return [@[@"uikitcore",@"uikit",@"quartzcore",@"coreanimation",@"springboard",@"springboardhome",@"controlcenterui",@"preferences",@"frontboard",@"frontboardservices"] containsObject:sender];
}
static BOOL sensitiveContext(id event){
    NSString *meta=[NSString stringWithFormat:@"%@ %@ %@",str(event,@"sender"),str(event,@"subsystem"),str(event,@"category")].lowercaseString;
    for(NSString *word in @[@"biometric",@"bioprotect",@"passcode",@"keychain",@"authkit",@"localauthentication",@"securityd",@"accounts",@"credential"])if([meta containsString:word])return YES;
    return NO;
}
static BOOL sensitiveBody(NSString *body){
    NSString *s=body.lowercaseString;
    for(NSString *word in @[@"password",@"passcode",@"credential",@"authorization:",@"bearer ",@"access_token",@"refresh_token",@"biometrickitidentity",@"private key",@"session token"])if([s containsString:word])return YES;
    return NO;
}
int main(int argc,char **argv) { @autoreleasepool {
    if(argc!=6 && argc!=7)return 64;
    outputLock=[NSObject new];
    NSString *kind=[NSString stringWithUTF8String:argv[1]],*path=[NSString stringWithUTF8String:argv[2]],*image=[NSString stringWithUTF8String:argv[3]];
    if(!kind || !path.length || !image.length || ![@[@"app",@"tweak"] containsObject:kind])return 64;
    NSString *host=[NSString stringWithUTF8String:argv[4]] ?: @"";
    BOOL tweak=[kind isEqual:@"tweak"];
    if(!tweak)host=@"";
    NSMutableSet *names=[NSMutableSet set],*uuids=[NSMutableSet set],*tags=[NSMutableSet set];
    NSString *config=[NSString stringWithUTF8String:argv[5]]?:@"";
    id parsed=[NSJSONSerialization JSONObjectWithData:[config dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    NSDictionary *cfg=[parsed isKindOfClass:NSDictionary.class]?parsed:@{};
    if(tweak){
        [names addObject:normalizedImage(image)]; [uuids unionSet:imageUUIDs(path)];
        for(id part in cfg[@"components"]){
            if(![part isKindOfClass:NSDictionary.class])continue;
            NSString *p=part[@"path"],*n=part[@"image"];
            if(![p isKindOfClass:NSString.class]||![n isKindOfClass:NSString.class]||![p.lastPathComponent isEqual:n])continue;
            [names addObject:normalizedImage(n)]; [uuids unionSet:imageUUIDs(p)];
        }
        [tags unionSet:names];
        for(id alias in cfg[@"aliases"])if([alias isKindOfClass:NSString.class] && [alias length]>=4)[tags addObject:[alias lowercaseString]];
        for(NSString *k in @[@"id",@"name"]){
            id v=cfg[k]; if([v isKindOfClass:NSString.class]&&[v length]>=4 && ![v hasPrefix:@"unowned:"]){
                NSString *lower=[v lowercaseString];[tags addObject:lower];
                if([k isEqual:@"name"]){NSString *compact=compactTag(lower);if(compact.length>=6)[tags addObject:compact];}
                NSString *leaf=[[lower componentsSeparatedByString:@"."] lastObject];if(leaf.length>=5)[tags addObject:leaf];
            }
        }
    }
    BOOL verbose=tweak && argc==6;
    BOOL automatic=[cfg[@"captureMode"] isEqual:@"automatic"];
    BOOL runtime=[cfg[@"captureMode"] isEqual:@"runtime"];
    BOOL deep=[cfg[@"captureMode"] isEqual:@"advanced"]||automatic||runtime;
    NSMutableSet *selectedHosts=[NSMutableSet set];
    if(tweak){
        id list=cfg[@"captureHosts"];
        if([list isKindOfClass:NSArray.class])for(id item in list)if([item isKindOfClass:NSString.class] && [item length] && [item length]<128)[selectedHosts addObject:item];
        if(!selectedHosts.count && host.length)[selectedHosts addObject:host];
    }
    NSArray *extensions=[cfg[@"extensions"] isKindOfClass:NSArray.class]?cfg[@"extensions"]:@[];
    BOOL broad=tweak && selectedHosts.count && ([cfg[@"captureMode"] isEqual:@"compatibility"] || deep);
    // Preserve the proven app and compatibility stream flags. Advanced mode requests the same verbose stream for apps too.
    verbose=(tweak || deep) && argc==6;
    NSObject *filterLock=[NSObject new];
    NSMutableDictionary<NSString *,NSNumber *> *recent=[NSMutableDictionary dictionary];
    __block NSUInteger omitted=0, repeats=0, direct=0, references=0, context=0;
    __block NSUInteger callbacks=0, valid=0, hostSeen=0, decodeErrors=0;
    __block BOOL announced=NO;
    __block NSTimeInterval contextWindow=0;
    __block NSUInteger contextCount=0;
    if(tweak)emit(@"status",[NSString stringWithFormat:@"Package match: %lu images, %lu UUIDs; context: %@ (%@)",(unsigned long)names.count,(unsigned long)uuids.count,host.length?host:@"off",runtime?@"runtime":(automatic?@"automatic":(deep?@"advanced":(broad?@"compatibility":@"focused")))]);
    pid_t parent=getppid();
    if(parent<=1)return 64;
    void *lib=dlopen("/System/Library/PrivateFrameworks/LoggingSupport.framework/LoggingSupport",RTLD_NOW|RTLD_LOCAL);
    if(!lib){emit(@"error",@"LoggingSupport load failed");return 1;}
    NLCStream (*create)(pid_t,uint32_t,NLCBlock)=dlsym(lib,"os_activity_stream_for_pid");
    void (*resume)(NLCStream)=dlsym(lib,"os_activity_stream_resume");
    void (*events)(NLCStream,NLCEvent)=dlsym(lib,"os_activity_stream_set_event_handler");
    Class cls=NSClassFromString(@"OSActivityLogMessageEvent");
    if(!create || !resume || !events || !cls || ![cls instancesRespondToSelector:@selector(initWithEntry:)]) {emit(@"error",@"LoggingSupport required API unavailable");return 2;}
    NLCStream stream=create(-1,verbose?0x120:0,^bool(NLCEntry *e,int error){
        @autoreleasepool {
            @synchronized(filterLock){callbacks++;}
            if(error || !e || (e->type!=0x0400 && e->type!=0x0480))return true;
            @synchronized(filterLock){valid++; if(!announced){announced=YES;emit(@"ready",@"Live log events received");}}
            @try {
                id event=[[cls alloc] initWithEntry:e];
                if(!event)return true;
                NSString *source=attribution(kind,path,image,names,uuids,tags,extensions,deep,event);
                NSString *actual=str(event,@"processImagePath");
                BOOL selectedHost=tweak && selectedHosts.count && ((actual.lastPathComponent.length && [selectedHosts containsObject:actual.lastPathComponent]) || [selectedHosts containsObject:str(event,@"process")]);
                if(selectedHost){@synchronized(filterLock){hostSeen++;}}
                if(!source && !selectedHost)return true;
                NSString *level=severity(event);
                if(!source && sensitiveContext(event)){@synchronized(filterLock){omitted++;}return true;}
                NSString *body=str(event,@"eventMessage");
                if(!body.length)return true;
                if(!source){
                    if(sensitiveBody(body)){@synchronized(filterLock){omitted++;}return true;}
                    if(containsReference(body,tags))source=@"TWEAK_REFERENCE";
                    else if(runtime){
                        NSString *sender=normalizedImage(str(event,@"sender"));
                        BOOL important=[@[@"ERROR",@"FAULT"] containsObject:level];
                        BOOL ui=[@[@"uikitcore",@"uikit",@"quartzcore",@"coreanimation",@"controlcenterui",@"controlcenterservices",@"springboard",@"springboardhome",@"preferences",@"frontboard",@"frontboardservices"] containsObject:sender];
                        if(important || (ui && ![level isEqual:@"DEBUG"]))source=@"HOST_CONTEXT";
                        else {@synchronized(filterLock){omitted++;}return true;}
                    }
                    else if(broad || uiErrorContext(event,level))source=@"HOST_CONTEXT";
                    else {@synchronized(filterLock){omitted++;}return true;}
                    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
                    @synchronized(filterLock){
                        NSString *fingerprint=[NSString stringWithFormat:@"%@|%@|%@",str(event,@"sender"),str(event,@"category"),body];
                        if(fingerprint.length>1000)fingerprint=[fingerprint substringToIndex:1000];
                        NSNumber *previous=recent[fingerprint];
                        if((!broad || runtime) && [source isEqual:@"HOST_CONTEXT"] && previous && now-previous.doubleValue<3){repeats++;return true;}
                        if(recent.count>=256)[recent removeAllObjects]; recent[fingerprint]=@(now);
                        if(now-contextWindow>=1){contextWindow=now;contextCount=0;}
                        if([source isEqual:@"HOST_CONTEXT"] && ++contextCount>(runtime?40:(deep?400:(broad?120:8)))){omitted++;return true;}
                    }
                }
                if((tweak || deep) && (sensitiveBody(body) || sensitiveContext(event))){@synchronized(filterLock){omitted++;}return true;}
                @synchronized(filterLock){
                    if([source isEqual:@"TWEAK_REFERENCE"])references++;
                    else if([source isEqual:@"HOST_CONTEXT"])context++;
                    else direct++;
                }
                NSString *line=[NSString stringWithFormat:@"[%@] [%@] [%@] %@(%@) / %@ [%@:%@] %@",value(event,@"timestamp")?:NSDate.date,source,level,str(event,@"process"),value(event,@"processID")?:@0,str(event,@"sender"),str(event,@"subsystem"),str(event,@"category"),body];
                if(deep){NSString *uuid=uuidString(value(event,@"senderImageUUID"));if(!uuid.length)uuid=uuidString(value(event,@"imageUUID")); NSString *senderPath=str(event,@"senderImagePath"); if(uuid.length || senderPath.length)line=[line stringByAppendingFormat:@"\n  [image=%@ uuid=%@]",senderPath.lastPathComponent,uuid];}
                emit(@"log",line);
            } @catch(__unused NSException *ex) { @synchronized(filterLock){decodeErrors++;} }
        }
        return true;
    });
    if(!stream){if(verbose){emit(@"status",@"Verbose stream unavailable; retrying standard mode");char *args[]={argv[0],argv[1],argv[2],argv[3],argv[4],argv[5],"standard",NULL};execv(argv[0],args);}emit(@"error",@"Could not create log stream");return 3;}
    events(stream,^(__unused NLCStream s,uint32_t event){
        emit(@"status",[NSString stringWithFormat:@"Log service event: %u",event]);
        if(event==1)emit(@"ready",@"Live stream connected; waiting for matching entries");
        else if(event==2 || event==3){if(verbose){emit(@"status",@"Verbose stream rejected; retrying standard mode");char *args[]={argv[0],argv[1],argv[2],argv[3],argv[4],argv[5],"standard",NULL};execv(argv[0],args);}emit(@"error",event==3?@"Logging service rejected the helper stream":@"Logging service stopped the stream");exit(4);}
    });
    emit(@"status",@"Signed log worker started");
    resume(stream);
    dispatch_source_t watchdog=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
    dispatch_source_set_timer(watchdog,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),NSEC_PER_SEC,NSEC_PER_SEC/4);
    __block unsigned ticks=0;
    dispatch_source_set_event_handler(watchdog,^{if(getppid()!=parent || ++ticks>910)exit(0); if(ticks%2==0){
        NSString *summary;NSUInteger n=0;
        @synchronized(filterLock){n=valid;summary=[NSString stringWithFormat:@"Worker: callbacks=%lu; valid=%lu; host matches=%lu; direct=%lu; references=%lu; context=%lu; omitted=%lu; duplicates=%lu; decode errors=%lu",(unsigned long)callbacks,(unsigned long)valid,(unsigned long)hostSeen,(unsigned long)direct,(unsigned long)references,(unsigned long)context,(unsigned long)omitted,(unsigned long)repeats,(unsigned long)decodeErrors];}
        emit(@"stats",summary);
        if((tweak || deep) && ticks==4 && n==0 && verbose){
            emit(@"status",@"No log events in verbose mode; restarting with standard stream flags");
            char *args[]={argv[0],argv[1],argv[2],argv[3],argv[4],argv[5],"standard",NULL};execv(argv[0],args);
            emit(@"error",@"Standard stream restart failed");exit(5);
        }
    }});
    dispatch_resume(watchdog);
    dispatch_main();
}}
