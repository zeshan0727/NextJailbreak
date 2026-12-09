#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <notify.h>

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
@end

@interface NFRController : NSObject
@property(nonatomic,strong) NFRWindow *window;
@property(nonatomic,strong) UIButton *bubble;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UIView *handle;
@property(nonatomic,strong) NSURLSession *network;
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
@property(nonatomic) BOOL moving;
@property(nonatomic) BOOL minimizing;
@property(nonatomic) BOOL expanded;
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
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 1.5;
        cfg.timeoutIntervalForResource = 2;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        cfg.HTTPShouldSetCookies = NO;
        _network = [NSURLSession sessionWithConfiguration:cfg];
        int lockToken = 0;
        __weak typeof(self) weakSelf = self;
        if (notify_register_dispatch("com.apple.springboard.lockstate", &lockToken,
                                     dispatch_get_main_queue(), ^(int token) {
            uint64_t state = 0;
            notify_get_state(token, &state);
            NFRController *self = weakSelf;
            self.locked = state != 0;
            if (self.locked) [self hide];
            else [self poll];
        }) == NOTIFY_STATUS_OK) {
            uint64_t state = 0;
            notify_get_state(lockToken, &state);
            _locked = state != 0;
        }
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(screenChanged)
            name:UIDeviceOrientationDidChangeNotification object:nil];
        _timer = [NSTimer scheduledTimerWithTimeInterval:1.2 target:self
            selector:@selector(poll) userInfo:nil repeats:YES];
        [self poll];
    }
    return self;
}

- (NSDictionary *)endpoint {
    // Resolve only our own app container, never enumerate other app data.
    Class cls = NSClassFromString(@"LSApplicationProxy");
    SEL lookup = NSSelectorFromString(@"applicationProxyForIdentifier:");
    SEL container = NSSelectorFromString(@"dataContainerURL");
    if (!cls || ![cls respondsToSelector:lookup]) return nil;
    id proxy = ((id(*)(id,SEL,id))objc_msgSend)(cls,lookup,BundleID);
    if (![proxy respondsToSelector:container]) return nil;
    NSURL *url = ((id(*)(id,SEL))objc_msgSend)(proxy,container);
    if (![url isKindOfClass:NSURL.class] || !url.isFileURL) return nil;
    url = [url URLByAppendingPathComponent:@"Library/Application Support/NexaFloatingRemote/endpoint.json"];
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data || data.length > 2048) return nil;
    id value = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![value isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *d = value;
    if (![d[@"port"] isKindOfClass:NSNumber.class] ||
        ![d[@"token"] isKindOfClass:NSString.class]) return nil;
    NSInteger port = [d[@"port"] integerValue];
    if (port < 1 || port > 65535 || [d[@"token"] length] != 72) return nil;
    return d;
}

- (void)request:(NSString *)path method:(NSString *)method completion:(void (^)(NSDictionary *))completion {
    NSDictionary *endpoint = [self endpoint];
    if (!endpoint) { completion(nil); return; }
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%@%@",endpoint[@"port"],path]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = method;
    [request setValue:[@"Bearer " stringByAppendingString:endpoint[@"token"]] forHTTPHeaderField:@"Authorization"];
    if ([method isEqualToString:@"POST"]) request.HTTPBody = [NSData data];
    [[self.network dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSDictionary *result = nil;
        if (!error && [(NSHTTPURLResponse *)response statusCode] == 200 && data.length <= 16384) {
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
            if ([json isKindOfClass:NSDictionary.class]) result = json;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(result); });
    }] resume];
}

- (void)poll {
    if (self.locked || self.polling) return;
    self.polling = YES;
    __weak typeof(self) weakSelf = self;
    [self request:@"/status" method:@"GET" completion:^(NSDictionary *result) {
        NFRController *self = weakSelf;
        if (!self) return;
        self.polling = NO;
        if (self.locked || ![result[@"connected"] boolValue]) {
            self.status = nil;
            [self hide];
            return;
        }
        NSString *session = result[@"session"];
        if (![session isKindOfClass:NSString.class]) { [self hide]; return; }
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
        if ([session isEqualToString:self.dismissedSession]) { [self hide]; return; }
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
    self.window = [[NFRWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.windowLevel = UIWindowLevelAlert + 20;
    self.window.backgroundColor = UIColor.clearColor;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.clearColor;
    self.window.rootViewController = root;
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
    if (!self.moving) { [self placeBubble]; [self styleBubble]; }
    self.bubble.hidden = self.expanded;
    NSInteger delay = [self.prefs[@"autoHide"] integerValue];
    if (!self.moving && !self.expanded) {
        self.bubble.alpha = delay > 0 && CACurrentMediaTime()-self.lastAction > delay ? .28 : 1;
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
    CGFloat h = MIN(510,MAX(440,bounds.size.height-110));
    self.panel = [[UIView alloc] initWithFrame:CGRectMake((bounds.size.width-w)/2,
        (bounds.size.height-h)/2,w,h)];
    self.panel.backgroundColor = [self light] ? [UIColor colorWithWhite:.97 alpha:.98] :
        [UIColor colorWithRed:.045 green:.065 blue:.115 alpha:.98];
    self.panel.layer.cornerRadius = 26;
    self.panel.layer.borderWidth = 1.5;
    self.panel.layer.borderColor = [self accent].CGColor;
    self.panel.layer.shadowColor = UIColor.blackColor.CGColor;
    self.panel.layer.shadowOpacity = .6;
    self.panel.layer.shadowRadius = 22;
    [self.window.rootViewController.view addSubview:self.panel];
    CGFloat scale = MIN(1,(bounds.size.height-32)/h);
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
        CGFloat k = MIN(54,MAX(25,ph/3-3));
        NSArray *cmds = @[@"up",@"left",@"ok",@"right",@"down"];
        NSArray *icons = @[@"chevron.up",@"chevron.left",@"",@"chevron.right",@"chevron.down"];
        NSArray *centers = @[[NSValue valueWithCGPoint:CGPointMake(pw/2,k/2+3)],
            [NSValue valueWithCGPoint:CGPointMake(pw*.23,ph/2)],
            [NSValue valueWithCGPoint:CGPointMake(pw/2,ph/2)],
            [NSValue valueWithCGPoint:CGPointMake(pw*.77,ph/2)],
            [NSValue valueWithCGPoint:CGPointMake(pw/2,ph-k/2-3)]];
        for (NSUInteger i=0;i<cmds.count;i++) {
            UIButton *b = [self command:cmds[i] symbol:icons[i]];
            if (i==2) [b setTitle:@"OK" forState:UIControlStateNormal];
            b.bounds = CGRectMake(0,0,k+10,k); b.center = [centers[i] CGPointValue];
            b.layer.cornerRadius = k/2; [pad addSubview:b];
        }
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
    CGFloat scale = MIN(1,(self.window.bounds.size.height-32)/self.panel.bounds.size.height);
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
    if (![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.springboard"]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC),dispatch_get_main_queue(), ^{
        controller = [NFRController new];
    });
}
