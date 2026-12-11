#import "Shared.h"
#import <QuartzCore/QuartzCore.h>
#import <os/log.h>
static void QFTrace(NSString *event) { os_log(OS_LOG_DEFAULT,"QuickFloat: %{public}@",event); }
@interface QFWindow : UIWindow
@end
@implementation QFWindow
- (BOOL)_isSystemWindow { return YES; }
- (BOOL)_canBecomeKeyWindow { return NO; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)event {
 UIView *v=[super hitTest:p withEvent:event];
 return (v==self || v==self.rootViewController.view)?nil:v;
}
@end
@interface QFController : UIViewController <UIScrollViewDelegate>
@property(nonatomic,strong) QFWindow *overlay;
@property(nonatomic,strong) UIView *handle;
@property(nonatomic,strong) UIVisualEffectView *bubble;
@property(nonatomic,strong) UIView *glyph;
@property(nonatomic,strong) UIView *edgeTarget;
@property(nonatomic,strong) UIView *edgeMarker;
@property(nonatomic) BOOL launchPending;
@property(nonatomic) CGFloat localKeyboardHeight;
@property(nonatomic) CGFloat remoteKeyboardHeight;
@property(nonatomic) uint32_t remoteKeyboardPID;
@property(nonatomic,strong) NSTimer *hideTimer;
@property(nonatomic,strong) UIControl *backdrop;
@property(nonatomic,strong) UIPageControl *pages;
@property(nonatomic,strong) NSMutableDictionary *config;
@property(nonatomic) BOOL tucked;
@property(nonatomic) BOOL locked;
@property(nonatomic) BOOL dragging;
@property(nonatomic) CGPoint normalized;
@property(nonatomic) CGPoint dragStart;
@property(nonatomic) NSInteger side;
@end
@implementation QFController
- (void)feedback {
 if([self.config[@"haptic"] boolValue]) { UIImpactFeedbackGenerator *g=[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight]; [g impactOccurred]; }
}
- (void)loadView {
 UIView *v=[UIView new]; v.backgroundColor=UIColor.clearColor; self.view=v;
 self.handle=[UIView new]; self.handle.backgroundColor=UIColor.clearColor; [v addSubview:self.handle];
 self.bubble=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
 self.bubble.userInteractionEnabled=NO; self.bubble.clipsToBounds=YES; self.bubble.layer.borderWidth=0.8; self.bubble.layer.borderColor=[UIColor colorWithWhite:1 alpha:.35].CGColor; [self.handle addSubview:self.bubble];
 self.glyph=[[UIView alloc] initWithFrame:CGRectMake(0,0,24,24)]; self.glyph.userInteractionEnabled=NO; [self.bubble.contentView addSubview:self.glyph];
 for(NSInteger i=0;i<4;i++){ UIView *tile=[[UIView alloc] initWithFrame:CGRectMake((i%2)*13,(i/2)*13,10,10)]; tile.backgroundColor=UIColor.whiteColor; tile.layer.cornerRadius=3; [self.glyph addSubview:tile]; }
 UITapGestureRecognizer *one=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]; one.numberOfTapsRequired=1;
 UITapGestureRecognizer *two=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]; two.numberOfTapsRequired=2;
 UITapGestureRecognizer *three=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]; three.numberOfTapsRequired=3;
 [one requireGestureRecognizerToFail:two]; [one requireGestureRecognizerToFail:three]; [two requireGestureRecognizerToFail:three];
 for(UIGestureRecognizer *g in @[one,two,three]) [self.handle addGestureRecognizer:g];
 UILongPressGestureRecognizer *hold=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(hold:)]; hold.minimumPressDuration=.45; [self.handle addGestureRecognizer:hold];
 UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]; [self.handle addGestureRecognizer:pan];
 self.edgeTarget=[UIView new]; self.edgeTarget.backgroundColor=[UIColor colorWithWhite:0.5 alpha:0.025]; self.edgeTarget.hidden=YES; self.edgeTarget.isAccessibilityElement=YES; self.edgeTarget.accessibilityLabel=@"Restore QuickFloat"; self.edgeTarget.accessibilityTraits=UIAccessibilityTraitButton; [v addSubview:self.edgeTarget];
 self.edgeMarker=[UIView new]; self.edgeMarker.backgroundColor=[UIColor colorWithWhite:0.94 alpha:0.85]; self.edgeMarker.userInteractionEnabled=NO; self.edgeMarker.layer.cornerRadius=2; [self.edgeTarget addSubview:self.edgeMarker];
 UIPanGestureRecognizer *edgePan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(edgePan:)]; [self.edgeTarget addGestureRecognizer:edgePan];
 UITapGestureRecognizer *edgeTap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(edgeTap:)]; [self.edgeTarget addGestureRecognizer:edgeTap];
 self.handle.isAccessibilityElement=YES; self.handle.accessibilityLabel=@"QuickFloat Folders";
}
- (CGFloat)diameter { return MAX(36,MIN(80,[self.config[@"size"] doubleValue])); }
- (void)layoutHandle {
 CGFloat w=self.view.bounds.size.width,h=self.view.bounds.size.height,d=[self diameter]; if(w<1||h<1)return;
 CGFloat y=MAX(75,MIN(h-85,self.normalized.y*h));
 CGFloat keyboardHeight=MAX(self.localKeyboardHeight,self.remoteKeyboardHeight); if(keyboardHeight>0){ CGFloat half=self.tucked?MAX(64,d+12)/2:d/2; y=MAX(75,MIN(y,h-keyboardHeight-half-12)); }
 CGFloat x=MAX(d/2+5,MIN(w-d/2-5,self.normalized.x*w));
 CGFloat visible=d*MAX(.05,MIN(.06,[self.config[@"edge"] doubleValue]));
 self.handle.hidden=self.tucked || self.backdrop!=nil; self.edgeTarget.hidden=!self.tucked || self.backdrop!=nil;
 if(self.tucked) {
 CGFloat target=36, touchHeight=MAX(64,d+12); self.edgeTarget.frame=CGRectMake(self.side==0?0:w-target,y-touchHeight/2,target,touchHeight);
 CGFloat markerHeight=MAX(26,d*.72); self.edgeMarker.frame=CGRectMake(self.side==0?0:target-visible,(touchHeight-markerHeight)/2,visible,markerHeight);
 } else { self.handle.frame=CGRectMake(x-d/2,y-d/2,d,d); self.bubble.frame=self.handle.bounds; }
 self.glyph.center=CGPointMake(d/2,d/2); self.bubble.layer.cornerRadius=d/2; self.bubble.alpha=MAX(.2,MIN(1,[self.config[@"opacity"] doubleValue]));
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; [self layoutHandle]; self.backdrop.frame=self.view.bounds; }
- (void)cancelAutoHide { [self.hideTimer invalidate]; self.hideTimer=nil; }
- (void)scheduleAutoHide { [self cancelAutoHide]; double seconds=[self.config[@"autoHide"] doubleValue]; if(seconds<3||self.tucked||self.locked||self.dragging||self.backdrop||self.overlay.hidden)return; __weak QFController *weakSelf=self; self.hideTimer=[NSTimer scheduledTimerWithTimeInterval:seconds repeats:NO block:^(NSTimer *timer){ QFController *strongSelf=weakSelf; if(!strongSelf||strongSelf.tucked||strongSelf.locked||strongSelf.dragging||strongSelf.backdrop||strongSelf.overlay.hidden)return; [strongSelf tuckButton]; }]; }
- (void)refresh {
 self.config=QFRead(); QFTrace([NSString stringWithFormat:@"REFRESH enabled=%d locked=%d",[self.config[@"enabled"] boolValue],self.locked]); self.overlay.hidden=self.locked || ![self.config[@"enabled"] boolValue];
 if(self.overlay.hidden) [self closeFolder]; [self layoutHandle]; [self scheduleAutoHide];
}
- (void)animateKeyboardLayout:(NSTimeInterval)duration { [UIView animateWithDuration:MAX(.12,MIN(.5,duration)) delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction|UIViewAnimationOptionCurveEaseInOut animations:^{ [self layoutHandle]; } completion:nil]; }
- (void)localKeyboardChanged:(NSNotification *)note { CGRect frame=[note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue]; CGFloat h=UIScreen.mainScreen.bounds.size.height; CGFloat height=[note.name isEqualToString:UIKeyboardWillHideNotification]?0:MAX(0,MIN(h,h-CGRectGetMinY(frame))); if(!note.userInfo[UIKeyboardFrameEndUserInfoKey])height=0; self.localKeyboardHeight=height; [self animateKeyboardLayout:[note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue]]; QFTrace([NSString stringWithFormat:@"KEYBOARD local height=%.0f",height]); }
- (void)remoteKeyboardState:(uint64_t)state { uint32_t pid=(uint32_t)(state>>32); CGFloat height=(CGFloat)(state&0xFFFFFFFF); if(!height && pid!=self.remoteKeyboardPID)return; if(height>UIScreen.mainScreen.bounds.size.height)return; self.remoteKeyboardPID=height?pid:0; self.remoteKeyboardHeight=height; [self animateKeyboardLayout:.24]; QFTrace([NSString stringWithFormat:@"KEYBOARD remote height=%.0f",height]); }
- (void)setLockedState:(BOOL)locked { self.locked=locked; if(locked){ self.localKeyboardHeight=0; self.remoteKeyboardHeight=0; self.remoteKeyboardPID=0; } [self refresh]; }
- (void)tap:(UITapGestureRecognizer *)g { if(g.state!=UIGestureRecognizerStateRecognized||self.tucked||self.locked)return; QFTrace([NSString stringWithFormat:@"TAP count=%ld",(long)g.numberOfTapsRequired]); [self feedback]; [self openFolder:g.numberOfTapsRequired-1]; }
- (void)hold:(UILongPressGestureRecognizer *)g {
 if(g.state!=UIGestureRecognizerStateBegan || self.tucked)return; [self tuckButton]; [self feedback];
}
- (void)tuckButton { if(self.tucked||self.backdrop||self.locked)return; [self cancelAutoHide];
 NSString *side=self.config[@"side"]; self.side=[side isEqual:@"Left"]?0:[side isEqual:@"Right"]?1:(self.handle.center.x<self.view.bounds.size.width/2?0:1); self.tucked=YES; [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"QFTucked"]; [[NSUserDefaults standardUserDefaults] setInteger:self.side forKey:@"QFSide"]; QFTrace(@"TUCK");
 [UIView animateWithDuration:.24 animations:^{ [self layoutHandle]; }];
}
- (void)savePosition { NSUserDefaults *d=[NSUserDefaults standardUserDefaults]; [d setObject:@[@(self.normalized.x),@(self.normalized.y)] forKey:@"QFPosition"]; [d setBool:self.tucked forKey:@"QFTucked"]; [d setInteger:self.side forKey:@"QFSide"]; }
- (void)restoreEdge { if(!self.tucked || self.locked)return; self.tucked=NO; self.dragging=NO; self.normalized=CGPointMake(self.side==0?.10:.90,self.normalized.y); [self savePosition]; [self layoutHandle]; [self feedback]; [self scheduleAutoHide]; QFTrace(@"EDGE_RESTORED"); }
- (void)edgeTap:(UITapGestureRecognizer *)g { if(g.state==UIGestureRecognizerStateRecognized)[self restoreEdge]; }
- (void)edgePan:(UIPanGestureRecognizer *)g { if(!self.tucked)return; CGPoint d=[g translationInView:self.view]; if(g.state==UIGestureRecognizerStateBegan)QFTrace(@"EDGE_PAN_BEGIN"); if((g.state==UIGestureRecognizerStateChanged||g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled) && (self.side==0?d.x:-d.x)>=8)[self restoreEdge]; }
- (void)resetPosition { [self closeFolder]; self.tucked=NO; self.dragging=NO; self.normalized=CGPointMake(.90,.62); self.side=1; [self savePosition]; [self layoutHandle]; [self scheduleAutoHide]; QFTrace(@"RESET_POSITION"); }
- (void)pan:(UIPanGestureRecognizer *)g {
 CGPoint delta=[g translationInView:self.view]; CGFloat w=self.view.bounds.size.width,h=self.view.bounds.size.height;
 if(g.state==UIGestureRecognizerStateBegan) { [self cancelAutoHide]; self.dragStart=self.normalized; if(!self.tucked&&MAX(self.localKeyboardHeight,self.remoteKeyboardHeight)>0&&h>0)self.dragStart=CGPointMake(self.normalized.x,self.handle.center.y/h); self.dragging=!self.tucked; }
 if(self.tucked)return;
 if(self.dragging && g.state==UIGestureRecognizerStateChanged && w>0&&h>0) { self.normalized=CGPointMake(MAX(0,MIN(1,self.dragStart.x+delta.x/w)),MAX(0,MIN(1,self.dragStart.y+delta.y/h))); [self layoutHandle]; }
 if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled) { self.dragging=NO; [[NSUserDefaults standardUserDefaults] setObject:@[@(self.normalized.x),@(self.normalized.y)] forKey:@"QFPosition"]; [[NSUserDefaults standardUserDefaults] setBool:self.tucked forKey:@"QFTucked"]; [[NSUserDefaults standardUserDefaults] setInteger:self.side forKey:@"QFSide"]; [self scheduleAutoHide]; }
}
- (void)closeFolder { if(self.backdrop)QFTrace(@"DISMISS"); [self.backdrop removeFromSuperview]; self.backdrop=nil; self.pages=nil; [self layoutHandle]; [self scheduleAutoHide]; }
- (void)openFolder:(NSInteger)idx {
 [self closeFolder]; if(idx<0||idx>=3)return;
 NSDictionary *folder=self.config[@"folders"][idx]; if(![folder isKindOfClass:NSDictionary.class])return;
 NSArray *apps=[folder[@"apps"] isKindOfClass:NSArray.class]?folder[@"apps"]:@[];
 [self cancelAutoHide]; self.handle.hidden=YES; self.edgeTarget.hidden=YES;
 UIControl *bg=[[UIControl alloc] initWithFrame:self.view.bounds]; bg.backgroundColor=[UIColor colorWithWhite:0 alpha:.23]; bg.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
 [bg addTarget:self action:@selector(closeFolder) forControlEvents:UIControlEventTouchUpInside]; self.backdrop=bg; [self.view addSubview:bg];
 NSInteger count=MAX(1,(NSInteger)((apps.count+8)/9)); NSInteger rows=MAX(1,MIN(3,(NSInteger)((apps.count+2)/3))); CGFloat width=MIN(324,self.view.bounds.size.width-36),gridHeight=rows*89,height=56+gridHeight+(count>1?28:12); QFTrace([NSString stringWithFormat:@"OPEN folder=%ld count=%lu",(long)idx+1,(unsigned long)apps.count]);
 UIVisualEffectView *panel=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
 panel.frame=CGRectMake(0,0,width,height); panel.center=CGPointMake(CGRectGetMidX(bg.bounds),CGRectGetMidY(bg.bounds)); panel.autoresizingMask=UIViewAutoresizingFlexibleLeftMargin|UIViewAutoresizingFlexibleRightMargin|UIViewAutoresizingFlexibleTopMargin|UIViewAutoresizingFlexibleBottomMargin; panel.layer.cornerRadius=34; panel.clipsToBounds=YES; [bg addSubview:panel];
 UILabel *title=[[UILabel alloc] initWithFrame:CGRectMake(10,12,width-20,34)]; title.text=folder[@"name"]; title.textColor=UIColor.whiteColor; title.font=[UIFont systemFontOfSize:23 weight:UIFontWeightSemibold]; title.textAlignment=NSTextAlignmentCenter; [panel.contentView addSubview:title];
 CGFloat cellW=(width-24)/3;
 UIScrollView *scroll=[[UIScrollView alloc] initWithFrame:CGRectMake(12,52,width-24,gridHeight)]; scroll.pagingEnabled=YES; scroll.delaysContentTouches=NO; scroll.canCancelContentTouches=YES; scroll.showsHorizontalScrollIndicator=NO; scroll.contentSize=CGSizeMake(scroll.bounds.size.width*count,scroll.bounds.size.height); scroll.delegate=self; [panel.contentView addSubview:scroll];
 for(NSUInteger i=0;i<apps.count;i++) {
 NSString *bid=apps[i]; if(![bid isKindOfClass:NSString.class])continue; NSUInteger page=i/9,j=i%9;
 UIButton *b=[UIButton buttonWithType:UIButtonTypeCustom]; b.frame=CGRectMake(page*scroll.bounds.size.width+(j%3)*cellW,(j/3)*89,cellW,85); b.accessibilityIdentifier=bid; b.accessibilityLabel=QFName(bid); [b addTarget:self action:@selector(launch:) forControlEvents:UIControlEventTouchUpInside];
 UIImageView *im=[[UIImageView alloc] initWithImage:QFIcon(bid)]; im.frame=CGRectMake((cellW-52)/2,3,52,52); im.contentMode=UIViewContentModeScaleAspectFit; im.layer.cornerRadius=12; im.clipsToBounds=YES; im.userInteractionEnabled=NO; [b addSubview:im];
 UILabel *l=[[UILabel alloc] initWithFrame:CGRectMake(2,58,cellW-4,20)]; l.text=QFName(bid); l.font=[UIFont systemFontOfSize:12]; l.textAlignment=NSTextAlignmentCenter; l.textColor=UIColor.whiteColor; l.lineBreakMode=NSLineBreakByTruncatingTail; [b addSubview:l]; [scroll addSubview:b];
 }
 if(!apps.count) { UILabel *empty=[[UILabel alloc] initWithFrame:scroll.bounds]; empty.text=@"Choose apps in QuickFloat settings"; empty.font=[UIFont systemFontOfSize:14]; empty.textColor=UIColor.whiteColor; empty.textAlignment=NSTextAlignmentCenter; [scroll addSubview:empty]; }
 self.pages=[[UIPageControl alloc] initWithFrame:CGRectMake(0,52+gridHeight,width,24)]; self.pages.numberOfPages=count; self.pages.hidesForSinglePage=YES; self.pages.userInteractionEnabled=NO; [panel.contentView addSubview:self.pages];
 panel.transform=CGAffineTransformMakeScale(.88,.88); panel.alpha=0; [UIView animateWithDuration:.23 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{panel.transform=CGAffineTransformIdentity;panel.alpha=1;} completion:nil];
}
- (void)scrollViewDidScroll:(UIScrollView *)s { if(s.bounds.size.width>0)self.pages.currentPage=(NSInteger)round(s.contentOffset.x/s.bounds.size.width); }
- (void)launch:(UIButton *)sender {
 NSString *bid=[sender.accessibilityIdentifier copy]; if(!bid.length || self.launchPending || self.locked)return; self.launchPending=YES; CFTimeInterval started=CACurrentMediaTime(); QFTrace(@"LAUNCH requested"); [self closeFolder]; [self feedback];
 // LaunchServices may synchronously wait for a remote service. Never wait on the SpringBoard UI thread.
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{ @autoreleasepool {
 BOOL ok=NO; @try { ok=QFOpen(bid); } @catch(NSException *exception) { QFTrace(@"LAUNCH workspace exception"); }
 QFTrace([NSString stringWithFormat:@"LAUNCH workspace finished success=%d elapsed_ms=%.0f",ok,(CACurrentMediaTime()-started)*1000]);
 dispatch_async(dispatch_get_main_queue(),^{ self.launchPending=NO; if(!ok && !self.locked) { QFTrace(@"LAUNCH native fallback"); id app=UIApplication.sharedApplication; SEL sel=NSSelectorFromString(@"_launchApplicationWithIdentifier:suspended:"); if([app respondsToSelector:sel]) ((void(*)(id,SEL,id,BOOL))objc_msgSend)(app,sel,bid,NO); } });
 } });
}
@end
static QFController *QFC;
static void QFStart(void) {
 if(QFC)return;
 QFC=[QFController new]; QFC.config=QFRead(); QFC.normalized=CGPointMake(.90,.62);
 NSArray *pos=[[NSUserDefaults standardUserDefaults] arrayForKey:@"QFPosition"]; if(pos.count==2)QFC.normalized=CGPointMake([pos[0] doubleValue],[pos[1] doubleValue]);
 QFC.tucked=[[NSUserDefaults standardUserDefaults] boolForKey:@"QFTucked"]; QFC.side=[[NSUserDefaults standardUserDefaults] integerForKey:@"QFSide"];
 if(![[NSUserDefaults standardUserDefaults] boolForKey:@"QFEdgeMigration102"]) { QFC.tucked=NO; [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"QFTucked"]; [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"QFEdgeMigration102"]; }
 QFWindow *window=nil; for(UIScene *scene in UIApplication.sharedApplication.connectedScenes) { if([scene isKindOfClass:UIWindowScene.class] && scene.activationState==UISceneActivationStateForegroundActive) { window=[[QFWindow alloc] initWithWindowScene:(UIWindowScene *)scene]; break; } }
 if(!window)window=[[QFWindow alloc] initWithFrame:UIScreen.mainScreen.bounds]; window.frame=UIScreen.mainScreen.bounds; window.windowLevel=UIWindowLevelStatusBar+20; window.backgroundColor=UIColor.clearColor; window.rootViewController=QFC; QFC.overlay=window;
 int token=0; notify_register_dispatch(QFNotify,&token,dispatch_get_main_queue(),^(int t){[QFC refresh];});
 NSNotificationCenter *nc=NSNotificationCenter.defaultCenter; for(NSString *name in @[UIKeyboardWillShowNotification,UIKeyboardWillChangeFrameNotification,UIKeyboardWillHideNotification]) [nc addObserver:QFC selector:@selector(localKeyboardChanged:) name:name object:nil];
 int keyboardToken=0; notify_register_dispatch("com.nextsolution.quickfloatfolders.keyboard-geometry",&keyboardToken,dispatch_get_main_queue(),^(int n){uint64_t state=0; if(notify_get_state(n,&state)==NOTIFY_STATUS_OK && !QFC.locked)[QFC remoteKeyboardState:state];});
 int resetToken=0; notify_register_dispatch("com.nextsolution.quickfloatfolders.reset-position",&resetToken,dispatch_get_main_queue(),^(int n){[QFC resetPosition];});
 int lockToken=0; notify_register_dispatch("com.apple.springboard.lockstate",&lockToken,dispatch_get_main_queue(),^(int t){uint64_t state=0; if(notify_get_state(t,&state)==NOTIFY_STATUS_OK)[QFC setLockedState:state!=0];});
 uint64_t state=0; if(notify_get_state(lockToken,&state)==NOTIFY_STATUS_OK) QFC.locked=state!=0;
 [QFC refresh]; QFTrace(@"START overlay initialized");
}
%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application { %orig; dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1*NSEC_PER_SEC)),dispatch_get_main_queue(),^{QFStart();}); }
%end
