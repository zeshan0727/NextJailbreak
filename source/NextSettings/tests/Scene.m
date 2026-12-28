// Moves the real Settings app to a page in the simulator, for pictures. Never packaged.
#import "../NX.h"
@interface NXHost () @property(nonatomic) NSInteger tab; - (void)pick:(NSInteger)i; @end
static void After(double t, void (^b)(void)) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(t * NSEC_PER_SEC)), dispatch_get_main_queue(), b); }
__attribute__((constructor)) static void Go(void) {
    const char *e = getenv("NX_SCENE"); NSString *s = e ? @(e) : @"home"; After(4, ^{ NXHost *h = NXHost.shared; NSLog(@"SCENE %@ list=%@ covers=%d core=%lu apps=%lu tweaks=%lu nav=%@", s, h.list.class, h.covers, (unsigned long)h.core.count, (unsigned long)h.apps.count, (unsigned long)h.tweaks.count, h.list.navigationController.class); for (NXItem *i in h.core) NSLog(@"SCENE core %@ | %@ | %@ | %@", i.ident, i.name, i.icon, i.app); for (NXItem *i in h.apps) NSLog(@"SCENE app %@ | %@", i.ident, i.app);
        if ([s isEqual:@"deep"]) { for (UIViewController *k in h.list.childViewControllers) { NSLog(@"SCENE beside %@ > %@", k, k.childViewControllers); UIViewController *in = [k isKindOfClass:UINavigationController.class] ? ((UINavigationController *)k).topViewController : k; UITableView *t = NXGet(in, @"table"); if (t) [(id<UITableViewDelegate>)in tableView:t didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]]; } }
        if ([s hasPrefix:@"tab"]) [h pick:[s substringFromIndex:3].integerValue]; if ([s hasPrefix:@"open:"]) { NXItem *i = [h item:[s substringFromIndex:5]]; NSLog(@"SCENE opening %@", i.ident); [h open:i]; if ([s containsString:@"gear"]) After(1.6, ^{ UINavigationController *n = h.list.navigationController; NSLog(@"SCENE top %@ stack %lu", n.topViewController.class, (unsigned long)n.viewControllers.count); }); }
        After(2.2, ^{ NSLog(@"SCENE ok %@ top=%@ kids=%@", s, h.list.navigationController.topViewController.class, h.list.childViewControllers); }); });
}
