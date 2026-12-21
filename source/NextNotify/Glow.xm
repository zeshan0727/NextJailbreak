#import <AudioToolbox/AudioToolbox.h>
#import <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <math.h>
#import <objc/message.h>
#import "NNBridge.h"

static NSString *const UVNGDomain = @"com.nextsolution.unlockvibrate";
static CFStringRef const UVNGPreferencesChanged =
    CFSTR("com.nextsolution.unlockvibrate/preferences.changed");
static CFStringRef const UVNGTestIsland =
    CFSTR("com.nextsolution.unlockvibrate/test-notification-island");
static CFStringRef const UVNGTestScreen =
    CFSTR("com.nextsolution.unlockvibrate/test-notification-screen");
static CFStringRef const UVNGTestAOD =
    CFSTR("com.nextsolution.unlockvibrate/test-notification-aod");
static CFStringRef const UVNGTestBurning =
    CFSTR("com.nextsolution.unlockvibrate/test-notification-burning");

static BOOL UVNGEnabled = YES;
static BOOL UVNGMailEnabled = YES;
static BOOL UVNGMessagesEnabled = YES;
static BOOL UVNGWhatsAppEnabled = YES;
static BOOL UVNGOtherAppsEnabled = YES;
static BOOL UVNGLockEffectsEnabled = YES;
static BOOL UVNGShowAppIcon = YES;
static BOOL UVNGPulseEnabled = YES;
static BOOL UVNGRippleEnabled = YES;
static BOOL UVNGEdgeChaseEnabled = YES;
static BOOL UVNGCornerGlowEnabled = NO;
static BOOL UVNGSoftFlashEnabled = NO;
static BOOL UVNGHapticEnabled = NO;
static BOOL UVNGBurnInProtection = YES;
static BOOL UVNGChargingOnly = NO;
static NSInteger UVNGStyle = 0;
static NSInteger UVNGLockStyle = 0;
static NSInteger UVNGColorMode = 0;
static CGFloat UVNGDuration = 3.0;
static CGFloat UVNGIntensity = 0.85;
static CGFloat UVNGThickness = 3.0;
static CGFloat UVNGHue = 0.56;
static CGFloat UVNGAODDuration = 12.0;
static CGFloat UVNGLowBatteryCutoff = 10.0;
static NSInteger UVNGRepeatCount = 2;

static UIWindow *UVNGWindow = nil;
static UIView *UVNGCanvas = nil;
static NSDate *UVNGLastPresentation = nil;
static NSString *UVNGLastIdentifier = nil;
static NSUInteger UVNGGeneration = 0;
// Glow that wraps the Notify Island card (see "Card-following glow" below).
@class NNCardGlowView;
static BOOL UVNGFollowCard = YES;
static BOOL UVNGIslandEffectActive = NO;
static UIColor *UVNGIslandEffectColor = nil;
static CFTimeInterval UVNGIslandEffectDuration = 0;
static UIView *UVNGCutoutHost = nil;
static NNCardGlowView *UVNGCardGlow = nil;
static UIView *UVNGDot = nil;
static CGPoint UVNGDotHome;
static CGFloat UVNGIconSize, UVNGIconX, UVNGIconY, UVNGIconOpacity, UVNGIconGlow, UVNGSpeed, UVNGFireDepth, UVNGFireDensity;
static NSInteger UVNGIconMode, UVNGIconAnimation, UVNGIconShape, UVNGFireMode;
static BOOL UVNGIconAllStyles, UVNGFireBlack, UVNGFireEmbers;
static CFStringRef const UVNGTestSelected = CFSTR("com.nextsolution.notifyglow/test-selected");
static CFStringRef const UVNGTestIcon = CFSTR("com.nextsolution.notifyglow/test-icon");
static CFStringRef const UVNGTestIconMail = CFSTR("com.nextsolution.notifyglow/test-icon-mail");
static CFStringRef const UVNGTestIconMessages = CFSTR("com.nextsolution.notifyglow/test-icon-messages");
static CFStringRef const UVNGStop = CFSTR("com.nextsolution.notifyglow/stop");

static id UVNGCopyPreference(NSString *key) {
    CFPropertyListRef value = CFPreferencesCopyAppValue(
        (__bridge CFStringRef)key,
        (__bridge CFStringRef)UVNGDomain
    );
    return CFBridgingRelease(value);
}

static BOOL UVNGBool(NSString *key, BOOL fallback) {
    id value = UVNGCopyPreference(key);
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : fallback;
}

static CGFloat UVNGFloat(
    NSString *key,
    CGFloat fallback,
    CGFloat minimum,
    CGFloat maximum
) {
    id value = UVNGCopyPreference(key);
    CGFloat result = [value respondsToSelector:@selector(doubleValue)] ? [value doubleValue] : fallback;
    return isfinite(result) ? MAX(minimum, MIN(maximum, result)) : fallback;
}

static BOOL UVNGFloatingEnabled;
static BOOL UVNGFloatingMedicinePills;
static CGFloat UVNGFloatingSize, UVNGFloatingSensitivity, UVNGFloatingBounce, UVNGFloatingGlow;
static CGFloat UVNGFloatingSpeed, UVNGFloatingSmoothness, UVNGFloatingRotation;
static NSInteger UVNGFloatingMotionMode;
static BOOL UVNGFloatingAllApps;
static NSSet<NSString *> *UVNGFloatingSelectedApps;
static BOOL UVNGFloatingAppSelected(NSString *identifier){return identifier.length&&((UVNGFloatingMedicinePills&&[identifier isEqualToString:@"com.nextsolution.medtrack"])||UVNGFloatingAllApps||[UVNGFloatingSelectedApps containsObject:identifier.lowercaseString]);}
static void UVNGReloadPreferences(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)UVNGDomain);
    UVNGFloatingEnabled = UVNGBool(@"NotificationGlowFloatingEnabled", NO);
    UVNGFloatingMedicinePills = UVNGBool(@"NotificationGlowFloatingMedicinePills", NO);
    UVNGFloatingMotionMode = (NSInteger)UVNGFloat(@"NotificationGlowFloatingMotionMode",0,0,1);
    UVNGFloatingAllApps = UVNGBool(@"NotificationGlowFloatingAllApps", NO);
    id chosen = UVNGCopyPreference(@"NotificationGlowFloatingSelectedApps");
    NSMutableSet *selected=[NSMutableSet new];
    if([chosen isKindOfClass:NSArray.class])for(id item in chosen)if([item isKindOfClass:NSString.class])[selected addObject:[item lowercaseString]];
    UVNGFloatingSelectedApps=[selected copy];
    UVNGFloatingSize = UVNGFloat(@"NotificationGlowFloatingSize", 52, 28, 84);
    UVNGFloatingSensitivity = UVNGFloat(@"NotificationGlowFloatingSensitivity", 1.0, .2, 2.0);
    UVNGFloatingBounce = UVNGFloat(@"NotificationGlowFloatingBounce", .72, .05, .98);
    UVNGFloatingGlow = UVNGFloat(@"NotificationGlowFloatingGlow", .65, 0, 1);
    UVNGFloatingSpeed = UVNGFloat(@"NotificationGlowFloatingSpeed", 1.0, .25, 2.0);
    UVNGFloatingSmoothness = UVNGFloat(@"NotificationGlowFloatingSmoothness", .65, 0, 1);
    UVNGFloatingRotation = UVNGFloat(@"NotificationGlowFloatingRotation", .75, 0, 1.5);
    UVNGIconSize = UVNGFloat(@"NotificationGlowIconSize", 16, 12, 100);
    UVNGIconX = UVNGFloat(@"NotificationGlowIconX", 0, -1, 1);
    UVNGIconY = UVNGFloat(@"NotificationGlowIconY", 0, -1, 1);
    UVNGIconOpacity = UVNGFloat(@"NotificationGlowIconOpacity", 1, 0.1, 1);
    UVNGIconGlow = UVNGFloat(@"NotificationGlowIconGlow", 0.7, 0, 1);
    UVNGIconMode = (NSInteger)UVNGFloat(@"NotificationGlowIconMode", 0, 0, 2);
    UVNGIconAnimation = (NSInteger)UVNGFloat(@"NotificationGlowIconAnimation", 0, 0, 4);
    UVNGIconShape = (NSInteger)UVNGFloat(@"NotificationGlowIconShape", 0, 0, 2);
    UVNGIconAllStyles = UVNGBool(@"NotificationGlowIconAllStyles", NO);
    UVNGSpeed = UVNGFloat(@"NotificationGlowSpeed", 1, 0.5, 2);
    UVNGFireDepth = UVNGFloat(@"NotificationGlowFireDepth", 0.7, 0.2, 1);
    UVNGFireDensity = UVNGFloat(@"NotificationGlowFireDensity", 0.7, 0.2, 1);
    UVNGFireMode = (NSInteger)UVNGFloat(@"NotificationGlowFireMode", 0, 0, 2);
    UVNGFireBlack = UVNGBool(@"NotificationGlowFireBlack", YES);
    UVNGFireEmbers = UVNGBool(@"NotificationGlowFireEmbers", YES);
    UVNGEnabled = UVNGBool(@"NotificationGlowEnabled", YES);
    UVNGFollowCard = UVNGBool(@"NextNotifyGlowFollowsCard", YES);
    UVNGMailEnabled = UVNGBool(@"NotificationGlowMail", YES);
    UVNGMessagesEnabled = UVNGBool(@"NotificationGlowMessages", YES);
    UVNGWhatsAppEnabled = UVNGBool(@"NotificationGlowWhatsApp", YES);
    UVNGOtherAppsEnabled = UVNGBool(@"NotificationGlowOtherApps", YES);
    UVNGLockEffectsEnabled = UVNGBool(@"NotificationGlowLockEnabled", YES);
    UVNGShowAppIcon = UVNGBool(@"NotificationGlowShowIcon", YES);
    UVNGPulseEnabled = UVNGBool(@"NotificationGlowPulse", YES);
    UVNGRippleEnabled = UVNGBool(@"NotificationGlowRipple", YES);
    UVNGEdgeChaseEnabled = UVNGBool(@"NotificationGlowEdgeChase", YES);
    UVNGCornerGlowEnabled = UVNGBool(@"NotificationGlowCorners", NO);
    UVNGSoftFlashEnabled = UVNGBool(@"NotificationGlowSoftFlash", NO);
    UVNGHapticEnabled = UVNGBool(@"NotificationGlowHaptic", NO);
    UVNGBurnInProtection = UVNGBool(@"NotificationGlowBurnIn", YES);
    UVNGChargingOnly = UVNGBool(@"NotificationGlowChargingOnly", NO);
    UVNGStyle = (NSInteger)UVNGFloat(@"NotificationGlowStyle",0,0,14);
    UVNGLockStyle = (NSInteger)UVNGFloat(@"NotificationGlowLockStyle",0,0,14);
    UVNGColorMode = (NSInteger)UVNGFloat(@"NotificationGlowColorMode",0,0,1);
    UVNGDuration = UVNGFloat(@"NotificationGlowDuration", 3.0, 0.8, 10.0);
    UVNGIntensity =
        UVNGFloat(@"NotificationGlowIntensity", 0.85, 0.15, 1.0);
    UVNGThickness =
        UVNGFloat(@"NotificationGlowThickness", 3.0, 1.0, 10.0);
    UVNGHue = UVNGFloat(@"NotificationGlowHue", 0.56, 0.0, 1.0);
    UVNGAODDuration =
        UVNGFloat(@"NotificationGlowAODDuration", 12.0, 3.0, 60.0);
    UVNGLowBatteryCutoff =
        UVNGFloat(@"NotificationGlowLowBattery", 10.0, 0.0, 50.0);
    UVNGRepeatCount = (NSInteger)UVNGFloat(@"NotificationGlowRepeatCount",2,1,5);
}

static BOOL UVNGIsLocked(void) {
    Class managerClass = NSClassFromString(@"SBLockScreenManager");
    if (!managerClass) return NO;
    @try {
        id manager = [managerClass performSelector:@selector(sharedInstance)];
        if ([manager respondsToSelector:@selector(isUILocked)]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(
                manager,
                @selector(isUILocked)
            );
        }
    } @catch (__unused NSException *exception) {
    }
    return NO;
}

static NSString *UVNGRequestIdentifier(id controller) {
    for (NSString *key in @[
        @"notificationRequest",
        @"request",
        @"_notificationRequest"
    ]) {
        @try {
            id request = [controller valueForKey:key];
            for (NSString *identifierKey in @[
                @"sectionIdentifier",
                @"_sectionIdentifier"
            ]) {
                id value = [request valueForKey:identifierKey];
                if ([value isKindOfClass:NSString.class]) return value;
            }
        } @catch (__unused NSException *exception) {
        }
    }
    return @"";
}

static BOOL UVNGAppAllowed(NSString *identifier) {
    NSString *lower = identifier.lowercaseString;
    if ([lower containsString:@"mobilemail"]) return UVNGMailEnabled;
    if ([lower containsString:@"mobilephone"]
        || [lower containsString:@"mobilesms"]) return UVNGMessagesEnabled;
    if ([lower containsString:@"whatsapp"]) return UVNGWhatsAppEnabled;
    return UVNGOtherAppsEnabled;
}

static UIColor *UVNGColorForIdentifier(NSString *identifier) {
    NSString *lower = identifier.lowercaseString;
    if (UVNGColorMode == 1) {
        return [UIColor colorWithHue:UVNGHue
            saturation:0.9 brightness:1.0 alpha:1.0];
    }
    if ([lower containsString:@"mobilemail"]) {
        return [UIColor colorWithRed:0.15 green:0.55 blue:1.0 alpha:1.0];
    }
    if ([lower containsString:@"whatsapp"]) {
        return [UIColor colorWithRed:0.15 green:0.85 blue:0.38 alpha:1.0];
    }
    if ([lower containsString:@"mobilesms"]) {
        return [UIColor colorWithRed:0.25 green:1.0 blue:0.48 alpha:1.0];
    }
    return [UIColor colorWithHue:UVNGHue
        saturation:0.85 brightness:1.0 alpha:1.0];
}

static NSString *UVNGSymbolForIdentifier(NSString *identifier) {
    NSString *lower = identifier.lowercaseString;
    if ([lower containsString:@"mobilemail"]) return @"envelope.fill";
    if ([lower containsString:@"whatsapp"]) return @"phone.fill";
    if ([lower containsString:@"mobilesms"]) return @"message.fill";
    return @"bell.fill";
}

static NSString *UVNGPhotoPath(NSString *name) {
    return [@"/var/mobile/Library/Preferences/NextSolutionTweaks/NotifyGlow" stringByAppendingPathComponent:name];
}
static void UVNGAnimate(CALayer *layer, NSString *key, id from, id to, CGFloat seconds, BOOL reverse) {
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:key];
    a.fromValue=from; a.toValue=to; a.duration=MAX(.12, seconds/UVNGSpeed);
    a.autoreverses=reverse; a.repeatCount=HUGE_VALF;
    a.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [layer addAnimation:a forKey:[@"ng." stringByAppendingString:key]];
}
static UIImage *UVNGAppIcon(NSString *identifier) {
    if (!identifier.length) return nil;
    SEL sel=NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if ([UIImage respondsToSelector:sel]) {
        @try { return ((UIImage *(*)(id,SEL,id,NSInteger,CGFloat))objc_msgSend)(UIImage.class,sel,identifier,2,UIScreen.mainScreen.scale); }
        @catch (__unused NSException *e) {}
    }
    return nil;
}
static void UVNGAddIcon(UIView *parent, NSString *identifier, UIColor *color, __unused CGFloat pointSize) {
    if (!UVNGShowAppIcon) return;
    UIImage *image = UVNGIconMode==2 ? [UIImage imageWithContentsOfFile:UVNGPhotoPath(@"icon.png")] : (UVNGIconMode==0 ? UVNGAppIcon(identifier) : nil);
    BOOL symbol=!image;
    if (symbol) image=[UIImage systemImageNamed:UVNGSymbolForIdentifier(identifier)];
    CGFloat size=UVNGIconSize;
    // Legacy island/dot placement remains the default; custom size and position are clamped within the host.
    CGRect b=parent.bounds;
    size=MIN(size,MIN(b.size.width,b.size.height));
    if (size<=0) return;
    CGFloat x=CGRectGetMidX(b)+UVNGIconX*MAX(0,(b.size.width-size)/2);
    CGFloat y=CGRectGetMidY(b)+UVNGIconY*MAX(0,(b.size.height-size)/2);
    UIView *holder=[[UIView alloc] initWithFrame:CGRectMake(x-size/2,y-size/2,size,size)];
    holder.userInteractionEnabled=NO; holder.alpha=UVNGIconOpacity;
    holder.layer.shadowColor=color.CGColor; holder.layer.shadowOpacity=UVNGIconGlow; holder.layer.shadowRadius=8; holder.layer.shadowOffset=CGSizeZero;
    holder.layer.shadowPath=[UIBezierPath bezierPathWithRoundedRect:holder.bounds cornerRadius:size*.23].CGPath;
    UIImageView *icon=[[UIImageView alloc] initWithImage:image]; icon.frame=holder.bounds;
    icon.contentMode=UIViewContentModeScaleAspectFit; icon.tintColor=color;
    if (UVNGIconShape || !symbol) { icon.layer.cornerRadius=UVNGIconShape==2 ? size/2 : size*.23; icon.clipsToBounds=YES; }
    [holder addSubview:icon]; [parent addSubview:holder];
    if (UVNGIconAnimation==1) UVNGAnimate(holder.layer,@"opacity",@1,@.35,.6,YES);
    if (UVNGIconAnimation==2) UVNGAnimate(holder.layer,@"transform.scale",@.75,@1.1,.55,YES);
    if (UVNGIconAnimation==3) UVNGAnimate(holder.layer,@"transform.rotation.z",@0,@(2*M_PI),2,NO);
    if (UVNGIconAnimation==4) UVNGAnimate(holder.layer,@"shadowOpacity",@.15,@1,.5,YES);
}
static UIWindow *UVNGEnsureWindow(void) {
    UIWindowScene *targetScene = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.screen != UIScreen.mainScreen) continue;
        targetScene = windowScene;
        if (scene.activationState == UISceneActivationStateForegroundActive) break;
    }
    if (!targetScene) return nil;

    if (UVNGWindow && UVNGWindow.windowScene == targetScene) return UVNGWindow;
    UVNGWindow.hidden = YES;
    UVNGWindow = [[UIWindow alloc] initWithWindowScene:targetScene];
    UVNGWindow.frame = targetScene.coordinateSpace.bounds;
    UVNGWindow.windowLevel = UIWindowLevelAlert + 120.0;
    UVNGWindow.backgroundColor = UIColor.clearColor;
    UVNGWindow.userInteractionEnabled = NO;
    UVNGWindow.accessibilityElementsHidden = YES;
    UVNGWindow.hidden = YES;
    UIViewController *controller = [UIViewController new];
    controller.view.backgroundColor = UIColor.clearColor;
    UVNGWindow.rootViewController = controller;
    return UVNGWindow;
}

static CGFloat UVNGDisplayCornerRadius(UIWindow *window) {
    CGFloat radius = 0.0;
    @try {
        id value = [window.screen valueForKey:@"_displayCornerRadius"];
        if ([value respondsToSelector:@selector(doubleValue)]) {
            radius = [value doubleValue];
        }
    } @catch (__unused NSException *exception) {
    }
    if (radius <= 0.0) {
        radius = MIN(
            CGRectGetWidth(window.bounds),
            CGRectGetHeight(window.bounds)
        ) * 0.12;
    }
    return MAX(22.0, MIN(62.0, radius));
}

static CGRect UVNGRoundedScreenRect(UIWindow *window) {
    CGFloat scale = MAX(1.0, window.screen.scale);
    CGFloat inset = MAX(0.5, 2.0 / scale);
    return CGRectInset(window.bounds, inset, inset);
}

static CGRect UVNGDynamicIslandRect(UIWindow *window) {
    CGRect bounds = window.bounds;
    CGFloat screenWidth = CGRectGetWidth(bounds);
    CGFloat screenHeight = CGRectGetHeight(bounds);
    CGFloat width = MAX(112.0, MIN(130.0, screenWidth * 0.293));
    CGFloat height = MAX(34.0, MIN(40.0, screenHeight * 0.041));
    CGFloat top = MAX(8.0, MIN(13.0, screenHeight * 0.0115));
    // No Dynamic Island: a pill under the status bar or notch instead.
    if (!NNHasDynamicIsland()) top = MAX(24.0, window.safeAreaInsets.top + 6.0);
    return CGRectMake(
        CGRectGetMidX(bounds) - width / 2.0,
        top,
        width,
        height
    );
}

static void UVNGAddPulse(
    CALayer *layer,
    CFTimeInterval duration,
    NSInteger repeats
) {
    CABasicAnimation *pulse =
        [CABasicAnimation animationWithKeyPath:@"opacity"];
    pulse.fromValue = @(UVNGIntensity);
    pulse.toValue = @(0.18);
    pulse.duration = MAX(0.3, duration / MAX(1, repeats * 2));
    pulse.autoreverses = YES;
    pulse.repeatCount = repeats;
    [layer addAnimation:pulse forKey:@"uvNotificationPulse"];
}

// Procedural soft particles: no dependence on the legacy static fire images.
static UIImage *UVNGSprite(BOOL ember) {
    static UIImage *flame=nil,*spark=nil;
    if (ember && spark) return spark; if (!ember && flame) return flame;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(64,64),NO,1);
    CGContextRef c=UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGFloat colors[]={1,1,.92,1, 1,.72,.2,.85, 1,.18,0,.24, 1,0,0,0};
    CGFloat stops[]={0,.22,.58,1};
    CGGradientRef g=CGGradientCreateWithColorComponents(cs,colors,stops,4);
    CGContextDrawRadialGradient(c,g,CGPointMake(32,32),0,CGPointMake(32,32),32,0);
    UIImage *i=UIGraphicsGetImageFromCurrentImageContext();
    CGGradientRelease(g);CGColorSpaceRelease(cs);UIGraphicsEndImageContext();
    if(ember)spark=i;else flame=i;return i;
}
static void UVNGEmit(UIView *canvas, CGPoint position, CGSize size, CGFloat angle, BOOL fire, UIColor *color, NSInteger density) {
    CAEmitterLayer *e=[CAEmitterLayer layer]; e.frame=canvas.bounds; e.emitterPosition=position;
    e.emitterShape=kCAEmitterLayerLine;e.emitterSize=size;e.renderMode=kCAEmitterLayerAdditive;
    CAEmitterCell *c=[CAEmitterCell emitterCell]; c.contents=(__bridge id)UVNGSprite(NO).CGImage;
    c.birthRate=density;c.lifetime=fire?.9:.65;c.lifetimeRange=.22;c.velocity=(fire?65:100)*UVNGFireDepth*UVNGSpeed;
    c.velocityRange=25;c.emissionLongitude=angle;c.emissionRange=fire?.55:1.1;
    c.scale=fire?.45:.12;c.scaleRange=fire?.22:.07;c.scaleSpeed=fire?-.23:-.09;c.alphaSpeed=-.92;
    c.spinRange=1.2;c.color=color.CGColor;
    NSMutableArray *cells=[NSMutableArray arrayWithObject:c];
    if(fire&&UVNGFireEmbers){CAEmitterCell *spark=[CAEmitterCell emitterCell];spark.contents=(__bridge id)UVNGSprite(YES).CGImage;spark.birthRate=density*.22;spark.lifetime=1.1;spark.velocity=110*UVNGSpeed;spark.velocityRange=40;spark.emissionLongitude=angle;spark.emissionRange=.75;spark.scale=.065;spark.scaleRange=.04;spark.alphaSpeed=-.8;[cells addObject:spark];}
    e.emitterCells=cells;[canvas.layer addSublayer:e];
}
static void UVNGEmitEdges(UIView *canvas,BOOL fire,UIColor *color) {
    CGRect b=canvas.bounds;CGFloat w=b.size.width,h=b.size.height;
    NSInteger n=(NSInteger)(fire?42*UVNGFireDensity:20);
    if(NSProcessInfo.processInfo.isLowPowerModeEnabled)n=MAX(5,n/2);
    UVNGEmit(canvas,CGPointMake(w/2,3),CGSizeMake(w-20,1),M_PI_2,fire,color,n);
    UVNGEmit(canvas,CGPointMake(w/2,h-3),CGSizeMake(w-20,1),-M_PI_2,fire,color,n);
    // A line emitter is horizontal: rotate the side emitter and counter-rotate its emission angle.
    for(NSInteger side=0;side<2;side++){
        UVNGEmit(canvas,CGPointMake(w/2,h/2),CGSizeMake(h-20,1),side?M_PI_2:-M_PI_2,fire,color,n);
        CAEmitterLayer *e=(CAEmitterLayer *)canvas.layer.sublayers.lastObject;
        e.position=CGPointMake(side?w-3:3,h/2);e.transform=CATransform3DMakeRotation(M_PI_2,0,0,1);
    }
}
static CGPathRef UVNGFlamePath(CGFloat width, CGFloat length, CGFloat bend) {
    UIBezierPath *p=[UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(-width*.55,0)];
    [p addQuadCurveToPoint:CGPointMake(bend,-length) controlPoint:CGPointMake(-width*.75,-length*.5)];
    [p addQuadCurveToPoint:CGPointMake(width*.5,0) controlPoint:CGPointMake(width*.9,-length*.45)];
    [p closePath]; CGAffineTransform t=CGAffineTransformMakeTranslation(40,90); return CGPathCreateCopyByTransformingPath(p.CGPath,&t);
}
static void UVNGFireTongues(UIView *canvas, CGRect b, CGFloat radius) {
    CGFloat w=CGRectGetWidth(b),h=CGRectGetHeight(b);
    // Four inward-facing rows. Each tongue has three colored layers and an independent animated mask.
    for (NSInteger side=0;side<4;side++) {
        BOOL horizontal=(side==0||side==2);
        CGFloat length=horizontal?w:h;
        NSInteger count=MAX(10,(NSInteger)(length/29));
        for(NSInteger i=0;i<count;i++){
            CGFloat t=(i+.5)/count, spread=16+9*UVNGFireDensity;
            CGFloat height=(18+31*UVNGFireDepth)*(0.6+0.4*sin(i*2.31+side));
            CGFloat offset=radius+(length-2*radius)*t;
            CGPoint origin=side==0?CGPointMake(CGRectGetMinX(b)+offset,CGRectGetMinY(b)):side==1?CGPointMake(CGRectGetMaxX(b),CGRectGetMinY(b)+offset):side==2?CGPointMake(CGRectGetMinX(b)+offset,CGRectGetMaxY(b)):CGPointMake(CGRectGetMinX(b),CGRectGetMinY(b)+offset);
            CALayer *anchor=[CALayer layer];anchor.bounds=CGRectMake(0,0,80,100);anchor.anchorPoint=CGPointMake(.5,.9);anchor.position=origin;
            anchor.transform=CATransform3DMakeRotation(side==0?M_PI:side==1?-M_PI_2:side==2?0:M_PI_2,0,0,1);
            [canvas.layer addSublayer:anchor];
            for(NSInteger k=0;k<3;k++){
                CAShapeLayer *flame=[CAShapeLayer layer];flame.frame=anchor.bounds;
                CGFloat scale=1-k*.22;
                CGPathRef a=UVNGFlamePath(spread*scale,height*scale,-5+k*2);
                CGPathRef z=UVNGFlamePath(spread*scale*.86,height*scale*1.55,7-k*2);
                flame.path=a;
                UIColor *fill=k==0?[UIColor colorWithRed:1 green:.14 blue:.015 alpha:.66]:k==1?[UIColor colorWithRed:1 green:.53 blue:.04 alpha:.82]:[UIColor colorWithRed:1 green:.92 blue:.42 alpha:.92];
                flame.fillColor=fill.CGColor;flame.shadowColor=fill.CGColor;flame.shadowOpacity=k==0?.45:0;flame.shadowRadius=4-k;flame.shadowOffset=CGSizeZero;
                [anchor addSublayer:flame];
                CABasicAnimation *motion=[CABasicAnimation animationWithKeyPath:@"path"];
                motion.fromValue=(__bridge id)a;motion.toValue=(__bridge id)z;
                motion.duration=(.18+.035*(i%7)+.03*k)/UVNGSpeed;motion.autoreverses=YES;motion.repeatCount=HUGE_VALF;
                motion.timeOffset=i*.043+k*.071;
                [flame addAnimation:motion forKey:@"next.fire.shape"];
                CGPathRelease(a);CGPathRelease(z);
            }
        }
    }
}
static UIImage *UVNGOriginalFireImage(void) {
    UIImage *custom=[UIImage imageWithContentsOfFile:UVNGPhotoPath(@"fire.png")];
    if(custom&&UVNGFireMode!=0)return custom;
    Dl_info info={0};
    if(dladdr((const void *)&UVNGOriginalFireImage,&info)&&info.dli_fname){
        NSString *dir=[[NSString stringWithUTF8String:info.dli_fname] stringByDeletingLastPathComponent];
        for(NSString *name in @[@"NextGlowAssets/bezel-fire-a.png",@"NextSolutionAssets/bezel-fire-a.png"]){
            UIImage *image=[UIImage imageWithContentsOfFile:[dir stringByAppendingPathComponent:name]];
            if(image)return image;
        }
    }
    return custom;
}
static void UVNGAddBurningBezel(UIView *canvas, UIWindow *window, UIColor *notificationColor) {
    CGRect b=CGRectInset(canvas.bounds,3,3); CGFloat radius=UVNGDisplayCornerRadius(window);
    UIColor *warm=[UIColor colorWithRed:1 green:.32 blue:.04 alpha:1];
    for(NSInteger i=0;i<3;i++){
        CAShapeLayer *edge=[CAShapeLayer layer];edge.frame=canvas.bounds;
        edge.path=[UIBezierPath bezierPathWithRoundedRect:CGRectInset(b,i*2,i*2) cornerRadius:MAX(8,radius-i*2)].CGPath;
        edge.fillColor=UIColor.clearColor.CGColor;edge.strokeColor=(i==2?UIColor.yellowColor:warm).CGColor;
        edge.lineWidth=(3-i)*UVNGFireDepth+1;edge.shadowColor=warm.CGColor;edge.shadowRadius=5+i*6;edge.shadowOpacity=UVNGIntensity*.8;
        [canvas.layer addSublayer:edge];UVNGAnimate(edge,@"opacity",@.3,@1,.21+i*.13,YES);
    }
    {UIImage *image=UVNGOriginalFireImage();
        if(image){UIImageView *texture=[[UIImageView alloc] initWithFrame:canvas.bounds];texture.image=image;texture.contentMode=UIViewContentModeScaleAspectFill;texture.clipsToBounds=YES;
            CAShapeLayer *mask=[CAShapeLayer layer];mask.frame=texture.bounds;mask.path=[UIBezierPath bezierPathWithRoundedRect:b cornerRadius:radius].CGPath;mask.strokeColor=UIColor.whiteColor.CGColor;mask.fillColor=UIColor.clearColor.CGColor;mask.lineWidth=14+42*UVNGFireDepth;texture.layer.mask=mask;texture.alpha=.88;[canvas addSubview:texture];UVNGAnimate(texture.layer,@"opacity",@.62,@.98,.32,YES);UVNGAnimate(texture.layer,@"transform.scale",@1,@1.025,.8,YES);}}
    UVNGFireTongues(canvas,b,radius);
    UVNGEmitEdges(canvas,YES,UVNGFireMode==2?notificationColor:UIColor.whiteColor);
}
static CGPoint UVNGPerimeter(CGRect b,CGFloat t){
    CGFloat w=b.size.width,h=b.size.height, d=fmod(t,1)*2*(w+h);
    if(d<w)return CGPointMake(CGRectGetMinX(b)+d,CGRectGetMinY(b));d-=w;
    if(d<h)return CGPointMake(CGRectGetMaxX(b),CGRectGetMinY(b)+d);d-=h;
    if(d<w)return CGPointMake(CGRectGetMaxX(b)-d,CGRectGetMaxY(b));d-=w;
    return CGPointMake(CGRectGetMinX(b),CGRectGetMaxY(b)-d);
}
static UIBezierPath *UVNGWavePath(CGRect b,NSInteger frame,BOOL lightning,CGFloat amplitude){
    UIBezierPath *path=[UIBezierPath bezierPath];CGPoint center=CGPointMake(CGRectGetMidX(b),CGRectGetMidY(b));
    for(NSInteger i=0;i<=160;i++){
        CGFloat t=(i%160)/160.0;CGPoint q=UVNGPerimeter(b,t);CGFloat dx=center.x-q.x,dy=center.y-q.y,len=MAX(1,hypot(dx,dy));
        CGFloat wave=lightning?(sin(i*2.39+frame*2.2)*.6+sin(i*.67-frame*1.8)*.4):sin(i*.27+frame*.45)*.65+sin(i*.13-frame*.35)*.35;
        CGFloat shift=amplitude*(1+wave)*.5;q.x+=dx/len*shift;q.y+=dy/len*shift;
        if(i==0)[path moveToPoint:q];else [path addLineToPoint:q];
    }[path closePath];return path;
}
static void UVNGAdvancedEdge(UIView *canvas,UIWindow *window,UIColor *color,NSInteger style){
    CGRect b=CGRectInset(canvas.bounds,MAX(2,UVNGThickness/2),MAX(2,UVNGThickness/2));CGFloat radius=UVNGDisplayCornerRadius(window);
    UIBezierPath *path=[UIBezierPath bezierPathWithRoundedRect:b cornerRadius:radius];
    if(style==11){UVNGEmitEdges(canvas,NO,color);return;}
    if(style==7||style==13){
        CGRect waveRect=CGRectInset(b,3,3);
        // Rounded screen clipping avoids rendering jagged lines outside the visible corners.
        UIView *clip=[[UIView alloc] initWithFrame:canvas.bounds];clip.layer.cornerRadius=radius;clip.clipsToBounds=YES;[canvas addSubview:clip];
        for(NSInteger i=0;i<2;i++){
            CAShapeLayer *wave=[CAShapeLayer layer];wave.frame=clip.bounds;wave.fillColor=UIColor.clearColor.CGColor;wave.strokeColor=(i?UIColor.whiteColor:color).CGColor;wave.lineWidth=i?1.2:UVNGThickness;wave.lineJoin=kCALineJoinRound;wave.shadowColor=color.CGColor;wave.shadowOpacity=UVNGIntensity;wave.shadowRadius=i?3:10;
            NSMutableArray *frames=[NSMutableArray array];for(NSInteger f=0;f<13;f++)[frames addObject:(__bridge id)UVNGWavePath(waveRect,f%12,style==7,style==7?13:9).CGPath];
            wave.path=(__bridge CGPathRef)frames.firstObject;CAKeyframeAnimation *anim=[CAKeyframeAnimation animationWithKeyPath:@"path"];anim.values=frames;anim.duration=(style==7?.55:2.4)/UVNGSpeed;anim.repeatCount=HUGE_VALF;[clip.layer addSublayer:wave];[wave addAnimation:anim forKey:@"ng.wave"];
        }return;
    }
    for(NSInteger i=0;i<3;i++){
        CAShapeLayer *l=[CAShapeLayer layer];l.frame=canvas.bounds;l.path=path.CGPath;l.fillColor=UIColor.clearColor.CGColor;
        UIColor *c=(style==9||style==12)?[UIColor colorWithHue:fmod(UVNGHue+i*.23,1) saturation:.85 brightness:1 alpha:1]:color;
        l.strokeColor=c.CGColor;l.lineWidth=UVNGThickness*(1+i*.55);l.lineCap=kCALineCapRound;l.shadowColor=c.CGColor;l.shadowOpacity=UVNGIntensity;l.shadowRadius=4+i*5;l.opacity=UVNGIntensity/(i+1);
        [canvas.layer addSublayer:l];
        if(style==7||style==10||style==12||style==13){l.lineDashPattern=style==7?@[@7,@11,@2,@18]:style==10?@[@130,@60]:@[@45,@30,@14,@22];UVNGAnimate(l,@"lineDashPhase",@0,@(style==10?190:style==7?38:111),.9+i*.15,NO);}
        else if(style==14){CAKeyframeAnimation *a=[CAKeyframeAnimation animationWithKeyPath:@"opacity"];a.values=@[@.18,@1,@.35,@.8,@.18];a.keyTimes=@[@0,@.15,@.28,@.4,@1];a.duration=1.15/UVNGSpeed;a.repeatCount=HUGE_VALF;[l addAnimation:a forKey:@"ng.heartbeat"];}
        else {l.strokeStart=i*.13;l.strokeEnd=MIN(1,.55+i*.15);UVNGAnimate(l,@"strokeStart",@(i*.13),@(.35+i*.13),.75+i*.2,YES);UVNGAnimate(l,@"strokeEnd",@(.55+i*.15),@(1),.75+i*.2,YES);}
    }
}

static UIView *UVNGGlowView(
    CGRect frame,
    UIColor *color,
    CGFloat cornerRadius
) {
    UIView *view = [[UIView alloc] initWithFrame:frame];
    view.userInteractionEnabled = NO;
    view.backgroundColor = UIColor.clearColor;
    view.layer.cornerRadius = cornerRadius;
    view.layer.borderColor =
        [color colorWithAlphaComponent:UVNGIntensity].CGColor;
    view.layer.borderWidth = UVNGThickness;
    view.layer.shadowColor = color.CGColor;
    view.layer.shadowOpacity = UVNGIntensity;
    view.layer.shadowRadius = 8.0 + UVNGThickness;
    view.layer.shadowOffset = CGSizeZero;
    return view;
}

#pragma mark - Card-following glow

// Ring drawn around the outside of an arbitrary outline. The inside is masked
// away so the glow never tints or covers the card's text.
@interface NNCardGlowView : UIView
@property(nonatomic,strong) CAShapeLayer *ring;
@property(nonatomic,strong) CAShapeLayer *ripple;
@property(nonatomic,strong) CAShapeLayer *outside;
- (instancetype)initWithFrame:(CGRect)frame color:(UIColor *)color duration:(CFTimeInterval)duration;
- (void)setOutline:(UIBezierPath *)outline animated:(BOOL)animated;
@end

@implementation NNCardGlowView
- (CAShapeLayer *)strokeLayer:(UIColor *)color {
    CAShapeLayer *layer = [CAShapeLayer layer];
    layer.fillColor = UIColor.clearColor.CGColor;
    layer.strokeColor = [color colorWithAlphaComponent:UVNGIntensity].CGColor;
    // Only the outer half of the stroke is visible.
    layer.lineWidth = UVNGThickness * 2.0;
    layer.lineJoin = kCALineJoinRound;
    layer.shadowColor = color.CGColor;
    layer.shadowOpacity = UVNGIntensity;
    layer.shadowRadius = 8.0 + UVNGThickness;
    layer.shadowOffset = CGSizeZero;
    return layer;
}
- (instancetype)initWithFrame:(CGRect)frame color:(UIColor *)color duration:(CFTimeInterval)duration {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    _outside = [CAShapeLayer layer];
    _outside.fillRule = kCAFillRuleEvenOdd;
    _outside.fillColor = UIColor.blackColor.CGColor;
    _outside.frame = self.bounds;
    self.layer.mask = _outside;
    BOOL still = UIAccessibilityIsReduceMotionEnabled();
    if (UVNGRippleEnabled && !still) {
        _ripple = [self strokeLayer:color];
        _ripple.opacity = 0.45;
        [self.layer addSublayer:_ripple];
        CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        scale.fromValue = @1.0;
        scale.toValue = @1.05;
        scale.duration = 0.8;
        scale.autoreverses = YES;
        scale.repeatCount = UVNGRepeatCount;
        [_ripple addAnimation:scale forKey:@"uvRipple"];
    }
    _ring = [self strokeLayer:color];
    _ring.frame = self.bounds;
    [self.layer addSublayer:_ring];
    if (UVNGPulseEnabled) UVNGAddPulse(_ring, duration, UVNGRepeatCount);
    return self;
}
- (void)movePath:(CGPathRef)path ofLayer:(CAShapeLayer *)layer seconds:(CFTimeInterval)seconds {
    if (seconds > 0 && layer.path) {
        CAShapeLayer *shown = (CAShapeLayer *)layer.presentationLayer ?: layer;
        CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"path"];
        move.fromValue = (__bridge id)shown.path;
        move.toValue = (__bridge id)path;
        move.duration = seconds;
        move.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [layer addAnimation:move forKey:@"nn.path"];
    } else [layer removeAnimationForKey:@"nn.path"];
    layer.path = path;
}
- (void)setOutline:(UIBezierPath *)outline animated:(BOOL)animated {
    // Same length as the card's own expand and collapse animation.
    CFTimeInterval seconds = (animated && !UIAccessibilityIsReduceMotionEnabled()) ? 0.28 : 0.0;
    UIBezierPath *outside = [outline copy];
    [outside appendPath:[UIBezierPath bezierPathWithRect:CGRectInset(self.bounds, -40.0, -40.0)]];
    [CATransaction begin];
    [CATransaction setDisableActions:seconds <= 0];
    [CATransaction setAnimationDuration:seconds];
    [self movePath:outline.CGPath ofLayer:self.ring seconds:seconds];
    [self movePath:outside.CGPath ofLayer:self.outside seconds:seconds];
    if (self.ripple) {
        // Keep path coordinates and scale around the card's own center.
        CGRect box = outline.bounds;
        self.ripple.bounds = box;
        self.ripple.position = CGPointMake(CGRectGetMidX(box), CGRectGetMidY(box));
        [self movePath:outline.CGPath ofLayer:self.ripple seconds:seconds];
    }
    [CATransaction commit];
}
@end

static void UVNGFadeOut(UIView *view) {
    if (!view) return;
    [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        view.alpha = 0.0;
    } completion:^(__unused BOOL finished) {
        [view removeFromSuperview];
    }];
}

static void UVNGClearCanvas(void) {
    [UVNGCanvas removeFromSuperview];
    UVNGCanvas = nil;
    UVNGCutoutHost = nil;
    UVNGCardGlow = nil;
    UVNGDot = nil;
    UVNGIslandEffectActive = NO;
    UVNGIslandEffectColor = nil;
}

static UIBezierPath *UVNGCardOutlineInCanvas(void) {
    if (!UVNGFollowCard || !UVNGCanvas || !UVNGWindow) return nil;
    UIBezierPath *outline = NNIslandCardOutline();
    if (!outline) return nil;
    CGPoint shift = [UVNGCanvas convertPoint:CGPointZero
        fromCoordinateSpace:UVNGWindow.screen.coordinateSpace];
    if (!isfinite(shift.x) || !isfinite(shift.y)) return nil;
    [outline applyTransform:CGAffineTransformMakeTranslation(shift.x, shift.y)];
    return CGRectIntersectsRect(outline.bounds, UVNGCanvas.bounds) ? outline : nil;
}

static void UVNGSyncCard(BOOL animated) {
    if (!UVNGCanvas) return;
    UIBezierPath *outline = UVNGCardOutlineInCanvas();
    if (UVNGIslandEffectActive) {
        if (outline && !UVNGCardGlow) {
            UVNGFadeOut(UVNGCutoutHost);
            UVNGCutoutHost = nil;
            UVNGCardGlow = [[NNCardGlowView alloc] initWithFrame:UVNGCanvas.bounds
                color:UVNGIslandEffectColor duration:UVNGIslandEffectDuration];
            [UVNGCardGlow setOutline:outline animated:NO];
            [UVNGCanvas addSubview:UVNGCardGlow];
            // Let the card finish most of its spring before the ring appears.
            UIView *shown = UVNGCardGlow;
            shown.alpha = 0.0;
            [UIView animateWithDuration:0.24 delay:0.12 options:0 animations:^{ shown.alpha = 1.0; } completion:nil];
        } else if (outline) {
            [UVNGCardGlow setOutline:outline animated:animated];
        } else if (UVNGCardGlow) {
            // The ring leaves with its card. A new card can claim it again
            // while the same effect is still running.
            UVNGFadeOut(UVNGCardGlow);
            UVNGCardGlow = nil;
        }
    }
    if (UVNGDot) {
        CGPoint center = UVNGDotHome;
        CGFloat half = CGRectGetHeight(UVNGDot.bounds) / 2.0;
        CGRect home = CGRectMake(center.x - half - 10.0, center.y - half - 10.0, half * 2.0 + 20.0, half * 2.0 + 20.0);
        if (outline && CGRectIntersectsRect(home, outline.bounds))
            center.y = CGRectGetMaxY(outline.bounds) + 16.0 + half;
        UIView *dot = UVNGDot;
        if (animated) [UIView animateWithDuration:0.28 animations:^{ dot.center = center; }];
        else dot.center = center;
    }
}

static void UVNGPresent(
    NSString *identifier,
    NSInteger requestedStyle,
    BOOL forceLocked
) {
    if (!NNLicensed()) return;
    BOOL preview = requestedStyle != -1;
    if (!UVNGEnabled && !preview) return;
    if (!UVNGAppAllowed(identifier) && !preview) return;
    UIDevice.currentDevice.batteryMonitoringEnabled = YES;
    CGFloat battery = UIDevice.currentDevice.batteryLevel * 100.0;
    if (battery >= 0.0 && battery < UVNGLowBatteryCutoff
        && !preview) return;
    if (UVNGChargingOnly
        && UIDevice.currentDevice.batteryState
            == UIDeviceBatteryStateUnplugged
        && !preview) return;

    BOOL locked = forceLocked || UVNGIsLocked();
    if (locked && !UVNGLockEffectsEnabled && !preview) return;
    NSInteger style = requestedStyle >= 0 ? requestedStyle : (locked ? (UVNGLockStyle == 0 ? 3 : UVNGLockStyle == 1 ? 1 : UVNGLockStyle == 2 ? 5 : UVNGLockStyle == 3 ? 6 : UVNGLockStyle) : UVNGStyle);
    if (style < 0 || style > 15) style=0;
    CGFloat duration = preview ? MIN(6,locked?UVNGAODDuration:UVNGDuration) : (locked ? UVNGAODDuration : UVNGDuration);
    UIColor *color = UVNGColorForIdentifier(identifier);
    UIWindow *window = UVNGEnsureWindow();
    if (!window) return;
    window.frame = window.windowScene.coordinateSpace.bounds;
    window.rootViewController.view.frame = window.bounds;
    UVNGClearCanvas();
    NSUInteger generation = ++UVNGGeneration;
    UVNGCanvas = [[UIView alloc] initWithFrame:window.bounds];
    UVNGCanvas.userInteractionEnabled = NO;
    UVNGCanvas.clipsToBounds = YES;
    if (locked && (style == 6 || style == 8) && UVNGFireBlack) {
        // OLED-style presentation: hide lock-screen content and leave only
        // the animated bezel visible. The display remains under iOS control.
        UVNGCanvas.backgroundColor = UIColor.blackColor;
    }
    [window.rootViewController.view addSubview:UVNGCanvas];

    CGRect bounds = window.bounds;
    if (UVNGSoftFlashEnabled && !locked) {
        UVNGCanvas.backgroundColor = [color colorWithAlphaComponent:0.08];
    }

    if (style == 0 || style == 2 || style == 4) {
        UVNGIslandEffectActive = YES;
        UVNGIslandEffectColor = color;
        UVNGIslandEffectDuration = duration;
        UVNGSyncCard(NO);
    }
    if ((style == 0 || style == 2 || style == 4) && !UVNGCardGlow) {
        // No card on screen: ring around the camera cutout, as in Notify Glow.
        UVNGCutoutHost = [[UIView alloc] initWithFrame:UVNGCanvas.bounds];
        UVNGCutoutHost.userInteractionEnabled = NO;
        [UVNGCanvas addSubview:UVNGCutoutHost];
        CGRect island = UVNGDynamicIslandRect(window);
        UIView *glow = UVNGGlowView(
            island,
            color,
            CGRectGetHeight(island) / 2.0
        );
        [UVNGCutoutHost addSubview:glow];
        if ((!UVNGFloatingEnabled || !UVNGFloatingAppSelected(identifier) || locked || preview) && !UVNGIconAllStyles) UVNGAddIcon(glow, identifier, color, 16.0);
        if (UVNGPulseEnabled) {
            UVNGAddPulse(glow.layer, duration, UVNGRepeatCount);
        }
        if (UVNGRippleEnabled) {
            UIView *ripple = UVNGGlowView(
                CGRectInset(island, -6.0, -6.0),
                color,
                25.0
            );
            ripple.alpha = 0.55;
            [UVNGCutoutHost addSubview:ripple];
            CABasicAnimation *scale =
                [CABasicAnimation animationWithKeyPath:@"transform.scale"];
            scale.fromValue = @0.92;
            scale.toValue = @1.12;
            scale.duration = 0.8;
            scale.autoreverses = YES;
            scale.repeatCount = UVNGRepeatCount;
            [ripple.layer addAnimation:scale forKey:@"uvRipple"];
        }
    }

    if (style == 1 || style == 2 || style == 4) {
        CGRect roundedScreen = UVNGRoundedScreenRect(window);
        CGFloat cornerRadius = MAX(
            18.0,
            UVNGDisplayCornerRadius(window)
                - CGRectGetMinX(roundedScreen)
        );
        UIView *edge = UVNGGlowView(
            roundedScreen,
            color,
            cornerRadius
        );
        [UVNGCanvas addSubview:edge];
        if (UVNGPulseEnabled) {
            UVNGAddPulse(edge.layer, duration, UVNGRepeatCount);
        }
        if (UVNGEdgeChaseEnabled) {
            CABasicAnimation *hue =
                [CABasicAnimation animationWithKeyPath:@"shadowRadius"];
            hue.fromValue = @(5.0);
            hue.toValue = @(18.0);
            hue.autoreverses = YES;
            hue.duration = 0.65;
            hue.repeatCount = UVNGRepeatCount;
            [edge.layer addAnimation:hue forKey:@"uvEdgeChase"];
        }
    }

    if (style >= 7 && style != 8) UVNGAdvancedEdge(UVNGCanvas,window,color,style);
    if (style == 6 || style == 8) {
        CGFloat prior=UVNGFireDensity; if(style==8) UVNGFireDensity=MIN(1,prior*1.4);
        UVNGAddBurningBezel(UVNGCanvas, window, color); UVNGFireDensity=prior;
    }

    if (style == 3 || style == 5) {
        CGFloat dotSize = style == 3 ? 14.0 : 28.0;
        CGFloat offset = 0.0;
        if (UVNGBurnInProtection) {
            offset = ((NSInteger)(NSDate.date.timeIntervalSince1970 / 60.0) % 5)
                * 7.0 - 14.0;
        }
        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(
            CGRectGetMidX(bounds) - dotSize / 2.0 + offset,
            72.0,
            dotSize,
            dotSize
        )];
        dot.backgroundColor = color;
        dot.layer.cornerRadius = dotSize / 2.0;
        dot.layer.shadowColor = color.CGColor;
        dot.layer.shadowOpacity = UVNGIntensity;
        dot.layer.shadowRadius = 10.0;
        [UVNGCanvas addSubview:dot];
        UVNGDot = dot;
        UVNGDotHome = dot.center;
        UVNGSyncCard(NO);
        if (style == 5) {
            if ((!UVNGFloatingEnabled || !UVNGFloatingAppSelected(identifier) || locked || preview) && !UVNGIconAllStyles) UVNGAddIcon(dot, identifier, UIColor.blackColor, 15.0);
        }
        UVNGAddPulse(dot.layer, duration, UVNGRepeatCount);
    }

    if ((!UVNGFloatingEnabled || !UVNGFloatingAppSelected(identifier) || locked || preview) && (UVNGIconAllStyles || requestedStyle == 15)) UVNGAddIcon(UVNGCanvas,identifier,color,UVNGIconSize);
    if (UVNGCornerGlowEnabled && !locked && style!=15) {
        for (NSValue *value in @[
            [NSValue valueWithCGRect:CGRectMake(3, 3, 34, 34)],
            [NSValue valueWithCGRect:CGRectMake(
                CGRectGetWidth(bounds) - 37, 3, 34, 34)],
            [NSValue valueWithCGRect:CGRectMake(
                3, CGRectGetHeight(bounds) - 37, 34, 34)],
            [NSValue valueWithCGRect:CGRectMake(
                CGRectGetWidth(bounds) - 37,
                CGRectGetHeight(bounds) - 37,
                34,
                34)]
        ]) {
            UIView *corner = UVNGGlowView(value.CGRectValue, color, 17.0);
            [UVNGCanvas addSubview:corner];
        }
    }

    window.alpha = 1.0;
    window.hidden = NO;
    if (UVNGHapticEnabled && !locked) {
        AudioServicesPlaySystemSound(1519);
    }
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)),
        dispatch_get_main_queue(),
        ^{
            if (generation == UVNGGeneration && UVNGCanvas.superview) {
                UVNGClearCanvas();
                UVNGWindow.hidden = YES;
            }
        }
    );
}

#include "FloatingEngine.inc"
static BOOL NGFDispatcherHooked=NO;
static void UVNGNotificationObserved(id controller) {
    if(UVNGFloatingEnabled&&!NGFDispatcherHooked){
        id request=NGFControllerRequest(controller);
        if(request)[[NGFFloatEngine shared] record:request];
    }
    if (!UVNGEnabled) return;
    NSString *identifier=UVNGRequestIdentifier(controller);
    if (UVNGLastPresentation && [identifier isEqualToString:UVNGLastIdentifier]
        && [NSDate.date timeIntervalSinceDate:UVNGLastPresentation] < 0.45) {
        return;
    }
    UVNGLastPresentation = NSDate.date;
    UVNGLastIdentifier=identifier;
    UVNGPresent(identifier, -1, NO);
}

// Called from the one NCNotificationShortLookViewController hook in Island.xm.
void NNGlowNotificationObserved(id controller) { UVNGNotificationObserved(controller); }
void NNGlowCardChanged(BOOL animated) { UVNGSyncCard(animated); }
void NNGlowTest(NSString *bundleIdentifier) {
    UVNGReloadPreferences();
    if (UVNGEnabled) UVNGPresent(bundleIdentifier ?: @"", -1, NO);
}

%group NGFPost
%hook NCNotificationDispatcher
- (void)postNotificationWithRequest:(id)request {
    %orig;
    if(UVNGFloatingEnabled)NGFOnMain(^{NGFNativeDispatcher=self;[[NGFFloatEngine shared] record:request];});
}
%end
%end
%group NGFAccepted
%hook NCNotificationDispatcher
- (void)_didPostNotificationRequest:(id)request {
    %orig;
    if(UVNGFloatingEnabled)NGFOnMain(^{NGFNativeDispatcher=self;[[NGFFloatEngine shared] record:request];});
}
%end
%end
%group NGFRemoved
%hook NCNotificationDispatcher
- (void)_didRemoveNotificationRequest:(id)request {
    %orig;
    if(UVNGFloatingEnabled)NGFOnMain(^{[[NGFFloatEngine shared] removeRequest:request];});
}
%end
%end
%group NGFClearFrom
%hook NCNotificationDispatcher
- (void)destination:(id)destination requestsClearingNotificationRequests:(id)requests fromDestinations:(id)destinations {
    %orig;
    if(UVNGFloatingEnabled)NGFOnMain(^{[[NGFFloatEngine shared] removeKeys:requests];});
}
%end
%end
%group NGFClear
%hook NCNotificationDispatcher
- (void)destination:(id)destination requestsClearingNotificationRequests:(id)requests {
    %orig;
    NGFOnMain(^{[[NGFFloatEngine shared] removeKeys:requests];});
}
%end
%end
%group NGFWithdraw
%hook NCNotificationDispatcher
- (void)withdrawNotificationWithRequest:(id)request {
    %orig;
    NGFOnMain(^{[[NGFFloatEngine shared] removeRequest:request];});
}
%end
%end
static void UVNGDarwinCallback(
    CFNotificationCenterRef center,
    void *observer,
    CFStringRef name,
    const void *object,
    CFDictionaryRef userInfo
) {
    NSString *event=[(__bridge NSString *)name copy];
    dispatch_async(dispatch_get_main_queue(), ^{
    CFStringRef eventName=(__bridge CFStringRef)event;
    if (CFEqual(eventName, UVNGPreferencesChanged)) {
        UVNGReloadPreferences();
        [[NGFFloatEngine shared] reload];
        UVNGSyncCard(YES);
        if(!UVNGEnabled){++UVNGGeneration;UVNGClearCanvas();UVNGWindow.hidden=YES;}
    } else if(CFEqual(eventName,UVNGTestFloating)){
        UVNGReloadPreferences();[[NGFFloatEngine shared] preview];
    } else if(CFEqual(eventName,UVNGStopFloating)){
        [[NGFFloatEngine shared] stopPreview];
    } else if(CFEqual(eventName,UVNGStop)){
        [[NGFFloatEngine shared] clear];
        ++UVNGGeneration;UVNGClearCanvas();UVNGWindow.hidden=YES;
    } else if(CFEqual(eventName,UVNGTestSelected)){
        UVNGReloadPreferences();UVNGPresent(@"net.whatsapp.WhatsApp",-2,NO);
    } else if(CFEqual(eventName,UVNGTestIcon)||CFEqual(eventName,UVNGTestIconMail)||CFEqual(eventName,UVNGTestIconMessages)){
        UVNGReloadPreferences();NSString *identifier=CFEqual(eventName,UVNGTestIconMail)?@"com.apple.mobilemail":CFEqual(eventName,UVNGTestIconMessages)?@"com.apple.MobileSMS":@"net.whatsapp.WhatsApp";
        UVNGPresent(identifier,15,NO);
    } else if (CFEqual(eventName, UVNGTestIsland)) {
        UVNGPresent(@"com.apple.mobilemail", 0, NO);
    } else if (CFEqual(eventName, UVNGTestScreen)) {
        UVNGPresent(@"net.whatsapp.WhatsApp", 2, NO);
    } else if (CFEqual(eventName, UVNGTestAOD)) {
        UVNGPresent(@"com.apple.MobileSMS", 3, YES);
    } else if (CFEqual(eventName, UVNGTestBurning)) {
        UVNGPresent(@"com.apple.MobileSMS", 6, YES);
    }
    });
}

%ctor {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier
                isEqualToString:@"com.apple.springboard"]) return;
        UVNGReloadPreferences();
        NSLog(@"[Next Notify] " NN_VERSION " glow engine loaded");
        Class dispatchClass=NSClassFromString(@"NCNotificationDispatcher");
        if(NGFVoidMethod(dispatchClass,@selector(_didPostNotificationRequest:),3)){
            %init(NGFAccepted); NGFDispatcherHooked=YES;
        }else if(NGFVoidMethod(dispatchClass,@selector(postNotificationWithRequest:),3)){
            %init(NGFPost); NGFDispatcherHooked=YES;
        }
        if(NGFVoidMethod(dispatchClass,@selector(destination:requestsClearingNotificationRequests:),4)){
            %init(NGFClear);
        }
        if(NGFVoidMethod(dispatchClass,@selector(_didRemoveNotificationRequest:),3)){
            %init(NGFRemoved);
        }
        if(NGFVoidMethod(dispatchClass,@selector(destination:requestsClearingNotificationRequests:fromDestinations:),5)){
            %init(NGFClearFrom);
        }
        if(NGFVoidMethod(dispatchClass,@selector(withdrawNotificationWithRequest:),3)){
            %init(NGFWithdraw);
        }
        NSLog(@"[Next Notify] " NN_VERSION " floating engine ready; dispatcher hook=%d",NGFDispatcherHooked);
        [[NSNotificationCenter defaultCenter] addObserverForName:UIDeviceOrientationDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note){
            if(UVNGCanvas && !CGSizeEqualToSize(UVNGCanvas.bounds.size,UVNGWindow.windowScene.coordinateSpace.bounds.size)){
                ++UVNGGeneration;UVNGClearCanvas();UVNGWindow.hidden=YES;
            }
        }];
        for (NSString *name in @[
            (__bridge NSString *)UVNGPreferencesChanged,
            (__bridge NSString *)UVNGTestIsland,
            (__bridge NSString *)UVNGTestScreen,
            (__bridge NSString *)UVNGTestAOD,
            (__bridge NSString *)UVNGTestBurning,
            (__bridge NSString *)UVNGTestSelected,
            (__bridge NSString *)UVNGTestIcon,
            (__bridge NSString *)UVNGTestIconMail,
            (__bridge NSString *)UVNGTestIconMessages,
            (__bridge NSString *)UVNGStop,
            (__bridge NSString *)UVNGTestFloating,
            (__bridge NSString *)UVNGStopFloating
        ]) {
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                NULL,
                UVNGDarwinCallback,
                (__bridge CFStringRef)name,
                NULL,
                CFNotificationSuspensionBehaviorDeliverImmediately
            );
        }
    }
}
