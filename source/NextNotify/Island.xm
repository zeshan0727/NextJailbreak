#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import "NNBridge.h"
#import "NNGeometry.h"

// Local-only notification presentation for the user's own device.
// Notification text is never written to disk or transmitted anywhere.

@interface SBSystemApertureWindow : UIWindow
@end

@interface NCNotificationShortLookViewController : UIViewController
@end

static NSString * const NANPrefsDomain = @"com.nextsolution.unlockvibrate";
static NSString * const NANPrefsChanged = @"com.nextsolution.unlockvibrate/preferences.changed";
static NSString * const NANTestNotification = @"com.nextsolution.unlockvibrate/test-dynamic-island-suite";

// Host for the card: the system's Dynamic Island window, or our own on other iPhones.
static __weak UIWindow *NANSystemWindow = nil;
static UIWindow *NANOwnWindow = nil;
static BOOL NANHasAperture = NO;
BOOL NNHasDynamicIsland(void) { return NANHasAperture; }
static void NANReflow(UIWindow *window);
static UIView *NANIslandView = nil;
static NSDictionary *NANCurrentModel = nil;
static __weak UIViewController *NANCurrentShortLook = nil;
static NSMutableOrderedSet<NSString *> *NANSeenFingerprints = nil;
static NSTimer *NANHideTimer = nil;
static NSTimer *NANPrivacyTimer = nil;
static BOOL NANExpanded = NO;
static BOOL NANTestMode = NO;
static BOOL NANOpeningApplication=NO;
static BOOL NANAnimating = NO;
static BOOL NANClosing = NO;
static NSUInteger NANAnimationGeneration = 0;
static CGRect NANAnimationWindowBounds;
static CGRect NANAnimationTargetFrame;
static NSMutableDictionary<NSString *, id> *NANPreferenceCache;
static NSHashTable<UIView *> *NANSuppressedViews;
static NSHashTable<UIViewController *> *NANSuppressedControllers;
// Session-only bounded identities, recorded only after successful replacement
// of a verified transient banner. No notification text is retained here.
static NSMutableOrderedSet<NSString *> *NANReplacedBannerFingerprints;
static char NANBannerSavedStateKey;

static id NANPreference(NSString *key) {
    if (!NANPreferenceCache) {
        NANPreferenceCache = [NSMutableDictionary new];
        CFPreferencesAppSynchronize((__bridge CFStringRef)NANPrefsDomain);
    }
    id value = NANPreferenceCache[key];
    if (!value) {
        value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)NANPrefsDomain));
        NANPreferenceCache[key] = value ?: NSNull.null;
    }
    return value == NSNull.null ? nil : value;
}

static BOOL NANBool(NSString *key, BOOL fallback) {
    id value = NANPreference(key);
    return [value isKindOfClass:NSNumber.class] ? [value boolValue] : fallback;
}

static CGFloat NANFloat(NSString *key, CGFloat fallback, CGFloat minimum, CGFloat maximum) {
    id value = NANPreference(key);
    CGFloat result = [value isKindOfClass:NSNumber.class] ? [value doubleValue] : fallback;
    return MIN(MAX(result, minimum), maximum);
}

static NSInteger NANInteger(NSString *key, NSInteger fallback, NSInteger minimum, NSInteger maximum) {
    id value = NANPreference(key);
    NSInteger result = [value isKindOfClass:NSNumber.class] ? [value integerValue] : fallback;
    return MIN(MAX(result, minimum), maximum);
}

static NSTimeInterval NANDismissInterval(void) {
    id modern = NANPreference(@"NotificationIslandDismissTime");
    if ([modern isKindOfClass:NSNumber.class]) return MIN(MAX([modern doubleValue], 2.0), 30.0);
    return NANFloat(@"NotificationIslandDuration", 6.0, 2.0, 30.0);
}

static id NANSafeValue(id object, NSString *key) {
    if (!object || !key.length) return nil;
    @try { return [object valueForKey:key]; }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *NANString(id object, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        id value = NANSafeValue(object, key);
        if ([value isKindOfClass:NSString.class]) {
            NSString *text = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (text.length) return text;
        }
    }
    return @"";
}

// Read authentication state, not the presence of the Cover Sheet.
// Unknown or unavailable state must keep message content private.
static BOOL NANIsUILocked(void) {
    Class cls = NSClassFromString(@"SBLockScreenManager");
    SEL shared = NSSelectorFromString(@"sharedInstance");
    id manager = (cls && [cls respondsToSelector:shared]) ? ((id(*)(id,SEL))objc_msgSend)(cls, shared) : nil;
    if (!manager) return YES;
    SEL authSelector = NSSelectorFromString(@"isAuthenticated");
    id auth = NANSafeValue(manager, @"_userAuthController");
    if (!auth) auth = NANSafeValue(manager, @"userAuthController");
    if (auth && [auth respondsToSelector:authSelector]) {
        return !((BOOL(*)(id,SEL))objc_msgSend)(auth, authSelector);
    }
    SEL locked = NSSelectorFromString(@"isUILocked");
    return [manager respondsToSelector:locked] ? ((BOOL(*)(id,SEL))objc_msgSend)(manager, locked) : YES;
}

static NSString *NANApplicationName(NSString *bundleID) {
    if (!bundleID.length) return @"Notification";
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    SEL selector = NSSelectorFromString(@"applicationProxyForIdentifier:");
    id proxy = nil;
    if (proxyClass && [proxyClass respondsToSelector:selector]) {
        proxy = ((id(*)(id,SEL,id))objc_msgSend)(proxyClass, selector, bundleID);
    }
    NSString *name = NANString(proxy, @[@"localizedName", @"localizedShortName"]);
    return name.length ? name : bundleID;
}

static UIImage *NANApplicationIcon(NSString *bundleID) {
    if (!bundleID.length) return [UIImage systemImageNamed:@"app.fill"];

    SEL uiIconSelector = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if ([UIImage respondsToSelector:uiIconSelector]) {
        CGFloat scale = UIScreen.mainScreen.scale ?: 3.0;
        for (NSInteger format = 2; format >= 0; format--) {
            UIImage *image = ((id(*)(id,SEL,id,NSInteger,CGFloat))objc_msgSend)(UIImage.class, uiIconSelector, bundleID, format, scale);
            if ([image isKindOfClass:UIImage.class] && image.size.width > 1.0) return image;
        }
    }

    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    SEL proxySelector = NSSelectorFromString(@"applicationProxyForIdentifier:");
    id proxy = nil;
    if (proxyClass && [proxyClass respondsToSelector:proxySelector]) {
        proxy = ((id(*)(id,SEL,id))objc_msgSend)(proxyClass, proxySelector, bundleID);
    }
    SEL imageSelector = NSSelectorFromString(@"iconImageForVariant:");
    if (proxy && [proxy respondsToSelector:imageSelector]) {
        for (NSInteger variant = 2; variant >= 0; variant--) {
            UIImage *image = ((id(*)(id,SEL,NSInteger))objc_msgSend)(proxy, imageSelector, variant);
            if ([image isKindOfClass:UIImage.class] && image.size.width > 1.0) return image;
        }
    }
    SEL dataSelector = NSSelectorFromString(@"iconDataForVariant:");
    if (proxy && [proxy respondsToSelector:dataSelector]) {
        for (NSInteger variant = 2; variant >= 0; variant--) {
            NSData *data = ((id(*)(id,SEL,NSInteger))objc_msgSend)(proxy, dataSelector, variant);
            if ([data isKindOfClass:NSData.class] && data.length) {
                UIImage *image = [UIImage imageWithData:data];
                if (image) return image;
            }
        }
    }

    UIImage *fallback = [UIImage systemImageNamed:@"app.fill"];
    return [fallback imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static NSString *NANDateText(NSDate *date) {
    static NSDateFormatter *formatter;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [NSDateFormatter new];
        formatter.dateFormat = @"MMM d · HH:mm";
    });
    return [formatter stringFromDate:date ?: NSDate.date] ?: @"Now";
}

static NSString *NANFingerprint(NSDictionary *model) {
    return [model[@"fingerprint"] isKindOfClass:NSString.class] ? model[@"fingerprint"] : @"";
}


// iPhone 14 Pro Max portrait aperture is at the top center. Use the
// actual window coordinate space; safe-area values are advisory because
// SpringBoard's aperture window may return zero insets.
// Action discovery is read-only. The original live notification controller
// remains the sole execution authority; no fabricated responses or action IDs.
static NSArray *NANActionsForRequest(id request) {
    Class cls = NSClassFromString(@"NCNotificationAction");
    if (!request || !cls) return @[];
    NSMutableArray *sources=[NSMutableArray new];
    for (NSString *key in @[@"defaultEnvironmentActions",@"minimalEnvironmentActions",@"supplementaryActions",@"actions"]) {
        id root=NANSafeValue(request,key);
        NSMutableArray *pending=[NSMutableArray new];
        if (root) [pending addObject:root];
        NSUInteger budget=128;
        while (pending.count && budget--) {
            id value=pending.lastObject; [pending removeLastObject];
            if ([value isKindOfClass:NSArray.class]) {
                if ([value count] <= 128) [pending addObjectsFromArray:value];
                NSMutableArray *direct=[NSMutableArray new];
                for (id entry in value) if ([entry isKindOfClass:cls]) [direct addObject:entry];
                if (direct.count) [sources addObject:direct];
            } else if ([value isKindOfClass:NSDictionary.class] && [value count]<=128) {
                [pending addObjectsFromArray:[value allValues]];
            } else if ([value isKindOfClass:cls]) {
                [sources addObject:@[value]];
            }
        }
    }
    NSMutableArray *result=[NSMutableArray new];
    NSMutableSet *ids=[NSMutableSet new];
    NSArray *excluded=@[@"defaultAction",@"clearAction",@"closeAction",@"cancelAction",@"silenceAction"];
    NSMutableSet *excludedIDs=[NSMutableSet new];
    for (NSString *key in excluded) {
        NSString *identifier=NANString(NANSafeValue(request,key),@[@"identifier"]);
        if (identifier.length) [excludedIDs addObject:identifier];
    }
    for (NSArray *group in sources) for (id action in group) {
        if (![action isKindOfClass:cls]) continue;
        NSString *identifier=NANString(action,@[@"identifier"]);
        NSString *title=NANString(action,@[@"title"]);
        if (!identifier.length || !title.length || [ids containsObject:identifier] || [excludedIDs containsObject:identifier]) continue;
        if ([NANSafeValue(action,@"systemAction") boolValue]) continue;
        id behavior=NANSafeValue(action,@"behavior");
        if (![behavior isKindOfClass:NSNumber.class] || [behavior unsignedLongLongValue]>1) continue;
        [ids addObject:identifier]; [result addObject:action];
        if (result.count>=8) return result;
    }
    return result;
}
static BOOL NANActionMethodMatches(id target, SEL selector, NSUInteger arguments) {
    if (!target || ![target respondsToSelector:selector]) return NO;
    NSMethodSignature *sig=[target methodSignatureForSelector:selector];
    return sig && sig.numberOfArguments==arguments && strcmp(sig.methodReturnType,@encode(void))==0;
}
static BOOL NANRequestMatches(id req) {
    if (!req || NANTestMode) return NO;
    NSString *section=NANString(req,@[@"sectionIdentifier",@"_sectionIdentifier"]);
    NSString *identifier=NANString(req,@[@"notificationIdentifier",@"requestIdentifier",@"identifier"]);
    return identifier.length && [identifier isEqualToString:NANCurrentModel[@"requestIdentifier"]] &&
           [section isEqualToString:NANCurrentModel[@"bundleID"]];
}
// Keep the original in-memory request (never a synthetic one) even after a
// transient banner is recycled. Use SpringBoard's authenticated dispatcher,
// not direct app injection. Runtime signature checks are intentionally strict.
static BOOL NANDispatchRealAction(id request,id action,NSDictionary *parameters) {
    if (NANIsUILocked() || !NANRequestMatches(request)) return NO;
    id wrapper=NANSafeValue(UIApplication.sharedApplication,@"notificationDispatcher");
    id dispatcher=NANSafeValue(wrapper,@"dispatcher");
    id destination=NANSafeValue(wrapper,@"bannerDestination");
    SEL selector=NSSelectorFromString(@"destination:executeAction:forNotificationRequest:requestAuthentication:withParameters:completion:");
    if (destination && NANActionMethodMatches(dispatcher,selector,8)) {
        NSMethodSignature *sig=[dispatcher methodSignatureForSelector:selector];
        BOOL objects=YES;
        for (NSUInteger i=2;i<8;i++) if (i!=5 && [sig getArgumentTypeAtIndex:i][0]!='@') objects=NO;
        const char *auth=[sig getArgumentTypeAtIndex:5];
        if (objects && (auth[0]=='B' || auth[0]=='c')) {
            @try {
                void (^completion)(void)=^{};
                ((void(*)(id,SEL,id,id,id,BOOL,id,id))objc_msgSend)(dispatcher,selector,destination,action,request,YES,parameters,completion);
                return YES;
            } @catch (__unused NSException *e) {
                // Never retry an execution after an exception; it might have been submitted.
                return NO;
            }
        }
    }
    // Fallback only to a current, exactly matching native controller.
    UIViewController *controller=NANCurrentShortLook;
    SEL execute=NSSelectorFromString(@"_askDelegateToExecuteAction:withParameters:animated:");
    if (controller && controller.isViewLoaded && controller.view.window &&
        NANRequestMatches(NANSafeValue(controller,@"notificationRequest")) &&
        NANSafeValue(controller,@"delegate") && NANActionMethodMatches(controller,execute,5)) {
        NSMethodSignature *sig=[controller methodSignatureForSelector:execute];
        const char *anim=[sig getArgumentTypeAtIndex:4];
        if ([sig getArgumentTypeAtIndex:2][0]!='@' || [sig getArgumentTypeAtIndex:3][0]!='@' || (anim[0]!='B' && anim[0]!='c')) return NO;
        @try {
            ((void(*)(id,SEL,id,id,BOOL))objc_msgSend)(controller,execute,action,parameters,YES);
            return YES;
        } @catch (__unused NSException *e) { return NO; }
    }
    return NO;
}
static BOOL NANActionContextMatches(UIViewController *controller) {
    if (!controller || !controller.isViewLoaded || !controller.view.window) return NO;
    id req=NANSafeValue(controller,@"notificationRequest");
    NSString *section=NANString(req,@[@"sectionIdentifier",@"_sectionIdentifier"]);
    NSString *identifier=NANString(req,@[@"notificationIdentifier",@"requestIdentifier",@"identifier"]);
    return identifier.length && [identifier isEqualToString:NANCurrentModel[@"requestIdentifier"]] &&
           [section isEqualToString:NANCurrentModel[@"bundleID"]];
}
static CGFloat NANActionReserve(void) {
    if (NANTestMode || NANIsUILocked() || !NANBool(@"NotificationIslandNativeActions",YES)) return 0;
    NSArray *actions=NANCurrentModel[@"nativeActions"];
    return actions.count ? 46.0 : 0.0;
}
static NSInteger NANShapeStyle(void) {
    return NANInteger(@"NotificationIslandShapeStyle",1,0,4);
}
static BOOL NANIsDocked(void) {
    if (!NANHasAperture) return NO; // nothing to dock to
    if (NANShapeStyle()==2 || NANShapeStyle()==3) return NO;
    UIWindow *w = NANSystemWindow;
    if (!w || CGRectGetWidth(w.bounds) >= CGRectGetHeight(w.bounds) ||
        CGRectGetWidth(w.bounds) < 320.0 ||
        UIInterfaceOrientationIsLandscape(w.windowScene.interfaceOrientation)) return NO;
    id value = NANPreference(@"NotificationIslandVerticalPosition");
    return ![value isKindOfClass:NSNumber.class] ||
           !isfinite([value doubleValue]) || [value doubleValue] <= 0.015;
}
static CGFloat NANDockReserve(void) {
    CGFloat safeTop = NANSystemWindow.safeAreaInsets.top;
    // Start at y=8; keep all labels and controls below the physical sensors.
    return MAX(52.0, MIN(68.0, safeTop - 8.0 + 6.0));
}

// Shape with a narrow black cap that blends around the aperture and broadens
// below the status bar into a readable notification body.
static UIBezierPath *NANDockPath(CGRect b, CGFloat reserve) {
    return NNDockPath(b, reserve, NANShapeStyle(), NANFloat(@"NotificationIslandCornerRadius",32,16,40));
}
static CGRect NANFrame(BOOL expanded) {
    UIWindow *window = NANSystemWindow;
    if (!window) return CGRectZero;
    CGRect bounds = window.bounds;
    if (CGRectIsEmpty(bounds)) return CGRectZero;
    UIInterfaceOrientation orientation = window.windowScene.interfaceOrientation;
    BOOL landscape = CGRectGetWidth(bounds) > CGRectGetHeight(bounds);
    // Never place a portrait card in a known landscape coordinate system.
    if (UIInterfaceOrientationIsLandscape(orientation) && !landscape) return CGRectZero;
    if (landscape && !NANBool(@"NotificationIslandLandscapeEnabled", YES)) return CGRectZero;
    CGRect safe = UIEdgeInsetsInsetRect(bounds, window.safeAreaInsets);
    safe = CGRectInset(safe, 8.0, 4.0);
    BOOL docked = NANIsDocked();
    // A detached portrait card must also clear the camera/sensor area even
    // when the aperture window reports no safe-area inset.
    if (!landscape && !docked) {
        CGFloat bottom = CGRectGetMaxY(safe);
        safe.origin.y = MAX(safe.origin.y, CGRectGetMinY(bounds)+(NANHasAperture ? 62.0 : 24.0));
        safe.size.height = MAX(0.0, bottom-safe.origin.y);
    }
    CGFloat maxWidth = CGRectGetWidth(safe), maxHeight = CGRectGetHeight(safe);
    if (maxWidth < 190.0 || maxHeight < (expanded ? 125.0 : 58.0)) return CGRectZero;
    CGFloat width = NANFloat(expanded ? @"NotificationIslandExpandedWidth" : @"NotificationIslandCompactWidth",
                             expanded ? 405.0 : 330.0, 190.0, 600.0);
    CGFloat height = NANFloat(expanded ? @"NotificationIslandExpandedHeight" : @"NotificationIslandCompactHeight",
                              expanded ? 150.0 : 68.0, expanded ? 125.0 : 58.0, expanded ? 240.0 : 110.0);
    if (NANShapeStyle()==2 && !expanded) { width=MIN(width,300.0); height=MAX(height,64.0); }
    if (NANShapeStyle()==3) width=MIN(width,maxWidth-8.0);
    if (NANShapeStyle()==4 && docked) width=MAX(width,230.0);
    if (expanded) height += NANActionReserve();
    width = MIN(width, maxWidth); height = MIN(height, maxHeight);
    // Preserve a readable expanded card when the docked height is limited.
    if (docked) height = MIN(height, maxHeight + CGRectGetMinY(safe) - CGRectGetMinY(bounds) - 8.0 - NANDockReserve());
    if (docked) {
        CGFloat reserve = NANDockReserve();
        CGFloat y = CGRectGetMinY(bounds)+8.0;
        CGFloat totalHeight = height+reserve;
        if (width < 190.0 || y+totalHeight > CGRectGetMaxY(safe)) return CGRectZero;
        // Center exactly on the physical aperture; horizontal offset applies
        // only when detached, where there is no sensor occlusion.
        return CGRectIntegral(CGRectMake(CGRectGetMidX(bounds)-width/2.0,y,width,totalHeight));
    }
    CGFloat requestedY = NANFloat(expanded ? @"NotificationIslandExpandedY" : @"NotificationIslandCompactY",
                                  48.0, -10.0, 220.0);
    // The new Studio stores one normalized vertical coordinate. Preserve
    // the old position until the user explicitly chooses a new position.
    id position = NANPreference(@"NotificationIslandVerticalPosition");
    CGFloat span = MAX(0.0, maxHeight - height);
    CGFloat y;
    if ([position isKindOfClass:NSNumber.class] && isfinite([position doubleValue])) {
        CGFloat fraction = MIN(MAX([position doubleValue], 0.0), 1.0);
        y = CGRectGetMinY(safe) + span * fraction;
    } else {
        y = landscape ? CGRectGetMinY(safe) + 4.0 : CGRectGetMinY(bounds) + requestedY;
    }
    y = MAX(CGRectGetMinY(safe), MIN(y, CGRectGetMaxY(safe) - height));
    CGFloat offset = NANFloat(@"NotificationIslandHorizontalOffset", 0.0, -140.0, 140.0);
    CGFloat x = CGRectGetMidX(safe) - width/2.0 + (landscape ? 0.0 : offset);
    x = MAX(CGRectGetMinX(safe), MIN(x, CGRectGetMaxX(safe)-width));
    return CGRectIntegral(CGRectMake(x,y,width,height));
}

// Shared short-look views may also back notification history. Suppress only
// an explicitly identified transient banner, never a list or Cover Sheet card.
static BOOL NANIsTransientBanner(UIViewController *controller) {
    BOOL banner = NO;
    UIViewController *vc = controller;
    for (NSUInteger depth=0; vc && depth<18; depth++, vc=vc.parentViewController) {
        NSString *name = NSStringFromClass(vc.class);
        if ([name containsString:@"NotificationList"] || [name containsString:@"NotificationCenter"] ||
            [name containsString:@"CoverSheet"]) return NO;
        if ([name hasPrefix:@"NCNotificationBanner"] || [name hasPrefix:@"SBBanner"] ||
            [name hasPrefix:@"SBNotificationBanner"]) banner = YES;
    }
    UIView *view = controller.isViewLoaded ? controller.view : nil;
    for (NSUInteger depth=0; view && depth<32; depth++, view=view.superview) {
        NSString *name = NSStringFromClass(view.class);
        if ([name containsString:@"NotificationList"] || [name containsString:@"NotificationCenter"] ||
            [name containsString:@"CoverSheet"]) return NO;
        if ([name hasPrefix:@"NCNotificationBanner"] || [name hasPrefix:@"SBBanner"] ||
            [name hasPrefix:@"SBNotificationBanner"]) banner = YES;
    }
    return banner;
}
static void NANRestoreBanner(UIView *view) {
    if (!view) return;
    NSArray *state=objc_getAssociatedObject(view,&NANBannerSavedStateKey);
    if (!state) return;
    // Clear the association first: restoring can cause UIKit layout callbacks.
    objc_setAssociatedObject(view,&NANBannerSavedStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [NANSuppressedViews removeObject:view];
    [UIView performWithoutAnimation:^{
        view.hidden=[state[2] boolValue];
        view.alpha=[state[0] doubleValue];
        view.userInteractionEnabled=[state[1] boolValue];
    }];
}
static void NANRestoreAllBanners(void) {
    [NANReplacedBannerFingerprints removeAllObjects];
    [NANSuppressedControllers removeAllObjects];
    for (UIView *view in NANSuppressedViews.allObjects) NANRestoreBanner(view);
}
static BOOL NANBannerReplacementEnabled(void) {
    return NNLicensed() && NANBool(@"NotificationIslandEnabled",YES) &&
        NANBool(@"NotificationIslandReplaceStockBanner",YES);
}
static void NANSuppressBanner(UIViewController *controller,NSString *fingerprint) {
    if (!controller.isViewLoaded || !fingerprint.length ||
        !NANBannerReplacementEnabled() || !NANIsTransientBanner(controller)) return;
    UIView *view=controller.view;
    NSArray *state=objc_getAssociatedObject(view,&NANBannerSavedStateKey);
    if (state && ![state[3] isEqualToString:fingerprint]) {
        NANRestoreBanner(view);
        state=nil;
    }
    if (!state) {
        objc_setAssociatedObject(view,&NANBannerSavedStateKey,
            @[@(view.alpha),@(view.userInteractionEnabled),@(view.hidden),[fingerprint copy]],
            OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [NANSuppressedViews addObject:view];
    }
    [NANSuppressedControllers addObject:controller];
    [NANReplacedBannerFingerprints addObject:fingerprint];
    while (NANReplacedBannerFingerprints.count>256)
        [NANReplacedBannerFingerprints removeObjectAtIndex:0];
    // Native presentation animations can restore alpha. Hidden is independent
    // of that animation. Only the identified transient short-look is changed.
    [UIView performWithoutAnimation:^{
        if (!view.hidden) view.hidden=YES;
        if (view.alpha!=0.0) view.alpha=0.0;
        if (view.userInteractionEnabled) view.userInteractionEnabled=NO;
    }];
}
static void NANReassertSuppressedBanners(void);

static void NANRemoveIsland(void);
static void NANAnimateDismiss(void);
static BOOL NANPresentModel(NSDictionary *model, UIViewController *shortLook);

@interface NANReplyWindow : UIWindow
@end
@implementation NANReplyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)_canBecomeKeyWindow { return YES; }
@end

@interface NANReplyInputField : UITextField
@property(nonatomic,copy) void (^draftChanged)(void);
@end
@implementation NANReplyInputField
- (void)insertText:(NSString *)text {
    [super insertText:text];
    if (self.draftChanged) self.draftChanged();
}
- (void)deleteBackward {
    [super deleteBackward];
    if (self.draftChanged) self.draftChanged();
}
- (void)setMarkedText:(NSString *)text selectedRange:(NSRange)range {
    [super setMarkedText:text selectedRange:range];
    if (self.draftChanged) self.draftChanged();
}
- (void)unmarkText {
    [super unmarkText];
    if (self.draftChanged) self.draftChanged();
}
- (void)replaceRange:(UITextRange *)range withText:(NSString *)text {
    [super replaceRange:range withText:text];
    if (self.draftChanged) self.draftChanged();
}
@end

@interface NANReplyHostController : UIViewController
@property(nonatomic,strong) UITextField *field;
@property(nonatomic,strong) UIButton *sendButton;
@property(nonatomic,strong) UIButton *cancelButton;
@property(nonatomic,strong) UILabel *heading;
@property(nonatomic,strong) UILabel *contextLabel;
@property(nonatomic,strong) UIView *replyPanel;
@property(nonatomic,strong) UILabel *draftPreview;
@property(nonatomic,strong) UILabel *draftCount;
@property(nonatomic,strong) NSTimer *draftTimer;
@property(nonatomic,copy) NSString *lastDrawnDraft;

- (void)focusField;
- (void)updateLiveDraft;
- (void)startDraftRendering;
- (void)stopDraftRendering;
@end
@implementation NANReplyHostController
- (void)loadView {
    self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    UIView *root=[UIView new];
    root.backgroundColor=[UIColor colorWithWhite:0 alpha:.20];
    self.view=root;
    self.replyPanel=[UIView new];
    self.replyPanel.backgroundColor=[UIColor colorWithWhite:.09 alpha:1];
    self.replyPanel.layer.cornerRadius=26;
    self.replyPanel.layer.cornerCurve=kCACornerCurveContinuous;
    self.replyPanel.layer.borderWidth=1.0/UIScreen.mainScreen.scale;
    self.replyPanel.layer.borderColor=[UIColor colorWithWhite:.30 alpha:1].CGColor;
    self.replyPanel.clipsToBounds=YES;
    [root addSubview:self.replyPanel];
    self.heading=[UILabel new];
    self.heading.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    self.heading.textColor=UIColor.whiteColor;
    self.heading.lineBreakMode=NSLineBreakByTruncatingTail;
    self.contextLabel=[UILabel new];
    self.contextLabel.font=[UIFont systemFontOfSize:13];
    self.contextLabel.textColor=[UIColor colorWithWhite:.72 alpha:1];
    self.contextLabel.numberOfLines=1;
    self.draftPreview=[UILabel new];
    self.draftPreview.font=[UIFont systemFontOfSize:16];
    self.draftPreview.textColor=UIColor.whiteColor;
    self.draftPreview.numberOfLines=2;
    self.draftPreview.lineBreakMode=NSLineBreakByTruncatingHead;
    self.draftPreview.accessibilityLabel=@"Live reply preview";
    self.draftCount=[UILabel new];
    self.draftCount.font=[UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.draftCount.textColor=[UIColor colorWithWhite:.65 alpha:1];
    self.draftCount.textAlignment=NSTextAlignmentRight;
    NANReplyInputField *field=[NANReplyInputField new];
    self.field=field;
    field.font=[UIFont systemFontOfSize:16];
    field.textColor=UIColor.whiteColor;
    field.tintColor=UIColor.systemBlueColor;
    field.backgroundColor=[UIColor colorWithWhite:.19 alpha:1];
    field.borderStyle=UITextBorderStyleNone;
    field.layer.cornerRadius=14;
    field.layer.cornerCurve=kCACornerCurveContinuous;
    field.clipsToBounds=YES;
    field.defaultTextAttributes=@{NSFontAttributeName:field.font,NSForegroundColorAttributeName:UIColor.whiteColor};
    field.attributedPlaceholder=[[NSAttributedString alloc] initWithString:@"Type your reply" attributes:@{NSFontAttributeName:field.font,NSForegroundColorAttributeName:[UIColor colorWithWhite:.60 alpha:1]}];
    field.leftView=[[UIView alloc] initWithFrame:CGRectMake(0,0,12,1)];
    field.leftViewMode=UITextFieldViewModeAlways;
    field.returnKeyType=UIReturnKeySend;
    field.keyboardAppearance=UIKeyboardAppearanceDark;
    field.accessibilityLabel=@"Notification reply";
    field.enablesReturnKeyAutomatically=YES;
    __weak typeof(self) weakSelf=self;
    field.draftChanged=^{
        [weakSelf updateLiveDraft];
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf updateLiveDraft]; });
    };
    [field addTarget:self action:@selector(updateLiveDraft) forControlEvents:UIControlEventEditingChanged];
    [field addTarget:self action:@selector(focusField) forControlEvents:UIControlEventTouchDown];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(inputDidChange:) name:UITextFieldTextDidChangeNotification object:field];
    self.sendButton=[UIButton buttonWithType:UIButtonTypeSystem];
    [self.sendButton setTitle:@"Send" forState:UIControlStateNormal];
    [self.sendButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.sendButton.titleLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    self.sendButton.backgroundColor=UIColor.systemBlueColor;
    self.sendButton.layer.cornerRadius=17;
    self.cancelButton=[UIButton buttonWithType:UIButtonTypeSystem];
    [self.cancelButton setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    self.cancelButton.tintColor=[UIColor colorWithWhite:.65 alpha:1];
    self.cancelButton.accessibilityLabel=@"Cancel reply";
    for (UIView *v in @[self.heading,self.contextLabel,self.draftPreview,self.draftCount,field,self.sendButton,self.cancelButton])
        [self.replyPanel addSubview:v];
    self.draftPreview.text=@"Your reply will appear here";
    self.draftCount.text=@"0 characters";
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds=self.view.bounds;
    UIEdgeInsets safe=self.view.safeAreaInsets;
    CGFloat width=MAX(1,CGRectGetWidth(bounds)-safe.left-safe.right-24);
    CGFloat top=MAX(safe.top,CGRectGetHeight(bounds)>CGRectGetWidth(bounds)?62.0:8.0)+8.0;
    CGFloat bottom=CGRectGetMaxY(self.view.keyboardLayoutGuide.layoutFrame)-CGRectGetHeight(self.view.keyboardLayoutGuide.layoutFrame);
    if (bottom<=top+120) bottom=CGRectGetHeight(bounds)-safe.bottom;
    CGFloat height=MIN(158.0,MAX(120.0,bottom-top-8.0));
    self.replyPanel.frame=CGRectIntegral(CGRectMake(safe.left+12,top,width,height));
    CGFloat inner=MAX(1,width-28);
    CGFloat inputY=height-56;
    self.heading.frame=CGRectMake(14,8,MAX(1,inner-40),22);
    self.cancelButton.frame=CGRectMake(width-48,3,44,36);
    self.contextLabel.frame=CGRectMake(14,32,inner,18);
    self.draftCount.frame=CGRectMake(14,51,inner,12);
    self.draftPreview.frame=CGRectMake(14,65,inner,MAX(1,inputY-69));
    self.field.frame=CGRectMake(14,inputY,MAX(1,inner-74),44);
    self.sendButton.frame=CGRectMake(width-80,inputY,66,44);
    [self updateLiveDraft];
}
- (void)inputDidChange:(NSNotification *)note {
    if (note.object==self.field) [self updateLiveDraft];
}
- (void)startDraftRendering {
    [self stopDraftRendering];
    __weak typeof(self) weakSelf=self;
    self.draftTimer=[NSTimer timerWithTimeInterval:.10 repeats:YES block:^(__unused NSTimer *timer) {
        [weakSelf updateLiveDraft];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.draftTimer forMode:NSRunLoopCommonModes];
    [self updateLiveDraft];
}
- (void)stopDraftRendering {
    [self.draftTimer invalidate];
    self.draftTimer=nil;
    self.lastDrawnDraft=nil;
    self.draftPreview.text=nil;
    self.draftCount.text=nil;
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.draftTimer invalidate];
}
- (void)updateLiveDraft {
    if (!self.view.window || self.view.window.hidden) return;
    if (NANIsUILocked()) {
        self.draftPreview.text=nil; self.draftCount.text=nil; self.lastDrawnDraft=nil;
        return;
    }
    NSString *draft=self.field.text ?: @"";
    // UIKit's document range can expose the latest composition before the
    // text property's committed value. Preview only; Send uses original buffer.
    UITextPosition *start=self.field.beginningOfDocument;
    UITextPosition *end=self.field.endOfDocument;
    if (start && end) {
        UITextRange *range=[self.field textRangeFromPosition:start toPosition:end];
        NSString *document=range?[self.field textInRange:range]:nil;
        if (document) draft=document;
    }
    if ([self.lastDrawnDraft isEqualToString:draft]) return;
    self.lastDrawnDraft=[draft copy];
    self.draftPreview.text=draft.length?draft:@"Your reply will appear here";
    self.draftPreview.textColor=draft.length?UIColor.whiteColor:[UIColor colorWithWhite:.64 alpha:1];
    self.draftCount.text=[NSString stringWithFormat:@"%lu characters",(unsigned long)draft.length];
    [self.draftPreview setNeedsDisplay];
    [self.draftCount setNeedsDisplay];
}
- (void)focusField {
    if (self.view.window && !self.view.window.hidden) {
        if (!self.view.window.isKeyWindow) [self.view.window makeKeyWindow];
        [self.field becomeFirstResponder];
        [self updateLiveDraft];
    }
}
@end

@interface NANNotificationCard : UIControl <UIGestureRecognizerDelegate>
@property(nonatomic,strong) UIVisualEffectView *backgroundEffectView;
@property(nonatomic,strong) UIView *backgroundTintView;
@property(nonatomic,strong) UIView *apertureCap;
@property(nonatomic,strong) CAShapeLayer *apertureMask;
@property(nonatomic,strong) UIScrollView *nativeActionScroll;
@property(nonatomic,strong) UILabel *nativeActionStatus;
@property(nonatomic,strong) NSArray<UIButton *> *nativeActionButtons;
@property(nonatomic,strong) NSArray *nativeActions;
@property(nonatomic,strong) UITapGestureRecognizer *doubleTap;
@property(nonatomic,strong) UISwipeGestureRecognizer *compactSwipeDown;
@property(nonatomic) BOOL actionSubmitted;
@property(nonatomic,strong) UITextField *replyField;
@property(nonatomic,strong) UIButton *replySend;
@property(nonatomic,strong) UIButton *replyCancel;
@property(nonatomic,strong) id replyAction;
@property(nonatomic,weak) UIWindow *replyPreviousKeyWindow;
@property(nonatomic,strong) NANReplyWindow *replyWindow;
@property(nonatomic,strong) NANReplyHostController *replyHost;
@property(nonatomic) BOOL lastActionLocked;
@property(nonatomic,strong) UIImageView *iconView;
@property(nonatomic,strong) UILabel *appLabel;
@property(nonatomic,strong) UILabel *timeLabel;
@property(nonatomic,strong) UILabel *titleLabel;
@property(nonatomic,strong) UILabel *bodyLabel;
@property(nonatomic,strong) UIButton *openButton;
@property(nonatomic,strong) UIButton *dismissButton;
@property(nonatomic,copy) NSString *bundleID;
@property(nonatomic,copy) NSString *fingerprint;
- (void)applyModel:(NSDictionary *)model;
- (void)buildNativeActions;
- (void)nativeActionTapped:(UIButton *)button;
- (void)submitReply;
- (void)cancelReply;
- (void)finishReply;
- (BOOL)showReplyHost;
- (void)retryReplyFocus;
- (void)executeRealAction:(id)action text:(NSString *)text;
- (void)doubleTapDismiss:(UITapGestureRecognizer *)recognizer;
- (void)applyPrivacy;
- (void)applyAppearance;
- (void)setExpanded:(BOOL)expanded animated:(BOOL)animated;
@end

@implementation NANNotificationCard
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;

    _backgroundEffectView = [[UIVisualEffectView alloc] initWithEffect:nil];
    _backgroundEffectView.userInteractionEnabled = NO;
    [self addSubview:_backgroundEffectView];

    _backgroundTintView = [UIView new];
    _backgroundTintView.userInteractionEnabled = NO;
    [self addSubview:_backgroundTintView];
    _apertureCap = [UIView new];
    _apertureCap.backgroundColor = UIColor.blackColor;
    _apertureCap.userInteractionEnabled = NO;
    _apertureCap.hidden = YES;
    [self addSubview:_apertureCap];
    _apertureMask = [CAShapeLayer layer];

    _iconView = [UIImageView new];
    _iconView.contentMode = UIViewContentModeScaleAspectFill;
    _iconView.layer.cornerRadius = 9;
    _iconView.clipsToBounds = YES;

    _appLabel = [UILabel new];
    _appLabel.textColor = UIColor.whiteColor;
    _appLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    _appLabel.numberOfLines = 1;

    _timeLabel = [UILabel new];
    _timeLabel.textColor = [UIColor.whiteColor colorWithAlphaComponent:0.58];
    _timeLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightMedium];
    _timeLabel.textAlignment = NSTextAlignmentRight;

    _titleLabel = [UILabel new];
    _titleLabel.textColor = UIColor.whiteColor;
    _titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    _titleLabel.numberOfLines = 1;

    _bodyLabel = [UILabel new];
    _bodyLabel.textColor = [UIColor.whiteColor colorWithAlphaComponent:0.82];
    _bodyLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    _bodyLabel.numberOfLines = 2;

    _openButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_openButton setTitle:@"Open" forState:UIControlStateNormal];
    [_openButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _openButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
    _openButton.backgroundColor = UIColor.systemBlueColor;
    _openButton.layer.cornerRadius = 11;
    [_openButton addTarget:self action:@selector(openTapped) forControlEvents:UIControlEventTouchUpInside];

    _dismissButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_dismissButton setTitle:@"Dismiss" forState:UIControlStateNormal];
    [_dismissButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _dismissButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
    _dismissButton.backgroundColor = [UIColor colorWithWhite:0.22 alpha:1.0];
    _dismissButton.layer.cornerRadius = 11;
    [_dismissButton addTarget:self action:@selector(dismissTapped) forControlEvents:UIControlEventTouchUpInside];

    for (UIView *view in @[_iconView,_appLabel,_timeLabel,_titleLabel,_bodyLabel,_openButton,_dismissButton]) [self addSubview:view];

    [self addTarget:self action:@selector(cardTapped) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPressed:)];
    longPress.minimumPressDuration = 0.35;
    [self addGestureRecognizer:longPress];
    _doubleTap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(doubleTapDismiss:)];
    _doubleTap.numberOfTapsRequired=2;
    _doubleTap.delegate=self;
    _doubleTap.cancelsTouchesInView=YES;
    [self addGestureRecognizer:_doubleTap];
    _compactSwipeDown=[[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(compactSwipeDismiss:)];
    _compactSwipeDown.direction=UISwipeGestureRecognizerDirectionDown;
    _compactSwipeDown.numberOfTouchesRequired=1;
    _compactSwipeDown.delegate=self;
    _compactSwipeDown.cancelsTouchesInView=YES;
    [self addGestureRecognizer:_compactSwipeDown];
    _nativeActionScroll=[UIScrollView new];
    _nativeActionScroll.showsHorizontalScrollIndicator=NO;
    _nativeActionScroll.alwaysBounceHorizontal=NO;
    _nativeActionScroll.hidden=YES;
    [self addSubview:_nativeActionScroll];
    _nativeActionStatus=[UILabel new];
    _nativeActionStatus.font=[UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    _nativeActionStatus.textColor=UIColor.secondaryLabelColor;
    _nativeActionStatus.textAlignment=NSTextAlignmentCenter;
    _nativeActionStatus.adjustsFontSizeToFitWidth=YES;
    _nativeActionStatus.minimumScaleFactor=.65;
    _nativeActionStatus.hidden=YES;
    [self addSubview:_nativeActionStatus];
    _replyField=[UITextField new];
    _replyField.borderStyle=UITextBorderStyleRoundedRect;
    _replyField.placeholder=@"Type your reply";
    _replyField.textColor=UIColor.labelColor;
    _replyField.backgroundColor=UIColor.systemBackgroundColor;
    _replyField.font=[UIFont systemFontOfSize:14];
    _replyField.hidden=YES;
    _replyField.accessibilityLabel=@"Notification reply";
    [self addSubview:_replyField];
    [_replyField addTarget:self action:@selector(retryReplyFocus) forControlEvents:UIControlEventTouchDown];
    _replySend=[UIButton buttonWithType:UIButtonTypeSystem];
    [_replySend setTitle:@"Send" forState:UIControlStateNormal];
    [_replySend setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _replySend.backgroundColor=UIColor.systemBlueColor;
    _replySend.layer.cornerRadius=16;
    [_replySend addTarget:self action:@selector(submitReply) forControlEvents:UIControlEventTouchUpInside];
    _replySend.hidden=YES; [self addSubview:_replySend];
    _replyCancel=[UIButton buttonWithType:UIButtonTypeSystem];
    [_replyCancel setTitle:@"×" forState:UIControlStateNormal];
    _replyCancel.accessibilityLabel=@"Cancel reply";
    [_replyCancel setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _replyCancel.backgroundColor=[UIColor colorWithWhite:.22 alpha:1];
    _replyCancel.layer.cornerRadius=16;
    [_replyCancel addTarget:self action:@selector(cancelReply) forControlEvents:UIControlEventTouchUpInside];
    _replyCancel.hidden=YES; [self addSubview:_replyCancel];

    if (@available(iOS 15.0, *)) {
        self.openButton.configuration = nil;
        self.dismissButton.configuration = nil;
    }
    [self.openButton setTitle:@"Open" forState:UIControlStateNormal];
    [self.dismissButton setTitle:@"Dismiss" forState:UIControlStateNormal];
    self.openButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    self.openButton.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    self.dismissButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    self.dismissButton.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    self.openButton.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.dismissButton.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.openButton.titleEdgeInsets = UIEdgeInsetsZero;
    self.dismissButton.titleEdgeInsets = UIEdgeInsetsZero;
    self.openButton.contentEdgeInsets = UIEdgeInsetsZero;
    self.dismissButton.contentEdgeInsets = UIEdgeInsetsZero;
    self.openButton.backgroundColor = UIColor.systemBlueColor;
    self.dismissButton.backgroundColor = [UIColor colorWithWhite:0.22 alpha:1.0];
    self.openButton.layer.cornerRadius = 11.0;
    self.dismissButton.layer.cornerRadius = 11.0;
    self.openButton.clipsToBounds = YES;
    self.dismissButton.clipsToBounds = YES;
    [self applyAppearance];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.backgroundEffectView.frame = self.bounds;
    self.backgroundTintView.frame = self.bounds;
    CGFloat reserve = NANIsDocked() ? NANDockReserve() : 0.0;
    CGFloat contentHeight = MAX(0.0, self.bounds.size.height - reserve);
    BOOL docked = reserve > 0.0 && self.bounds.size.width >= 190.0 && contentHeight >= 50.0;
    if (!docked) { reserve = 0.0; contentHeight = self.bounds.size.height; }
    self.apertureCap.hidden = !docked;
    if (docked) {
        self.layer.cornerRadius = 0;
        if (NANShapeStyle()==4) {
            self.apertureCap.hidden=(NANInteger(@"NotificationIslandAppearanceMode",0,0,3)==0);
            CGFloat coverW=MIN(166.0,self.bounds.size.width-8.0);
            CGFloat coverH=MIN(40.0,reserve-6.0);
            self.apertureCap.frame=CGRectMake((self.bounds.size.width-coverW)*.5,1.0,coverW,coverH);
            self.apertureCap.layer.cornerRadius=coverH*.5;
            self.apertureCap.layer.cornerCurve=kCACornerCurveContinuous;
        } else {
            self.apertureCap.frame = CGRectMake(0,0,self.bounds.size.width,reserve);
            self.apertureCap.layer.cornerRadius=0;
        }
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.apertureMask.frame = self.bounds;
        self.apertureMask.path = NANDockPath(self.bounds,reserve).CGPath;
        self.layer.mask = self.apertureMask;
        [CATransaction commit];
    } else {
        self.layer.mask = nil;
        self.layer.cornerRadius = MIN(NANFloat(@"NotificationIslandCornerRadius",32,16,40),MIN(self.bounds.size.height/2.0,self.bounds.size.width/2.0));
    }
    CGFloat actionHeight = NANExpanded && !self.lastActionLocked && self.nativeActions.count &&
        NANBool(@"NotificationIslandNativeActions",YES) && contentHeight >= 171 ? 46.0 : 0.0;
    // Keep the old text area and add the app action strip above the fallback row.
    contentHeight -= actionHeight;
    self.openButton.layer.cornerRadius=MIN(19.0,NANFloat(@"NotificationIslandCornerRadius",32,16,40)*.6);
    self.dismissButton.layer.cornerRadius=self.openButton.layer.cornerRadius;
    for (UIButton *b in self.nativeActionButtons) b.layer.cornerRadius=self.openButton.layer.cornerRadius;
    NSInteger shape=NANShapeStyle();
    if (!docked) {
        self.layer.cornerCurve=kCACornerCurveContinuous;
        if (shape==2 && !NANExpanded) self.layer.cornerRadius=MIN(self.bounds.size.height*.5,self.bounds.size.width*.5);
        if (shape==3) self.layer.cornerRadius=MIN(NANFloat(@"NotificationIslandCornerRadius",32,16,40),MIN(self.bounds.size.height*.5,self.bounds.size.width*.5));
    }
    self.layer.borderWidth=(!docked && shape==3)?1.0/UIScreen.mainScreen.scale:0;
    self.layer.borderColor=[UIColor colorWithWhite:1 alpha:.22].CGColor;
    CGFloat expandedScale = NANFloat(@"NotificationIslandTextScale", 1.0, 0.80, 1.35);
    CGFloat scale = NANExpanded ? expandedScale : NANFloat(@"NotificationIslandCompactTextScale", expandedScale, 0.75, 1.50);
    CGFloat pad = 11;
    CGFloat icon = NANExpanded ? 26.0 : 24.0;
    CGFloat compactHeaderHeight=18.0;
    CGFloat iconHeaderY = NANExpanded ? 12.0 : 9.0;
    CGFloat iconY = iconHeaderY + ((NANExpanded?18.0:compactHeaderHeight) - icon) * .5;
    self.iconView.frame = CGRectIntegral(CGRectMake(pad, iconY, icon, icon));
    self.iconView.layer.cornerRadius = icon * .24;

    CGFloat textX = CGRectGetMaxX(self.iconView.frame) + 10.0;
    CGFloat right = NANExpanded ? 14.0 : 12.0;
    CGFloat headerY = NANExpanded ? 12.0 : 9.0;
    CGFloat headerHeight = NANExpanded ? 18.0 : compactHeaderHeight;
    CGFloat timeWidth = MIN(NANExpanded ? 126.0 : 106.0, self.bounds.size.width * 0.28);
    CGFloat headerGap = 10.0;
    CGFloat timeX = self.bounds.size.width - right - timeWidth;
    CGFloat appWidth = MAX(0.0, timeX - headerGap - textX);
    self.timeLabel.frame = CGRectMake(timeX, headerY, timeWidth, headerHeight);
    self.appLabel.frame = CGRectMake(textX, headerY, appWidth, headerHeight);
    self.appLabel.font = [UIFont systemFontOfSize:13 * (NANExpanded ? expandedScale : 1.0) weight:UIFontWeightSemibold];
    self.timeLabel.font = [UIFont systemFontOfSize:10.5 * (NANExpanded ? expandedScale : 1.0) weight:UIFontWeightMedium];
    self.timeLabel.adjustsFontSizeToFitWidth = YES;
    self.timeLabel.minimumScaleFactor = 0.78;
    self.timeLabel.baselineAdjustment = UIBaselineAdjustmentAlignCenters;

    if (NANExpanded) {
        CGFloat buttonHeight = 38;
        CGFloat buttonY = contentHeight - buttonHeight - 10;
        CGFloat available = self.bounds.size.width - textX - right;
        self.titleLabel.frame = CGRectMake(textX, 36, available, 19);
        self.bodyLabel.frame = CGRectMake(textX, 58, available, MAX(0, buttonY - 62));
        CGFloat buttonWidth = (self.bounds.size.width - 30) / 2.0;
        self.openButton.frame = CGRectMake(10, buttonY, buttonWidth, buttonHeight);
        self.dismissButton.frame = CGRectMake(CGRectGetMaxX(self.openButton.frame) + 10, buttonY, buttonWidth, buttonHeight);
        self.openButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
        self.dismissButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
        self.openButton.titleLabel.textAlignment = NSTextAlignmentCenter;
        self.dismissButton.titleLabel.textAlignment = NSTextAlignmentCenter;
        [self.openButton setNeedsLayout];
        [self.dismissButton setNeedsLayout];
        self.titleLabel.hidden = NO;
        self.openButton.hidden = NO;
        self.dismissButton.hidden = NO;
        self.bodyLabel.numberOfLines = 3;
    } else {
        self.titleLabel.hidden = YES;
        self.openButton.hidden = YES;
        self.dismissButton.hidden = YES;
        CGFloat bodyY=MAX(30.0,headerY+headerHeight+2.0);
        self.bodyLabel.frame = CGRectMake(textX, bodyY, MAX(0, self.bounds.size.width - textX - right), MAX(0,contentHeight-bodyY-4.0));
        self.bodyLabel.numberOfLines = 1;
    }
    self.titleLabel.font = [UIFont systemFontOfSize:13 * (NANExpanded ? expandedScale : 1.0) weight:UIFontWeightSemibold];
    self.bodyLabel.font = [UIFont systemFontOfSize:12 * scale weight:UIFontWeightRegular];
    BOOL replying=self.replyAction && actionHeight>0 && !self.lastActionLocked;
    self.replyField.hidden=YES; self.replySend.hidden=YES; self.replyCancel.hidden=YES;
    self.nativeActionScroll.hidden = actionHeight==0 || !self.nativeActionStatus.hidden || replying;
    if (actionHeight==0) self.nativeActionStatus.hidden=YES;
    if (actionHeight>0) {
        CGFloat actionY=CGRectGetMinY(self.openButton.frame);
        CGFloat stripW=MAX(0,self.bounds.size.width-20.0);
        self.nativeActionScroll.frame=CGRectMake(10,actionY+reserve,stripW,38);
        self.nativeActionStatus.frame=self.nativeActionScroll.frame;
        CGFloat replyY=actionY+reserve;
        CGFloat fieldW=MAX(40,stripW-104);
        self.replyField.frame=CGRectMake(10,replyY,fieldW,38);
        self.replySend.frame=CGRectMake(16+fieldW,replyY,62,38);
        self.replyCancel.frame=CGRectMake(84+fieldW,replyY,30,38);
        CGFloat x=0, gap=8;
        CGFloat equal=(stripW-gap*MAX(0,(NSInteger)self.nativeActionButtons.count-1))/MAX(1,self.nativeActionButtons.count);
        for (UIButton *button in self.nativeActionButtons) {
            CGFloat width=MAX(86,MIN(190,MAX(equal,[button.titleLabel.text sizeWithAttributes:@{NSFontAttributeName:button.titleLabel.font}].width+24)));
            button.frame=CGRectMake(x,0,width,38); x+=width+gap;
        }
        self.nativeActionScroll.contentSize=CGSizeMake(MAX(stripW,x-gap),38);
        self.openButton.frame=CGRectOffset(self.openButton.frame,0,actionHeight);
        self.dismissButton.frame=CGRectOffset(self.dismissButton.frame,0,actionHeight);
    }
    if (docked) {
        for (UIView *v in @[self.iconView,self.appLabel,self.timeLabel,self.titleLabel,self.bodyLabel,self.openButton,self.dismissButton])
            v.frame = CGRectOffset(v.frame,0,reserve);
    }
}

- (void)applyAppearance {
    NSInteger mode = NANInteger(@"NotificationIslandAppearanceMode", 0, 0, 3);
    CGFloat strength = NANFloat(@"NotificationIslandBlurStrength", 0.55, 0.20, 1.00);
    CGFloat opacity = NANFloat(@"NotificationIslandBackgroundOpacity", 0.98, 0.55, 1.00);

    UIColor *primary=mode==2?UIColor.blackColor:UIColor.whiteColor;
    self.appLabel.textColor=primary; self.titleLabel.textColor=primary;
    self.bodyLabel.textColor=[primary colorWithAlphaComponent:.86];
    self.timeLabel.textColor=[primary colorWithAlphaComponent:.58];
    self.backgroundEffectView.hidden = (mode == 0);
    self.backgroundTintView.hidden = NO;

    if (mode == 0) {
        self.backgroundEffectView.effect = nil;
        self.backgroundTintView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:opacity];
    } else {
        BOOL light = (mode == 2);
        UIBlurEffectStyle style;
        if (mode == 3) {
            style = UIBlurEffectStyleSystemUltraThinMaterialDark;
        } else if (strength < 0.40) {
            style = light ? UIBlurEffectStyleSystemUltraThinMaterialLight : UIBlurEffectStyleSystemUltraThinMaterialDark;
        } else if (strength < 0.75) {
            style = light ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark;
        } else {
            style = light ? UIBlurEffectStyleSystemChromeMaterialLight : UIBlurEffectStyleSystemChromeMaterialDark;
        }
        self.backgroundEffectView.effect = [UIBlurEffect effectWithStyle:style];
        if (mode == 3) {
            self.backgroundTintView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.18 * opacity];
        } else if (light) {
            self.backgroundTintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10 * opacity];
        } else {
            self.backgroundTintView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:(0.16 + (0.16 * strength)) * opacity];
        }
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    if (recognizer==self.compactSwipeDown) {
        if (NANExpanded || NANAnimating || NANClosing || self.replyAction || NANIslandView!=self) return NO;
        for (UIView *v=touch.view; v && v!=self; v=v.superview) {
            if ([v isKindOfClass:UIControl.class] || v==self.nativeActionScroll) return NO;
        }
        return YES;
    }
    if (recognizer != self.doubleTap) return YES;
    if (!NANExpanded || NANAnimating || NANClosing) return NO;
    for (UIView *v=touch.view; v && v!=self; v=v.superview) {
        if ([v isKindOfClass:UIControl.class] || v==self.nativeActionScroll) return NO;
    }
    return YES;
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
    if (recognizer==self.compactSwipeDown)
        return !NANExpanded && !NANAnimating && !NANClosing && !self.replyAction && NANIslandView==self;
    return YES;
}
- (void)compactSwipeDismiss:(UISwipeGestureRecognizer *)recognizer {
    if (recognizer.state!=UIGestureRecognizerStateRecognized || NANExpanded || NANAnimating ||
        NANClosing || self.replyAction || NANIslandView!=self) return;
    // Dismiss only our presentation. Do not clear the stock notification.
    [self dismissTapped];
}
- (void)doubleTapDismiss:(UITapGestureRecognizer *)recognizer {
    if (recognizer.state==UIGestureRecognizerStateRecognized && NANExpanded && !NANAnimating) NANAnimateDismiss();
}
- (void)buildNativeActions {
    self.nativeActions=[NANCurrentModel[@"nativeActions"] isKindOfClass:NSArray.class] ? NANCurrentModel[@"nativeActions"] : @[];
    for (UIView *v in self.nativeActionScroll.subviews.copy) [v removeFromSuperview];
    NSMutableArray *buttons=[NSMutableArray new];
    NSInteger i=0;
    for (id action in self.nativeActions) {
        UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
        NSString *title=NANString(action,@[@"title"]);
        [b setTitle:title forState:UIControlStateNormal];
        b.accessibilityLabel=title; b.tag=i++;
        b.titleLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        b.titleLabel.adjustsFontSizeToFitWidth=YES;
        b.titleLabel.minimumScaleFactor=.75;
        b.backgroundColor=[UIColor colorWithWhite:.22 alpha:1];
        UIColor *t=[NANSafeValue(action,@"destructiveAction") boolValue]?UIColor.systemRedColor:UIColor.whiteColor;
        [b setTitleColor:t forState:UIControlStateNormal];
        b.layer.cornerRadius=10;
        [b addTarget:self action:@selector(nativeActionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.nativeActionScroll addSubview:b]; [buttons addObject:b];
    }
    self.nativeActionButtons=buttons;
}
- (void)retryReplyFocus {
    if (self.replyAction && !NANIsUILocked() && NANIslandView==self) [self.replyHost focusField];
}
- (BOOL)showReplyHost {
    if (!self.replyAction || NANIsUILocked() || NANIslandView!=self) return NO;
    UIWindow *previous=nil;
    UIWindowScene *scene=nil;
    // Prefer the current key window's own active scene, never a background scene.
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
        if (![candidate isKindOfClass:UIWindowScene.class] ||
            candidate.activationState!=UISceneActivationStateForegroundActive) continue;
        UIWindowScene *ws=(UIWindowScene *)candidate;
        if (ws.screen!=UIScreen.mainScreen) continue;
        for (UIWindow *window in ws.windows) {
            if (window.isKeyWindow && window!=self.window && !window.hidden) {
                previous=window; scene=ws; break;
            }
        }
        if (previous) break;
    }
    if (!scene) scene=self.window.windowScene;
    if (!scene || scene.screen!=UIScreen.mainScreen) return NO;
    if (!previous) for (UIWindow *window in scene.windows) if (window.isKeyWindow) { previous=window; break; }
    NANReplyWindow *window=[[NANReplyWindow alloc] initWithWindowScene:scene];
    window.frame=scene.coordinateSpace.bounds;
    window.backgroundColor=UIColor.clearColor;
    window.windowLevel=MAX(UIWindowLevelAlert+1,self.window.windowLevel+1);
    NANReplyHostController *host=[NANReplyHostController new];
    window.rootViewController=host;
    [host loadViewIfNeeded];
    host.heading.text=[NSString stringWithFormat:@"Reply · %@",self.appLabel.text ?: @"Notification"];
    host.contextLabel.text=self.bodyLabel.text;
    [host.sendButton addTarget:self action:@selector(submitReply) forControlEvents:UIControlEventTouchUpInside];
    [host.cancelButton addTarget:self action:@selector(cancelReply) forControlEvents:UIControlEventTouchUpInside];
    [host.field addTarget:self action:@selector(submitReply) forControlEvents:UIControlEventEditingDidEndOnExit];
    self.replyPreviousKeyWindow=previous;
    self.replyWindow=window;
    self.replyHost=host;
    [window makeKeyAndVisible];
    self.hidden=YES;
    NNGlowCardChanged(YES);
    [host.view setNeedsLayout]; [host.view layoutIfNeeded];
    [host startDraftRendering];
    __weak typeof(self) weakSelf=self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf retryReplyFocus]; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.22*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
        typeof(self) card=weakSelf;
        if (card.replyWindow==window && !host.field.isFirstResponder) [card retryReplyFocus];
    });
    return YES;
}
- (void)finishReply {
    NANReplyWindow *window=self.replyWindow;
    UIWindow *previous=self.replyPreviousKeyWindow;
    BOOL wasKey=window.isKeyWindow;
    [self.replyHost.field resignFirstResponder];
    [self.replyHost stopDraftRendering];
    self.replyHost.field.text=@"";
    self.replyHost.contextLabel.text=@"";
    window.hidden=YES;
    window.rootViewController=nil;
    self.replyHost=nil; self.replyWindow=nil; self.replyPreviousKeyWindow=nil;
    self.hidden=NO;
    [self.replyField resignFirstResponder];
    self.replyField.text=@"";
    self.replyAction=nil;
    self.replyField.hidden=YES; self.replySend.hidden=YES; self.replyCancel.hidden=YES;
    if (wasKey && previous && !previous.hidden && previous.windowScene==window.windowScene) [previous makeKeyWindow];
}

- (void)willMoveToWindow:(UIWindow *)newWindow {
    if (!newWindow && self.replyAction) [self finishReply];
    [super willMoveToWindow:newWindow];
}
- (void)cancelReply {
    [self finishReply];
    [self setNeedsLayout];
    [NANHideTimer invalidate];
    NANHideTimer=[NSTimer scheduledTimerWithTimeInterval:NANDismissInterval() repeats:NO block:^(__unused NSTimer *timer){ NANAnimateDismiss(); }];
}
- (void)submitReply {
    if (!self.replyAction || self.actionSubmitted) return;
    NSString *text=[(self.replyHost.field.text ?: self.replyField.text) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length || text.length>4000) return;
    id action=self.replyAction;
    [self finishReply];
    [self executeRealAction:action text:text];
}
- (void)executeRealAction:(id)selected text:(NSString *)text {
    if (self.actionSubmitted || NANTestMode || NANIsUILocked() || NANAnimating || NANClosing ||
        !NANBool(@"NotificationIslandNativeActions",YES) || NANIslandView!=self || !NANExpanded) return;
    id request=NANCurrentModel[@"nativeRequest"];
    if (!NANRequestMatches(request)) return;
    NSString *identifier=NANString(selected,@[@"identifier"]);
    id liveAction=nil;
    for (id action in NANActionsForRequest(request)) {
        if ([NANString(action,@[@"identifier"]) isEqualToString:identifier]) { liveAction=action; break; }
    }
    if (!liveAction) return;
    NSNumber *behavior=NANSafeValue(liveAction,@"behavior");
    if (![behavior isKindOfClass:NSNumber.class] || (behavior.unsignedLongLongValue!=0 && behavior.unsignedLongLongValue!=1)) return;
    if ((behavior.unsignedLongLongValue==1)!= (text.length>0)) return;
    NSDictionary *parameters=text.length?@{UIUserNotificationActionResponseTypedTextKey:text}:nil;
    self.actionSubmitted=YES;
    [NANHideTimer invalidate]; NANHideTimer=nil;
    if (NANDispatchRealAction(request,liveAction,parameters)) {
        // Submission is not proof of delivery. The native system owns completion.
        NANAnimateDismiss();
    } else {
        // Do not offer an automatic retry of an uncertain submission.
        self.nativeActionStatus.text=@"Action unavailable";
        self.nativeActionStatus.hidden=NO;
        [self setNeedsLayout];
        NANHideTimer=[NSTimer scheduledTimerWithTimeInterval:4 repeats:NO block:^(__unused NSTimer *timer){ NANAnimateDismiss(); }];
    }
}
- (void)nativeActionTapped:(UIButton *)button {
    if (self.actionSubmitted || NANTestMode || NANIsUILocked() || NANAnimating || NANClosing ||
        !NANBool(@"NotificationIslandNativeActions",YES) || NANIslandView!=self || !NANExpanded) return;
    NSInteger index=button.tag;
    if (index<0 || index>=(NSInteger)self.nativeActions.count) return;
    id selected=self.nativeActions[index];
    NSNumber *behavior=NANSafeValue(selected,@"behavior");
    if (![behavior isKindOfClass:NSNumber.class]) return;
    if (behavior.unsignedLongLongValue==0) { [self executeRealAction:selected text:nil]; return; }
    if (behavior.unsignedLongLongValue!=1 || !self.window || self.replyAction) return;
    self.replyAction=selected;
    self.nativeActionStatus.hidden=YES;
    [NANHideTimer invalidate]; NANHideTimer=nil;
    [self setNeedsLayout]; [self layoutIfNeeded];
    if (![self showReplyHost]) {
        [self cancelReply];
        self.nativeActionStatus.text=@"Reply window unavailable";
        self.nativeActionStatus.hidden=NO;
        [self setNeedsLayout];
    }
}

- (void)applyModel:(NSDictionary *)model {
    [self buildNativeActions];
    self.bundleID = [model[@"bundleID"] isKindOfClass:NSString.class] ? model[@"bundleID"] : @"";
    self.fingerprint = NANFingerprint(model);
    self.iconView.image = NANApplicationIcon(self.bundleID);
    self.appLabel.text = [model[@"appName"] isKindOfClass:NSString.class] ? model[@"appName"] : @"Notification";
    self.timeLabel.text = [model[@"time"] isKindOfClass:NSString.class] ? model[@"time"] : @"Now";
    [self applyAppearance];
    [self applyPrivacy];
}

- (void)applyPrivacy {
    NSDictionary *model = NANCurrentModel;
    BOOL locked = NANIsUILocked();
    self.openButton.enabled = !locked || NANTestMode;
    // Do not reveal or enable application actions while authentication is
    // required. Reflow when authentication changes, not on every timer tick.
    if (locked != self.lastActionLocked) {
        self.lastActionLocked=locked;
        self.nativeActionStatus.hidden=YES;
        if (locked) {
            self.nativeActionScroll.hidden=YES;
            if (self.replyAction) [self cancelReply];
        }
        if (!NANAnimating && !NANClosing && NANExpanded) [self setExpanded:YES animated:NO];
        [self setNeedsLayout];
    }
    NSString *title = [model[@"title"] isKindOfClass:NSString.class] ? model[@"title"] : @"";
    NSString *body = [model[@"body"] isKindOfClass:NSString.class] ? model[@"body"] : @"";
    if (locked) {
        self.titleLabel.text = @"Notification";
        self.bodyLabel.text = @"Content hidden while locked";
    } else {
        self.titleLabel.text = title.length ? title : self.appLabel.text;
        self.bodyLabel.text = body.length ? body : (title.length ? title : @"New notification");
    }
}

- (void)setExpanded:(BOOL)expanded animated:(BOOL)animated {
    if (NANAnimating) return;
    CGRect frame = NANFrame(expanded);
    if (CGRectIsEmpty(frame)) return;
    NANExpanded = expanded;
    void (^changes)(void) = ^{
        self.frame = frame;
        self.layer.cornerRadius = MIN(NANFloat(@"NotificationIslandCornerRadius",32,16,40),MIN(frame.size.height/2.0,frame.size.width/2.0));
        [self applyAppearance];
        [self setNeedsLayout];
        [self layoutIfNeeded];
    };
    if (animated) {
        [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.88 initialSpringVelocity:0.12 options:UIViewAnimationOptionCurveEaseInOut animations:changes completion:nil];
    } else changes();
    if (NANIslandView == self) NNGlowCardChanged(animated);
}

- (void)cardTapped {
    if (!NANExpanded) {
        [self setExpanded:YES animated:YES];
        [NANHideTimer invalidate];
        NANHideTimer = [NSTimer scheduledTimerWithTimeInterval:NANDismissInterval() repeats:NO block:^(__unused NSTimer *timer) { NANAnimateDismiss(); }];
    }
}

- (void)longPressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) [self setExpanded:!NANExpanded animated:YES];
}

- (void)openTapped {
    if (NANTestMode) { NANTestMode=NO; NANRemoveIsland(); return; }
    if (NANOpeningApplication || NANIsUILocked() || NANIslandView!=self || !self.bundleID.length) return;
    NSString *bundle=[self.bundleID copy];
    NANOpeningApplication=YES;
    // Close the custom overlay first, retaining native notification history.
    NANRemoveIsland();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.05*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
        if (NANIsUILocked() || !NANBool(@"NotificationIslandEnabled",YES)) {
            NANOpeningApplication=NO;
            return;
        }
        // Keep potentially blocking LaunchServices IPC away from the UI thread.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
            @try {
                Class cls=NSClassFromString(@"LSApplicationWorkspace");
                SEL shared=NSSelectorFromString(@"defaultWorkspace");
                id workspace=(cls && [cls respondsToSelector:shared])?((id(*)(id,SEL))objc_msgSend)(cls,shared):nil;
                SEL selector=NSSelectorFromString(@"openApplicationWithBundleID:");
                if ([workspace respondsToSelector:selector]) ((BOOL(*)(id,SEL,id))objc_msgSend)(workspace,selector,bundle);
            } @catch (__unused NSException *exception) {}
            dispatch_async(dispatch_get_main_queue(), ^{ NANOpeningApplication=NO; });
        });
    });
}

- (void)dismissTapped {
    // Closing the overlay must not hide, clear, or defer the stock list item.
    NANAnimateDismiss();
}

@end

static void NANRemoveIslandOnMain(void) {
    NANReassertSuppressedBanners();
    ++NANAnimationGeneration;
    NANAnimating = NO;
    NANClosing = NO;
    [NANIslandView.layer removeAllAnimations];
    [NANHideTimer invalidate]; NANHideTimer = nil;
    [NANPrivacyTimer invalidate]; NANPrivacyTimer = nil;
    if ([NANIslandView isKindOfClass:NANNotificationCard.class]) [(NANNotificationCard *)NANIslandView finishReply];
    BOOL hadCard = NANIslandView != nil;
    [NANIslandView removeFromSuperview];
    NANIslandView = nil;
    NANCurrentModel = nil;
    NANCurrentShortLook = nil;
    NANExpanded = NO;
    NANTestMode = NO;
    if (hadCard) NNGlowCardChanged(YES);
}

// Uses the frame the card is heading to, not the presentation layer, so the
// glow can start while the card is still springing out of the cutout.
UIBezierPath *NNIslandCardOutline(void) {
    UIView *card = NANIslandView;
    UIWindow *window = NANSystemWindow;
    if (!card || !window || NANClosing || card.hidden || card.window != window) return nil;
    CGRect frame = NANFrame(NANExpanded);
    if (CGRectIsEmpty(frame)) return nil;
    CGRect bounds = CGRectMake(0, 0, CGRectGetWidth(frame), CGRectGetHeight(frame));
    CGFloat reserve = NANIsDocked() ? NANDockReserve() : 0.0;
    BOOL docked = reserve > 0.0 && CGRectGetWidth(bounds) >= 190.0 && CGRectGetHeight(bounds) - reserve >= 50.0;
    UIBezierPath *path;
    if (docked) path = NANDockPath(bounds, reserve);
    else {
        CGFloat limit = MIN(CGRectGetHeight(bounds) / 2.0, CGRectGetWidth(bounds) / 2.0);
        CGFloat radius = (NANShapeStyle() == 2 && !NANExpanded) ? limit : MIN(NANFloat(@"NotificationIslandCornerRadius",32,16,40), limit);
        path = [UIBezierPath bezierPathWithRoundedRect:bounds cornerRadius:radius];
    }
    CGPoint origin = [window convertPoint:frame.origin toCoordinateSpace:window.screen.coordinateSpace];
    if (!isfinite(origin.x) || !isfinite(origin.y)) return nil;
    [path applyTransform:CGAffineTransformMakeTranslation(origin.x, origin.y)];
    return path;
}

static void NANRemoveIsland(void) {
    if (NSThread.isMainThread) NANRemoveIslandOnMain();
    else dispatch_async(dispatch_get_main_queue(), ^{ NANRemoveIslandOnMain(); });
}

// The aperture is a physical cutout. On the target 14 Pro Max the
// portrait capsule is approximately 126 x 37 pt at the top center.
// Use a local transform rather than modifying Apple's own aperture view.
static CGAffineTransform NANIslandOriginTransform(CGRect target) {
    UIWindow *window = NANSystemWindow;
    CGRect bounds = window.bounds;
    BOOL landscape = CGRectGetWidth(bounds) > CGRectGetHeight(bounds);
    if (landscape || UIAccessibilityIsReduceMotionEnabled())
        return CGAffineTransformIdentity;
    CGFloat anchorX = CGRectGetMidX(bounds);
    CGFloat anchorY = CGRectGetMinY(bounds) + MAX(29.0, MIN(38.0, window.safeAreaInsets.top * 0.60));
    CGFloat sx = MIN(1.0, 126.0 / MAX(CGRectGetWidth(target), 1.0));
    CGFloat sy = MIN(1.0, 37.0 / MAX(CGRectGetHeight(target), 1.0));
    return CGAffineTransformMake(sx, 0, 0, sy,
        anchorX - CGRectGetMidX(target), anchorY - CGRectGetMidY(target));
}

static void NANAnimateShow(NANNotificationCard *card) {
    if (!NANBool(@"NotificationIslandAnimationEnabled", YES)) return;
    CGRect target = card.frame;
    NSUInteger generation = ++NANAnimationGeneration;
    NANAnimating = YES;
    NANClosing = NO;
    NANAnimationWindowBounds = NANSystemWindow.bounds;
    NANAnimationTargetFrame = target;
    card.userInteractionEnabled = NO;
    card.transform = NANIslandOriginTransform(target);
    card.alpha = 0.0;
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    NSTimeInterval duration = reduce ? 0.18 : 0.36;
    [UIView animateWithDuration:duration delay:0 usingSpringWithDamping:0.88 initialSpringVelocity:0.0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        card.transform = CGAffineTransformIdentity;
        card.alpha = 1.0;
    } completion:^(__unused BOOL finished) {
        if (generation != NANAnimationGeneration || NANIslandView != card || NANClosing) return;
        NANAnimating = NO;
        card.transform = CGAffineTransformIdentity;
        card.alpha = 1.0;
        card.userInteractionEnabled = YES;
        [card setExpanded:NANExpanded animated:NO];
    }];
}

static void NANAnimateDismiss(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ NANAnimateDismiss(); });
        return;
    }
    if (NANClosing) return;
    NANReassertSuppressedBanners();
    NANNotificationCard *card = (NANNotificationCard *)NANIslandView;
    if (!card || !NANBool(@"NotificationIslandAnimationEnabled", YES)) {
        NANRemoveIslandOnMain();
        return;
    }
    [NANHideTimer invalidate]; NANHideTimer = nil;
    CGRect target = NANFrame(NANExpanded);
    if (CGRectIsEmpty(target)) { NANRemoveIslandOnMain(); return; }
    NSUInteger generation = ++NANAnimationGeneration;
    NANClosing = YES;
    NANAnimating = YES;
    NNGlowCardChanged(YES);
    NANAnimationWindowBounds = NANSystemWindow.bounds;
    NANAnimationTargetFrame = target;
    card.userInteractionEnabled = NO;
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0.16 : 0.28 delay:0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
        card.transform = NANIslandOriginTransform(target);
        card.alpha = 0.0;
    } completion:^(__unused BOOL finished) {
        if (generation == NANAnimationGeneration && NANIslandView == card) NANRemoveIslandOnMain();
    }];
}

static void NANStartTimers(void) {
    [NANHideTimer invalidate];
    NSTimeInterval duration = NANDismissInterval();
    NANHideTimer = [NSTimer scheduledTimerWithTimeInterval:duration repeats:NO block:^(__unused NSTimer *timer) { NANAnimateDismiss(); }];
    [NANPrivacyTimer invalidate];
    NANPrivacyTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(__unused NSTimer *timer) {
        if ([NANIslandView isKindOfClass:NANNotificationCard.class]) [(NANNotificationCard *)NANIslandView applyPrivacy];
    }];
}

@interface NNCardWindow : UIWindow
@end
@implementation NNCardWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return (hit == self || hit == self.rootViewController.view) ? nil : hit;
}
- (void)layoutSubviews { [super layoutSubviews]; NANReflow(self); }
@end
static void NANEnsureWindow(void) {
    if (NANSystemWindow && (NANHasAperture || NANOwnWindow.windowScene)) return;
    UIWindowScene *scene = nil;
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
        if (![candidate isKindOfClass:UIWindowScene.class] || ((UIWindowScene *)candidate).screen != UIScreen.mainScreen) continue;
        scene = (UIWindowScene *)candidate;
        if (candidate.activationState == UISceneActivationStateForegroundActive) break;
    }
    if (!scene) return;
    NANOwnWindow.hidden = YES;
    NNCardWindow *window = [[NNCardWindow alloc] initWithWindowScene:scene];
    window.frame = scene.coordinateSpace.bounds;
    window.windowLevel = UIWindowLevelAlert + 100.0;
    window.backgroundColor = UIColor.clearColor;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.clearColor;
    root.view.userInteractionEnabled = NO;
    window.rootViewController = root;
    window.hidden = NO;
    NANOwnWindow = window;
    NANSystemWindow = window;
}

static BOOL NANPresentModel(NSDictionary *model, UIViewController *shortLook) {
    // UIKit lifecycle callbacks and the preview handler run on the main queue.
    if (!NSThread.isMainThread || !NNLicensed()) return NO;
    NANEnsureWindow();
    if ( !NANBool(@"NotificationIslandEnabled", YES) ||
        !model || !NANSystemWindow || CGRectIsEmpty(NANFrame(NO))) return NO;
    NSString *fingerprint = NANFingerprint(model);
    BOOL test = [model[@"test"] boolValue];
    if (!test && !fingerprint.length) return NO;
    if (!test && [NANSeenFingerprints containsObject:fingerprint]) {
        // A repeated callback is safe to suppress only while its island exists.
        return NANIslandView && [NANFingerprint(NANCurrentModel) isEqualToString:fingerprint];
    }
    if ([NANIslandView isKindOfClass:NANNotificationCard.class] && ((NANNotificationCard *)NANIslandView).replyAction) return NO;
    NANRemoveIslandOnMain();
    NANTestMode = test;
    NANCurrentModel = model;
    NANCurrentShortLook = shortLook;
    NANNotificationCard *card = [[NANNotificationCard alloc] initWithFrame:CGRectZero];
    [NANSystemWindow addSubview:card];
    NANIslandView = card;
    [card applyModel:model];
    [card setExpanded:NO animated:NO];
    if (CGRectIsEmpty(card.frame)) { NANRemoveIslandOnMain(); return NO; }
    [NANSystemWindow bringSubviewToFront:card];
    if (!test) {
        [NANSeenFingerprints addObject:fingerprint];
        while (NANSeenFingerprints.count > 256) [NANSeenFingerprints removeObjectAtIndex:0];
    }
    NANAnimateShow(card);
    NANStartTimers();
    NNGlowCardChanged(YES);
    return YES;
}

static NSDictionary *NANModelForRequest(id request) {
    if (!request) return nil;
    NSString *bundleID = NANString(request, @[@"sectionIdentifier", @"_sectionIdentifier"]);
    id content = NANSafeValue(request, @"content");
    NSString *title = NANString(content, @[@"title", @"header", @"primaryText"]);
    NSString *body = NANString(content, @[@"message", @"body", @"secondaryText", @"summary"]);
    NSString *identifier = NANString(request, @[@"notificationIdentifier", @"requestIdentifier", @"identifier"]);
    NSDate *timestamp = NANSafeValue(request, @"timestamp");
    if (![timestamp isKindOfClass:NSDate.class]) timestamp = NANSafeValue(request, @"date");
    BOOL hasDate = [timestamp isKindOfClass:NSDate.class];
    if (!hasDate) timestamp = NSDate.date;
    if (!identifier.length && !hasDate) return nil;
    if (!identifier.length) identifier = [NSString stringWithFormat:@"%.0f", timestamp.timeIntervalSince1970 * 1000.0];
    NSString *fingerprint = hasDate ? [NSString stringWithFormat:@"%@|%@|%.0f", bundleID ?: @"", identifier, timestamp.timeIntervalSince1970 * 1000.0] : [NSString stringWithFormat:@"%@|%@", bundleID ?: @"", identifier];

    return @{
        @"bundleID": bundleID ?: @"",
        @"appName": NANApplicationName(bundleID),
        @"title": title ?: @"",
        @"body": body ?: @"",
        @"time": NANDateText(timestamp),
        @"fingerprint": fingerprint,
        @"deliveryDate": hasDate ? timestamp : NSNull.null,
        @"requestIdentifier": identifier ?: @"",
        @"nativeActions": NANActionsForRequest(request),
        @"nativeRequest": request
    };
}

static void NANPreferencesChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NANPreferenceCache = nil;
        if (!NANBool(@"NotificationIslandEnabled", YES)) { NANRestoreAllBanners(); NANRemoveIsland(); return; }
        if (!NANBool(@"NotificationIslandReplaceStockBanner", YES)) NANRestoreAllBanners();
        if ([NANIslandView isKindOfClass:NANNotificationCard.class]) {
            NANNotificationCard *card = (NANNotificationCard *)NANIslandView;
            [card setExpanded:NANExpanded animated:NO];
            [card applyAppearance];
            [card applyPrivacy];
            if (card.replyAction) {
                if (!NANBool(@"NotificationIslandNativeActions",YES)) [card cancelReply];
                else return;
            }
            [NANHideTimer invalidate];
            NANHideTimer = [NSTimer scheduledTimerWithTimeInterval:NANDismissInterval() repeats:NO block:^(__unused NSTimer *timer) { NANAnimateDismiss(); }];
        }
    });
}

static NSString *NANRandomPreviewBundle(void) {
    static NSMutableArray<NSString *> *bag;
    static NSSet<NSString *> *previousPool;
    static NSString *last;
    Class cls=NSClassFromString(@"LSApplicationWorkspace");
    id workspace=NANSafeValue(cls,@"defaultWorkspace");
    id apps=NANSafeValue(workspace,@"allApplications");
    NSMutableSet *pool=[NSMutableSet new];
    if ([apps isKindOfClass:NSArray.class]) for (id proxy in apps) {
        NSString *bundle=NANString(proxy,@[@"applicationIdentifier",@"bundleIdentifier"]);
        NSString *type=NANString(proxy,@[@"applicationType"]);
        id tags=NANSafeValue(proxy,@"appTags");
        if (!bundle.length || [bundle isEqualToString:@"com.apple.springboard"] ||
            [NANSafeValue(proxy,@"isPlaceholder") boolValue] ||
            ([tags respondsToSelector:@selector(containsObject:)] && [tags containsObject:@"hidden"])) continue;
        if (type.length && ![@[@"User",@"System"] containsObject:type]) continue;
        if (!NANString(proxy,@[@"localizedName",@"localizedShortName"]).length) continue;
        [pool addObject:bundle];
    }
    if (!pool.count) [pool addObject:@"com.apple.MobileSMS"];
    if (![pool isEqualToSet:previousPool] || !bag.count) {
        previousPool=[pool copy]; bag=[pool.allObjects mutableCopy];
        for (NSUInteger i=bag.count;i>1;i--) [bag exchangeObjectAtIndex:i-1 withObjectAtIndex:arc4random_uniform((uint32_t)i)];
        if (bag.count>1 && [bag.lastObject isEqualToString:last]) [bag exchangeObjectAtIndex:0 withObjectAtIndex:bag.count-1];
    }
    last=bag.lastObject; [bag removeLastObject];
    return last;
}
static void NANTest(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *identifier = [NSString stringWithFormat:@"test-%.0f", NSDate.date.timeIntervalSince1970 * 1000.0];
        NSString *sampleBundle=NANRandomPreviewBundle();
        NSDictionary *sample = @{
            @"bundleID": sampleBundle,
            @"appName": NANApplicationName(sampleBundle),
            @"title": @"Test Notification • Preview",
            @"body": @"Change the style, size, position or dismiss-time controls while this preview is visible. Tap to expand.",
            @"time": NANDateText(NSDate.date),
            @"fingerprint": identifier,
            @"test": @YES
        };
        BOOL presented = NANPresentModel(sample, nil);
        // Island is off or cannot be shown here: the glow is still testable.
        NNGlowTest(sampleBundle);
        if (!presented) return;
        [NANHideTimer invalidate];
        NANHideTimer = [NSTimer scheduledTimerWithTimeInterval:NANDismissInterval() repeats:NO block:^(__unused NSTimer *timer) { NANAnimateDismiss(); }];
    });
}

static BOOL NANMaintainBannerSuppression(UIViewController *controller,NSString *fingerprint) {
    if (!controller.isViewLoaded) return NO;
    UIView *view=controller.view;
    NSArray *state=objc_getAssociatedObject(view,&NANBannerSavedStateKey);
    if (!NANBannerReplacementEnabled() || !NANIsTransientBanner(controller) || !fingerprint.length) {
        NANRestoreBanner(view);
        [NANSuppressedControllers removeObject:controller];
        return NO;
    }
    if (state && ![state[3] isEqualToString:fingerprint]) {
        NANRestoreBanner(view);
        [NANSuppressedControllers removeObject:controller];
        state=nil;
    }
    if (state || [NANReplacedBannerFingerprints containsObject:fingerprint]) {
        NANSuppressBanner(controller,fingerprint);
        return YES;
    }
    return NO;
}
static void NANReassertSuppressedBanners(void) {
    for (UIViewController *controller in NANSuppressedControllers.allObjects) {
        if (!controller.isViewLoaded) {
            [NANSuppressedControllers removeObject:controller];
            continue;
        }
        NSDictionary *model=NANModelForRequest(NANSafeValue(controller,@"notificationRequest"));
        NANMaintainBannerSuppression(controller,NANFingerprint(model));
    }
}
static void NANMaybePresent(UIViewController *controller) {
    NSDictionary *model = NANModelForRequest(NANSafeValue(controller, @"notificationRequest"));
    NSString *fingerprint=NANFingerprint(model);
    if (NANMaintainBannerSuppression(controller,fingerprint)) return;
    if (!NANBool(@"NotificationIslandEnabled", YES) || !model) return;
    BOOL banner = NANIsTransientBanner(controller);
    if (NANIslandView && !NANTestMode && [NANFingerprint(NANCurrentModel) isEqualToString:NANFingerprint(model)] &&
        !banner && NANActionContextMatches(controller)) {
        NANCurrentShortLook=controller;
        return;
    }
    // List cells may be recycled while scrolling. Only consider fresh arrivals.
    if (!banner) {
        id date = model[@"deliveryDate"];
        if (![date isKindOfClass:NSDate.class] || fabs([date timeIntervalSinceNow]) > 3.0) return;
    }
    if (NANPresentModel(model, controller) && banner && NANBool(@"NotificationIslandReplaceStockBanner", YES)) {
        NANSuppressBanner(controller,fingerprint);
    }
}

NSString *NNAppName(NSString *bundleIdentifier) { return NANApplicationName(bundleIdentifier); }
NSDictionary *NNNotificationText(id request) {
    id content = NANSafeValue(request, @"content");
    return @{@"title": NANString(content, @[@"title", @"header", @"primaryText"]),
             @"body": NANString(content, @[@"message", @"body", @"secondaryText", @"summary"])};
}

BOOL NNIslandReplay(id request) {
    if (!request) {
        NANTest(NULL, NULL, NULL, NULL, NULL);
        return YES;
    }
    if (NANIsUILocked()) return NO;
    NSDictionary *model = NANModelForRequest(request);
    NSString *fingerprint = NANFingerprint(model);
    if (model && NANBool(@"NotificationIslandEnabled", YES)) {
        // It was seen when it arrived; let this one through again.
        [NANSeenFingerprints removeObject:fingerprint];
        if (NANPresentModel(model, nil)) {
            NNGlowTest(model[@"bundleID"]);
            return YES;
        }
    }
    // Native banner. Its appearance runs the glow through the usual hook.
    id destination = NANSafeValue(NANSafeValue(UIApplication.sharedApplication, @"notificationDispatcher"), @"bannerDestination");
    SEL post = NSSelectorFromString(@"postNotificationRequest:");
    if (!NANActionMethodMatches(destination, post, 3)) return NO;
    if (fingerprint.length) [NANReplacedBannerFingerprints removeObject:fingerprint];
    @try {
        ((void(*)(id,SEL,id))objc_msgSend)(destination, post, request);
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}

static void NANPrivacyStateChanged(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([NANIslandView isKindOfClass:NANNotificationCard.class]) [(NANNotificationCard *)NANIslandView applyPrivacy];
    });
}

static void NANReflow(UIWindow *self) {
    if (NANIslandView.superview == self) {
        CGRect target = NANFrame(NANExpanded);
        if (CGRectIsEmpty(target)) { NANRestoreAllBanners(); NANRemoveIslandOnMain(); return; }
        if (NANAnimating) {
            // Don't fight UIKit's in-flight transform. On rotation or safe-area
            // changes, cancel the old generation and snap safely to the new frame.
            if (CGRectEqualToRect(NANAnimationWindowBounds, self.bounds) &&
                CGRectEqualToRect(NANAnimationTargetFrame, target)) return;
            if (NANClosing) { NANRemoveIslandOnMain(); return; }
            ++NANAnimationGeneration;
            NANAnimating = NO;
            [NANIslandView.layer removeAllAnimations];
            NANIslandView.transform = CGAffineTransformIdentity;
            NANIslandView.alpha = 1.0;
            NANIslandView.userInteractionEnabled = YES;
        }
        if (!CGRectEqualToRect(target, NANIslandView.frame)) {
            NANIslandView.frame = target;
            NANIslandView.layer.cornerRadius = MIN(NANFloat(@"NotificationIslandCornerRadius",32,16,40),MIN(target.size.height/2.0,target.size.width/2.0));
            [NANIslandView setNeedsLayout];
            NNGlowCardChanged(NO);
        }
        [self bringSubviewToFront:NANIslandView];
    }
}
static void NANUseAperture(UIWindow *window) {
    if (!NANHasAperture) {
        NANHasAperture = YES;
        if (NANIslandView) NANRemoveIslandOnMain();
        NANOwnWindow.hidden = YES;
        NANOwnWindow = nil;
    }
    NANSystemWindow = window;
}

%group NNAperture
%hook SBSystemApertureWindow
- (void)didMoveToScreen:(UIScreen *)screen {
    %orig;
    if (screen == UIScreen.mainScreen) NANUseAperture(self);
}
- (void)layoutSubviews {
    %orig;
    if (self.screen != UIScreen.mainScreen) return;
    NANUseAperture(self);
    NANReflow(self);
}
%end
%end

%hook NCNotificationShortLookViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    NANMaybePresent(self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    NANMaybePresent(self);
    if (NSThread.isMainThread) NNGlowNotificationObserved(self);
    else dispatch_async(dispatch_get_main_queue(), ^{ NNGlowNotificationObserved(self); });
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (!self.isViewLoaded) return;
    // Avoid model work on ordinary notification list layout. Only already
    // suppressed controllers can require reassertion or recycling cleanup.
    if (objc_getAssociatedObject(self.view,&NANBannerSavedStateKey) ||
        [NANSuppressedControllers containsObject:self]) {
        NSDictionary *model=NANModelForRequest(NANSafeValue(self,@"notificationRequest"));
        NANMaintainBannerSuppression(self,NANFingerprint(model));
    }
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (self.isViewLoaded) NANRestoreBanner(self.view);
    [NANSuppressedControllers removeObject:self];
}
%end

%ctor {
    @autoreleasepool {
        %init;
        if (NSClassFromString(@"SBSystemApertureWindow")) {
            %init(NNAperture);
        }
        NANSeenFingerprints = [NSMutableOrderedSet orderedSet];
        NANSuppressedViews = [NSHashTable weakObjectsHashTable];
        NANSuppressedControllers=[NSHashTable weakObjectsHashTable];
        NANReplacedBannerFingerprints=[NSMutableOrderedSet orderedSet];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, NANPrivacyStateChanged, CFSTR("com.apple.springboard.lockstate"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, NANPreferencesChanged, (__bridge CFStringRef)NANPrefsChanged, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, NANTest, (__bridge CFStringRef)NANTestNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        NSLog(@"[Next Notify] " NN_VERSION " island engine loaded");
    }
}
