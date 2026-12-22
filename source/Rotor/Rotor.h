// Rotor: shared types.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

#define RT_VERSION "1.1.0~test2"
#define RT_DOMAIN  "com.nextsolution.rotor"
#define RT_RELOAD  "com.nextsolution.rotor/reload"
#define RT_SLOTS   14      // places on one quarter of the dial: 3 + 5 + 6; a longer section goes on over the next quarter

#define RTHex(v) [UIColor colorWithRed:((v)>>16&255)/255. green:((v)>>8&255)/255. blue:((v)&255)/255. alpha:1]
// The current theme (RTTheme.m)
UIColor *RTTint(NSInteger index);
void RTLoadTheme(void);
NSString *RTLook(void);                        // changes when the screen has to be redrawn in other colors
NSArray<NSArray<NSString *> *> *RTThemes(void); // [id, name, hex]
UIColor *RTFromHex(NSString *hex);
NSString *RTToHex(UIColor *color);
#define RTWheel  RTTint(0)
#define RTInk    RTTint(1)
#define RTBack   RTTint(2)
#define RTPanel  RTTint(3)
#define RTLine   RTTint(4)
#define RTText   RTTint(5)
#define RTDim    RTTint(6)
#define RTHot    RTTint(7)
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
@property(nonatomic, copy) NSString *group;    // the section it starts in
@end

@interface RTSection : NSObject                // one quarter of the dial
@property(nonatomic, copy) NSString *key, *name;
@property(nonatomic) BOOL on;
@property(nonatomic, strong) NSMutableArray<NSString *> *bids;
@end

typedef NS_ENUM(NSInteger, RTIcons) { RTIconsLine, RTIconsRound, RTIconsOriginal };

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
@property(nonatomic, readonly) NSMutableArray<RTSection *> *sections; // all of them, in the user's order
@property(nonatomic) BOOL enabled, leftHand, sample;                  // sample: the preview in Settings, which opens and saves nothing
@property(nonatomic) RTIcons icons;
@property(nonatomic, copy) void (^changed)(void), (^denied)(void);
- (BOOL)on:(NSString *)option;                 // show and hide switches from Settings
- (void)loadPrefs;
- (void)resetSections;
- (void)saveSections;
- (NSArray<RTSection *> *)shownSections;
- (RTSection *)section:(NSString *)key;
- (BOOL)isLocked:(NSString *)bid;
- (void)setLocked:(BOOL)locked bid:(NSString *)bid;
- (void)reloadApps;
- (void)reloadReminders;
- (RTApp *)app:(NSString *)bid;
- (NSArray<RTApp *> *)appsIn:(RTSection *)section;
- (BOOL)isFavorite:(NSString *)bid;
- (void)toggleFavorite:(NSString *)bid;
- (void)add:(NSString *)bid to:(RTSection *)section;
- (void)remove:(NSString *)bid from:(RTSection *)section;
- (void)place:(NSString *)bid from:(NSString *)from to:(NSString *)to at:(NSUInteger)index;      // section keys; counts installed apps only
- (void)sort:(RTSection *)section;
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
- (void)setTargets:(NSArray<NSString *> *)names; // section names to drop an app on; nil puts the clock back
- (NSInteger)targetAt:(CGPoint)point;            // lights up the name under the point; -1 for none
@end

@interface RTGauge : UIControl
@property(nonatomic, copy) NSString *key;
- (instancetype)initWithKey:(NSString *)key title:(NSString *)title;
- (void)value:(NSString *)value fill:(CGFloat)fill hot:(BOOL)hot;
@end

@interface RTFeed : UIView <UITableViewDataSource, UITableViewDelegate>
@property(nonatomic) BOOL showsReminders, open;  // open: only for the compact one, whose list drops down over the clock
@property(nonatomic, copy) void (^picked)(RTNote *note, BOOL reminder);
- (instancetype)initWithFrame:(CGRect)frame compact:(BOOL)compact;    // compact: just the two counts, for small iPhones
- (void)reload;
@end

@interface RTAppCell : UITableViewCell
@property(nonatomic, copy) void (^starred)(void);
- (void)showApp:(RTApp *)app head:(NSString *)head;
- (void)showPicked:(BOOL)picked;               // a tick instead of the star
@end

UIButton *RTButton(NSString *title, NSString *symbol, CGFloat size, UIColor *color, void (^action)(void));

@interface RTDial : UIView
@property(nonatomic) BOOL left, letters, editing;
@property(nonatomic) CGPoint hub;              // centre, in the superview
@property(nonatomic, readonly) CGFloat angle;
@property(nonatomic, readonly) RTSection *current;
@property(nonatomic, readonly) NSInteger part;     // 0, or more on the further quarters of a long section
@property(nonatomic, copy) void (^open)(RTApp *app), (^add)(RTSection *section), (^remove)(RTApp *app, RTSection *section), (^hold)(void), (^turned)(CGFloat angle), (^scrub)(CGFloat position);
@property(nonatomic, copy) void (^lifting)(BOOL on), (^sent)(RTApp *app, NSString *from, NSInteger target);     // an app is being dragged; it was dropped on a section name
@property(nonatomic, copy) NSInteger (^over)(CGPoint point);                                                      // which section name is under it
- (void)reload;
- (void)spin:(NSInteger)quarters animated:(BOOL)animated;
- (CGPoint)point:(CGFloat)theta radius:(CGFloat)radius;   // theta as for the right hand; mirrored for the left
@end

// Apple's own home screen items. They are masked, never removed, so turning Rotor off brings them back at once.
void RTHideStock(UIView *host, UIView *rotor, BOOL active);
void RTHideStatusBar(UIWindow *home, BOOL hide);

@interface RTHome : UIViewController
- (void)refresh;                               // settings or data changed
- (void)toast:(NSString *)text;
- (void)tick;                                  // time and gauges, only while visible
- (void)goHome;
- (void)say:(NSString *)text;
- (void)copyLog;
- (void)scene:(NSString *)name;                // shows one state, for the Settings preview and the tests
@end
