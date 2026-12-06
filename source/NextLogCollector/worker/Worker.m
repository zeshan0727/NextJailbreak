#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <unistd.h>
#import <signal.h>
#import <os/log.h>
#import <objc/message.h>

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
static BOOL match(NSString *kind,NSString *path,NSString *image,id event) {
    if([kind isEqual:@"tweak"])return [str(event,@"senderImagePath").lastPathComponent isEqual:image] || [str(event,@"sender") isEqual:image];
    NSString *actual=str(event,@"processImagePath");
    NSString *suffix=[NSString stringWithFormat:@"/%@/%@",path.stringByDeletingLastPathComponent.lastPathComponent,image];
    return [actual isEqual:path] || [actual hasSuffix:suffix];
}
int main(int argc,char **argv) { @autoreleasepool {
    if(argc!=4)return 64;
    outputLock=[NSObject new];
    NSString *kind=[NSString stringWithUTF8String:argv[1]],*path=[NSString stringWithUTF8String:argv[2]],*image=[NSString stringWithUTF8String:argv[3]];
    if(!kind || !path.length || !image.length || ![@[@"app",@"tweak"] containsObject:kind])return 64;
    pid_t parent=getppid();
    if(parent<=1)return 64;
    void *lib=dlopen("/System/Library/PrivateFrameworks/LoggingSupport.framework/LoggingSupport",RTLD_NOW|RTLD_LOCAL);
    if(!lib){emit(@"error",@"LoggingSupport load failed");return 1;}
    NLCStream (*create)(pid_t,uint32_t,NLCBlock)=dlsym(lib,"os_activity_stream_for_pid");
    void (*resume)(NLCStream)=dlsym(lib,"os_activity_stream_resume");
    void (*events)(NLCStream,NLCEvent)=dlsym(lib,"os_activity_stream_set_event_handler");
    Class cls=NSClassFromString(@"OSActivityLogMessageEvent");
    if(!create || !resume || !events || !cls || ![cls instancesRespondToSelector:@selector(initWithEntry:)]) {emit(@"error",@"LoggingSupport required API unavailable");return 2;}
    NLCStream stream=create(-1,0,^bool(NLCEntry *e,int error){
        @autoreleasepool {
            if(error || !e || (e->type!=0x0400 && e->type!=0x0480))return true;
            @try {
                id event=[[cls alloc] initWithEntry:e];
                if(!event || !match(kind,path,image,event))return true;
                NSString *body=str(event,@"eventMessage");
                if(!body.length)return true;
                NSString *line=[NSString stringWithFormat:@"[%@] %@(%@) / %@ [%@:%@] %@",value(event,@"timestamp")?:NSDate.date,str(event,@"process"),value(event,@"processID")?:@0,str(event,@"sender"),str(event,@"subsystem"),str(event,@"category"),body];
                emit(@"log",line);
            } @catch(__unused NSException *ex) {}
        }
        return true;
    });
    if(!stream){emit(@"error",@"Could not create log stream");return 3;}
    events(stream,^(__unused NLCStream s,uint32_t event){
        if(event==1)emit(@"ready",@"Live stream connected; waiting for matching entries");
        else if(event==2 || event==3){emit(@"error",event==3?@"Logging service rejected the helper stream":@"Logging service stopped the stream");exit(4);}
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
