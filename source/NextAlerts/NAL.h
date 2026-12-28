// Next Alerts: shared by the Lock Screen engine and the Settings preview.
#import <UIKit/UIKit.h>
#define NAL_VERSION "1.0.1"

extern NSString *const NALDomain, *const NALReloadName;
typedef NS_ENUM(NSInteger, NALStyle) { NALStyleTiles, NALStyleDayline, NALStyleSentence, NALStylePebbles, NALStyleFan, NALStyleBullet };
typedef NS_ENUM(NSInteger, NALDo) { NALDoClear, NALDoOpen, NALDoNothing, NALDoCopy, NALDoView, NALDoStop, NALDoRun, NALDoClearAll, NALDoReply, NALDoOff, NALDoOffNow };

// One button: ours, or one that came with the notification.
@interface NALAct : NSObject
@property(nonatomic, copy) NSString *title, *name;      // name: the app's own identifier
@property(nonatomic) NALDo what;
@property(nonatomic) BOOL typed;                        // a reply that needs text
@property(nonatomic, strong) id action;
+ (instancetype)title:(NSString *)title does:(NALDo)what;
@property(nonatomic, readonly) BOOL stops, snoozes;
@end


@interface NALConfig : NSObject
@property(nonatomic) BOOL enabled, sample, codes, amounts, haptics, still, summary;
@property(nonatomic) NSInteger style, color, fill, letters, ink, anchor, arrive, content, group, order, age, after, hold, maxShown, aod, charge;
@property(nonatomic) CGFloat top, bottom, corner, scale, gap;
@property(nonatomic, strong) UIColor *accent;
+ (NSDictionary *)defaults;
+ (id)read:(NSString *)key;
+ (void)write:(id)value key:(NSString *)key;
+ (instancetype)current;
@property(nonatomic, readonly) UIColor *paper;          // text straight on the wallpaper
@property(nonatomic, readonly) UIColor *paperOpposite;
@end

@interface NALItem : NSObject
@property(nonatomic, copy) NSString *key, *section, *app, *title, *body, *hiddenLine, *code, *amount;
@property(nonatomic, copy) NSString *summary;           // Next Summary's text, when it has made one
@property(nonatomic, strong) NSDate *date;
@property(nonatomic, strong) UIImage *icon;
@property(nonatomic, strong) UIColor *color;
@property(nonatomic) BOOL messaging, clock, keep;        // clock: alarm or timer. keep: iOS does not allow clearing it
@property(nonatomic, copy) NSArray<NALAct *> *acts;     // the app's own buttons
@property(nonatomic) NSInteger level;                   // 0 passive, 1 normal, 2 time sensitive, 3 critical
@property(nonatomic, strong) id request;
- (void)readText;                                       // finds a code or an amount
+ (NSArray<NALItem *> *)samples;
@end

@interface NALGroup : NSObject
@property(nonatomic, copy) NSString *key;
@property(nonatomic, strong) NSArray<NALItem *> *items; // newest first
@property(nonatomic, readonly) NALItem *lead;
+ (NSArray<NALGroup *> *)groupsFrom:(NSArray<NALItem *> *)items config:(NALConfig *)c shown:(BOOL)shown;
- (UIColor *)tone:(NALConfig *)c;
- (NSString *)code:(NALConfig *)c shown:(BOOL)shown;
- (NSString *)big:(NALConfig *)c shown:(BOOL)shown;     // one strong line
- (NSString *)sub:(NALConfig *)c shown:(BOOL)shown;     // what stands under it
- (NSString *)who:(BOOL)shown;                          // sender, or the app
- (NSString *)message:(NALConfig *)c shown:(BOOL)shown; // a full sentence
- (NSString *)countLine;
- (NSArray<NALAct *> *)buttons:(NALConfig *)c shown:(BOOL)shown copied:(BOOL)copied;   // at most four
@end

UIColor *NALHex(NSString *hex);
UIColor *NALMix(UIColor *a, UIColor *b, CGFloat t);
UIColor *NALInkOn(UIColor *tone);
UIColor *NALColorOfIcon(UIImage *icon);
UIFont *NALFont(CGFloat size, UIFontWeight weight, NALConfig *c, BOOL big);
NSString *NALClock(NSDate *date);
NSString *NALAgo(NSDate *date);

@class NALStage;
@protocol NALStageDelegate <NSObject>
- (void)stage:(NALStage *)stage does:(NALDo)what group:(NALGroup *)group;
@end

// One notification layout. Nothing in it moves by itself: only on touch or when something arrives.
@interface NALStage : UIView
@property(nonatomic, strong) NALConfig *config;
@property(nonatomic, copy) NSArray<NALGroup *> *groups;
@property(nonatomic, copy) NSArray<NALItem *> *all;      // also the ones above "Show at most"
@property(nonatomic) BOOL shown;                        // message text may be read
@property(nonatomic, copy) NSSet<NSString *> *fresh;    // groups that just arrived
@property(nonatomic, weak) id<NALStageDelegate> delegate;
@property(nonatomic, copy) NSString *picked, *copied;
@property(nonatomic, strong) NALAct *pressed;           // the button behind the current "does"
+ (instancetype)stageForStyle:(NALStyle)style;
- (void)update:(BOOL)animated;
- (void)stop;
@end

// Shared parts.
@interface NALPlate : UIView
@property(nonatomic, readonly) UIColor *ink, *soft;
- (void)paint:(UIColor *)tone config:(NALConfig *)c corner:(CGFloat)corner;
@end
@interface NALBar : UIView                               // the row of buttons
@property(nonatomic) BOOL wide;                         // the first button fills the row
- (void)fill:(NALGroup *)g stage:(NALStage *)stage first:(UIColor *)fill on:(UIColor *)on line:(UIColor *)line;
@end
@interface NALHead : UIView                              // icon, sender, text, two buttons
@property(nonatomic) NSInteger lines;
@property(nonatomic) CGFloat textSize;
- (void)fill:(NALGroup *)g stage:(NALStage *)stage ink:(UIColor *)ink on:(UIColor *)ground;
- (CGFloat)heightForWidth:(CGFloat)width;
@end
@interface NALStage (Parts)
- (BOOL)quietMotion;
- (void)move:(BOOL)animated block:(void (^)(void))block;
- (void)arrive:(UIView *)view key:(NSString *)key animated:(BOOL)animated;
- (void)tick;                                            // haptic
- (void)wake;                                            // the screen came on
- (void)rest;                                            // the screen went off
- (NALGroup *)pickedGroup;
- (void)does:(NALDo)what group:(NALGroup *)g;
- (void)holdOn:(UIView *)view key:(NSString *)key;       // tap and hold
- (void)tapOn:(UIView *)view target:(id)target action:(SEL)action;
@end
// The full view of one notification, in our own design.
@interface NALFull : UIView
@property(nonatomic, copy) NSString *item, *key;        // the message and the group on show
@property(nonatomic, readonly) NALGroup *group;
@property(nonatomic, readonly) BOOL typing;
// Nothing: closed. Reply with a text: send it. Reply without one: no keyboard here.
@property(nonatomic, copy) void (^does)(NALDo what, NALGroup *g, NALAct *act, NSString *text);
- (void)fill:(NALGroup *)g others:(NSArray<NALGroup *> *)others config:(NALConfig *)c animated:(BOOL)animated;
- (void)openFrom:(CGRect)from;
- (void)closeTo:(CGRect)to animated:(BOOL)animated;
- (void)type;
- (void)sent;
- (void)askOff:(BOOL)direct;                             // "Turn off this app's notifications?"
- (void)offFailed;
@end
void NALMove(BOOL animated, void (^block)(void));       // the spring everything uses
CGFloat NALGive(CGFloat d, CGFloat max);                // resists more the further it is pulled
BOOL NALBehind(UIView *mine, UIGestureRecognizer *r);   // a page behind us that also wants this swipe
void NALOwnHold(UIView *view);                            // holding a finger on it never opens the wallpaper editor
BOOL NALTouched(void);                                  // a finger that came down on a notification is still there
void NALHoldPages(UIView *mine);                        // the pages behind let go of this touch
UIButton *NALButton(void);
void NALDress(UIButton *b, NSString *title, UIColor *fill, UIColor *ink, NALConfig *c);
void NALPress(CALayer *layer, BOOL down);                // gives a little under the finger
void NALSay(UILabel *label, NSString *text);             // changes text with a soft fade
NSString *NALKeyOf(UIView *view);
void NALSetKey(UIView *view, NSString *key);
