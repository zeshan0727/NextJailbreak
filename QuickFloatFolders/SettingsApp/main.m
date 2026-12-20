#import "../Shared.h"
#import "NexaKeychain.h"
#import "../License.h"
#import <QuartzCore/QuartzCore.h>
@interface QFControlPicker : UITableViewController <UISearchResultsUpdating>
@property(nonatomic,strong) NSArray *catalog;
@property(nonatomic,strong) NSArray *filtered;
@property(nonatomic,strong) NSMutableDictionary *config;
@end
@implementation QFControlPicker
- (void)viewDidLoad { [super viewDidLoad]; self.title=@"Control Center"; self.config=QFRead();self.catalog=QFControlCatalog();self.filtered=self.catalog; UISearchController *search=[[UISearchController alloc]initWithSearchResultsController:nil];search.obscuresBackgroundDuringPresentation=NO;search.searchResultsUpdater=self;search.searchBar.placeholder=@"Search controls";self.navigationItem.searchController=search;self.definesPresentationContext=YES; }
- (void)updateSearchResultsForSearchController:(UISearchController *)sc { NSString *q=sc.searchBar.text?:@""; NSMutableArray *a=[NSMutableArray new]; for(NSDictionary *d in self.catalog)if(!q.length||[d[@"name"] localizedCaseInsensitiveContainsString:q]||[d[@"key"] localizedCaseInsensitiveContainsString:q])[a addObject:d];self.filtered=a;[self.tableView reloadData]; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {return self.filtered.count;}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {return @"Native modules are discovered from installed bundles. Direct controls run in QuickFloat; other modules open the native Control Center. Availability depends on iOS and installed tweaks.";}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)i {NSDictionary *d=self.filtered[i.row];UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];c.textLabel.text=d[@"name"];c.detailTextLabel.text=[d[@"direct"] boolValue]?@"Direct control":@"Native Control Center";c.imageView.image=[UIImage systemImageNamed:d[@"icon"]];c.imageView.tintColor=QFAccent(self.config);c.accessoryType=[self.config[@"controls"] containsObject:d[@"key"]]?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;return c;}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)i { [t deselectRowAtIndexPath:i animated:YES];self.config=QFRead();NSMutableArray *a=[self.config[@"controls"] mutableCopy]?:[NSMutableArray new];NSString *key=self.filtered[i.row][@"key"];if([a containsObject:key])[a removeObject:key];else[a addObject:key];self.config[@"controls"]=a;if(QFWrite(self.config))[t reloadRowsAtIndexPaths:@[i] withRowAnimation:UITableViewRowAnimationNone]; }
@end
@interface QFSettings : UITableViewController <UISearchBarDelegate>
@property(nonatomic,strong) NSMutableDictionary *config;
@property(nonatomic) NSInteger folder;
@property(nonatomic,strong) NSArray *catalog;
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,strong) NSArray *filtered;
@property(nonatomic,weak) UIStackView *pickerStack;
@property(nonatomic,weak) UILabel *noResults;
@property(nonatomic,copy) NSArray<NSString *> *kinds;
@property(nonatomic) BOOL licenseActive;
@property(nonatomic) BOOL checking;
@end
@implementation QFSettings
- (instancetype)initWithFolder:(NSInteger)folder { if((self=[super initWithStyle:UITableViewStyleInsetGrouped])) _folder=folder; return self; }
- (void)viewDidLoad { [super viewDidLoad]; self.title=self.folder<0?@"QuickFloat Folders":@"Edit Folder"; self.navigationItem.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeAutomatic;
 if(self.folder>=0) { self.navigationItem.rightBarButtonItem=self.editButtonItem; }
 else [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appBecameActive) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)reloadAll { self.licenseActive=QFLStoredActive(); self.kinds=self.folder>=0?@[@"name",@"apps"]:(self.licenseActive?@[@"license",@"general",@"folders",@"appearance",@"cc",@"lens"]:@[@"license"]); [self buildHero]; [self.tableView reloadData]; }
// Returning from PayPal: re-check quietly so a finished activation shows up without extra taps.
- (void)appBecameActive { self.config=QFRead(); if(!QFLStoredActive()&&NSDate.date.timeIntervalSince1970-QFLLastCheck()>20)[self checkActivation:NO]; else [self reloadAll]; }
- (NSArray<NSString *> *)licenseRows { return self.licenseActive?@[@"status",@"device",@"check"]:@[@"status",@"device",@"buy",@"check"]; }
- (NSInteger)legacySection:(NSInteger)section { if(self.folder>=0)return section; return (NSInteger)[@[@"general",@"folders",@"appearance",@"cc",@"lens"] indexOfObject:self.kinds[section]]; }
- (BOOL)isLicenseSection:(NSInteger)section { return self.folder<0&&section<(NSInteger)self.kinds.count&&[self.kinds[section] isEqual:@"license"]; }
- (void)showMessage:(NSString *)title text:(NSString *)text { UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert]; [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]]; [self presentViewController:a animated:YES completion:nil]; }
- (void)checkActivation:(BOOL)interactive {
 if(self.checking)return; self.checking=YES; [self.tableView reloadData];
 QFLCheck(^(BOOL active,NSError *error){
 self.checking=NO; [self reloadAll];
 if(!interactive)return;
 if(error)[self showMessage:@"Couldn't check activation" text:error.localizedDescription];
 else if(active)[self showMessage:@"QuickFloat is activated" text:@"Thank you! Everything is unlocked on this iPhone."];
 else [self showMessage:@"Not activated yet" text:@"If you just paid, activation is automatic and usually takes up to 30 minutes (PayPal can take up to 3 hours). Your Device ID is attached to the payment."];
 });
}
- (UITableViewCell *)licenseCell:(NSInteger)row {
 NSString *key=self.licenseRows[row]; UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:[key isEqual:@"device"]?UITableViewCellStyleSubtitle:UITableViewCellStyleValue1 reuseIdentifier:nil];
 UIColor *state=self.licenseActive?UIColor.systemGreenColor:UIColor.systemOrangeColor;
 if([key isEqual:@"status"]){c.textLabel.text=@"Status";c.detailTextLabel.text=self.licenseActive?@"Activated":@"Not activated";c.detailTextLabel.textColor=state;c.imageView.image=[UIImage systemImageNamed:self.licenseActive?@"checkmark.seal.fill":@"lock.fill"];c.imageView.tintColor=state;c.selectionStyle=UITableViewCellSelectionStyleNone;}
 else if([key isEqual:@"device"]){NSString *d=QFLDeviceID();c.textLabel.text=@"Device ID";c.detailTextLabel.text=d.length?d:@"Not available yet. Respring, then reopen QuickFloat.";c.detailTextLabel.font=[UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];c.detailTextLabel.adjustsFontSizeToFitWidth=YES;c.imageView.image=[UIImage systemImageNamed:@"iphone"];c.imageView.tintColor=QFAccent(self.config);if(d.length){UIImageView *copyIcon=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"doc.on.doc"]];copyIcon.tintColor=UIColor.secondaryLabelColor;c.accessoryView=copyIcon;}}
 else if([key isEqual:@"buy"]){c.textLabel.text=[NSString stringWithFormat:@"Buy License — %@",QFLPriceText];c.textLabel.font=[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];c.textLabel.textColor=QFAccent(self.config);c.imageView.image=[UIImage systemImageNamed:@"cart.fill"];c.imageView.tintColor=QFAccent(self.config);c.detailTextLabel.text=@"PayPal";}
 else {c.textLabel.text=self.checking?@"Checking…":@"Check Activation";c.textLabel.textColor=UIColor.systemBlueColor;c.imageView.image=[UIImage systemImageNamed:@"arrow.clockwise"];if(self.checking){UIActivityIndicatorView *spin=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];[spin startAnimating];c.accessoryView=spin;}}
 return c;
}
- (void)selectLicenseRow:(NSInteger)row {
 NSString *key=self.licenseRows[row];
 if([key isEqual:@"device"]){NSString *d=QFLDeviceID();if(d.length){UIPasteboard.generalPasteboard.string=d;[self showMessage:@"Device ID copied" text:d];}}
 else if([key isEqual:@"buy"]){if(!QFLDeviceID().length){[self showMessage:@"Device ID not ready" text:@"Respring, then reopen QuickFloat to buy the license."];return;}[UIApplication.sharedApplication openURL:QFLPurchaseURL() options:@{} completionHandler:nil];}
 else if([key isEqual:@"check"])[self checkActivation:YES];
}
- (void)buildHero { if(self.folder>=0)return; CGFloat width=MAX(280,self.tableView.bounds.size.width); UIView *host=[[UIView alloc]initWithFrame:CGRectMake(0,0,width,158)];UIView *card=[[UIView alloc]initWithFrame:CGRectMake(16,4,width-32,146)];card.layer.cornerRadius=25;card.clipsToBounds=YES;[host addSubview:card]; CAGradientLayer *gradient=[CAGradientLayer layer];gradient.frame=card.bounds;gradient.colors=@[(id)[UIColor colorWithRed:.20 green:.43 blue:1 alpha:1].CGColor,(id)QFAccent(self.config).CGColor,(id)[UIColor colorWithRed:1 green:.40 blue:.65 alpha:1].CGColor];gradient.startPoint=CGPointMake(0,0);gradient.endPoint=CGPointMake(1,1);[card.layer addSublayer:gradient];UIImageView *icon=[[UIImageView alloc]initWithImage:[UIImage imageNamed:@"AppIcon60"]?:[UIImage systemImageNamed:@"square.grid.2x2.fill"]];icon.frame=CGRectMake(16,24,66,66);icon.tintColor=UIColor.whiteColor;icon.layer.cornerRadius=16;icon.clipsToBounds=YES;[card addSubview:icon];UILabel *title=[[UILabel alloc]initWithFrame:CGRectMake(96,22,card.bounds.size.width-110,30)];title.text=@"QuickFloat";title.textColor=UIColor.whiteColor;title.font=[UIFont systemFontOfSize:25 weight:UIFontWeightBold];[card addSubview:title];UILabel *sub=[[UILabel alloc]initWithFrame:CGRectMake(96,53,card.bounds.size.width-110,44)];sub.numberOfLines=2;sub.text=@"Your apps. Your controls.\nAlways within reach.";sub.font=[UIFont systemFontOfSize:13 weight:UIFontWeightMedium];sub.textColor=UIColor.whiteColor;[card addSubview:sub];UILabel *ver=[[UILabel alloc]initWithFrame:CGRectMake(16,112,card.bounds.size.width-32,22)];ver.text=self.licenseActive?@"v1.2.0  •  RootHide  •  Activated":@"v1.2.0  •  RootHide";ver.textColor=UIColor.whiteColor;ver.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];[card addSubview:ver];self.tableView.tableHeaderView=host;self.view.tintColor=QFAccent(self.config); }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; self.config=QFRead(); if(self.folder>=0)self.title=self.config[@"folders"][self.folder][@"name"]; [self reloadAll]; }
- (void)save { if(!QFWrite(self.config)) { UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Could not save" message:@"The shared preferences file is not writable." preferredStyle:UIAlertControllerStyleAlert]; [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]]; [self presentViewController:a animated:YES completion:nil]; } }
- (NSArray *)selected { return self.config[@"folders"][self.folder][@"apps"]; }
- (void)replaceFolderKey:(NSString *)key value:(id)value { NSMutableArray *folders=[self.config[@"folders"] mutableCopy]; NSMutableDictionary *f=[folders[self.folder] mutableCopy]; f[key]=value; folders[self.folder]=f; self.config[@"folders"]=folders; [self save]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return (NSInteger)self.kinds.count; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return [self isLicenseSection:s]?(NSInteger)self.licenseRows.count:[self legacyRows:t section:[self legacySection:s]]; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return [self isLicenseSection:s]?@"Activation":[self legacyHeader:[self legacySection:s]]; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
 if([self isLicenseSection:s])return self.licenseActive?@"Thank you! QuickFloat is activated on this iPhone.":[NSString stringWithFormat:@"QuickFloat Folders is a one-time %@ license for this iPhone. Tap Buy License, pay with PayPal and QuickFloat activates automatically, usually within 30 minutes. Your Device ID is attached to the payment, so there is nothing to send.",QFLPriceText];
 return [self legacyFooter:t section:[self legacySection:s]];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)i { return [self isLicenseSection:i.section]?[self licenseCell:i.row]:[self legacyCell:t index:[NSIndexPath indexPathForRow:i.row inSection:[self legacySection:i.section]]]; }
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)i { [t deselectRowAtIndexPath:i animated:YES]; if([self isLicenseSection:i.section]){[self selectLicenseRow:i.row];return;} [self legacySelect:t index:[NSIndexPath indexPathForRow:i.row inSection:[self legacySection:i.section]]]; }
- (NSInteger)legacyRows:(UITableView *)t section:(NSInteger)s { return self.folder<0?(s==0?2:s==1?3:s==2?7:1):(s==0?1:self.selected.count+1); }
- (NSString *)legacyHeader:(NSInteger)s { return self.folder<0?@[@"General",@"Favorite folders",@"Appearance & behavior",@"Control Center",@"Nexa Lens"][s]:@[@"Folder name",@"Favorite apps"][s]; }
- (NSString *)legacyFooter:(UITableView *)t section:(NSInteger)s { if(self.folder<0&&s==1)return @"Tap or swipe inward on the sidebar to open QuickFloat directly. Swipe left or right on the apps to switch pages, or tap a tab. Drag the title bar to move, drag the corner to resize, or swipe the top handle down to collapse into the edge."; if(self.folder<0&&s==2)return @"Both sidebars can be positioned independently: hold for a moment, then drag up or down and release. Tap or swipe inward to open. Only the visible strips and a 2-point margin accept touches. Reset Layout resets both positions and widget size."; return nil; }
- (UITableViewCell *)legacyCell:(UITableView *)t index:(NSIndexPath *)i {
 UITableViewCell *c=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil]; c.selectionStyle=UITableViewCellSelectionStyleDefault;
 if(self.folder<0) {
 if(i.section==0) { NSString *key=i.row?@"haptic":@"enabled"; c.textLabel.text=i.row?@"Haptic feedback":@"Enable tweak"; UISwitch *sw=[UISwitch new]; sw.on=[self.config[key] boolValue]; sw.accessibilityIdentifier=key; [sw addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged]; c.accessoryView=sw; c.selectionStyle=UITableViewCellSelectionStyleNone; }
 if(i.section==1) { c.textLabel.text=self.config[@"folders"][i.row][@"name"]; c.detailTextLabel.text=[NSString stringWithFormat:@"Tab %ld",(long)i.row+1]; c.accessoryType=UITableViewCellAccessoryDisclosureIndicator; c.imageView.image=[UIImage systemImageNamed:@"folder.fill"]; }
 if(i.section==4){c.textLabel.text=@"API key and model";c.detailTextLabel.text=NLKey(NULL).length?@"Saved":@"Not set";c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;}
 if(i.section==3){c.textLabel.text=@"Choose CC controls";c.detailTextLabel.text=[NSString stringWithFormat:@"%lu selected",(unsigned long)[self.config[@"controls"] count]];c.imageView.image=[UIImage systemImageNamed:@"switch.2"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;}
 if(i.section==2 && i.row>=5){NSArray *keys=@[@"theme",@"accent"];NSArray *titles=@[@"Folder theme",@"Accent color"];NSArray *icons=@[@"square.stack",@"paintpalette"];NSInteger j=i.row-5;c.textLabel.text=titles[j];c.detailTextLabel.text=self.config[keys[j]];c.imageView.image=[UIImage systemImageNamed:icons[j]];c.imageView.tintColor=QFAccent(self.config);c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;}

 else if(i.section==2 && i.row==4) { c.textLabel.text=@"Reset Layout"; c.textLabel.textColor=UIColor.systemBlueColor; }
 else if(i.section==2) { c.textLabel.text=@[@"Sidebars",@"Sidebar size",@"Sidebar opacity",@"Visible edge"][i.row]; c.detailTextLabel.text=i.row==0?self.config[@"sidebarMode"]:i.row==1?[NSString stringWithFormat:@"%@ pt",self.config[@"size"]]:[NSString stringWithFormat:@"%.0f%%",[self.config[i.row==2?@"opacity":@"edge"] doubleValue]*100]; c.accessoryType=UITableViewCellAccessoryDisclosureIndicator; }
 } else if(i.section==0) { c.textLabel.text=self.config[@"folders"][self.folder][@"name"]; c.accessoryType=UITableViewCellAccessoryDisclosureIndicator; }
 else if(i.row<self.selected.count) { NSString *bid=self.selected[i.row]; c.textLabel.text=QFName(bid); c.imageView.image=QFIcon(bid); c.detailTextLabel.text=@" "; }
 else { c.textLabel.text=@"Add app"; c.textLabel.textColor=UIColor.systemBlueColor; c.imageView.image=[UIImage systemImageNamed:@"plus.circle.fill"]; }
 return c;
}
- (void)toggle:(UISwitch *)s { self.config[s.accessibilityIdentifier]=@(s.on); [self save]; }
- (void)choose:(NSString *)title key:(NSString *)key values:(NSArray *)values labels:(NSArray *)labels {
 UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
 for(NSUInteger i=0;i<values.count;i++) [a addAction:[UIAlertAction actionWithTitle:labels[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){self.config[key]=values[i]; [self save]; [self buildHero]; [self.tableView reloadData];}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]]; [self presentViewController:a animated:YES completion:nil];
}
- (void)legacySelect:(UITableView *)t index:(NSIndexPath *)i {
 if(self.folder<0) {
 if(i.section==4){
  UIAlertController*a=[UIAlertController alertControllerWithTitle:@"Nexa Lens API" message:@"Stored securely in the shared Keychain. Leave key blank to keep the existing key." preferredStyle:UIAlertControllerStyleAlert];
  [a addTextFieldWithConfigurationHandler:^(UITextField*f){f.placeholder=@"OpenAI API key";f.secureTextEntry=YES;f.autocorrectionType=UITextAutocorrectionTypeNo;f.autocapitalizationType=UITextAutocapitalizationTypeNone;}];
  [a addTextFieldWithConfigurationHandler:^(UITextField*f){f.placeholder=@"Model";f.text=NLModel()?:@"gpt-4o-mini";f.autocapitalizationType=UITextAutocapitalizationTypeNone;f.autocorrectionType=UITextAutocorrectionTypeNo;}];
  [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
  [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction*x){
   NSString*k=[a.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
   NSString*m=[a.textFields[1].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
   OSStatus e=errSecSuccess;
   if(!m.length||m.length>120||[m rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location!=NSNotFound)e=errSecParam;
   else if(k.length){e=NLSave(k);if(e==errSecSuccess&&![NLKey(NULL) isEqualToString:k])e=errSecDecode;}
   if(e==errSecSuccess){e=NLSaveModel(m);if(e==errSecSuccess&&![NLModel() isEqualToString:m])e=errSecDecode;}
   NSString*message=e==errSecSuccess?@"Configuration saved.": [NSString stringWithFormat:@"Could not save configuration (%d).",(int)e];
   UIAlertController*result=[UIAlertController alertControllerWithTitle:@"Nexa Lens" message:message preferredStyle:UIAlertControllerStyleAlert];
   [result addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
   [self presentViewController:result animated:YES completion:nil];[t reloadData];
  }]];
  [self presentViewController:a animated:YES completion:nil];return;
 }
 if(i.section==3){[self.navigationController pushViewController:[[QFControlPicker alloc]initWithStyle:UITableViewStyleInsetGrouped] animated:YES];return;}
 if(i.section==1) [self.navigationController pushViewController:[[QFSettings alloc] initWithFolder:i.row] animated:YES];
 if(i.section==2) {
 if(i.row==0)[self choose:@"Sidebars" key:@"sidebarMode" values:@[@"Both",@"Left",@"Right"] labels:@[@"Both sides",@"Left only",@"Right only"]];
 if(i.row==1)[self choose:@"Sidebar size" key:@"size" values:@[@40,@48,@54,@62,@72] labels:@[@"40 pt",@"48 pt",@"54 pt",@"62 pt",@"72 pt"]];
 if(i.row==2)[self choose:@"Opacity" key:@"opacity" values:@[@.4,@.6,@.75,@.9,@1] labels:@[@"40%",@"60%",@"75%",@"90%",@"100%"]];
 if(i.row==3)[self choose:@"Visible edge" key:@"edge" values:@[@.05,@.06] labels:@[@"5%",@"6%"]];
 if(i.row==4) { notify_post("com.nextsolution.quickfloatfolders.reset-position"); }
 if(i.row==5)[self choose:@"Folder theme" key:@"theme" values:@[@"Glass",@"Midnight"] labels:@[@"Glass",@"Midnight"]];
 if(i.row==6){NSArray *a=@[@"Violet",@"Blue",@"Teal",@"Pink",@"Orange",@"Graphite"];[self choose:@"Accent color" key:@"accent" values:a labels:a];}
 } return;
 }
 if(i.section==0) { UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Folder name" message:nil preferredStyle:UIAlertControllerStyleAlert]; [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.text=self.title;}]; [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]]; [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){NSString *n=[a.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; if(n.length){[self replaceFolderKey:@"name" value:n];self.title=n;[t reloadData];}}]]; [self presentViewController:a animated:YES completion:nil]; }
 else if(i.row==self.selected.count) [self addApp];
}
- (void)addApp {
 NSArray *all=QFGet(QFWorkspace(),@"allApplications"); if(![all isKindOfClass:NSArray.class])all=@[];
 NSMutableDictionary *apps=[NSMutableDictionary new]; for(id a in all){NSString *bid=QFGet(a,@"applicationIdentifier"); if(!bid.length)bid=QFGet(a,@"bundleIdentifier"); if(!bid.length||[self.selected containsObject:bid])continue; NSString *type=QFGet(a,@"applicationType"); if(type.length&&![type isEqual:@"User"]&&![type isEqual:@"System"])continue; id tags=QFGet(a,@"appTags"); if([tags respondsToSelector:@selector(containsObject:)]&&[tags containsObject:@"hidden"])continue; NSURL *url=QFGet(a,@"bundleURL"); if([url isKindOfClass:NSURL.class] && ![url.pathExtension.lowercaseString isEqual:@"app"])continue; NSString *name=QFName(bid); if([name isEqual:bid])continue; apps[bid]=name;}
 UIViewController *picker=[UIViewController new]; picker.title=@"Installed Apps"; picker.view.backgroundColor=UIColor.systemBackgroundColor;
 UISearchBar *bar=[UISearchBar new]; bar.placeholder=@"Search installed apps"; bar.delegate=self; bar.autocapitalizationType=UITextAutocapitalizationTypeNone; bar.autocorrectionType=UITextAutocorrectionTypeNo; bar.searchBarStyle=UISearchBarStyleMinimal; bar.translatesAutoresizingMaskIntoConstraints=NO; [picker.view addSubview:bar];
 UIScrollView *scroll=[UIScrollView new]; scroll.keyboardDismissMode=UIScrollViewKeyboardDismissModeInteractive; scroll.translatesAutoresizingMaskIntoConstraints=NO; [picker.view addSubview:scroll]; [NSLayoutConstraint activateConstraints:@[[bar.topAnchor constraintEqualToAnchor:picker.view.safeAreaLayoutGuide.topAnchor],[bar.leadingAnchor constraintEqualToAnchor:picker.view.leadingAnchor],[bar.trailingAnchor constraintEqualToAnchor:picker.view.trailingAnchor],[scroll.topAnchor constraintEqualToAnchor:bar.bottomAnchor],[scroll.bottomAnchor constraintEqualToAnchor:picker.view.keyboardLayoutGuide.topAnchor],[scroll.leadingAnchor constraintEqualToAnchor:picker.view.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:picker.view.trailingAnchor]]];
 UIStackView *stack=[UIStackView new]; stack.axis=UILayoutConstraintAxisVertical; stack.spacing=2; stack.translatesAutoresizingMaskIntoConstraints=NO; [scroll addSubview:stack]; [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],[stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],[stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],[stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor]]];
 UIButton *manual=[UIButton buttonWithType:UIButtonTypeSystem]; [manual setTitle:@"Enter bundle identifier manually" forState:UIControlStateNormal]; [manual.heightAnchor constraintEqualToConstant:50].active=YES; [manual addTarget:self action:@selector(manualApp) forControlEvents:UIControlEventTouchUpInside]; [stack addArrangedSubview:manual];
 NSArray *keys=[apps keysSortedByValueUsingComparator:^NSComparisonResult(NSString *a,NSString *b){return [a localizedCaseInsensitiveCompare:b];}];
 for(NSString *bid in keys) { UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; b.accessibilityIdentifier=bid; UIButtonConfiguration *cfg=[UIButtonConfiguration plainButtonConfiguration]; cfg.title=apps[bid]; cfg.image=QFIcon(bid); cfg.imagePadding=12; cfg.contentInsets=NSDirectionalEdgeInsetsMake(8,16,8,16); b.configuration=cfg; b.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeft; [b.heightAnchor constraintEqualToConstant:58].active=YES; [b addTarget:self action:@selector(pick:) forControlEvents:UIControlEventTouchUpInside]; [stack addArrangedSubview:b]; }
 UILabel *empty=[UILabel new]; empty.text=@"No matching apps"; empty.textColor=UIColor.secondaryLabelColor; empty.textAlignment=NSTextAlignmentCenter; [empty.heightAnchor constraintEqualToConstant:64].active=YES; empty.hidden=YES; [stack addArrangedSubview:empty]; self.pickerStack=stack; self.noResults=empty;
 [self.navigationController pushViewController:picker animated:YES];
}
- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text { NSString *query=[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; NSInteger matches=0; for(UIView *row in self.pickerStack.arrangedSubviews){ if(![row isKindOfClass:UIButton.class])continue; UIButton *button=(UIButton *)row; NSString *bid=button.accessibilityIdentifier; if(!bid.length)continue; NSString *name=button.configuration.title?:@""; BOOL match=!query.length||[name localizedCaseInsensitiveContainsString:query]||[bid localizedCaseInsensitiveContainsString:query]; button.hidden=!match; if(match)matches++; } self.noResults.hidden=matches>0||!query.length; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)bar { [bar resignFirstResponder]; }
- (void)append:(NSString *)bid { if(bid.length&&![self.selected containsObject:bid]) { NSMutableArray *a=[self.selected mutableCopy]; [a addObject:bid]; [self replaceFolderKey:@"apps" value:a]; } [self.navigationController popViewControllerAnimated:YES]; }
- (void)pick:(UIButton *)b { [self append:b.accessibilityIdentifier]; }
- (void)manualApp { UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Bundle identifier" message:@"Example: com.apple.mobilesafari" preferredStyle:UIAlertControllerStyleAlert]; [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.autocapitalizationType=UITextAutocapitalizationTypeNone;f.autocorrectionType=UITextAutocorrectionTypeNo;}]; [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]]; [a addAction:[UIAlertAction actionWithTitle:@"Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[self append:[a.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]];}]]; [self.navigationController.topViewController presentViewController:a animated:YES completion:nil]; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)i { return self.folder>=0&&i.section==1&&i.row<self.selected.count; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)i {return [self tableView:t canEditRowAtIndexPath:i];}
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to {return to.section==1&&to.row<self.selected.count?to:from;}
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {NSMutableArray *a=[self.selected mutableCopy];id v=a[from.row];[a removeObjectAtIndex:from.row];[a insertObject:v atIndex:to.row];[self replaceFolderKey:@"apps" value:a];}
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)s forRowAtIndexPath:(NSIndexPath *)i {if(s==UITableViewCellEditingStyleDelete&&[self tableView:t canEditRowAtIndexPath:i]){NSMutableArray *a=[self.selected mutableCopy];[a removeObjectAtIndex:i.row];[self replaceFolderKey:@"apps" value:a];[t reloadData];}}
@end
@interface QFApp : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation QFApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds]; UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:[[QFSettings alloc] initWithFolder:-1]]; nav.navigationBar.prefersLargeTitles=YES; self.window.rootViewController=nav; [self.window makeKeyAndVisible]; return YES;}
@end
int main(int argc,char **argv) { @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(QFApp.class)); } }
