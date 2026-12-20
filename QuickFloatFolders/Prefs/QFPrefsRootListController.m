// QuickFloat Folders — Settings > QuickFloat pane. Same settings file and license as the
// QuickFloat app; folder contents and Control Center picks stay in the app (it has the pickers).
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "../Shared.h"
#import "../License.h"

#pragma mark - Preferences.framework (private) interfaces used here

@interface PSSpecifier : NSObject
+ (instancetype)preferenceSpecifierNamed:(NSString *)name target:(id)target set:(SEL)set get:(SEL)get detail:(Class)detail cell:(NSInteger)cell edit:(Class)edit;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
+ (instancetype)emptyGroupSpecifier;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
- (void)setValues:(NSArray *)values titles:(NSArray *)titles;
- (void)setButtonAction:(SEL)action;
@end

@interface PSViewController : UIViewController
@end

@interface PSListController : PSViewController {
 NSMutableArray *_specifiers;
}
- (NSArray *)specifiers;
- (void)reloadSpecifiers;
- (UITableView *)table;
@end

enum { QFCellLinkList = 2, QFCellTitleValue = 4, QFCellSwitch = 6, QFCellButton = 13 };

#pragma mark - Header card

@interface QFPrefsHeader : UIView
@property(nonatomic,strong) UIView *card;
@property(nonatomic,strong) CAGradientLayer *gradient;
@property(nonatomic,strong) UIImageView *icon;
@property(nonatomic,strong) UILabel *title;
@property(nonatomic,strong) UILabel *subtitle;
@property(nonatomic,strong) UILabel *status;
@end
@implementation QFPrefsHeader
- (instancetype)initWithFrame:(CGRect)frame {
 if((self=[super initWithFrame:frame])){
 _card=[UIView new];_card.layer.cornerRadius=24;_card.layer.cornerCurve=kCACornerCurveContinuous;_card.clipsToBounds=YES;[self addSubview:_card];
 _gradient=[CAGradientLayer layer];_gradient.colors=@[(id)[UIColor colorWithRed:.20 green:.43 blue:1 alpha:1].CGColor,(id)[UIColor colorWithRed:.48 green:.26 blue:.96 alpha:1].CGColor,(id)[UIColor colorWithRed:1 green:.40 blue:.65 alpha:1].CGColor];_gradient.startPoint=CGPointMake(0,0);_gradient.endPoint=CGPointMake(1,1);[_card.layer addSublayer:_gradient];
 _icon=[UIImageView new];_icon.layer.cornerRadius=15;_icon.layer.cornerCurve=kCACornerCurveContinuous;_icon.clipsToBounds=YES;_icon.image=[UIImage imageNamed:@"QuickFloatHeader" inBundle:[NSBundle bundleForClass:self.class] compatibleWithTraitCollection:nil];[_card addSubview:_icon];
 _title=[UILabel new];_title.text=@"QuickFloat";_title.textColor=UIColor.whiteColor;_title.font=[UIFont systemFontOfSize:24 weight:UIFontWeightBold];[_card addSubview:_title];
 _subtitle=[UILabel new];_subtitle.text=@"Your apps. Your controls.\nAlways within reach.";_subtitle.numberOfLines=2;_subtitle.textColor=UIColor.whiteColor;_subtitle.font=[UIFont systemFontOfSize:13 weight:UIFontWeightMedium];[_card addSubview:_subtitle];
 _status=[UILabel new];_status.textColor=UIColor.whiteColor;_status.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];[_card addSubview:_status];
 }
 return self;
}
- (void)layoutSubviews {
 [super layoutSubviews];CGFloat w=self.bounds.size.width;
 self.card.frame=CGRectMake(16,6,w-32,136);self.gradient.frame=self.card.bounds;
 self.icon.frame=CGRectMake(16,20,64,64);self.title.frame=CGRectMake(94,20,w-140,30);self.subtitle.frame=CGRectMake(94,50,w-140,36);self.status.frame=CGRectMake(16,104,w-64,20);
}
@end

#pragma mark - Root controller

@interface QFPrefsRootListController : PSListController
@property(nonatomic,strong) QFPrefsHeader *header;
@property(nonatomic) int licenseToken;
@property(nonatomic) BOOL checking;
@end

@implementation QFPrefsRootListController

- (PSSpecifier *)group:(NSString *)name footer:(NSString *)footer {
 PSSpecifier *g=name?[PSSpecifier groupSpecifierWithName:name]:[PSSpecifier emptyGroupSpecifier];
 if(footer)[g setProperty:footer forKey:@"footerText"];
 return g;
}
- (PSSpecifier *)cell:(NSString *)name type:(NSInteger)type key:(NSString *)key {
 PSSpecifier *s=[PSSpecifier preferenceSpecifierNamed:name target:self set:@selector(qfSetValue:specifier:) get:@selector(qfValue:) detail:(type==QFCellLinkList?NSClassFromString(@"PSListItemsController"):Nil) cell:type edit:Nil];
 if(key)[s setProperty:key forKey:@"qfKey"];
 return s;
}
- (PSSpecifier *)list:(NSString *)name key:(NSString *)key values:(NSArray *)values titles:(NSArray *)titles {
 PSSpecifier *s=[self cell:name type:QFCellLinkList key:key];[s setValues:values titles:titles];return s;
}
- (PSSpecifier *)button:(NSString *)name action:(SEL)action {
 PSSpecifier *s=[PSSpecifier preferenceSpecifierNamed:name target:self set:NULL get:NULL detail:Nil cell:QFCellButton edit:Nil];
 [s setButtonAction:action];
 return s;
}

- (NSArray *)specifiers {
 if(!_specifiers){
 NSMutableArray *a=[NSMutableArray array];
 BOOL active=QFLStoredActive();NSString *device=QFLDeviceID();NSDictionary *config=QFRead();
 NSString *deviceLine=device.length?[NSString stringWithFormat:@"Device ID: %@",device]:@"Device ID: not available yet. Respring, then open this page again.";
 NSString *licenseText=active?@"Thank you! QuickFloat is activated on this iPhone.":[NSString stringWithFormat:@"QuickFloat Folders is a one-time %@ license for this iPhone. Tap Buy License, pay with PayPal and QuickFloat activates automatically, usually within 30 minutes (PayPal can take up to 3 hours). Your Device ID is attached to the payment.",QFLPriceText];
 [a addObject:[self group:@"Activation" footer:[NSString stringWithFormat:@"%@\n\n%@",deviceLine,licenseText]]];
 [a addObject:[self cell:@"Status" type:QFCellTitleValue key:@"license.status"]];
 if(!active)[a addObject:[self button:[NSString stringWithFormat:@"Buy License — %@",QFLPriceText] action:@selector(buy:)]];
 [a addObject:[self button:self.checking?@"Checking…":@"Check Activation" action:@selector(checkActivation:)]];
 [a addObject:[self button:@"Copy Device ID" action:@selector(copyDeviceID:)]];
 if(active){
 [a addObject:[self group:@"General" footer:nil]];
 [a addObject:[self cell:@"Enable QuickFloat" type:QFCellSwitch key:@"enabled"]];
 [a addObject:[self cell:@"Haptic Feedback" type:QFCellSwitch key:@"haptic"]];
 [a addObject:[self group:@"Sidebars" footer:@"Tap or swipe inward on a sidebar to open QuickFloat. Hold a sidebar, then drag up or down to move it. In the panel, swipe left or right to switch pages."]];
 [a addObject:[self list:@"Sidebars" key:@"sidebarMode" values:@[@"Both",@"Left",@"Right"] titles:@[@"Both sides",@"Left only",@"Right only"]]];
 [a addObject:[self list:@"Sidebar Size" key:@"size" values:@[@40,@48,@54,@62,@72] titles:@[@"40 pt",@"48 pt",@"54 pt",@"62 pt",@"72 pt"]]];
 [a addObject:[self list:@"Sidebar Opacity" key:@"opacity" values:@[@0.4,@0.6,@0.75,@0.9,@1] titles:@[@"40%",@"60%",@"75%",@"90%",@"100%"]]];
 [a addObject:[self list:@"Visible Edge" key:@"edge" values:@[@0.05,@0.06] titles:@[@"5%",@"6%"]]];
 [a addObject:[self button:@"Reset Layout" action:@selector(resetLayout:)]];
 [a addObject:[self group:@"Look" footer:nil]];
 [a addObject:[self list:@"Folder Theme" key:@"theme" values:@[@"Glass",@"Midnight"] titles:@[@"Glass",@"Midnight"]]];
 NSArray *accents=@[@"Violet",@"Blue",@"Teal",@"Pink",@"Orange",@"Graphite"];
 [a addObject:[self list:@"Accent Color" key:@"accent" values:accents titles:accents]];
 [a addObject:[self group:@"Folders & Controls" footer:@"Rename folders, add or reorder apps and choose Control Center controls in the QuickFloat app."]];
 NSArray *folders=config[@"folders"];
 for(NSUInteger i=0;i<folders.count&&i<3;i++){NSString *name=[folders[i][@"name"] isKindOfClass:NSString.class]?folders[i][@"name"]:[NSString stringWithFormat:@"Folder %lu",(unsigned long)i+1];[a addObject:[self cell:name type:QFCellTitleValue key:[NSString stringWithFormat:@"folder.%lu",(unsigned long)i]]];}
 [a addObject:[self cell:@"Control Center" type:QFCellTitleValue key:@"controls.count"]];
 [a addObject:[self button:@"Open QuickFloat App" action:@selector(openApp:)]];
 }
 [a addObject:[self group:nil footer:[NSString stringWithFormat:@"QuickFloat Folders %s by Next Solution · RootHide",QFL_VERSION]]];
 _specifiers=a;
 }
 return _specifiers;
}

- (id)qfValue:(PSSpecifier *)s {
 NSString *key=[s propertyForKey:@"qfKey"];NSDictionary *config=QFRead();
 if([key isEqual:@"license.status"])return QFLStoredActive()?@"Activated":@"Not activated";
 if([key hasPrefix:@"folder."]){NSUInteger i=(NSUInteger)[[key substringFromIndex:7] integerValue];NSArray *folders=config[@"folders"];NSArray *apps=i<folders.count?folders[i][@"apps"]:nil;NSUInteger n=[apps isKindOfClass:NSArray.class]?apps.count:0;return [NSString stringWithFormat:@"%lu app%@",(unsigned long)n,n==1?@"":@"s"];}
 if([key isEqual:@"controls.count"]){NSArray *controls=config[@"controls"];return [NSString stringWithFormat:@"%lu selected",(unsigned long)([controls isKindOfClass:NSArray.class]?controls.count:0)];}
 return key?config[key]:nil;
}
- (void)qfSetValue:(id)value specifier:(PSSpecifier *)s {
 NSString *key=[s propertyForKey:@"qfKey"];if(!key.length||[key containsString:@"."]||!value)return;
 NSMutableDictionary *config=QFRead();config[key]=value;QFWrite(config);
}

- (void)alert:(NSString *)title text:(NSString *)text {
 UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
 [self presentViewController:a animated:YES completion:nil];
}
- (void)reloadAll { _specifiers=nil; [self reloadSpecifiers]; [self updateHeader]; }
- (void)buy:(PSSpecifier *)s {
 if(!QFLDeviceID().length){[self alert:@"Device ID not ready" text:@"Respring, then open Settings → QuickFloat again."];return;}
 [UIApplication.sharedApplication openURL:QFLPurchaseURL() options:@{} completionHandler:nil];
}
- (void)checkActivation:(PSSpecifier *)s {
 if(self.checking)return; self.checking=YES; [self reloadAll];
 QFLCheck(^(BOOL active,NSError *error){
 self.checking=NO; [self reloadAll];
 if(error)[self alert:@"Couldn't check activation" text:error.localizedDescription];
 else if(active)[self alert:@"QuickFloat is activated" text:@"Thank you! Everything is unlocked on this iPhone."];
 else [self alert:@"Not activated yet" text:@"If you just paid, activation is automatic and usually takes up to 30 minutes (PayPal can take up to 3 hours)."];
 });
}
- (void)copyDeviceID:(PSSpecifier *)s {
 NSString *device=QFLDeviceID();
 if(!device.length){[self alert:@"Device ID not ready" text:@"Respring, then open Settings → QuickFloat again."];return;}
 UIPasteboard.generalPasteboard.string=device;[self alert:@"Device ID copied" text:device];
}
- (void)resetLayout:(PSSpecifier *)s { notify_post("com.nextsolution.quickfloatfolders.reset-position"); [self alert:@"Layout reset" text:@"Both sidebars and the panel are back to their default positions and size."]; }
- (void)openApp:(PSSpecifier *)s { if(!QFOpen(@"com.nextsolution.quickfloat.settings"))[self alert:@"Couldn't open QuickFloat" text:@"Open the QuickFloat app from your Home Screen."]; }

- (void)updateHeader {
 UITableView *table=[self table];if(!table)return;CGFloat w=table.bounds.size.width;if(w<1)return;
 if(!self.header||fabs(self.header.bounds.size.width-w)>.5){self.header=[[QFPrefsHeader alloc]initWithFrame:CGRectMake(0,0,w,150)];table.tableHeaderView=self.header;}
 self.header.status.text=[NSString stringWithFormat:@"v%s  •  RootHide  •  %@",QFL_VERSION,QFLStoredActive()?@"Activated":@"Not activated"];
}
- (void)viewDidLoad {
 [super viewDidLoad]; self.title=@"QuickFloat";
 __weak QFPrefsRootListController *weakSelf=self; int token=0;
 if(notify_register_dispatch(QFLChangedNotification,&token,dispatch_get_main_queue(),^(int t){[weakSelf reloadAll];})==NOTIFY_STATUS_OK)self.licenseToken=token;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reloadAll]; }
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; [self updateHeader]; }
- (void)dealloc { if(self.licenseToken)notify_cancel(self.licenseToken); }
@end
