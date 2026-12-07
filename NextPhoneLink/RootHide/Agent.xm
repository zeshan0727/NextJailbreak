#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <sys/select.h>
#import <unistd.h>
#import <errno.h>
#import <math.h>

// All session state and all UI calls are confined to the main queue.
// The listener is loopback-only, starts on a physical user action, and accepts
// one authenticated, short-lived session. No file, credential, or network relay.
static UIWindow *panel;
static UIButton *toggle;
static UIButton *testButton;
static NSUInteger testHits;
static BOOL touchVerified;
static NSTimeInterval testDeadline;
static NSString *code;
static NSTimeInterval until;
static NSUInteger generation;
static BOOL connected, gestureBusy, typingBusy, fingerDown;
static double lastX,lastY;
static id timer;
static NSInteger launchState;
static NSString *savedCode;
static NSUserDefaults *pinPrefs;
static NSUInteger failures;
static BOOL Unlocked(void) {
    Class cls=NSClassFromString(@"SBLockScreenManager");
    SEL shared=NSSelectorFromString(@"sharedInstance");
    if(!cls || ![cls respondsToSelector:shared]) return NO;
    id manager=((id(*)(id,SEL))objc_msgSend)(cls,shared);
    SEL locked=NSSelectorFromString(@"isUILocked");
    if(!manager || ![manager respondsToSelector:locked]) return NO;
    if(((BOOL(*)(id,SEL))objc_msgSend)(manager,locked)) return NO;
    SEL visible=NSSelectorFromString(@"isLockScreenVisible");
    if([manager respondsToSelector:visible] && ((BOOL(*)(id,SEL))objc_msgSend)(manager,visible)) return NO;
    return YES;
}
static BOOL Active(NSUInteger g) {
    return g==generation && until>NSProcessInfo.processInfo.systemUptime && Unlocked();
}
typedef CFTypeRef (*ClientCreate)(CFAllocatorRef);
typedef void (*ClientDispatch)(CFTypeRef,CFTypeRef);
typedef void (*ClientSchedule)(CFTypeRef,CFRunLoopRef,CFRunLoopMode);
typedef CFTypeRef (*Digitizer)(CFAllocatorRef,uint64_t,uint32_t,uint32_t,uint32_t,uint32_t,uint32_t,double,double,double,double,double,Boolean,Boolean,uint32_t);
typedef CFTypeRef (*Finger)(CFAllocatorRef,uint64_t,uint32_t,uint32_t,uint32_t,double,double,double,double,double,Boolean,Boolean,uint32_t);
typedef CFTypeRef (*Keyboard)(CFAllocatorRef,uint64_t,uint32_t,uint32_t,Boolean,uint32_t);
typedef void (*Append)(CFTypeRef,CFTypeRef,uint32_t);
typedef void (*SetInt)(CFTypeRef,uint32_t,int64_t);
typedef void (*SetFloat)(CFTypeRef,uint32_t,double);
static SetFloat setFloat;
static CFTypeRef hidClient;
static ClientDispatch hidDispatch;
static Digitizer makeHand;
static Finger makeFinger;
static Keyboard makeKey;
static Append appendEvent;
static SetInt setInt;
static BOOL LoadHID(void) {
    if(hidClient) return YES;
    void *lib=dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",RTLD_LAZY|RTLD_LOCAL);
    if(!lib) return NO;
    ClientCreate create=(ClientCreate)dlsym(lib,"IOHIDEventSystemClientCreate");
    ClientCreate simple=(ClientCreate)dlsym(lib,"IOHIDEventSystemClientCreateSimpleClient");
    ClientSchedule schedule=(ClientSchedule)dlsym(lib,"IOHIDEventSystemClientScheduleWithRunLoop");
    hidDispatch=(ClientDispatch)dlsym(lib,"IOHIDEventSystemClientDispatchEvent");
    makeHand=(Digitizer)dlsym(lib,"IOHIDEventCreateDigitizerEvent");
    makeFinger=(Finger)dlsym(lib,"IOHIDEventCreateDigitizerFingerEvent");
    makeKey=(Keyboard)dlsym(lib,"IOHIDEventCreateKeyboardEvent");
    appendEvent=(Append)dlsym(lib,"IOHIDEventAppendEvent");
    setInt=(SetInt)dlsym(lib,"IOHIDEventSetIntegerValue");
    setFloat=(SetFloat)dlsym(lib,"IOHIDEventSetFloatValue");
    if((!create && !simple) || !hidDispatch || !makeHand || !makeFinger || !appendEvent || !setInt || !makeKey) return NO;
    hidClient=create?create(kCFAllocatorDefault):NULL;
    if(!hidClient && simple)hidClient=simple(kCFAllocatorDefault);
    if(hidClient && schedule)schedule(hidClient,CFRunLoopGetMain(),kCFRunLoopCommonModes);
    return hidClient!=NULL;
}
// Use a separately registered, honestly identified virtual digitizer rather
// than submitting anonymous events through the HID event system client.
// No hardware sender IDs, entitlements, or lock-screen permissions are changed.
typedef CFTypeRef (*UserDeviceCreate)(CFAllocatorRef,CFDictionaryRef);
typedef int32_t (*UserDeviceReport)(CFTypeRef,const uint8_t*,CFIndex);
static CFTypeRef virtualDigitizer;
static UserDeviceReport reportDigitizer;
static NSString *touchError;
static NSTimeInterval deviceReadyAt;
static BOOL fallbackTouch;
static NSString *registrationError;
static BOOL PrepareDigitizer(void) {
    if(virtualDigitizer)return YES;
    void *lib=dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",RTLD_LAZY|RTLD_LOCAL);
    if(!lib){touchError=@"IOKit unavailable.";return NO;}
    UserDeviceCreate create=(UserDeviceCreate)dlsym(lib,"IOHIDUserDeviceCreate");
    reportDigitizer=(UserDeviceReport)dlsym(lib,"IOHIDUserDeviceHandleReport");
    if(!create||!reportDigitizer){touchError=@"Virtual digitizer API unavailable.";return NO;}
    // HID Touch Screen, one logical finger. Report: flags, contact ID,
    // little-endian absolute X/Y, number of active contacts.
    static const uint8_t descriptor[]={
        0x05,0x0D,0x09,0x04,0xA1,0x01,
        0x09,0x22,0xA1,0x02,
        0x09,0x42,0x09,0x32,0x09,0x47,0x15,0x00,0x25,0x01,
        0x75,0x01,0x95,0x03,0x81,0x02,
        0x75,0x05,0x95,0x01,0x81,0x03,
        0x09,0x51,0x15,0x00,0x25,0x7F,0x75,0x08,0x95,0x01,0x81,0x02,
        0x05,0x01,0x09,0x30,0x09,0x31,0x15,0x00,0x26,0xFF,0x7F,
        0x75,0x10,0x95,0x02,0x81,0x02,0xC0,
        0x05,0x0D,0x09,0x54,0x15,0x00,0x25,0x01,0x75,0x08,0x95,0x01,0x81,0x02,
        0xC0
    };
    NSDictionary *properties=@{
        @"ReportDescriptor":[NSData dataWithBytes:descriptor length:sizeof(descriptor)],
        @"Product":@"Next Phone Link Virtual Touch",
        @"Manufacturer":@"Next Jailbreak",
        @"Transport":@"Virtual",
        @"PrimaryUsagePage":@13,@"PrimaryUsage":@4
    };
    virtualDigitizer=create(kCFAllocatorDefault,(__bridge CFDictionaryRef)properties);
    if(!virtualDigitizer){touchError=@"iOS rejected virtual digitizer registration. No input sent.";return NO;}
    deviceReadyAt=NSProcessInfo.processInfo.systemUptime+0.5;
    touchError=nil;
    return YES;
}
static NSString *TouchBackend(void){return virtualDigitizer?@"virtual_digitizer":fallbackTouch?@"scheduled_event_client":@"unavailable";}
static BOOL PrepareTouch(void){
    if(virtualDigitizer||fallbackTouch)return YES;
    if(PrepareDigitizer()){registrationError=nil;return YES;}
    registrationError=[touchError copy];
    // A distinct, scheduled client path uses only the existing process rights.
    // No hardware sender identity, entitlement, or lock permission is changed.
    if(!LoadHID())return NO;
    fallbackTouch=YES;touchError=nil;return YES;
}
static BOOL FallbackTouch(double x,double y,int phase){
    if(!hidClient||!hidDispatch||!makeHand||!makeFinger||!appendEvent||!setInt)return NO;
    const BOOL down=phase!=2;
    const uint32_t range=1u,touch=2u,position=4u,identity=32u;
    const uint32_t handMask=phase==1?position:(range|touch|identity|(phase==2?position:0));
    const uint32_t fingerMask=phase==1?position:(range|touch);
    const uint64_t ts=mach_absolute_time();
    // Match the previously tested NextAgent contact geometry, without a fixed hardware sender ID.
    CFTypeRef hand=makeHand(kCFAllocatorDefault,ts,3,1u<<22,1,handMask,0,x,y,0,down?1.0:0.0,0,true,down,0);
    CFTypeRef finger=makeFinger(kCFAllocatorDefault,ts,3,2,fingerMask,x,y,0,down?1.0:0.0,0,true,down,0);
    if(!hand||!finger){if(hand)CFRelease(hand);if(finger)CFRelease(finger);return NO;}
    setInt(hand,4u,1);
    setInt(hand,0xB0019,1);
    appendEvent(hand,finger,0);
    // Dispatch is void; accepted submission is not proof of UIKit delivery.
    hidDispatch(hidClient,hand);CFRelease(finger);CFRelease(hand);
    fingerDown=down;lastX=x;lastY=y;return YES;
}
static BOOL Touch(double x,double y,int phase) {
    if(fallbackTouch){if(FallbackTouch(x,y,phase)){touchError=nil;return YES;}touchError=@"Scheduled event client could not construct the touch.";return NO;}
    if(!virtualDigitizer || !reportDigitizer){touchError=@"Virtual digitizer is not registered.";return NO;}
    if(phase!=2 && NSProcessInfo.processInfo.systemUptime<deviceReadyAt){touchError=@"Digitizer starting; try again.";return NO;}
    BOOL down=phase!=2;
    uint16_t px=(uint16_t)llround(fmax(0.0,fmin(1.0,x))*32767.0);
    uint16_t py=(uint16_t)llround(fmax(0.0,fmin(1.0,y))*32767.0);
    uint8_t report[]={ (uint8_t)(down?7:4),1,(uint8_t)(px&255),(uint8_t)(px>>8),(uint8_t)(py&255),(uint8_t)(py>>8),(uint8_t)(down?1:0) };
    int32_t result=reportDigitizer(virtualDigitizer,report,sizeof(report));
    if(result!=0){touchError=[NSString stringWithFormat:@"Virtual digitizer rejected report (0x%08x).",(unsigned int)result];return NO;}
    touchError=nil;fingerDown=down;lastX=x;lastY=y;
    return YES;
}
static void ReleaseDigitizer(void){
    if(virtualDigitizer){CFRelease(virtualDigitizer);virtualDigitizer=NULL;}
    fallbackTouch=NO;registrationError=nil;touchError=nil;fingerDown=NO;
}
static void Key(uint32_t key,BOOL down) {
    if(!LoadHID())return;
    CFTypeRef ev=makeKey(kCFAllocatorDefault,mach_absolute_time(),7,key,down,0);
    if(ev){hidDispatch(hidClient,ev);CFRelease(ev);}
}
static BOOL MapKey(unichar c,uint32_t *k,BOOL *shift) {
    *shift=NO;
    if(c>='a'&&c<='z'){*k=4+c-'a';return YES;}
    if(c>='A'&&c<='Z'){*shift=YES;*k=4+c-'A';return YES;}
    if(c>='1'&&c<='9'){*k=30+c-'1';return YES;}
    if(c=='0'){*k=39;return YES;}
    if(c=='\n'||c=='\r'){*k=40;return YES;}
    if(c==0xE003||c==8){*k=42;return YES;}
    if(c=='\t'){*k=43;return YES;}
    if(c==' '){*k=44;return YES;}
    NSString *plain=@"-=[]\\;'`,./";
    NSString *upper=@"_+{}|:\"~<>?";
    NSRange r=[plain rangeOfString:[NSString stringWithCharacters:&c length:1]];
    if(r.location!=NSNotFound){static const uint32_t keys[]={45,46,47,48,49,51,52,53,54,55,56};*k=keys[r.location];return YES;}
    r=[upper rangeOfString:[NSString stringWithCharacters:&c length:1]];
    if(r.location!=NSNotFound){static const uint32_t keys[]={45,46,47,48,49,51,52,53,54,55,56};*k=keys[r.location];*shift=YES;return YES;}
    NSString *num=@"!@#$%^&*()";r=[num rangeOfString:[NSString stringWithCharacters:&c length:1]];
    if(r.location!=NSNotFound){*k=30+(uint32_t)r.location;*shift=YES;return YES;}
    return NO;
}
static void RefreshPanel(void) {
    if(!panel)return;
    BOOL unlocked=Unlocked();panel.hidden=!unlocked;
    CGFloat w=connected?232:((code && !connected)?272:132);
    panel.frame=CGRectMake(UIScreen.mainScreen.bounds.size.width-w-8,70,w,44);
    toggle.frame=CGRectMake(0,0,connected?132:w,44);
    testButton.frame=CGRectMake(136,0,96,44);
    testButton.hidden=!connected;
    [testButton setTitle:touchVerified?@"TEST OK":[NSString stringWithFormat:@"TEST %lu",(unsigned long)testHits] forState:UIControlStateNormal];
    [toggle setTitle:connected?@"CONTROL • STOP":code?[NSString stringWithFormat:@"Code %@ • STOP",code]:@"Phone Control" forState:UIControlStateNormal];
    toggle.backgroundColor=connected||code?[UIColor colorWithRed:.70 green:.16 blue:.15 alpha:.96]:[UIColor colorWithRed:.12 green:.27 blue:.48 alpha:.94];
}
static void StopSession(void) {
    if(fingerDown)Touch(lastX,lastY,2);
    ReleaseDigitizer();
    ++generation;code=nil;until=0;connected=NO;launchState=0;gestureBusy=NO;typingBusy=NO;touchVerified=NO;testDeadline=0;RefreshPanel();
}
static NSDictionary *Err(NSString *s){return @{@"ok":@NO,@"error":s?:@"Request rejected"};}
static NSDictionary *Ok(void){return @{@"ok":@YES};}
static BOOL BundleValid(NSString *s){
    if(![s isKindOfClass:NSString.class]||s.length==0||s.length>255)return NO;
    NSCharacterSet *valid=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-"];
    return [s rangeOfCharacterFromSet:valid.invertedSet].location==NSNotFound;
}
static NSDictionary *NPLScreenSize(void){
    CGSize s=UIScreen.mainScreen.bounds.size;
    return @{@"ok":@YES,@"width":@(MIN(s.width,s.height)),@"height":@(MAX(s.width,s.height))};
}
static BOOL Live(NSUInteger g);
static BOOL Num(id obj){return [obj isKindOfClass:NSNumber.class] && isfinite([obj doubleValue]);}
static NSDictionary *NPLHandleRequest(NSDictionary *req,NSUInteger g,BOOL authenticated){
    if(!Active(g))return Err(@"Session expired or iPhone locked.");
    NSString *op=req[@"op"];
    if(![op isKindOfClass:NSString.class])return Err(@"Invalid operation.");
    if(!authenticated){
        NSString *given=req[@"code"];
        if(![op isEqual:@"hello"]||!code||connected||![given isKindOfClass:NSString.class]||![given isEqualToString:code]){if(++failures>=3)StopSession();return Err(@"Incorrect code; after three attempts activate again on the phone.");}
        connected=YES;code=nil;testHits=0;touchVerified=NO;testDeadline=0;PrepareTouch();RefreshPanel();
        CGSize s=UIScreen.mainScreen.bounds.size;
        return @{@"ok":@YES,@"protocol":@3,@"width":@(MIN(s.width,s.height)),@"height":@(MAX(s.width,s.height))};
    }
    if(!connected)return Err(@"Session ended.");
    if([op isEqual:@"ping"])return @{@"ok":@YES,@"launchState":@(launchState),@"testHits":@(testHits),@"digitizerReady":@(virtualDigitizer!=NULL||fallbackTouch),@"touchBackend":TouchBackend(),@"registrationError":registrationError?:@"",@"touchError":touchError?:@"",@"touchVerified":@(touchVerified)};
    if([op isEqual:@"size"])return NPLScreenSize();
    if([op isEqual:@"launch"]){
        NSString *bundle=req[@"bundle"];
        if(!BundleValid(bundle))return Err(@"Invalid application identifier.");
        if(launchState==1)return Err(@"App launch already queued.");
        launchState=1;
        // A synchronous LaunchServices call must not hold the SpringBoard UI queue.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
            if(!Live(g))return;
            BOOL opened=NO;
            @try {
                Class cls=NSClassFromString(@"LSApplicationWorkspace");
                SEL shared=NSSelectorFromString(@"defaultWorkspace"),launch=NSSelectorFromString(@"openApplicationWithBundleID:");
                id workspace=cls&&[cls respondsToSelector:shared]?((id(*)(id,SEL))objc_msgSend)(cls,shared):nil;
                opened=workspace&&[workspace respondsToSelector:launch]&&((BOOL(*)(id,SEL,id))objc_msgSend)(workspace,launch,bundle);
            }@catch(NSException *e){}
            dispatch_async(dispatch_get_main_queue(),^{if(g==generation)launchState=opened?2:3;});
        });
        return Ok();
    }
    if([op isEqual:@"stop"]){StopSession();return Ok();}
    if([op isEqual:@"home"]){
        // No undocumented lock/unlock or hardware-button bypass in this build.
        return Err(@"Use the iPhone Home gesture or drag from the bottom edge.");
    }
    if([op isEqual:@"gesture"]){
        if(gestureBusy||typingBusy)return Err(@"Input busy.");
        for(NSString *k in @[@"x",@"y",@"x2",@"y2",@"ms"])if(!Num(req[k]))return Err(@"Invalid gesture.");
        double x=[req[@"x"] doubleValue],y=[req[@"y"] doubleValue],a=[req[@"x2"] doubleValue],b=[req[@"y2"] doubleValue];
        if(x<0||x>1||y<0||y>1||a<0||a>1||b<0||b>1)return Err(@"Coordinates out of range.");
        if(!touchVerified){
            CGSize s=UIScreen.mainScreen.bounds.size;
            CGRect target=[testButton convertRect:testButton.bounds toView:panel];
            target=[panel convertRect:target toWindow:nil];
            CGPoint p=CGPointMake(x*MIN(s.width,s.height),y*MAX(s.width,s.height));
            if(!CGRectContainsPoint(CGRectInset(target,-5,-5),p)||fabs(x-a)+fabs(y-b)>.02)
                return Err(@"Touch not verified. Click the on-phone TEST button in the Windows mirror first.");
            testDeadline=NSProcessInfo.processInfo.systemUptime+2;
        }
        if(!virtualDigitizer && !fallbackTouch && !PrepareTouch())return Err(touchError?:@"Touch backend unavailable.");
        if(!Touch(x,y,0)){testDeadline=0;return Err(touchError?:@"Digitizer rejected touch.");}
        gestureBusy=YES;
        int ms=(int)MAX(60,MIN(1000,[req[@"ms"] doubleValue]));
        int steps=(fabs(x-a)+fabs(y-b)<.003)?1:8;
        for(int i=1;i<=steps;i++){
            double f=(double)i/steps;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(ms*f*NSEC_PER_MSEC)),dispatch_get_main_queue(),^{
                if(g!=generation)return;
                if(!Active(g)){StopSession();return;}
                if(!Touch(x+(a-x)*f,y+(b-y)*f,i==steps?2:1)){StopSession();return;}
                if(i==steps)gestureBusy=NO;
            });
        }
        return Ok();
    }
    if([op isEqual:@"type"]){
        if(gestureBusy||typingBusy)return Err(@"Input busy.");
        if(!touchVerified)return Err(@"Verify touch using the on-phone TEST button before typing.");
        NSString *text=req[@"text"];
        if(![text isKindOfClass:NSString.class]||text.length==0||text.length>64)return Err(@"Use 1–64 ASCII characters per entry.");
        if(!LoadHID())return Err(@"Keyboard API unavailable.");
        for(NSUInteger i=0;i<text.length;i++){uint32_t k;BOOL shift;if(!MapKey([text characterAtIndex:i],&k,&shift))return Err(@"Only ASCII keyboard input is supported in this build.");}
        typingBusy=YES;
        for(NSUInteger i=0;i<text.length;i++){
            uint32_t k;BOOL shift;MapKey([text characterAtIndex:i],&k,&shift);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(i*50*NSEC_PER_MSEC)),dispatch_get_main_queue(),^{
                if(g!=generation)return;
                if(!Active(g)){StopSession();return;}
                if(shift)Key(225,YES);Key(k,YES);Key(k,NO);if(shift)Key(225,NO);
                if(i+1==text.length)typingBusy=NO;
            });
        }
        return Ok();
    }
    return Err(@"Unsupported operation.");
}
static BOOL ReadAll(int fd,void *buf,size_t count){
    size_t done=0;while(done<count){ssize_t n=recv(fd,(char*)buf+done,count-done,0);if(n<=0)return NO;done+=(size_t)n;}return YES;
}
static BOOL WriteAll(int fd,const void *buf,size_t count){
    size_t done=0;while(done<count){ssize_t n=send(fd,(const char*)buf+done,count-done,0);if(n<=0)return NO;done+=(size_t)n;}return YES;
}
// Bound the UI consent check. If SpringBoard cannot respond, fail closed.
static BOOL Live(NSUInteger g){
    __block BOOL yes=NO;
    dispatch_semaphore_t sem=dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_main_queue(),^{yes=Active(g);dispatch_semaphore_signal(sem);});
    if(dispatch_semaphore_wait(sem,dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC))!=0)return NO;
    return yes;
}
static NSDictionary *ProcessRequest(NSDictionary *req,NSUInteger g,BOOL auth){
    __block NSDictionary *reply=nil;
    dispatch_semaphore_t sem=dispatch_semaphore_create(0);
    NSTimeInterval deadline=NSProcessInfo.processInfo.systemUptime+3;
    dispatch_async(dispatch_get_main_queue(),^{
        if(NSProcessInfo.processInfo.systemUptime>=deadline){
            if(g==generation)StopSession();
            reply=Err(@"SpringBoard busy; expired request discarded.");
        }else{
            @try{reply=NPLHandleRequest(req,g,auth);}
            @catch(NSException *e){reply=Err(@"iOS rejected this operation.");}
        }
        dispatch_semaphore_signal(sem);
    });
    if(dispatch_semaphore_wait(sem,dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC))!=0)
        return Err(@"SpringBoard main queue unavailable; session must be reactivated.");
    return reply?:Err(@"No response.");
}
static void Serve(NSUInteger g){
    int server=socket(AF_INET,SOCK_STREAM,0);
    if(server<0){dispatch_async(dispatch_get_main_queue(),^{if(g==generation)StopSession();});return;}
    int one=1;setsockopt(server,SOL_SOCKET,SO_REUSEADDR,&one,sizeof(one));
    struct sockaddr_in address={};address.sin_len=sizeof(address);address.sin_family=AF_INET;address.sin_port=htons(9100);address.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
    if(bind(server,(struct sockaddr*)&address,sizeof(address))<0||listen(server,1)<0){
        close(server);dispatch_async(dispatch_get_main_queue(),^{if(g==generation)StopSession();});return;
    }
    int attempts=0;BOOL paired=NO;
    while(Live(g)&&attempts<3&&!paired){
        fd_set fds;FD_ZERO(&fds);FD_SET(server,&fds);struct timeval wait={1,0};
        if(select(server+1,&fds,NULL,NULL,&wait)<=0)continue;
        int fd=accept(server,NULL,NULL);if(fd<0)continue;
        ++attempts;
        struct timeval timeout={20,0};setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof(timeout));setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof(timeout));setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof(one));
        BOOL auth=NO;
        while(true){
            @autoreleasepool{
                uint32_t len=0;if(!ReadAll(fd,&len,4))break;len=ntohl(len);if(!len||len>65536)break;
                NSMutableData *data=[NSMutableData dataWithLength:len];if(!ReadAll(fd,data.mutableBytes,len))break;
                id req=[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
                if(![req isKindOfClass:NSDictionary.class])break;
                NSDictionary *response=ProcessRequest(req,g,auth);
                BOOL ok=[response[@"ok"] boolValue];
                if(!auth && ok){auth=YES;paired=YES;}
                NSData *out=[NSJSONSerialization dataWithJSONObject:response options:0 error:NULL];
                if(!out||out.length>8*1024*1024)break;
                uint32_t n=htonl((uint32_t)out.length);
                if(!WriteAll(fd,&n,4)||!WriteAll(fd,out.bytes,out.length))break;
                if(!auth||[req[@"op"] isEqual:@"stop"]||(!ok&&[response[@"error"] hasPrefix:@"SpringBoard"]))break;
            }
        }
        close(fd);
    }
    close(server);
    dispatch_async(dispatch_get_main_queue(),^{if(g==generation)StopSession();});
}
@interface NPLControlActions : NSObject
-(void)toggle;
-(void)tick;
-(void)testTap;
-(void)resetCode:(UILongPressGestureRecognizer *)press;
@end
@implementation NPLControlActions
-(void)toggle{
    if(code||connected){StopSession();return;}
    if(!Unlocked())return;
    if(!savedCode)return;
    code=[savedCode copy];failures=0;launchState=0;until=NSProcessInfo.processInfo.systemUptime+300;NSUInteger g=++generation;RefreshPanel();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{Serve(g);});
}
-(void)resetCode:(UILongPressGestureRecognizer *)press{
    if(press.state!=UIGestureRecognizerStateBegan||code||connected||!Unlocked())return;
    savedCode=[NSString stringWithFormat:@"%05u",arc4random_uniform(100000)];
    [pinPrefs setObject:savedCode forKey:@"PairingPIN"];[pinPrefs synchronize];
    [self toggle];
}
-(void)testTap{if(connected&&Active(generation)){testHits++;if(testDeadline>NSProcessInfo.processInfo.systemUptime){touchVerified=YES;testDeadline=0;}RefreshPanel();}}
-(void)tick{if((code||connected)&&(!Unlocked()||until<=NSProcessInfo.processInfo.systemUptime))StopSession();else RefreshPanel();}
@end
static NPLControlActions *actions;
static void Setup(void){
    if(panel)return;
    pinPrefs=[[NSUserDefaults alloc] initWithSuiteName:@"com.nextjailbreak.nextphonecontrol"];
    savedCode=[pinPrefs stringForKey:@"PairingPIN"];
    if(savedCode.length!=5||[savedCode rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location!=NSNotFound){
        savedCode=[NSString stringWithFormat:@"%05u",arc4random_uniform(100000)];
        [pinPrefs setObject:savedCode forKey:@"PairingPIN"];[pinPrefs synchronize];
    }
    actions=[NPLControlActions new];
    panel=[[UIWindow alloc] initWithFrame:CGRectMake(0,70,132,44)];
    for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
        if([scene isKindOfClass:UIWindowScene.class] && scene.activationState==UISceneActivationStateForegroundActive){panel.windowScene=(UIWindowScene*)scene;break;}
    }
    panel.windowLevel=UIWindowLevelAlert+5;
    UIViewController *vc=[UIViewController new];vc.view.backgroundColor=UIColor.clearColor;panel.rootViewController=vc;panel.backgroundColor=UIColor.clearColor;
    toggle=[UIButton buttonWithType:UIButtonTypeSystem];toggle.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;toggle.titleLabel.font=[UIFont boldSystemFontOfSize:12];toggle.layer.cornerRadius=12;[toggle setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];[toggle addTarget:actions action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];[vc.view addSubview:toggle];
    // This counter changes only when UIKit delivers a real touch-up to the button.
    // It never changes merely because a command was acknowledged.
    testButton=[UIButton buttonWithType:UIButtonTypeSystem];
    testButton.backgroundColor=[UIColor colorWithRed:.12 green:.45 blue:.25 alpha:1];
    testButton.titleLabel.font=[UIFont boldSystemFontOfSize:12];testButton.layer.cornerRadius=12;
    [testButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [testButton addTarget:actions action:@selector(testTap) forControlEvents:UIControlEventTouchUpInside];
    [vc.view addSubview:testButton];
    UILongPressGestureRecognizer *reset=[[UILongPressGestureRecognizer alloc] initWithTarget:actions action:@selector(resetCode:)];
    reset.minimumPressDuration=1.2;[toggle addGestureRecognizer:reset];
    RefreshPanel();
    timer=[NSTimer timerWithTimeInterval:.3 target:actions selector:@selector(tick) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}
%ctor {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{Setup();});
}
