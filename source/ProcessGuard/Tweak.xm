#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <notify.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
#import <stdint.h>
#import <stdlib.h>
static CFStringRef const SnapshotDomain=CFSTR("com.nextsolution.processguard.snapshot");
static NSDictionary *liveRow;
static BOOL testPending=NO;
static NSString *thermalText;
static NSMutableDictionary *lastAlert;
static double PGNow(void){return NSProcessInfo.processInfo.systemUptime;}
static CFStringRef const Domain=CFSTR("com.nextsolution.processguard");
static id pref(NSString *key,id fallback) {
 CFPreferencesAppSynchronize(Domain);
 return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,Domain)) ?: fallback;
}
static NSArray *PGIgnored(void){
 id v=pref(@"IgnoredNames",@[]);return [v isKindOfClass:NSArray.class]?v:@[];
}
static void PGIgnore(NSString *name){
 if(!name.length)return;
 NSMutableArray *v=[PGIgnored() mutableCopy];if(![v containsObject:name])[v addObject:name];
 CFPreferencesSetAppValue(CFSTR("IgnoredNames"),(__bridge CFArrayRef)v,Domain);CFPreferencesAppSynchronize(Domain);
 notify_post("com.nextsolution.processguard.ignored");
}
static BOOL enabled(void){return [pref(@"Enabled",@YES) boolValue];}
static void haptic(void){if([pref(@"Haptics",@YES) boolValue]) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];}
@interface PGWindow : UIWindow
@property(nonatomic,weak) UIView *panel;
@end
@implementation PGWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
 UIView *panel=self.panel;
 if(!panel || !CGRectContainsPoint([panel convertRect:panel.bounds toView:self],p)) return nil;
 return [super hitTest:p withEvent:e];
}
@end
static PGWindow *window;
static UIView *panel;
static NSUInteger generation=0;
static BOOL expanded=NO;
static NSString *grade;
static UIColor *accent;
static void closePanel(void){
 window.hidden=YES; window.panel=nil; window=nil; panel=nil; expanded=NO;
}
static UILabel *label(NSString *s,CGFloat size,UIColor *color,UIFontWeight weight){
 UILabel *v=[UILabel new];v.text=s;v.font=[UIFont systemFontOfSize:size weight:weight];v.textColor=color;v.numberOfLines=0;return v;
}
static UIButton *button(NSString *title,UIColor *color,void (^action)(void)){
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
 [b setTitle:title forState:UIControlStateNormal];[b setTitleColor:color forState:UIControlStateNormal];
 b.titleLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];b.titleLabel.adjustsFontSizeToFitWidth=YES;
 b.backgroundColor=[color colorWithAlphaComponent:.13];b.layer.cornerRadius=12;
 [b addAction:[UIAction actionWithHandler:^(__kindof UIAction *a){haptic();action();}] forControlEvents:UIControlEventTouchUpInside];
 [b.heightAnchor constraintEqualToConstant:44].active=YES;return b;
}
static void renderPanel(NSString *status);
static void simulate(NSString *s){renderPanel(s);}
static void renderPanel(NSString *status){
 if(!window)return;
 [panel removeFromSuperview];
 UIView *root=window.rootViewController.view;
 panel=[UIView new]; panel.translatesAutoresizingMaskIntoConstraints=NO;panel.backgroundColor=[UIColor colorWithRed:.065 green:.07 blue:.095 alpha:.98];
 panel.layer.cornerRadius=25;panel.layer.borderWidth=1.5;panel.layer.borderColor=accent.CGColor;
 panel.layer.shadowColor=accent.CGColor;panel.layer.shadowOpacity=[pref(@"Glow",@YES) boolValue]?.45:0;panel.layer.shadowRadius=14;panel.layer.shadowOffset=CGSizeZero;
 [root addSubview:panel];window.panel=panel;
 CGFloat width=MIN(410,CGRectGetWidth(window.bounds)-24);
 [NSLayoutConstraint activateConstraints:@[[panel.centerXAnchor constraintEqualToAnchor:root.centerXAnchor],[panel.topAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.topAnchor constant:8],[panel.widthAnchor constraintEqualToConstant:width]]];
 UIStackView *stack=[[UIStackView alloc] init];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=10;stack.translatesAutoresizingMaskIntoConstraints=NO;
 [panel addSubview:stack];[NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:16],[stack.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-16],[stack.topAnchor constraintEqualToAnchor:panel.topAnchor constant:14],[stack.bottomAnchor constraintEqualToAnchor:panel.bottomAnchor constant:-14]]];
 UIStackView *head=[UIStackView new];head.axis=UILayoutConstraintAxisHorizontal;head.spacing=8;head.alignment=UIStackViewAlignmentCenter;
 UILabel *title=label(liveRow?@"●  PROCESS GUARD · LIVE":@"●  PROCESS GUARD · TEST",12,accent,UIFontWeightBold);
 [title setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
 [head addArrangedSubview:title];[head addArrangedSubview:button(expanded?@"⌃":@"⌄",accent,^{expanded=!expanded;renderPanel(nil);})];[head addArrangedSubview:button(@"×",UIColor.whiteColor,^{closePanel();})];
 [stack addArrangedSubview:head];
 NSString *temperature=[@{@"cool":@"32°C · COOL",@"warm":@"37°C · WARM",@"hot":@"42°C · HOT",@"critical":@"47°C · CRITICAL"} objectForKey:grade] ?: @"47°C · CRITICAL";
 double cpu=liveRow?[liveRow[@"cpu"] doubleValue]:68;
 [stack addArrangedSubview:label(liveRow?liveRow[@"name"]:@"demo.worker",23,UIColor.whiteColor,UIFontWeightBold)];
 [stack addArrangedSubview:label([NSString stringWithFormat:@"CPU %.1f%%   ·   %@",cpu,liveRow?thermalText:temperature],15,accent,UIFontWeightSemibold)];
 UIProgressView *progress=[UIProgressView new];progress.progress=MIN(1,cpu/100.0);progress.progressTintColor=accent;progress.trackTintColor=[UIColor colorWithWhite:1 alpha:.13];[stack addArrangedSubview:progress];
 NSString *detail=liveRow?[NSString stringWithFormat:@"High usage %.0fs · PID %@",[liveRow[@"duration"] doubleValue],liveRow[@"pid"]]:@"High usage for 12m 34s · simulated readings";
 [stack addArrangedSubview:label(detail,12,[UIColor colorWithWhite:.75 alpha:1],UIFontWeightMedium)];
 if(expanded && liveRow){
 [stack addArrangedSubview:label([NSString stringWithFormat:@"CPU share %.1f%% · uptime %.0fs\nThermal pressure is device-wide. Real CPU limiting and termination are disabled.",[liveRow[@"share"] doubleValue],[liveRow[@"uptime"] doubleValue]],13,[UIColor colorWithWhite:.83 alpha:1],UIFontWeightRegular)];
 if([pref(@"Ignore",@YES) boolValue]) [stack addArrangedSubview:button(@"Ignore this process",UIColor.systemGrayColor,^{PGIgnore(liveRow[@"name"]);closePanel();})];
 } else if(expanded){
 [stack addArrangedSubview:label(@"Battery impact: HIGH (demo)\nActions are simulated; no real process is modified.",13,[UIColor colorWithWhite:.83 alpha:1],UIFontWeightRegular)];
 UIStackView *r=[UIStackView new];r.axis=UILayoutConstraintAxisHorizontal;r.spacing=8;r.distribution=UIStackViewDistributionFillEqually;
 if([pref(@"Limit10",@YES) boolValue]) [r addArrangedSubview:button(@"Limit 10%",UIColor.systemCyanColor,^{simulate(@"TEST: 10% limit selected");})];
 if([pref(@"Limit5",@YES) boolValue]) [r addArrangedSubview:button(@"Limit 5%",UIColor.systemCyanColor,^{simulate(@"TEST: 5% limit selected");})];
 if(r.arrangedSubviews.count) [stack addArrangedSubview:r];
 UIStackView *r2=[UIStackView new];r2.axis=UILayoutConstraintAxisHorizontal;r2.spacing=8;r2.distribution=UIStackViewDistributionFillEqually;
 if([pref(@"Kill",@YES) boolValue]) [r2 addArrangedSubview:button(@"Kill process",UIColor.systemRedColor,^{if([pref(@"ConfirmKill",@YES) boolValue]) {simulate(@"TEST: Tap Confirm Kill to continue");} else {simulate(@"TEST: Kill selected — no process terminated");}})];
 if([pref(@"Ignore",@YES) boolValue]) [r2 addArrangedSubview:button(@"Ignore",UIColor.systemGrayColor,^{
 CFPreferencesSetAppValue(CFSTR("IgnoredDemo"),kCFBooleanTrue,Domain);CFPreferencesAppSynchronize(Domain);
 simulate(@"TEST: demo.worker ignored");
 })];if(r2.arrangedSubviews.count) [stack addArrangedSubview:r2];
 if([status isEqualToString:@"TEST: Tap Confirm Kill to continue"]) [stack addArrangedSubview:button(@"Confirm Kill (test)",UIColor.systemRedColor,^{simulate(@"TEST: confirmed — no process terminated");})];
 }
 if(status.length)[stack addArrangedSubview:label(status,13,UIColor.systemGreenColor,UIFontWeightSemibold)];
 [panel layoutIfNeeded];
}
static BOOL PGShow(NSDictionary *row){
 Class cls=NSClassFromString(@"SBLockScreenManager");
 SEL shared=NSSelectorFromString(@"sharedInstance"), locked=NSSelectorFromString(@"isUILocked");
 id mgr=[cls respondsToSelector:shared]?((id(*)(id,SEL))objc_msgSend)(cls,shared):nil;
 if (![pref(@"LockScreen",@YES) boolValue] && [mgr respondsToSelector:locked] && ((BOOL(*)(id,SEL))objc_msgSend)(mgr,locked)) return NO;
 if(!enabled())return NO;
 closePanel();liveRow=row;grade=pref(@"Grade",@"critical"); expanded=[pref(@"StartExpanded",@NO) boolValue];
 if(![grade isKindOfClass:NSString.class])grade=@"critical";
 if(row){
 NSInteger ts=MIN(3,MAX(0,(NSInteger)NSProcessInfo.processInfo.thermalState));
 thermalText=@[@"NORMAL",@"FAIR",@"SERIOUS",@"CRITICAL"][ts];
 grade=@[@"cool",@"warm",@"hot",@"critical"][ts];
 }
 accent=[@{@"cool":UIColor.systemGreenColor,@"warm":UIColor.systemYellowColor,@"hot":UIColor.systemOrangeColor,@"critical":UIColor.systemRedColor} objectForKey:grade] ?: UIColor.systemRedColor;
 UIWindowScene *scene=nil;
 for(UIScene *s in UIApplication.sharedApplication.connectedScenes){
 if([s isKindOfClass:UIWindowScene.class] && s.activationState==UISceneActivationStateForegroundActive){scene=(UIWindowScene *)s;break;}
 }
 window=scene?[[PGWindow alloc] initWithWindowScene:scene]:[[PGWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
 window.frame=UIScreen.mainScreen.bounds;window.windowLevel=UIWindowLevelAlert+1000;
 UIViewController *vc=[UIViewController new];vc.view.backgroundColor=UIColor.clearColor;window.rootViewController=vc;
 window.backgroundColor=UIColor.clearColor; window.hidden=NO;
 renderPanel(nil);
 panel.alpha=0;panel.transform=CGAffineTransformMakeTranslation(0,-24);
 [UIView animateWithDuration:.32 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{panel.alpha=1;panel.transform=CGAffineTransformIdentity;} completion:nil];
 haptic();
 notify_post("com.nextsolution.processguard.visible");
 NSInteger secs=[pref(@"DismissSeconds",@0) integerValue]; NSUInteger g=++generation;
 if(secs>0) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)secs*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(g==generation && !expanded)closePanel();});
 return YES;
}
#import "PGMonitor.h"
%ctor {
 @autoreleasepool {
 int t=0,c=0,r=0,ping=0;
 notify_register_dispatch("com.nextsolution.processguard.ping",&ping,dispatch_get_main_queue(),^(int token){notify_post("com.nextsolution.processguard.ack");});
 notify_register_dispatch("com.nextsolution.processguard.test",&t,dispatch_get_main_queue(),^(int token){
 notify_post("com.nextsolution.processguard.ack");
 testPending=YES; NSUInteger g=++generation;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(g==generation){testPending=NO;PGShow(nil);}});
 });
 notify_register_dispatch("com.nextsolution.processguard.changed",&c,dispatch_get_main_queue(),^(int token){if(!enabled()){++generation;testPending=NO;closePanel();}});
 notify_register_dispatch("com.nextsolution.processguard.reset",&r,dispatch_get_main_queue(),^(int token){CFPreferencesSetAppValue(CFSTR("IgnoredDemo"),NULL,Domain);CFPreferencesAppSynchronize(Domain);});
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{PGStartMonitor();});
 }
}
