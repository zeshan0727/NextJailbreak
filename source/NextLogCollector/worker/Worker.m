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
    if(message.length>2500)message=[message substringToIndex:2500];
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
static NSString *attribution(NSString *kind,NSString *path,NSString *image,NSSet *uuids,NSString *host,id event) {
    NSString *actual=str(event,@"processImagePath");
    if([kind isEqual:@"app"]){
        NSString *suffix=[NSString stringWithFormat:@"/%@/%@",path.stringByDeletingLastPathComponent.lastPathComponent,image];
        return ([actual isEqual:path]||[actual hasSuffix:suffix])?@"APP":nil;
    }
    NSString *name=normalizedImage(image);
    for(NSString *key in @[@"senderImagePath",@"sender",@"imagePath",@"imageName"]){
        if([normalizedImage(str(event,key)) isEqual:name])return @"TWEAK_IMAGE";
    }
    for(NSString *key in @[@"senderImageUUID",@"imageUUID"]){
        NSString *uuid=uuidString(value(event,key));
        if(uuid.length && [uuids containsObject:uuid])return @"TWEAK_UUID";
    }
    if(namedToken(str(event,@"subsystem"),name)||namedToken(str(event,@"category"),name))return @"TWEAK_TAG";
    if(host.length && [actual.lastPathComponent isEqual:host])return @"HOST_CONTEXT";
    return nil;
}
int main(int argc,char **argv) { @autoreleasepool {
    if(argc!=5 && argc!=6)return 64;
    outputLock=[NSObject new];
    NSString *kind=[NSString stringWithUTF8String:argv[1]],*path=[NSString stringWithUTF8String:argv[2]],*image=[NSString stringWithUTF8String:argv[3]];
    if(!kind || !path.length || !image.length || ![@[@"app",@"tweak"] containsObject:kind])return 64;
    NSString *host=[NSString stringWithUTF8String:argv[4]] ?: @"";
    BOOL tweak=[kind isEqual:@"tweak"];
    if(!tweak)host=@"";
    NSSet *uuids=tweak?imageUUIDs(path):[NSSet set];
    BOOL verbose=tweak && argc==5;
    if(tweak)emit(@"status",[NSString stringWithFormat:@"Tweak matching: name, %lu image UUID(s), log tags; host context: %@",(unsigned long)uuids.count,host.length?host:@"off"]);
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
            if(error || !e || (e->type!=0x0400 && e->type!=0x0480))return true;
            @try {
                id event=[[cls alloc] initWithEntry:e];
                if(!event)return true;
                NSString *source=attribution(kind,path,image,uuids,host,event);
                if(!source)return true;
                NSString *body=str(event,@"eventMessage");
                if(!body.length)return true;
                NSString *line=[NSString stringWithFormat:@"[%@] [%@] %@(%@) / %@ [%@:%@] %@",value(event,@"timestamp")?:NSDate.date,source,str(event,@"process"),value(event,@"processID")?:@0,str(event,@"sender"),str(event,@"subsystem"),str(event,@"category"),body];
                emit(@"log",line);
            } @catch(__unused NSException *ex) {}
        }
        return true;
    });
    if(!stream){if(verbose){emit(@"status",@"Verbose stream unavailable; retrying standard mode");char *args[]={argv[0],argv[1],argv[2],argv[3],argv[4],"standard",NULL};execv(argv[0],args);}emit(@"error",@"Could not create log stream");return 3;}
    events(stream,^(__unused NLCStream s,uint32_t event){
        if(event==1)emit(@"ready",@"Live stream connected; waiting for matching entries");
        else if(event==2 || event==3){if(verbose){emit(@"status",@"Verbose stream rejected; retrying standard mode");char *args[]={argv[0],argv[1],argv[2],argv[3],argv[4],"standard",NULL};execv(argv[0],args);}emit(@"error",event==3?@"Logging service rejected the helper stream":@"Logging service stopped the stream");exit(4);}
    });
    emit(@"status",@"Signed log worker started");
    resume(stream);
    dispatch_source_t watchdog=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
    dispatch_source_set_timer(watchdog,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),NSEC_PER_SEC,NSEC_PER_SEC/4);
    __block unsigned ticks=0;
    dispatch_source_set_event_handler(watchdog,^{if(getppid()!=parent || ++ticks>910)exit(0);});
    dispatch_resume(watchdog);
    dispatch_main();
}}
