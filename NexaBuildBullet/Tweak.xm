#import "Shared.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <math.h>
#import <AudioToolbox/AudioToolbox.h>
#import <dlfcn.h>

// Resolve only known app bundles, not arbitrary paths supplied by events.
static NSURL *NBAppURL(NSString *identifier, NSString *selectorName) {
    Class cls=NSClassFromString(@"LSApplicationProxy");
    SEL lookup=NSSelectorFromString(@"applicationProxyForIdentifier:");
    if(![cls respondsToSelector:lookup]) return nil;
    id proxy=((id(*)(id,SEL,id))objc_msgSend)(cls,lookup,identifier);
    SEL selector=NSSelectorFromString(selectorName);
    if(![proxy respondsToSelector:selector]) return nil;
    id result=((id(*)(id,SEL))objc_msgSend)(proxy,selector);
    return [result isKindOfClass:NSURL.class] && [result isFileURL] ? result : nil;
}
static NSString *NBFallbackTone(NSString *state) {
    return [state isEqual:@"success"] ? @"triumph" : [state isEqual:@"failure"] ? @"descending" : @"pulse";
}
static NSSet *NBAllowedTones(void) {
    static NSSet *tones; static dispatch_once_t once;
    dispatch_once(&once,^{tones=[NSSet setWithArray:@[@"system",@"silent",@"pulse",@"crystal",@"beacon",@"orbit",@"ripple",@"nova",@"spark",@"ascension",@"triumph",@"aurora",@"sonar",@"alert",@"descending",@"radar",@"digital"]];});
    return tones;
}
static NSString *NBReadTone(NSString *state) {
    NSURL *base=NBAppURL(@"uk.zeshanbarvi.nexabuild",@"dataContainerURL");
    if(!base) return NBFallbackTone(state);
    NSURL *url=[base URLByAppendingPathComponent:@"Documents/NexaBuildBulletTones.json"];
    NSDictionary *attrs=[[NSFileManager defaultManager] attributesOfItemAtPath:url.path error:NULL];
    if(!attrs || [attrs[NSFileSize] unsignedLongLongValue]>4096) return NBFallbackTone(state);
    NSData *data=[NSData dataWithContentsOfURL:url];
    id prefs=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]:nil;
    id tone=[prefs isKindOfClass:NSDictionary.class]?prefs[state]:nil;
    return [tone isKindOfClass:NSString.class] && [NBAllowedTones() containsObject:tone] ? tone : NBFallbackTone(state);
}
static NSURL *NBToneURL(NSString *tone) {
    NSString *name=[NSString stringWithFormat:@"nexa_%@.wav",tone];
    NSURL *settings=NBAppURL(@"com.nextsolution.nexabuildbullet.settings",@"bundleURL");
    NSURL *candidate=[settings URLByAppendingPathComponent:name];
    if(candidate && [[NSFileManager defaultManager] fileExistsAtPath:candidate.path]) return candidate;
    // RootHide resolves the dylib's installed root; use fixed package-owned path.
    Dl_info info;
    if(dladdr((const void *)&NBToneURL,&info) && info.dli_fname) {
        NSString *dir=[@(info.dli_fname) stringByDeletingLastPathComponent];
        for(NSUInteger i=0;i<4 && dir.length>1;i++,dir=[dir stringByDeletingLastPathComponent]) {
            NSString *path=[dir stringByAppendingPathComponent:[@"Applications/NexaBullet.app" stringByAppendingPathComponent:name]];
            if([[NSFileManager defaultManager] fileExistsAtPath:path]) return [NSURL fileURLWithPath:path];
        }
    }
    return nil;
}
static void NBPlayTone(NSDictionary *event) {
    NSString *state=event[@"state"];
    id raw=event[@"tone"];
    NSString *tone=[raw isKindOfClass:NSString.class] && [NBAllowedTones() containsObject:raw] ? raw : NBReadTone(state);
    if([tone isEqual:@"silent"]) return;
    if([tone isEqual:@"system"]) { AudioServicesPlaySystemSound(1007); return; }
    NSURL *url=NBToneURL(tone);
    SystemSoundID sound=0;
    if(url && AudioServicesCreateSystemSoundID((__bridge CFURLRef)url,&sound)==kAudioServicesNoError) {
        AudioServicesPlaySystemSoundWithCompletion(sound,^{AudioServicesDisposeSystemSoundID(sound);});
    } else {
        // Audible fallback if the resource could not be resolved.
        AudioServicesPlaySystemSound(1007);
    }
}

@interface NBWindow : UIWindow
@end
@implementation NBWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *hit = [super hitTest:p withEvent:e];
    if(hit == self || hit == self.rootViewController.view) return nil;
    // Only the tagged pill receives touches. Splash particles do not.
    for(UIView *v=hit;v && v!=self;v=v.superview) if(v.tag==710) return hit;
    return nil;
}
@end
@interface NBController : NSObject
@property(nonatomic,strong) NBWindow *window;
@property(nonatomic,strong) UIView *pill;
@property(nonatomic,strong) UIColor *color;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *queue;
@property(nonatomic,strong) NSMutableOrderedSet<NSString *> *seen;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,assign) BOOL dismissing;
+ (instancetype)shared;
- (void)enqueue:(NSDictionary *)event;
- (void)readEvents;
- (void)test;
- (void)settingsChanged;
@end
@implementation NBController
+ (instancetype)shared {
    static NBController *c; static dispatch_once_t once;
    dispatch_once(&once,^{c=[NBController new];c.queue=[NSMutableArray array];c.seen=[NSMutableOrderedSet orderedSet];});
    return c;
}
- (void)makeWindow {
    if(self.window) return;
    // Non-key overlay: no keyboard capture or system notification framework.
    NBWindow *w=[[NBWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    for(UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if([scene isKindOfClass:UIWindowScene.class] && scene.activationState==UISceneActivationStateForegroundActive) {
            w.windowScene=(UIWindowScene *)scene; break;
        }
    }
    w.frame=UIScreen.mainScreen.bounds;
    w.windowLevel=UIWindowLevelAlert+15;
    w.backgroundColor=UIColor.clearColor;
    UIViewController *vc=[UIViewController new];
    vc.view.backgroundColor=UIColor.clearColor;
    w.rootViewController=vc;
    w.hidden=NO;
    self.window=w;
}
- (void)enqueue:(NSDictionary *)event {
    if(![NBRead()[@"enabled"] boolValue]) return;
    NSString *state=event[@"state"], *name=event[@"name"];
    if(![state isKindOfClass:NSString.class] || ![@[@"started",@"success",@"failure"] containsObject:state] || ![name isKindOfClass:NSString.class]) return;
    if(self.queue.count>=12) [self.queue removeObjectAtIndex:0];
    [self.queue addObject:event]; [self presentNext];
}
- (void)presentNext {
    if(self.pill || self.dismissing || !self.queue.count) return;
    NSDictionary *cfg=NBRead();
    if(![cfg[@"enabled"] boolValue]) { [self.queue removeAllObjects]; return; }
    NSDictionary *e=self.queue.firstObject; [self.queue removeObjectAtIndex:0];
    NSString *state=e[@"state"], *name=e[@"name"];
    BOOL ok=[state isEqual:@"success"], bad=[state isEqual:@"failure"];
    NSString *status=ok?@"Success":bad?@"Failed":@"In Progress";
    UIColor *c=ok?[UIColor colorWithRed:.22 green:1 blue:.50 alpha:1]:bad?[UIColor colorWithRed:1 green:.25 blue:.31 alpha:1]:[UIColor colorWithRed:.28 green:.62 blue:1 alpha:1];
    self.color=c;
    [self makeWindow]; self.window.hidden=NO;
    CGRect bounds=self.window.rootViewController.view.bounds;
    if(CGRectIsEmpty(bounds)) bounds=UIScreen.mainScreen.bounds;
    CGFloat width=MIN(bounds.size.width-24,MAX(130,bounds.size.width*NBClamp([cfg[@"width"] doubleValue],.35,.65)));
    CGFloat h=21, y=bounds.size.height*NBClamp([cfg[@"height"] doubleValue],.30,.85)-h/2;
    CGFloat endX=12; // Compact left-aligned, never full-width.
    UIView *pill=[[UIView alloc] initWithFrame:CGRectMake(-width-12,y,width,h)];
    pill.tag=710; pill.layer.cornerRadius=h/2; pill.layer.borderWidth=.75; pill.layer.borderColor=[c colorWithAlphaComponent:.85].CGColor;
    pill.backgroundColor=[UIColor colorWithWhite:.08 alpha:.88];
    pill.layer.shadowColor=c.CGColor; pill.layer.shadowRadius=5; pill.layer.shadowOpacity=.48; pill.layer.shadowOffset=CGSizeZero;
    UIVisualEffectView *blur=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    blur.frame=pill.bounds; blur.layer.cornerRadius=h/2; blur.clipsToBounds=YES; blur.userInteractionEnabled=NO;
    [pill addSubview:blur];
    UILabel *prefix=[[UILabel alloc] initWithFrame:CGRectZero]; prefix.font=[UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold]; prefix.textColor=c; prefix.text=status;
    [prefix sizeToFit]; CGFloat pw=ceil(prefix.bounds.size.width);
    prefix.frame=CGRectMake(8,0,pw,h); prefix.userInteractionEnabled=NO; [pill addSubview:prefix];
    UILabel *label=[[UILabel alloc] initWithFrame:CGRectMake(8+pw+7,0,MAX(0,width-pw-23),h)];
    label.font=[UIFont systemFontOfSize:10.5 weight:UIFontWeightMedium]; label.textColor=UIColor.whiteColor;
    label.numberOfLines=1; label.lineBreakMode=NSLineBreakByTruncatingTail; label.userInteractionEnabled=NO;
    name=[[name componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "];
    if([cfg[@"number"] boolValue] && [e[@"number"] respondsToSelector:@selector(integerValue)] && [e[@"number"] integerValue]>0) name=[name stringByAppendingFormat:@" #%ld",(long)[e[@"number"] integerValue]];
    label.text=[@"│ " stringByAppendingString:name]; [pill addSubview:label];
    pill.accessibilityLabel=[NSString stringWithFormat:@"%@, %@",status,name]; pill.isAccessibilityElement=YES; pill.accessibilityTraits=UIAccessibilityTraitButton;
    [pill addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)]];
    [self.window.rootViewController.view addSubview:pill]; self.pill=pill;
    [UIView animateWithDuration:.40 delay:0 usingSpringWithDamping:.80 initialSpringVelocity:.45 options:UIViewAnimationOptionBeginFromCurrentState animations:^{CGRect r=pill.frame;r.origin.x=endX;pill.frame=r;} completion:nil];
    if([cfg[@"sound"] boolValue]) NBPlayTone(e);
    if([cfg[@"haptic"] boolValue]) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleSoft] impactOccurred];
    CGFloat duration=[cfg[@"duration"] doubleValue];
    if(duration>0) self.timer=[NSTimer scheduledTimerWithTimeInterval:NBClamp(duration,3,15) target:self selector:@selector(timedOut:) userInfo:nil repeats:NO];
}
- (void)tapped:(UITapGestureRecognizer *)g {
    if([NBRead()[@"haptic"] boolValue]) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    [self dismissWithSplash:YES point:[g locationInView:self.window.rootViewController.view]];
}
- (void)timedOut:(NSTimer *)timer { [self dismissWithSplash:NO point:CGPointZero]; }
- (void)dismissWithSplash:(BOOL)splash point:(CGPoint)point {
    if(!self.pill || self.dismissing) return;
    self.dismissing=YES; [self.timer invalidate]; self.timer=nil;
    UIView *pill=self.pill; self.pill=nil;
    UIView *root=self.window.rootViewController.view; UIColor *c=self.color;
    if(splash) {
        // Small water-drop droplets with radial motion and fading highlights.
        for(NSInteger i=0;i<12;i++) {
            CGFloat a=(CGFloat)i*2*M_PI/12, d=3+(i%3)*1.7, travel=15+(i%4)*8;
            UIView *drop=[[UIView alloc] initWithFrame:CGRectMake(point.x-d/2,point.y-d/2,d,d)];
            drop.backgroundColor=[c colorWithAlphaComponent:.8]; drop.layer.cornerRadius=d/2;
            drop.layer.borderWidth=.5; drop.layer.borderColor=[UIColor.whiteColor colorWithAlphaComponent:.65].CGColor;
            drop.userInteractionEnabled=NO; [root addSubview:drop];
            [UIView animateWithDuration:.36+(i%3)*.05 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
                drop.center=CGPointMake(point.x+cos(a)*travel,point.y+sin(a)*travel+7);drop.alpha=0;drop.transform=CGAffineTransformMakeScale(.25,.25);
            } completion:^(__unused BOOL finished){[drop removeFromSuperview];}];
        }
    }
    [UIView animateWithDuration:.22 animations:^{pill.alpha=0;pill.transform=CGAffineTransformMakeScale(splash?.20:.92,splash?.35:.92);} completion:^(__unused BOOL finished){
        [pill removeFromSuperview];self.dismissing=NO;
        if(!self.queue.count){self.window.hidden=YES;} [self presentNext];
    }];
}
- (void)settingsChanged {
    if(![NBRead()[@"enabled"] boolValue]) { [self.queue removeAllObjects]; [self dismissWithSplash:NO point:CGPointZero]; }
}
- (void)test {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        [self enqueue:@{@"state":@"started",@"name":@"QuickFloat test",@"number":@1}];
        [self enqueue:@{@"state":@"success",@"name":@"NexaPlay IPA",@"number":@2}];
        [self enqueue:@{@"state":@"failure",@"name":@"Module Glass",@"number":@3}];
    });
}
- (void)readEvents {
    // Read only the specific app's own Documents event file. No broad
    // container search, no token access, no normal notification interception.
    Class cls=NSClassFromString(@"LSApplicationProxy");
    SEL lookup=NSSelectorFromString(@"applicationProxyForIdentifier:");
    if(![cls respondsToSelector:lookup]) return;
    id proxy=((id(*)(id,SEL,id))objc_msgSend)(cls,lookup,@"uk.zeshanbarvi.nexabuild");
    SEL dataURL=NSSelectorFromString(@"dataContainerURL");
    if(![proxy respondsToSelector:dataURL]) return;
    NSURL *base=((id(*)(id,SEL))objc_msgSend)(proxy,dataURL);
    if(![base isKindOfClass:NSURL.class] || !base.isFileURL) return;
    NSURL *url=[base URLByAppendingPathComponent:@"Documents/NexaBuildBulletEvents.json"];
    NSDictionary *attributes=[[NSFileManager defaultManager] attributesOfItemAtPath:url.path error:NULL];
    if(!attributes || [attributes[NSFileSize] unsignedLongLongValue]>65536) return;
    NSData *data=[NSData dataWithContentsOfURL:url]; if(!data) return;
    id events=[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if(![events isKindOfClass:NSArray.class]) return;
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    for(id obj in events) {
        if(![obj isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *event=obj; NSString *eid=event[@"id"];
        if(![eid isKindOfClass:NSString.class] || eid.length>64 || [self.seen containsObject:eid] || ![event[@"timestamp"] respondsToSelector:@selector(doubleValue)]) continue;
        NSTimeInterval age=now-[event[@"timestamp"] doubleValue]; if(age< -5 || age>90) continue;
        [self.seen addObject:eid]; if(self.seen.count>200) [self.seen removeObjectAtIndex:0];
        [self enqueue:event];
    }
}
@end
%ctor {
    dispatch_async(dispatch_get_main_queue(), ^{
        int a=0,b=0,c=0;
        notify_register_dispatch(NBChanged,&a,dispatch_get_main_queue(),^(__unused int token){[[NBController shared] settingsChanged];});
        notify_register_dispatch(NBTest,&b,dispatch_get_main_queue(),^(__unused int token){[[NBController shared] test];});
        notify_register_dispatch(NBEvent,&c,dispatch_get_main_queue(),^(__unused int token){[[NBController shared] readEvents];});
    });
}
