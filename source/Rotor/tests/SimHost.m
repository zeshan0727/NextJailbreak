// Runs the real Rotor screens in the iOS Simulator with sample apps, checks behaviour and saves a picture of every scene.
#import "../prefs/RTSettings.h"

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

static void RTSimDied(NSException *e) { NSLog(@"SIMHOST DIED %@\n%@", e, [e.callStackSymbols componentsJoinedByString:@"\n"]); }

@interface RTSimApp : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window; @property(nonatomic, strong) RTHome *home; @property(nonatomic, strong) UIViewController *page; @property(nonatomic) NSUInteger bad; @property(nonatomic, copy) NSString *out; @property(nonatomic, strong) NSMutableArray<NSString *> *left; @property(nonatomic, strong) UIView *dock, *icons;
@end
@implementation RTSimApp
- (void)check:(BOOL)ok text:(NSString *)text { if (!ok) self.bad++; NSLog(@"SIMHOST %@ %@", ok ? @"ok  " : @"FAIL", text); }
- (id)ivar:(NSString *)name { return [self.home valueForKey:name]; }
- (void)after:(double)s run:(dispatch_block_t)b { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), b); }
- (void)post:(NSArray *)n key:(NSString *)key ago:(double)minutes { RTSimRequest *r = [RTSimRequest new]; r.notificationIdentifier = key; r.sectionIdentifier = n[0]; r.content = [RTSimContent new]; r.content.title = n[1]; r.content.message = n[2]; r.timestamp = [NSDate dateWithTimeIntervalSinceNow:-60 * minutes]; [RTData.shared postRequest:r]; }
- (void)drop:(NSString *)bid key:(NSString *)key { RTSimRequest *r = [RTSimRequest new]; r.notificationIdentifier = key; r.sectionIdentifier = bid; [RTData.shared removeRequest:r]; }
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.out = [NSUserDefaults.standardUserDefaults stringForKey:@"out"]; for (NSString *k in @[@"sections", @"recents", @"leftHand", @"icons", @"enabled", @"theme", @"customColor", @"background", @"lockApps", @"locked", @"simBuy", @"indicators", @"missing", @"homeStyle", @"shelfOrder", @"hideStatusBar", @"simMobile", @"themeAuto", @"myColors", @"paper", @"met"]) RTSetPref(k, nil);
    RTSetPref(@"sets", @[@[@"com.apple.camera", @"com.apple.mobilesafari", @"net.whatsapp.WhatsApp", @"com.apple.mobilephone", @"com.apple.MobileSMS", @"com.apple.Maps", @"com.apple.mobileslideshow", @"com.apple.mobilemail", @"com.apple.mobilecal", @"com.nextsolution.nexabuild", @"com.nextsolution.nexio", @"com.apple.Preferences"], @[], @[], @[]]);     // favorites as test 1 saved them
    [RTData.shared loadPrefs]; NSSetUncaughtExceptionHandler(&RTSimDied); self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds]; self.window.rootViewController = [UIViewController new]; [self.window makeKeyAndVisible]; [RTData.shared reloadApps]; [RTData.shared reloadReminders];
    self.left = [@[@"home", @"clear", @"social", @"last", @"folder", @"gauge", @"all", @"delete", @"search", @"tools", @"left", @"edit", @"locked", @"round", @"original", @"settings", @"settings2", @"settings3", @"sections", @"indicators", @"replace", @"lockedapps", @"buy", @"shelf", @"shelfmobile", @"shelffolder", @"shelfall", @"shelfsearch", @"shelftools", @"shelfedit", @"shelffeed", @"shelfpage", @"shelfsettings", @"shelfsunset", @"shelfglass", @"shelfneon", @"shelfpastel", @"shelfcarbon", @"shelfdaylight", @"shelfmine", @"ringsunset", @"ringglass", @"ringneon", @"ringpastel", @"shelfsettings2", @"mycolors", @"ringfolder", @"ringall", @"fresh", @"new", @"shelffresh", @"shelfnew"] mutableCopy]; if (self.window.bounds.size.height < 700) self.left = [@[@"small", @"feed", @"smallall", @"smallsearch", @"shelfsmall"] mutableCopy]; NSString *only = [NSUserDefaults.standardUserDefaults stringForKey:@"only"]; if (only.length > 1) [self.left filterUsingPredicate:[NSPredicate predicateWithFormat:@"SELF IN %@", [only componentsSeparatedByString:@","]]];      // ci/scenes.txt: a short run
    [self after:1.5 run:^{ [self next]; }]; return YES;
}
- (void)next {
    NSString *scene = self.left.firstObject; if (!scene) { NSLog(@"SIMHOST %@", self.bad ? @"FAILED" : @"DONE"); return; }
    [self.left removeObjectAtIndex:0]; NSLog(@"SIMHOST scene %@", scene); [self build:scene];
    [self after:1 run:^{ [self start:scene]; [self after:[scene isEqual:@"locked"] ? 1 : 2 run:^{ [self verify:scene]; [self picture:scene]; [self after:.2 run:^{ [self next]; }]; }]; }];
}
- (void)picture:(NSString *)name { UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat new]; f.scale = 2; UIImage *i = [[[UIGraphicsImageRenderer alloc] initWithBounds:self.window.bounds format:f] imageWithActions:^(UIGraphicsImageRendererContext *x) { [self.window drawViewHierarchyInRect:self.window.bounds afterScreenUpdates:YES]; }]; [UIImageJPEGRepresentation(i, .88) writeToFile:[self.out stringByAppendingFormat:@"/%@.jpg", name] atomically:YES]; }
- (void)build:(NSString *)scene {
    NSDictionary *themes = @{ @"social": @"violet", @"last": @"mint", @"left": @"sky", @"edit": @"rose", @"locked": @"mono", @"round": @"lime", @"original": @"sand", @"sections": @"sky", @"shelffolder": @"sunset", @"shelfall": @"neon", @"shelfsearch": @"pastel", @"shelftools": @"sunset", @"shelffeed": @"carbon", @"shelfedit": @"daylight", @"shelfsettings": @"sunset", @"shelfsettings2": @"daylight", @"shelfpage": @"glass", @"mycolors": @"mine", @"shelffresh": @"daylight", @"shelfnew": @"sunset" }; NSString *style = nil; for (NSString *p in @[@"shelf", @"ring"]) if ([scene hasPrefix:p]) { NSString *s = [scene substringFromIndex:p.length]; if ([s isEqual:@"mine"]) style = s; for (NSArray *t in RTStyles()) if ([t[0] isEqual:s]) style = s; } RTSetPref(@"theme", style ?: themes[scene]); RTSetPref(@"background", [scene isEqual:@"original"] ? @"wallpaper" : [scene isEqual:@"round"] ? @"black" : nil); RTSetPref(@"leftHand", nil); RTSetPref(@"icons", [scene isEqual:@"round"] ? @1 : [scene isEqual:@"original"] ? @2 : nil);
    RTSetPref(@"lockApps", @([scene isEqual:@"locked"] || [scene isEqual:@"lockedapps"])); RTSetPref(@"locked", @[@"com.apple.mobilephone", @"com.apple.mobileslideshow"]); [RTData.shared loadPrefs]; if ([scene isEqual:@"folder"]) { RTSection *f = [RTData.shared makeSection:@"Travel" folder:YES]; for (NSString *b in @[@"com.apple.Maps", @"com.ubercab.UberClient", @"com.apple.weather", @"com.apple.mobilesafari", @"com.apple.mobileslideshow"]) [RTData.shared add:b to:f]; } RTLoadTheme(); [self.window endEditing:YES];
    BOOL shelf = [scene hasPrefix:@"shelf"]; RTSetPref(@"homeStyle", shelf ? @"shelves" : nil); RTSetPref(@"hideStatusBar", @(shelf)); RTSetPref(@"simMobile", @([scene isEqual:@"shelfmobile"])); RTSetPref(@"simBuy", @([scene isEqual:@"buy"])); RTSetPref(@"indicators", @[@"cpu", @"down", @"power", [scene isEqual:@"gauge"] ? @"health" : @"disk"]); [RTData.shared loadPrefs];
    if ([scene isEqual:@"shelffolder"]) { NSMutableArray *order = [RTData.shared.shelfKeys mutableCopy]; [order removeObject:RTFolderShelf]; [order insertObject:RTFolderShelf atIndex:1]; RTData.shared.shelfKeys = order; [RTData.shared loadPrefs]; } else if ([scene isEqual:@"shelfall"]) { RTSetPref(@"shelfOrder", nil); [RTData.shared loadPrefs]; }
    if ([scene isEqual:@"mycolors"]) { self.page = [RTColorsPage new]; self.page.title = @"My colors"; self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:self.page]; return; }
    if ([scene isEqual:@"shelfpage"]) { self.page = [RTShelfPage new]; self.page.title = @"Shelves"; self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:self.page]; return; }
    if ([scene hasPrefix:@"settings"] || [scene isEqual:@"buy"] || [scene hasPrefix:@"shelfsettings"]) { self.page = [RTSettings new]; self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:self.page]; return; }
    if ([scene isEqual:@"sections"]) { self.page = [RTSectionsPage new]; self.page.title = @"Sections"; self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:self.page]; return; }
    if ([scene isEqual:@"indicators"] || [scene isEqual:@"replace"]) { self.page = [RTIndicatorsPage new]; self.page.title = @"Indicators"; self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:self.page]; return; }
    if ([scene isEqual:@"lockedapps"]) { self.page = [RTLockedPage new]; self.page.title = @"Locked apps"; self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:self.page]; return; }
    [RTData.shared setValue:[NSMutableArray new] forKey:@"posted"]; NSUInteger i = 0;      // Settings leaves its own samples there
    for (NSArray *n in @[@[@"com.apple.mobilemail", @"3 unread", @""], @[@"net.whatsapp.WhatsApp", @"Family", @"2 chats waiting"], @[@"com.apple.mobileslideshow", @"New memory", @"Doha, December"], @[@"com.nextsolution.nexabuild", @"Build passed", @"DEB ready"]]) { [self post:n key:@(i).stringValue ago:40 - 9 * i]; i++; }
    UIViewController *host = [UIViewController new]; self.window.rootViewController = host; CAGradientLayer *paper = [CAGradientLayer layer]; paper.frame = self.window.bounds; paper.colors = @[(id)UIColor.systemTealColor.CGColor, (id)UIColor.systemIndigoColor.CGColor]; [host.view.layer addSublayer:paper];
    self.icons = [[RTSimIconScrollView alloc] initWithFrame:self.window.bounds]; self.dock = [[RTSimDockView alloc] initWithFrame:CGRectMake(0, 800, 430, 132)]; [host.view addSubview:self.icons]; [host.view addSubview:self.dock];
    self.home = [RTHome new]; __weak typeof(self) me = self; RTData.shared.changed = ^{ [me.home refresh]; }; RTData.shared.denied = ^{ [me.home toast:@"Unauthorized"]; }; [host.view addSubview:self.home.view]; self.home.view.frame = self.window.bounds; RTHideStock(host.view, self.home.view, YES); for (int i = 0; i < 28; i++) [self.home tick]; [self after:.6 run:^{ [me.home tick]; }];
}
- (void)start:(NSString *)scene {
    if ([scene isEqual:@"replace"]) { ((void (*)(id, SEL, NSString *))objc_msgSend)(self.page, NSSelectorFromString(@"add:"), @"gpu"); return; }
    if ([scene isEqual:@"mycolors"]) return; if ([scene isEqual:@"shelfsettings2"]) { [((UITableViewController *)self.page).tableView setContentOffset:CGPointMake(0, 640) animated:NO]; return; }
    if ([scene hasPrefix:@"settings"]) { UITableView *t = ((UITableViewController *)self.page).tableView; CGFloat max = t.contentSize.height - t.bounds.size.height + t.adjustedContentInset.bottom; if (![scene isEqual:@"settings"]) [t setContentOffset:CGPointMake(0, [scene isEqual:@"settings2"] ? 560 : max) animated:NO]; return; }
    if ([scene isEqual:@"clear"]) {      // what crashed test 1: every notification goes at once while the list is on screen
        for (int i = 0; i < 40; i++) [self post:@[@"net.whatsapp.WhatsApp", @"Chat", @"message"] key:[@"c" stringByAppendingFormat:@"%d", i] ago:i]; UITableView *t = [[self ivar:@"_feed"] valueForKey:@"_table"]; [t layoutIfNeeded]; [t setContentOffset:CGPointMake(0, 600) animated:NO]; [t layoutIfNeeded];
        void (^tell)(void) = RTData.shared.changed; RTData.shared.changed = nil; for (int i = 0; i < 40; i++) [self drop:@"net.whatsapp.WhatsApp" key:[@"c" stringByAppendingFormat:@"%d", i]]; for (RTNote *n in RTData.shared.notes) { NSArray *k = [n.key componentsSeparatedByString:@"|"]; [self drop:k[0] key:k[1]]; }
        [t setContentOffset:CGPointMake(0, 1200) animated:NO]; [t layoutIfNeeded]; [t setContentOffset:CGPointMake(0, 0) animated:NO]; [t layoutIfNeeded]; [t.dataSource tableView:t cellForRowAtIndexPath:[NSIndexPath indexPathForRow:30 inSection:0]]; [t.delegate tableView:t didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:43 inSection:0]];
        [self after:1 run:^{ RTData.shared.changed = tell; tell(); }]; return;
    }
    if ([scene isEqual:@"locked"]) { RTData.shared.sample = NO; [RTData.shared open:@"com.apple.mobilephone"]; [RTData.shared open:@"com.apple.mobilephone"]; RTData.shared.sample = YES; return; }
    if ([scene isEqual:@"delete"]) { [self.home scene:@"all"]; [self after:.6 run:^{ ((void (*)(id, SEL, id))objc_msgSend)(self.home, NSSelectorFromString(@"askAbout:"), [RTData.shared app:@"com.nextsolution.nexalens"]); }]; return; }
    if ([scene isEqual:@"shelfsettings"] || [scene isEqual:@"shelfpage"]) return; if ([scene hasPrefix:@"shelf"]) { NSString *s = [scene substringFromIndex:5]; [self.home scene:s.length && ![s isEqual:@"mobile"] ? s : @"home"]; return; } if ([scene hasPrefix:@"ring"]) { NSString *s = [scene substringFromIndex:4]; if ([s isEqual:@"folder"] || [s isEqual:@"all"]) [self.home scene:s]; return; }
    [self.home scene:[scene isEqual:@"smallall"] ? @"all" : [scene isEqual:@"smallsearch"] ? @"search" : scene];
}
- (NSUInteger)clash {        // names and icons that overlap on the rings
    NSMutableArray<NSValue *> *all = [NSMutableArray new]; NSUInteger bad = 0;
    for (id ring in [[self ivar:@"_dial"] valueForKey:@"_rings"]) for (UIView *t in [ring valueForKey:@"tiles"]) if (!t.hidden) { UIView *hole = [t valueForKey:@"hole"], *name = [t valueForKey:@"name"]; [all addObject:[NSValue valueWithCGRect:CGRectInset([hole convertRect:hole.bounds toView:self.window], 7, 7)]]; [all addObject:[NSValue valueWithCGRect:CGRectInset([name convertRect:name.bounds toView:self.window], 1, 1)]]; }
    for (NSUInteger a = 0; a < all.count; a++) for (NSUInteger b = a + 1; b < all.count; b++) bad += CGRectIntersectsRect(all[a].CGRectValue, all[b].CGRectValue); return bad;
}
- (void)covered:(UIView *)v scene:(NSString *)scene {      // a gradient over a button's icon hid it once
    if ([v isKindOfClass:UIButton.class] && ((UIButton *)v).currentImage && !v.hidden) { UIImageView *i = ((UIButton *)v).imageView; NSUInteger at = [v.layer.sublayers indexOfObject:i.layer]; for (NSUInteger n = 0; n < v.layer.sublayers.count; n++) { CALayer *l = v.layer.sublayers[n]; if ([l isKindOfClass:CAGradientLayer.class] && (l.zPosition > i.layer.zPosition || (l.zPosition == i.layer.zPosition && n > at))) [self check:NO text:[scene stringByAppendingFormat:@": the icon of %@ is covered", ((UIButton *)v).currentTitle ?: v.accessibilityLabel]]; } }
    for (UIView *s in v.subviews) [self covered:s scene:scene];
}
- (void)verify:(NSString *)scene {
    [self covered:self.window scene:scene];
    if ([scene hasSuffix:@"fresh"]) { UITableView *t = [self ivar:@"_table"]; NSArray<RTApp *> *f = RTData.shared.fresh; [self check:t.tableHeaderView && t.contentOffset.y == 0 && f.count == 5 && [f[0].name isEqual:@"Nexa Lens"] text:@"the newest of five new apps comes first, above A"]; [self check:[RTData.shared isUnopened:f[0]] text:@"a new app is marked"]; [RTData.shared performSelector:NSSelectorFromString(@"sawOpen:") withObject:f[0]]; [self check:![RTData.shared isUnopened:f[0]] && [RTData.shared isUnopened:f[1]] text:@"the mark goes away once it was opened"]; RTSetPref(@"met", nil); }
    if ([scene isEqual:@"new"] || [scene isEqual:@"shelfnew"]) { UITableView *t = [self ivar:@"_table"]; NSArray *g = [self ivar:@"_groups"]; [self check:!t.tableHeaderView && [g.firstObject isEqual:@"Today"] && [g containsObject:@"This week"] && [g containsObject:@"Earlier"] && [g containsObject:@"Date not known"] text:@"the New tab is grouped by install date"]; }
    RTData *d = RTData.shared; if (self.page && [self.window.rootViewController isKindOfClass:UINavigationController.class]) { UITableView *t = ((UITableViewController *)self.page).tableView; [self check:t.numberOfSections > 0 && t.contentSize.height > 300 text:[scene stringByAppendingString:@" page has content"]];
        UILabel *l = nil; for (UIView *v in t.subviews) for (UIView *x in v.subviews) if ([x isKindOfClass:UILabel.class] && ((UILabel *)x).text.length > 30 && [((UILabel *)x) sizeThatFits:CGSizeMake(x.bounds.size.width, 1000)].height > x.bounds.size.height + 1) l = (UILabel *)x; [self check:!l text:[@"no note is cut off " stringByAppendingString:l.text ?: @""]]; return; }
    RTDial *dial = [self ivar:@"_dial"]; UIView *stage = [self ivar:@"_stage"];
    if ([scene isEqual:@"home"]) {
        [self check:self.dock.layer.mask && self.icons.layer.mask text:@"Apple's dock and icons are hidden"]; RTHideStock(self.window.rootViewController.view, self.home.view, NO); [self check:!self.dock.layer.mask && !self.icons.layer.mask text:@"and come back when Rotor is off"];
        [self check:[[[d.sections valueForKey:@"key"] componentsJoinedByString:@" "] isEqual:@"fav social banks dev media work shop tools"] text:[@"sections: " stringByAppendingString:[[d.sections valueForKey:@"name"] componentsJoinedByString:@", "]]]; [self check:[d.sections[0].bids.firstObject isEqual:@"com.apple.camera"] text:@"favorites from test 1 are kept"];
        [self check:[d.sections[1].bids containsObject:@"com.burbn.instagram"] && [d.sections[2].bids containsObject:@"qa.example.bank"] && [d.sections[3].bids containsObject:@"com.tigisoftware.Filza"] text:@"apps land in the right sections"]; [self check:d.notes.count == 4 && [d.notes.firstObject.title isEqual:@"NexaBuild"] text:@"notifications listed, newest first"];
        NSArray *rings = [dial valueForKey:@"_rings"]; CGFloat (^off)(int) = ^(int k) { return [[rings[k] valueForKey:@"off"] doubleValue]; }; [self check:[self clash] == 0 text:@"no names touch"];
        for (int k = 0; k < 3; k++) { CGFloat was[3] = { off(0), off(1), off(2) }; [dial spin:2 ring:k]; [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.2]]; BOOL alone = YES; for (int o = 0; o < 3; o++) alone &= (fabs(off(o) - was[o]) > 1) == (o == k); [self check:alone text:[NSString stringWithFormat:@"ring %d turns by itself", k + 1]]; } [self check:[self clash] == 0 text:@"no names touch after spinning"];
    } else if ([scene isEqual:@"small"] || [scene isEqual:@"feed"]) {
        UIView *feed = [self ivar:@"_feed"], *tab = feed.subviews.firstObject, *core = [self ivar:@"_core"], *box = [feed valueForKey:@"_box"]; CGRect pill = [tab convertRect:tab.bounds toView:stage]; [self check:[[feed valueForKey:@"_compact"] boolValue] && CGRectGetMaxY(pill) <= core.center.y - 155 text:[NSString stringWithFormat:@"counts end at %.0f, clock starts at %.0f", CGRectGetMaxY(pill), core.center.y - 155]];
        for (UIView *g in [self ivar:@"_gauges"]) if (!CGRectContainsRect(stage.bounds, g.frame)) [self check:NO text:@"a gauge is off screen"]; [self check:box.hidden == [scene isEqual:@"small"] text:@"list opens only when asked"];
        UIView *hit = [self.window hitTest:[stage convertPoint:core.center toView:self.window] withEvent:nil]; [self check:[hit isDescendantOfView:[scene isEqual:@"small"] ? core : feed] text:@"touches reach the right part"];
    } else if ([scene isEqual:@"clear"]) [self check:d.notes.count == 0 text:@"all notifications cleared at once without a crash"];
    else if ([scene isEqual:@"folder"]) { [self check:dial.folderOpen && [((UIButton *)[self ivar:@"_hubTop"]).currentTitle isEqual:@"Close"] text:@"the folder is open"]; [dial closeFolder:YES]; [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.2]]; [self check:!dial.folderOpen text:@"and closes again"]; [dial openFolder]; [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.4]]; }
    else if ([scene isEqual:@"delete"]) { [self check:[self ivar:@"_sheet"] != nil text:@"holding a row asks before deleting"]; }
    else if ([scene isEqual:@"all"]) { UITableView *t = [self ivar:@"_table"]; NSString *l = [self ivar:@"_letter"]; NSArray<RTApp *> *rows = [self ivar:@"_rows"]; NSIndexPath *top = [t indexPathForRowAtPoint:CGPointMake(20, t.contentOffset.y + 10)]; [self check:top && [rows[top.row].letter isEqual:l] text:[NSString stringWithFormat:@"letter %@ is at the top of the list", l]]; }
    else if ([scene isEqual:@"search"]) { UIView *bar = [self ivar:@"_bar"], *field = [self ivar:@"_field"]; CGFloat keyboard = [[self ivar:@"_keyboard"] doubleValue]; [self check:field.isFirstResponder && keyboard > 200 text:[NSString stringWithFormat:@"keyboard is up, %.0f high", keyboard]]; [self check:fabs(stage.bounds.size.height - keyboard - 8 - CGRectGetMaxY(bar.frame)) < 1 text:@"search bar sits right on top of the keyboard"]; }
    else if ([scene isEqual:@"left"]) [self check:CGRectGetMidX(((UIView *)[self ivar:@"_hub"]).frame) < 100 text:@"dial moved to the left hand"];
    else if ([scene isEqual:@"locked"]) { NSUInteger toasts = 0; for (UIView *v in stage.subviews) for (UIView *l in v.subviews) if ([l isKindOfClass:UILabel.class] && [((UILabel *)l).text isEqual:@"Unauthorized"]) toasts++; [self check:toasts == 1 text:[NSString stringWithFormat:@"no Face ID match: app stays closed, %lu message", (unsigned long)toasts]]; [self check:![[d valueForKey:@"launching"] boolValue] text:@"locked app was not opened"]; }
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"RTSimApp"); } }
