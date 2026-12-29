// Which touches does the iOS 16 suggestion bar accept? A neutral test, no tweak code.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
@interface D : UIResponder <UIApplicationDelegate> @property(nonatomic, strong) UIWindow *window; @end
static UIView *Find(UIView *v, NSString *c) { if ([v isKindOfClass:NSClassFromString(c)] && v.window) return v; for (UIView *s in v.subviews) { UIView *b = Find(s, c); if (b) return b; } return nil; }
static UIView *Any(NSString *c) { for (UIWindow *w in ((NSArray *(*)(id, SEL, BOOL, BOOL))objc_msgSend)(UIWindow.class, NSSelectorFromString(@"allWindowsIncludingInternalWindows:onlyVisibleWindows:"), YES, NO)) { UIView *v = Find(w, c); if (v) return v; } return nil; }
static void Row(NSString *n, UIView *a) { NSMutableString *s = [NSMutableString string]; for (NSNumber *x in @[@4, @12, @27, @42, @50, @70, @200, @400, @424]) { CGPoint p = CGPointMake(x.doubleValue, a.bounds.size.height / 2); UIView *h = [a.window hitTest:[a convertPoint:p toView:a.window] withEvent:nil]; [s appendFormat:@" x%@:%@%@", x, [a pointInside:p withEvent:nil] ? @"in," : @"OUT,", h ? NSStringFromClass(h.class) : @"nil"]; } NSLog(@"PROBE %@ |%@", n, s); }
static void Tree(UIView *v, int d) { if (d > 6) return; NSLog(@"PROBE tree %*s%@ %@ a%.1f h%d u%d", d * 2, "", v.class, NSStringFromCGRect(v.frame), v.alpha, v.hidden, v.userInteractionEnabled); for (UIView *s in v.subviews) Tree(s, d + 1); }
static BOOL gFix; static UIView *(*oHit)(id, SEL, CGPoint, UIEvent *); static UIControl *gB;
static UIView *hHit(UIView *v, SEL s, CGPoint p, UIEvent *e) { if (gFix && gB.superview == v && CGRectContainsPoint(gB.frame, p)) return gB; return oHit(v, s, p, e); }
static BOOL (*oIn)(id, SEL, CGPoint, UIEvent *); static BOOL hIn(UIView *v, SEL s, CGPoint p, UIEvent *e) { return oIn(v, s, p, e) || (gFix && gB.superview == v && CGRectContainsPoint(gB.frame, p)); }
@implementation D
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds]; UIViewController *c = [UIViewController new]; c.view.backgroundColor = UIColor.whiteColor; self.window.rootViewController = c; [self.window makeKeyAndVisible]; UITextView *t = [[UITextView alloc] initWithFrame:CGRectMake(20, 80, 300, 100)]; t.text = @"See you at "; [c.view addSubview:t]; [t becomeFirstResponder];
    dispatch_after(dispatch_time(0, 25 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        UIView *b = Any(@"TUISystemInputAssistantView"); NSLog(@"PROBE bar %@ in %@", b, b.window.class); for (UIView *v = b.superview; v; v = v.superview) NSLog(@"PROBE above %@ %@ own hitTest %d pointInside %d", v.class, NSStringFromCGRect(v.frame), class_getMethodImplementation(v.class, @selector(hitTest:withEvent:)) != class_getMethodImplementation(UIView.class, @selector(hitTest:withEvent:)), class_getMethodImplementation(v.class, @selector(pointInside:withEvent:)) != class_getMethodImplementation(UIView.class, @selector(pointInside:withEvent:))); if (!b) return; Tree(b, 0);
        Row(@"1 untouched", b); gB = [[UIControl alloc] initWithFrame:CGRectMake(7, 2, 40, 40)]; gB.backgroundColor = UIColor.redColor; [b addSubview:gB]; Row(@"2 button on top", b);
        UIView *m = nil; for (NSString *n in @[@"centerPageView", @"_hostedCenterView", @"centerView"]) { SEL s = NSSelectorFromString(n); UIView *x = [b respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(b, s) : nil; if ([x isKindOfClass:UIView.class] && [x isDescendantOfView:b] && x != b) { m = x; break; } } while (m && m.superview != b) m = m.superview;
        CGRect f = m.frame; NSLog(@"PROBE center %@ %@", m.class, NSStringFromCGRect(f)); f.origin.x = 58; f.size.width = b.bounds.size.width - 70; m.frame = f; Row(@"3 center moved right", b);
        m.alpha = 0; Row(@"4 center invisible", b); m.alpha = 1; Method h = class_getInstanceMethod(b.class, @selector(hitTest:withEvent:)); oHit = (void *)method_getImplementation(h); class_replaceMethod(b.class, @selector(hitTest:withEvent:), (IMP)hHit, method_getTypeEncoding(h)); gFix = YES; Row(@"5 hitTest fix", b); Method q = class_getInstanceMethod(b.class, @selector(pointInside:withEvent:)); oIn = (void *)method_getImplementation(q); class_replaceMethod(b.class, @selector(pointInside:withEvent:), (IMP)hIn, method_getTypeEncoding(q)); Row(@"5b both", b); m.alpha = 0; Row(@"6 fix, center invisible", b); NSLog(@"PROBE done"); });
    return YES;
}
@end
int main(int c, char **v) { @autoreleasepool { return UIApplicationMain(c, v, nil, @"D"); } }
