#import "../Shared.h"
@interface QFSettings : UITableViewController <UISearchBarDelegate>
@property(nonatomic,strong) NSMutableDictionary *config;
@property(nonatomic) NSInteger folder;
@property(nonatomic,strong) NSArray *catalog;
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,strong) NSArray *filtered;
@property(nonatomic,weak) UIStackView *pickerStack;
@property(nonatomic,weak) UILabel *noResults;
@end
@implementation QFSettings
- (instancetype)initWithFolder:(NSInteger)folder { if((self=[super initWithStyle:UITableViewStyleInsetGrouped])) _folder=folder; return self; }
- (void)viewDidLoad { [super viewDidLoad]; self.title=self.folder<0?@"QuickFloat Folders":@"Edit Folder"; self.navigationItem.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeAutomatic;
 if(self.folder>=0) { self.navigationItem.rightBarButtonItem=self.editButtonItem; }
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; self.config=QFRead(); if(self.folder>=0)self.title=self.config[@"folders"][self.folder][@"name"]; [self.tableView reloadData]; }
- (void)save { if(!QFWrite(self.config)) { UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Could not save" message:@"The shared preferences file is not writable." preferredStyle:UIAlertControllerStyleAlert]; [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]]; [self presentViewController:a animated:YES completion:nil]; } }
- (NSArray *)selected { return self.config[@"folders"][self.folder][@"apps"]; }
- (void)replaceFolderKey:(NSString *)key value:(id)value { NSMutableArray *folders=[self.config[@"folders"] mutableCopy]; NSMutableDictionary *f=[folders[self.folder] mutableCopy]; f[key]=value; folders[self.folder]=f; self.config[@"folders"]=folders; [self save]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return self.folder<0?3:2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.folder<0?(s==0?2:s==1?3:6):(s==0?1:self.selected.count+1); }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return self.folder<0?@[@"General",@"Tap gestures",@"Appearance"][s]:@[@"Folder name",@"Favorite apps"][s]; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s { if(self.folder<0&&s==1)return @"Hold to tuck the button into an edge. Swipe inward or tap the hidden edge to reveal. Tap outside a folder to close it."; if(self.folder<0&&s==2)return @"Hidden button shows 5–6% of its circle. Changes apply immediately. Reset Floating Button restores a hidden or misplaced icon."; return nil; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)i {
 UITableViewCell *c=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil]; c.selectionStyle=UITableViewCellSelectionStyleDefault;
 if(self.folder<0) {
 if(i.section==0) { NSString *key=i.row?@"haptic":@"enabled"; c.textLabel.text=i.row?@"Haptic feedback":@"Enable tweak"; UISwitch *sw=[UISwitch new]; sw.on=[self.config[key] boolValue]; sw.accessibilityIdentifier=key; [sw addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged]; c.accessoryView=sw; c.selectionStyle=UITableViewCellSelectionStyleNone; }
 if(i.section==1) { c.textLabel.text=self.config[@"folders"][i.row][@"name"]; c.detailTextLabel.text=@[@"Single tap",@"Double tap",@"Triple tap"][i.row]; c.accessoryType=UITableViewCellAccessoryDisclosureIndicator; c.imageView.image=[UIImage systemImageNamed:@"folder.fill"]; }
 if(i.section==2 && i.row==5) { c.textLabel.text=@"Auto-hide"; double seconds=[self.config[@"autoHide"] doubleValue]; c.detailTextLabel.text=seconds>0?[NSString stringWithFormat:@"%.0f sec",seconds]:@"Off"; c.accessoryType=UITableViewCellAccessoryDisclosureIndicator; }
 else if(i.section==2 && i.row==4) { c.textLabel.text=@"Reset Floating Button"; c.textLabel.textColor=UIColor.systemBlueColor; }
 else if(i.section==2) { c.textLabel.text=@[@"Hide edge",@"Button size",@"Button opacity",@"Visible edge"][i.row]; c.detailTextLabel.text=i.row==0?self.config[@"side"]:i.row==1?[NSString stringWithFormat:@"%@ pt",self.config[@"size"]]:[NSString stringWithFormat:@"%.0f%%",[self.config[i.row==2?@"opacity":@"edge"] doubleValue]*100]; c.accessoryType=UITableViewCellAccessoryDisclosureIndicator; }
 } else if(i.section==0) { c.textLabel.text=self.config[@"folders"][self.folder][@"name"]; c.accessoryType=UITableViewCellAccessoryDisclosureIndicator; }
 else if(i.row<self.selected.count) { NSString *bid=self.selected[i.row]; c.textLabel.text=QFName(bid); c.imageView.image=QFIcon(bid); c.detailTextLabel.text=@" "; }
 else { c.textLabel.text=@"Add app"; c.textLabel.textColor=UIColor.systemBlueColor; c.imageView.image=[UIImage systemImageNamed:@"plus.circle.fill"]; }
 return c;
}
- (void)toggle:(UISwitch *)s { self.config[s.accessibilityIdentifier]=@(s.on); [self save]; }
- (void)choose:(NSString *)title key:(NSString *)key values:(NSArray *)values labels:(NSArray *)labels {
 UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
 for(NSUInteger i=0;i<values.count;i++) [a addAction:[UIAlertAction actionWithTitle:labels[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){self.config[key]=values[i]; [self save]; [self.tableView reloadData];}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]]; [self presentViewController:a animated:YES completion:nil];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)i {
 [t deselectRowAtIndexPath:i animated:YES];
 if(self.folder<0) {
 if(i.section==1) [self.navigationController pushViewController:[[QFSettings alloc] initWithFolder:i.row] animated:YES];
 if(i.section==2) {
 if(i.row==0)[self choose:@"Hide edge" key:@"side" values:@[@"Nearest",@"Left",@"Right"] labels:@[@"Nearest",@"Left",@"Right"]];
 if(i.row==1)[self choose:@"Button size" key:@"size" values:@[@40,@48,@54,@62,@72] labels:@[@"40 pt",@"48 pt",@"54 pt",@"62 pt",@"72 pt"]];
 if(i.row==2)[self choose:@"Opacity" key:@"opacity" values:@[@.4,@.6,@.75,@.9,@1] labels:@[@"40%",@"60%",@"75%",@"90%",@"100%"]];
 if(i.row==3)[self choose:@"Visible edge" key:@"edge" values:@[@.05,@.06] labels:@[@"5%",@"6%"]];
 if(i.row==4) { notify_post("com.nextsolution.quickfloatfolders.reset-position"); }
 if(i.row==5)[self choose:@"Auto-hide" key:@"autoHide" values:@[@0,@3,@5] labels:@[@"Off",@"3 seconds",@"5 seconds"]];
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
