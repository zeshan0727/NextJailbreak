// Next Control: four complete designs for Control Center.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

#define NC_DOMAIN "com.nextsolution.nextcontrol"
#define NC_RELOAD "com.nextsolution.nextcontrol/reload"
#define NC_VERSION @"0.1.7"

static inline BOOL NCCan(id o, NSString *name) { return [o respondsToSelector:NSSelectorFromString(name)]; }
static inline id NCGet(id o, NSString *name) { SEL s = NSSelectorFromString(name); return [o respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(o, s) : nil; }
static inline BOOL NCYes(id o, NSString *name) { SEL s = NSSelectorFromString(name); return [o respondsToSelector:s] && ((BOOL (*)(id, SEL))objc_msgSend)(o, s); }
static inline NSInteger NCNum(id o, NSString *name, NSInteger other) { SEL s = NSSelectorFromString(name); return [o respondsToSelector:s] ? ((NSInteger (*)(id, SEL))objc_msgSend)(o, s) : other; }
static inline BOOL NCTell(id o, NSString *name, BOOL v) { SEL s = NSSelectorFromString(name); if (![o respondsToSelector:s]) return NO; ((void (*)(id, SEL, BOOL))objc_msgSend)(o, s, v); return YES; }
static inline BOOL NCCall(id o, NSString *name) { SEL s = NSSelectorFromString(name); if (![o respondsToSelector:s]) return NO; ((void (*)(id, SEL))objc_msgSend)(o, s); return YES; }
static inline NSString *NCText(id v) { return [v isKindOfClass:NSString.class] && [v length] ? v : nil; }

void NCLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
id NCPref(NSString *key);
void NCSetPref(NSString *key, id value);
UIColor *NCHex(uint32_t rgb, CGFloat alpha);
UIBezierPath *NCIcon(NSString *key, CGFloat size);
void NCBump(UIImpactFeedbackStyle style);
void NCSettings(void);                                               // read the haptics setting again
CGFloat NCStretch(CGFloat over, CGFloat most);                      // how far something gives past its end

#pragma mark - Drawing

typedef struct { int n; uint32_t c[6]; CGFloat a[6], at[6]; } NCRamp;
typedef struct {
    CGSize size; CGFloat radius; NCRamp fill;
    CGFloat gloss, glossW, glossH, glossY;      // an oval shine near the top, as parts of the size
    BOOL band;                                  // a flat shine over the upper half instead
    CGFloat topLine, rim, lift, sink;           // white line on top, white edge, light from below, shade from above
    uint32_t edge; CGFloat edgeA;               // a thin colored edge, for light plates
    uint32_t glow; CGFloat glowA, glowY, glowB; // the shadow or glow outside
} NCPlate;
UIImage *NCPaint(NCPlate p);
void NCPut(UIImageView *v, NCPlate p, CGRect r);
void NCBlob(CGContextRef c, CGFloat x, CGFloat y, CGFloat rx, CGFloat ry, uint32_t rgb, CGFloat alpha, CGFloat end);
void NCSweep(CGContextRef c, CGRect r, NCRamp ramp);
typedef struct { uint32_t light, main, deep, glow; } NCHue;
NCHue NCHueNamed(NSString *name);
BOOL NCIsDay(void);                             // the phone is in light mode
NCPlate NCGelPlate(NSString *hue, BOOL on, BOOL flat, CGFloat radius, BOOL day);

#pragma mark - Switches and the system

@interface NCSwitch : NSObject
@property(nonatomic, copy) NSString *key, *name, *hue, *module;     // module: one of the phone's own Control Center modules
@property(nonatomic, strong) UIImage *image;
@property(nonatomic, readonly) NSString *mark;                      // what it is remembered by
+ (NSArray<NCSwitch *> *)named:(NSString *)keys;
@end

@interface NCSim : NSObject
@property(nonatomic, copy) NSString *name, *label, *detail, *brief;    // the network, the name given in Settings, a second line, and the shortest that tells them apart
@property(nonatomic) NSInteger bars, slot;
@property(nonatomic) BOOL data;
@end

typedef struct { double cpu, ramUsed, ramTotal, battery, temp, down, up; BOOL charging; } NCStats;

@interface NCSystem : NSObject
@property(class, nonatomic, readonly) NCSystem *shared;
@property(nonatomic) BOOL sample;                                   // the Settings preview and the pictures: made-up numbers, no actions
@property(nonatomic, weak) UIViewController *overlay;               // Apple's Control Center controller
@property(nonatomic, copy) void (^changed)(void), (^ticked)(void), (^song)(void), (^say)(NSString *), (^close)(void (^)(void)), (^expand)(NSString *);
@property(nonatomic, readonly) NCStats stats;
@property(nonatomic, readonly) NSArray<NCSim *> *sims;
@property(nonatomic, readonly) NSArray<NCSwitch *> *extras;         // the phone's other modules, found by themselves
@property(nonatomic, readonly) NSString *title, *artist;
@property(nonatomic, readonly) UIImage *art;
@property(nonatomic, readonly) BOOL playing;
@property(nonatomic, readonly) double progress;
@property(nonatomic) float brightness, volume;
@property(nonatomic) float warmth, white;                           // Night Shift's color, and how bright white may get (1: untouched)
@property(nonatomic) float ringing, calls;                          // the two other volumes
@property(nonatomic, readonly) NSString *output;                    // where the sound goes
@property(nonatomic, readonly) NSInteger outputLeft;                 // battery of what plays, 0 when it has none
@property(nonatomic, readonly) BOOL canCancelNoise;                 // headphones with noise modes are connected
- (void)pickOutput;
- (void)settle;                                                     // the finger left a slider: keep what it chose
- (void)look:(BOOL)day;                                             // light or dark mode
@property(nonatomic, readonly) NSArray<NSString *> *focusNames;
@property(nonatomic, readonly) NSInteger focus;                     // which one is on, or -1
- (void)start;
- (void)stop;
- (void)warm;
- (NSNumber *)state:(NCSwitch *)w;                                  // nil: a button without a state
- (NSString *)detail:(NSString *)key;
- (void)tap:(NCSwitch *)w;
- (void)hold:(NCSwitch *)w;
- (void)pickSim:(NSInteger)i;
- (void)pickFocus:(NSInteger)i;
- (void)media:(int)command;                                         // 2 play or pause, 4 next, 5 previous
@end
NSString *NCSpeed(double bytes);

#pragma mark - The designs

@interface NCButton : UIControl
@property(nonatomic, strong) NCSwitch *item;
@property(nonatomic, readonly) UIImageView *plate;
@property(nonatomic, strong) UILabel *name, *sub;
@property(nonatomic) BOOL on;
@property(nonatomic, copy) void (^dress)(NCButton *b, BOOL on);
@property(nonatomic, copy) void (^tap)(void), (^more)(void);         // more: held, when it isn't a switch
@property(nonatomic) BOOL loose;                                    // may be taken off the page
@property(nonatomic) CGPoint corner;                                // where its cross goes
@property(nonatomic, copy) void (^cross)(void);                     // edit mode: shakes, and a tap does this instead
- (void)icon:(NSString *)key size:(CGFloat)size at:(CGPoint)center;
- (void)tint:(UIColor *)color;
- (void)pop:(CGFloat)from after:(CFTimeInterval)delay;
@end

@interface NCSlide : UIView                                         // drag up or down anywhere on it; it gives a little past 0 and 100
@property(nonatomic) float value;
@property(nonatomic, readonly) BOOL held;
@property(nonatomic, copy) void (^moved)(float value), (^show)(float value), (^past)(CGFloat over), (^longer)(void), (^done)(void);      // longer: held still
@property(nonatomic) CGFloat travel;
@property(nonatomic) BOOL sideways;                                 // also follows left and right, for knobs
@property(nonatomic) CGFloat swell; @property(nonatomic) CGPoint pivot;      // how big it gets while held for its panel, and the point that stays put (0 to 1)
@end

@interface NCGrid : UIScrollView @end                               // lets a swipe go on to the page once it is at its end

@interface NCFace : UIView <UIScrollViewDelegate>
@property(nonatomic, readonly) NSMutableArray<NCButton *> *buttons;
@property(nonatomic, readonly) NCSystem *sys;
+ (NSArray<NSString *> *)names;
+ (NCFace *)style:(NSInteger)style;
- (void)build;
- (void)fill;                                                       // the lower switches, without the ones taken off
- (void)refill;
- (NSArray<NCSwitch *> *)keep:(NSArray<NCSwitch *> *)all;            // leaves out what was taken off, and remembers it for Others
@property(nonatomic, readonly) NSArray<NCSwitch *> *others;
@property(nonatomic) BOOL editing;
@property(nonatomic, copy) void (^moved)(void), (^openLight)(NCSlide *from), (^openSound)(NCSlide *from);
- (void)move:(NCSwitch *)w away:(BOOL)away;                         // nil puts everything back
@property(nonatomic, readonly) BOOL light;                          // dark text on a light page
- (NCPlate)panel;
- (void)paint:(CGContextRef)c size:(CGSize)s;                       // the background, whole screen
- (void)refresh;
- (void)tick;
- (void)song;
- (void)place:(UIView *)v open:(CGFloat)p;                          // where a part stands while the page is only partly open
- (void)arrive;                                                     // small moves once the page is let go
- (UIFont *)font:(CGFloat)size bold:(BOOL)bold;
- (UIColor *)ink;
- (UILabel *)text:(NSString *)t size:(CGFloat)size bold:(BOOL)bold at:(CGRect)r align:(NSTextAlignment)a in:(UIView *)v;
- (NCButton *)add:(NCSwitch *)w at:(CGRect)r in:(UIView *)v dress:(void (^)(NCButton *b, BOOL on))dress;
- (NCButton *)plain:(NSString *)icon size:(CGFloat)size color:(UIColor *)color at:(CGRect)r in:(UIView *)v tap:(void (^)(void))tap;
- (UIImageView *)plate:(NCPlate)p at:(CGRect)r in:(UIView *)v;
@end
@interface NCGel : NCFace @end
@interface NCCockpit : NCFace @end
@interface NCRacks : NCFace @end
@interface NCHalo : NCFace @end

@interface NCStage : UIView                                         // a design at any screen size, with its background and messages
@property(nonatomic) NSInteger style;
@property(nonatomic, strong, readonly) NCFace *face;
@property(nonatomic, copy) void (^leave)(void);
- (instancetype)initWithStyle:(NSInteger)style;
- (void)say:(NSString *)text;
@property(nonatomic) BOOL editing;
@property(nonatomic) BOOL othersOpen;
@property(nonatomic) BOOL lightOpen;                                // everything about the screen's light, opened by holding brightness
- (void)openLightFrom:(UIView *)v sound:(BOOL)sound;
- (void)refresh;
- (void)checkDay;                                                   // Gel is light by day and dark by night
- (void)follow;                                                     // closed, waiting for the finger
- (void)pull:(CGFloat)distance;
- (void)appear:(CGFloat)speed;
- (void)vanish;
@end
