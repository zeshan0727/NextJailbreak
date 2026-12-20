#import "Shared.h"
#import "License.h"
#import <QuartzCore/QuartzCore.h>
#import <os/log.h>
#import <MediaPlayer/MediaPlayer.h>
#import <AVFoundation/AVFoundation.h>
#import <dlfcn.h>
static void QFTrace(NSString *event) { os_log(OS_LOG_DEFAULT,"QuickFloat: %{public}@",event); }
// CC-inspired vertical fill control. Volume uses the system MPVolumeView backend.
@interface QFVerticalBar : UIControl
@property(nonatomic) CGFloat value;
@property(nonatomic,strong) UIView *fill;
@property(nonatomic,strong) UIImageView *symbol;
@property(nonatomic,strong) UILabel *percent;
@end
@implementation QFVerticalBar
- (instancetype)initWithFrame:(CGRect)frame {
 if((self=[super initWithFrame:frame])){self.backgroundColor=[UIColor colorWithWhite:1 alpha:.12];self.layer.cornerRadius=22;self.clipsToBounds=YES;
 _fill=[UIView new];_fill.backgroundColor=UIColor.whiteColor;_fill.userInteractionEnabled=NO;[self addSubview:_fill];
 _symbol=[UIImageView new];_symbol.contentMode=UIViewContentModeScaleAspectFit;_symbol.userInteractionEnabled=NO;[self addSubview:_symbol];
 _percent=[UILabel new];_percent.font=[UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightSemibold];_percent.textAlignment=NSTextAlignmentCenter;_percent.userInteractionEnabled=NO;[self addSubview:_percent];
 self.isAccessibilityElement=YES;self.accessibilityTraits=UIAccessibilityTraitAdjustable;}
 return self;
}
- (void)setValue:(CGFloat)value {_value=MAX(0,MIN(1,value));[self setNeedsLayout];self.accessibilityValue=[NSString stringWithFormat:@"%.0f percent",_value*100];}
- (void)layoutSubviews {[super layoutSubviews];CGFloat w=self.bounds.size.width,h=self.bounds.size.height;self.fill.frame=CGRectMake(0,h*(1-self.value),w,h*self.value);self.symbol.frame=CGRectMake((w-26)/2,h-40,26,26);self.symbol.tintColor=self.value>.26?[UIColor colorWithWhite:.12 alpha:1]:UIColor.whiteColor;self.percent.frame=CGRectMake(0,10,w,16);self.percent.text=[NSString stringWithFormat:@"%.0f%%",self.value*100];self.percent.textColor=self.value>.9?UIColor.darkGrayColor:UIColor.whiteColor;}
- (void)updateTouch:(UITouch *)touch {self.value=1-[touch locationInView:self].y/MAX(1,self.bounds.size.height);[self sendActionsForControlEvents:UIControlEventValueChanged];}
- (BOOL)beginTracking:(UITouch *)touch withEvent:(UIEvent *)event {[self updateTouch:touch];return YES;}
- (BOOL)continueTracking:(UITouch *)touch withEvent:(UIEvent *)event {[self updateTouch:touch];return YES;}
- (void)accessibilityIncrement {self.value+=.05;[self sendActionsForControlEvents:UIControlEventValueChanged];}
- (void)accessibilityDecrement {self.value-=.05;[self sendActionsForControlEvents:UIControlEventValueChanged];}
@end
@interface QFWidgetScroll : UIScrollView
@end
@implementation QFWidgetScroll
- (BOOL)touchesShouldCancelInContentView:(UIView *)view {
 for(UIView *v=view;v&&v!=self;v=v.superview)if([v isKindOfClass:QFVerticalBar.class])return NO;
 return YES;
}
@end
// Sidebar style F: frosted capsule with a three-dot grip. Purely visual; touches go to the parent edge control.
@interface QFEdgeHandle : UIView
@property(nonatomic,strong) UIVisualEffectView *blur;
@property(nonatomic,strong) UIView *tint;
@property(nonatomic,copy) NSArray<UIView *> *dots;
- (void)setAccent:(UIColor *)accent;
@end
@implementation QFEdgeHandle
- (instancetype)initWithFrame:(CGRect)frame {
 if((self=[super initWithFrame:frame])){
 self.userInteractionEnabled=NO;self.clipsToBounds=YES;self.backgroundColor=UIColor.clearColor;
 _blur=[[UIVisualEffectView alloc]initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];_blur.userInteractionEnabled=NO;[self addSubview:_blur];
 _tint=[UIView new];_tint.userInteractionEnabled=NO;[self addSubview:_tint];
 NSMutableArray<UIView *> *dots=[NSMutableArray new];
 for(NSInteger i=0;i<3;i++){UIView *dot=[UIView new];dot.userInteractionEnabled=NO;dot.backgroundColor=UIColor.whiteColor;[self addSubview:dot];[dots addObject:dot];}
 _dots=dots;self.layer.borderWidth=.6;[self setAccent:nil];
 }
 return self;
}
- (void)setAccent:(UIColor *)accent {
 self.tint.backgroundColor=accent?[accent colorWithAlphaComponent:.72]:[UIColor colorWithWhite:1 alpha:.10];
 self.layer.borderColor=(accent?[accent colorWithAlphaComponent:.95]:[UIColor colorWithWhite:1 alpha:.30]).CGColor;
}
- (void)layoutSubviews {
 [super layoutSubviews];CGRect b=self.bounds;self.blur.frame=b;self.tint.frame=b;self.layer.cornerRadius=b.size.width/2;
 CGFloat s=MAX(3.5,MIN(4.5,b.size.width*.34)),gap=5,total=s*3+gap*2,x=(b.size.width-s)/2,y=(b.size.height-total)/2;
 for(NSUInteger i=0;i<self.dots.count;i++){UIView *dot=self.dots[i];dot.frame=CGRectMake(x,y+i*(s+gap),s,s);dot.layer.cornerRadius=s/2;}
}
@end
@interface QFWindow : UIWindow
@property(nonatomic) BOOL searchKeyAllowed;
@property(nonatomic,copy) NSArray<UIView *> *sidebarHitViews;
@end
@implementation QFWindow
- (BOOL)_isSystemWindow { return YES; }
- (BOOL)_canBecomeKeyWindow { return self.searchKeyAllowed; }
- (BOOL)canBecomeKeyWindow { return self.searchKeyAllowed; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)event {
 BOOL collapsed=NO;
 for(UIView *edge in self.sidebarHitViews) {
 if(edge.hidden||!edge.userInteractionEnabled||self.hidden)continue;
 collapsed=YES;
 if(CGRectContainsPoint(edge.bounds,[edge convertPoint:p fromView:self]))return edge;
 }
 // Do not claim any nearby touches when either narrow sidebar is visible.
 if(collapsed)return nil;
 UIView *v=[super hitTest:p withEvent:event];
 return (v==self || v==self.rootViewController.view)?nil:v;
}
@end
@interface QFController : UIViewController <UIScrollViewDelegate,UITextFieldDelegate,UIGestureRecognizerDelegate>
@property(nonatomic,strong) QFWindow *overlay;
@property(nonatomic,strong) UIView *handle;
@property(nonatomic,strong) UIVisualEffectView *bubble;
@property(nonatomic,strong) UIView *glyph;
@property(nonatomic,strong) UIControl *edgeTarget;
@property(nonatomic,strong) UIImpactFeedbackGenerator *edgeFeedback;
@property(nonatomic,strong) UIView *edgeMarker;
@property(nonatomic,copy) NSArray<UIControl *> *edgeTargets;
@property(nonatomic,copy) NSArray<UIView *> *edgeMarkers;
@property(nonatomic) CGFloat leftEdgeY;
@property(nonatomic) CGFloat rightEdgeY;
@property(nonatomic) NSInteger repositionSide;
@property(nonatomic) CGFloat repositionOffset;
@property(nonatomic) BOOL launchPending;
@property(nonatomic) CGFloat localKeyboardHeight;
@property(nonatomic) CGFloat remoteKeyboardHeight;
@property(nonatomic) uint32_t remoteKeyboardPID;
@property(nonatomic,strong) NSTimer *hideTimer;
@property(nonatomic,strong) UIControl *backdrop;
@property(nonatomic,strong) UIPageControl *pages;
@property(nonatomic,strong) UIVisualEffectView *widget;
@property(nonatomic,strong) UIScrollView *widgetGrid;
@property(nonatomic,strong) UITextField *widgetSearch;
@property(nonatomic,strong) UISegmentedControl *widgetTabs;
@property(nonatomic,strong) UILabel *widgetTitle;
@property(nonatomic,strong) UIButton *widgetSettings;
@property(nonatomic,strong) UIButton *widgetPin;
@property(nonatomic,strong) UIButton *widgetClose;
@property(nonatomic,strong) UIView *widgetGrip;
@property(nonatomic,strong) UIView *gripLine;
@property(nonatomic,strong) UIView *widgetResize;
@property(nonatomic,strong) UIImageView *resizeGlyph;
@property(nonatomic) CGRect desiredWidgetFrame;
@property(nonatomic) CGRect widgetGestureStart;
@property(nonatomic) BOOL widgetDismissing;
@property(nonatomic) BOOL widgetOpening;
@property(nonatomic) BOOL widgetHasPosition;
@property(nonatomic) CGFloat manualWidgetHeight;
@property(nonatomic,strong) UIView *widgetDragHeader;
@property(nonatomic,weak) UIPanGestureRecognizer *pagePan;
@property(nonatomic) BOOL pageSwitching;
@property(nonatomic) BOOL pageDeferLayout;
@property(nonatomic) CGFloat pageBaseY;
@property(nonatomic,strong) MPVolumeView *volumeBackend;
@property(nonatomic,weak) UISlider *systemVolumeSlider;
@property(nonatomic,strong) QFVerticalBar *volumeBar;
@property(nonatomic,weak) UIWindow *previousKey;
@property(nonatomic) NSInteger activeTab;
@property(nonatomic) BOOL pinned;
@property(nonatomic,strong) NSArray *controlCatalog;
@property(nonatomic,strong) UIImageView *customGlyph;
@property(nonatomic,strong) NSMutableDictionary *config;
@property(nonatomic) BOOL tucked;
@property(nonatomic) BOOL locked;
@property(nonatomic) BOOL licensed;
@property(nonatomic) BOOL licenseChecking;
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
 self.customGlyph=[[UIImageView alloc] initWithFrame:CGRectMake(0,0,24,24)]; self.customGlyph.contentMode=UIViewContentModeScaleAspectFit; self.customGlyph.tintColor=UIColor.whiteColor; self.customGlyph.userInteractionEnabled=NO; [self.bubble.contentView addSubview:self.customGlyph];
 for(NSInteger i=0;i<4;i++){ UIView *tile=[[UIView alloc] initWithFrame:CGRectMake((i%2)*13,(i/2)*13,10,10)]; tile.backgroundColor=UIColor.whiteColor; tile.layer.cornerRadius=3; [self.glyph addSubview:tile]; }
 UITapGestureRecognizer *one=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]; one.numberOfTapsRequired=1;
 UITapGestureRecognizer *two=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]; two.numberOfTapsRequired=2;
 UITapGestureRecognizer *three=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]; three.numberOfTapsRequired=3;
 [one requireGestureRecognizerToFail:two]; [one requireGestureRecognizerToFail:three]; [two requireGestureRecognizerToFail:three];
 for(UIGestureRecognizer *g in @[one,two,three]) [self.handle addGestureRecognizer:g];
 UILongPressGestureRecognizer *hold=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(hold:)]; hold.minimumPressDuration=.45; [self.handle addGestureRecognizer:hold];
 UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]; [self.handle addGestureRecognizer:pan];
 self.edgeFeedback=[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
 NSMutableArray<UIControl *> *targets=[NSMutableArray new];NSMutableArray<UIView *> *markers=[NSMutableArray new];
 for(NSInteger side=0;side<2;side++){
 UIControl *edge=[UIControl new];edge.tag=side;edge.backgroundColor=UIColor.clearColor;edge.userInteractionEnabled=YES;edge.hidden=YES;edge.isAccessibilityElement=YES;edge.accessibilityLabel=side==0?@"Left QuickFloat shortcut":@"Right QuickFloat shortcut";edge.accessibilityHint=@"Tap or swipe inward to open. Hold and drag vertically to reposition.";edge.accessibilityTraits=UIAccessibilityTraitButton;[v addSubview:edge];
 QFEdgeHandle *marker=[QFEdgeHandle new];[edge addSubview:marker];[targets addObject:edge];[markers addObject:marker];
 [edge addTarget:self action:@selector(prepareEdgeFeedback) forControlEvents:UIControlEventTouchDown];
 [edge addTarget:self action:@selector(edgeTapped:) forControlEvents:UIControlEventTouchUpInside];
 UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(edgePan:)];pan.maximumNumberOfTouches=1;pan.cancelsTouchesInView=YES;pan.delaysTouchesBegan=NO;pan.delegate=self;[edge addGestureRecognizer:pan];
 UILongPressGestureRecognizer *hold=[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(repositionEdge:)];hold.minimumPressDuration=.36;hold.allowableMovement=9;hold.numberOfTouchesRequired=1;hold.cancelsTouchesInView=YES;hold.delegate=self;[edge addGestureRecognizer:hold];
 }
 self.edgeTargets=targets;self.edgeMarkers=markers;self.edgeTarget=targets[1];self.edgeMarker=markers[1];
 self.handle.isAccessibilityElement=YES; self.handle.accessibilityLabel=@"QuickFloat Folders";
}
- (CGFloat)diameter { return MAX(36,MIN(80,[self.config[@"size"] doubleValue])); }
- (CGFloat)edgeMarkerHeight { return MAX(40,[self diameter]*.82); }
- (void)layoutHandle {
 CGFloat w=self.view.bounds.size.width,h=self.view.bounds.size.height,d=[self diameter]; if(w<1||h<1)return;
 CGFloat keyboardHeight=MAX(self.localKeyboardHeight,self.remoteKeyboardHeight);
 // Style F capsule: ~12 pt wide at defaults, sitting 4 pt from the screen edge so the touch strip stays at the very edge.
 CGFloat visible=MAX(11,MIN(15,d*MAX(.05,MIN(.12,[self.config[@"edge"] doubleValue]))+9));
 CGFloat tolerance=2,inset=4,markerHeight=[self edgeMarkerHeight],half=markerHeight/2;
 CGFloat minY=MAX(75,half+self.view.safeAreaInsets.top+4),maxY=MIN(h-85,h-MAX(self.view.safeAreaInsets.bottom,keyboardHeight)-half-12);
 if(maxY<minY)maxY=minY;
 self.tucked=YES;self.handle.hidden=YES;
 NSString *mode=self.config[@"sidebarMode"]?:@"Both";
 for(NSInteger side=0;side<2;side++){
 UIControl *edge=self.edgeTargets[side];UIView *marker=self.edgeMarkers[side];CGFloat saved=side==0?self.leftEdgeY:self.rightEdgeY;
 if(!isfinite(saved)||saved<=0||saved>=1)saved=.62;
 CGFloat y=MAX(minY,MIN(maxY,saved*h));CGFloat x=side==0?inset:w-inset-visible;
 edge.frame=CGRectMake(x-tolerance,y-half-tolerance,visible+2*tolerance,markerHeight+2*tolerance);
 edge.hidden=self.backdrop!=nil||(side==0&&[mode isEqual:@"Right"])||(side==1&&[mode isEqual:@"Left"]);
 marker.frame=CGRectMake(tolerance,tolerance,visible,markerHeight);
 marker.alpha=MAX(.2,MIN(1,[self.config[@"opacity"] doubleValue]));
 if([marker isKindOfClass:QFEdgeHandle.class])[(QFEdgeHandle *)marker setAccent:self.repositionSide==side?QFAccent(self.config):nil];
 }
 self.overlay.sidebarHitViews=self.edgeTargets;
 NSInteger active=MAX(0,MIN(1,self.side));self.edgeTarget=self.edgeTargets[active];self.edgeMarker=self.edgeMarkers[active];
 UIColor *accent=QFAccent(self.config); self.bubble.contentView.backgroundColor=[accent colorWithAlphaComponent:.50]; self.bubble.layer.borderColor=[accent colorWithAlphaComponent:.95].CGColor; self.bubble.layer.borderWidth=1.3;
 NSString *shape=self.config[@"shape"]; self.bubble.layer.cornerRadius=[shape isEqual:@"Square"]?10:[shape isEqual:@"Squircle"]?d*.27:d/2;
 NSString *glyph=self.config[@"glyph"]; NSDictionary *symbols=@{@"Folder":@"folder.fill",@"Star":@"star.fill",@"Bolt":@"bolt.fill",@"Heart":@"heart.fill",@"More":@"ellipsis"}; self.customGlyph.image=[UIImage systemImageNamed:symbols[glyph]?:@"square.grid.2x2.fill"]; self.customGlyph.center=CGPointMake(d/2,d/2); self.glyph.hidden=![glyph isEqual:@"Grid"]; self.customGlyph.hidden=!self.glyph.hidden; self.glyph.center=CGPointMake(d/2,d/2); self.bubble.alpha=MAX(.2,MIN(1,[self.config[@"opacity"] doubleValue]));
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; [self layoutHandle]; self.backdrop.frame=self.view.bounds; [self widgetLayout]; }
- (void)cancelAutoHide { [self.hideTimer invalidate]; self.hideTimer=nil; }
- (void)scheduleAutoHide { [self cancelAutoHide]; double seconds=[self.config[@"autoHide"] doubleValue]; if(seconds<3||self.tucked||self.locked||self.dragging||self.backdrop||self.overlay.hidden)return; __weak QFController *weakSelf=self; self.hideTimer=[NSTimer scheduledTimerWithTimeInterval:seconds repeats:NO block:^(NSTimer *timer){ QFController *strongSelf=weakSelf; if(!strongSelf||strongSelf.tucked||strongSelf.locked||strongSelf.dragging||strongSelf.backdrop||strongSelf.overlay.hidden)return; [strongSelf tuckButton]; }]; }
- (void)refresh {
 self.config=QFRead(); NSString *edge=self.config[@"sidebarMode"];if(!self.backdrop){if([edge isEqual:@"Left"])self.side=0;else if([edge isEqual:@"Right"])self.side=1;} QFTrace([NSString stringWithFormat:@"REFRESH enabled=%d locked=%d licensed=%d",[self.config[@"enabled"] boolValue],self.locked,self.licensed]); self.overlay.hidden=self.locked || !self.licensed || ![self.config[@"enabled"] boolValue];
 if(self.overlay.hidden) [self clearWidget]; [self layoutHandle]; [self scheduleAutoHide];
}
- (void)animateKeyboardLayout:(NSTimeInterval)duration { [UIView animateWithDuration:MAX(.12,MIN(.5,duration)) delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction|UIViewAnimationOptionCurveEaseInOut animations:^{ [self layoutHandle]; [self widgetLayout]; } completion:nil]; }
- (void)localKeyboardChanged:(NSNotification *)note { CGRect frame=[note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue]; CGFloat h=UIScreen.mainScreen.bounds.size.height; CGFloat height=[note.name isEqualToString:UIKeyboardWillHideNotification]?0:MAX(0,MIN(h,h-CGRectGetMinY(frame))); if(!note.userInfo[UIKeyboardFrameEndUserInfoKey])height=0; self.localKeyboardHeight=height; [self animateKeyboardLayout:[note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue]]; QFTrace([NSString stringWithFormat:@"KEYBOARD local height=%.0f",height]); }
- (void)remoteKeyboardState:(uint64_t)state { uint32_t pid=(uint32_t)(state>>32); CGFloat height=(CGFloat)(state&0xFFFFFFFF); if(!height && pid!=self.remoteKeyboardPID)return; if(height>UIScreen.mainScreen.bounds.size.height)return; self.remoteKeyboardPID=height?pid:0; self.remoteKeyboardHeight=height; [self animateKeyboardLayout:.24]; QFTrace([NSString stringWithFormat:@"KEYBOARD remote height=%.0f",height]); }
// License: the overlay stays hidden until this device's token is in licenses/quickfloat.json.
- (void)checkLicense {
 if(self.licenseChecking)return; self.licenseChecking=YES; QFTrace(@"LICENSE check");
 QFLCheck(^(BOOL active,NSError *error){ self.licenseChecking=NO; self.licensed=active; QFTrace([NSString stringWithFormat:@"LICENSE active=%d error=%@",active,error.localizedDescription?:@"none"]); [self refresh]; });
}
- (void)licenseChanged { BOOL active=QFLStoredActive(); if(active==self.licensed)return; self.licensed=active; [self refresh]; }
- (void)setLockedState:(BOOL)locked { self.locked=locked; if(locked){ self.localKeyboardHeight=0; self.remoteKeyboardHeight=0; self.remoteKeyboardPID=0; } [self refresh]; if(!locked&&NSDate.date.timeIntervalSince1970-QFLLastCheck()>6*3600)[self checkLicense]; }
- (void)tap:(UITapGestureRecognizer *)g { if(g.state!=UIGestureRecognizerStateRecognized||self.tucked||self.locked)return; QFTrace([NSString stringWithFormat:@"TAP count=%ld",(long)g.numberOfTapsRequired]); [self feedback]; [self openFolder:g.numberOfTapsRequired-1]; }
- (void)hold:(UILongPressGestureRecognizer *)g {
 if(g.state!=UIGestureRecognizerStateBegan || self.tucked)return; [self tuckButton]; [self feedback];
}
- (void)tuckButton { if(self.tucked||self.backdrop||self.locked)return; [self cancelAutoHide];
 NSString *side=self.config[@"side"]; self.side=[side isEqual:@"Left"]?0:[side isEqual:@"Right"]?1:(self.handle.center.x<self.view.bounds.size.width/2?0:1); self.tucked=YES; [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"QFTucked"]; [[NSUserDefaults standardUserDefaults] setInteger:self.side forKey:@"QFSide"]; QFTrace(@"TUCK");
 [UIView animateWithDuration:.24 animations:^{ [self layoutHandle]; }];
}
- (void)savePosition { NSUserDefaults *d=[NSUserDefaults standardUserDefaults]; [d setObject:@[@(self.normalized.x),@(self.normalized.y)] forKey:@"QFPosition"]; [d setBool:self.tucked forKey:@"QFTucked"]; [d setInteger:self.side forKey:@"QFSide"]; }
- (void)prepareEdgeFeedback { if([self.config[@"haptic"] boolValue])[self.edgeFeedback prepare]; QFTrace(@"EDGE_TOUCH_DOWN"); }
- (void)activateEdge:(NSInteger)side {
 if(self.backdrop||self.locked||self.overlay.hidden||self.repositionSide>=0||side<0||side>1)return;
 UIControl *edge=self.edgeTargets[side];if(edge.hidden)return;
 self.side=side;self.edgeTarget=edge;self.edgeMarker=self.edgeMarkers[side];
 [[NSUserDefaults standardUserDefaults] setInteger:side forKey:@"QFSide"];
 if([self.config[@"haptic"] boolValue])[self.edgeFeedback impactOccurredWithIntensity:1.0];
 QFTrace([NSString stringWithFormat:@"EDGE_ACTIVATE side=%ld",(long)side]);NSInteger idx=[[NSUserDefaults standardUserDefaults] integerForKey:@"QFLastTab112"];[self openFolder:MAX(0,MIN(3,idx))];
}
- (void)edgeTapped:(UIControl *)sender { [self activateEdge:sender.tag]; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
 if(g!=self.pagePan)return YES;
 if(self.pageSwitching)return NO;
 // Brightness and volume bars keep their own vertical tracking; never start a page swipe on them.
 for(UIView *v=touch.view;v&&v!=self.widgetGrid;v=v.superview)if([v isKindOfClass:QFVerticalBar.class])return NO;
 return YES;
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
 if(g==self.pagePan){
 if(!self.widget||!self.widgetGrid||self.widgetDismissing||self.widgetOpening||self.pageSwitching||self.locked)return NO;
 UIView *host=self.widgetGrid.superview;CGPoint v=[self.pagePan velocityInView:host],t=[self.pagePan translationInView:host];
 return (fabs(v.x)+fabs(v.y)>1)?fabs(v.x)>fabs(v.y)*1.15:fabs(t.x)>fabs(t.y)*1.15;
 }
 if(self.backdrop||self.locked||self.overlay.hidden)return NO;
 if([g isKindOfClass:UIPanGestureRecognizer.class]&&[g.view isKindOfClass:UIControl.class]&&[self.edgeTargets containsObject:(UIControl *)g.view]){
 CGPoint v=[(UIPanGestureRecognizer *)g velocityInView:self.view];CGFloat inward=g.view.tag==0?v.x:-v.x;
 return self.repositionSide<0&&inward>0&&inward>=fabs(v.y)*.9;
 }
 return YES;
}
- (void)edgePan:(UIPanGestureRecognizer *)g {
 if(self.backdrop||self.locked||self.overlay.hidden||self.repositionSide>=0)return;
 NSInteger side=g.view.tag;CGPoint d=[g translationInView:self.view],v=[g velocityInView:self.view];
 CGFloat inward=side==0?d.x:-d.x,speed=side==0?v.x:-v.x;
 if(g.state==UIGestureRecognizerStateBegan)[self prepareEdgeFeedback];
 if(g.state==UIGestureRecognizerStateBegan||g.state==UIGestureRecognizerStateChanged||g.state==UIGestureRecognizerStateEnded){
 if((inward>=6&&inward>=fabs(d.y)*.75)||(inward>=2&&speed>120&&speed>fabs(v.y)))[self activateEdge:side];}
}
- (void)saveEdgePositions {
 [[NSUserDefaults standardUserDefaults] setObject:@[@(self.leftEdgeY),@(self.rightEdgeY)] forKey:@"QFDualEdgeY116"];
}
- (void)repositionEdge:(UILongPressGestureRecognizer *)g {
 NSInteger side=g.view.tag;if(side<0||side>1)return;
 if(g.state==UIGestureRecognizerStateBegan){
 if(self.backdrop||self.locked||self.overlay.hidden)return;
 self.repositionSide=side;self.repositionOffset=CGRectGetMidY(g.view.frame)-[g locationInView:self.view].y;
 if([self.config[@"haptic"] boolValue])[self.edgeFeedback impactOccurredWithIntensity:.8];
 [self layoutHandle];QFTrace(@"EDGE reposition begin");
 } else if(g.state==UIGestureRecognizerStateChanged&&self.repositionSide==side){
 CGFloat h=self.view.bounds.size.height;if(h<1)return;CGFloat y=[g locationInView:self.view].y+self.repositionOffset;
 CGFloat half=[self edgeMarkerHeight]/2;
 CGFloat low=MAX(75,half+self.view.safeAreaInsets.top+4),high=MIN(h-85,h-MAX(self.view.safeAreaInsets.bottom,MAX(self.localKeyboardHeight,self.remoteKeyboardHeight))-half-12);
 CGFloat normalized=MAX(low,MIN(MAX(low,high),y))/h;
 if(side==0)self.leftEdgeY=normalized;else self.rightEdgeY=normalized;[self layoutHandle];
 } else if((g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled||g.state==UIGestureRecognizerStateFailed)&&self.repositionSide==side){
 self.repositionSide=-1;[self saveEdgePositions];[self layoutHandle];[self feedback];QFTrace(@"EDGE reposition saved");
 }
}
- (void)resetPosition { [self clearWidget]; self.widgetHasPosition=NO; self.manualWidgetHeight=0; self.desiredWidgetFrame=CGRectZero; [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"QFWidgetFrame110"]; self.tucked=YES; self.dragging=NO; self.normalized=CGPointMake(.90,.62); self.side=1; self.leftEdgeY=.62;self.rightEdgeY=.62;self.repositionSide=-1;[self saveEdgePositions];[self savePosition]; [self layoutHandle]; [self scheduleAutoHide]; QFTrace(@"RESET_POSITION"); }
- (void)pan:(UIPanGestureRecognizer *)g {
 CGPoint delta=[g translationInView:self.view]; CGFloat w=self.view.bounds.size.width,h=self.view.bounds.size.height;
 if(g.state==UIGestureRecognizerStateBegan) { [self cancelAutoHide]; self.dragStart=self.normalized; if(!self.tucked&&MAX(self.localKeyboardHeight,self.remoteKeyboardHeight)>0&&h>0)self.dragStart=CGPointMake(self.normalized.x,self.handle.center.y/h); self.dragging=!self.tucked; }
 if(self.tucked)return;
 if(self.dragging && g.state==UIGestureRecognizerStateChanged && w>0&&h>0) { self.normalized=CGPointMake(MAX(0,MIN(1,self.dragStart.x+delta.x/w)),MAX(0,MIN(1,self.dragStart.y+delta.y/h))); [self layoutHandle]; }
 if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled) { self.dragging=NO; [[NSUserDefaults standardUserDefaults] setObject:@[@(self.normalized.x),@(self.normalized.y)] forKey:@"QFPosition"]; [[NSUserDefaults standardUserDefaults] setBool:self.tucked forKey:@"QFTucked"]; [[NSUserDefaults standardUserDefaults] setInteger:self.side forKey:@"QFSide"]; [self scheduleAutoHide]; }
}

- (void)finishSearch {
 if(!self.overlay.searchKeyAllowed)return;
 [self.widgetSearch resignFirstResponder]; self.overlay.searchKeyAllowed=NO;
 [self.overlay resignKeyWindow]; if(self.previousKey && !self.previousKey.hidden)[self.previousKey makeKeyWindow]; self.previousKey=nil;
}
- (void)clearWidget { if(self.backdrop)QFTrace(@"DISMISS"); [self finishSearch]; [self.backdrop removeFromSuperview]; self.backdrop=nil; self.widget=nil; self.widgetGrid=nil; self.widgetSearch=nil; self.widgetTabs=nil; self.widgetTitle=nil; self.widgetSettings=nil; self.widgetPin=nil; self.widgetClose=nil; self.widgetGrip=nil; self.gripLine=nil; self.widgetResize=nil; self.resizeGlyph=nil; self.widgetDismissing=NO; self.widgetOpening=NO; self.widgetDragHeader=nil;self.pagePan=nil;self.pageSwitching=NO;self.pageDeferLayout=NO;self.volumeBackend=nil;self.systemVolumeSlider=nil;self.volumeBar=nil; self.pages=nil; self.pinned=NO; self.tucked=YES; [self layoutHandle]; }
- (CGRect)edgeAnimationFrame { CGRect marker=[self.edgeMarker convertRect:self.edgeMarker.bounds toView:self.view];return marker; }
- (void)closeFolder { if(!self.widget){[self clearWidget];return;} if(self.widgetDismissing)return; [self finishSearch]; self.widgetDismissing=YES;self.widgetOpening=NO; UIView *panel=self.widget; CGRect target=[self edgeAnimationFrame]; [UIView animateWithDuration:.24 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionCurveEaseIn animations:^{panel.center=CGPointMake(CGRectGetMidX(target),CGRectGetMidY(target));panel.transform=CGAffineTransformMakeScale(.018,.10);panel.alpha=.15;self.backdrop.backgroundColor=UIColor.clearColor;} completion:^(BOOL finished){if(self.widget==panel){[self clearWidget];}}]; }
- (void)outsideWidget { if(!self.pinned)[self closeFolder]; else [self finishSearch]; }
- (UIButton *)widgetButton:(NSString *)symbol frame:(CGRect)frame action:(SEL)action {
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; b.frame=frame; b.tintColor=UIColor.whiteColor; [b setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal]; b.backgroundColor=[UIColor colorWithWhite:1 alpha:.10]; b.layer.cornerRadius=frame.size.height/2; [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside]; return b;
}
- (void)togglePin:(UIButton *)b { self.pinned=!self.pinned; b.tintColor=self.pinned?QFAccent(self.config):UIColor.whiteColor; [b setImage:[UIImage systemImageNamed:self.pinned?@"pin.fill":@"pin"] forState:UIControlStateNormal]; [self feedback]; }
- (void)tabChanged:(UISegmentedControl *)tabs { if(self.pageSwitching){tabs.selectedSegmentIndex=self.activeTab;return;} [self showPage:tabs.selectedSegmentIndex direction:0]; }
- (NSInteger)pageCount { NSArray *folders=self.config[@"folders"]; return ([folders isKindOfClass:NSArray.class]?(NSInteger)folders.count:3)+1; }
// Slides the current page out, renders the target page and slides it in from the opposite side while the panel height settles.
- (void)showPage:(NSInteger)idx direction:(NSInteger)dir {
 UIScrollView *grid=self.widgetGrid;
 if(!grid||!self.widget||idx<0||idx>=[self pageCount]||self.pageSwitching)return;
 if(idx==self.activeTab){self.widgetTabs.selectedSegmentIndex=idx;return;}
 if(!dir)dir=idx>self.activeTab?1:-1;
 CGFloat w=grid.bounds.size.width;if(w<1)return;
 self.pageSwitching=YES;[self feedback];QFTrace([NSString stringWithFormat:@"PAGE %ld -> %ld",(long)self.activeTab,(long)idx]);
 CGFloat y=grid.contentOffset.y;
 [UIView animateWithDuration:.14 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionCurveEaseIn animations:^{grid.contentOffset=CGPointMake(dir*w,y);grid.alpha=.35;} completion:^(BOOL finished){
 if(self.widgetGrid!=grid||!self.widget){self.pageSwitching=NO;return;}
 self.activeTab=idx;self.widgetTabs.selectedSegmentIndex=idx;[[NSUserDefaults standardUserDefaults] setInteger:idx forKey:@"QFLastTab112"];
 self.manualWidgetHeight=0;[self finishSearch];self.widgetSearch.text=@"";
 self.pageDeferLayout=YES;[self renderWidget];self.pageDeferLayout=NO;
 grid.contentOffset=CGPointMake(-dir*w,0);grid.alpha=.35;
 [UIView animateWithDuration:.34 delay:0 usingSpringWithDamping:.86 initialSpringVelocity:.4 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction animations:^{[self widgetLayout];grid.contentOffset=CGPointZero;grid.alpha=1;} completion:^(BOOL done){self.pageSwitching=NO;}];
 }];
}
// Finger-following horizontal swipe on the app area. Offsets are measured in the panel so moving the grid's bounds does not skew them.
- (void)pagePan:(UIPanGestureRecognizer *)g {
 UIScrollView *grid=self.widgetGrid;UIView *host=grid.superview;if(!grid||!host||self.pageSwitching)return;
 CGFloat w=grid.bounds.size.width;if(w<1)return;
 NSInteger count=[self pageCount];CGFloat tx=[g translationInView:host].x;
 if(g.state==UIGestureRecognizerStateBegan)self.pageBaseY=grid.contentOffset.y;
 if(g.state==UIGestureRecognizerStateBegan||g.state==UIGestureRecognizerStateChanged){
 BOOL atEnd=(self.activeTab<=0&&tx>0)||(self.activeTab>=count-1&&tx<0);CGFloat shown=atEnd?tx*.28:tx;
 grid.contentOffset=CGPointMake(-shown,self.pageBaseY);grid.alpha=1-MIN(.45,fabs(shown)/w*.6);return;
 }
 NSInteger dir=0;
 if(g.state==UIGestureRecognizerStateEnded){CGFloat vx=[g velocityInView:host].x;if(tx<-w*.25||(vx<-450&&tx<-12))dir=1;else if(tx>w*.25||(vx>450&&tx>12))dir=-1;}
 NSInteger target=self.activeTab+dir;
 if(dir&&target>=0&&target<count){[self showPage:target direction:dir];return;}
 CGFloat baseY=self.pageBaseY;
 [UIView animateWithDuration:.32 delay:0 usingSpringWithDamping:.82 initialSpringVelocity:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction animations:^{grid.contentOffset=CGPointMake(0,baseY);grid.alpha=1;} completion:nil];
}
- (void)searchChanged:(UITextField *)field { self.manualWidgetHeight=0; [self renderWidget]; }
- (BOOL)textFieldShouldBeginEditing:(UITextField *)field {
 if(!self.overlay.searchKeyAllowed){ for(UIWindow *w in UIApplication.sharedApplication.windows)if(w.isKeyWindow&&w!=self.overlay){self.previousKey=w;break;} self.overlay.searchKeyAllowed=YES; [self.overlay makeKeyWindow]; }
 return YES;
}
- (BOOL)textFieldShouldReturn:(UITextField *)field { [self finishSearch]; return YES; }
- (void)brightnessChanged:(QFVerticalBar *)slider { UIScreen.mainScreen.brightness=slider.value; }
- (void)volumeChanged:(QFVerticalBar *)bar {
 UISlider *slider=self.systemVolumeSlider;
 if(!slider){[self showNativeCC];return;}
 [slider setValue:bar.value animated:NO];[slider sendActionsForControlEvents:UIControlEventValueChanged];
}
- (UIView *)verticalControls:(NSArray *)items width:(CGFloat)width {
 UIView *row=[[UIView alloc]initWithFrame:CGRectMake(0,0,width,166)];row.tag=11201;
 CGFloat bw=MIN(92,(width-12)/MAX(1,items.count));CGFloat total=items.count*bw+MAX(0,(NSInteger)items.count-1)*12;
 for(NSUInteger i=0;i<items.count;i++){NSDictionary *d=items[i];BOOL brightness=[d[@"key"] isEqual:@"brightness"];
 QFVerticalBar *bar=[[QFVerticalBar alloc]initWithFrame:CGRectMake((width-total)/2+i*(bw+12),0,bw,144)];bar.accessibilityLabel=d[@"name"];bar.symbol.image=[UIImage systemImageNamed:brightness?@"sun.max.fill":@"speaker.wave.2.fill"];bar.value=brightness?UIScreen.mainScreen.brightness:AVAudioSession.sharedInstance.outputVolume;[bar addTarget:self action:brightness?@selector(brightnessChanged:):@selector(volumeChanged:) forControlEvents:UIControlEventValueChanged];[row addSubview:bar];
 UILabel *label=[[UILabel alloc]initWithFrame:CGRectMake(bar.frame.origin.x,146,bw,18)];label.tag=11202;label.text=d[@"name"];label.textColor=UIColor.whiteColor;label.textAlignment=NSTextAlignmentCenter;label.font=[UIFont systemFontOfSize:11 weight:UIFontWeightMedium];[row addSubview:label];
 if(!brightness){self.volumeBar=bar;self.volumeBackend=[[MPVolumeView alloc]initWithFrame:CGRectMake(-300,0,120,32)];self.volumeBackend.showsRouteButton=NO;self.volumeBackend.alpha=.02;self.volumeBackend.userInteractionEnabled=NO;[row addSubview:self.volumeBackend];[self.volumeBackend layoutIfNeeded];for(UIView *v in self.volumeBackend.subviews)if([v isKindOfClass:UISlider.class]){self.systemVolumeSlider=(UISlider *)v;break;}}
 }
 return row;
}
- (void)showNativeCC {
 [self clearWidget]; id cc=QFGet(NSClassFromString(@"SBControlCenterController"),@"sharedInstance"); SEL s=NSSelectorFromString(@"presentAnimated:completion:"); SEL old=NSSelectorFromString(@"presentAnimated:");
 @try { if([cc respondsToSelector:s])((void(*)(id,SEL,BOOL,id))objc_msgSend)(cc,s,YES,nil); else if([cc respondsToSelector:old])((void(*)(id,SEL,BOOL))objc_msgSend)(cc,old,YES); else QFTrace(@"CC native presentation unavailable"); } @catch(NSException *e){ QFTrace(@"CC presentation exception"); }
}
- (BOOL)toggleObject:(id)obj getter:(NSString *)getter setter:(NSString *)setter {
 SEL g=NSSelectorFromString(getter),s=NSSelectorFromString(setter); if(![obj respondsToSelector:g]||![obj respondsToSelector:s])return NO;
 BOOL state=((BOOL(*)(id,SEL))objc_msgSend)(obj,g); ((void(*)(id,SEL,BOOL))objc_msgSend)(obj,s,!state); return YES;
}
- (void)controlTapped:(UIButton *)b {
 NSString *key=b.accessibilityIdentifier; BOOL ok=NO; [self feedback];
 if([key isEqual:@"nexalens"]||[key isEqual:@"nexaremote"]){[self closeFolder];dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{if(self.locked)return;notify_post([key isEqual:@"nexalens"]?"com.nextsolution.nexalens.show":"uk.zeshanbarvi.nexafloatingremote.open.quickfloat");});return;}
 @try {
 if([key isEqual:@"wifi"])ok=[self toggleObject:QFGet(NSClassFromString(@"SBWiFiManager"),@"sharedInstance") getter:@"wiFiEnabled" setter:@"setWiFiEnabled:"];
 else if([key isEqual:@"bluetooth"])ok=[self toggleObject:QFGet(NSClassFromString(@"BluetoothManager"),@"sharedInstance") getter:@"enabled" setter:@"setEnabled:"];
 else if([key isEqual:@"airplane"]) { id obj=[NSClassFromString(@"RadiosPreferences") new]; ok=[self toggleObject:obj getter:@"airplaneMode" setter:@"setAirplaneMode:"]; }
 else if([key isEqual:@"rotation"]) { id obj=QFGet(NSClassFromString(@"SBOrientationLockManager"),@"sharedInstance"); SEL g=NSSelectorFromString(@"isUserLocked"); if([obj respondsToSelector:g]){BOOL locked=((BOOL(*)(id,SEL))objc_msgSend)(obj,g); SEL a=NSSelectorFromString(locked?@"unlock":@"lock"); if([obj respondsToSelector:a]){((void(*)(id,SEL))objc_msgSend)(obj,a);ok=YES;}} }
 else if([key isEqual:@"lowpower"]) { id obj=QFGet(NSClassFromString(@"_CDBatterySaver"),@"batterySaver"); SEL a=NSSelectorFromString(@"setPowerMode:error:"); if([obj respondsToSelector:a]){ ((void(*)(id,SEL,NSInteger,NSError **))objc_msgSend)(obj,a,NSProcessInfo.processInfo.lowPowerModeEnabled?0:1,NULL);ok=YES; } }
 else if([key isEqual:@"flashlight"]) { AVCaptureDevice *device=[AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo]; if(device.hasTorch&&device.isTorchAvailable&&[device lockForConfiguration:NULL]){device.torchMode=device.torchMode==AVCaptureTorchModeOn?AVCaptureTorchModeOff:AVCaptureTorchModeOn;[device unlockForConfiguration];ok=YES;} }
 } @catch(NSException *e){QFTrace(@"CC direct action exception");}
 if(!ok){ [self showNativeCC]; return; }
 QFTrace(@"CC direct action dispatched");
}
- (void)renderWidget {
 if(!self.widgetGrid)return;
 for(UIView *v in self.widgetGrid.subviews)[v removeFromSuperview]; self.widgetGrid.contentOffset=CGPointZero;
 CGFloat width=self.widgetGrid.bounds.size.width; if(width<1)return; NSString *query=self.widgetSearch.text?:@"";
 if(self.activeTab==3) {
 NSMutableArray *items=[NSMutableArray new]; NSArray *selected=self.config[@"controls"]; if(![selected isKindOfClass:NSArray.class])selected=@[];
 for(NSString *key in selected)for(NSDictionary *d in self.controlCatalog)if([d[@"key"] isEqual:key]&&(!query.length||[d[@"name"] localizedCaseInsensitiveContainsString:query])){[items addObject:d];break;}
 self.volumeBackend=nil;self.systemVolumeSlider=nil;self.volumeBar=nil;
 CGFloat y=0; NSMutableArray *sliders=[NSMutableArray new];for(NSDictionary *d in items)if([d[@"key"] isEqual:@"brightness"]||[d[@"key"] isEqual:@"volume"])[sliders addObject:d];
 if(sliders.count){UIView *row=[self verticalControls:sliders width:width];[self.widgetGrid addSubview:row];y=174;}
 for(NSDictionary *d in items){NSString *key=d[@"key"];if([key isEqual:@"brightness"]||[key isEqual:@"volume"])continue;
 UIView *row=[[UIView alloc]initWithFrame:CGRectMake(0,y,width,48)];row.tag=11203;row.backgroundColor=[UIColor colorWithWhite:1 alpha:.08];row.layer.cornerRadius=13;
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];b.frame=row.bounds;b.accessibilityIdentifier=key;UIButtonConfiguration *cfg=[UIButtonConfiguration plainButtonConfiguration];cfg.title=d[@"name"];cfg.subtitle=[d[@"direct"] boolValue]?nil:@"Native Control Center";cfg.image=[UIImage systemImageNamed:d[@"icon"]];cfg.imagePadding=10;cfg.baseForegroundColor=UIColor.whiteColor;b.configuration=cfg;b.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeft;[b addTarget:self action:@selector(controlTapped:) forControlEvents:UIControlEventTouchUpInside];[row addSubview:b];[self.widgetGrid addSubview:row];y+=56;}
 self.widgetGrid.contentSize=CGSizeMake(width,MAX(60,y));
 if(!items.count){UILabel *l=[[UILabel alloc]initWithFrame:CGRectMake(0,0,width,60)];l.text=@"No matching selected controls";l.textAlignment=NSTextAlignmentCenter;l.textColor=UIColor.whiteColor;l.font=[UIFont systemFontOfSize:14];[self.widgetGrid addSubview:l];}
 } else {
 NSDictionary *folder=self.config[@"folders"][self.activeTab]; NSArray *apps=[folder[@"apps"] isKindOfClass:NSArray.class]?folder[@"apps"]:@[]; NSMutableArray *visible=[NSMutableArray new];
 for(NSString *bid in apps)if(!query.length||[QFName(bid) localizedCaseInsensitiveContainsString:query]||[bid localizedCaseInsensitiveContainsString:query])[visible addObject:bid];
 NSUInteger columns=width<270?3:4; CGFloat cellW=width/columns; for(NSUInteger i=0;i<visible.count;i++){NSString *bid=visible[i]; UIButton *b=[UIButton buttonWithType:UIButtonTypeCustom];b.frame=CGRectMake((i%columns)*cellW,(i/columns)*78,cellW,76);b.accessibilityIdentifier=bid;b.accessibilityLabel=QFName(bid);[b addTarget:self action:@selector(launch:) forControlEvents:UIControlEventTouchUpInside];
 UIImageView *im=[[UIImageView alloc]initWithImage:QFIcon(bid)];im.frame=CGRectMake((cellW-48)/2,4,48,48);im.layer.cornerRadius=11;im.clipsToBounds=YES;im.userInteractionEnabled=NO;[b addSubview:im];
 UILabel *l=[[UILabel alloc]initWithFrame:CGRectMake(1,54,cellW-2,18)];l.text=QFName(bid);l.font=[UIFont systemFontOfSize:10.5];l.textColor=UIColor.whiteColor;l.textAlignment=NSTextAlignmentCenter;l.lineBreakMode=NSLineBreakByTruncatingTail;[b addSubview:l];[self.widgetGrid addSubview:b];}
 self.widgetGrid.contentSize=CGSizeMake(width,MAX(78,ceil(visible.count/(double)columns)*78));
 if(!visible.count){UILabel *l=[[UILabel alloc]initWithFrame:CGRectMake(0,0,width,60)];l.text=@"No matching apps";l.textColor=UIColor.whiteColor;l.textAlignment=NSTextAlignmentCenter;[self.widgetGrid addSubview:l];}
 }
 [self widgetLayout];
}

- (CGRect)widgetAvailableBounds {
 CGRect screen=self.view.bounds; UIEdgeInsets safe=self.view.safeAreaInsets;
 CGFloat top=MAX(12,safe.top+4),bottom=MAX(10,safe.bottom+4);
 CGFloat keyboard=MAX(self.localKeyboardHeight,self.remoteKeyboardHeight);
 if(keyboard>0)bottom=MAX(bottom,keyboard+8);
 CGFloat width=MAX(1,screen.size.width-16),height=MAX(1,screen.size.height-top-bottom);
 return CGRectMake(8,top,width,height);
}
- (CGRect)clampedWidgetFrame:(CGRect)frame {
 CGRect area=[self widgetAvailableBounds]; CGFloat minW=MIN(244,area.size.width),minH=MIN(230,area.size.height);
 CGFloat width=MAX(minW,MIN(area.size.width,frame.size.width)),height=MAX(minH,MIN(area.size.height,frame.size.height));
 CGFloat x=MAX(CGRectGetMinX(area),MIN(CGRectGetMaxX(area)-width,frame.origin.x));
 CGFloat y=MAX(CGRectGetMinY(area),MIN(CGRectGetMaxY(area)-height,frame.origin.y));
 return CGRectMake(x,y,width,height);
}
- (void)saveWidgetFrame {
 CGRect r=self.desiredWidgetFrame; if(CGRectIsEmpty(r))return;
 [[NSUserDefaults standardUserDefaults] setObject:@[@(r.origin.x),@(r.origin.y),@(r.size.width),@(r.size.height)] forKey:@"QFWidgetFrame110"];
}
- (void)reflowWidgetGrid {
 CGFloat width=self.widgetGrid.bounds.size.width; if(width<=0)return;
 CGFloat contentHeight=0; NSUInteger i=0;
 if(self.activeTab==3) {
 for(UIView *row in self.widgetGrid.subviews) {
 if([row isKindOfClass:UILabel.class]){row.frame=CGRectMake(0,0,width,60);contentHeight=MAX(contentHeight,60);continue;}
 if(row.tag!=11201&&row.tag!=11203)continue;
 CGRect f=row.frame;f.origin=CGPointMake(0,contentHeight);f.size.width=width;row.frame=f;
 if(row.tag==11201){NSMutableArray *bars=[NSMutableArray new],*labels=[NSMutableArray new];for(UIView *child in row.subviews){if([child isKindOfClass:QFVerticalBar.class])[bars addObject:child];if(child.tag==11202)[labels addObject:child];}
 CGFloat bw=MIN(92,(width-12)/MAX(1,bars.count)),total=bars.count*bw+MAX(0,(NSInteger)bars.count-1)*12;
 for(NSUInteger j=0;j<bars.count;j++){UIView *bar=bars[j];bar.frame=CGRectMake((width-total)/2+j*(bw+12),0,bw,144);if(j<labels.count){UIView *label=labels[j];label.frame=CGRectMake(bar.frame.origin.x,146,bw,18);}}}
 else for(UIView *child in row.subviews)if([child isKindOfClass:UIButton.class])child.frame=row.bounds;
 contentHeight+=f.size.height+8;
 }
 } else {
 NSUInteger columns=width<270?3:4;CGFloat cellW=width/columns;
 for(UIView *v in self.widgetGrid.subviews) {
 if(![v isKindOfClass:UIButton.class]){if([v isKindOfClass:UILabel.class])v.frame=CGRectMake(0,0,width,60);continue;}
 v.frame=CGRectMake((i%columns)*cellW,(i/columns)*78,cellW,76);
 for(UIView *child in v.subviews){if([child isKindOfClass:UIImageView.class])child.frame=CGRectMake((cellW-48)/2,4,48,48);else if([child isKindOfClass:UILabel.class])child.frame=CGRectMake(1,54,cellW-2,18);}
 i++;
 }
 contentHeight=MAX(78,ceil(i/(double)columns)*78);
 }
 self.widgetGrid.contentSize=CGSizeMake(width,MAX(60,contentHeight));
}
- (void)widgetLayout {
 if(!self.widget||self.widgetDismissing||self.widgetOpening||self.pageDeferLayout)return;
 CGRect area=[self widgetAvailableBounds]; CGFloat width=MAX(MIN(244,area.size.width),MIN(area.size.width,self.desiredWidgetFrame.size.width>0?self.desiredWidgetFrame.size.width:370));
 CGFloat oldWidth=self.widgetGrid.bounds.size.width;self.widgetGrid.frame=CGRectMake(12,146,width-24,MAX(1,self.widgetGrid.bounds.size.height));
 if(fabs(oldWidth-self.widgetGrid.bounds.size.width)>.5)[self reflowWidgetGrid];
 CGFloat content=MAX(78,self.widgetGrid.contentSize.height);
 CGFloat height=self.manualWidgetHeight>0?self.manualWidgetHeight:MIN(content+182,MAX(260,area.size.height*.82));
 height=MAX(MIN(230,area.size.height),MIN(area.size.height,height));
 CGRect proposed=self.desiredWidgetFrame;proposed.size=CGSizeMake(width,height);
 if(!self.widgetHasPosition){proposed.origin.x=self.side==0?CGRectGetMinX(area):CGRectGetMaxX(area)-width;proposed.origin.y=CGRectGetMidY(self.edgeTarget.frame)-height/2;}
 CGRect frame=[self clampedWidgetFrame:proposed];self.widget.frame=frame;
 CGRect desired=self.desiredWidgetFrame;desired.size=CGSizeMake(width,height);
 if(!self.widgetHasPosition && MAX(self.localKeyboardHeight,self.remoteKeyboardHeight)==0)desired.origin=frame.origin;
 self.desiredWidgetFrame=desired;
 width=frame.size.width;height=frame.size.height;
 self.widgetGrip.frame=CGRectMake(0,0,width,22);self.gripLine.frame=CGRectMake((width-42)/2,7,42,4);
 self.widgetDragHeader.frame=CGRectMake(0,22,width-120,36);self.widgetTitle.frame=CGRectMake(14,0,MAX(1,width-138),34);self.widgetSettings.frame=CGRectMake(width-116,23,32,32);self.widgetPin.frame=CGRectMake(width-78,23,32,32);self.widgetClose.frame=CGRectMake(width-40,23,32,32);
 self.widgetTabs.frame=CGRectMake(12,62,width-24,32);self.widgetSearch.frame=CGRectMake(12,102,width-24,36);
 self.widgetGrid.frame=CGRectMake(12,146,width-24,MAX(1,height-182));
 self.widgetResize.frame=CGRectMake(width-44,height-42,44,42);self.resizeGlyph.frame=CGRectMake(14,10,21,21);
}
- (void)moveWidget:(UIPanGestureRecognizer *)g {
 if(!self.widget||self.widgetDismissing||self.widgetOpening)return;
 if(g.state==UIGestureRecognizerStateBegan){self.widgetGestureStart=self.widget.frame;self.widgetHasPosition=YES;[self.widget.layer removeAllAnimations];}
 if(g.state==UIGestureRecognizerStateChanged){CGPoint delta=[g translationInView:self.view];CGRect r=self.widgetGestureStart;r.origin.x+=delta.x;r.origin.y+=delta.y;CGRect result=[self clampedWidgetFrame:r];CGRect desired=self.desiredWidgetFrame;desired.origin=result.origin;self.desiredWidgetFrame=desired;[self widgetLayout];}
 if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled){[self saveWidgetFrame];QFTrace(@"WIDGET moved");}
}
- (void)resizeWidget:(UIPanGestureRecognizer *)g {
 if(!self.widget||self.widgetDismissing||self.widgetOpening)return;
 if(g.state==UIGestureRecognizerStateBegan){self.widgetGestureStart=self.widget.frame;self.widgetHasPosition=YES;[self.widget.layer removeAllAnimations];}
 if(g.state==UIGestureRecognizerStateChanged){
 CGPoint d=[g translationInView:self.view];CGRect r=self.widgetGestureStart,area=[self widgetAvailableBounds];
 CGFloat maxW=MAX(1,CGRectGetMaxX(area)-r.origin.x),maxH=MAX(1,CGRectGetMaxY(area)-r.origin.y);
 r.size.width=MAX(MIN(244,maxW),MIN(maxW,r.size.width+d.x));r.size.height=MAX(MIN(230,maxH),MIN(maxH,r.size.height+d.y));
 self.desiredWidgetFrame=[self clampedWidgetFrame:r];self.manualWidgetHeight=self.desiredWidgetFrame.size.height;[self widgetLayout];
 }
 if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled){[self saveWidgetFrame];QFTrace(@"WIDGET resized");}
}
- (void)dismissWidgetPan:(UIPanGestureRecognizer *)g {
 if(!self.widget)return;
 if(g.state==UIGestureRecognizerStateBegan){self.widgetGestureStart=self.widget.frame;self.widgetDismissing=YES;}
 if(!self.widgetDismissing)return;
 CGPoint delta=[g translationInView:self.view];
 if(g.state==UIGestureRecognizerStateChanged){CGRect r=self.widgetGestureStart;r.origin.y+=MAX(0,delta.y);self.widget.frame=r;self.widget.alpha=MAX(.35,1-MAX(0,delta.y)/420);}
 if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled||g.state==UIGestureRecognizerStateFailed){
 CGFloat velocity=[g velocityInView:self.view].y;BOOL close=g.state==UIGestureRecognizerStateEnded&&(delta.y>65||(delta.y>18&&velocity>650));
 if(close){self.widgetDismissing=NO;[self closeFolder];[self feedback];QFTrace(@"WIDGET swipe dismissed");}
 else {self.widgetDismissing=NO;[UIView animateWithDuration:.18 animations:^{self.widget.alpha=1;[self widgetLayout];}];}
 }
}
- (void)openFolder:(NSInteger)idx {
 [self clearWidget]; if(idx<0||idx>=4)return; self.activeTab=idx; self.manualWidgetHeight=0; [[NSUserDefaults standardUserDefaults] setInteger:idx forKey:@"QFLastTab112"]; self.controlCatalog=QFControlCatalog(); [self cancelAutoHide]; self.handle.hidden=YES;for(UIControl *edge in self.edgeTargets)edge.hidden=YES;
 UIControl *bg=[[UIControl alloc]initWithFrame:self.view.bounds]; bg.backgroundColor=[UIColor colorWithWhite:0 alpha:.15]; bg.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[bg addTarget:self action:@selector(outsideWidget) forControlEvents:UIControlEventTouchUpInside];self.backdrop=bg;[self.view addSubview:bg];
 CGFloat width=MIN(370,self.view.bounds.size.width-24); UIColor *accent=QFAccent(self.config);
 UIVisualEffectView *panel=[[UIVisualEffectView alloc]initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]]; self.widget=panel; panel.layer.cornerRadius=29;panel.layer.borderWidth=1.2;panel.layer.borderColor=[accent colorWithAlphaComponent:.9].CGColor;panel.clipsToBounds=YES;panel.contentView.backgroundColor=[accent colorWithAlphaComponent:[self.config[@"theme"] isEqual:@"Midnight"]?.10:.23];[bg addSubview:panel];
 self.widgetGrip=[UIView new];self.widgetGrip.accessibilityLabel=@"Swipe down to close";self.widgetGrip.backgroundColor=UIColor.clearColor;[panel.contentView addSubview:self.widgetGrip];
 self.gripLine=[UIView new];self.gripLine.backgroundColor=[UIColor colorWithWhite:1 alpha:.55];self.gripLine.layer.cornerRadius=2;self.gripLine.userInteractionEnabled=NO;[self.widgetGrip addSubview:self.gripLine];[self.widgetGrip addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(dismissWidgetPan:)]];
 self.widgetTitle=[UILabel new];self.widgetTitle.text=@"▦  QuickFloat";self.widgetTitle.textColor=UIColor.whiteColor;self.widgetTitle.font=[UIFont systemFontOfSize:19 weight:UIFontWeightBold];self.widgetTitle.adjustsFontSizeToFitWidth=YES;self.widgetTitle.minimumScaleFactor=.7;self.widgetTitle.userInteractionEnabled=NO;self.widgetDragHeader=[UIView new];self.widgetDragHeader.backgroundColor=UIColor.clearColor;self.widgetDragHeader.accessibilityLabel=@"QuickFloat. Drag to move window.";[panel.contentView addSubview:self.widgetDragHeader];[self.widgetDragHeader addSubview:self.widgetTitle];UIPanGestureRecognizer *move=[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(moveWidget:)];move.maximumNumberOfTouches=1;[self.widgetDragHeader addGestureRecognizer:move];
 self.widgetSettings=[self widgetButton:@"gearshape.fill" frame:CGRectMake(width-116,23,32,32) action:@selector(launch:)];self.widgetSettings.accessibilityIdentifier=@"com.nextsolution.quickfloat.settings";self.widgetSettings.accessibilityLabel=@"QuickFloat Settings";self.widgetSettings.accessibilityHint=@"Opens the QuickFloat settings app";[panel.contentView addSubview:self.widgetSettings];
 self.widgetPin=[self widgetButton:@"pin" frame:CGRectMake(width-78,23,32,32) action:@selector(togglePin:)];[panel.contentView addSubview:self.widgetPin];
 self.widgetClose=[self widgetButton:@"xmark" frame:CGRectMake(width-40,23,32,32) action:@selector(closeFolder)];[panel.contentView addSubview:self.widgetClose];
 NSArray *folders=self.config[@"folders"];NSMutableArray *names=[NSMutableArray new];for(NSDictionary *f in folders)[names addObject:f[@"name"]?:@"Apps"];[names addObject:@"CC"];
 self.widgetTabs=[[UISegmentedControl alloc]initWithItems:names];self.widgetTabs.selectedSegmentIndex=idx;self.widgetTabs.selectedSegmentTintColor=accent;[self.widgetTabs setTitleTextAttributes:@{NSForegroundColorAttributeName:UIColor.whiteColor,NSFontAttributeName:[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]} forState:UIControlStateNormal];[self.widgetTabs addTarget:self action:@selector(tabChanged:) forControlEvents:UIControlEventValueChanged];[panel.contentView addSubview:self.widgetTabs];
 self.widgetSearch=[UITextField new];self.widgetSearch.backgroundColor=[UIColor colorWithWhite:1 alpha:.11];self.widgetSearch.layer.cornerRadius=12;self.widgetSearch.textColor=UIColor.whiteColor;self.widgetSearch.attributedPlaceholder=[[NSAttributedString alloc]initWithString:@"Search apps or controls" attributes:@{NSForegroundColorAttributeName:[UIColor colorWithWhite:1 alpha:.60]}];self.widgetSearch.font=[UIFont systemFontOfSize:14];self.widgetSearch.keyboardAppearance=UIKeyboardAppearanceDark;self.widgetSearch.returnKeyType=UIReturnKeyDone;self.widgetSearch.clearButtonMode=UITextFieldViewModeWhileEditing;self.widgetSearch.delegate=self;UIView *pad=[[UIView alloc]initWithFrame:CGRectMake(0,0,12,30)];self.widgetSearch.leftView=pad;self.widgetSearch.leftViewMode=UITextFieldViewModeAlways;[self.widgetSearch addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];[panel.contentView addSubview:self.widgetSearch];
 self.widgetGrid=[QFWidgetScroll new];self.widgetGrid.delaysContentTouches=NO;self.widgetGrid.canCancelContentTouches=YES;self.widgetGrid.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;[panel.contentView addSubview:self.widgetGrid];
 UIPanGestureRecognizer *pageSwipe=[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(pagePan:)];pageSwipe.maximumNumberOfTouches=1;pageSwipe.delegate=self;[self.widgetGrid addGestureRecognizer:pageSwipe];[self.widgetGrid.panGestureRecognizer requireGestureRecognizerToFail:pageSwipe];self.pagePan=pageSwipe;
 self.widgetResize=[UIView new];self.widgetResize.backgroundColor=UIColor.clearColor;self.widgetResize.accessibilityLabel=@"Drag corner to resize";[panel.contentView addSubview:self.widgetResize];self.resizeGlyph=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"arrow.up.left.and.arrow.down.right"]];self.resizeGlyph.contentMode=UIViewContentModeScaleAspectFit;self.resizeGlyph.tintColor=[UIColor colorWithWhite:1 alpha:.75];self.resizeGlyph.userInteractionEnabled=NO;[self.widgetResize addSubview:self.resizeGlyph];[self.widgetResize addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(resizeWidget:)]];
 [self widgetLayout];[self renderWidget];
 CGRect target=panel.frame,source=[self edgeAnimationFrame];self.widgetOpening=YES;panel.center=CGPointMake(CGRectGetMidX(source),CGRectGetMidY(source));panel.transform=CGAffineTransformMakeScale(.018,.10);panel.alpha=.15;[UIView animateWithDuration:.32 delay:0 usingSpringWithDamping:.86 initialSpringVelocity:.3 options:UIViewAnimationOptionCurveEaseOut animations:^{panel.transform=CGAffineTransformIdentity;panel.center=CGPointMake(CGRectGetMidX(target),CGRectGetMidY(target));panel.alpha=1;} completion:^(BOOL finished){if(self.widget==panel){self.widgetOpening=NO;[self widgetLayout];}}];QFTrace(@"OPEN widget from edge");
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
 QFC=[QFController new]; NSMutableDictionary *initial=QFRead(); if(![initial[@"quickFloatToolMigration117"] boolValue]){NSMutableArray *items=[initial[@"controls"] mutableCopy]?:[NSMutableArray new]; for(NSString *key in @[@"nexalens",@"nexaremote"])if(![items containsObject:key])[items addObject:key];initial[@"controls"]=items;initial[@"quickFloatToolMigration117"]=@YES;QFWrite(initial);} QFC.config=QFRead(); QFC.normalized=CGPointMake(.90,.62);QFC.repositionSide=-1;QFC.leftEdgeY=.62;QFC.rightEdgeY=.62;
 NSArray *widgetFrame=[[NSUserDefaults standardUserDefaults] arrayForKey:@"QFWidgetFrame110"];if(widgetFrame.count==4){CGRect r=CGRectMake([widgetFrame[0] doubleValue],[widgetFrame[1] doubleValue],[widgetFrame[2] doubleValue],[widgetFrame[3] doubleValue]);if(isfinite(r.origin.x)&&isfinite(r.origin.y)&&isfinite(r.size.width)&&isfinite(r.size.height)&&r.size.width>=200&&r.size.height>=200){QFC.desiredWidgetFrame=r;QFC.widgetHasPosition=YES;}}
 NSArray *pos=[[NSUserDefaults standardUserDefaults] arrayForKey:@"QFPosition"]; if(pos.count==2)QFC.normalized=CGPointMake([pos[0] doubleValue],[pos[1] doubleValue]);
 QFC.tucked=[[NSUserDefaults standardUserDefaults] boolForKey:@"QFTucked"]; QFC.side=[[NSUserDefaults standardUserDefaults] integerForKey:@"QFSide"];
 NSArray *edgePositions=[[NSUserDefaults standardUserDefaults] arrayForKey:@"QFDualEdgeY116"];if(edgePositions.count==2){QFC.leftEdgeY=[edgePositions[0] doubleValue];QFC.rightEdgeY=[edgePositions[1] doubleValue];}else if(pos.count==2){QFC.leftEdgeY=QFC.normalized.y;QFC.rightEdgeY=QFC.normalized.y;}
 if(![[NSUserDefaults standardUserDefaults] boolForKey:@"QFEdgeMigration102"]) { QFC.tucked=NO; [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"QFTucked"]; [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"QFEdgeMigration102"]; }
 QFWindow *window=nil; for(UIScene *scene in UIApplication.sharedApplication.connectedScenes) { if([scene isKindOfClass:UIWindowScene.class] && scene.activationState==UISceneActivationStateForegroundActive) { window=[[QFWindow alloc] initWithWindowScene:(UIWindowScene *)scene]; break; } }
 if(!window)window=[[QFWindow alloc] initWithFrame:UIScreen.mainScreen.bounds]; window.frame=UIScreen.mainScreen.bounds; window.windowLevel=UIWindowLevelStatusBar+20; window.backgroundColor=UIColor.clearColor; window.rootViewController=QFC; QFC.overlay=window;
 int token=0; notify_register_dispatch(QFNotify,&token,dispatch_get_main_queue(),^(int t){[QFC refresh];});
 NSNotificationCenter *nc=NSNotificationCenter.defaultCenter; for(NSString *name in @[UIKeyboardWillShowNotification,UIKeyboardWillChangeFrameNotification,UIKeyboardWillHideNotification]) [nc addObserver:QFC selector:@selector(localKeyboardChanged:) name:name object:nil];
 int keyboardToken=0; notify_register_dispatch("com.nextsolution.quickfloatfolders.keyboard-geometry",&keyboardToken,dispatch_get_main_queue(),^(int n){uint64_t state=0; if(notify_get_state(n,&state)==NOTIFY_STATUS_OK && !QFC.locked)[QFC remoteKeyboardState:state];});
 int resetToken=0; notify_register_dispatch("com.nextsolution.quickfloatfolders.reset-position",&resetToken,dispatch_get_main_queue(),^(int n){[QFC resetPosition];});
 int lockToken=0; notify_register_dispatch("com.apple.springboard.lockstate",&lockToken,dispatch_get_main_queue(),^(int t){uint64_t state=0; if(notify_get_state(t,&state)==NOTIFY_STATUS_OK)[QFC setLockedState:state!=0];});
 uint64_t state=0; if(notify_get_state(lockToken,&state)==NOTIFY_STATUS_OK) QFC.locked=state!=0;
 QFLRememberDeviceID(); QFC.licensed=QFLStoredActive();
 int licenseToken=0; notify_register_dispatch(QFLChangedNotification,&licenseToken,dispatch_get_main_queue(),^(int t){[QFC licenseChanged];});
 int licenseCheckToken=0; notify_register_dispatch(QFLCheckNotification,&licenseCheckToken,dispatch_get_main_queue(),^(int t){[QFC checkLicense];});
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(6*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[QFC checkLicense];});
 [NSTimer scheduledTimerWithTimeInterval:6*3600 repeats:YES block:^(NSTimer *timer){ if(!QFC.locked)[QFC checkLicense]; }];
 QFC.tucked=YES; NSString *edge=QFC.config[@"sidebarMode"];if([edge isEqual:@"Left"])QFC.side=0;else if([edge isEqual:@"Right"])QFC.side=1;[QFC refresh]; QFTrace(@"START overlay initialized");
}
%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application { %orig; dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1*NSEC_PER_SEC)),dispatch_get_main_queue(),^{QFStart();}); }
%end
