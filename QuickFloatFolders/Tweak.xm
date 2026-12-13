#import "Shared.h"
#import <QuartzCore/QuartzCore.h>
#import <os/log.h>
#import <MediaPlayer/MediaPlayer.h>
#import <AVFoundation/AVFoundation.h>
#import <dlfcn.h>
static void QFTrace(NSString *event) { os_log(OS_LOG_DEFAULT,"QuickFloat: %{public}@",event); }
@interface QFWindow : UIWindow
@property(nonatomic) BOOL searchKeyAllowed;
@end
@implementation QFWindow
- (BOOL)_isSystemWindow { return YES; }
- (BOOL)_canBecomeKeyWindow { return self.searchKeyAllowed; }
- (BOOL)canBecomeKeyWindow { return self.searchKeyAllowed; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)event {
 UIView *v=[super hitTest:p withEvent:event];
 return (v==self || v==self.rootViewController.view)?nil:v;
}
@end
@interface QFController : UIViewController <UIScrollViewDelegate,UITextFieldDelegate>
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
@property(nonatomic,strong) UIVisualEffectView *widget;
@property(nonatomic,strong) UIScrollView *widgetGrid;
@property(nonatomic,strong) UITextField *widgetSearch;
@property(nonatomic,strong) UISegmentedControl *widgetTabs;
@property(nonatomic,strong) UILabel *widgetTitle;
@property(nonatomic,strong) UIButton *widgetPin;
@property(nonatomic,strong) UIButton *widgetClose;
@property(nonatomic,strong) UIView *widgetGrip;
@property(nonatomic,strong) UIView *gripLine;
@property(nonatomic,strong) UIView *widgetResize;
@property(nonatomic,strong) UIImageView *resizeGlyph;
@property(nonatomic) CGRect desiredWidgetFrame;
@property(nonatomic) CGRect widgetGestureStart;
@property(nonatomic) BOOL widgetDismissing;
@property(nonatomic,weak) UIWindow *previousKey;
@property(nonatomic) NSInteger activeTab;
@property(nonatomic) BOOL pinned;
@property(nonatomic,strong) NSArray *controlCatalog;
@property(nonatomic,strong) UIImageView *customGlyph;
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
 self.customGlyph=[[UIImageView alloc] initWithFrame:CGRectMake(0,0,24,24)]; self.customGlyph.contentMode=UIViewContentModeScaleAspectFit; self.customGlyph.tintColor=UIColor.whiteColor; self.customGlyph.userInteractionEnabled=NO; [self.bubble.contentView addSubview:self.customGlyph];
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
 UIColor *accent=QFAccent(self.config); self.bubble.contentView.backgroundColor=[accent colorWithAlphaComponent:.50]; self.bubble.layer.borderColor=[accent colorWithAlphaComponent:.95].CGColor; self.bubble.layer.borderWidth=1.3;
 NSString *shape=self.config[@"shape"]; self.bubble.layer.cornerRadius=[shape isEqual:@"Square"]?10:[shape isEqual:@"Squircle"]?d*.27:d/2;
 NSString *glyph=self.config[@"glyph"]; NSDictionary *symbols=@{@"Folder":@"folder.fill",@"Star":@"star.fill",@"Bolt":@"bolt.fill",@"Heart":@"heart.fill",@"More":@"ellipsis"}; self.customGlyph.image=[UIImage systemImageNamed:symbols[glyph]?:@"square.grid.2x2.fill"]; self.customGlyph.center=CGPointMake(d/2,d/2); self.glyph.hidden=![glyph isEqual:@"Grid"]; self.customGlyph.hidden=!self.glyph.hidden; self.glyph.center=CGPointMake(d/2,d/2); self.bubble.alpha=MAX(.2,MIN(1,[self.config[@"opacity"] doubleValue]));
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; [self layoutHandle]; self.backdrop.frame=self.view.bounds; [self widgetLayout]; }
- (void)cancelAutoHide { [self.hideTimer invalidate]; self.hideTimer=nil; }
- (void)scheduleAutoHide { [self cancelAutoHide]; double seconds=[self.config[@"autoHide"] doubleValue]; if(seconds<3||self.tucked||self.locked||self.dragging||self.backdrop||self.overlay.hidden)return; __weak QFController *weakSelf=self; self.hideTimer=[NSTimer scheduledTimerWithTimeInterval:seconds repeats:NO block:^(NSTimer *timer){ QFController *strongSelf=weakSelf; if(!strongSelf||strongSelf.tucked||strongSelf.locked||strongSelf.dragging||strongSelf.backdrop||strongSelf.overlay.hidden)return; [strongSelf tuckButton]; }]; }
- (void)refresh {
 self.config=QFRead(); QFTrace([NSString stringWithFormat:@"REFRESH enabled=%d locked=%d",[self.config[@"enabled"] boolValue],self.locked]); self.overlay.hidden=self.locked || ![self.config[@"enabled"] boolValue];
 if(self.overlay.hidden) [self closeFolder]; [self layoutHandle]; [self scheduleAutoHide];
}
- (void)animateKeyboardLayout:(NSTimeInterval)duration { [UIView animateWithDuration:MAX(.12,MIN(.5,duration)) delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction|UIViewAnimationOptionCurveEaseInOut animations:^{ [self layoutHandle]; [self widgetLayout]; } completion:nil]; }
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
- (void)resetPosition { [self closeFolder]; self.desiredWidgetFrame=CGRectZero; [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"QFWidgetFrame110"]; self.tucked=NO; self.dragging=NO; self.normalized=CGPointMake(.90,.62); self.side=1; [self savePosition]; [self layoutHandle]; [self scheduleAutoHide]; QFTrace(@"RESET_POSITION"); }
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
- (void)closeFolder { if(self.backdrop)QFTrace(@"DISMISS"); [self finishSearch]; [self.backdrop removeFromSuperview]; self.backdrop=nil; self.widget=nil; self.widgetGrid=nil; self.widgetSearch=nil; self.widgetTabs=nil; self.widgetTitle=nil; self.widgetPin=nil; self.widgetClose=nil; self.widgetGrip=nil; self.gripLine=nil; self.widgetResize=nil; self.resizeGlyph=nil; self.widgetDismissing=NO; self.pages=nil; self.pinned=NO; [self layoutHandle]; [self scheduleAutoHide]; }
- (void)outsideWidget { if(!self.pinned)[self closeFolder]; else [self finishSearch]; }
- (UIButton *)widgetButton:(NSString *)symbol frame:(CGRect)frame action:(SEL)action {
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; b.frame=frame; b.tintColor=UIColor.whiteColor; [b setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal]; b.backgroundColor=[UIColor colorWithWhite:1 alpha:.10]; b.layer.cornerRadius=frame.size.height/2; [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside]; return b;
}
- (void)togglePin:(UIButton *)b { self.pinned=!self.pinned; b.tintColor=self.pinned?QFAccent(self.config):UIColor.whiteColor; [b setImage:[UIImage systemImageNamed:self.pinned?@"pin.fill":@"pin"] forState:UIControlStateNormal]; [self feedback]; }
- (void)tabChanged:(UISegmentedControl *)tabs { self.activeTab=tabs.selectedSegmentIndex; [self finishSearch]; self.widgetSearch.text=@""; [self renderWidget]; }
- (void)searchChanged:(UITextField *)field { [self renderWidget]; }
- (BOOL)textFieldShouldBeginEditing:(UITextField *)field {
 if(!self.overlay.searchKeyAllowed){ for(UIWindow *w in UIApplication.sharedApplication.windows)if(w.isKeyWindow&&w!=self.overlay){self.previousKey=w;break;} self.overlay.searchKeyAllowed=YES; [self.overlay makeKeyWindow]; }
 return YES;
}
- (BOOL)textFieldShouldReturn:(UITextField *)field { [self finishSearch]; return YES; }
- (void)brightnessChanged:(UISlider *)slider { UIScreen.mainScreen.brightness=slider.value; }
- (void)showNativeCC {
 [self closeFolder]; id cc=QFGet(NSClassFromString(@"SBControlCenterController"),@"sharedInstance"); SEL s=NSSelectorFromString(@"presentAnimated:completion:"); SEL old=NSSelectorFromString(@"presentAnimated:");
 @try { if([cc respondsToSelector:s])((void(*)(id,SEL,BOOL,id))objc_msgSend)(cc,s,YES,nil); else if([cc respondsToSelector:old])((void(*)(id,SEL,BOOL))objc_msgSend)(cc,old,YES); else QFTrace(@"CC native presentation unavailable"); } @catch(NSException *e){ QFTrace(@"CC presentation exception"); }
}
- (BOOL)toggleObject:(id)obj getter:(NSString *)getter setter:(NSString *)setter {
 SEL g=NSSelectorFromString(getter),s=NSSelectorFromString(setter); if(![obj respondsToSelector:g]||![obj respondsToSelector:s])return NO;
 BOOL state=((BOOL(*)(id,SEL))objc_msgSend)(obj,g); ((void(*)(id,SEL,BOOL))objc_msgSend)(obj,s,!state); return YES;
}
- (void)controlTapped:(UIButton *)b {
 NSString *key=b.accessibilityIdentifier; BOOL ok=NO; [self feedback];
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
 CGFloat y=0; for(NSDictionary *d in items){ NSString *key=d[@"key"]; BOOL slider=[key isEqual:@"brightness"]||[key isEqual:@"volume"];
 UIView *row=[[UIView alloc]initWithFrame:CGRectMake(0,y,width,slider?64:54)]; row.backgroundColor=[UIColor colorWithWhite:1 alpha:.08]; row.layer.cornerRadius=14;
 if(slider) { UILabel *l=[[UILabel alloc]initWithFrame:CGRectMake(12,4,width-24,22)];l.text=d[@"name"];l.textColor=UIColor.whiteColor;l.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];[row addSubview:l];
 if([key isEqual:@"brightness"]){UISlider *sl=[[UISlider alloc]initWithFrame:CGRectMake(12,26,width-24,32)];sl.value=UIScreen.mainScreen.brightness;sl.minimumTrackTintColor=QFAccent(self.config);[sl addTarget:self action:@selector(brightnessChanged:) forControlEvents:UIControlEventValueChanged];[row addSubview:sl];}
 else {MPVolumeView *vol=[[MPVolumeView alloc]initWithFrame:CGRectMake(12,26,width-24,32)];vol.showsRouteButton=NO;[row addSubview:vol];} }
 else {UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; b.frame=row.bounds; b.accessibilityIdentifier=key; UIButtonConfiguration *cfg=[UIButtonConfiguration plainButtonConfiguration]; cfg.title=d[@"name"]; cfg.subtitle=[d[@"direct"] boolValue]?nil:@"Open native Control Center"; cfg.image=[UIImage systemImageNamed:d[@"icon"]]; cfg.imagePadding=10; cfg.baseForegroundColor=UIColor.whiteColor; b.configuration=cfg; b.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeft; [b addTarget:self action:@selector(controlTapped:) forControlEvents:UIControlEventTouchUpInside]; [row addSubview:b];}
 [self.widgetGrid addSubview:row]; y+=row.bounds.size.height+8;
 }
 self.widgetGrid.contentSize=CGSizeMake(width,y);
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
 CGRect frame=row.frame;frame.origin.x=0;frame.origin.y=contentHeight;frame.size.width=width;row.frame=frame;
 for(UIView *child in row.subviews){if([child isKindOfClass:UIButton.class])child.frame=row.bounds;else{CGRect f=child.frame;f.size.width=MAX(1,width-24);child.frame=f;}}
 contentHeight+=frame.size.height+8;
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
 self.widgetGrid.contentSize=CGSizeMake(width,contentHeight);
}
- (void)widgetLayout {
 if(!self.widget||self.widgetDismissing)return;
 if(CGRectIsEmpty(self.desiredWidgetFrame)) {
 CGFloat width=MIN(370,self.view.bounds.size.width-24),height=330;
 self.desiredWidgetFrame=CGRectMake((self.view.bounds.size.width-width)/2,(self.view.bounds.size.height-height)/2,width,height);
 }
 CGRect frame=[self clampedWidgetFrame:self.desiredWidgetFrame];self.widget.frame=frame;
 CGFloat width=frame.size.width,height=frame.size.height;
 self.widgetGrip.frame=CGRectMake(0,0,width,22);self.gripLine.frame=CGRectMake((width-42)/2,7,42,4);
 self.widgetTitle.frame=CGRectMake(14,22,width-104,34);self.widgetPin.frame=CGRectMake(width-80,23,32,32);self.widgetClose.frame=CGRectMake(width-40,23,32,32);
 self.widgetTabs.frame=CGRectMake(12,62,width-24,32);self.widgetSearch.frame=CGRectMake(12,102,width-24,36);
 CGFloat oldWidth=self.widgetGrid.bounds.size.width;self.widgetGrid.frame=CGRectMake(12,146,width-24,MAX(1,height-182));
 self.widgetResize.frame=CGRectMake(width-44,height-42,44,42);self.resizeGlyph.frame=CGRectMake(14,10,21,21);
 if(fabs(oldWidth-self.widgetGrid.bounds.size.width)>.5)[self reflowWidgetGrid];
}
- (void)moveWidget:(UIPanGestureRecognizer *)g {
 if(!self.widget||self.widgetDismissing)return;
 if(g.state==UIGestureRecognizerStateBegan){self.widgetGestureStart=self.widget.frame;[self.widget.layer removeAllAnimations];}
 if(g.state==UIGestureRecognizerStateChanged){CGPoint delta=[g translationInView:self.view];CGRect r=self.widgetGestureStart;r.origin.x+=delta.x;r.origin.y+=delta.y;CGRect result=[self clampedWidgetFrame:r];self.desiredWidgetFrame.origin=result.origin;[self widgetLayout];}
 if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled){[self saveWidgetFrame];QFTrace(@"WIDGET moved");}
}
- (void)resizeWidget:(UIPanGestureRecognizer *)g {
 if(!self.widget||self.widgetDismissing)return;
 if(g.state==UIGestureRecognizerStateBegan){self.widgetGestureStart=self.widget.frame;[self.widget.layer removeAllAnimations];}
 if(g.state==UIGestureRecognizerStateChanged){
 CGPoint d=[g translationInView:self.view];CGRect r=self.widgetGestureStart,area=[self widgetAvailableBounds];
 CGFloat maxW=MAX(1,CGRectGetMaxX(area)-r.origin.x),maxH=MAX(1,CGRectGetMaxY(area)-r.origin.y);
 r.size.width=MAX(MIN(244,maxW),MIN(maxW,r.size.width+d.x));r.size.height=MAX(MIN(230,maxH),MIN(maxH,r.size.height+d.y));
 self.desiredWidgetFrame=[self clampedWidgetFrame:r];[self widgetLayout];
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
 if(close){UIView *panel=self.widget;[UIView animateWithDuration:.18 animations:^{CGRect r=panel.frame;r.origin.y=self.view.bounds.size.height+12;panel.frame=r;panel.alpha=0;} completion:^(BOOL finished){if(self.widget==panel){[self closeFolder];[self feedback];QFTrace(@"WIDGET swipe dismissed");}}];}
 else {self.widgetDismissing=NO;[UIView animateWithDuration:.18 animations:^{self.widget.alpha=1;[self widgetLayout];}];}
 }
}
- (void)openFolder:(NSInteger)idx {
 [self closeFolder]; if(idx<0||idx>=3)return; self.activeTab=idx; self.controlCatalog=QFControlCatalog(); [self cancelAutoHide]; self.handle.hidden=YES;self.edgeTarget.hidden=YES;
 UIControl *bg=[[UIControl alloc]initWithFrame:self.view.bounds]; bg.backgroundColor=[UIColor colorWithWhite:0 alpha:.15]; bg.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[bg addTarget:self action:@selector(outsideWidget) forControlEvents:UIControlEventTouchUpInside];self.backdrop=bg;[self.view addSubview:bg];
 CGFloat width=MIN(370,self.view.bounds.size.width-24); UIColor *accent=QFAccent(self.config);
 UIVisualEffectView *panel=[[UIVisualEffectView alloc]initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]]; self.widget=panel; panel.layer.cornerRadius=29;panel.layer.borderWidth=1.2;panel.layer.borderColor=[accent colorWithAlphaComponent:.9].CGColor;panel.clipsToBounds=YES;panel.contentView.backgroundColor=[accent colorWithAlphaComponent:[self.config[@"theme"] isEqual:@"Midnight"]?.10:.23];[bg addSubview:panel];
 self.widgetGrip=[UIView new];self.widgetGrip.accessibilityLabel=@"Swipe down to close";self.widgetGrip.backgroundColor=UIColor.clearColor;[panel.contentView addSubview:self.widgetGrip];
 self.gripLine=[UIView new];self.gripLine.backgroundColor=[UIColor colorWithWhite:1 alpha:.55];self.gripLine.layer.cornerRadius=2;self.gripLine.userInteractionEnabled=NO;[self.widgetGrip addSubview:self.gripLine];[self.widgetGrip addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(dismissWidgetPan:)]];
 self.widgetTitle=[UILabel new];self.widgetTitle.text=@"▦  QuickFloat";self.widgetTitle.textColor=UIColor.whiteColor;self.widgetTitle.font=[UIFont systemFontOfSize:19 weight:UIFontWeightBold];self.widgetTitle.adjustsFontSizeToFitWidth=YES;self.widgetTitle.minimumScaleFactor=.7;self.widgetTitle.userInteractionEnabled=YES;self.widgetTitle.accessibilityLabel=@"QuickFloat. Drag to move window.";[panel.contentView addSubview:self.widgetTitle];[self.widgetTitle addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(moveWidget:)]];
 self.widgetPin=[self widgetButton:@"pin" frame:CGRectMake(width-80,23,32,32) action:@selector(togglePin:)];[panel.contentView addSubview:self.widgetPin];
 self.widgetClose=[self widgetButton:@"xmark" frame:CGRectMake(width-40,23,32,32) action:@selector(closeFolder)];[panel.contentView addSubview:self.widgetClose];
 NSArray *folders=self.config[@"folders"];NSMutableArray *names=[NSMutableArray new];for(NSDictionary *f in folders)[names addObject:f[@"name"]?:@"Apps"];[names addObject:@"CC"];
 self.widgetTabs=[[UISegmentedControl alloc]initWithItems:names];self.widgetTabs.selectedSegmentIndex=idx;self.widgetTabs.selectedSegmentTintColor=accent;[self.widgetTabs setTitleTextAttributes:@{NSForegroundColorAttributeName:UIColor.whiteColor,NSFontAttributeName:[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]} forState:UIControlStateNormal];[self.widgetTabs addTarget:self action:@selector(tabChanged:) forControlEvents:UIControlEventValueChanged];[panel.contentView addSubview:self.widgetTabs];
 self.widgetSearch=[UITextField new];self.widgetSearch.backgroundColor=[UIColor colorWithWhite:1 alpha:.11];self.widgetSearch.layer.cornerRadius=12;self.widgetSearch.textColor=UIColor.whiteColor;self.widgetSearch.attributedPlaceholder=[[NSAttributedString alloc]initWithString:@"Search apps or controls" attributes:@{NSForegroundColorAttributeName:[UIColor colorWithWhite:1 alpha:.60]}];self.widgetSearch.font=[UIFont systemFontOfSize:14];self.widgetSearch.keyboardAppearance=UIKeyboardAppearanceDark;self.widgetSearch.returnKeyType=UIReturnKeyDone;self.widgetSearch.clearButtonMode=UITextFieldViewModeWhileEditing;self.widgetSearch.delegate=self;UIView *pad=[[UIView alloc]initWithFrame:CGRectMake(0,0,12,30)];self.widgetSearch.leftView=pad;self.widgetSearch.leftViewMode=UITextFieldViewModeAlways;[self.widgetSearch addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];[panel.contentView addSubview:self.widgetSearch];
 self.widgetGrid=[UIScrollView new];self.widgetGrid.delaysContentTouches=NO;self.widgetGrid.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;[panel.contentView addSubview:self.widgetGrid];
 self.widgetResize=[UIView new];self.widgetResize.backgroundColor=UIColor.clearColor;self.widgetResize.accessibilityLabel=@"Drag corner to resize";[panel.contentView addSubview:self.widgetResize];self.resizeGlyph=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"arrow.up.left.and.arrow.down.right"]];self.resizeGlyph.contentMode=UIViewContentModeScaleAspectFit;self.resizeGlyph.tintColor=[UIColor colorWithWhite:1 alpha:.75];self.resizeGlyph.userInteractionEnabled=NO;[self.widgetResize addSubview:self.resizeGlyph];[self.widgetResize addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(resizeWidget:)]];
 [self widgetLayout];[self renderWidget];
 panel.alpha=0;[UIView animateWithDuration:.18 animations:^{panel.alpha=1;}];QFTrace(@"OPEN widget");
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
 NSArray *widgetFrame=[[NSUserDefaults standardUserDefaults] arrayForKey:@"QFWidgetFrame110"];if(widgetFrame.count==4){CGRect r=CGRectMake([widgetFrame[0] doubleValue],[widgetFrame[1] doubleValue],[widgetFrame[2] doubleValue],[widgetFrame[3] doubleValue]);if(isfinite(r.origin.x)&&isfinite(r.origin.y)&&isfinite(r.size.width)&&isfinite(r.size.height)&&r.size.width>=200&&r.size.height>=200)QFC.desiredWidgetFrame=r;}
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
