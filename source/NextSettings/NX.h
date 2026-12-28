// Next Settings: the glossy look and the two first pages for iOS's own Settings app.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

#define NX_VERSION @"0.1.5"
#define NX_DOMAIN "com.nextsolution.nextsettings"
#define NX_RELOAD @"NextSettingsReload"

static inline id NXGet(id o, NSString *n) { SEL s = NSSelectorFromString(n); return o && [o respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(o, s) : nil; }
static inline BOOL NXCan(id o, NSString *n) { return [o respondsToSelector:NSSelectorFromString(n)]; }
static inline NSInteger NXNum(id o, NSString *n, NSInteger none) { SEL s = NSSelectorFromString(n); return o && [o respondsToSelector:s] ? ((NSInteger (*)(id, SEL))objc_msgSend)(o, s) : none; }
static inline BOOL NXYes(id o, NSString *n) { SEL s = NSSelectorFromString(n); return o && [o respondsToSelector:s] && ((BOOL (*)(id, SEL))objc_msgSend)(o, s); }
static inline BOOL NXTell(id o, NSString *n, BOOL v) { SEL s = NSSelectorFromString(n); if (![o respondsToSelector:s]) return NO; ((void (*)(id, SEL, BOOL))objc_msgSend)(o, s, v); return YES; }
static inline NSString *NXText(id v) { return [v isKindOfClass:NSString.class] && [v length] ? v : nil; }
void NXLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
id NXPref(NSString *key); void NXSetPref(NSString *key, id value);
void NXBump(void);
// A page that closes Settings, whichever tweak is to blame, is never opened by the side rail on its own.
BOOL NXCloses(NSString *ident); void NXOpening(NSString *ident); void NXOpened(void);

#pragma mark - Drawing

typedef struct { int n; uint32_t c[6]; CGFloat a[6], at[6]; } NXRamp;
typedef struct {
    CGSize size; CGFloat radius; NXRamp fill;
    CGFloat gloss, glossW, glossH, glossY; BOOL band;
    CGFloat topLine, rim, lift, sink;
    uint32_t edge; CGFloat edgeA;
    uint32_t glow; CGFloat glowA, glowY, glowB;
} NXPlate;
typedef struct { uint32_t light, main, deep, glow; } NXHue;
UIColor *NXHex(uint32_t rgb, CGFloat alpha);
UIBezierPath *NXIcon(NSString *key, CGFloat size);
UIImage *NXPaint(NXPlate p);
CGFloat NXPadOf(NXPlate p);
void NXPut(UIImageView *v, NXPlate p, CGRect r);
void NXBlob(CGContextRef c, CGFloat x, CGFloat y, CGFloat rx, CGFloat ry, uint32_t rgb, CGFloat alpha, CGFloat end);
void NXSweep(CGContextRef c, CGRect r, NXRamp ramp);
NXHue NXHueNamed(NSString *name);
NXPlate NXGelPlate(NSString *hue, BOOL on, BOOL flat, CGFloat radius, BOOL day);
NXPlate NXPanel(CGFloat radius, BOOL day);
UIFont *NXFont(CGFloat size, BOOL bold);
BOOL NXDay(UIView *v);
UIColor *NXInk(void), *NXSoft(void), *NXLine(void), *NXLink(void);

#pragma mark - The look on Apple's own pages

@interface NXGround : UIImageView @property(nonatomic) CGRect slice; @end      // the colored background; slice: only this part of the screen of it
void NXSkinTable(UITableView *t);
void NXSkinCell(UITableViewCell *c, BOOL before);
void NXLit(UITableViewCell *c);
void NXSkinSwitch(UISwitch *s);
void NXSkinSlider(UISlider *s); void NXLevel(UISlider *s);
void NXSkinHeader(UITableViewHeaderFooterView *h);
void NXSkinBar(UINavigationBar *b);
void NXSkinSearch(UISearchBar *b);

#pragma mark - Our own pages

@interface NXItem : NSObject                                         // one row of Apple's first page
@property(nonatomic, strong) id spec; @property(nonatomic, copy) NSString *name, *ident, *icon, *hue, *app; @property(nonatomic, strong) UIImage *image; @property(nonatomic) NSInteger order; @property(nonatomic) BOOL notice;      // notice: something iOS wants done, shown wide on top
@end
@interface NXButton : UIControl
@property(nonatomic, readonly) UIImageView *plate, *picture; @property(nonatomic, strong) UILabel *name, *sub; @property(nonatomic, copy) void (^tap)(void), (^more)(void);
- (void)icon:(NSString *)key size:(CGFloat)size at:(CGPoint)center color:(UIColor *)color;
- (void)image:(UIImage *)i size:(CGFloat)size at:(CGPoint)center;
@end
@interface NXScroll : UIScrollView @end                               // these scroll from anywhere, also when the finger starts on a button
@interface NXList : UITableView @end
@interface NXBar : UIView
@property(nonatomic) NSInteger chosen; @property(nonatomic, copy) void (^picked)(NSInteger i);
- (void)choose:(NSInteger)i animated:(BOOL)a;
@end
@interface NXHost : NSObject
+ (NXHost *)shared;
@property(nonatomic, weak) UIViewController *list; @property(nonatomic, strong) NSArray<NXItem *> *core, *apps, *tweaks; @property(nonatomic, strong) NXItem *account;
@property(nonatomic, copy) BOOL (^catcher)(UIViewController *vc);    // the side rail takes the next page Settings wants to open
@property(nonatomic, readonly) BOOL covers;                          // our page lies over Apple's list
- (void)attach:(UIViewController *)list;
- (void)appear:(BOOL)animated; - (void)leave; - (void)layout; - (void)refresh; - (void)searchEnded;
- (void)open:(NXItem *)i; - (void)storage:(NXItem *)general;
- (NXItem *)item:(NSString *)icon;
- (NSString *)value:(NXItem *)i;
- (NSNumber *)state:(NSString *)icon; - (void)flip:(NSString *)icon;
@end
@interface NXPage : UIView                                           // what the bar switches between
- (void)fill; - (void)shown;
@end
@interface NXTiles : NXPage @end
@interface NXRail : NXPage @end
@interface NXShelf : NXPage - (instancetype)initWithTweaks:(BOOL)tweaks; - (instancetype)initWithEverything; @end
