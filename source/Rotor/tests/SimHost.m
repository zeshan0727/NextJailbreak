// Runs the real Rotor screens in the iOS Simulator with sample apps, checks behaviour and holds still for a screenshot.
#import "../Rotor.h"

@interface RTSimContent : NSObject
@property(copy) NSString *title, *message;
@end
@implementation RTSimContent @end
@interface RTSimRequest : NSObject
@property(copy) NSString *notificationIdentifier, *sectionIdentifier; @property(strong) RTSimContent *content; @property(strong) NSDate *timestamp;
@end
@implementation RTSimRequest @end
@interface RTSimDockView : UIView
@end
@implementation RTSimDockView @end
@interface RTSimIconScrollView : UIView
@end
@implementation RTSimIconScrollView @end

@interface RTSimApp : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window; @property(nonatomic, strong) RTHome *home; @property(nonatomic) NSUInteger bad;
@end
@implementation RTSimApp
- (void)check:(BOOL)ok text:(NSString *)text { if (!ok) self.bad++; NSLog(@"SIMHOST %@ %@", ok ? @"ok  " : @"FAIL", text); }
- (id)ivar:(NSString *)name { return [self.home valueForKey:name]; }
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o {
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:@RT_DOMAIN]; for (NSString *k in @[@"sets", @"recents", @"leftHand", @"realIcons", @"enabled"]) RTSetPref(k, nil); [RTData.shared loadPrefs]; [RTData.shared setValue:nil forKey:@"sets"];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds]; UIViewController *host = [UIViewController new]; self.window.rootViewController = host; [self.window makeKeyAndVisible];
    UIView *dock = [[RTSimDockView alloc] initWithFrame:CGRectMake(0, 800, 430, 132)], *icons = [[RTSimIconScrollView alloc] initWithFrame:host.view.bounds]; [host.view addSubview:icons]; [host.view addSubview:dock];
    NSUInteger i = 0; for (NSArray *n in @[@[@"com.apple.mobilemail", @"3 unread", @""], @[@"net.whatsapp.WhatsApp", @"Family", @"2 chats waiting"], @[@"com.nextsolution.nexio", @"NextLock 1.2", @"ready to install"], @[@"com.nextsolution.nexabuild", @"Build passed", @"DEB ready"]]) {
        RTSimRequest *r = [RTSimRequest new]; r.notificationIdentifier = @(i++).stringValue; r.sectionIdentifier = n[0]; r.content = [RTSimContent new]; r.content.title = n[1]; r.content.message = [n[2] length] ? n[2] : nil; r.timestamp = [NSDate dateWithTimeIntervalSinceNow:-60.0 * (40 - 9 * i)];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [RTData.shared postRequest:r]; });
    }
    RTData.shared.changed = ^{ [self.home refresh]; };
    self.home = [RTHome new]; UIView *v = self.home.view; [host.view addSubview:v]; v.frame = host.view.bounds; [RTData.shared reloadApps]; [RTData.shared reloadReminders];
    RTHideStock(host.view, v, YES); [self check:dock.layer.mask && icons.layer.mask text:@"Apple's dock and icons are hidden"]; RTHideStock(host.view, v, NO); [self check:!dock.layer.mask && !icons.layer.mask text:@"and come back when Rotor is off"]; RTHideStock(host.view, v, YES);
    [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { [self.home tick]; }];
    NSString *scene = [NSUserDefaults.standardUserDefaults stringForKey:@"scene"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self.home scene:scene]; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self verify:scene]; NSLog(@"SIMHOST %@ %@", self.bad ? @"FAILED" : @"DONE", scene); });
    return YES;
}
- (void)verify:(NSString *)scene {
    RTData *d = RTData.shared; RTDial *dial = [self ivar:@"_dial"]; UIView *stage = [self ivar:@"_stage"]; CGRect screen = self.window.bounds;
    if ([scene isEqual:@"home"]) {
        [self check:d.apps.count > 30 text:@"apps loaded"]; [self check:[d set:0].count >= 10 text:@"favorites filled"]; [self check:[d set:1].count && [d set:2].count && [d set:3].count text:@"other sets filled"];
        [self check:d.notes.count == 4 && [d.notes.firstObject.title isEqual:@"NexaBuild"] text:@"notifications listed, newest first"]; [d removeRequest:({ RTSimRequest *r = [RTSimRequest new]; r.notificationIdentifier = @"0"; r.sectionIdentifier = @"com.apple.mobilemail"; r; })]; [self check:d.notes.count == 3 text:@"cleared notification goes away"];
        NSUInteger shown = 0, outside = 0; for (UIView *t in dial.subviews) if ([NSStringFromClass(t.class) isEqual:@"RTTile"] && !t.hidden) { shown++; CGPoint c = [t convertPoint:CGPointMake(35, 26) toView:self.window]; if (CGRectContainsPoint(screen, c)) { UIView *hit = [self.window hitTest:c withEvent:nil]; if (hit != dial && hit.superview != dial && ![hit isDescendantOfView:[self ivar:@"_hub"]]) outside++; } }
        [self check:shown >= 14 && !outside text:[NSString stringWithFormat:@"%lu tiles on screen, %lu can't be touched", (unsigned long)shown, (unsigned long)outside]];
        BOOL fav = [d isFavorite:@"com.apple.Music"]; [d toggleFavorite:@"com.apple.Music"]; [self check:[d isFavorite:@"com.apple.Music"] != fav text:@"star adds a favorite"]; [d toggleFavorite:@"com.apple.Music"];
    } else if ([scene isEqual:@"dev"]) [self check:dial.current == 1 && fabs(dial.angle + 90) < .1 text:[NSString stringWithFormat:@"dial rests on Dev at %.2f", dial.angle]];
    else if ([scene isEqual:@"all"]) { UITableView *t = [self ivar:@"_table"]; NSString *l = [self ivar:@"_letter"]; NSArray<RTApp *> *rows = [self ivar:@"_rows"]; NSIndexPath *top = [t indexPathForRowAtPoint:CGPointMake(20, t.contentOffset.y + 10)]; [self check:top && [rows[top.row].letter isEqual:l] text:[NSString stringWithFormat:@"letter %@ is at the top of the list", l]]; }
    else if ([scene isEqual:@"search"]) {
        UIView *bar = [self ivar:@"_bar"], *field = [self ivar:@"_field"]; CGFloat keyboard = [[self ivar:@"_keyboard"] doubleValue], bottom = CGRectGetMaxY(bar.frame); [self check:field.isFirstResponder text:@"search field is active"]; [self check:keyboard > 200 text:[NSString stringWithFormat:@"keyboard is up, %.0f high", keyboard]];
        [self check:fabs(stage.bounds.size.height - keyboard - 8 - bottom) < 1 text:@"search bar sits right on top of the keyboard"]; NSArray<RTApp *> *found = [self ivar:@"_found"]; [self check:found.count > 3 && [found[0].name.lowercaseString hasPrefix:@"ne"] text:[@"best match: " stringByAppendingString:found.firstObject.name ?: @"none"]];
    } else if ([scene isEqual:@"tools"]) [self check:CGRectGetMidX(((UIView *)[self ivar:@"_hub"]).frame) < 100 text:@"dial moved to the left hand"];
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"RTSimApp"); } }
