#import <UIKit/UIKit.h>
#import <notify.h>
#import "../Shared.h"
@interface SettingsVC:UIViewController
@property(nonatomic,strong) UITextField*api;
@property(nonatomic,strong) UITextField*model;
@property(nonatomic,strong) UILabel*status;
@end
@implementation SettingsVC
-(UILabel*)label:(NSString*)s{UILabel*l=[UILabel new];l.text=s;l.numberOfLines=0;return l;}
-(void)change:(UISwitch*)s{NLSet(@[@"Enabled",@"Shake",@"Battery"][s.tag],@(s.on));notify_post("com.nextsolution.nexalens.changed");}
-(void)viewDidLoad{[super viewDidLoad];self.title=@"Nexa Lens";self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;UIScrollView*scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:scroll];UIStackView*stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=18;stack.translatesAutoresizingMaskIntoConstraints=NO;[scroll addSubview:stack];[NSLayoutConstraint activateConstraints:@[[scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],[scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:20],[stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-20],[stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-20]]];
[stack addArrangedSubview:[self label:@"RootHide Test 2 · 0.1.1\nRead AI sends a screenshot or copied text to OpenAI. Capture uses the normal screenshot flow."]];NSArray*t=@[@"Enable tweak",@"Shake device",@"Double-tap battery"],*k=@[@"Enabled",@"Shake",@"Battery"];for(NSUInteger i=0;i<t.count;i++){UISwitch*s=[UISwitch new];s.tag=i;s.on=[NLGet(k[i],i==1?@NO:@YES) boolValue];[s addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];UIStackView*r=[[UIStackView alloc]initWithArrangedSubviews:@[[self label:t[i]],s]];r.alignment=UIStackViewAlignmentCenter;[stack addArrangedSubview:r];}
[stack addArrangedSubview:[self label:@"Use a vision-capable model for screenshots. Volume-down hold is not implemented yet."]];[stack addArrangedSubview:[self label:@"OpenAI API key (Keychain)"]];self.api=[UITextField new];self.api.secureTextEntry=YES;self.api.borderStyle=UITextBorderStyleRoundedRect;self.api.placeholder=@"API key (blank keeps existing)";self.api.autocorrectionType=UITextAutocorrectionTypeNo;self.api.autocapitalizationType=UITextAutocapitalizationTypeNone;[stack addArrangedSubview:self.api];self.model=[UITextField new];self.model.borderStyle=UITextBorderStyleRoundedRect;self.model.text=NLGet(@"Model",@"gpt-4o-mini");[stack addArrangedSubview:self.model];self.status=[self label:@"Keychain status"];[stack addArrangedSubview:self.status];NSArray*buttons=@[@"Save configuration",@"Remove saved API key",@"Test floating terminal"];SEL selectors[]={@selector(save),@selector(remove),@selector(test)};for(NSUInteger i=0;i<buttons.count;i++){UIButton*b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:buttons[i] forState:UIControlStateNormal];[b addTarget:self action:selectors[i] forControlEvents:UIControlEventTouchUpInside];[stack addArrangedSubview:b];}[self refresh];}
-(void)refresh{OSStatus s;NSString*k=NLKey(&s);self.status.text=k.length?@"API key saved.":[NSString stringWithFormat:@"No readable key (%d).",(int)s];}
-(void)save{NSString*k=[self.api.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];if(self.model.text.length)NLSet(@"Model",self.model.text);if(k.length){OSStatus s=NLSave(k);if(s!=errSecSuccess){self.status.text=[NSString stringWithFormat:@"Keychain save failed (%d).",(int)s];return;}self.api.text=@"";}[self.view endEditing:YES];[self refresh];}
-(void)remove{NLSave(@"");self.api.text=@"";[self refresh];}
-(void)test{[self.view endEditing:YES];notify_post("com.nextsolution.nexalens.show");}
@end
@interface AppDelegate:UIResponder<UIApplicationDelegate>
@property(nonatomic,strong) UIWindow*window;
@end
@implementation AppDelegate
-(BOOL)application:(UIApplication*)a didFinishLaunchingWithOptions:(NSDictionary*)o{self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];self.window.rootViewController=[[UINavigationController alloc]initWithRootViewController:[SettingsVC new]];[self.window makeKeyAndVisible];return YES;}
@end
int main(int argc,char**argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(AppDelegate.class));}}
