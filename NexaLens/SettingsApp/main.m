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
[stack addArrangedSubview:[self label:@"RootHide Test 9 · 0.1.9\nRead AI extracts visible text in CPU mode and sends only text to OpenAI. No image upload. Auto Chat is an opt-in experimental session; use an empty WhatsApp composer with English keyboard open."]];NSArray*t=@[@"Enable tweak",@"Shake device",@"Double-tap battery"],*k=@[@"Enabled",@"Shake",@"Battery"];for(NSUInteger i=0;i<t.count;i++){UISwitch*s=[UISwitch new];s.tag=i;s.on=[NLGet(k[i],i==1?@NO:@YES) boolValue];[s addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];UIStackView*r=[[UIStackView alloc]initWithArrangedSubviews:@[[self label:t[i]],s]];r.alignment=UIStackViewAlignmentCenter;[stack addArrangedSubview:r];}
[stack addArrangedSubview:[self label:@"Volume-down hold: planned for next test."]];[stack addArrangedSubview:[self label:@"OpenAI API key (Keychain)"]];self.api=[UITextField new];self.api.secureTextEntry=YES;self.api.borderStyle=UITextBorderStyleRoundedRect;self.api.placeholder=@"API key (blank keeps existing)";self.api.autocorrectionType=UITextAutocorrectionTypeNo;self.api.autocapitalizationType=UITextAutocapitalizationTypeNone;[stack addArrangedSubview:self.api];self.model=[UITextField new];self.model.borderStyle=UITextBorderStyleRoundedRect;NSString*savedModel=NLModel();if(!savedModel.length){NSString*legacy=NLGet(@"Model",@"gpt-4o-mini");if([legacy isKindOfClass:NSString.class]&&legacy.length){NLSaveModel(legacy);savedModel=legacy;}}self.model.text=savedModel?:@"gpt-4o-mini";[stack addArrangedSubview:self.model];self.status=[self label:@"Keychain status"];[stack addArrangedSubview:self.status];NSArray*buttons=@[@"Save configuration",@"Test API connection",@"Remove saved API key",@"Test floating terminal"];SEL selectors[]={@selector(save),@selector(testAPI),@selector(remove),@selector(test)};for(NSUInteger i=0;i<buttons.count;i++){UIButton*b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:buttons[i] forState:UIControlStateNormal];[b addTarget:self action:selectors[i] forControlEvents:UIControlEventTouchUpInside];[stack addArrangedSubview:b];}[self refresh];}
-(void)refresh{
 OSStatus status=errSecSuccess;NSString*k=NLKey(&status);NSString*m=NLModel();
 if(k.length){
  self.api.placeholder=@"••••••••  Saved key (blank keeps it)";
  self.status.textColor=UIColor.systemGreenColor;
  self.status.text=m.length?[NSString stringWithFormat:@"API key saved and verified.\nModel: %@",m]:@"API key saved. Save the model to complete configuration.";
 }else{
  self.api.placeholder=@"Enter API key";
  self.status.textColor=UIColor.systemOrangeColor;
  self.status.text=[NSString stringWithFormat:@"No readable key (%d).",(int)status];
 }
}
-(void)save{
 NSString*k=[self.api.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 NSString*m=[self.model.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 if(!m.length||m.length>120||[m rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location!=NSNotFound){self.status.text=@"Enter a valid model ID.";return;}
 if(k.length){
  OSStatus status=NLSave(k);OSStatus verify=errSecSuccess;NSString*read=NLKey(&verify);
  if(status!=errSecSuccess||![read isEqualToString:k]){self.status.textColor=UIColor.systemRedColor;self.status.text=[NSString stringWithFormat:@"Keychain save/verify failed (%d / %d).",(int)status,(int)verify];return;}
  self.api.text=@"";
 }
 OSStatus status=NLSaveModel(m);
 if(status!=errSecSuccess||![NLModel() isEqualToString:m]){self.status.textColor=UIColor.systemRedColor;self.status.text=[NSString stringWithFormat:@"Model save failed (%d).",(int)status];return;}
 NLSet(@"Model",m);self.model.text=m;[self.view endEditing:YES];[self refresh];
}
-(void)testAPI{
 if(self.testing)return;
 [self.view endEditing:YES];self.testing=YES;self.status.textColor=UIColor.secondaryLabelColor;
 self.status.text=@"Testing saved OpenAI configuration…";
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  NSDictionary*r=NLPerformAPI(@"Respond with only the word OK.");
  dispatch_async(dispatch_get_main_queue(),^{
   self.testing=NO;
   if([r[@"kind"] isEqualToString:@"ok"]){self.status.textColor=UIColor.systemGreenColor;self.status.text=@"API connection successful. Saved key and model accepted.";}
   else{self.status.textColor=UIColor.systemRedColor;self.status.text=NLError(r);}
  });
 });
}
-(void)remove{
 OSStatus status=NLSave(@"");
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
