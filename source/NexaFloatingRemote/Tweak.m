#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <notify.h>
#import <os/log.h>
#import <dlfcn.h>
#import <sys/socket.h>
#import <arpa/inet.h>
#import <poll.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <time.h>
#import <stdlib.h>
#import <string.h>

static const char *NFRHealthName = "uk.zeshanbarvi.nexafloatingremote.health.v2";
static const char *NFRRefreshName = "uk.zeshanbarvi.nexafloatingremote.refresh.v2";
static void NFRHealth(uint8_t code) {
    static uint8_t lastCode = 255;
    if (lastCode != code) {
        os_log(OS_LOG_DEFAULT, "NexaFloatingRemote health=%{public}u", (unsigned)code);
        lastCode = code;
    }
    static int token = -1;
    if (token < 0 && notify_register_check(NFRHealthName, &token) != NOTIFY_STATUS_OK) return;
    notify_set_state(token, ((uint64_t)time(NULL) << 8) | code);
    notify_post(NFRHealthName);
}

static NSString * const BundleID = @"uk.zeshanbarvi.nextcast";
static NSString * const PositionKey = @"uk.zeshanbarvi.nexafloatingremote.position";

@interface NFRWindow : UIWindow
@end
@implementation NFRWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self || hit == self.rootViewController.view ? nil : hit;
}
- (BOOL)canBecomeKeyWindow { return NO; }
// SpringBoard owns this non-key overlay, not the foreground application.
- (BOOL)_isSystemWindow { return YES; }
@end

@interface NFRSectorButton : UIButton
@property(nonatomic,strong) UIBezierPath *hitPath;
@end
@implementation NFRSectorButton
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return [self.hitPath containsPoint:point];
}
@end

@interface NFRController : NSObject
@property(nonatomic,strong) NFRWindow *window;
@property(nonatomic,strong) UIButton *bubble;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UIView *handle;
@property(nonatomic,strong) dispatch_queue_t ioQueue;
@property(nonatomic,strong) NSURL *cachedContainer;
@property(nonatomic) uint8_t requestFailure;
@property(nonatomic) int lockToken;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,copy) NSDictionary *status;
@property(nonatomic,copy) NSDictionary *prefs;
@property(nonatomic,copy) NSString *sessionID;
@property(nonatomic,copy) NSString *dismissedSession;
@property(nonatomic,copy) NSString *target;
@property(nonatomic,copy) NSString *layout;
@property(nonatomic,copy) NSString *panelSignature;
@property(nonatomic) BOOL locked;
@property(nonatomic) BOOL polling;
@property(nonatomic) BOOL quickFloatPending;
@property(nonatomic) CFTimeInterval quickFloatDeadline;
@property(nonatomic) BOOL moving;
@property(nonatomic) BOOL minimizing;
@property(nonatomic) BOOL expanded;
@property(nonatomic,copy) NSString *lastWindowDiagnostic;
@property(nonatomic) NSInteger lastReset;
@property(nonatomic) CGPoint normalized;
@property(nonatomic) CFTimeInterval lastAction;
@end

@implementation NFRController
- (instancetype)init {
    if ((self = [super init])) {
        _prefs = @{};
        _target = @"tv";
        _layout = @"dpad";
        _lastReset = -1;
        _normalized = CGPointMake(.88, .58);
        NSDictionary *saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey:PositionKey];
        if (saved[@"x"] && saved[@"y"]) {
            _normalized = CGPointMake(MIN(1, MAX(0, [saved[@"x"] doubleValue])),
                                      MIN(1, MAX(0, [saved[@"y"] doubleValue])));
        }
        _ioQueue = dispatch_queue_create("uk.zeshanbarvi.nexafloatingremote.io", DISPATCH_QUEUE_SERIAL);
        NFRHealth(1);
        _lockToken = -1;
        int lockToken = -1;
        __weak typeof(self) weakSelf = self;
        if (notify_register_dispatch("com.apple.springboard.lockstate", &lockToken,
                                     dispatch_get_main_queue(), ^(int token) {
            NFRController *self = weakSelf;
            [self poll];
        }) == NOTIFY_STATUS_OK) _lockToken = lockToken;
        int refreshToken = -1;
        notify_register_dispatch(NFRRefreshName, &refreshToken, dispatch_get_main_queue(), ^(int token) {
            [weakSelf poll];
        });
        int quickFloatToken = -1;
        notify_register_dispatch("uk.zeshanbarvi.nexafloatingremote.open.quickfloat", &quickFloatToken, dispatch_get_main_queue(), ^(int token) {
            NFRController *self=weakSelf;
            if(!self || [self deviceLocked])return;
            self.quickFloatPending=YES;
            self.quickFloatDeadline=CACurrentMediaTime()+20;
            self.dismissedSession=nil;
            [self request:@"/reconnect" method:@"POST" completion:^(NSDictionary *result) {
                if(!result || (![result[@"started"] boolValue] && ![result[@"connected"] boolValue]))
                    self.quickFloatDeadline=0;
                [self poll];
            }];
            [self poll];
        });
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(screenChanged)
            name:UIDeviceOrientationDidChangeNotification object:nil];
        _timer = [NSTimer timerWithTimeInterval:1.2 target:self
            selector:@selector(poll) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
        [self poll];
    }
    return self;
}

- (BOOL)deviceLocked {
    // Prefer the actual SpringBoard lock manager. Darwin lock state is only a fallback.
    Class cls = NSClassFromString(@"SBLockScreenManager");
    SEL shared = NSSelectorFromString(@"sharedInstance");
    SEL locked = NSSelectorFromString(@"isUILocked");
    if ([cls respondsToSelector:shared]) {
        id manager = ((id(*)(id,SEL))objc_msgSend)(cls,shared);
        if ([manager respondsToSelector:locked]) return ((BOOL(*)(id,SEL))objc_msgSend)(manager,locked);
    }
    uint64_t state = 0;
    if (self.lockToken >= 0 && notify_get_state(self.lockToken,&state) == NOTIFY_STATUS_OK) return state != 0;
    return NO;
}
- (NSDictionary *)readEndpoint:(NSURL *)container {
    if (![container isKindOfClass:NSURL.class] || !container.isFileURL) return nil;
    NSURL *url = [container URLByAppendingPathComponent:@"Library/Application Support/NexaFloatingRemote/endpoint.json"];
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data || data.length > 2048) return nil;
    id value = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![value isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *d = value;
    if (![d[@"port"] isKindOfClass:NSNumber.class] || ![d[@"token"] isKindOfClass:NSString.class]) return nil;
    NSInteger port = [d[@"port"] integerValue];
    if (port < 1 || port > 65535 || [d[@"token"] length] != 72) return nil;
    self.cachedContainer = container;
    return d;
}
- (NSDictionary *)endpoint {
    NSDictionary *found = [self readEndpoint:self.cachedContainer];
    if (found) return found;
    self.cachedContainer = nil;
    // Load the framework explicitly; class availability varies across SpringBoard builds.
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY);
        dlopen("/System/Library/PrivateFrameworks/MobileContainerManager.framework/MobileContainerManager", RTLD_LAZY);
    });
    Class cls = NSClassFromString(@"LSApplicationProxy");
    SEL lookup = NSSelectorFromString(@"applicationProxyForIdentifier:");
    SEL container = NSSelectorFromString(@"dataContainerURL");
    if ([cls respondsToSelector:lookup]) {
        id proxy = ((id(*)(id,SEL,id))objc_msgSend)(cls,lookup,BundleID);
        if ([proxy respondsToSelector:container]) {
            found = [self readEndpoint:((id(*)(id,SEL))objc_msgSend)(proxy,container)];
            if (found) return found;
        }
    }
    Class mcm = NSClassFromString(@"MCMAppDataContainer");
    SEL get = NSSelectorFromString(@"containerWithIdentifier:createIfNecessary:existed:error:");
    if ([mcm respondsToSelector:get]) {
        BOOL existed = NO;
        NSError *error = nil;
        id item = ((id(*)(id,SEL,id,BOOL,BOOL*,NSError *__autoreleasing *))objc_msgSend)(mcm,get,BundleID,NO,&existed,&error);
        SEL url = NSSelectorFromString(@"url");
        if ([item respondsToSelector:url]) {
            found = [self readEndpoint:((id(*)(id,SEL))objc_msgSend)(item,url)];
            if (found) return found;
        }
    }
    return nil;
}

// Direct IPv4 loopback TCP avoids SpringBoard URLSession proxy/ATS behavior.
// All blocking I/O is on a dedicated serial queue, never the SpringBoard main thread.
- (NSDictionary *)socketRequest:(NSDictionary *)endpoint path:(NSString *)path method:(NSString *)method failure:(uint8_t *)failure {
    *failure = 4;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return nil;
    int yes = 1;
    setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,sizeof(yes));
    struct timeval timeout = {1, 200000};
    setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof(timeout));
    setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof(timeout));
    int flags = fcntl(fd,F_GETFL,0);
    if (flags < 0 || fcntl(fd,F_SETFL,flags|O_NONBLOCK) < 0) { close(fd); return nil; }
    struct sockaddr_in addr = {0};
    addr.sin_len = sizeof(addr); addr.sin_family = AF_INET;
    addr.sin_port = htons([endpoint[@"port"] unsignedShortValue]);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    int connected = connect(fd,(struct sockaddr *)&addr,sizeof(addr));
    if (connected < 0) {
        if (errno != EINPROGRESS) { close(fd); return nil; }
        struct pollfd p = {fd,POLLOUT,0};
        int err = 0; socklen_t len = sizeof(err);
        if (poll(&p,1,1200) <= 0 || getsockopt(fd,SOL_SOCKET,SO_ERROR,&err,&len) < 0 || err != 0) { close(fd); return nil; }
    }
    if (fcntl(fd,F_SETFL,flags) < 0) { close(fd); return nil; }
    NSString *header = [NSString stringWithFormat:@"%@ %@ HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer %@\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",method,path,endpoint[@"token"]];
    NSData *bytes = [header dataUsingEncoding:NSUTF8StringEncoding];
    NSUInteger sent = 0;
    while (sent < bytes.length) {
        ssize_t n = send(fd,(const uint8_t *)bytes.bytes+sent,bytes.length-sent,0);
        if (n <= 0) { close(fd); return nil; }
        sent += n;
    }
    NSMutableData *reply = [NSMutableData data];
    NSData *delimiter = [@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding];
    char buffer[2048];
    NSUInteger bodyStart = NSNotFound, bodyLength = 0;
    CFTimeInterval deadline = CACurrentMediaTime()+2;
    while (reply.length < 16384 && CACurrentMediaTime()<deadline) {
        ssize_t n = recv(fd,buffer,sizeof(buffer),0);
        if (n <= 0) break;
        [reply appendBytes:buffer length:n];
        if (bodyStart == NSNotFound) {
            NSRange range = [reply rangeOfData:delimiter options:0 range:NSMakeRange(0,reply.length)];
            if (range.location != NSNotFound) {
                NSString *head = [[NSString alloc] initWithData:[reply subdataWithRange:NSMakeRange(0,range.location)] encoding:NSUTF8StringEncoding];
                if (![head hasPrefix:@"HTTP/1.1 200 "]) { *failure = 9; close(fd); return nil; }
                for (NSString *line in [head componentsSeparatedByString:@"\r\n"]) {
                    if ([line.lowercaseString hasPrefix:@"content-length:"]) bodyLength = [[line substringFromIndex:15] integerValue];
                }
                bodyStart = NSMaxRange(range);
                if (!bodyLength || bodyLength > 12000) { close(fd); return nil; }
            }
        }
        if (bodyStart != NSNotFound && reply.length >= bodyStart+bodyLength) break;
    }
    close(fd);
    if (bodyStart == NSNotFound || reply.length < bodyStart+bodyLength) return nil;
    id json = [NSJSONSerialization JSONObjectWithData:[reply subdataWithRange:NSMakeRange(bodyStart,bodyLength)] options:0 error:NULL];
    return [json isKindOfClass:NSDictionary.class] ? json : nil;
}
- (void)request:(NSString *)path method:(NSString *)method completion:(void (^)(NSDictionary *))completion {
    dispatch_async(self.ioQueue, ^{
        @autoreleasepool {
            NSDictionary *endpoint = [self endpoint];
            uint8_t failure = 3;
            NSDictionary *result = endpoint ? [self socketRequest:endpoint path:path method:method failure:&failure] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                self.requestFailure = result ? 0 : failure;
                completion(result);
            });
        }
    });
}

- (void)poll {
    BOOL wasLocked = self.locked;
    self.locked = [self deviceLocked];
    if (self.locked) { NFRHealth(2); [self hide]; self.window = nil; self.bubble = nil; self.handle = nil; return; }
    if (wasLocked) { self.lastAction = CACurrentMediaTime(); self.window = nil; self.bubble = nil; }
    if (self.polling) return;
    self.polling = YES;
    __weak typeof(self) weakSelf = self;
    [self request:@"/status" method:@"GET" completion:^(NSDictionary *result) {
        NFRController *self = weakSelf;
        if (!self) return;
        self.polling = NO;
        self.locked = [self deviceLocked];
        if (self.locked || ![result[@"connected"] boolValue]) {
            NFRHealth(self.locked ? 2 : result ? 5 : self.requestFailure ?: 4);
            if(self.quickFloatPending&&!self.locked&&self.quickFloatDeadline>CACurrentMediaTime()){[self hide];return;}
            BOOL requested=self.quickFloatPending;self.quickFloatPending=NO;
            self.status = nil;
            [self hide];
            if(requested&&!self.locked){
                UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Nexa Remote" message:@"Could not reconnect to the saved TV. Open NexaPlay, check the TV and Wi-Fi, and pair if needed." preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"Open NexaPlay" style:UIAlertActionStyleDefault handler:^(UIAlertAction*a){
                    Class cls=NSClassFromString(@"LSApplicationWorkspace");SEL shared=NSSelectorFromString(@"defaultWorkspace"),open=NSSelectorFromString(@"openApplicationWithBundleID:");
                    id workspace=[cls respondsToSelector:shared]?((id(*)(id,SEL))objc_msgSend)(cls,shared):nil;
                    if([workspace respondsToSelector:open])((BOOL(*)(id,SEL,id))objc_msgSend)(workspace,open,BundleID);
                }]];
                [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
                UIViewController *host=nil;
                // iOS 16: select the foreground scene's key window (no deprecated UIApplication.keyWindow).
                for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
                    if (![candidate isKindOfClass:UIWindowScene.class] ||
                        candidate.activationState != UISceneActivationStateForegroundActive) continue;
                    UIWindowScene *scene=(UIWindowScene *)candidate;
                    if (scene.screen!=UIScreen.mainScreen) continue;
                    for (UIWindow *window in scene.windows) {
                        if (!window.isKeyWindow || window.hidden || [window isKindOfClass:NFRWindow.class]) continue;
                        host=window.rootViewController;
                        if(host)break;
                    }
                    if(host)break;
                }
                while(host.presentedViewController)host=host.presentedViewController;
                if(host)[host presentViewController:alert animated:YES completion:nil];
            }
            if (self.locked) { self.window = nil; self.bubble = nil; self.handle = nil; }
            return;
        }
        NSString *session = result[@"session"];
        if (![session isKindOfClass:NSString.class]) { NFRHealth(9); [self hide]; return; }
        NSDictionary *prefs = [result[@"prefs"] isKindOfClass:NSDictionary.class] ? result[@"prefs"] : @{};
        NSInteger reset = [prefs[@"reset"] integerValue];
        if (self.lastReset >= 0 && reset != self.lastReset) {
            self.normalized = CGPointMake(.88,.58);
            [self savePosition];
            self.dismissedSession = nil;
        }
        self.lastReset = reset;
        if (![session isEqualToString:self.sessionID]) {
            self.sessionID = session;
            self.dismissedSession = nil;
            self.target = [result[@"tvConnected"] boolValue] ? @"tv" : @"cast";
            self.lastAction = CACurrentMediaTime();
        }
        self.status = result;
        self.prefs = prefs;
        if ([self.target isEqualToString:@"tv"] && ![result[@"tvConnected"] boolValue]) self.target = @"cast";
        if ([self.target isEqualToString:@"cast"] && ![result[@"castConnected"] boolValue]) self.target = @"tv";
        if(self.quickFloatPending){self.quickFloatPending=NO;self.dismissedSession=nil;self.expanded=YES;self.panelSignature=nil;self.lastAction=CACurrentMediaTime();}
        if ([session isEqualToString:self.dismissedSession]) { NFRHealth(7); [self hide]; return; }
        [self show];
    }];
}

- (UIColor *)accent {
    if ([self.prefs[@"remoteStyle"] isEqual:@"neon"]) return [UIColor colorWithRed:.06 green:.66 blue:1 alpha:1];
    return [UIColor colorWithRed:1 green:.46 blue:.04 alpha:1];
}
- (BOOL)light { return [self.prefs[@"remoteStyle"] isEqual:@"cleanLight"]; }
- (UIColor *)ink { return [self light] ? UIColor.blackColor : UIColor.whiteColor; }
- (UIColor *)keyColor {
    if ([self light]) return [UIColor colorWithRed:.88 green:.91 blue:.95 alpha:1];
    if ([self.prefs[@"remoteStyle"] isEqual:@"minimal"]) return [UIColor colorWithWhite:.16 alpha:1];
    return [UIColor colorWithRed:.11 green:.16 blue:.24 alpha:1];
}
- (void)feedback:(UIImpactFeedbackStyle)style {
    self.lastAction = CACurrentMediaTime();
    if (self.prefs[@"haptics"] && ![self.prefs[@"haptics"] boolValue]) return;
    UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc] initWithStyle:style];
    [g prepare]; [g impactOccurred];
}
- (void)savePosition {
    [[NSUserDefaults standardUserDefaults] setObject:@{@"x":@(self.normalized.x),@"y":@(self.normalized.y)} forKey:PositionKey];
}
- (void)ensureWindow {
    if (self.window) return;
    UIWindowScene *scene = nil;
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
        if (![candidate isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *ws = (UIWindowScene *)candidate;
        if (ws.screen != UIScreen.mainScreen) continue;
        if (ws.activationState == UISceneActivationStateForegroundActive) { scene = ws; break; }
        if (!scene && ws.activationState == UISceneActivationStateForegroundInactive) scene = ws;
    }
    self.window = scene ? [[NFRWindow alloc] initWithWindowScene:scene] : [[NFRWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.frame = scene ? scene.coordinateSpace.bounds : UIScreen.mainScreen.bounds;
    self.window.windowLevel = UIWindowLevelAlert + 1000;
    self.window.backgroundColor = UIColor.clearColor;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.clearColor;
    self.window.rootViewController = root;
    root.view.frame = self.window.bounds;
    root.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.bubble = [UIButton buttonWithType:UIButtonTypeCustom];
    self.bubble.accessibilityLabel = @"NexaPlay floating remote";
    self.bubble.accessibilityHint = @"Tap to open, drag to move, hold to close.";
    [root.view addSubview:self.bubble];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(moveBubble:)];
    pan.maximumNumberOfTouches = 1;
    [self.bubble addGestureRecognizer:pan];
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(closeBubble:)];
    hold.minimumPressDuration = .55;
    hold.allowableMovement = 10;
    [self.bubble addGestureRecognizer:hold];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openBubble:)];
    [tap requireGestureRecognizerToFail:hold];
    [tap requireGestureRecognizerToFail:pan];
    [self.bubble addGestureRecognizer:tap];
}
- (CGFloat)bubbleSize {
    CGFloat size = [self.prefs[@"size"] doubleValue];
    return MIN(76, MAX(44, size > 0 ? size : 56));
}
- (CGRect)movementBounds {
    CGRect b = self.window.rootViewController.view.bounds;
    UIEdgeInsets insets = self.window.safeAreaInsets;
    CGFloat r = [self bubbleSize] / 2;
    CGFloat top = MAX(48, insets.top) + r + 5;
    CGFloat bottom = MAX(28, insets.bottom) + r + 5;
    return CGRectMake(r+6, top, MAX(1,b.size.width-2*r-12), MAX(1,b.size.height-top-bottom));
}
- (void)placeBubble {
    CGRect b = [self movementBounds];
    CGFloat s = [self bubbleSize];
    self.bubble.bounds = CGRectMake(0,0,s,s);
    self.bubble.center = CGPointMake(b.origin.x + b.size.width*self.normalized.x,
                                     b.origin.y + b.size.height*self.normalized.y);
    self.bubble.layer.cornerRadius = s/2;
}
- (void)styleBubble {
    NSString *style = self.prefs[@"buttonStyle"] ?: @"glow";
    BOOL glow = [style isEqual:@"glow"];
    BOOL dot = [style isEqual:@"dot"];
    UIColor *accent = [self accent];
    self.bubble.backgroundColor = [style isEqual:@"glass"] ? [UIColor colorWithWhite:.35 alpha:.72] :
        [style isEqual:@"solid"] ? accent : [UIColor colorWithRed:.04 green:.06 blue:.11 alpha:.94];
    self.bubble.layer.borderWidth = glow ? 2 : 1;
    self.bubble.layer.borderColor = (glow || dot ? accent : [UIColor colorWithWhite:1 alpha:.35]).CGColor;
    self.bubble.layer.shadowColor = accent.CGColor;
    self.bubble.layer.shadowOpacity = glow ? .75 : .12;
    self.bubble.layer.shadowRadius = glow ? 12 : 3;
    self.bubble.layer.shadowOffset = CGSizeZero;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:dot ? 12 : [self bubbleSize]*.42 weight:UIImageSymbolWeightSemibold];
    [self.bubble setImage:[UIImage systemImageNamed:dot ? @"circle.fill" : @"appletvremote.gen4" withConfiguration:cfg] ?: [UIImage systemImageNamed:@"tv"] forState:UIControlStateNormal];
    self.bubble.tintColor = dot ? accent : UIColor.whiteColor;
}
- (void)show {
    [self ensureWindow];
    self.window.hidden = NO;
    self.window.alpha = 1;
    [self.window layoutIfNeeded];
    if (!self.moving) { [self placeBubble]; [self styleBubble]; }
    self.bubble.hidden = self.expanded;
    NSInteger delay = [self.prefs[@"autoHide"] integerValue];
    if (!self.moving && !self.expanded) {
        self.bubble.alpha = delay > 0 && CACurrentMediaTime()-self.lastAction > delay ? .28 : 1;
    }
    BOOL attached = !self.window.hidden && self.bubble.window == self.window &&
        !CGRectIsEmpty(self.window.bounds) && !CGRectIsEmpty(self.bubble.bounds) &&
        CGRectIntersectsRect(self.window.rootViewController.view.bounds, self.bubble.frame);
    NFRHealth(attached ? 6 : 8);
    NSString *diagnostic = [NSString stringWithFormat:@"attached=%d scene=%ld window=%@ root=%@ bubble=%@ hidden=%d alpha=%.2f",
        attached, (long)(self.window.windowScene ? self.window.windowScene.activationState : -99),
        NSStringFromCGRect(self.window.bounds), NSStringFromCGRect(self.window.rootViewController.view.bounds),
        NSStringFromCGRect(self.bubble.frame), self.bubble.hidden, self.bubble.alpha];
    if (![diagnostic isEqualToString:self.lastWindowDiagnostic]) {
        self.lastWindowDiagnostic = diagnostic;
        os_log(OS_LOG_DEFAULT, "NexaFloatingRemote overlay %{public}@", diagnostic);
    }
    if (self.expanded && !self.minimizing) {
        NSString *sig = [NSString stringWithFormat:@"%@/%@/%@/%@/%@/%@/%@/%@",
            self.target,self.layout,self.prefs[@"remoteStyle"],self.status[@"tvName"],
            self.status[@"castName"],self.status[@"tvConnected"],self.status[@"castConnected"],self.status[@"playing"]];
        if (![sig isEqual:self.panelSignature]) { self.panelSignature = sig; [self buildPanel]; }
    }
}
- (void)hide {
    self.expanded = NO;
    self.moving = NO;
    self.minimizing = NO;
    [self.panel removeFromSuperview]; self.panel = nil;
    self.panelSignature = nil;
    self.window.hidden = YES;
    self.lastWindowDiagnostic = nil;
}
- (void)screenChanged {
    if (!self.window) return;
    self.window.frame = UIScreen.mainScreen.bounds;
    [self placeBubble];
    if (self.expanded) { self.panelSignature = nil; [self show]; }
}
- (void)moveBubble:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan) { self.moving = YES; [self feedback:UIImpactFeedbackStyleLight]; }
    if (pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged) {
        CGPoint p = [pan locationInView:self.window.rootViewController.view];
        CGRect b = [self movementBounds];
        self.normalized = CGPointMake(MIN(1,MAX(0,(p.x-b.origin.x)/b.size.width)),
                                      MIN(1,MAX(0,(p.y-b.origin.y)/b.size.height)));
        self.bubble.alpha = 1; [self placeBubble];
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        self.moving = NO; [self savePosition]; [self feedback:UIImpactFeedbackStyleLight];
    }
}
- (void)closeBubble:(UILongPressGestureRecognizer *)hold {
    if (hold.state != UIGestureRecognizerStateBegan || self.moving) return;
    [self feedback:UIImpactFeedbackStyleMedium];
    self.dismissedSession = self.sessionID;
    NFRHealth(7);
    [self hide];
}
- (void)openBubble:(UITapGestureRecognizer *)tap {
    if (tap.state != UIGestureRecognizerStateEnded || !self.status) return;
    [self feedback:UIImpactFeedbackStyleMedium];
    self.expanded = YES;
    self.panelSignature = nil;
    [self show];
    CGAffineTransform finalTransform = self.panel.transform;
    self.panel.transform = CGAffineTransformScale(finalTransform,.94,.94);
    self.panel.alpha = 0;
    [UIView animateWithDuration:.22 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.panel.transform = finalTransform; self.panel.alpha = 1;
    } completion:nil];
}

- (UIButton *)button:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.backgroundColor = [self keyColor];
    b.tintColor = [self ink];
    b.layer.cornerRadius = 14;
    b.layer.borderWidth = 1;
    b.layer.borderColor = [self accent].CGColor;
    b.layer.opacity = 1;
    if (symbol.length) [b setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    else [b setTitle:title forState:UIControlStateNormal];
    b.accessibilityLabel = title;
    b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [b setTitleColor:[self ink] forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (UIButton *)command:(NSString *)cmd symbol:(NSString *)symbol {
    UIButton *b = [self button:cmd symbol:symbol action:@selector(commandTapped:)];
    b.accessibilityIdentifier = cmd;
    return b;
}
- (void)row:(NSArray<UIButton *> *)buttons y:(CGFloat)y width:(CGFloat)width height:(CGFloat)height {
    CGFloat gap = 8, inset = 14;
    CGFloat w = (width-inset*2-gap*(buttons.count-1))/buttons.count;
    [buttons enumerateObjectsUsingBlock:^(UIButton *b, NSUInteger i, BOOL *stop) {
        b.frame = CGRectMake(inset+i*(w+gap),y,w,height); [self.panel addSubview:b];
    }];
}
- (void)buildPanel {
    [self.panel removeFromSuperview];
    CGRect bounds = self.window.rootViewController.view.bounds;
    CGFloat w = MIN(390,bounds.size.width-20);
    CGFloat h = 650;
    CGFloat bottom = MAX(12, self.window.safeAreaInsets.bottom + 8);
    CGFloat top = MAX(12, self.window.safeAreaInsets.top + 8);
    self.panel = [[UIView alloc] initWithFrame:CGRectMake((bounds.size.width-w)/2,
        0,w,h)];
    self.panel.backgroundColor = [self light] ? [UIColor colorWithWhite:.97 alpha:.98] :
        [UIColor colorWithRed:.045 green:.065 blue:.115 alpha:.98];
    self.panel.layer.cornerRadius = 26;
    self.panel.layer.borderWidth = 1.5;
    self.panel.layer.borderColor = [self accent].CGColor;
    self.panel.layer.shadowColor = UIColor.blackColor.CGColor;
    self.panel.layer.shadowOpacity = .6;
    self.panel.layer.shadowRadius = 22;
    [self.window.rootViewController.view addSubview:self.panel];
    CGFloat scale = MIN(1,MAX(1,bounds.size.height-top-bottom)/h);
    self.panel.center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMaxY(bounds)-bottom-h*scale/2);
    self.panel.transform = CGAffineTransformMakeScale(scale,scale);

    self.handle = [[UIView alloc] initWithFrame:CGRectMake(0,0,w,44)];
    self.handle.accessibilityLabel = @"Swipe down to minimize";
    [self.panel addSubview:self.handle];
    UIButton *down = [self button:@"Minimize" symbol:@"chevron.down" action:@selector(minimizeTapped)];
    down.backgroundColor = UIColor.clearColor; down.layer.borderWidth = 0;
    down.frame = CGRectMake(w/2-36,0,72,42); [self.handle addSubview:down];
    UIPanGestureRecognizer *min = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(minimizePan:)];
    [self.handle addGestureRecognizer:min];

    BOOL cast = [self.target isEqual:@"cast"];
    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(14,44,w-28,25)];
    name.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    name.textColor = [self ink]; name.textAlignment = NSTextAlignmentCenter;
    name.text = cast ? self.status[@"castName"] : self.status[@"tvName"];
    if (!name.text.length) name.text = cast ? @"Chromecast" : @"TV Remote";
    [self.panel addSubview:name];
    UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectMake(14,69,w-28,20)];
    subtitle.text = cast ? @"●  Chromecast connected" : @"●  TV Remote connected";
    subtitle.textColor = [UIColor colorWithRed:.24 green:.75 blue:.38 alpha:1];
    subtitle.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    subtitle.textAlignment = NSTextAlignmentCenter; [self.panel addSubview:subtitle];

    CGFloat y = 95;
    if ([self.status[@"tvConnected"] boolValue] && [self.status[@"castConnected"] boolValue]) {
        UIButton *switcher = [self button:cast ? @"Switch to TV Remote" : @"Switch to Chromecast" symbol:nil action:@selector(switchTarget)];
        switcher.frame = CGRectMake(14,y,w-28,36); [self.panel addSubview:switcher]; y += 44;
    }
    CGFloat available = h-y-14;
    if (cast) {
        CGFloat rh = MIN(65,(available-28)/3);
        [self row:@[[self command:@"rewind" symbol:@"gobackward.10"],[self command:@"playPause" symbol:[self.status[@"playing"] boolValue]?@"pause.fill":@"play.fill"],[self command:@"forward" symbol:@"goforward.10"]] y:y width:w height:rh];
        [self row:@[[self command:@"volumeDown" symbol:@"speaker.minus.fill"],[self command:@"mute" symbol:@"speaker.slash.fill"],[self command:@"volumeUp" symbol:@"speaker.plus.fill"]] y:y+rh+10 width:w height:rh];
        UILabel *note = [[UILabel alloc] initWithFrame:CGRectMake(18,y+2*(rh+10),w-36,44)];
        note.text = @"Chromecast media and volume controls";
        note.textColor = [self ink]; note.font = [UIFont systemFontOfSize:12];
        note.textAlignment = NSTextAlignmentCenter; note.numberOfLines = 2; [self.panel addSubview:note];
        return;
    }
    CGFloat rh = MIN(44,MAX(28,(available-94)/5));
    [self row:@[[self command:@"power" symbol:@"power"],[self command:@"mute" symbol:@"speaker.slash.fill"],[self command:@"info" symbol:@"info.circle"]] y:y width:w height:rh]; y += rh+7;
    UIButton *layout = [self button:[self.layout isEqual:@"dpad"]?@"Touchpad":@"D-Pad" symbol:nil action:@selector(switchLayout)];
    layout.frame = CGRectMake(14,y,w-28,28); [self.panel addSubview:layout]; y += 34;
    CGFloat padH = MAX(74, h-y-3*(rh+7)-12);
    UIView *pad = [[UIView alloc] initWithFrame:CGRectMake(14,y,w-28,padH)];
    pad.backgroundColor = [self keyColor]; pad.layer.cornerRadius = 20;
    pad.layer.borderWidth = 1; pad.layer.borderColor = [self accent].CGColor;
    [self.panel addSubview:pad];
    if ([self.layout isEqual:@"touchpad"]) {
        UILabel *label = [[UILabel alloc] initWithFrame:pad.bounds];
        label.text = @"Swipe to navigate · Tap for OK"; label.textColor = [self ink];
        label.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        label.textAlignment = NSTextAlignmentCenter; [pad addSubview:label];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(padPan:)];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(padTap:)];
        [tap requireGestureRecognizerToFail:pan]; [pad addGestureRecognizer:pan]; [pad addGestureRecognizer:tap];
        pad.accessibilityLabel = @"TV touchpad";
    } else {
        CGFloat pw = pad.bounds.size.width, ph = pad.bounds.size.height;
        CGFloat cx = pw/2, cy = ph/2, gap = 5;
        CGFloat radius = MIN(pw,ph)*.205;
        CGFloat edge = 5;
        // Four large directional sectors surrounding the central OK control.
        NSArray *cmds = @[@"up",@"left",@"right",@"down"];
        NSArray *icons = @[@"chevron.up",@"chevron.left",@"chevron.right",@"chevron.down"];
        NSArray *polys = @[
            @[@(edge),@(edge),@(pw-edge),@(edge),@(cx+radius*.8),@(cy-radius*.8),@(cx-radius*.8),@(cy-radius*.8)],
            @[@(edge),@(edge+gap),@(cx-radius*.8-gap),@(cy-radius*.8),@(cx-radius*.8-gap),@(cy+radius*.8),@(edge),@(ph-edge-gap)],
            @[@(pw-edge),@(edge+gap),@(pw-edge),@(ph-edge-gap),@(cx+radius*.8+gap),@(cy+radius*.8),@(cx+radius*.8+gap),@(cy-radius*.8)],
            @[@(edge),@(ph-edge),@(cx-radius*.8),@(cy+radius*.8),@(cx+radius*.8),@(cy+radius*.8),@(pw-edge),@(ph-edge)]
        ];
        NSArray *positions = @[[NSValue valueWithCGPoint:CGPointMake(cx,cy*.38)],
            [NSValue valueWithCGPoint:CGPointMake(cx*.38,cy)],
            [NSValue valueWithCGPoint:CGPointMake(pw-cx*.38,cy)],
            [NSValue valueWithCGPoint:CGPointMake(cx,ph-cy*.38)]];
        pad.backgroundColor = UIColor.clearColor;
        pad.layer.borderWidth = 0;
        for (NSUInteger i=0;i<4;i++) {
            NSArray *p = polys[i];
            UIBezierPath *path = [UIBezierPath bezierPath];
            [path moveToPoint:CGPointMake([p[0] doubleValue],[p[1] doubleValue])];
            for (NSUInteger j=2;j<p.count;j+=2) [path addLineToPoint:CGPointMake([p[j] doubleValue],[p[j+1] doubleValue])];
            [path closePath];
            NFRSectorButton *b = [NFRSectorButton buttonWithType:UIButtonTypeCustom];
            b.frame = pad.bounds; b.hitPath = path;
            b.accessibilityLabel = cmds[i]; b.accessibilityIdentifier = cmds[i];
            CAShapeLayer *shape = [CAShapeLayer layer]; shape.path = path.CGPath;
            shape.fillColor = [self keyColor].CGColor; shape.strokeColor = [self accent].CGColor; shape.lineWidth = 1.5; shape.lineJoin = kCALineJoinRound;
            [b.layer addSublayer:shape];
            UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:icons[i] withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:32 weight:UIImageSymbolWeightBold]]];
            arrow.tintColor = [self ink]; arrow.contentMode = UIViewContentModeScaleAspectFit;
            arrow.bounds = CGRectMake(0,0,44,44); arrow.center = [positions[i] CGPointValue]; [b addSubview:arrow];
            [b addTarget:self action:@selector(commandTapped:) forControlEvents:UIControlEventTouchUpInside];
            [pad addSubview:b];
        }
        UIButton *ok = [self command:@"ok" symbol:nil];
        [ok setTitle:@"OK" forState:UIControlStateNormal];
        ok.titleLabel.font = [UIFont systemFontOfSize:26 weight:UIFontWeightBold];
        ok.bounds = CGRectMake(0,0,2*radius,2*radius); ok.center = CGPointMake(cx,cy);
        ok.layer.cornerRadius = radius; ok.layer.borderWidth = 2.5;
        [pad addSubview:ok];
    }
    y += padH+7;
    [self row:@[[self command:@"back" symbol:@"arrow.uturn.backward"],[self command:@"home" symbol:@"house.fill"],[self command:@"info" symbol:@"line.3.horizontal"]] y:y width:w height:rh]; y += rh+7;
    [self row:@[[self command:@"rewind" symbol:@"backward.end.fill"],[self command:@"playPause" symbol:@"playpause.fill"],[self command:@"forward" symbol:@"forward.end.fill"]] y:y width:w height:rh]; y += rh+7;
    [self row:@[[self command:@"volumeDown" symbol:@"speaker.minus.fill"],[self command:@"volumeUp" symbol:@"speaker.plus.fill"],[self command:@"channelUp" symbol:@"plus"]] y:y width:w height:rh];
}
- (void)switchTarget {
    [self feedback:UIImpactFeedbackStyleLight];
    self.target = [self.target isEqual:@"tv"] ? @"cast" : @"tv";
    self.panelSignature = nil; [self show];
}
- (void)switchLayout {
    [self feedback:UIImpactFeedbackStyleLight];
    self.layout = [self.layout isEqual:@"dpad"] ? @"touchpad" : @"dpad";
    self.panelSignature = nil; [self show];
}
- (void)minimizeTapped {
    [self feedback:UIImpactFeedbackStyleMedium];
    self.expanded = NO; self.minimizing = NO;
    [self.panel removeFromSuperview]; self.panel = nil; self.panelSignature = nil;
    [self show];
}
- (void)minimizePan:(UIPanGestureRecognizer *)pan {
    CGFloat dy = [pan translationInView:self.window].y;
    if (pan.state == UIGestureRecognizerStateBegan) self.minimizing = YES;
    CGFloat scale = hypot(self.panel.transform.a,self.panel.transform.b);
    CGAffineTransform base = CGAffineTransformMakeScale(scale,scale);
    if (pan.state == UIGestureRecognizerStateChanged) self.panel.transform = CGAffineTransformTranslate(base,0,MAX(0,dy)/scale);
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        self.minimizing = NO;
        if (pan.state == UIGestureRecognizerStateEnded && (dy > 55 || [pan velocityInView:self.window].y > 550)) [self minimizeTapped];
        else [UIView animateWithDuration:.18 animations:^{ self.panel.transform = base; }];
    }
}
- (void)padTap:(UITapGestureRecognizer *)tap { if (tap.state == UIGestureRecognizerStateEnded) [self send:@"ok"]; }
- (void)padPan:(UIPanGestureRecognizer *)pan {
    if (pan.state != UIGestureRecognizerStateEnded) return;
    CGPoint p = [pan translationInView:pan.view];
    if (MAX(fabs(p.x),fabs(p.y)) < 24) return;
    [self send:fabs(p.x)>fabs(p.y) ? (p.x>0?@"right":@"left") : (p.y>0?@"down":@"up")];
}
- (void)commandTapped:(UIButton *)b { [self send:b.accessibilityIdentifier]; }
- (void)send:(NSString *)command {
    if (!command.length || !self.status || self.locked) return;
    [self feedback:UIImpactFeedbackStyleLight];
    NSString *path = [NSString stringWithFormat:@"/command/%@/%@",self.target,command];
    [self request:path method:@"POST" completion:^(NSDictionary *result) {
        if (![result[@"ok"] boolValue]) [self poll];
    }];
}
@end

static NFRController *controller;
__attribute__((constructor)) static void NexaFloatingRemoteStart(void) {
    // The bundle can be uninitialized at dylib constructor time on RootHide.
    // The package filter already limits injection to SpringBoard.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC),dispatch_get_main_queue(), ^{
        if (![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.springboard"] &&
            strcmp(getprogname(), "SpringBoard") != 0) return;
        if (!controller) controller = [NFRController new];
    });
}
