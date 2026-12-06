#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
static NSString *const path=@"/var/mobile/Library/Preferences/com.nextjailbreak.screenshotframe.plist";
@interface SFRootController : PSListController
@end
static UITableView *SFTable(UIView *v){
 if([v isKindOfClass:UITableView.class])return (UITableView *)v;
 for(UIView *child in v.subviews){UITableView *table=SFTable(child);if(table)return table;}return nil;
}
@implementation SFRootController
- (void)viewDidAppear:(BOOL)animated {
 [super viewDidAppear:animated];
 self.title=@"ScreenshotFrame";
 UITableView *table=SFTable(self.view);
 if(!table||table.tableHeaderView.tag==2716)return;
 CGFloat width=MAX(320,table.bounds.size.width);
 UIView *header=[[UIView alloc] initWithFrame:CGRectMake(0,0,width,152)];header.tag=2716;
 UIView *card=[[UIView alloc] initWithFrame:CGRectMake(16,12,width-32,128)];card.autoresizingMask=UIViewAutoresizingFlexibleWidth;card.layer.cornerRadius=24;card.clipsToBounds=YES;
 CAGradientLayer *gradient=[CAGradientLayer layer];gradient.frame=card.bounds;gradient.colors=@[(id)[UIColor colorWithRed:.16 green:.12 blue:.29 alpha:1].CGColor,(id)[UIColor colorWithRed:.35 green:.20 blue:.63 alpha:1].CGColor];gradient.startPoint=CGPointZero;gradient.endPoint=CGPointMake(1,1);[card.layer insertSublayer:gradient atIndex:0];
 UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"iphone"]];icon.frame=CGRectMake(20,30,48,56);icon.contentMode=UIViewContentModeScaleAspectFit;icon.tintColor=UIColor.whiteColor;[card addSubview:icon];
 UILabel *title=[[UILabel alloc] initWithFrame:CGRectMake(82,26,card.bounds.size.width-94,32)];title.autoresizingMask=UIViewAutoresizingFlexibleWidth;title.text=@"ScreenshotFrame";title.font=[UIFont systemFontOfSize:23 weight:UIFontWeightBold];title.adjustsFontSizeToFitWidth=YES;title.textColor=UIColor.whiteColor;[card addSubview:title];
 UILabel *subtitle=[[UILabel alloc] initWithFrame:CGRectMake(83,59,card.bounds.size.width-94,24)];subtitle.autoresizingMask=UIViewAutoresizingFlexibleWidth;subtitle.text=@"Photos & screen recordings";subtitle.font=[UIFont systemFontOfSize:13 weight:UIFontWeightMedium];subtitle.textColor=[UIColor colorWithWhite:1 alpha:.8];[card addSubview:subtitle];
 UILabel *brand=[[UILabel alloc] initWithFrame:CGRectMake(83,85,card.bounds.size.width-94,20)];brand.text=@"NEXT JAILBREAK  •  1.1.2";brand.font=[UIFont systemFontOfSize:10 weight:UIFontWeightSemibold];brand.textColor=[UIColor colorWithWhite:1 alpha:.65];[card addSubview:brand];
 [header addSubview:card];table.tableHeaderView=header;
}

- (NSArray *)specifiers {
 if(!_specifiers){
   @try { _specifiers=[self loadSpecifiersFromPlistName:@"Root" target:self]; }
   @catch(NSException *e){ NSLog(@"[ScreenshotFrame] Settings resource error: %@",e.reason); }
   if(!_specifiers.count){
     NSMutableArray *fallback=[NSMutableArray array];
     PSSpecifier *group=[PSSpecifier preferenceSpecifierNamed:@"Next Jailbreak • ScreenshotFrame" target:self set:NULL get:NULL detail:Nil cell:PSGroupCell edit:Nil];
     [fallback addObject:group];
     NSArray *switches=@[@[@"Enabled",@"enabled"],@[@"Frame Screenshots",@"screenshots"],@[@"Frame Screen Recordings",@"recordings"],@[@"Soft Shadow",@"shadow"]];
     for(NSArray *item in switches){
       PSSpecifier *s=[PSSpecifier preferenceSpecifierNamed:item[0] target:self set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:) detail:Nil cell:PSSwitchCell edit:Nil];
       [s setProperty:item[1] forKey:@"key"];[s setProperty:@YES forKey:@"default"];[fallback addObject:s];
     }
     NSArray *choices=@[
       @[@"Device Frame",@"model",@"14pm",@[@"iPhone 14 Pro Max",@"iPhone 14 Pro",@"iPhone 14",@"iPhone 14 Plus",@"iPhone 13",@"iPhone 13 mini",@"iPhone 13 Pro Max",@"iPhone 12",@"iPhone 12 Pro Max",@"iPhone 15 Pro Max",@"iPhone 15 Pro",@"iPhone 15",@"iPhone 15 Plus",@"iPhone 16 Pro Max",@"iPhone 16 Pro",@"iPhone 16",@"iPhone 16 Plus",@"iPhone SE (3rd generation)"],@[@"14pm",@"14p",@"14",@"14plus",@"13",@"13mini",@"13pm",@"12",@"12pm",@"15pm",@"15p",@"15",@"15plus",@"16pm",@"16p",@"16",@"16plus",@"se"]],
       @[@"Frame Colour",@"tone",@"purple",@[@"Deep Purple",@"Space Black",@"Silver",@"Gold",@"Blue",@"Natural Metal"],@[@"purple",@"black",@"silver",@"gold",@"blue",@"natural"]],
       @[@"Background",@"background",@"transparent",@[@"Transparent",@"White",@"Black",@"Dark Gradient"],@[@"transparent",@"white",@"black",@"gradient"]],
       @[@"Save Mode",@"outputMode",@"both",@[@"Keep Both",@"Framed Only"],@[@"both",@"framedOnly"]]
     ];
     Class detail=NSClassFromString(@"PSListItemsController");
     for(NSArray *item in choices){
       PSSpecifier *s=[PSSpecifier preferenceSpecifierNamed:item[0] target:self set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:) detail:detail cell:PSLinkListCell edit:Nil];
       [s setProperty:item[1] forKey:@"key"];[s setProperty:item[2] forKey:@"default"];
       [s setProperty:item[4] forKey:@"validValues"];[s setProperty:item[3] forKey:@"validTitles"];[fallback addObject:s];
     }
     _specifiers=[fallback copy];
   }
 }
 for(PSSpecifier *s in _specifiers){
 if([[s propertyForKey:@"id"] isEqual:@"videoStatus"]){
 NSDictionary *status=[NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.nextjailbreak.screenshotframe.status.plist"];
 [s setProperty:status[@"message"]?:@"Ready — take a new screen recording to test." forKey:@"footerText"];
 }
 }
 return _specifiers;
}
- (id)readPreferenceValue:(PSSpecifier *)s {
 NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:path];
 return d[[s propertyForKey:@"key"]]?:[s propertyForKey:@"default"];
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)s {
 NSString *key=[s propertyForKey:@"key"]; if(!key||!value)return;
 NSMutableDictionary *d=[[NSDictionary dictionaryWithContentsOfFile:path] mutableCopy]?:[NSMutableDictionary dictionary];
 d[key]=value;
 if(![d writeToFile:path atomically:YES]) {
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Settings not saved" message:@"Unable to write preferences. Check jailbreak settings permissions." preferredStyle:UIAlertControllerStyleAlert];
 [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
 [self presentViewController:alert animated:YES completion:nil];
 }
}
@end
