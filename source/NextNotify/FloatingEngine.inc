// Notify Glow - Next Jailbreak | Unified Floating Icon & Medication Engine 1.0.12
#import <CoreMotion/CoreMotion.h>
#import <objc/runtime.h>
#import <notify.h>

static BOOL UVNGFloatingPreview;
static __weak id NGFNativeDispatcher;
static BOOL NGFVoidMethod(Class c,SEL s,unsigned int arguments);
static BOOL NGFClearUsesArray=NO;
static CFStringRef const UVNGTestFloating=CFSTR("com.nextsolution.notifyglow/test-floating");
static CFStringRef const UVNGStopFloating=CFSTR("com.nextsolution.notifyglow/stop-floating");

static id NGFGet(id o, NSString *name) {
    if(!o)return nil;
    @try {return [o valueForKey:name];} @catch(__unused NSException *e){return nil;}
}
static NSString *NGFString(id o, NSString *name) {
    id v=NGFGet(o,name);return [v isKindOfClass:NSString.class] ? v : nil;
}
static id NGFShared(NSString *name) {
    Class c=NSClassFromString(name);
    for(NSString *s in @[@"sharedInstanceIfExists",@"sharedInstance"]){
        SEL sel=NSSelectorFromString(s);
        if([c respondsToSelector:sel]){
            @try {id v=((id(*)(id,SEL))objc_msgSend)(c,sel); if(v)return v;} @catch(__unused NSException *e){}
        }
    }
    return nil;
}
static BOOL NGFReadBool(id o, NSString *name, BOOL fallback) {
    SEL s=NSSelectorFromString(name);
    @try {if([o respondsToSelector:s])return ((BOOL(*)(id,SEL))objc_msgSend)(o,s);}
    @catch(__unused NSException *e){}
    return fallback;
}
static BOOL NGFUnlocked(void) {
    return !NGFReadBool(NGFShared(@"SBLockScreenManager"),@"isUILocked",YES);
}
static BOOL NGFScreenOn(void) {
    return NGFReadBool(NGFShared(@"SBBacklightController"),@"screenIsOn",NO);
}
static BOOL NGFCoverVisible(void) {
    return NGFReadBool(NGFShared(@"SBCoverSheetPresentationManager"),@"isVisible",NO);
}
static NSString *NGFRequestKey(id req) {
    NSString *section=NGFString(req,@"sectionIdentifier"),*identifier=NGFString(req,@"notificationIdentifier");
    if(!identifier.length)identifier=NGFString(req,@"identifier");
    if(!section.length||!identifier.length)return nil;
    return [NSString stringWithFormat:@"%@|%@",section,identifier];
}
static id NGFControllerRequest(id controller) {
    for(NSString *key in @[@"notificationRequest",@"request",@"_notificationRequest"]){
        id r=NGFGet(controller,key);if(NGFRequestKey(r))return r;
    }
    return nil;
}
static BOOL NGFModeAllowed(void) {
    if(!NNLicensed()||!UVNGFloatingEnabled)return NO; // independent of the glow switch
    UIDevice *d=UIDevice.currentDevice;
    d.batteryMonitoringEnabled=YES;
    if(d.batteryLevel>=0&&d.batteryLevel*100<UVNGLowBatteryCutoff)return NO;
    if(UVNGChargingOnly&&d.batteryState==UIDeviceBatteryStateUnplugged)return NO;
    return YES;
}

static NSString *const NGFMedBundle=@"com.nextsolution.medtrack";
static NSDictionary *NGFMedInfo(id req,id content){
    for(id item in @[content?:NSNull.null,req?:NSNull.null,NGFGet(req,@"bulletin")?:NSNull.null]){
        id info=NGFGet(item,@"userInfo");
        if([info isKindOfClass:NSDictionary.class]&&[info[@"floatingEnabled"] respondsToSelector:@selector(boolValue)]&&[info[@"floatingEnabled"] boolValue])return info;
    }
    return nil;
}
static NSString *NGFMedText(id value,NSString *fallback){return [value isKindOfClass:NSString.class]?value:fallback;}
static UIColor *NGFMedColor(NSString *name){
    NSDictionary *map=@{@"White":UIColor.whiteColor,@"Blue":UIColor.systemBlueColor,
        @"Pink":UIColor.systemPinkColor,@"Yellow":UIColor.systemYellowColor,@"Green":UIColor.systemGreenColor,@"Purple":UIColor.systemPurpleColor};
    if([name hasPrefix:@"#"]&&name.length==7){
        unsigned int rgb=0;NSScanner *scan=[NSScanner scannerWithString:[name substringFromIndex:1]];
        if([scan scanHexInt:&rgb]&&scan.isAtEnd)return [UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
    }
    return map[name?:@"Blue"]?:UIColor.systemBlueColor;
}
// A transparent name is drawn within the selected pill artwork.
static void NGFMedName(UIView *surface, NSString *name, CGRect safe, BOOL photo, UIColor *primary, UIColor *secondary){
    if(!surface||safe.size.width<2||safe.size.height<2||!name.length)return;
    NSString *clean=[[name componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@" "];
    clean=[clean stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!clean.length)return;
    if(clean.length>160)clean=[clean substringToIndex:[clean rangeOfComposedCharacterSequenceAtIndex:159].location];
    CGFloat r=0,g=0,b=0,a=0;
    [primary getRed:&r green:&g blue:&b alpha:&a];
    CGFloat light=.2126*r+.7152*g+.0722*b;
    if(secondary){[secondary getRed:&r green:&g blue:&b alpha:&a];light=(light+.2126*r+.7152*g+.0722*b)/2;}
    BOOL white=photo||light<.48;
    UIColor *ink=white?UIColor.whiteColor:[UIColor colorWithWhite:.08 alpha:1];
    UIColor *edge=white?[UIColor colorWithWhite:0 alpha:.72]:[UIColor colorWithWhite:1 alpha:.66];
    CGFloat top=MIN(13.0,safe.size.height*.76),minimum=MIN(top,4.5);
    UIFont *best=nil;NSString *display=clean;NSUInteger lines=1;
    NSMutableParagraphStyle *para=[NSMutableParagraphStyle new];para.alignment=NSTextAlignmentCenter;
    para.lineBreakMode=NSLineBreakByCharWrapping;
    for(CGFloat f=top;f>=minimum-.001;f-=.25){
        UIFont *font=[UIFont systemFontOfSize:f weight:UIFontWeightSemibold];
        CGSize single=[clean sizeWithAttributes:@{NSFontAttributeName:font}];
        if(ceil(single.width)+1<=safe.size.width&&ceil(font.lineHeight)+1<=safe.size.height){best=font;break;}
        if([clean containsString:@" "]&&font.lineHeight*2+1<=safe.size.height){
            CGRect measured=[clean boundingRectWithSize:CGSizeMake(safe.size.width-1,CGFLOAT_MAX)
                options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingUsesFontLeading
                attributes:@{NSFontAttributeName:font,NSParagraphStyleAttributeName:para} context:nil];
            if(ceil(measured.size.height)+1<=safe.size.height&&ceil(measured.size.height)<=ceil(font.lineHeight*2)){best=font;lines=2;break;}
        }
    }
    if(!best){
        best=[UIFont systemFontOfSize:MAX(1,minimum) weight:UIFontWeightSemibold];
        NSUInteger end=clean.length;display=@"…";
        while(end>0){
            NSString *candidate=[[clean substringToIndex:end] stringByAppendingString:@"…"];
            if(ceil([candidate sizeWithAttributes:@{NSFontAttributeName:best}].width)+1<=safe.size.width){display=candidate;break;}
            end=[clean rangeOfComposedCharacterSequenceAtIndex:end-1].location;
        }
    }
    UILabel *label=[[UILabel alloc]initWithFrame:safe];
    label.backgroundColor=UIColor.clearColor;
    label.opaque=NO;label.userInteractionEnabled=NO;label.clipsToBounds=YES;
    label.isAccessibilityElement=NO;label.textAlignment=NSTextAlignmentCenter;
    label.numberOfLines=lines;label.lineBreakMode=lines==2?NSLineBreakByCharWrapping:NSLineBreakByClipping;
    label.font=best;label.textColor=ink;
    NSMutableParagraphStyle *style=[para mutableCopy];style.lineBreakMode=label.lineBreakMode;
    label.attributedText=[[NSAttributedString alloc]initWithString:display attributes:@{
        NSFontAttributeName:best,NSForegroundColorAttributeName:ink,
        NSStrokeColorAttributeName:edge,NSStrokeWidthAttributeName:@(-2.5),
        NSParagraphStyleAttributeName:style}];
    [surface addSubview:label];
}

@interface NGFFloatWindow : UIWindow
@end
@implementation NGFFloatWindow
- (BOOL)canBecomeKeyWindow {return NO;}
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v=[super hitTest:p withEvent:e];
    return (v==self||v==self.rootViewController.view)?nil:v;
}
@end

// Medicine taps follow the rotated visible silhouette, not an oversized square.
@interface NGFFloatArtworkButton : UIButton
@property(nonatomic,weak) UIView *artwork;
@property(nonatomic,strong) UIBezierPath *artworkPath;
@end
@implementation NGFFloatArtworkButton
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if(!self.artwork||!self.artworkPath)return [super pointInside:point withEvent:event];
    CGPoint local=[self.artwork convertPoint:point fromView:self];
    return [self.artworkPath containsPoint:local];
}
@end

@interface NGFFloatBall : NSObject
@property(nonatomic,copy) NSString *section;
@property(nonatomic,copy) NSString *group;
@property(nonatomic,strong) NSMutableOrderedSet<NSString *> *keys;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSDate *> *dates;
@property(nonatomic,strong) UIButton *button;
@property(nonatomic,strong) UIView *rotor;
@property(nonatomic,strong) UIImageView *image;
@property(nonatomic,strong) UILabel *badge;
@property(nonatomic) CGPoint pos;
@property(nonatomic) CGPoint vel;
@property(nonatomic) CGFloat heading;
@property(nonatomic) CGFloat phase;
@property(nonatomic) CGFloat turnBias;
@property(nonatomic) CGFloat angle;
@property(nonatomic) CGFloat spin;
@property(nonatomic) BOOL held;
@property(nonatomic) BOOL preview;
@property(nonatomic) BOOL medicine;
@property(nonatomic,copy) NSString *medName,*medBody,*medForm,*medColor,*medSecondary;
@property(nonatomic,strong) NSData *medPhoto;
@property(nonatomic,strong) id medRequest;
@property(nonatomic,strong) NSDate *medCreated;
@property(nonatomic) BOOL medScore;
@property(nonatomic) CGFloat artWidth,artHeight,artCorner;
@property(nonatomic) int artKind;
@property(nonatomic) CFTimeInterval medBlockedUntil;
@end
@implementation NGFFloatBall
@end

#include "FloatingPanel.inc"
#include "WireView.inc"

@interface NGFFloatEngine : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic,strong) NNWireView *wire;
@property(nonatomic,weak) UIScrollView *panelList;
@property(nonatomic,weak) UIView *resizeCorner;
@property(nonatomic) BOOL panelMoved,panelHeld;   // placed by hand; finger on it now
@property(nonatomic) CGSize panelSize;            // chosen by hand, zero = default
@property(nonatomic) CGFloat panelChrome;         // height of everything but the list
@property(nonatomic) CGPoint panelVelocity;
@property(nonatomic) CGRect panelStart;
@property(nonatomic,copy) NSString *expandedKey;
@property(nonatomic,strong) NGFFloatWindow *window;
@property(nonatomic,strong) CMMotionManager *motion;
@property(nonatomic,strong) CADisplayLink *link;
@property(nonatomic,strong) NSTimer *stateTimer;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NGFFloatBall *> *groups;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSString *> *keyGroups;
@property(nonatomic,strong) NSMutableOrderedSet<NSString *> *attended;
@property(nonatomic,strong) NSArray<NGFFloatBall *> *balls;
@property(nonatomic,strong) NSCache<NSString *,UIImage *> *images;
@property(nonatomic,strong) NSMapTable<NSString *,id> *nativeRequests;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) NGFFloatBall *selected;
@property(nonatomic) CGSize priorSize;
@property(nonatomic) CFTimeInterval priorTime;
@property(nonatomic) CGPoint filteredGravity;
@property(nonatomic) CGPoint sensorBaseline;
@property(nonatomic) BOOL sensorReady;
@property(nonatomic) CGFloat sensorSpin;
@property(nonatomic) NSInteger lastMotionMode;
@property(nonatomic) BOOL suspendedForCenter;
@property(nonatomic) CFTimeInterval centerStart;
@property(nonatomic) BOOL sawCenter;
@property(nonatomic) NSInteger frameCap;
@property(nonatomic) CGFloat diameter;
@property(nonatomic) int lockToken;
@property(nonatomic) int blankToken;
+ (instancetype)shared;
- (void)record:(id)request;
- (void)removeRequest:(id)request;
- (void)removeKeys:(id)requests;
- (void)refresh;
- (void)reload;
- (void)preview;
- (void)stopPreview;
- (void)clear;
- (void)recordMedicine:(id)request;
- (void)showMedicinePanel:(NGFFloatBall *)b;
- (void)medicineTapped:(UIButton *)sender;
@end

@implementation NGFFloatEngine
+ (instancetype)shared {
    static NGFFloatEngine *e;static dispatch_once_t once;
    dispatch_once(&once,^{e=[NGFFloatEngine new];});
    return e;
}
- (instancetype)init {
    if((self=[super init])){
        _groups=[NSMutableDictionary new];_keyGroups=[NSMutableDictionary new];
        _attended=[NSMutableOrderedSet new];_balls=@[];_images=[NSCache new];_images.countLimit=96;
        _nativeRequests=[NSMapTable strongToStrongObjectsMapTable];
        _lastMotionMode=-1;
        _motion=[CMMotionManager new];_motion.deviceMotionUpdateInterval=1.0/60.0;
        _motion.accelerometerUpdateInterval=1.0/60.0;
        _lockToken=-1;_blankToken=-1;
        __weak typeof(self) weak=self;
        int t=-1;
        if(notify_register_dispatch("com.apple.springboard.lockstate",&t,dispatch_get_main_queue(),^(__unused int token){[weak refresh];})==NOTIFY_STATUS_OK)_lockToken=t;
        t=-1;
        if(notify_register_dispatch("com.apple.springboard.hasBlankedScreen",&t,dispatch_get_main_queue(),^(__unused int token){[weak refresh];})==NOTIFY_STATUS_OK)_blankToken=t;
        [[NSNotificationCenter defaultCenter] addObserverForName:UIDeviceOrientationDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){[weak refresh];}];
        [[NSNotificationCenter defaultCenter] addObserverForName:NSProcessInfoPowerStateDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){[weak refresh];}];
    }
    return self;
}
- (BOOL)blanked {
    if(self.blankToken<0)return NO;
    uint64_t state=0;
    return notify_get_state(self.blankToken,&state)==NOTIFY_STATUS_OK&&state!=0;
}
- (BOOL)locked {
    if(!NGFUnlocked())return YES;
    uint64_t state=0;
    return self.lockToken>=0&&notify_get_state(self.lockToken,&state)==NOTIFY_STATUS_OK&&state!=0;
}
- (void)pause {
    [self.link invalidate];self.link=nil;self.priorTime=0;self.frameCap=0;self.sensorReady=NO;self.filteredGravity=CGPointZero;self.sensorSpin=0;
    if(self.motion.deviceMotionActive)[self.motion stopDeviceMotionUpdates];
    if(self.motion.accelerometerActive)[self.motion stopAccelerometerUpdates];
    self.window.hidden=YES;
    for(NGFFloatBall *b in self.balls){b.held=NO;}
}
- (BOOL)ensureWindow {
    UIWindowScene *scene=nil;
    for(UIScene *s in UIApplication.sharedApplication.connectedScenes){
        if(![s isKindOfClass:UIWindowScene.class])continue;
        UIWindowScene *candidate=(UIWindowScene *)s;
        if(candidate.screen!=UIScreen.mainScreen)continue;
        if(!scene||s.activationState==UISceneActivationStateForegroundActive)scene=candidate;
        if(s.activationState==UISceneActivationStateForegroundActive)break;
    }
    if(!scene)return NO;
    if(self.window&&self.window.windowScene==scene)return YES;
    self.window.hidden=YES;
    [self.panel removeFromSuperview];self.panel=nil;[self.wire removeFromSuperview];self.wire=nil;self.selected=nil;[self spotlight:nil];
    NGFFloatWindow *w=[[NGFFloatWindow alloc]initWithWindowScene:scene];
    w.frame=scene.coordinateSpace.bounds;w.windowLevel=UIWindowLevelAlert+119;
    w.backgroundColor=UIColor.clearColor;w.hidden=YES;w.opaque=NO;
    UIViewController *vc=[UIViewController new];vc.view.backgroundColor=UIColor.clearColor;
    vc.view.opaque=NO;vc.view.frame=w.bounds;vc.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    w.rootViewController=vc;self.window=w;self.priorSize=CGSizeZero;
    for(NGFFloatBall *b in self.balls)[vc.view addSubview:b.button];
    return YES;
}
- (void)updateRate:(NSInteger)cap {
    if(!self.link||self.frameCap==cap)return;
    self.frameCap=cap;
    self.link.preferredFrameRateRange=CAFrameRateRangeMake(MIN(30,cap),cap,cap);
}
- (void)refresh {
    // Expire previews and stale overlay state without altering any medication record.
    NSMutableArray *expired=[NSMutableArray new];
    for(NGFFloatBall *b in self.balls)if(b.medicine&&b.medCreated&&[NSDate.date timeIntervalSinceDate:b.medCreated]>(b.preview?120:43200))[expired addObjectsFromArray:b.keys.array];
    if(expired.count){for(NSString *k in expired)[self attend:k];return;}
    if(self.groups.count==0){
        [self pause];self.suspendedForCenter=NO;self.sawCenter=NO;[self.stateTimer invalidate];self.stateTimer=nil;
        [self.panel removeFromSuperview];self.panel=nil;[self.wire removeFromSuperview];self.wire=nil;self.selected=nil;[self spotlight:nil];self.window=nil;
        return;
    }
    if(!self.stateTimer){
        __weak typeof(self) weak=self;
        self.stateTimer=[NSTimer timerWithTimeInterval:.5 repeats:YES block:^(__unused NSTimer *t){[weak refresh];}];
        [[NSRunLoop mainRunLoop]addTimer:self.stateTimer forMode:NSRunLoopCommonModes];
    }
    BOOL cover=NGFCoverVisible();
    if(self.suspendedForCenter){
        if(cover)self.sawCenter=YES;
        if(!cover&&(self.sawCenter||CACurrentMediaTime()-self.centerStart>2.5))self.suspendedForCenter=NO;
    }
    if([self locked]||[self blanked]||!NGFScreenOn()||cover||self.suspendedForCenter||
       (!NGFModeAllowed()&&!UVNGFloatingPreview)){
        [self.panel removeFromSuperview];self.panel=nil;[self.wire removeFromSuperview];self.wire=nil;self.selected=nil;[self spotlight:nil];
        [self pause];return;
    }
    if(![self ensureWindow]){[self pause];return;}
    self.window.frame=self.window.windowScene.coordinateSpace.bounds;
    self.window.rootViewController.view.frame=self.window.bounds;
    self.window.hidden=NO;
    if(!self.link){
        self.priorTime=0;
        if(self.motion.deviceMotionAvailable)[self.motion startDeviceMotionUpdates];
        else if(self.motion.accelerometerAvailable)[self.motion startAccelerometerUpdates];
        self.link=[CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    NSInteger maxFPS=MAX(30,MIN(120,UIScreen.mainScreen.maximumFramesPerSecond));
    if(NSProcessInfo.processInfo.lowPowerModeEnabled)maxFPS=MIN(maxFPS,60);
    if(NSProcessInfo.processInfo.thermalState>=NSProcessInfoThermalStateSerious)maxFPS=MIN(maxFPS,30);
    [self updateRate:maxFPS];
}
- (void)rebuild {
    self.balls=[self.groups.allValues sortedArrayUsingComparator:^NSComparisonResult(NGFFloatBall *a,NGFFloatBall *b){return [a.group compare:b.group];}];
    if(!self.groups.count){[self refresh];return;}
    [self refresh];self.priorSize=CGSizeZero;
}
- (void)styleMedicine:(NGFFloatBall *)b diameter:(CGFloat)d {
    b.button.bounds=CGRectMake(0,0,d,d);b.button.center=b.pos;
    b.button.backgroundColor=UIColor.clearColor;
    b.rotor.bounds=b.button.bounds;b.rotor.center=CGPointMake(d/2,d/2);
    for(UIView *v in b.rotor.subviews)[v removeFromSuperview];
    b.badge.hidden=YES;b.image.hidden=YES;
    [b.image.layer removeAllAnimations];[b.button.layer removeAllAnimations];
    UIColor *color=NGFMedColor(b.medColor);
    NSString *kind=[b.medForm isEqualToString:@"Tablet"]?@"Round":b.medForm;
    BOOL capsule=[kind isEqualToString:@"Capsule"],round=[kind isEqualToString:@"Round"];
    BOOL diamond=[kind isEqualToString:@"Diamond"],oval=[kind isEqualToString:@"Oval"]||[kind isEqualToString:@"Softgel"];
    BOOL oblong=[kind isEqualToString:@"Oblong"];
    if(!(capsule||round||diamond||oval||oblong))capsule=YES;
    UIImage *photo=b.medPhoto.length&&b.medPhoto.length<=2400?[UIImage imageWithData:b.medPhoto]:nil;
    UIView *art=nil;UIBezierPath *hitPath=nil;
    if(photo&&photo.size.width>0&&photo.size.height>0){
        CGFloat ratio=MIN(d/photo.size.width,d/photo.size.height);
        CGFloat pw=photo.size.width*ratio,ph=photo.size.height*ratio;
        b.artWidth=pw;b.artHeight=ph;b.artKind=0;b.artCorner=MIN(5,MIN(pw,ph)/2);
        UIImageView *iv=[[UIImageView alloc]initWithImage:photo];
        iv.frame=CGRectMake((d-pw)/2,(d-ph)/2,pw,ph);iv.contentMode=UIViewContentModeScaleAspectFit;
        iv.layer.cornerRadius=5;iv.clipsToBounds=YES;art=iv;hitPath=[UIBezierPath bezierPathWithRoundedRect:iv.bounds cornerRadius:5];
        NGFMedName(iv,b.medName,CGRectInset(iv.bounds,pw*.08,ph*.20),YES,color,nil);
    }else{
        CGFloat pw=d*(round?.86:diamond?.88:.96),ph=d*(round?.86:diamond?.88:oval?.64:.49);
        b.artWidth=pw;b.artHeight=ph;b.artKind=(round||oval)?1:diamond?2:0;b.artCorner=capsule?ph/2:ph*.32;
        CGRect r=CGRectMake(0,0,pw,ph);UIBezierPath *path;
        if(diamond){path=[UIBezierPath bezierPath];[path moveToPoint:CGPointMake(pw/2,0)];[path addLineToPoint:CGPointMake(pw,ph/2)];[path addLineToPoint:CGPointMake(pw/2,ph)];[path addLineToPoint:CGPointMake(0,ph/2)];[path closePath];}
        else if(round||oval)path=[UIBezierPath bezierPathWithOvalInRect:r];
        else path=[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:capsule?ph/2:ph*.32];
        UIView *inside=[[UIView alloc]initWithFrame:CGRectMake((d-pw)/2,(d-ph)/2,pw,ph)];
        inside.backgroundColor=color;CAShapeLayer *mask=[CAShapeLayer layer];mask.frame=r;mask.path=path.CGPath;inside.layer.mask=mask;
        if(capsule){UIView *half=[[UIView alloc]initWithFrame:CGRectMake(pw/2,0,pw/2,ph)];half.backgroundColor=NGFMedColor(b.medSecondary?:@"White");[inside addSubview:half];}
        CAGradientLayer *shine=[CAGradientLayer layer];shine.frame=r;shine.colors=@[(__bridge id)[UIColor.whiteColor colorWithAlphaComponent:.62].CGColor,(__bridge id)UIColor.clearColor.CGColor,(__bridge id)[UIColor.blackColor colorWithAlphaComponent:.20].CGColor];[inside.layer addSublayer:shine];
        if(b.medScore){UIView *score=[[UIView alloc]initWithFrame:CGRectMake(pw/2-.5,ph*.125,1,ph*.75)];score.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.16];[inside addSubview:score];}
        CGFloat sx=diamond?.48:round?.80:oval?.84:.85,sy=diamond?.44:round?.58:oval?.55:.70;
        NGFMedName(inside,b.medName,CGRectMake(pw*(1-sx)/2,ph*(1-sy)/2,pw*sx,ph*sy),NO,color,capsule?NGFMedColor(b.medSecondary?:@"White"):nil);
        CAShapeLayer *border=[CAShapeLayer layer];border.frame=r;border.path=path.CGPath;border.fillColor=UIColor.clearColor.CGColor;border.strokeColor=[UIColor.blackColor colorWithAlphaComponent:.10].CGColor;border.lineWidth=.6;[inside.layer addSublayer:border];art=inside;hitPath=path;
    }
    art.userInteractionEnabled=NO;[b.rotor addSubview:art];b.rotor.alpha=UVNGIconOpacity;
    if([b.button isKindOfClass:NGFFloatArtworkButton.class]){NGFFloatArtworkButton *button=(NGFFloatArtworkButton *)b.button;button.artwork=art;button.artworkPath=hitPath;}
    b.button.layer.shadowColor=color.CGColor;b.button.layer.shadowOpacity=UVNGFloatingGlow;
    b.button.layer.shadowRadius=6+UVNGFloatingGlow*6;b.button.layer.shadowOffset=CGSizeZero;
    b.button.layer.shadowPath=[UIBezierPath bezierPathWithRoundedRect:art.frame cornerRadius:MIN(b.artWidth,b.artHeight)/2].CGPath;
    if(UVNGFloatingRotation<=.001)b.angle=0;
    b.rotor.transform=CGAffineTransformMakeRotation(b.angle);
    b.button.accessibilityLabel=[NSString stringWithFormat:@"%@ medication reminder",b.medName];b.button.accessibilityHint=@"Opens Taken and Skip";
}
- (void)style:(NGFFloatBall *)b {
    CGFloat d=self.diameter>0?self.diameter:UVNGFloatingSize;
    if(b.medicine){[self styleMedicine:b diameter:d];return;}
    b.button.bounds=CGRectMake(0,0,d,d);b.button.center=b.pos;
    b.button.backgroundColor=UIColor.clearColor;
    b.rotor.bounds=b.button.bounds;b.rotor.center=CGPointMake(d/2,d/2);
    b.image.frame=b.rotor.bounds;b.image.alpha=UVNGIconOpacity;
    if(UVNGFloatingRotation<=.001){b.angle=0;b.rotor.transform=CGAffineTransformIdentity;}
    b.image.layer.cornerRadius=UVNGIconShape==2?d/2:d*.23;
    b.image.clipsToBounds=YES;
    UIColor *c=UVNGColorForIdentifier(b.section);
    b.button.layer.shadowColor=c.CGColor;b.button.layer.shadowOffset=CGSizeZero;
    b.button.layer.shadowOpacity=UVNGFloatingGlow;b.button.layer.shadowRadius=6+UVNGFloatingGlow*6;
    b.button.layer.shadowPath=[UIBezierPath bezierPathWithRoundedRect:b.button.bounds cornerRadius:b.image.layer.cornerRadius].CGPath;
    CGFloat bh=MIN(15,MAX(10,d*.25));
    b.badge.font=[UIFont monospacedDigitSystemFontOfSize:bh*.68 weight:UIFontWeightSemibold];
    b.badge.text=b.keys.count>99?@"99+":[NSString stringWithFormat:@"%lu",(unsigned long)b.keys.count];
    CGFloat bw=MAX(bh,ceil([b.badge.text sizeWithAttributes:@{NSFontAttributeName:b.badge.font}].width)+5);
    b.badge.bounds=CGRectMake(0,0,bw,bh);
    b.badge.center=CGPointMake(d-1,1);
    b.badge.layer.cornerRadius=bh/2;
    b.badge.layer.borderWidth=.65;
    b.button.accessibilityLabel=[NSString stringWithFormat:@"%@, %lu notifications",b.section,(unsigned long)b.keys.count];
    [b.image.layer removeAllAnimations];[b.button.layer removeAnimationForKey:@"ng.shadowOpacity"];
    if(UVNGIconAnimation==1)UVNGAnimate(b.image.layer,@"opacity",@1,@.55,.7,YES);
    else if(UVNGIconAnimation==2)UVNGAnimate(b.image.layer,@"transform.scale",@.92,@1.08,.6,YES);
    else if(UVNGIconAnimation==3)UVNGAnimate(b.image.layer,@"transform.rotation.z",@0,@(2*M_PI),2,NO);
    else if(UVNGIconAnimation==4)UVNGAnimate(b.button.layer,@"shadowOpacity",@.1,@(UVNGFloatingGlow),.5,YES);
    else [b.button.layer removeAnimationForKey:@"ng.shadowOpacity"];
}
- (NGFFloatBall *)newBall:(NSString *)section group:(NSString *)group preview:(BOOL)preview {
    NGFFloatBall *b=[NGFFloatBall new];b.section=section;b.group=group;b.preview=preview;
    b.keys=[NSMutableOrderedSet new];b.dates=[NSMutableDictionary new];
    b.button=[[NGFFloatArtworkButton alloc]initWithFrame:CGRectZero];b.button.clipsToBounds=NO;
    UIImage *im=[self.images objectForKey:section];
    if(!im){im=UVNGAppIcon(section);if(im)[self.images setObject:im forKey:section];}
    b.image=[[UIImageView alloc]initWithImage:im?:[UIImage systemImageNamed:UVNGSymbolForIdentifier(section)]];
    b.image.userInteractionEnabled=NO;b.image.contentMode=UIViewContentModeScaleAspectFit;
    b.image.tintColor=UVNGColorForIdentifier(section);
    b.rotor=[UIView new];b.rotor.userInteractionEnabled=NO;b.rotor.clipsToBounds=NO;
    [b.rotor addSubview:b.image];[b.button addSubview:b.rotor];
    b.badge=[UILabel new];b.badge.userInteractionEnabled=NO;b.badge.textAlignment=NSTextAlignmentCenter;
    b.badge.font=[UIFont systemFontOfSize:11 weight:UIFontWeightBold];b.badge.textColor=UIColor.whiteColor;
    b.badge.backgroundColor=[UIColor colorWithRed:.90 green:.16 blue:.23 alpha:1];b.badge.clipsToBounds=YES;
    b.badge.layer.borderWidth=1;b.badge.layer.borderColor=UIColor.whiteColor.CGColor;
    [b.button addSubview:b.badge];
    [b.button addTarget:self action:@selector(hold:) forControlEvents:UIControlEventTouchDown];
    [b.button addTarget:self action:@selector(releaseBall:) forControlEvents:UIControlEventTouchCancel|UIControlEventTouchUpOutside];
    [b.button addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];
    CGSize size=self.window?self.window.bounds.size:UIScreen.mainScreen.bounds.size;
    // Spawn at distributed positions and independently seeded directions.
    CGFloat unit=(CGFloat)arc4random_uniform(10000)/10000.0;
    CGFloat unit2=(CGFloat)arc4random_uniform(10000)/10000.0;
    b.heading=unit*2*M_PI;
    b.phase=unit2*2*M_PI;
    b.turnBias=(arc4random_uniform(2)?1:-1)*(.13+.26*unit2);
    b.spin=(arc4random_uniform(2)?1:-1)*(.55+unit*.85);
    CGFloat margin=UVNGFloatingSize*.74+4;
    b.pos=CGPointMake(margin+unit*MAX(1,size.width-2*margin),
                      margin+unit2*MAX(1,size.height-2*margin));
    // Best-of-eight candidate positions keeps new icons away from occupied space.
    CGFloat best=-1;
    for(NSUInteger i=0;i<8;i++){
        CGPoint q=CGPointMake(margin+arc4random_uniform(10000)/10000.0*MAX(1,size.width-2*margin),
                              margin+arc4random_uniform(10000)/10000.0*MAX(1,size.height-2*margin));
        CGFloat nearest=CGFLOAT_MAX;
        for(NGFFloatBall *other in self.balls){CGFloat dx=q.x-other.pos.x,dy=q.y-other.pos.y;nearest=MIN(nearest,dx*dx+dy*dy);}
        if(nearest>best){best=nearest;b.pos=q;}
        if(nearest>pow(UVNGFloatingSize*2.5,2))break;
    }
    CGFloat initial=155*UVNGFloatingSpeed;
    b.vel=UVNGFloatingMotionMode==1?CGPointMake(cos(b.heading)*initial,sin(b.heading)*initial):CGPointZero;
    self.groups[group]=b;
    [self.window.rootViewController.view addSubview:b.button];
    return b;
}
- (void)addKey:(NSString *)key section:(NSString *)section date:(NSDate *)date preview:(BOOL)preview {
    if(!key.length||!section.length||self.keyGroups[key]||[self.attended containsObject:key])return;
    NSString *group=preview?[@"preview|" stringByAppendingString:section]:section;
    NGFFloatBall *b=self.groups[group];BOOL fresh=!b;
    if(!b)b=[self newBall:section group:group preview:preview];
    [b.keys addObject:key];b.dates[key]=date?:NSDate.date;self.keyGroups[key]=group;
    if(fresh)[self rebuild];
    [self style:b];
}
- (void)recordMedicine:(id)request {
    NSString *key=NGFRequestKey(request);if(!key.length)return;
    id content=NGFGet(request,@"content");NSDictionary *info=NGFMedInfo(request,content);
    NSString *subtitle=NGFString(content,@"subtitle")?:NGFString(request,@"subtitle");
    NSArray *parts=[subtitle componentsSeparatedByString:@" • "];
    BOOL v2=parts.count==13&&[parts[0] isEqualToString:@"Floating2"];
    BOOL marked=v2||(parts.count==5&&[parts[0] isEqualToString:@"Floating"]);
    if(!marked&&!info)return;
    NSString *title=NGFString(content,@"title")?:NGFString(request,@"title");if(!title.length)return;
    BOOL preview=[title isEqualToString:@"MedTrack test pill"];
    NSString *name=NGFMedText(info[@"floatingName"],title);
    for(NSString *prefix in @[@"Time for ",@"Still waiting: "])if([name hasPrefix:prefix]){name=[name substringFromIndex:prefix.length];break;}
    if(preview)name=@"Test pill";
    NSString *thread=NGFString(content,@"threadIdentifier")?:NGFString(request,@"threadIdentifier");
    NSString *identity=[thread hasPrefix:@"medtrack.float."]?thread:nil;
    id mid=info[@"medicineID"]?:info[@"medicationID"],day=info[@"scheduledDay"];
    if(!identity&&[mid isKindOfClass:NSString.class]&&[day isKindOfClass:NSNumber.class])identity=[NSString stringWithFormat:@"%@.%lld",mid,[day longLongValue]];
    NSString *group=preview?@"medicine|preview":[@"medicine|" stringByAppendingString:identity?:key];
    NGFFloatBall *b=self.groups[group];
    if([self.attended containsObject:key]&&!preview)return;
    if(b&&[b.keys containsObject:key]&&!preview){b.medRequest=request;return;}
    BOOL fresh=!b;
    if(fresh){
        NSUInteger count=0;for(NGFFloatBall *other in self.balls)if(other.medicine)count++;
        if(count>=12||self.groups.count>=64)return;
        b=[self newBall:NGFMedBundle group:group preview:preview];b.medicine=YES;
    }else{
        // A repeat replaces the exact request within the same scheduled dose group.
        // A late removal for the old request cannot remove the newer pill.
        for(NSString *old in b.keys.array){[self.keyGroups removeObjectForKey:old];[self.nativeRequests removeObjectForKey:old];if(![old isEqualToString:key]){[self.attended addObject:old];if(self.attended.count>2048)[self.attended removeObjectAtIndex:0];}}
        [b.keys removeAllObjects];[b.dates removeAllObjects];
    }
    b.medRequest=request;b.medCreated=NSDate.date;b.medBlockedUntil=0;b.medName=name;
    b.medBody=NGFString(content,@"message")?:NGFString(content,@"body")?:@"Review the scheduled dose.";
    b.medForm=marked?parts[1]:NGFMedText(info[@"floatingForm"],@"Round");
    b.medColor=marked?parts[2]:NGFMedText(info[@"floatingColor"],@"Blue");
    b.medSecondary=v2?parts[5]:NGFMedText(info[@"floatingSecondary"],@"White");
    b.medScore=v2?[parts[6] isEqualToString:@"1"]:([info[@"floatingScore"] isKindOfClass:NSNumber.class]?[info[@"floatingScore"] boolValue]:[b.medForm isEqualToString:@"Round"]);
    b.medPhoto=[info[@"floatingPhoto"] isKindOfClass:NSData.class]&&[info[@"floatingPhoto"] length]<=2400?info[@"floatingPhoto"]:nil;
    [b.keys addObject:key];b.dates[key]=NSDate.date;self.keyGroups[key]=group;
    [self.nativeRequests setObject:request forKey:key];
    if(fresh)[self rebuild];[self style:b];
    if(self.selected==b)[self showMedicinePanel:b];
}
- (void)record:(id)request {
    if(!NGFModeAllowed())return;
    if(UVNGFloatingMedicinePills&&[NGFString(request,@"sectionIdentifier") isEqualToString:NGFMedBundle]){
        [self recordMedicine:request];return;
    }
    NSString *key=NGFRequestKey(request),*section=NGFString(request,@"sectionIdentifier");
    if(!key||!UVNGAppAllowed(section)||!UVNGFloatingAppSelected(section))return;
    id stamp=NGFGet(request,@"timestamp");
    // iOS can hand the same notification back under a new identifier after unlock.
    if([self.attended containsObject:[self stampKey:request]?:@""])return;
    [self.nativeRequests setObject:request forKey:key];
    [self addKey:key section:section date:[stamp isKindOfClass:NSDate.class]?stamp:nil preview:NO];
}
- (void)attend:(NSString *)key {
    if(!key)return;
    NSString *group=self.keyGroups[key];NGFFloatBall *b=group?self.groups[group]:nil;
    if(!b)return;
    [self.attended addObject:key];
    if(self.attended.count>2048)[self.attended removeObjectAtIndex:0];
    [b.keys removeObject:key];[b.dates removeObjectForKey:key];[self.keyGroups removeObjectForKey:key];[self.nativeRequests removeObjectForKey:key];
    if(!b.keys.count){
        [b.button removeFromSuperview];[self.groups removeObjectForKey:group];
        if(self.selected==b)[self closePanel];
        [self rebuild];
    }else{
        [self style:b];
        if(self.selected==b)[self showPanel:b];
    }
    UVNGFloatingPreview=NO;
    for(NGFFloatBall *other in self.balls)if(other.preview&&!other.medicine){UVNGFloatingPreview=YES;break;}
    [self refresh];
}
- (NSString *)stampKey:(id)request {
    id stamp=NGFGet(request,@"timestamp");NSString *section=NGFString(request,@"sectionIdentifier");
    return section.length&&[stamp isKindOfClass:NSDate.class]?[NSString stringWithFormat:@"%@@%.3f",section,[stamp timeIntervalSince1970]]:nil;
}
// A destination the dispatcher knows and that holds this request.
- (id)destinationFor:(id)request dispatcher:(id)dispatcher {
    id wrapper=NGFGet(UIApplication.sharedApplication,@"notificationDispatcher"),holds=NGFGet(request,@"requestDestinations");
    SEL registered=NSSelectorFromString(@"_isRegisteredDestination:");
    if(![dispatcher respondsToSelector:registered])return nil;
    for(NSString *name in @[@"notificationCenterDestination",@"lockScreenDestination",@"bannerDestination"]){
        id candidate=NGFGet(wrapper,name);
        NSString *identifier=NGFString(candidate,@"identifier")?:NGFString(candidate,@"destinationIdentifier");
        if(!candidate||!identifier.length||![holds respondsToSelector:@selector(containsObject:)]||![holds containsObject:identifier])continue;
        if(((BOOL(*)(id,SEL,id))objc_msgSend)(dispatcher,registered,candidate))return candidate;
    }
    return nil;
}
// The same request SpringBoard makes when a notification is cleared by hand.
- (void)clearNative:(NSArray *)requests {
    if(!requests.count||[self locked])return;
    id dispatcher=NGFGet(NGFGet(UIApplication.sharedApplication,@"notificationDispatcher"),@"dispatcher")?:NGFNativeDispatcher;
    SEL clear=NSSelectorFromString(@"destination:requestsClearingNotificationRequests:");
    BOOL supported=dispatcher&&NGFVoidMethod([dispatcher class],clear,4);
    NSLog(@"[Next Notify] attend: clear supported=%d",supported);
    if(!supported)return;
    @try {
        id list=NGFClearUsesArray?(id)requests:(id)[NSSet setWithArray:requests];
        ((void(*)(id,SEL,id,id))objc_msgSend)(dispatcher,clear,[self destinationFor:requests.firstObject dispatcher:dispatcher],list);
    }@catch(NSException *e){NSLog(@"[Next Notify] attend: clear failed %@",e.name);}
}
- (void)removeRequest:(id)request {[self attend:NGFRequestKey(request)];}
- (void)removeKeys:(id)requests {
    NGFClearUsesArray=[requests isKindOfClass:NSArray.class];
    if([requests conformsToProtocol:@protocol(NSFastEnumeration)]){
        for(id req in requests)[self removeRequest:req];
    }else [self removeRequest:requests];
}
- (void)closePanel {
    [self.panel removeFromSuperview];self.panel=nil;[self.wire removeFromSuperview];self.wire=nil;self.selected.held=NO;self.selected=nil;[self spotlight:nil];
}
// Ring and glow on the tapped icon, everything else dimmed. nil restores all.
- (void)spotlight:(NGFFloatBall *)chosen {
    for(NGFFloatBall *b in self.balls){
        b.button.alpha=!chosen||b==chosen?1:.4;
        CALayer *ring=nil;for(CALayer *l in b.rotor.layer.sublayers)if([l.name isEqualToString:@"nn.ring"]){ring=l;break;}
        if(b!=chosen){if(ring){[ring removeFromSuperlayer];[self style:b];}continue;}
        [ring removeFromSuperlayer];
        CAShapeLayer *line=[CAShapeLayer layer];line.name=@"nn.ring";
        CGFloat fill=1,d=b.rotor.bounds.size.width;UIColor *tint=NNIconColor(b.image.image,UVNGColorForIdentifier(b.section),&fill);
        CGFloat inset=d*(1-fill)/2;
        line.path=[UIBezierPath bezierPathWithRoundedRect:CGRectInset(b.rotor.bounds,inset-2,inset-2) cornerRadius:b.image.layer.cornerRadius*fill+2].CGPath;
        line.fillColor=UIColor.clearColor.CGColor;line.strokeColor=UIColor.whiteColor.CGColor;line.lineWidth=3;
        [b.rotor.layer addSublayer:line];
        [b.button.layer removeAnimationForKey:@"ng.shadowOpacity"];
        b.button.layer.shadowColor=tint.CGColor;b.button.layer.shadowOpacity=1;b.button.layer.shadowRadius=16;
        [b.button.superview bringSubviewToFront:b.button];
    }
}
- (NGFFloatBall *)ballForButton:(UIButton *)button {
    for(NGFFloatBall *b in self.balls)if(b.button==button)return b;
    return nil;
}
- (void)hold:(UIButton *)sender {NGFFloatBall *b=[self ballForButton:sender];b.held=YES;b.vel=CGPointZero;}
- (void)releaseBall:(UIButton *)sender {[self ballForButton:sender].held=NO;}
- (void)tap:(UIButton *)sender {
    NGFFloatBall *b=[self ballForButton:sender];if(!b)return;b.held=NO;
    if([self locked]||!NGFScreenOn()||NGFCoverVisible()){[self refresh];return;}
    // Every new opening starts at the default place and size.
    self.expandedKey=[self newestFirst:b].firstObject;self.panelMoved=NO;self.panelSize=CGSizeZero;self.panelVelocity=CGPointZero;
    [self showPanel:b];
}
- (NSArray<NSString *> *)newestFirst:(NGFFloatBall *)b {
    return [b.keys.array sortedArrayUsingComparator:^NSComparisonResult(NSString *x,NSString *y){return [b.dates[y]?:NSDate.distantPast compare:b.dates[x]?:NSDate.distantPast];}];
}
- (UIButton *)panelButton:(NSString *)title action:(SEL)action tag:(NSInteger)tag {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [b setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    b.backgroundColor=UIColor.tertiarySystemBackgroundColor;b.layer.cornerRadius=10;b.tag=tag;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
- (UIStackView *)actionsFor:(NGFFloatBall *)b index:(NSInteger)i large:(BOOL)large {
    UIColor *ink=UIColor.labelColor;CGFloat height=large?66:44,corner=large?18:14;
    UIButton *open=NNPanelButton(@"Open",large?@"arrow.up.forward.app":nil,NNTone(0x0a72e8,0x0a72e8),UIColor.whiteColor,height,corner,i,self,@selector(openTapped:));
    open.enabled=!b.preview;
    UIButton *again=NNPanelButton(@"Preview",large?@"eye":nil,large?NNTone(0xe4e9f1,0x343c49):NNTone(0xe9edf4,0x3b4553),ink,height,corner,i,self,@selector(previewTapped:));
    UIButton *done=NNPanelButton(@"Attend",large?@"checkmark.circle":nil,NNTone(0xd9f2e0,0x1f4a2d),NNTone(0x0d5b26,0x8bf0a8),height,corner,i,self,@selector(attendTapped:));
    UIStackView *row=NNPanelStack(UILayoutConstraintAxisHorizontal,large?9:8,@[open,again,done]);row.distribution=UIStackViewDistributionFillEqually;return row;
}
- (void)showPanel:(NGFFloatBall *)b {
    if(b.medicine){[self showMedicinePanel:b];return;}
    BOOL fresh=!self.panel||self.selected!=b;
    NNWireView *wire=fresh?nil:self.wire;
    [self closePanel];if(!b||!b.keys.count||[self locked])return;
    UIView *root=self.window.rootViewController.view;if(!root)return;
    self.selected=b;b.held=YES;b.vel=CGPointZero;
    CGFloat W=root.bounds.size.width,w=MIN(378,W-24),inner;
    if(self.panelSize.width>0)w=MIN(self.panelSize.width,W-16);
    inner=w-32;
    NSUInteger count=b.keys.count;BOOL single=count==1;
    if(![b.keys containsObject:self.expandedKey?:@""])self.expandedKey=[self newestFirst:b].firstObject;

    // Header: whose notifications these are
    UIImageView *icon=[[UIImageView alloc]initWithImage:UVNGAppIcon(b.section)?:b.image.image];
    icon.contentMode=UIViewContentModeScaleAspectFill;icon.clipsToBounds=YES;icon.layer.cornerRadius=11;icon.layer.cornerCurve=kCACornerCurveContinuous;
    [icon.widthAnchor constraintEqualToConstant:46].active=YES;[icon.heightAnchor constraintEqualToConstant:46].active=YES;
    UILabel *name=NNPanelLabel(NNAppName(b.section),18,UIFontWeightBold,UIColor.labelColor,1);
    name.adjustsFontSizeToFitWidth=YES;name.minimumScaleFactor=.8;name.accessibilityTraits=UIAccessibilityTraitHeader;
    NSString *summary=[NSString stringWithFormat:@"%lu %@%@",(unsigned long)count,b.preview?@"sample ":@"",single?@"notification":@"notifications"];
    UIStackView *who=NNPanelStack(UILayoutConstraintAxisVertical,1,@[name,NNPanelLabel(summary,13,UIFontWeightRegular,NNTone(0x5c6169,0xa9b2be),1)]);
    UIStackView *header=NNPanelStack(UILayoutConstraintAxisHorizontal,12,@[icon,who]);header.alignment=UIStackViewAlignmentCenter;
    if(!single){
        UIButton *all=NNPanelButton(@"Attend all",nil,UIColor.clearColor,NNTone(0x147a34,0x6ce08c),44,10,0,self,@selector(attendAllTapped:));
        [all setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [all setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [header addArrangedSubview:all];[header setCustomSpacing:4 afterView:who];
    }
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem];
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill" withConfiguration:[[UIImageSymbolConfiguration configurationWithPointSize:26 weight:UIImageSymbolWeightRegular]
        configurationByApplyingConfiguration:[UIImageSymbolConfiguration configurationWithPaletteColors:@[NNTone(0x5c6169,0xc4ccd6),NNTone(0xe1e5ec,0x343c49)]]]] forState:UIControlStateNormal];
    close.accessibilityLabel=@"Close";[close addTarget:self action:@selector(closeTapped:) forControlEvents:UIControlEventTouchUpInside];
    [close.widthAnchor constraintEqualToConstant:36].active=YES;[close.heightAnchor constraintEqualToConstant:44].active=YES;
    [header addArrangedSubview:close];

    // Messages, newest first
    UIStackView *list=NNPanelStack(UILayoutConstraintAxisVertical,10,@[]);
    for(NSString *key in [self newestFirst:b]){
        NSInteger i=(NSInteger)[b.keys indexOfObject:key];
        NSDictionary *text=b.preview?@{@"title":@"Sample message",@"body":@"The sender and the message of a real notification appear here."}:NNNotificationText([self.nativeRequests objectForKey:key]);
        BOOL expanded=single||[key isEqualToString:self.expandedKey];
        NSString *title=[text[@"title"] length]?text[@"title"]:NNAppName(b.section),*body=[text[@"body"] length]?text[@"body"]:@"New notification";
        NNMessageCard *card=[[NNMessageCard alloc]initWithTitle:title body:body time:NNPanelTime(b.dates[key]?:NSDate.date) lines:expanded?(self.panelSize.height>0?0:4):1 width:inner
            buttons:expanded&&!single?[self actionsFor:b index:i large:NO]:nil];
        card.tag=i;if(!expanded)[card addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
        [list addArrangedSubview:card];
    }
    CGFloat listHeight=ceil([list systemLayoutSizeFittingSize:CGSizeMake(inner,0) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height);
    UIScrollView *scroll=[UIScrollView new];scroll.showsHorizontalScrollIndicator=NO;
    list.translatesAutoresizingMaskIntoConstraints=NO;[scroll addSubview:list];
    [NSLayoutConstraint activateConstraints:@[
        [list.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],[list.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [list.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],[list.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [list.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor]]];

    UIButton *center=NNPanelButton(b.preview?@"Close preview":@"Notification Centre",nil,UIColor.clearColor,NNTone(0x0a5fc4,0x6fb4ff),40,10,0,self,@selector(nativeTapped:));
    // Default place: above the tapped icon when there is room, otherwise below, with some wire showing.
    CGFloat chrome=9+5+10+46+12+(single?66+12:0)+4+40+8,half=MAX(b.button.bounds.size.height,40)/2,gap=44;
    CGRect area=[self panelArea];
    CGFloat top=CGRectGetMinY(area),bottom=CGRectGetMaxY(area);
    CGFloat above=b.pos.y-half-gap-top,below=bottom-(b.pos.y+half+gap),need=chrome+listHeight;
    BOOL up=above>=need||above>=below;CGFloat room=up?above:below;
    BOOL detached=room<chrome+MIN(listHeight,84);
    if(detached)room=bottom-top;
    CGFloat h=chrome+MAX(40,MIN(listHeight,room-chrome));
    if(self.panelSize.height>0)h=MAX(chrome+64,MIN(self.panelSize.height,MIN(need,bottom-top)));
    gap+=MIN(90,MAX(0,room-h));
    CGFloat x=b.pos.x-w/2,y=detached?top+(room-h)/2:(up?b.pos.y-half-gap-h:b.pos.y+half+gap);
    if(self.panelMoved){x=self.panelStart.origin.x;y=self.panelStart.origin.y;}
    x=NGFClamp(x,CGRectGetMinX(area),CGRectGetMaxX(area)-w);y=NGFClamp(y,top,bottom-h);

    UIView *panel=[[UIView alloc]initWithFrame:CGRectMake(x,y,w,h)],*card=[[UIView alloc]initWithFrame:panel.bounds];
    panel.layer.shadowColor=UIColor.blackColor.CGColor;panel.layer.shadowOpacity=.3;panel.layer.shadowRadius=22;panel.layer.shadowOffset=CGSizeMake(0,12);
    card.backgroundColor=NNTone(0xf5f7fb,0x1d232d);card.layer.cornerRadius=30;card.layer.cornerCurve=kCACornerCurveContinuous;
    card.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[panel addSubview:card];
    UIView *grip=[UIView new],*bar=[UIView new];bar.backgroundColor=NNTone(0xc3c9d3,0x4a5463);bar.layer.cornerRadius=2.5;
    bar.translatesAutoresizingMaskIntoConstraints=NO;[grip addSubview:bar];
    [NSLayoutConstraint activateConstraints:@[[grip.heightAnchor constraintEqualToConstant:5],[bar.widthAnchor constraintEqualToConstant:38],[bar.heightAnchor constraintEqualToConstant:5],
        [bar.centerXAnchor constraintEqualToAnchor:grip.centerXAnchor],[bar.topAnchor constraintEqualToAnchor:grip.topAnchor]]];
    [header.heightAnchor constraintEqualToConstant:46].active=YES;
    UIStackView *body=NNPanelStack(UILayoutConstraintAxisVertical,12,single?@[grip,header,scroll,[self actionsFor:b index:0 large:YES],center]:@[grip,header,scroll,center]);
    [body setCustomSpacing:10 afterView:grip];[body setCustomSpacing:4 afterView:body.arrangedSubviews[body.arrangedSubviews.count-2]];
    body.translatesAutoresizingMaskIntoConstraints=NO;[card addSubview:body];
    NSLayoutConstraint *foot=[body.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-8];foot.priority=999;
    [NSLayoutConstraint activateConstraints:@[[body.topAnchor constraintEqualToAnchor:card.topAnchor constant:9],foot,
        [body.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],[body.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16]]];
    // Resize corner
    UIView *corner=[[UIView alloc]initWithFrame:CGRectMake(w-44,h-44,44,44)];
    corner.autoresizingMask=UIViewAutoresizingFlexibleLeftMargin|UIViewAutoresizingFlexibleTopMargin;
    CAShapeLayer *arc=[CAShapeLayer layer];arc.fillColor=UIColor.clearColor.CGColor;arc.lineWidth=3.5;arc.lineCap=kCALineCapRound;
    arc.strokeColor=[NNTone(0xa7afbb,0x667285) resolvedColorWithTraitCollection:root.traitCollection].CGColor;
    arc.path=[UIBezierPath bezierPathWithArcCenter:CGPointMake(14,14) radius:22 startAngle:M_PI*.1 endAngle:M_PI*.4 clockwise:YES].CGPath;
    [corner.layer addSublayer:arc];corner.isAccessibilityElement=YES;corner.accessibilityLabel=@"Resize card";
    [corner addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(resizePanel:)]];
    [panel addSubview:corner];
    UIPanGestureRecognizer *drag=[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(dragPanel:)];drag.delegate=self;drag.maximumNumberOfTouches=1;
    [panel addGestureRecognizer:drag];
    self.panel=panel;self.panelList=scroll;self.resizeCorner=corner;self.panelChrome=chrome;self.panelStart=panel.frame;self.panelHeld=NO;
    [root addSubview:panel];[self spotlight:b];
    if(!wire)wire=[[NNWireView alloc]initWithFrame:root.bounds color:NNIconColor(b.image.image,UVNGColorForIdentifier(b.section),NULL)];
    wire.frame=root.bounds;self.wire=wire;[self stackPanel];[self shapePanel];[self floatPanel:0];
    if(!fresh)return;
    panel.alpha=0;
    if(!UIAccessibilityIsReduceMotionEnabled())panel.transform=CGAffineTransformTranslate(CGAffineTransformMakeScale(.92,.92),0,up?18:-18);
    [UIView animateWithDuration:.28 delay:0 usingSpringWithDamping:.86 initialSpringVelocity:.2 options:UIViewAnimationOptionAllowUserInteraction animations:^{panel.alpha=1;panel.transform=CGAffineTransformIdentity;} completion:nil];
}
- (CGRect)panelArea {
    UIEdgeInsets safe=self.window.safeAreaInsets;CGSize s=self.window.bounds.size;
    CGFloat top=MAX(safe.top,20)+6;
    return CGRectMake(8,top,s.width-16,s.height-top-MAX(safe.bottom,12)-6);
}
// Dimmed icons, then the wire, then the tapped icon in front of it, then the card.
- (void)stackPanel {
    UIView *root=self.panel.superview,*button=self.selected.button;if(!root||!self.wire)return;
    NSArray *order=root.subviews;NSUInteger n=order.count;
    if(n>=3&&order[n-1]==self.panel&&order[n-2]==button&&order[n-3]==self.wire)return;
    [root addSubview:self.wire];[root bringSubviewToFront:button];[root bringSubviewToFront:self.panel];
}
- (void)shapePanel {
    [self.panel layoutIfNeeded];
    self.panel.layer.shadowPath=[UIBezierPath bezierPathWithRoundedRect:self.panel.bounds cornerRadius:30].CGPath;
    self.panelList.scrollEnabled=self.panelList.contentSize.height>self.panelList.bounds.size.height+1;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
    for(UIView *v=touch.view;v&&v!=self.panel;v=v.superview)
        if([v isKindOfClass:UIButton.class]||v==self.resizeCorner||(v==self.panelList&&self.panelList.scrollEnabled))return NO;
    return YES;
}
- (void)dragPanel:(UIPanGestureRecognizer *)g {
    UIView *panel=self.panel;if(!panel||g.view!=panel)return;
    if(g.state==UIGestureRecognizerStateBegan){
        [panel.layer removeAllAnimations];panel.transform=CGAffineTransformIdentity;panel.alpha=1;
        self.panelStart=panel.frame;self.panelHeld=YES;self.panelMoved=YES;self.panelVelocity=CGPointZero;
    }
    if(!self.panelHeld)return;
    CGPoint t=[g translationInView:panel.superview];CGRect area=[self panelArea];CGSize s=panel.bounds.size;
    CGFloat x=NGFClamp(self.panelStart.origin.x+t.x,CGRectGetMinX(area),CGRectGetMaxX(area)-s.width),y=NGFClamp(self.panelStart.origin.y+t.y,CGRectGetMinY(area),CGRectGetMaxY(area)-s.height);
    panel.center=CGPointMake(x+s.width/2,y+s.height/2);
    if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled||g.state==UIGestureRecognizerStateFailed){
        CGPoint v=[g velocityInView:panel.superview];CGFloat speed=hypot(v.x,v.y),cap=speed>2200?2200/speed:1;
        self.panelVelocity=g.state==UIGestureRecognizerStateEnded&&speed>60&&!UIAccessibilityIsReduceMotionEnabled()?CGPointMake(v.x*cap,v.y*cap):CGPointZero;
        self.panelHeld=NO;self.panelStart=panel.frame;
    }
}
- (void)resizePanel:(UIPanGestureRecognizer *)g {
    UIView *panel=self.panel;if(!panel||g.view!=self.resizeCorner)return;
    if(g.state==UIGestureRecognizerStateBegan){
        [panel.layer removeAllAnimations];panel.transform=CGAffineTransformIdentity;panel.alpha=1;
        self.panelStart=panel.frame;self.panelHeld=YES;self.panelMoved=YES;self.panelVelocity=CGPointZero;
        // A card sized by hand shows as much of the message as fits.
        for(UIView *stack in self.panelList.subviews)for(UIView *v in stack.subviews)
            if([v isKindOfClass:NNMessageCard.class]&&((NNMessageCard *)v).message.numberOfLines!=1)((NNMessageCard *)v).message.numberOfLines=0;
    }
    if(!self.panelHeld)return;
    CGPoint t=[g translationInView:panel.superview];CGRect area=[self panelArea],from=self.panelStart;
    CGFloat w=NGFClamp(from.size.width+t.x,MIN(296,area.size.width),CGRectGetMaxX(area)-from.origin.x);
    CGFloat h=NGFClamp(from.size.height+t.y,self.panelChrome+64,CGRectGetMaxY(area)-from.origin.y);
    panel.frame=CGRectMake(from.origin.x,from.origin.y,w,h);[panel layoutIfNeeded];[panel layoutIfNeeded];
    // Never taller than its messages need.
    CGFloat most=MAX(self.panelChrome+64,self.panelChrome+ceil(self.panelList.contentSize.height));
    if(h>most)panel.frame=CGRectMake(from.origin.x,from.origin.y,w,most);
    [self shapePanel];self.panelSize=panel.bounds.size;
    if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled||g.state==UIGestureRecognizerStateFailed){self.panelHeld=NO;self.panelStart=panel.frame;}
}
// Every frame while a card is open: glide after a flick, then move the wire.
- (void)floatPanel:(CGFloat)dt {
    UIView *panel=self.panel;NGFFloatBall *b=self.selected;if(!panel||!b||!self.wire)return;
    [self stackPanel];
    CGPoint v=self.panelVelocity,c=panel.center;CGSize s=panel.bounds.size;
    if(!self.panelHeld&&hypot(v.x,v.y)>5){
        CGFloat keep=exp(-4.3*dt);v.x*=keep;v.y*=keep;c.x+=v.x*dt;c.y+=v.y*dt;
        CGRect area=CGRectInset([self panelArea],s.width/2,s.height/2);
        if(!CGRectIsNull(area)){
            if(c.x<CGRectGetMinX(area)){c.x=CGRectGetMinX(area);v.x=fabs(v.x)*.45;}else if(c.x>CGRectGetMaxX(area)){c.x=CGRectGetMaxX(area);v.x=-fabs(v.x)*.45;}
            if(c.y<CGRectGetMinY(area)){c.y=CGRectGetMinY(area);v.y=fabs(v.y)*.45;}else if(c.y>CGRectGetMaxY(area)){c.y=CGRectGetMaxY(area);v.y=-fabs(v.y)*.45;}
        }else v=CGPointZero;
        panel.center=c;self.panelVelocity=v;self.panelStart=CGRectMake(c.x-s.width/2,c.y-s.height/2,s.width,s.height);
    }else if(!self.panelHeld)self.panelVelocity=CGPointZero;
    [self.wire linkCard:CGRectMake(c.x-s.width/2,c.y-s.height/2,s.width,s.height) icon:b.pos half:MAX(20,b.button.bounds.size.width/2) elapsed:dt still:UIAccessibilityIsReduceMotionEnabled()];
}
- (void)rowTapped:(UIControl *)sender {
    NGFFloatBall *b=self.selected;
    if(!b||sender.tag<0||(NSUInteger)sender.tag>=b.keys.count)return;
    self.expandedKey=b.keys[(NSUInteger)sender.tag];[self showPanel:b];
}
- (void)attendAllTapped:(__unused UIButton *)sender {
    if([self locked]||!NGFScreenOn()){[self refresh];return;}
    NGFFloatBall *b=self.selected;if(!b)return;
    NSArray *keys=b.keys.array.copy;NSMutableArray *requests=[NSMutableArray new];
    for(NSString *key in keys){
        id request=b.preview?nil:[self.nativeRequests objectForKey:key];NSString *stamp=[self stampKey:request];
        if(request)[requests addObject:request];if(stamp)[self.attended addObject:stamp];
    }
    [self closePanel];
    for(NSString *key in keys)[self attend:key];
    [self clearNative:requests];
}
- (void)showMedicinePanel:(NGFFloatBall *)b {
    [self closePanel];if(!b||[self locked]||!NGFScreenOn()||NGFCoverVisible())return;
    self.selected=b;b.held=YES;b.vel=CGPointZero;
    UIView *root=self.window.rootViewController.view;CGFloat w=MIN(340,root.bounds.size.width-24),h=246;
    if(w<150||root.bounds.size.height<h+10){[self closePanel];return;}
    UIView *panel=[[UIView alloc]initWithFrame:CGRectMake((root.bounds.size.width-w)/2,(root.bounds.size.height-h)/2,w,h)];
    panel.backgroundColor=UIColor.secondarySystemBackgroundColor;panel.layer.cornerRadius=23;panel.layer.shadowColor=UIColor.blackColor.CGColor;panel.layer.shadowOpacity=.25;panel.layer.shadowRadius=16;
    UILabel *title=[[UILabel alloc]initWithFrame:CGRectMake(18,13,w-36,48)];title.text=b.medName;title.numberOfLines=2;title.font=[UIFont systemFontOfSize:19 weight:UIFontWeightBold];[panel addSubview:title];
    UILabel *body=[[UILabel alloc]initWithFrame:CGRectMake(18,62,w-36,60)];body.numberOfLines=3;body.font=[UIFont systemFontOfSize:13];body.textColor=UIColor.secondaryLabelColor;body.text=b.preview?@"Preview only. No medication record will change.":b.medBody;[panel addSubview:body];
    UIButton *taken=[self panelButton:b.preview?@"Dismiss test":@"Taken" action:@selector(medicineTapped:) tag:1];taken.frame=CGRectMake(16,130,b.preview?w-32:(w-40)/2,45);taken.backgroundColor=UIColor.systemGreenColor;[taken setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];[panel addSubview:taken];
    if(!b.preview){UIButton *skip=[self panelButton:@"Skip" action:@selector(medicineTapped:) tag:2];skip.frame=CGRectMake(w/2+4,130,(w-40)/2,45);skip.backgroundColor=UIColor.systemOrangeColor;[skip setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];[panel addSubview:skip];}
    UIButton *close=[self panelButton:@"Cancel" action:@selector(medicineTapped:) tag:0];close.frame=CGRectMake(16,185,w-32,42);[panel addSubview:close];
    self.panel=panel;[root addSubview:panel];
}
-(id)medFindAction:(id)value identifier:(NSString *)identifier depth:(NSUInteger)depth{
    if(!value||depth>4)return nil;
    if([value isKindOfClass:NSDictionary.class]){for(id v in [value allValues]){id a=[self medFindAction:v identifier:identifier depth:depth+1];if(a)return a;}return nil;}
    if([value isKindOfClass:NSArray.class]||[value isKindOfClass:NSSet.class]){for(id v in value){id a=[self medFindAction:v identifier:identifier depth:depth+1];if(a)return a;}return nil;}
    NSString *ident=NGFString(value,@"identifier")?:NGFString(value,@"actionIdentifier");
    NSString *title=NGFString(value,@"title");
    if([ident isEqualToString:identifier]||[title isEqualToString:[identifier isEqualToString:@"TAKEN"]?@"Taken":@"Skip dose"])return value;
    return nil;
}
-(BOOL)medExecute:(id)action request:(id)req{
    if(!action||!req||!(![self locked]&&NGFScreenOn()&&!NGFCoverVisible()))return NO;
    id wrapper=NGFGet(UIApplication.sharedApplication,@"notificationDispatcher");
    id dispatcher=NGFGet(wrapper,@"dispatcher")?:NGFNativeDispatcher;
    SEL run=NSSelectorFromString(@"destination:executeAction:forNotificationRequest:requestAuthentication:withParameters:completion:");
    SEL registered=NSSelectorFromString(@"_isRegisteredDestination:");
    if(!dispatcher||!NGFVoidMethod([dispatcher class],run,8)||![dispatcher respondsToSelector:registered])return NO;
    @try{
        NSMethodSignature *sig=[dispatcher methodSignatureForSelector:run];const char *auth=[sig getArgumentTypeAtIndex:5];if(!auth||(auth[0]!='B'&&auth[0]!='c'))return NO;
        id destinations=NGFGet(req,@"requestDestinations");id dest=nil;
        for(NSString *name in @[@"notificationCenterDestination",@"lockScreenDestination",@"bannerDestination"]){
            id candidate=NGFGet(wrapper,name);NSString *identifier=NGFString(candidate,@"identifier")?:NGFString(candidate,@"destinationIdentifier");
            if(candidate&&identifier&&[destinations respondsToSelector:@selector(containsObject:)]&&[destinations containsObject:identifier]&&((BOOL(*)(id,SEL,id))objc_msgSend)(dispatcher,registered,candidate)){dest=candidate;break;}
        }
        if(!dest||!(![self locked]&&NGFScreenOn()&&!NGFCoverVisible()))return NO;
        ((void(*)(id,SEL,id,id,id,BOOL,id,id))objc_msgSend)(dispatcher,run,dest,action,req,YES,nil,^{});
        return YES;
    }@catch(__unused NSException *e){return NO;}
}

- (void)medicineTapped:(UIButton *)sender{
    NGFFloatBall *b=self.selected;
    if(!b.medicine||self.groups[b.group]!=b||[self locked]||!NGFScreenOn()||NGFCoverVisible()){[self closePanel];return;}
    if(!sender.tag){[self closePanel];return;}
    if(b.preview){for(NSString *k in b.keys.array)[self attend:k];return;}
    if(CACurrentMediaTime()<b.medBlockedUntil)return;
    NSString *identifier=sender.tag==1?@"TAKEN":@"SKIP";
    id request=b.medRequest;
    id action=[self medFindAction:NGFGet(request,@"supplementaryActions") identifier:identifier depth:0];
    if(!action)action=[self medFindAction:NGFGet(request,@"actions") identifier:identifier depth:0];
    b.medBlockedUntil=CACurrentMediaTime()+3;
    if([self medExecute:action request:request]){[self closePanel];return;}
    if([self medExecute:NGFGet(request,@"defaultAction") request:request]){[self closePanel];return;}
    [sender setTitle:@"Use notification" forState:UIControlStateNormal];
}
- (void)closeTapped:(__unused UIButton *)sender {[self closePanel];}
- (void)attendTapped:(UIButton *)sender {
    if([self locked]||!NGFScreenOn()){[self refresh];return;}
    NGFFloatBall *b=self.selected;
    if(!b||sender.tag<0||(NSUInteger)sender.tag>=b.keys.count)return;
    NSString *key=b.keys[(NSUInteger)sender.tag];
    id request=b.preview?nil:[self.nativeRequests objectForKey:key];
    NSString *stamp=[self stampKey:request];
    if(stamp)[self.attended addObject:stamp];
    [self attend:key];
    if(request)[self clearNative:@[request]];
}
- (void)previewTapped:(UIButton *)sender {
    if([self locked]||!NGFScreenOn()||NGFCoverVisible()){[self refresh];return;}
    NGFFloatBall *b=self.selected;
    if(!b||sender.tag<0||(NSUInteger)sender.tag>=b.keys.count)return;
    id request=b.preview?nil:[self.nativeRequests objectForKey:b.keys[(NSUInteger)sender.tag]];
    if((b.preview||request)&&NNIslandReplay(request)){[self closePanel];return;}
    UIButtonConfiguration *c=sender.configuration;c.title=@"Unavailable";sender.configuration=c;sender.enabled=NO;
}
static NSString *NGFFrontApp(void) {
    SEL front=NSSelectorFromString(@"_accessibilityFrontMostApplication");
    if(![UIApplication.sharedApplication respondsToSelector:front])return nil;
    @try {return NGFString(((id(*)(id,SEL))objc_msgSend)(UIApplication.sharedApplication,front),@"bundleIdentifier");}
    @catch(__unused NSException *e){return nil;}
}
static void NGFLaunch(NSString *bundle) {
    // LaunchServices can block, so keep it off SpringBoard's main thread.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        @try {
            Class c=NSClassFromString(@"LSApplicationWorkspace");SEL shared=NSSelectorFromString(@"defaultWorkspace"),open=NSSelectorFromString(@"openApplicationWithBundleID:");
            id workspace=[c respondsToSelector:shared]?((id(*)(id,SEL))objc_msgSend)(c,shared):nil;
            if([workspace respondsToSelector:open])((BOOL(*)(id,SEL,id))objc_msgSend)(workspace,open,bundle);
        }@catch(__unused NSException *e){}
    });
}
- (void)openTapped:(UIButton *)sender {
    if([self locked]||!NGFScreenOn()||NGFCoverVisible()){[self refresh];return;}
    NGFFloatBall *b=self.selected;
    if(!b||b.preview||sender.tag<0||(NSUInteger)sender.tag>=b.keys.count)return;
    NSString *bundle=b.section;
    id request=[self.nativeRequests objectForKey:b.keys[(NSUInteger)sender.tag]];
    [self closePanel];
    // First the notification's own action, which lands on the exact chat or item.
    BOOL sent=NO;id action=NGFGet(request,@"defaultAction");
    id dispatcher=NGFGet(NGFGet(UIApplication.sharedApplication,@"notificationDispatcher"),@"dispatcher")?:NGFNativeDispatcher;
    SEL execute=NSSelectorFromString(@"destination:executeAction:forNotificationRequest:requestAuthentication:withParameters:completion:");
    id destination=[self destinationFor:request dispatcher:dispatcher];
    if(action&&destination&&NGFVoidMethod([dispatcher class],execute,8)){
        const char *auth=[[dispatcher methodSignatureForSelector:execute] getArgumentTypeAtIndex:5];
        if(auth&&(auth[0]=='B'||auth[0]=='c'))@try {
            ((void(*)(id,SEL,id,id,id,BOOL,id,id))objc_msgSend)(dispatcher,execute,destination,action,request,YES,nil,^{});sent=YES;
        }@catch(__unused NSException *e){}
    }
    // Then make sure the app really opened. Never fall back to Notification Centre.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((sent?.9:0)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if([self locked]||[NGFFrontApp() isEqualToString:bundle])return;
        NGFLaunch(bundle);
    });
}
- (void)nativeTapped:(__unused UIButton *)sender {
    if([self locked]||!NGFScreenOn()){[self refresh];return;}
    if(self.selected.preview){[self stopPreview];return;}
    id manager=NGFShared(@"SBCoverSheetPresentationManager");
    SEL modern=NSSelectorFromString(@"setCoverSheetPresented:animated:options:withCompletion:");
    SEL legacy=NSSelectorFromString(@"setCoverSheetPresented:animated:withCompletion:");
    BOOL supported=[manager respondsToSelector:modern]||[manager respondsToSelector:legacy];
    if(!supported){
        UILabel *hint=[[UILabel alloc]initWithFrame:CGRectMake(12,self.panel.bounds.size.height-84,self.panel.bounds.size.width-24,28)];
        hint.text=@"Swipe down to open Notification Centre";hint.font=[UIFont systemFontOfSize:11];hint.textAlignment=NSTextAlignmentCenter;hint.textColor=UIColor.secondaryLabelColor;[self.panel addSubview:hint];return;
    }
    [self closePanel];self.suspendedForCenter=YES;self.sawCenter=NO;self.centerStart=CACurrentMediaTime();[self pause];
    @try {
        if([manager respondsToSelector:modern])((void(*)(id,SEL,BOOL,BOOL,NSUInteger,id))objc_msgSend)(manager,modern,YES,YES,0,nil);
        else ((void(*)(id,SEL,BOOL,BOOL,id))objc_msgSend)(manager,legacy,YES,YES,nil);
    }@catch(__unused NSException *e){self.suspendedForCenter=NO;[self refresh];}
}
- (void)clear {
    [self closePanel];[self pause];
    for(NGFFloatBall *b in self.balls)[b.button removeFromSuperview];
    [self.groups removeAllObjects];[self.keyGroups removeAllObjects];[self.nativeRequests removeAllObjects];[self.attended removeAllObjects];
    self.balls=@[];UVNGFloatingPreview=NO;[self refresh];
}
- (void)stopPreview {
    NSMutableArray *keys=[NSMutableArray new];
    for(NGFFloatBall *b in self.balls)if(b.preview)[keys addObjectsFromArray:b.keys.array];
    for(NSString *k in keys)[self attend:k];UVNGFloatingPreview=NO;[self refresh];
}
- (void)preview {
    [self stopPreview];if(!NNLicensed()||[self locked]||!NGFScreenOn())return;
    UVNGFloatingPreview=YES;
    for(NSString *app in @[@"com.apple.MobileSMS",@"com.apple.mobilemail",@"net.whatsapp.WhatsApp"]){
        NSUInteger count=[app isEqualToString:@"com.apple.MobileSMS"]?3:1;
        for(NSUInteger i=0;i<count;i++)[self addKey:[@"preview|" stringByAppendingString:NSUUID.UUID.UUIDString] section:app date:NSDate.date preview:YES];
    }
    [self refresh];
}
- (void)reload {
    if(!NNLicensed()||(!UVNGFloatingEnabled&&!UVNGFloatingPreview)){[self clear];return;}
    // Remove only the overlays for deselected apps; leave native notifications alone.
    NSMutableArray *remove=[NSMutableArray new];
    for(NGFFloatBall *b in self.balls)if(b.medicine?!UVNGFloatingMedicinePills:(!b.preview&&(!UVNGFloatingAppSelected(b.section)||(UVNGFloatingMedicinePills&&[b.section isEqualToString:NGFMedBundle]))))[remove addObjectsFromArray:b.keys.array];
    for(NSString *key in remove){[self attend:key];[self.attended removeObject:key];}
    if(self.lastMotionMode!=UVNGFloatingMotionMode){
        self.lastMotionMode=UVNGFloatingMotionMode;
        self.sensorReady=NO;self.filteredGravity=CGPointZero;self.sensorSpin=0;
        for(NGFFloatBall *b in self.balls)b.vel=CGPointZero;
    }
    self.priorSize=CGSizeZero;
    for(NGFFloatBall *b in self.balls)[self style:b];[self refresh];
}
static CGFloat NGFClamp(CGFloat x,CGFloat lo,CGFloat hi){return MIN(MAX(x,lo),MAX(lo,hi));}

// Convex visual geometry: ellipse, diamond or rounded rectangle. Use the
// rendered artwork instead of circumscribed disks or full padded buttons.
typedef struct { CGPoint center; CGFloat hx,hy,c,s,corner; int kind; } NGFContactShape;
typedef struct { CGFloat depth,nx,ny; BOOL hit; } NGFContact;
static NGFContactShape NGFBodyShape(NGFFloatBall *b,CGFloat d){
    CGFloat hx=d/2,hy=d/2,corner=UVNGIconShape==2?d/2:d*.23;
    int kind=0;
    if(b.medicine){
        hx=MAX(1,b.artWidth/2);hy=MAX(1,b.artHeight/2);
        kind=b.artKind;corner=b.artCorner;
    }
    return (NGFContactShape){b.pos,hx,hy,cos(b.angle),sin(b.angle),MIN(corner,MIN(hx,hy)),kind};
}
static CGFloat NGFSupport(NGFContactShape sh,CGFloat nx,CGFloat ny){
    CGFloat x=fabs(nx*sh.c+ny*sh.s),y=fabs(-nx*sh.s+ny*sh.c);
    if(sh.kind==1)return hypot(sh.hx*x,sh.hy*y);
    if(sh.kind==2)return MAX(sh.hx*x,sh.hy*y);
    return (sh.hx-sh.corner)*x+(sh.hy-sh.corner)*y+sh.corner;
}
static CGPoint NGFBadgeCenter(NGFFloatBall *b,CGFloat d,CGSize size){
    CGFloat bw=b.badge.bounds.size.width,bh=b.badge.bounds.size.height,bx=d-1,by=1;
    CGFloat left=b.pos.x-d/2,top=b.pos.y-d/2;
    if(left+bx+bw/2>size.width-1)bx=1;
    if(top+by-bh/2<1)by=d-1;
    bx=NGFClamp(bx,bw/2+1-left,size.width-bw/2-1-left);
    by=NGFClamp(by,bh/2+1-top,size.height-bh/2-1-top);
    return CGPointMake(left+bx,top+by);
}
static NGFContactShape NGFBadgeShape(NGFFloatBall *b,CGFloat d,CGSize size){
    CGFloat hx=b.badge.bounds.size.width/2,hy=b.badge.bounds.size.height/2;
    return (NGFContactShape){NGFBadgeCenter(b,d,size),hx,hy,1,0,MIN(hx,hy),0};
}
static NGFContact NGFShapeContact(NGFContactShape a,NGFContactShape b,CGFloat gap){
    CGFloat dx=b.center.x-a.center.x,dy=b.center.y-a.center.y,dist=hypot(dx,dy);
    // Fast broad phase: no work for objects that are far apart.
    if(dist>hypot(a.hx,a.hy)+hypot(b.hx,b.hy)+gap)return (NGFContact){0,0,0,NO};
    NGFContact best={CGFLOAT_MAX,1,0,YES};
    // 16 evenly distributed axes plus actual local axes and center direction.
    static const CGFloat axes[16][2]={{1,0},{.98078528,.19509032},{.92387953,.38268343},{.83146961,.55557023},{.70710678,.70710678},{.55557023,.83146961},{.38268343,.92387953},{.19509032,.98078528},{0,1},{-.19509032,.98078528},{-.38268343,.92387953},{-.55557023,.83146961},{-.70710678,.70710678},{-.83146961,.55557023},{-.92387953,.38268343},{-.98078528,.19509032}};
    for(int i=0;i<21;i++){
        CGFloat nx=1,ny=0;
        if(i<16){nx=axes[i][0];ny=axes[i][1];}
        else if(i==16){nx=a.c;ny=a.s;}
        else if(i==17){nx=-a.s;ny=a.c;}
        else if(i==18){nx=b.c;ny=b.s;}
        else if(i==19){nx=-b.s;ny=b.c;}
        else if(dist>.0001){nx=dx/dist;ny=dy/dist;}
        CGFloat projection=dx*nx+dy*ny;
        CGFloat penetration=NGFSupport(a,nx,ny)+NGFSupport(b,nx,ny)+gap-fabs(projection);
        if(penetration<=0)return (NGFContact){0,0,0,NO};
        if(penetration<best.depth){best.depth=penetration;best.nx=projection<0?-nx:nx;best.ny=projection<0?-ny:ny;}
    }
    return best;
}
static NGFContact NGFMixedContact(NGFFloatBall *a,NGFFloatBall *b,CGFloat d,CGSize size){
    NGFContactShape aa=NGFBodyShape(a,d),bb=NGFBodyShape(b,d);
    NGFContact hit=NGFShapeContact(aa,bb,1.5);
    // The badge is a separate small collider at its actual corner; no
    // invisible ring surrounding all four sides of every app icon.
    if(!a.medicine&&!a.badge.hidden&&a.badge.bounds.size.width>0){
        NGFContact badge=NGFShapeContact(NGFBadgeShape(a,d,size),bb,1.5);
        if(badge.hit&&(!hit.hit||badge.depth>hit.depth))hit=badge;
    }
    if(!b.medicine&&!b.badge.hidden&&b.badge.bounds.size.width>0){
        NGFContact badge=NGFShapeContact(aa,NGFBadgeShape(b,d,size),1.5);
        if(badge.hit&&(!hit.hit||badge.depth>hit.depth))hit=badge;
    }
    return hit;
}
static CGSize NGFMedicineExtents(NGFFloatBall *b,CGFloat d,CGSize size){
    NGFContactShape sh=NGFBodyShape(b,d);
    return CGSizeMake(MIN(size.width/2,NGFSupport(sh,1,0)),MIN(size.height/2,NGFSupport(sh,0,1)));
}
- (void)step:(CADisplayLink *)link {
    if(!self.window||!self.balls.count)return;
    CFTimeInterval now=link.timestamp;
    CGFloat dt=self.priorTime?NGFClamp(now-self.priorTime,1.0/240,1.0/30):1.0/120;
    self.priorTime=now;
    CGSize size=self.window.bounds.size;
    if(size.width<10||size.height<10)return;
    if(!CGSizeEqualToSize(size,self.priorSize)){
        if(self.priorSize.width>0){
            for(NGFFloatBall *b in self.balls)b.pos=CGPointMake(b.pos.x*size.width/self.priorSize.width,b.pos.y*size.height/self.priorSize.height);
        }
        self.priorSize=size;
        self.diameter=NGFClamp(MIN(UVNGFloatingSize,sqrt(size.width*size.height*.47/MAX(1,self.balls.count))),24,84);
        for(NGFFloatBall *b in self.balls)[self style:b];
        if(self.panel&&self.selected)[self showPanel:self.selected];
    }
    [self floatPanel:dt];
    CMDeviceMotion *m=self.motion.deviceMotion;
    CMAccelerometerData *accel=self.motion.accelerometerData;
    CMAcceleration g=m?m.gravity:(accel?accel.acceleration:(CMAcceleration){0,0,0});
    CMAcceleration a=m?m.userAcceleration:(CMAcceleration){0,0,0};
    CMRotationRate r=m?m.rotationRate:(CMRotationRate){0,0,0};
    CGFloat gx=g.x+a.x*.25+r.y*.035,gy=-g.y-a.y*.25+r.x*.035;
    switch(self.window.windowScene.interfaceOrientation){
        case UIInterfaceOrientationLandscapeLeft:{CGFloat v=gx;gx=gy;gy=-v;break;}
        case UIInterfaceOrientationLandscapeRight:{CGFloat v=gx;gx=-gy;gy=v;break;}
        case UIInterfaceOrientationPortraitUpsideDown:gx=-gx;gy=-gy;break;
        default:break;
    }
    if(!m&&!self.motion.accelerometerData){gx=0;gy=0;}
    if(!isfinite(gx)||!isfinite(gy)){gx=0;gy=0;}
    BOOL sensorOnly=UVNGFloatingMotionMode==0;
    if(self.lastMotionMode!=UVNGFloatingMotionMode){
        self.lastMotionMode=UVNGFloatingMotionMode;
        self.sensorReady=NO;self.filteredGravity=CGPointZero;self.sensorSpin=0;
        for(NGFFloatBall *b in self.balls)b.vel=CGPointZero;
    }
    if(sensorOnly){
        // Absolute screen-plane gravity. Upright remains downward, even when
        // stationary. Flat face-up/down has approximately zero in-plane gravity.
        if(hypot(gx,gy)<.035){gx=0;gy=0;}
        CGFloat rz=m&&isfinite(r.z)&&fabs(r.z)>.045?r.z:0;
        self.sensorSpin+=(NGFClamp(rz,-3,3)-self.sensorSpin)*(1-exp(-dt*12));
        if(fabs(self.sensorSpin)<.015)self.sensorSpin=0;
        if(!m&&!self.motion.accelerometerData){gx=0;gy=0;self.sensorSpin=0;}
    }
    CGFloat smooth=1-exp(-dt*(24-20*UVNGFloatingSmoothness));
    self.filteredGravity=CGPointMake(self.filteredGravity.x+(NGFClamp(gx,-2,2)-self.filteredGravity.x)*smooth,self.filteredGravity.y+(NGFClamp(gy,-2,2)-self.filteredGravity.y)*smooth);
    // Zero-gravity drift + bounded tilt bias: no common downward force that
    // traps every icon on the same edge. Each icon has its own heading and spin.
    CGFloat rad=sensorOnly?self.diameter*.5:self.diameter*(UVNGFloatingRotation>.001?.70:.50)+3;
    CGFloat restitution=UVNGFloatingBounce;
    CGFloat cruise=155*UVNGFloatingSpeed;
    CGFloat gLength=hypot(self.filteredGravity.x,self.filteredGravity.y);
    CGFloat gScale=gLength>1?1/gLength:1;
    CGFloat tiltX=self.filteredGravity.x*gScale,tiltY=self.filteredGravity.y*gScale;
    CGFloat tiltStrength=MIN(.78,.38*UVNGFloatingSensitivity);
    NSInteger sub=MAX(1,(NSInteger)ceil(dt*120));CGFloat h=dt/sub;
    NSArray<NGFFloatBall *> *balls=self.balls;NSUInteger count=balls.count;
    BOOL mixed=NO;for(NGFFloatBall *ball in balls)if(ball.medicine){mixed=YES;break;}
    CGFloat inset=MIN(68,MIN(size.width,size.height)*.15);
    for(NSInteger z=0;z<sub;z++){
        CGFloat blend=1-exp(-h*(10-7.2*UVNGFloatingSmoothness));
        for(NGFFloatBall *b in balls){
            if(b.held)continue;
            CGPoint v=b.vel,p=b.pos;
            if(sensorOnly){
                // Only real gravity, inertia and collisions. No autonomous drift.
                CGFloat drag=exp(-h*(2.6+1.6*(1-UVNGFloatingSmoothness)));
                CGFloat ax=self.filteredGravity.x*1050*UVNGFloatingSensitivity*UVNGFloatingSpeed;
                CGFloat ay=self.filteredGravity.y*1050*UVNGFloatingSensitivity*UVNGFloatingSpeed;
                b.angle=remainder(b.angle+h*self.sensorSpin*UVNGFloatingRotation,2*M_PI);
                CGFloat extent=rad*(fabs(cos(b.angle))+fabs(sin(b.angle)));
                CGFloat ex=MIN(extent,size.width/2),ey=MIN(extent,size.height/2);
                if(b.medicine){
                    CGSize extent=NGFMedicineExtents(b,self.diameter,size);ex=extent.width;ey=extent.height;
                }
                // Static contact cancels acceleration into a supporting wall.
                if((p.x<=ex+.5&&ax<0&&fabs(v.x)<24)||(p.x>=size.width-ex-.5&&ax>0&&fabs(v.x)<24)){ax=0;v.x=0;}
                if((p.y<=ey+.5&&ay<0&&fabs(v.y)<24)||(p.y>=size.height-ey-.5&&ay>0&&fabs(v.y)<24)){ay=0;v.y=0;}
                v.x=(v.x+ax*h)*drag;v.y=(v.y+ay*h)*drag;
                CGFloat maxSpeed=760*UVNGFloatingSpeed,mag=hypot(v.x,v.y);
                if(mag>maxSpeed){v.x*=maxSpeed/mag;v.y*=maxSpeed/mag;}
                if(fabs(ax)<16&&fabs(v.x)<3)v.x=0;
                if(fabs(ay)<16&&fabs(v.y)<3)v.y=0;
                p.x+=v.x*h;p.y+=v.y*h;
                if(p.x<ex){p.x=ex;if(v.x<0)v.x=fabs(v.x)<28?0:-v.x*restitution;}
                if(p.x>size.width-ex){p.x=size.width-ex;if(v.x>0)v.x=fabs(v.x)<28?0:-v.x*restitution;}
                if(p.y<ey){p.y=ey;if(v.y<0)v.y=fabs(v.y)<28?0:-v.y*restitution;}
                if(p.y>size.height-ey){p.y=size.height-ey;if(v.y>0)v.y=fabs(v.y)<28?0:-v.y*restitution;}
                b.pos=p;b.vel=v;
                continue;
            }
            b.phase=remainder(b.phase+h*(.35+fabs(b.turnBias)),2*M_PI);
            b.heading=remainder(b.heading+h*(b.turnBias+.27*sin(b.phase)),2*M_PI);
            CGFloat tx=cos(b.heading)+tiltStrength*tiltX;
            CGFloat ty=sin(b.heading)+tiltStrength*tiltY;
            CGFloat wallX=0,wallY=0;
            if(p.x<rad+inset)wallX=NGFClamp((rad+inset-p.x)/inset,0,1);
            else if(p.x>size.width-rad-inset)wallX=-NGFClamp((p.x-(size.width-rad-inset))/inset,0,1);
            if(p.y<rad+inset)wallY=NGFClamp((rad+inset-p.y)/inset,0,1);
            else if(p.y>size.height-rad-inset)wallY=-NGFClamp((p.y-(size.height-rad-inset))/inset,0,1);
            tx+=wallX*2.7;ty+=wallY*2.7;
            // If pointing into a wall, reflect the personal heading too,
            // so the icon doesn't get stuck re-seeking the same edge.
            if(fabs(wallX)>.55&&cos(b.heading)*wallX<0)b.heading=atan2(sin(b.heading),-cos(b.heading));
            if(fabs(wallY)>.55&&sin(b.heading)*wallY<0)b.heading=atan2(-sin(b.heading),cos(b.heading));
            if(count>1&&count<=48){
                for(NGFFloatBall *other in balls){
                    if(other==b)continue;
                    CGFloat dx=p.x-other.pos.x,dy=p.y-other.pos.y;
                    CGFloat dist2=dx*dx+dy*dy,range=rad*3.5;
                    if(dist2>=range*range||dist2<.001)continue;
                    CGFloat d=sqrt(dist2),force=(1-d/range)*1.25;
                    tx+=dx/d*force;ty+=dy/d*force;
                }
            }
            CGFloat norm=hypot(tx,ty);
            if(norm<.08){tx=cos(b.heading);ty=sin(b.heading);norm=1;}
            CGFloat desired=cruise*(.88+.12*sin(b.phase));
            v.x+=(tx/norm*desired-v.x)*blend;
            v.y+=(ty/norm*desired-v.y)*blend;
            p.x+=v.x*h;p.y+=v.y*h;
            CGFloat ex=rad,ey=rad;
            if(b.medicine){
                CGSize extent=NGFMedicineExtents(b,self.diameter,size);ex=extent.width;ey=extent.height;
            }
            if(p.x<ex){p.x=ex;if(v.x<0)v.x=-v.x*restitution;b.heading=atan2(v.y,MAX(1,v.x));}
            if(p.x>size.width-ex){p.x=size.width-ex;if(v.x>0)v.x=-v.x*restitution;b.heading=atan2(v.y,MIN(-1,v.x));}
            if(p.y<ey){p.y=ey;if(v.y<0)v.y=-v.y*restitution;b.heading=atan2(MAX(1,v.y),v.x);}
            if(p.y>size.height-ey){p.y=size.height-ey;if(v.y>0)v.y=-v.y*restitution;b.heading=atan2(MIN(-1,v.y),v.x);}
            b.pos=p;b.vel=v;
            CGFloat gyro=isfinite(r.z)?NGFClamp(r.z,-3,3):0;
            b.angle=remainder(b.angle+h*(b.spin+gyro*.25)*UVNGFloatingRotation,2*M_PI);
        }
        // Separate touching icons and exchange momentum. Personal drift remains
        // independent after the impact, rather than aligning all velocities.
        for(NSUInteger pass=0;pass<(mixed?4:1);pass++){
        for(NSUInteger i=0;i<count;i++)for(NSUInteger j=i+1;j<count;j++){
            NGFFloatBall *a=balls[i],*b=balls[j];if(a.held&&b.held)continue;
            CGPoint ap=a.pos,bp=b.pos,av=a.vel,bv=b.vel;
            CGFloat dx=bp.x-ap.x,dy=bp.y-ap.y,d2=dx*dx+dy*dy,minDist=rad*2+2;
            CGFloat overlap=0,nx=1,ny=0;
            if(a.medicine||b.medicine){
                NGFContact contact=NGFMixedContact(a,b,self.diameter,size);
                if(!contact.hit)continue;
                overlap=contact.depth;nx=contact.nx;ny=contact.ny;
            }else{
                if(d2>=minDist*minDist)continue;
                CGFloat d=sqrt(MAX(.0001,d2));nx=d2<.0001?1:dx/d;ny=d2<.0001?0:dy/d;overlap=minDist-d;
            }
            CGFloat wa=a.held?0:(b.held?1:.5),wb=b.held?0:(a.held?1:.5);
            ap.x-=nx*overlap*wa;ap.y-=ny*overlap*wa;bp.x+=nx*overlap*wb;bp.y+=ny*overlap*wb;
            CGFloat rel=(bv.x-av.x)*nx+(bv.y-av.y)*ny;
            if(rel<0&&pass==0){
                CGFloat impulse=-(1+restitution)*rel;
                av.x-=impulse*wa*nx;av.y-=impulse*wa*ny;bv.x+=impulse*wb*nx;bv.y+=impulse*wb*ny;
                if(!a.held&&hypot(av.x,av.y)>10)a.heading=atan2(av.y,av.x);
                if(!b.held&&hypot(bv.x,bv.y)>10)b.heading=atan2(bv.y,bv.x);
            }
            a.pos=ap;a.vel=av;b.pos=bp;b.vel=bv;
        }
        if(mixed)for(NGFFloatBall *ball in balls){
            CGFloat ex=sensorOnly?rad*(fabs(cos(ball.angle))+fabs(sin(ball.angle))):rad,ey=ex;
            if(ball.medicine){CGSize extent=NGFMedicineExtents(ball,self.diameter,size);ex=extent.width;ey=extent.height;}
            ex=MIN(ex,size.width/2);ey=MIN(ey,size.height/2);
            ball.pos=CGPointMake(NGFClamp(ball.pos.x,ex,size.width-ex),NGFClamp(ball.pos.y,ey,size.height-ey));
        }
        }
    }
    [CATransaction begin];[CATransaction setDisableActions:YES];
    for(NGFFloatBall *b in balls){
        CGFloat extent=sensorOnly?rad*(fabs(cos(b.angle))+fabs(sin(b.angle))):rad;
        CGFloat ex=MIN(extent,size.width/2),ey=MIN(extent,size.height/2);
        if(b.medicine){CGSize extent=NGFMedicineExtents(b,self.diameter,size);ex=extent.width;ey=extent.height;}
        b.pos=CGPointMake(NGFClamp(b.pos.x,ex,size.width-ex),NGFClamp(b.pos.y,ey,size.height-ey));
        b.button.center=b.pos;
        if(UVNGFloatingRotation>.001)b.rotor.transform=CGAffineTransformMakeRotation(b.angle);
        if(b.medicine)continue;
        // Counter remains upright, normally outside the top right of the icon.
        // Flip to the opposite side at a display edge to avoid clipping.
        CGPoint badge=NGFBadgeCenter(b,self.diameter,size);
        b.badge.center=CGPointMake(badge.x-b.pos.x+self.diameter/2,badge.y-b.pos.y+self.diameter/2);
    }
    [CATransaction commit];
}
@end

static void NGFOnMain(dispatch_block_t work){if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);}
static BOOL NGFVoidMethod(Class c,SEL s,unsigned int arguments){
    Method m=class_getInstanceMethod(c,s);if(!m||method_getNumberOfArguments(m)!=arguments)return NO;
    char type[16]={0};method_getReturnType(m,type,sizeof(type));return type[0]=='v';
}
