#import <UIKit/UIKit.h>
#import <notify.h>
#import "../API.h"
@interface SettingsVC:UIViewController
@property(nonatomic,strong) UITextField*api;
@property(nonatomic,strong) UITextField*model;
@property(nonatomic,strong) UILabel*status;
@property(nonatomic) BOOL testing;
@end
@implementation SettingsVC
-(UILabel*)label:(NSString*)s{UILabel*l=[UILabel new];l.text=s;l.numberOfLines=0;return l;}
-(void)change:(UISwitch*)s{NLSet(@[@"Enabled",@"Shake",@"Battery"][s.tag],@(s.on));notify_post("com.nextsolution.nexalens.changed");}
-(void)viewDidLoad{[super viewDidLoad];self.title=@"Nexa Lens";self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;UIScrollView*scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:scroll];UIStackView*stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=18;stack.translatesAutoresizingMaskIntoConstraints=NO;[scroll addSubview:stack];[NSLayoutConstraint activateConstraints:@[[scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],[scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:20],[stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-20],[stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-20]]];
[stack addArrangedSubview:[self label:@"RootHide Test 10 · 0.1.10\nScan Screen sends one downscaled screenshot to Claude (Anthropic) only when you tap it, and shows an organized report: apps and notification badges, notifications, widgets, wallpaper and visible text. The image is kept in memory only and is never saved. Auto Chat is an opt-in experimental session and sends text only."]];NSArray*t=@[@"Enable tweak",@"Shake device",@"Double-tap battery"],*k=@[@"Enabled",@"Shake",@"Battery"];for(NSUInteger i=0;i<t.count;i++){UISwitch*s=[UISwitch new];s.tag=i;s.on=[NLGet(k[i],i==1?@NO:@YES) boolValue];[s addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];UIStackView*r=[[UIStackView alloc]initWithArrangedSubviews:@[[self label:t[i]],s]];r.alignment=UIStackViewAlignmentCenter;[stack addArrangedSubview:r];}
[stack addArrangedSubview:[self label:@"Volume-down hold: planned for next test."]];[stack addArrangedSubview:[self label:@"Anthropic API key (Keychain)"]];self.api=[UITextField new];self.api.secureTextEntry=YES;self.api.borderStyle=UITextBorderStyleRoundedRect;self.api.placeholder=@"sk-ant-... (blank keeps existing)";self.api.autocorrectionType=UITextAutocorrectionTypeNo;self.api.autocapitalizationType=UITextAutocapitalizationTypeNone;[stack addArrangedSubview:self.api];self.model=[UITextField new];self.model.borderStyle=UITextBorderStyleRoundedRect;self.model.placeholder=NL_DEFAULT_MODEL;self.model.autocorrectionType=UITextAutocorrectionTypeNo;self.model.autocapitalizationType=UITextAutocapitalizationTypeNone;self.model.text=NLModel();[stack addArrangedSubview:self.model];self.status=[self label:@"Keychain status"];[stack addArrangedSubview:self.status];NSArray*buttons=@[@"Save configuration",@"Test API connection",@"Remove saved API key",@"Test floating terminal"];SEL selectors[]={@selector(save),@selector(testAPI),@selector(remove),@selector(test)};for(NSUInteger i=0;i<buttons.count;i++){UIButton*b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:buttons[i] forState:UIControlStateNormal];[b addTarget:self action:selectors[i] forControlEvents:UIControlEventTouchUpInside];[stack addArrangedSubview:b];}[self refresh];}
-(void)refresh{
 OSStatus status=errSecSuccess;NSString*k=NLKey(&status);NSString*m=NLModel();
 if(k.length){
  self.api.placeholder=@"••••••••  Saved key (blank keeps it)";
  self.status.textColor=UIColor.systemGreenColor;
  self.status.text=[NSString stringWithFormat:@"Anthropic API key saved and verified.\nModel: %@%@",m,NLModelSaved()?@"":@" (default)"];
 }else{
  self.api.placeholder=@"Enter API key";
  self.status.textColor=UIColor.systemOrangeColor;
  self.status.text=[NSString stringWithFormat:@"No Anthropic key saved (%d).%@",(int)status,NLLegacyOpenAIPresent()?@"\nAn old OpenAI key is still stored and is not used. Remove saved API key deletes it.":@""];
 }
}
-(void)save{
 NSString*k=[self.api.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 NSString*m=[self.model.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 if(!m.length||m.length>120||[m rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location!=NSNotFound){self.status.text=@"Enter a valid model ID.";return;}
 if(k.length&&![k hasPrefix:@"sk-ant-"]){self.status.textColor=UIColor.systemRedColor;self.status.text=@"That is not an Anthropic key (it should start with sk-ant-). Nothing saved.";return;}
 if(k.length){
  OSStatus status=NLSave(k);OSStatus verify=errSecSuccess;NSString*read=NLKey(&verify);
  if(status!=errSecSuccess||![read isEqualToString:k]){self.status.textColor=UIColor.systemRedColor;self.status.text=[NSString stringWithFormat:@"Keychain save/verify failed (%d / %d).",(int)status,(int)verify];return;}
  self.api.text=@"";
 }
 OSStatus status=NLSaveModel(m);
 if(status!=errSecSuccess||![NLModel() isEqualToString:m]){self.status.textColor=UIColor.systemRedColor;self.status.text=[NSString stringWithFormat:@"Model save failed (%d).",(int)status];return;}
 self.model.text=m;[self.view endEditing:YES];[self refresh];
}
-(void)testAPI{
 if(self.testing)return;
 [self.view endEditing:YES];self.testing=YES;self.status.textColor=UIColor.secondaryLabelColor;
 self.status.text=@"Testing saved Claude configuration…";
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  NSDictionary*r=NLPerformText(@"Respond with only the word OK.");
  dispatch_async(dispatch_get_main_queue(),^{
   self.testing=NO;
   if([r[@"kind"] isEqualToString:@"ok"]){self.status.textColor=UIColor.systemGreenColor;self.status.text=@"Claude API connection successful. Saved key and model accepted.";}
   else{self.status.textColor=UIColor.systemRedColor;self.status.text=NLError(r);}
  });
 });
}
-(void)remove{
 OSStatus status=NLSave(@"");
 OSStatus legacy=NLRemoveLegacyOpenAI();
 if(status==errSecSuccess)status=legacy;
 if(status!=errSecSuccess){self.status.textColor=UIColor.systemRedColor;self.status.text=[NSString stringWithFormat:@"Key removal failed (%d).",(int)status];return;}
 self.api.text=@"";[self refresh];
}
-(void)test{[self.view endEditing:YES];notify_post("com.nextsolution.nexalens.show");}
@end
@interface AppDelegate:UIResponder<UIApplicationDelegate>
@property(nonatomic,strong) UIWindow*window;
@end
@implementation AppDelegate
-(BOOL)application:(UIApplication*)a didFinishLaunchingWithOptions:(NSDictionary*)o{self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];self.window.rootViewController=[[UINavigationController alloc]initWithRootViewController:[SettingsVC new]];[self.window makeKeyAndVisible];return YES;}
@end
int main(int argc,char**argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(AppDelegate.class));}}
