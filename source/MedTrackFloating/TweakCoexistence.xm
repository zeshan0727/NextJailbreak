#import <UIKit/UIKit.h>
#import <CoreMotion/CoreMotion.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <math.h>

// Based on the Notify Glow 1.0.10 floating engine's scene, sensor and
// dispatcher patterns. This independent companion observes MedTrack only.
static NSString *const MTBundle=@"com.nextsolution.medtrack";
static __weak id MTDispatcher;
static id MTGet(id obj,NSString *key){@try{return obj?[obj valueForKey:key]:nil;}@catch(__unused NSException *e){return nil;}}
static NSString *MTString(id obj,NSString *key){id v=MTGet(obj,key);return [v isKindOfClass:NSString.class]?v:nil;}
static id MTShared(NSString *name){
    Class c=NSClassFromString(name);
    for(NSString *s in @[@"sharedInstanceIfExists",@"sharedInstance"]){
        SEL sel=NSSelectorFromString(s);
        @try{if([c respondsToSelector:sel]){id v=((id(*)(id,SEL))objc_msgSend)(c,sel);if(v)return v;}}@catch(__unused NSException *e){}
    }return nil;
}
static BOOL MTBool(id obj,NSString *name,BOOL fallback){
    SEL s=NSSelectorFromString(name);
    @try{if([obj respondsToSelector:s])return ((BOOL(*)(id,SEL))objc_msgSend)(obj,s);}@catch(__unused NSException *e){}
    return fallback;
}
static BOOL MTUnlocked(void){return !MTBool(MTShared(@"SBLockScreenManager"),@"isUILocked",YES);}
static BOOL MTScreenOn(void){return MTBool(MTShared(@"SBBacklightController"),@"screenIsOn",NO);}
static BOOL MTCover(void){return MTBool(MTShared(@"SBCoverSheetPresentationManager"),@"isVisible",NO);}
static CGFloat MTClamp(CGFloat x,CGFloat a,CGFloat b){return fmax(a,fmin(b,isfinite(x)?x:a));}
static BOOL MTVoidMethod(Class c,SEL s,unsigned int argc){
    Method m=class_getInstanceMethod(c,s);if(!m||method_getNumberOfArguments(m)!=argc)return NO;
    char r[16]={0};method_getReturnType(m,r,sizeof(r));return r[0]=='v';
}
static NSString *MTRequestID(id req){return MTString(req,@"notificationIdentifier")?:MTString(req,@"identifier");}
static NSDictionary *MTMetadata(id req,id content){
    for(id item in @[content?:NSNull.null,req?:NSNull.null,MTGet(req,@"bulletin")?:NSNull.null]){
        id u=MTGet(item,@"userInfo");if([u isKindOfClass:NSDictionary.class]&&[u[@"floatingEnabled"] respondsToSelector:@selector(boolValue)]&&[u[@"floatingEnabled"] boolValue])return u;
    }return nil;
}
static UIColor *MTColor(NSString *name){
    NSDictionary *map=@{@"White":UIColor.whiteColor,@"Blue":UIColor.systemBlueColor,
        @"Pink":UIColor.systemPinkColor,@"Yellow":UIColor.systemYellowColor,@"Green":UIColor.systemGreenColor,@"Purple":UIColor.systemPurpleColor};
    if([name hasPrefix:@"#"]&&name.length==7){
        unsigned int rgb=0;NSScanner *scan=[NSScanner scannerWithString:[name substringFromIndex:1]];
        if([scan scanHexInt:&rgb]&&scan.isAtEnd)return [UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
    }
    return map[name?:@"Blue"]?:UIColor.systemBlueColor;
}
// A transparent name is drawn within the selected pill artwork.
static void MTAddPillName(UIView *surface, NSString *name, CGRect safe, BOOL photo, UIColor *primary, UIColor *secondary){
    if(!surface||safe.size.width<2||safe.size.height<2||!name.length)return;
    NSString *clean=[[name componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@" "];
    clean=[clean stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!clean.length)return;
    if(clean.length>160)clean=[clean substringToIndex:[clean rangeOfComposedCharacterSequenceAtIndex:159].location];
    CGFloat r=0,g=0,b=0,a=0;
    [primary getRed:&r green:&g blue:&b alpha:&a];
    CGFloat light=.2126*r+.7152*g+.0722*b;
    if(secondary){[secondary getRed:&r green:&g blue:&b alpha:&a];light=(light+.2126*r+.7152*g+.0722*b)/2;}
    BOOL white=photo||light<.43;
    UIColor *ink=white?UIColor.whiteColor:[UIColor colorWithWhite:.08 alpha:1];
    UIColor *edge=white?[UIColor colorWithWhite:0 alpha:.72]:[UIColor colorWithWhite:1 alpha:.66];
    CGFloat top=MIN(13.0,safe.size.height*.64),minimum=MIN(top,4.0);
    UIFont *best=nil;NSString *display=clean;NSUInteger lines=1;
    NSMutableParagraphStyle *para=[NSMutableParagraphStyle new];para.alignment=NSTextAlignmentCenter;
    para.lineBreakMode=NSLineBreakByCharWrapping;
    for(CGFloat f=top;f>=minimum-.001;f-=.25){
        UIFont *font=[UIFont systemFontOfSize:f weight:UIFontWeightSemibold];
        CGSize single=[clean sizeWithAttributes:@{NSFontAttributeName:font}];
        if(ceil(single.width)+1<=safe.size.width&&ceil(font.lineHeight)+1<=safe.size.height){best=font;break;}
        if(font.lineHeight*2+1<=safe.size.height){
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
@interface MTPassWindow:UIWindow
@end
@implementation MTPassWindow
-(BOOL)canBecomeKeyWindow{return NO;}
-(UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e{
    UIView *v=[super hitTest:p withEvent:e];
    return v==self||v==self.rootViewController.view?nil:v;
}
@end
@interface MTPill:NSObject
@property(nonatomic,copy) NSString *key,*requestID,*name,*body,*form,*color,*secondary,*marking;
@property(nonatomic,strong) NSData *photo;
@property(nonatomic,strong) id request;
@property(nonatomic,strong) UIButton *button;
@property(nonatomic,strong) UIView *rotor;
@property(nonatomic) CGPoint pos,vel;
@property(nonatomic) CGFloat angle,phase,size,speed,sensitivity,smoothness,bounce,rotation,artWidth,artHeight;
@property(nonatomic) CGPoint gravity;
@property(nonatomic) BOOL score;
@property(nonatomic) BOOL drift,preview,held;
@property(nonatomic) CFTimeInterval blockedUntil;
@property(nonatomic,strong) NSDate *created;
@end
@implementation MTPill
@end

// Notify Glow owns its own physics. Read its live geometry on the main thread;
// never mutate its balls, remove notifications, or instantiate the engine if absent.
static CGRect MTViewRectInWindow(UIView *view, UIWindow *source, UIWindow *target){
    if(!view||!source||!target||view.window!=source||view.hidden||view.alpha<.05)return CGRectNull;
    CGRect r=[view convertRect:view.bounds toView:source];
    r=[source convertRect:r toWindow:target];
    if(CGRectIsNull(r)||CGRectIsInfinite(r)||CGRectIsEmpty(r)||
       !isfinite(r.origin.x)||!isfinite(r.origin.y)||!isfinite(r.size.width)||!isfinite(r.size.height))return CGRectNull;
    return r;
}
static NSArray<NSValue *> *MTNotifyGlowObstacles(UIWindow *target){
    if(!target)return @[];
    NSMutableArray<NSValue *> *out=[NSMutableArray new];
    @try {
        Class cls=NSClassFromString(@"NGFFloatEngine");
        SEL shared=NSSelectorFromString(@"shared");
        if(!cls||![cls respondsToSelector:shared])return @[];
        // Confirm a visible Notify Glow window exists before asking for its singleton.
        UIWindow *visible=nil;
        for(UIWindow *w in target.windowScene.windows){
            if([NSStringFromClass(w.class) isEqualToString:@"NGFFloatWindow"]&&!w.hidden&&w.alpha>.05){visible=w;break;}
        }
        if(!visible)return @[];
        id engine=((id(*)(id,SEL))objc_msgSend)(cls,shared);
        UIWindow *source=MTGet(engine,@"window");
        if(![source isKindOfClass:UIWindow.class]||source!=visible||source.hidden||source.windowScene!=target.windowScene)return @[];
        id balls=MTGet(engine,@"balls");
        if(![balls isKindOfClass:NSArray.class])return @[];
        for(id ball in balls){
            if(out.count>=48)break;
            UIView *button=MTGet(ball,@"button");
            if(![button isKindOfClass:UIView.class])continue;
            CGRect r=MTViewRectInWindow(button,source,target);
            if(CGRectIsNull(r))continue;
            for(NSString *key in @[@"rotor",@"badge"]){
                UIView *v=MTGet(ball,key);
                if([v isKindOfClass:UIView.class]){
                    CGRect part=MTViewRectInWindow(v,source,target);
                    if(!CGRectIsNull(part))r=CGRectUnion(r,part);
                }
            }
            r=CGRectIntersection(CGRectInset(r,-5,-5),target.bounds);
            if(!CGRectIsNull(r)&&!CGRectIsEmpty(r))[out addObject:[NSValue valueWithCGRect:r]];
        }
        UIView *panel=MTGet(engine,@"panel");
        if([panel isKindOfClass:UIView.class]){
            CGRect r=MTViewRectInWindow(panel,source,target);
            if(!CGRectIsNull(r))[out addObject:[NSValue valueWithCGRect:CGRectInset(r,-5,-5)]];
        }
    }@catch(__unused NSException *e){}
    return out;
}
static BOOL MTFreePoint(CGPoint p,CGFloat half,NSArray<NSValue *> *rects){
    CGRect area=CGRectMake(p.x-half,p.y-half,half*2,half*2);
    for(NSValue *v in rects)if(CGRectIntersectsRect(area,v.CGRectValue))return NO;
    return YES;
}
static BOOL MTNearestFree(CGPoint origin,CGFloat half,CGFloat rx,CGFloat ry,CGSize size,NSArray<NSValue *> *rects,CGPoint *result){
    CGFloat maxX=MAX(rx,size.width-rx),maxY=MAX(ry,size.height-ry);
    if(MTFreePoint(origin,half,rects)){*result=origin;return YES;}
    NSMutableArray<NSNumber *> *xs=[NSMutableArray arrayWithArray:@[@(origin.x),@(rx),@(maxX)]];
    NSMutableArray<NSNumber *> *ys=[NSMutableArray arrayWithArray:@[@(origin.y),@(ry),@(maxY)]];
    // Each forbidden rectangle contributes exact escape coordinates. This covers
    // corners and pockets between adjacent icons without imposing a dock margin.
    for(NSValue *v in rects){
        CGRect r=v.CGRectValue;
        [xs addObject:@(MTClamp(CGRectGetMinX(r)-half-.5,rx,maxX))];
        [xs addObject:@(MTClamp(CGRectGetMaxX(r)+half+.5,rx,maxX))];
        [ys addObject:@(MTClamp(CGRectGetMinY(r)-half-.5,ry,maxY))];
        [ys addObject:@(MTClamp(CGRectGetMaxY(r)+half+.5,ry,maxY))];
    }
    // Ordered nearest-first, so a crowded corner doesn't throw pills across the screen.
    [xs sortUsingComparator:^NSComparisonResult(NSNumber *a,NSNumber *b){return [@(fabs(a.doubleValue-origin.x)) compare:@(fabs(b.doubleValue-origin.x))];}];
    [ys sortUsingComparator:^NSComparisonResult(NSNumber *a,NSNumber *b){return [@(fabs(a.doubleValue-origin.y)) compare:@(fabs(b.doubleValue-origin.y))];}];
    CGFloat best=CGFLOAT_MAX;CGPoint found=origin;
    for(NSNumber *x in xs){
        CGFloat dx=x.doubleValue-origin.x;
        if(dx*dx>=best)break;
        for(NSNumber *y in ys){
            CGFloat dy=y.doubleValue-origin.y,dist=dx*dx+dy*dy;
            if(dist>=best)break;
            CGPoint candidate=CGPointMake(x.doubleValue,y.doubleValue);
            if(MTFreePoint(candidate,half,rects)){found=candidate;best=dist;break;}
        }
    }
    if(best==CGFLOAT_MAX)return NO;
    *result=found;return YES;
}

@interface MTFloating:NSObject
@property(nonatomic,strong) MTPassWindow *window;
@property(nonatomic,strong) NSMutableDictionary<NSString *,MTPill *> *pills;
@property(nonatomic,strong) CMMotionManager *motion;
@property(nonatomic,strong) CADisplayLink *link;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) MTPill *selected;
@property(nonatomic) CFTimeInterval last;
@property(nonatomic) CGPoint filtered;
@property(nonatomic) int lockToken,blankToken;
+(instancetype)shared;
-(void)record:(id)req;
-(void)remove:(id)req;
-(void)removeMany:(id)reqs;
-(void)clear;
-(void)refresh;
@end

@implementation MTFloating
+(instancetype)shared{static MTFloating *e;static dispatch_once_t once;dispatch_once(&once,^{e=[MTFloating new];});return e;}
-(instancetype)init{
    if((self=[super init])){
        _pills=[NSMutableDictionary new];_motion=[CMMotionManager new];_motion.deviceMotionUpdateInterval=1.0/60;_motion.accelerometerUpdateInterval=1.0/60;
        _lockToken=-1;_blankToken=-1;__weak typeof(self) w=self;int t=-1;
        if(notify_register_dispatch("com.apple.springboard.lockstate",&t,dispatch_get_main_queue(),^(__unused int token){[w refresh];})==NOTIFY_STATUS_OK)_lockToken=t;
        t=-1;if(notify_register_dispatch("com.apple.springboard.hasBlankedScreen",&t,dispatch_get_main_queue(),^(__unused int token){[w refresh];})==NOTIFY_STATUS_OK)_blankToken=t;
        int disable=-1;notify_register_dispatch("com.nextsolution.medtrack.float.disable",&disable,dispatch_get_main_queue(),^(__unused int token){[w clear];});
    }return self;
}
-(BOOL)allowed{
    uint64_t l=0,b=0;
    if(self.lockToken>=0)notify_get_state(self.lockToken,&l);
    if(self.blankToken>=0)notify_get_state(self.blankToken,&b);
    return !l&&!b&&MTUnlocked()&&MTScreenOn()&&!MTCover();
}
-(void)closePanel{[self.panel removeFromSuperview];self.panel=nil;self.selected.held=NO;self.selected=nil;}
-(void)pause{
    [self.link invalidate];self.link=nil;self.last=0;self.filtered=CGPointZero;
    [self.motion stopDeviceMotionUpdates];[self.motion stopAccelerometerUpdates];
    self.window.hidden=YES;[self closePanel];
}
-(BOOL)ensureWindow{
    UIWindowScene *scene=nil;
    for(UIScene *s in UIApplication.sharedApplication.connectedScenes){
        if(![s isKindOfClass:UIWindowScene.class])continue;
        UIWindowScene *ws=(UIWindowScene *)s;if(ws.screen!=UIScreen.mainScreen)continue;
        if(!scene||s.activationState==UISceneActivationStateForegroundActive)scene=ws;
        if(s.activationState==UISceneActivationStateForegroundActive)break;
    }
    if(!scene)return NO;
    if(self.window&&self.window.windowScene==scene)return YES;
    [self closePanel];self.window.hidden=YES;
    MTPassWindow *w=[[MTPassWindow alloc]initWithWindowScene:scene];
    w.frame=scene.coordinateSpace.bounds;w.windowLevel=UIWindowLevelAlert+118;w.backgroundColor=UIColor.clearColor;w.opaque=NO;w.hidden=YES;
    UIViewController *vc=[UIViewController new];vc.view.backgroundColor=UIColor.clearColor;vc.view.frame=w.bounds;vc.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    w.rootViewController=vc;self.window=w;
    for(MTPill *p in self.pills.allValues)[vc.view addSubview:p.button];return YES;
}
-(void)drop:(NSString *)key{
    MTPill *p=self.pills[key];if(!p)return;
    if(self.selected==p)[self closePanel];
    [p.button removeFromSuperview];[self.pills removeObjectForKey:key];
}
-(void)clear{for(NSString *k in self.pills.allKeys)[self drop:k];[self refresh];}
-(void)refresh{
    for(MTPill *p in self.pills.allValues)if([NSDate.date timeIntervalSinceDate:p.created]>(p.preview?120:43200))[self drop:p.key];
    if(!self.pills.count){[self pause];[self.timer invalidate];self.timer=nil;self.window=nil;return;}
    if(!self.timer){
        __weak typeof(self) w=self;self.timer=[NSTimer timerWithTimeInterval:.5 repeats:YES block:^(__unused NSTimer *t){[w refresh];}];
        [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    }
    if(![self allowed]||![self ensureWindow]){[self pause];return;}
    self.window.frame=self.window.windowScene.coordinateSpace.bounds;self.window.rootViewController.view.frame=self.window.bounds;self.window.hidden=NO;
    if(!self.link){
        if(self.motion.deviceMotionAvailable)[self.motion startDeviceMotionUpdates];
        else if(self.motion.accelerometerAvailable)[self.motion startAccelerometerUpdates];
        self.link=[CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        self.link.preferredFramesPerSecond=60;
        [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    NSInteger fps=(NSProcessInfo.processInfo.lowPowerModeEnabled||NSProcessInfo.processInfo.thermalState>=NSProcessInfoThermalStateSerious)?30:60;
    if(self.link.preferredFramesPerSecond!=fps)self.link.preferredFramesPerSecond=fps;
}
-(void)style:(MTPill *)p{
    CGFloat d=p.size;
    UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];button.bounds=CGRectMake(0,0,d,d);
    button.accessibilityLabel=[NSString stringWithFormat:@"%@ reminder",p.name];button.accessibilityHint=@"Opens Taken and Skip options";
    [button addTarget:self action:@selector(hold:) forControlEvents:UIControlEventTouchDown];
    [button addTarget:self action:@selector(release:) forControlEvents:UIControlEventTouchCancel|UIControlEventTouchUpOutside];
    [button addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];
    UIView *rotor=[[UIView alloc]initWithFrame:CGRectMake(0,0,d,d)];rotor.userInteractionEnabled=NO;
    UIColor *color=MTColor(p.color);
    NSString *kind=[p.form isEqualToString:@"Tablet"]?@"Round":p.form;
    BOOL capsule=[kind isEqualToString:@"Capsule"],round=[kind isEqualToString:@"Round"];
    BOOL diamond=[kind isEqualToString:@"Diamond"];
    BOOL oval=[kind isEqualToString:@"Oval"]||[kind isEqualToString:@"Softgel"];
    BOOL oblong=[kind isEqualToString:@"Oblong"];
    // Non-pill symbolic forms get a capsule badge when no actual photo exists.
    if(!(capsule||round||diamond||oval||oblong))capsule=YES;
    UIImage *photo=(p.photo.length>0&&p.photo.length<=2400)?[UIImage imageWithData:p.photo]:nil;
    if(photo){
        CGFloat ratio=MIN(d/MAX(1,photo.size.width),d/MAX(1,photo.size.height));
        CGFloat pw=photo.size.width*ratio,ph=photo.size.height*ratio;
        p.artWidth=pw;p.artHeight=ph;
        UIImageView *iv=[[UIImageView alloc]initWithImage:photo];
        iv.frame=CGRectMake((d-pw)/2,(d-ph)/2,pw,ph);
        iv.contentMode=UIViewContentModeScaleAspectFit;iv.layer.cornerRadius=5;iv.clipsToBounds=YES;[rotor addSubview:iv];
        MTAddPillName(iv,p.name,CGRectInset(iv.bounds,pw*.12,ph*.24),YES,color,nil);
    }else if(capsule||round||diamond||oval||oblong){
        CGFloat pw=d*(round?.73:diamond?.82:.92);
        CGFloat ph=d*(round?.73:diamond?.82:oval?.57:.42);
        p.artWidth=pw;p.artHeight=ph;
        CGRect r=CGRectMake(0,0,pw,ph);
        UIBezierPath *path;
        if(diamond){
            path=[UIBezierPath bezierPath];[path moveToPoint:CGPointMake(pw/2,0)];[path addLineToPoint:CGPointMake(pw,ph/2)];[path addLineToPoint:CGPointMake(pw/2,ph)];[path addLineToPoint:CGPointMake(0,ph/2)];[path closePath];
        }else if(round||oval)path=[UIBezierPath bezierPathWithOvalInRect:r];
        else path=[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:capsule?ph/2:ph*.32];
        UIView *shape=[[UIView alloc]initWithFrame:CGRectMake((d-pw)/2,(d-ph)/2,pw,ph)];
        shape.layer.shadowPath=path.CGPath;shape.layer.shadowColor=color.CGColor;shape.layer.shadowOpacity=.45;shape.layer.shadowRadius=5;shape.layer.shadowOffset=CGSizeMake(0,2);
        UIView *inside=[[UIView alloc]initWithFrame:r];inside.backgroundColor=color;
        CAShapeLayer *mask=[CAShapeLayer layer];mask.frame=r;mask.path=path.CGPath;inside.layer.mask=mask;
        if(capsule){UIView *half=[[UIView alloc]initWithFrame:CGRectMake(pw/2,0,pw/2,ph)];half.backgroundColor=MTColor(p.secondary?:@"White");[inside addSubview:half];}
        CAGradientLayer *shine=[CAGradientLayer layer];shine.frame=r;shine.colors=@[(__bridge id)[UIColor.whiteColor colorWithAlphaComponent:.62].CGColor,(__bridge id)UIColor.clearColor.CGColor,(__bridge id)[UIColor.blackColor colorWithAlphaComponent:.20].CGColor];[inside.layer addSublayer:shine];
        if(p.score){UIView *score=[[UIView alloc]initWithFrame:CGRectMake(pw/2-.5,ph*.125,1,ph*.75)];score.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.23];[inside addSubview:score];}
        // The original custom imprint remains saved in MedTrack; floating text is name only.
        CGFloat sx=diamond?.46:round?.70:oval?.76:.82;
        CGFloat sy=diamond?.42:round?.64:oval?.61:.72;
        CGRect safe=CGRectMake(pw*(1-sx)/2,ph*(1-sy)/2,pw*sx,ph*sy);
        MTAddPillName(inside,p.name,safe,NO,color,capsule?MTColor(p.secondary?:@"White"):nil);
        CAShapeLayer *border=[CAShapeLayer layer];border.frame=r;border.path=path.CGPath;border.fillColor=UIColor.clearColor.CGColor;border.strokeColor=[UIColor.blackColor colorWithAlphaComponent:.10].CGColor;border.lineWidth=.6;[inside.layer addSublayer:border];
        [shape addSubview:inside];[rotor addSubview:shape];
    }else{
        p.artWidth=d*.72;p.artHeight=d*.72;
        NSString *symbol=[kind isEqualToString:@"Spray"]?@"spraycan":[kind isEqualToString:@"Liquid"]?@"drop.fill":@"pills.fill";
        UIImageView *img=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:d*.72 weight:UIImageSymbolWeightMedium]]];img.frame=CGRectMake(d*.14,d*.14,d*.72,d*.72);img.contentMode=UIViewContentModeScaleAspectFit;img.tintColor=color;[rotor addSubview:img];
    }
    rotor.transform=CGAffineTransformMakeRotation(p.angle+([p.form isEqualToString:@"Capsule"]&&!p.photo?-.49:0));
    [button addSubview:rotor];p.rotor=rotor;
    p.button=button;
}
-(void)record:(id)req{
    if(![MTString(req,@"sectionIdentifier") isEqualToString:MTBundle])return;
    NSString *rid=MTRequestID(req);if(!rid.length)return;
    id content=MTGet(req,@"content");NSDictionary *info=MTMetadata(req,content);
    NSString *subtitle=MTString(content,@"subtitle")?:MTString(req,@"subtitle");
    NSArray *parts=[subtitle componentsSeparatedByString:@" • "];
    BOOL v2=parts.count==13&&[parts[0] isEqualToString:@"Floating2"];
    BOOL marked=v2||(parts.count==5&&[parts[0] isEqualToString:@"Floating"]);
    if(!info&&!marked)return;
    NSString *title=MTString(content,@"title")?:MTString(req,@"title");
    if(!title.length)return;
    BOOL preview=[title isEqualToString:@"MedTrack test pill"];
    NSString *name=title;
    for(NSString *prefix in @[@"Time for ",@"Still waiting: "])if([name hasPrefix:prefix]){name=[name substringFromIndex:prefix.length];break;}
    if(preview)name=@"Test pill";
    NSString *thread=MTString(content,@"threadIdentifier")?:MTString(req,@"threadIdentifier");
    NSString *mid=[info[@"medicineID"] isKindOfClass:NSString.class]?info[@"medicineID"]:nil;
    NSNumber *day=[info[@"scheduledDay"] isKindOfClass:NSNumber.class]?info[@"scheduledDay"]:nil;
    NSString *key=preview?@"preview":(mid&&day?[NSString stringWithFormat:@"%@.%lld",mid,day.longLongValue]:([thread hasPrefix:@"medtrack.float."]?thread:rid));
    MTPill *old=self.pills[key];
    if(old&&[old.requestID isEqualToString:rid]&&!preview){old.request=req;return;}
    CGPoint oldPos=old?old.pos:CGPointZero,oldVel=old?old.vel:CGPointZero;
    if(old)[self drop:key];
    if(self.pills.count>=12)return; // Native notifications are never suppressed.
    MTPill *p=[MTPill new];p.key=key;p.requestID=rid;p.name=name;p.request=req;p.preview=preview;p.created=NSDate.date;
    p.body=MTString(content,@"message")?:MTString(content,@"body")?:@"Review the scheduled dose.";
    p.form=marked?parts[1]:([info[@"floatingForm"] isKindOfClass:NSString.class]?info[@"floatingForm"]:@"Tablet");
    p.color=marked?parts[2]:([info[@"floatingColor"] isKindOfClass:NSString.class]?info[@"floatingColor"]:@"Blue");
    p.drift=marked?[parts[3] isEqualToString:@"Drift"]:[info[@"floatingMotion"] isEqual:@"Drift"];
    p.size=MTClamp(marked?[parts[4] doubleValue]:([info[@"floatingSize"] isKindOfClass:NSNumber.class]?[info[@"floatingSize"] doubleValue]:58),44,78);
    p.secondary=v2?parts[5]:([info[@"floatingSecondary"] isKindOfClass:NSString.class]?info[@"floatingSecondary"]:@"White");
    p.score=v2?[parts[6] isEqualToString:@"1"]:([info[@"floatingScore"] isKindOfClass:NSNumber.class]?[info[@"floatingScore"] boolValue]:([p.form isEqualToString:@"Tablet"]||[p.form isEqualToString:@"Round"]));
    NSString *mark=v2?parts[7]:([info[@"floatingMarking"] isKindOfClass:NSString.class]?info[@"floatingMarking"]:@"");
    p.marking=[mark isEqualToString:@"_"]?@"":[mark substringToIndex:MIN((NSUInteger)10,mark.length)];
    if([info[@"floatingPhoto"] isKindOfClass:NSData.class]&&[info[@"floatingPhoto"] length]<=2400)p.photo=info[@"floatingPhoto"];
    CGFloat (^num)(NSString *,NSUInteger,CGFloat,CGFloat,CGFloat)=^CGFloat(NSString *k,NSUInteger idx,CGFloat fallback,CGFloat lo,CGFloat hi){
        id value=v2?parts[idx]:info[k];
        CGFloat x=[value respondsToSelector:@selector(doubleValue)]?[value doubleValue]:fallback;
        return MTClamp(isfinite(x)?x:fallback,lo,hi);
    };
    p.speed=num(@"floatingSpeed",8,1,.25,2.5);
    p.sensitivity=num(@"floatingSensitivity",9,1,.2,2.5);
    p.smoothness=num(@"floatingSmoothness",10,.65,0,1);
    p.bounce=num(@"floatingBounce",11,.72,0,.98);
    p.rotation=num(@"floatingRotation",12,.75,0,1.5);
    CGSize sz=UIScreen.mainScreen.bounds.size;NSUInteger n=self.pills.count;p.pos=CGPointMake(sz.width*(.25+.22*(n%3)),sz.height*(.32+.13*((n/3)%3)));
    if(old){p.pos=oldPos;p.vel=oldVel;}p.phase=n*1.7;[self style:p];p.button.center=p.pos;
    self.pills[key]=p;[self.window.rootViewController.view addSubview:p.button];[self refresh];
}
-(void)remove:(id)req{
    if(![MTString(req,@"sectionIdentifier") isEqualToString:MTBundle])return;
    NSString *rid=MTRequestID(req);if(!rid)return;
    for(MTPill *p in self.pills.allValues)if([p.requestID isEqualToString:rid])[self drop:p.key];
    [self refresh];
}
-(void)removeMany:(id)reqs{if([reqs conformsToProtocol:@protocol(NSFastEnumeration)])for(id r in reqs)[self remove:r];else [self remove:reqs];}
-(MTPill *)pillFor:(UIButton *)b{for(MTPill *p in self.pills.allValues)if(p.button==b)return p;return nil;}
-(void)hold:(UIButton *)b{MTPill *p=[self pillFor:b];p.held=YES;p.vel=CGPointZero;}
-(void)release:(UIButton *)b{[self pillFor:b].held=NO;}
-(UIButton *)panelButton:(NSString *)title color:(UIColor *)color tag:(NSInteger)tag{
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];b.backgroundColor=color;b.layer.cornerRadius=12;[b setTitle:title forState:UIControlStateNormal];[b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];b.titleLabel.font=[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];b.tag=tag;[b addTarget:self action:@selector(action:) forControlEvents:UIControlEventTouchUpInside];return b;
}
-(void)tap:(UIButton *)b{
    MTPill *p=[self pillFor:b];p.held=NO;if(!p||![self allowed])return;
    [self closePanel];self.selected=p;p.held=YES;
    UIView *root=self.window.rootViewController.view;CGFloat w=MIN(340,root.bounds.size.width-24),h=246;
    UIView *panel=[[UIView alloc]initWithFrame:CGRectMake((root.bounds.size.width-w)/2,(root.bounds.size.height-h)/2,w,h)];panel.backgroundColor=UIColor.secondarySystemBackgroundColor;panel.layer.cornerRadius=23;panel.layer.shadowColor=UIColor.blackColor.CGColor;panel.layer.shadowOpacity=.25;panel.layer.shadowRadius=16;panel.autoresizingMask=UIViewAutoresizingFlexibleTopMargin|UIViewAutoresizingFlexibleBottomMargin|UIViewAutoresizingFlexibleLeftMargin|UIViewAutoresizingFlexibleRightMargin;
    UILabel *title=[[UILabel alloc]initWithFrame:CGRectMake(18,13,w-36,48)];title.text=p.name;title.numberOfLines=2;title.font=[UIFont systemFontOfSize:19 weight:UIFontWeightBold];[panel addSubview:title];
    UILabel *body=[[UILabel alloc]initWithFrame:CGRectMake(18,62,w-36,60)];body.numberOfLines=3;body.font=[UIFont systemFontOfSize:13];body.textColor=UIColor.secondaryLabelColor;body.text=p.preview?@"This is a test. No medication record will change.":p.body;[panel addSubview:body];
    UIButton *taken=[self panelButton:p.preview?@"Dismiss test":@"Taken" color:UIColor.systemGreenColor tag:1];taken.frame=CGRectMake(16,130,p.preview?w-32:(w-40)/2,45);[panel addSubview:taken];
    if(!p.preview){UIButton *skip=[self panelButton:@"Skip" color:UIColor.systemOrangeColor tag:2];skip.frame=CGRectMake(w/2+4,130,(w-40)/2,45);[panel addSubview:skip];}
    UIButton *close=[self panelButton:@"Cancel" color:UIColor.systemGrayColor tag:0];close.frame=CGRectMake(16,185,w-32,42);[panel addSubview:close];
    self.panel=panel;[root addSubview:panel];
}
// Find only a native action belonging to this exact notification request.
// Never synthesize an action or write a health record from SpringBoard.
-(id)findAction:(id)value identifier:(NSString *)identifier depth:(NSUInteger)depth{
    if(!value||depth>4)return nil;
    if([value isKindOfClass:NSDictionary.class]){for(id v in [value allValues]){id a=[self findAction:v identifier:identifier depth:depth+1];if(a)return a;}return nil;}
    if([value isKindOfClass:NSArray.class]||[value isKindOfClass:NSSet.class]){for(id v in value){id a=[self findAction:v identifier:identifier depth:depth+1];if(a)return a;}return nil;}
    NSString *ident=MTString(value,@"identifier")?:MTString(value,@"actionIdentifier");
    NSString *title=MTString(value,@"title");
    if([ident isEqualToString:identifier]||[title isEqualToString:[identifier isEqualToString:@"TAKEN"]?@"Taken":@"Skip dose"])return value;
    return nil;
}
-(BOOL)execute:(id)action request:(id)req{
    if(!action||!req||![self allowed])return NO;
    id wrapper=MTGet(UIApplication.sharedApplication,@"notificationDispatcher");
    id dispatcher=MTGet(wrapper,@"dispatcher")?:MTDispatcher;
    SEL run=NSSelectorFromString(@"destination:executeAction:forNotificationRequest:requestAuthentication:withParameters:completion:");
    SEL registered=NSSelectorFromString(@"_isRegisteredDestination:");
    if(!dispatcher||!MTVoidMethod([dispatcher class],run,8)||![dispatcher respondsToSelector:registered])return NO;
    @try{
        NSMethodSignature *sig=[dispatcher methodSignatureForSelector:run];const char *auth=[sig getArgumentTypeAtIndex:5];if(!auth||(auth[0]!='B'&&auth[0]!='c'))return NO;
        id destinations=MTGet(req,@"requestDestinations");id dest=nil;
        for(NSString *name in @[@"notificationCenterDestination",@"lockScreenDestination",@"bannerDestination"]){
            id candidate=MTGet(wrapper,name);NSString *identifier=MTString(candidate,@"identifier")?:MTString(candidate,@"destinationIdentifier");
            if(candidate&&identifier&&[destinations respondsToSelector:@selector(containsObject:)]&&[destinations containsObject:identifier]&&((BOOL(*)(id,SEL,id))objc_msgSend)(dispatcher,registered,candidate)){dest=candidate;break;}
        }
        if(!dest||![self allowed])return NO;
        ((void(*)(id,SEL,id,id,id,BOOL,id,id))objc_msgSend)(dispatcher,run,dest,action,req,YES,nil,^{});
        return YES;
    }@catch(__unused NSException *e){return NO;}
}
-(void)action:(UIButton *)sender{
    MTPill *p=self.selected;if(!p||![self allowed]){[self closePanel];return;}
    if(sender.tag==0){[self closePanel];return;}
    if(p.preview){[self drop:p.key];[self refresh];return;}
    if(CACurrentMediaTime()<p.blockedUntil)return;
    NSString *identifier=sender.tag==1?@"TAKEN":@"SKIP";
    id action=[self findAction:MTGet(p.request,@"supplementaryActions") identifier:identifier depth:0];
    if(!action)action=[self findAction:MTGet(p.request,@"actions") identifier:identifier depth:0];
    if([self execute:action request:p.request]){
        p.blockedUntil=CACurrentMediaTime()+3;[self closePanel];return;
    }
    // Native default action opens the app's exact-dose confirmation sheet.
    if([self execute:MTGet(p.request,@"defaultAction") request:p.request]){[self closePanel];return;}
    [sender setTitle:@"Use notification" forState:UIControlStateNormal];
}
-(void)step:(CADisplayLink *)link{
    if(!self.window||!self.pills.count)return;
    CGFloat dt=self.last?MTClamp(link.timestamp-self.last,1.0/240,1.0/30):1.0/60;self.last=link.timestamp;
    CGSize sz=self.window.bounds.size;if(sz.width<100||sz.height<100)return;
    CMDeviceMotion *m=self.motion.deviceMotion;CMAccelerometerData *a=self.motion.accelerometerData;
    CMAcceleration g=m?m.gravity:(a?a.acceleration:(CMAcceleration){0,0,0});
    CGFloat gx=g.x,gy=-g.y;
    switch(self.window.windowScene.interfaceOrientation){
        case UIInterfaceOrientationLandscapeLeft:{CGFloat t=gx;gx=gy;gy=-t;break;}
        case UIInterfaceOrientationLandscapeRight:{CGFloat t=gx;gx=-gy;gy=t;break;}
        case UIInterfaceOrientationPortraitUpsideDown:gx=-gx;gy=-gy;break;default:break;
    }
    if((!m&&!a)||!isfinite(gx)||!isfinite(gy)||hypot(gx,gy)<.04){gx=0;gy=0;}
    NSArray<MTPill *> *balls=[self.pills.allValues sortedArrayUsingComparator:^NSComparisonResult(MTPill *a,MTPill *b){return [a.key compare:b.key];}];
    for(MTPill *p in balls){
        if(p.held)continue;
        CGFloat smoothing=1-exp(-dt*(24-20*p.smoothness));
        p.gravity=CGPointMake(p.gravity.x+(gx-p.gravity.x)*smoothing,p.gravity.y+(gy-p.gravity.y)*smoothing);
        CGFloat ax=p.gravity.x*820*p.sensitivity*p.speed,ay=p.gravity.y*820*p.sensitivity*p.speed;
        if(p.drift){p.phase+=dt*.6*p.speed;ax=ax*.28+cos(p.phase)*200*p.speed;ay=ay*.28+sin(p.phase)*200*p.speed;}
        CGFloat drag=exp(-dt*(p.drift?1.5:2.7));p.vel=CGPointMake((p.vel.x+ax*dt)*drag,(p.vel.y+ay*dt)*drag);
        CGFloat speed=hypot(p.vel.x,p.vel.y),maxSpeed=480*p.speed;
        if(speed>maxSpeed)p.vel=CGPointMake(p.vel.x*maxSpeed/speed,p.vel.y*maxSpeed/speed);
        if(!p.drift&&fabs(ax)<12&&fabs(p.vel.x)<3)p.vel=CGPointMake(0,p.vel.y);
        if(!p.drift&&fabs(ay)<12&&fabs(p.vel.y)<3)p.vel=CGPointMake(p.vel.x,0);
        p.pos=CGPointMake(p.pos.x+p.vel.x*dt,p.pos.y+p.vel.y*dt);
        CGFloat rz=m?m.rotationRate.z:0;
        if(isfinite(rz)&&fabs(rz)>.045)p.angle=remainder(p.angle+rz*dt*p.rotation,2*M_PI);
        if(p.drift)p.angle=remainder(p.angle+sin(p.phase)*dt*.45*p.rotation,2*M_PI);
        if(p.rotation==0)p.angle=0;
        CGFloat angle=p.angle+([p.form isEqualToString:@"Capsule"]&&!p.photo?-.49:0);
        p.rotor.transform=CGAffineTransformMakeRotation(angle);
        // Collision boundaries use visible pill artwork, not the padded button.
        // No status-bar / dock / safe-area margin: the pill reaches all 4 edges.
        CGFloat rx=MIN(sz.width/2,(fabs(cos(angle))*p.artWidth+fabs(sin(angle))*p.artHeight)/2);
        CGFloat ry=MIN(sz.height/2,(fabs(sin(angle))*p.artWidth+fabs(cos(angle))*p.artHeight)/2);
        CGFloat hiX=MAX(rx,sz.width-rx),hiY=MAX(ry,sz.height-ry);
        if(p.pos.x<=rx&&p.vel.x<0)p.vel=CGPointMake(fabs(p.vel.x)<25?0:-p.vel.x*p.bounce,p.vel.y);
        if(p.pos.x>=hiX&&p.vel.x>0)p.vel=CGPointMake(fabs(p.vel.x)<25?0:-p.vel.x*p.bounce,p.vel.y);
        if(p.pos.y<=ry&&p.vel.y<0)p.vel=CGPointMake(p.vel.x,fabs(p.vel.y)<25?0:-p.vel.y*p.bounce);
        if(p.pos.y>=hiY&&p.vel.y>0)p.vel=CGPointMake(p.vel.x,fabs(p.vel.y)<25?0:-p.vel.y*p.bounce);
        p.pos=CGPointMake(MTClamp(p.pos.x,rx,hiX),MTClamp(p.pos.y,ry,hiY));
    }
    for(NSUInteger i=0;i<balls.count;i++)for(NSUInteger j=i+1;j<balls.count;j++){
        MTPill *p=balls[i],*q=balls[j];if(p.held||q.held)continue;
        CGFloat dx=q.pos.x-p.pos.x,dy=q.pos.y-p.pos.y,dist=hypot(dx,dy),limit=(MAX(p.artWidth,p.artHeight)+MAX(q.artWidth,q.artHeight))*.5+3;
        if(dist<limit){CGFloat nx=dist>.01?dx/dist:1,ny=dist>.01?dy/dist:0,sep=(limit-dist)*.5;
            p.pos=CGPointMake(p.pos.x-nx*sep,p.pos.y-ny*sep);q.pos=CGPointMake(q.pos.x+nx*sep,q.pos.y+ny*sep);
            CGFloat rel=(q.vel.x-p.vel.x)*nx+(q.vel.y-p.vel.y)*ny;
            if(rel<0){CGFloat impulse=-rel*(1+(p.bounce+q.bounce)*.5)*.5;p.vel=CGPointMake(p.vel.x-nx*impulse,p.vel.y-ny*impulse);q.vel=CGPointMake(q.vel.x+nx*impulse,q.vel.y+ny*impulse);}
        }
    }
    NSArray<NSValue *> *foreign=MTNotifyGlowObstacles(self.window);
    NSMutableArray<NSValue *> *occupied=[foreign mutableCopy];
    for(MTPill *p in balls){
        CGFloat angle=p.angle+([p.form isEqualToString:@"Capsule"]&&!p.photo?-.49:0);
        CGFloat rx=MIN(sz.width/2,(fabs(cos(angle))*p.artWidth+fabs(sin(angle))*p.artHeight)/2);
        CGFloat ry=MIN(sz.height/2,(fabs(sin(angle))*p.artWidth+fabs(cos(angle))*p.artHeight)/2);
        p.pos=CGPointMake(MTClamp(p.pos.x,rx,MAX(rx,sz.width-rx)),MTClamp(p.pos.y,ry,MAX(ry,sz.height-ry)));
        // Protect the full touch target, not only the pill silhouette.
        // Foreign icons get priority. All pills keep their original identity.
        if(foreign.count){
            CGFloat half=p.size*.5+3;
            CGPoint free=p.pos;
            if(!MTNearestFree(p.pos,half,rx,ry,sz,occupied,&free)){
                // Rare fully packed display: retain the dose and native notification.
                // Restore the pill immediately when a free position exists.
                p.button.hidden=YES;continue;
            }
            if(fabs(free.x-p.pos.x)>.1)p.vel=CGPointMake(0,p.vel.y);
            if(fabs(free.y-p.pos.y)>.1)p.vel=CGPointMake(p.vel.x,0);
            p.pos=free;
            [occupied addObject:[NSValue valueWithCGRect:CGRectMake(free.x-half,free.y-half,half*2,half*2)]];
        }
        p.button.hidden=NO;
        p.button.center=p.pos;
    }
}
@end
static void MTMain(dispatch_block_t b){if(NSThread.isMainThread)b();else dispatch_async(dispatch_get_main_queue(),b);}
%group MTPost
%hook NCNotificationDispatcher
-(void)postNotificationWithRequest:(id)r{%orig;MTMain(^{MTDispatcher=self;[[MTFloating shared] record:r];});}
%end
%end
%group MTAccepted
%hook NCNotificationDispatcher
-(void)_didPostNotificationRequest:(id)r{%orig;MTMain(^{MTDispatcher=self;[[MTFloating shared] record:r];});}
%end
%end
%group MTRemoved
%hook NCNotificationDispatcher
-(void)_didRemoveNotificationRequest:(id)r{%orig;MTMain(^{[[MTFloating shared] remove:r];});}
%end
%end
%group MTWithdraw
%hook NCNotificationDispatcher
-(void)withdrawNotificationWithRequest:(id)r{%orig;MTMain(^{[[MTFloating shared] remove:r];});}
%end
%end
%group MTClear
%hook NCNotificationDispatcher
-(void)destination:(id)d requestsClearingNotificationRequests:(id)r{%orig;MTMain(^{[[MTFloating shared] removeMany:r];});}
%end
%end
%group MTClearFrom
%hook NCNotificationDispatcher
-(void)destination:(id)d requestsClearingNotificationRequests:(id)r fromDestinations:(id)ds{%orig;MTMain(^{[[MTFloating shared] removeMany:r];});}
%end
%end
%ctor{
    @autoreleasepool{
        Class c=NSClassFromString(@"NCNotificationDispatcher");
        if(MTVoidMethod(c,@selector(_didPostNotificationRequest:),3)){%init(MTAccepted);}
        else if(MTVoidMethod(c,@selector(postNotificationWithRequest:),3)){%init(MTPost);}
        if(MTVoidMethod(c,@selector(_didRemoveNotificationRequest:),3)){%init(MTRemoved);}
        if(MTVoidMethod(c,@selector(withdrawNotificationWithRequest:),3)){%init(MTWithdraw);}
        if(MTVoidMethod(c,@selector(destination:requestsClearingNotificationRequests:),4)){%init(MTClear);}
        if(MTVoidMethod(c,@selector(destination:requestsClearingNotificationRequests:fromDestinations:),5)){%init(MTClearFrom);}
        NSLog(@"[MedTrack Floating] Initialized SpringBoard companion 1.1.2");
    }
}
