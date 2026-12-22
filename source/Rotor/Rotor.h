// Rotor: shared types.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

#define RT_VERSION "0.1.0~test1"
#define RT_DOMAIN  "com.nextsolution.rotor"
#define RT_RELOAD  "com.nextsolution.rotor/reload"
#define RT_SLOTS   14      // apps on one quarter of the dial: 3 + 5 + 6

#define RTHex(v) [UIColor colorWithRed:((v)>>16&255)/255. green:((v)>>8&255)/255. blue:((v)&255)/255. alpha:1]
#define RTWheel  RTHex(0xffb02e)
#define RTInk    RTHex(0x171006)
#define RTBack   RTHex(0x120d06)
#define RTPanel  RTHex(0x2a1f10)
#define RTLine   RTHex(0x4d3b1e)
#define RTText   RTHex(0xfbecd0)
#define RTDim    RTHex(0xc9b183)
#define RTHot    RTHex(0xff5c3d)
#define RTMono(s, w) [UIFont monospacedSystemFontOfSize:(s) weight:(w)]
#define RTFont(s, w) [UIFont systemFontOfSize:(s) weight:(w)]
#define RTRad(d) ((d) * M_PI / 180.0)

// Private API is only ever called through these, so a missing method is a nil, not a crash.
static inline id RTGet(id o, NSString *name) { SEL s = NSSelectorFromString(name); return [o respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(o, s) : nil; }
static inline BOOL RTYes(id o, NSString *name) { SEL s = NSSelectorFromString(name); return [o respondsToSelector:s] && ((BOOL (*)(id, SEL))objc_msgSend)(o, s); }
static inline NSString *RTString(id v) { return [v isKindOfClass:NSString.class] && [v length] ? v : nil; }

void RTLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
NSString *RTLogText(void);
id RTPref(NSString *key);
void RTSetPref(NSString *key, id value);

@interface RTApp : NSObject
@property(nonatomic, copy) NSString *bid, *name, *symbol, *letter;
@property(nonatomic) NSInteger group;          // 1 Dev, 2 Media, 3 Money, 0 anything else
@end

@interface RTNote : NSObject                   // a notification or a reminder
@property(nonatomic, copy) NSString *key, *bid, *title, *text;
@property(nonatomic, strong) NSDate *date;
@property(nonatomic) BOOL done;
@property(nonatomic, strong) id source;        // EKReminder when it can be ticked off
@end

@interface RTData : NSObject
+ (instancetype)shared;
@property(nonatomic, readonly) NSArray<RTApp *> *apps;               // every app, A to Z
@property(nonatomic, readonly) NSArray<RTNote *> *notes, *reminders; // newest first; soonest first
@property(nonatomic, readonly) RTNote *nextEvent;
@property(nonatomic, readonly) NSArray<NSString *> *recents;
@property(nonatomic) BOOL enabled, leftHand, realIcons;
@property(nonatomic, copy) void (^changed)(void);
- (BOOL)on:(NSString *)option;                 // show and hide switches from Settings
- (void)loadPrefs;
- (void)resetSets;
- (void)reloadApps;
- (void)reloadReminders;
- (RTApp *)app:(NSString *)bid;
- (NSArray<RTApp *> *)set:(NSInteger)index;
- (BOOL)isFavorite:(NSString *)bid;
- (void)toggleFavorite:(NSString *)bid;
- (void)add:(NSString *)bid toSet:(NSInteger)set;
- (void)remove:(NSString *)bid fromSet:(NSInteger)set;
- (void)open:(NSString *)bid;
- (void)finish:(RTNote *)reminder;
- (NSString *)badge:(NSString *)bid;
- (void)postRequest:(id)request;
- (void)removeRequest:(id)request;
@end

typedef struct { double cpu, load, ramUsed, ramTotal, battery, batteryTemp, chipTemp, health; NSInteger cycles; BOOL charging; } RTStats; // NAN = this phone doesn't say

@interface RTSystem : NSObject
+ (void)sample:(void (^)(RTStats stats))done;
+ (BOOL)toggleTorch;
+ (void)respring;
+ (void)uicache:(void (^)(NSString *result))done;
@end

@interface RTHole : UIView                     // a round hole with an app or a symbol in it
- (instancetype)initWithSize:(CGFloat)size back:(UIColor *)back tint:(UIColor *)tint;
- (void)showApp:(RTApp *)app;
- (void)showSymbol:(NSString *)symbol;
@end

@interface RTCore : UIView                     // the clock gear; also shows a gauge or the quick tools
@property(nonatomic) CGFloat gearAngle, phase;
@property(nonatomic) BOOL showsTools;
@property(nonatomic, copy) void (^tapped)(void), (^held)(void), (^tool)(NSString *key);
- (void)top:(NSString *)top main:(NSString *)main sub:(NSString *)sub fill:(CGFloat)fill hot:(BOOL)hot;
- (void)flash:(NSString *)text;
- (void)setTools:(NSArray<NSArray *> *)tools;  // [key, title, on]
@end

@interface RTGauge : UIControl
@property(nonatomic, copy) NSString *key;
- (instancetype)initWithKey:(NSString *)key title:(NSString *)title;
- (void)value:(NSString *)value fill:(CGFloat)fill hot:(BOOL)hot;
@end

@interface RTFeed : UIView <UITableViewDataSource, UITableViewDelegate>
@property(nonatomic) BOOL showsReminders;
@property(nonatomic, copy) void (^picked)(RTNote *note, BOOL reminder);
- (void)reload;
@end

@interface RTAppCell : UITableViewCell
@property(nonatomic, copy) void (^starred)(void);
- (void)showApp:(RTApp *)app head:(NSString *)head;
@end

UIButton *RTButton(NSString *title, NSString *symbol, CGFloat size, UIColor *color, void (^action)(void));

@interface RTDial : UIView
@property(nonatomic) BOOL left, letters, editing;
@property(nonatomic) CGPoint hub;              // centre, in the superview
@property(nonatomic, readonly) CGFloat angle;
@property(nonatomic, readonly) NSInteger current;
@property(nonatomic, copy) void (^open)(RTApp *app), (^add)(NSInteger set), (^remove)(RTApp *app, NSInteger set), (^hold)(void), (^turned)(CGFloat angle), (^scrub)(CGFloat position);
- (void)reload;
- (void)spin:(NSInteger)quarters animated:(BOOL)animated;
- (CGPoint)point:(CGFloat)theta radius:(CGFloat)radius;   // theta as for the right hand; mirrored for the left
@end

// Apple's own home screen items. They are masked, never removed, so turning Rotor off brings them back at once.
void RTHideStock(UIView *host, UIView *rotor, BOOL active);
void RTHideStatusBar(UIWindow *home, BOOL hide);

@interface RTHome : UIViewController
- (void)refresh;                               // settings changed
- (void)tick;                                  // time and gauges, only while visible
- (void)goHome;
- (void)say:(NSString *)text;
- (void)copyLog;
- (void)scene:(NSString *)name;                // simulator only
@end
