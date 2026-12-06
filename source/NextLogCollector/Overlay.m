#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <sys/time.h>
#import <math.h>
#import <os/log.h>
#import "Shared.h"

// Minimal private LoggingSupport ABI declarations; resolved at runtime.
// Layout based on the publicly documented reverse-engineered ActivityStream SPI.
// Do not request historical, private, or promiscuous log content.
typedef struct {
    uint64_t traceID, timestamp, thread;
    const uint8_t *imageUUID;
    const char *imagePath;
    struct timeval time;
    struct timezone timezone;
    uint32_t offset;
    const char *format;
    const uint8_t *buffer;
    size_t bufferSize;
    const uint8_t *privateData;
    size_t privateSize;
    const char *subsystem, *category;
} NLCMessage;
typedef struct {
    uint32_t type;
    pid_t pid;
    uint64_t procID;
    const uint8_t *procUUID;
    const char *procPath;
    uint64_t activityID, parentID;
    NLCMessage message;
} NLCEntry;
typedef void *NLCStream;
typedef bool (^NLCStreamBlock)(NLCEntry *,int);
typedef void (^NLCEventBlock)(NLCStream,uint32_t);
static NLCStream (*streamCreate)(pid_t,uint32_t,NLCStreamBlock);
static void (*streamResume)(NLCStream);
static void (*streamCancel)(NLCStream);
static void (*streamEvents)(NLCStream,NLCEventBlock);
static char *(*formatLog)(NLCMessage *);
static BOOL NLCLoadSPI(void) {
    if(streamCreate && streamResume && streamCancel && streamEvents && formatLog) return YES;
    void *lib=dlopen("/System/Library/PrivateFrameworks/LoggingSupport.framework/LoggingSupport",RTLD_LAZY | RTLD_LOCAL);
    if(!lib) return NO;
    streamCreate=dlsym(lib,"os_activity_stream_for_pid");
    streamResume=dlsym(lib,"os_activity_stream_resume");
    streamCancel=dlsym(lib,"os_activity_stream_cancel");
    streamEvents=dlsym(lib,"os_activity_stream_set_event_handler");
    formatLog=dlsym(lib,"os_log_copy_formatted_message");
    return streamCreate && streamResume && streamCancel && streamEvents && formatLog;
}
static NSString *NLCString(const char *s) { if(!s)return @""; return [NSString stringWithUTF8String:s] ?: @""; }
static BOOL NLCMatch(NSDictionary *target,NLCEntry *e) {
    if(e->type!=0x0400 && e->type!=0x0480) return NO;
    NSString *kind=target[@"kind"], *image=target[@"image"];
    if([kind isEqual:@"tweak"]) {
        return [NLCString(e->message.imagePath).lastPathComponent isEqualToString:image];
    }
    NSString *path=NLCString(e->procPath);
    NSString *wanted=target[@"path"];
    if([path isEqualToString:wanted]) return YES;
    // /private/var and /var aliases may differ. Require the same app-bundle suffix.
    NSString *suffix=[NSString stringWithFormat:@"/%@/%@",wanted.stringByDeletingLastPathComponent.lastPathComponent,image];
    return [path hasSuffix:suffix];
}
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
@property(nonatomic) NSUInteger bytes;
@property(nonatomic) NSTimeInterval started;
@property(nonatomic) NSTimeInterval lastHeartbeat;
@property(nonatomic) NLCStream stream;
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
    self.tail=[NSMutableArray array]; self.token=-1;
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
    self.target=[t copy]; self.lines=0; self.bytes=0; self.dropped=0; self.minimized=NO; self.expandedHeight=260;
    self.started=NSDate.date.timeIntervalSince1970;
    self.session=NSUUID.UUID.UUIDString;
    self.pending=[NSMutableArray array]; [self.tail removeAllObjects];
    NSString *name=[[t[@"name"] componentsSeparatedByCharactersInSet:[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"] invertedSet]] componentsJoinedByString:@"_"];
    if(name.length>65) name=[name substringToIndex:65];
    NSDateFormatter *date=[NSDateFormatter new]; date.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; date.dateFormat=@"yyyyMMdd-HHmmss";
    NSString *f=[NSString stringWithFormat:@"%@-%@-%@.log",name,[date stringFromDate:NSDate.date],[self.session substringToIndex:8]];
    NSString *path=[NLCPath(@"Saved") stringByAppendingPathComponent:f];
    if(![NSFileManager.defaultManager createFileAtPath:path contents:nil attributes:@{NSFilePosixPermissions:@0600}]){ self.status=@"Cannot create log file"; [self publish]; return; }
    self.file=[NSFileHandle fileHandleForWritingAtPath:path];
    if(!self.file){ self.status=@"Cannot open log file"; [self publish]; return; }
    self.active=YES; self.status=@"Starting log stream…";
    [self write:[NSString stringWithFormat:@"Next Log Collector 0.1.0\nTarget: %@ (%@)\nStarted: %@\nSelected-target unified logs; private data not requested.\n\n",t[@"name"],t[@"kind"],NSDate.date]];
    [self showWindow]; [self publish];
    if(!NLCLoadSPI()){[self finish:@"LoggingSupport SPI unavailable"];return;}
    NSMutableArray *queue=self.pending;
    __weak typeof(self) weak=self; NSString *session=self.session;
    self.stream=streamCreate(-1,0x80|0x100|0x20,^bool(NLCEntry *e,int err){
        @autoreleasepool {
            if(!e || err || !NLCMatch(t,e))return true;
            // Filter before decoding; do not request or access privdata.
            @synchronized(queue) { if(queue.count>=400) return true; }
            char *msg=formatLog(&e->message);
            NSString *body=NLCString(msg); if(msg)free(msg);
            if(!body.length) body=NLCString(e->message.format);
            if(body.length>3500)body=[body substringToIndex:3500];
            NSString *line=[NSString stringWithFormat:@"[%@] %@(%d) / %@ [%@:%@] %@",
                NSDate.date,NLCString(e->procPath).lastPathComponent,e->pid,
                NLCString(e->message.imagePath).lastPathComponent,NLCString(e->message.subsystem),NLCString(e->message.category),body];
            @synchronized(queue) { if(queue.count<400) [queue addObject:line]; }
        }
        return true;
    });
    if(!self.stream){[self finish:@"Could not open unified log stream"];return;}
    streamEvents(self.stream,^(NLCStream s,uint32_t event){
        dispatch_async(dispatch_get_main_queue(),^{
            NLCOverlay *o=weak;
            if(!o.active || ![o.session isEqual:session] || s!=o.stream)return;
            if(event==1){o.status=@"Recording • waiting for target logs"; [o publish];}
            if(event==2 || event==3)[o finish:event==3?@"Log stream failed (permissions or SPI)":@"Log stream ended"];
        });
    });
    streamResume(self.stream);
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
    [self.tail addObjectsFromArray:batch];
    if(self.tail.count>120)[self.tail removeObjectsInRange:NSMakeRange(0,self.tail.count-120)];
    self.status=[NSString stringWithFormat:@"Recording • %lu logs",(unsigned long)self.lines];
    if(!self.minimized) {self.console.text=[self.tail componentsJoinedByString:@"\n\n"]; if(self.console.text.length)[self.console scrollRangeToVisible:NSMakeRange(self.console.text.length-1,1)];}
}
- (void)finish:(NSString *)reason {
    if(!self.active)return;
    self.active=NO;
    if(self.stream){NLCStream s=self.stream; self.stream=NULL; streamCancel(s);}
    [self drain];
    [self write:[NSString stringWithFormat:@"\nStopped: %@\nReason: %@\nCaptured: %lu entries\n",NSDate.date,reason,(unsigned long)self.lines]];
    @try {[self.file synchronizeFile]; [self.file closeFile];} @catch(__unused NSException *e){}
    self.file=nil; self.window.hidden=YES; self.window=nil; self.console=nil; self.heading=nil; self.collapse=nil; self.handle=nil;
    self.status=[NSString stringWithFormat:@"%@ • %lu saved",reason,(unsigned long)self.lines]; [self publish];
}
- (void)tick {
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    if(now-self.lastHeartbeat>1.5){[self command]; [self publish];}
    if(!self.active)return;
    if(NLCLocked()){[self finish:@"Stopped on device lock"];return;}
    [self drain];
    self.heading.text=[NSString stringWithFormat:@"● %@ · %lu",self.target[@"name"],(unsigned long)self.lines];
    if(now-self.started>900 || self.bytes>=10*1024*1024) [self finish:@"Session limit reached"];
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
    self.heading=[UILabel new]; self.heading.text=@"● Next Logs"; self.heading.textColor=UIColor.systemGreenColor; self.heading.font=[UIFont boldSystemFontOfSize:13]; self.heading.lineBreakMode=NSLineBreakByTruncatingTail; self.heading.userInteractionEnabled=YES;
    [self.heading addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(move:)]];
    self.collapse=[self button:@"−" action:@selector(minimize)]; [self.collapse setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    UIButton *stop=[self button:@"Stop" action:@selector(stopButton)]; [stop setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
    self.console=[UITextView new]; self.console.backgroundColor=UIColor.clearColor; self.console.textColor=[UIColor colorWithWhite:0.92 alpha:1]; self.console.font=[UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular]; self.console.editable=NO; self.console.text=@"Waiting for matching logs…";
    self.handle=[UILabel new]; self.handle.text=@"◢"; self.handle.textColor=UIColor.lightGrayColor; self.handle.textAlignment=NSTextAlignmentRight; self.handle.userInteractionEnabled=YES;
    [self.handle addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(resize:)]];
    for(UIView *x in @[self.heading,self.collapse,stop,self.console,self.handle]){x.translatesAutoresizingMaskIntoConstraints=NO; [v addSubview:x];}
    [NSLayoutConstraint activateConstraints:@[
        [self.heading.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:12],[self.heading.topAnchor constraintEqualToAnchor:v.topAnchor],[self.heading.heightAnchor constraintEqualToConstant:40],
        [stop.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-8],[stop.topAnchor constraintEqualToAnchor:v.topAnchor],[stop.widthAnchor constraintEqualToConstant:54],[stop.heightAnchor constraintEqualToConstant:40],
        [self.collapse.trailingAnchor constraintEqualToAnchor:stop.leadingAnchor],[self.collapse.widthAnchor constraintEqualToConstant:38],[self.collapse.heightAnchor constraintEqualToConstant:40],[self.collapse.topAnchor constraintEqualToAnchor:v.topAnchor],
        [self.heading.trailingAnchor constraintEqualToAnchor:self.collapse.leadingAnchor constant:-5],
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
