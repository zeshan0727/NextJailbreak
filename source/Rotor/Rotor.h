// Rotor: shared types.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

#define RT_VERSION "1.4.0~test3"
#define RT_DOMAIN  "com.nextsolution.rotor"
#define RT_RELOAD  "com.nextsolution.rotor/reload"

#define RTHex(v) [UIColor colorWithRed:((v)>>16&255)/255. green:((v)>>8&255)/255. blue:((v)&255)/255. alpha:1]
// The current theme (RTTheme.m)
UIColor *RTTint(NSInteger index);
void RTLoadTheme(void);
NSString *RTLook(void);                        // changes when the screen has to be redrawn in other colors
NSString *RTThemeNow(void);                    // the chosen theme, or the one that the wallpaper or the time of day brings
NSArray<NSArray<NSString *> *> *RTThemes(void); // the classic ones: [id, name, hex]
NSArray<NSArray<NSString *> *> *RTStyles(void); // the ones with many colors: [id, name]; "mine" is mixed by the user
NSDictionary *RTMyColors(void);                // top, low, back and keys as hex, and round
NSArray<UIColor *> *RTSwatch(NSString *key);   // page, three shelves and the numbers
UIColor *RTFromHex(NSString *hex);
NSString *RTToHex(UIColor *color);
UIColor *RTBlend(UIColor *a, UIColor *b, CGFloat part);
UIColor *RTPale(CGFloat white);                // the accent, mixed with white
#define RTWheel  RTTint(0)
#define RTInk    RTTint(1)
#define RTBack   RTTint(2)
#define RTPanel  RTTint(3)
#define RTLine   RTTint(4)
#define RTText   RTTint(5)
#define RTDim    RTTint(6)
#define RTHot    RTTint(7)
#define RTKeyBack  RTTint(8)                   // a key on a shelf or ring, and what is on it
#define RTKeyFront RTTint(9)
#define RTLabelInk RTTint(13)                  // text on the big buttons
#define RTSecond   RTTint(14)
#define RTEdge     RTTint(15)                  // around badges
#define RTSolid    RTTint(16)                  // the panel, never see-through
#define RTBase     RTTint(17)                  // the page, never see-through
#define RTMini     RTTint(18)
#define RTKeyLip   RTTint(19)                  // the lower edges, for themes that have them
#define RTLip      RTTint(20)
BOOL RTSmooth(void);                           // rounded shelves and keys, without teeth and lower edges
BOOL RTLightPage(void);
enum { RTGlassNone, RTGlassFrosted, RTGlassCrystal, RTGlassStained, RTGlassPlanks }; int RTGlass(void);      // which glass the theme is made of (RTGlass.m)
UIColor *RTPaneText(void);                     // on a pane: Frosted is light glass over a dark page
UIColor *RTPaneMark(void);
// A wash is one color, or two that run from left to right. Shelves count from 0, -1 is the one that stays at the bottom.
NSArray<UIColor *> *RTPageWash(void);          // from top to bottom; nil: RTBack alone
NSArray<UIColor *> *RTButtonWash(void);
NSArray<UIColor *> *RTShelfWash(NSInteger index, NSInteger count);
UIColor *RTShelfOn(NSInteger index, NSInteger count);      // text on it
UIColor *RTShelfLine(NSInteger index);         // its outline, or nil
NSArray<UIColor *> *RTRingWash(NSInteger ring);
UIColor *RTRingOn(NSInteger ring);
UIColor *RTRingLine(NSInteger ring);
UIColor *RTRingTeeth(void);
UIColor *RTKeyLine(void);                      // the outline of keys, or nil
UIColor *RTTrail(NSInteger index, NSInteger count);        // a line, a pad or a whole ground in the color of a section, always clear of the page
UIColor *RTReelColor(NSInteger index);         // behind the rolling numbers
UIColor *RTDigitOn(UIColor *color);
UIColor *RTFadeAt(CGFloat alpha);              // where a reel turns away
UIColor *RTMarkOn(UIColor *on);                // text on a mark that has the color of the text around it
UIColor *RTReadable(UIColor *on);
#define RTMono(s, w) [UIFont monospacedSystemFontOfSize:(s) weight:(w)]
#define RTFont(s, w) [UIFont systemFontOfSize:(s) weight:(w)]
#define RTRad(d) ((d) * M_PI / 180.0)

// Private API is only ever called through these, so a missing method is a nil, not a crash.
static inline id RTGet(id o, NSString *name) { SEL s = NSSelectorFromString(name); return [o respondsToSelector:s] ? ((id (*)(id, SEL))objc_msgSend)(o, s) : nil; }
static inline BOOL RTYes(id o, NSString *name) { SEL s = NSSelectorFromString(name); return [o respondsToSelector:s] && ((BOOL (*)(id, SEL))objc_msgSend)(o, s); }
static inline BOOL RTInt(id o, NSString *name, NSInteger *v) { SEL s = NSSelectorFromString(name); if (![o respondsToSelector:s]) return NO; *v = ((int (*)(id, SEL))objc_msgSend)(o, s); return YES; }
static inline NSString *RTString(id v) { return [v isKindOfClass:NSString.class] && [v length] ? v : nil; }

void RTLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
NSString *RTLogText(void);
id RTPref(NSString *key);
void RTSetPref(NSString *key, id value);

typedef NS_ENUM(NSInteger, RTKind) { RTKindNormal, RTKindSystem, RTKindPackage };

@interface RTApp : NSObject
@property(nonatomic, copy) NSString *bid, *name, *symbol, *letter;
@property(nonatomic, copy) NSString *group;    // the section it starts in
@property(nonatomic, copy) NSString *genre;    // its App Store category, a first name for a folder
@property(nonatomic) RTKind kind;              // who installed it, which decides if it can be deleted here
@property(nonatomic, strong) NSDate *added;    // when it was installed; updates don't change it. nil: part of iOS, or not known
@end

@interface RTSection : NSObject                // a named group of apps on one of the rings
@property(nonatomic, copy) NSString *key, *name;
@property(nonatomic) BOOL on, folder;           // folder: one icon that opens as a wheel of its own
@property(nonatomic) NSInteger ring;           // 0 is closest to the thumb, 2 the outer one
@property(nonatomic, strong) NSMutableArray<NSString *> *bids;       // apps, and the marks of folders
@property(nonatomic, readonly) NSString *mark;
@end

typedef NS_ENUM(NSInteger, RTIcons) { RTIconsLine, RTIconsRound, RTIconsOriginal };

@interface RTNote : NSObject                   // a notification or a reminder
@property(nonatomic, copy) NSString *key, *bid, *title, *text;
@property(nonatomic, strong) NSDate *date;
@property(nonatomic) BOOL done;
@property(nonatomic, strong) id source;        // EKReminder when it can be ticked off
@end

#define RTFolderShelf @"folders"                 // the shelf for folders that are on no other shelf
#define RTLiveShelf @"live"                      // the shelf that fills itself: new apps and the last three opened. Only on the shelves
#define RTFolderMark @"folder:"                  // with the folder's key: a folder's place among the apps of a shelf
#define RTIsFolder(x) [(x) hasPrefix:RTFolderMark]

@interface RTData : NSObject
+ (instancetype)shared;
@property(nonatomic, readonly) NSArray<RTApp *> *apps;               // every app, A to Z
@property(nonatomic, readonly) NSArray<RTNote *> *notes, *reminders; // newest first; soonest first
@property(nonatomic, readonly) RTNote *nextEvent;
@property(nonatomic, readonly) NSArray<NSString *> *recents;
@property(nonatomic, readonly) NSMutableArray<RTSection *> *sections; // all of them, in the user's order
@property(nonatomic) BOOL enabled, leftHand, sample;                  // sample: the preview in Settings, which opens and saves nothing
@property(nonatomic) RTIcons icons;
@property(nonatomic, copy) NSString *style;       // the home style, one of +styles
@property(nonatomic, readonly) BOOL shelves;      // every style but the rings: the sections in the order of the shelves, and Rotor's own status bar
+ (NSArray<NSArray<NSString *> *> *)styles;       // [id, name, what it does]
- (NSArray<NSString *> *)nextStyle;
@property(nonatomic, copy) NSString *fixedShelf;                  // the shelf that stays at the bottom, @"none" for none
@property(nonatomic, strong) NSArray<NSString *> *shelfKeys;      // the sections as shelves, top to bottom; their order is kept apart from the rings
@property(nonatomic, strong) NSArray<NSString *> *indicators;      // the live indicators on the home screen, four at most
@property(nonatomic, strong) NSArray<NSString *> *missing;         // the ones this iPhone doesn't report
@property(nonatomic) NSInteger liveRecents;    // how many recent apps the shelf that fills itself shows, 1 to 8
@property(nonatomic) double folderSpeed;       // how fast a folder opens and closes: 1 is normal, from .5 to 3
@property(nonatomic, copy) void (^changed)(void), (^denied)(void);
- (BOOL)on:(NSString *)option;                 // show and hide switches from Settings
- (void)loadPrefs;
- (void)resetSections;
- (void)saveSections;
- (NSArray<RTSection *> *)shownSections;
- (RTSection *)section:(NSString *)key;
- (NSArray<RTSection *> *)shownIn:(NSInteger)ring;
- (RTSection *)makeSection:(NSString *)name folder:(BOOL)folder;
- (BOOL)isLocked:(NSString *)bid;
- (void)setLocked:(BOOL)locked bid:(NSString *)bid;
- (void)reloadApps;
- (void)reloadReminders;
- (RTApp *)app:(NSString *)bid;
- (NSArray<RTApp *> *)appsIn:(RTSection *)section;
- (BOOL)isFavorite:(NSString *)bid;
- (NSArray<RTApp *> *)installed;               // everything the user installed, newest first
- (NSArray<RTApp *> *)fresh;                   // from the last seven days
- (BOOL)isUnopened:(RTApp *)app;               // fresh and not opened yet
- (void)toggleFavorite:(NSString *)bid;
- (void)add:(NSString *)bid to:(RTSection *)section;
- (NSArray<NSString *> *)idsIn:(RTSection *)shelf;                 // what a shelf shows, apps and folders; nil: the Folders shelf
- (RTSection *)folderAt:(NSString *)mark;
- (RTSection *)shelfOf:(RTSection *)folder;    // nil: it is on the Folders shelf
- (BOOL)keeps:(RTSection *)section;            // Favorites, and a folder in it: their apps also stay on their own shelf
- (void)drop:(NSString *)ident from:(RTSection *)from in:(RTSection *)to order:(NSArray<NSString *> *)shown;      // after a drag of an app or folder; to: nil for the Folders shelf
- (RTSection *)fold:(NSString *)bid onto:(NSString *)other from:(RTSection *)from in:(RTSection *)to;              // two apps become a folder in the place of the second
- (void)ungroup:(RTSection *)folder;
- (void)rename:(RTSection *)section to:(NSString *)name;
- (void)tidy:(RTSection *)folder;              // an empty folder goes
- (void)remove:(NSString *)bid from:(RTSection *)section;
- (void)place:(NSString *)bid from:(NSString *)from to:(NSString *)to at:(NSUInteger)index;      // section keys; counts installed apps only
- (void)sort:(RTSection *)section;
- (void)open:(NSString *)bid;
// The safe behind the clock: shortcuts and apps, in order. Its apps are in no other list of Rotor.
@property(nonatomic, copy) NSArray<NSString *> *safeKeys;         // a key from +tools, "app:" with a bundle id, "run:" with the name of a shortcut, or "url:" with a name, "|" and an address
@property(nonatomic, readonly) NSArray<RTApp *> *every;           // the apps in the safe too; only for choosing them
+ (NSArray<NSArray<NSString *> *> *)tools;       // [key, name, symbol]
- (BOOL)inSafe:(NSString *)bid;
- (void)setSafe:(BOOL)in bid:(NSString *)bid;
- (RTApp *)safeApp:(NSString *)bid;
- (void)openSafe:(NSString *)bid;                // without a second question, and it is not a recent app
- (void)check:(NSString *)name then:(void (^)(BOOL ok))done;       // asks for Face ID
- (void)used:(NSString *)bid;                    // it was opened: the first of the recent ones, and no longer new
- (void)prove:(NSString *)bid then:(void (^)(BOOL ok))done;        // asks for Face ID if the app is locked
- (void)erase:(NSString *)bid then:(void (^)(BOOL gone))done;      // deletes the app from the iPhone
- (void)finish:(RTNote *)reminder;
- (NSString *)badge:(NSString *)bid;
- (void)postRequest:(id)request;
- (void)removeRequest:(id)request;
@end

typedef struct { double cpu, load, ramUsed, ramTotal, battery, batteryTemp, chipTemp, health, gpu, watts, volts, amps, down, up, diskUsed, diskTotal, signal, apps, uptime; NSInteger cycles, heat; BOOL plugged, charging, mobile; } RTStats; // NAN = this phone doesn't say

@interface RTMeter : NSObject                   // one of the live indicators to choose from
@property(nonatomic, copy) NSString *key, *name, *about, *symbol;
+ (NSArray<RTMeter *> *)all;
+ (RTMeter *)key:(NSString *)key;
@end
@interface RTReading : NSObject                // what an indicator shows right now
@property(nonatomic, copy) NSString *value, *unit, *title, *detail;
@property(nonatomic) double raw, part;         // the number itself, and how full the ring or bar is (NAN: neither)
@property(nonatomic) double low, span;         // for the live line: where it starts (NAN: follows the values) and its smallest range; span 0 means a bar
@property(nonatomic) BOOL hot;
+ (instancetype)of:(NSString *)key from:(RTStats)s;
@end

@interface RTSystem : NSObject
+ (void)sample:(NSArray<NSString *> *)keys done:(void (^)(RTStats stats))done;      // measures only what these indicators need
+ (void)lookAtNetwork;                         // refreshes the three below, off the main thread
+ (NSString *)mobile;                          // 5G, 4G, 3G, E or nil
+ (NSInteger)dataSIM;                          // 0 or 1
+ (BOOL)onWiFi;
+ (BOOL)onMobile;                              // mobile data is switched on and works
+ (BOOL)toggleTorch;
+ (void)lookAtPower;                          // the charger came or went: read the battery now and a few times more
+ (NSString *)power:(RTStats)s;               // Battery, Charging or Plugged in
+ (NSNumber *)state:(NSString *)key;           // of a switch of iOS: dark, power, wifi, bluetooth, airplane or rotation; nil: not here
+ (BOOL)flip:(NSString *)key;                 // also lock and shot; NO: this iOS doesn't have it
+ (void)openAddress:(NSString *)address failed:(void (^)(void))failed;
+ (void)respring;
+ (void)uicache:(void (^)(NSString *result))done;
@end

@interface RTHole : UIView                     // a round hole with an app or a symbol in it
- (instancetype)initWithSize:(CGFloat)size back:(UIColor *)back tint:(UIColor *)tint;
- (void)showApp:(RTApp *)app;
- (void)showSymbol:(NSString *)symbol;
+ (UIImage *)icon:(NSString *)bid;             // the app's own icon, if SpringBoard has it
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
- (void)show:(RTReading *)r;                   // a number with a live line, or with a bar if it hardly changes
@end

@interface RTFeed : UIView <UITableViewDataSource, UITableViewDelegate>
@property(nonatomic) BOOL showsReminders, open;  // open: only for the compact one, whose list drops down over the clock
@property(nonatomic, copy) void (^picked)(RTNote *note, BOOL reminder), (^opened)(BOOL open);
- (instancetype)initWithFrame:(CGRect)frame compact:(BOOL)compact;    // compact: just the two counts, for small iPhones
- (void)reload;
@end

@interface RTAppCell : UITableViewCell
@property(nonatomic, copy) void (^starred)(void);
- (void)showApp:(RTApp *)app head:(NSString *)head;
- (void)setGroup:(NSString *)group note:(NSString *)note fresh:(BOOL)fresh;      // for the New tab: a title above the row, a line under the name, a mark beside it
@end

UIButton *RTButton(NSString *title, NSString *symbol, CGFloat size, UIColor *color, void (^action)(void));

@interface RTWash : UIView                     // a view in one or two colors
@property(nonatomic, strong) NSArray<UIColor *> *colors;
@property(nonatomic) BOOL down;                // from top to bottom
@end
void RTPaint(UIButton *button, NSArray<UIColor *> *wash);
UIButton *RTKeyCap(NSString *title, NSString *symbol, CGFloat size, BOOL bright, void (^action)(void));      // a key with a lower edge, for the shelves
UIButton *RTToolKey(NSArray *tool, void (^action)(void));      // [key, title, on], and an app as the fourth

@interface RTAction : NSObject                 // one line of the menu
@property(nonatomic, copy) NSString *title, *detail;
@property(nonatomic, strong) UIImage *image;
@property(nonatomic) NSInteger group;          // 0: the app's own, 1: added by a tweak, 2: about the app
@property(nonatomic) BOOL hot;
@property(nonatomic, copy) void (^run)(void);
+ (instancetype)title:(NSString *)title symbol:(NSString *)symbol group:(NSInteger)group run:(void (^)(void))run;
@end
@interface RTMenu : UIView                     // the menu of a held app
@property(nonatomic, copy) void (^closed)(void);
- (instancetype)initWithFrame:(CGRect)frame actions:(NSArray<RTAction *> *)actions key:(CGRect)key lift:(UIView *)lift bottom:(CGFloat)bottom;      // lift: a copy of the key, above the shade
- (void)open;
- (void)close;
@end
void RTSoften(UIView *view, BOOL on);
void RTHaze(UIView *view, BOOL on, NSTimeInterval time);                        // blurs what is around an open folder
NSArray<RTAction *> *RTIconActions(NSString *bid, UIView *host, CGRect at);      // what Apple's menu would show, without the lines about Apple's own home screen
void (^RTIconSwipeUp(NSString *bid, UIView *host, CGRect at))(void);             // what a tweak does when Apple's icon is swiped up, or nil

typedef BOOL (^RTHolding)(RTApp *app, RTSection *section, UIView *lift, CGRect key, UIView *from);       // NO: there is no menu
typedef BOOL (^RTFlicking)(RTApp *app, CGRect key, UIView *from);                // NO: nothing listens, so the shelf or ring just moves

@interface RTGlide : NSObject                  // one direction of movement: a spring that comes to rest on a whole place
@property(nonatomic) CGFloat at, v, to;
@property(nonatomic) BOOL held;
@property(nonatomic) NSInteger notch;
- (BOOL)move:(CGFloat)dt;
- (void)let:(CGFloat)step;
- (void)rest:(CGFloat)step;
- (void)shift:(CGFloat)d;
@end

@interface RTPlace : NSObject                  // an app, a folder, or with neither the Add button
@property(nonatomic, strong) RTApp *app;
@property(nonatomic, strong) RTSection *folder, *section;
@property(nonatomic) BOOL gap;                 // where a dragged app would land
@property(nonatomic) BOOL blank;               // an empty pad or flap at the end of its section
@property(nonatomic, copy) NSString *title;    // the name of its section, on the track
@property(nonatomic, copy) NSString *head;     // a word above it, on the shelf that fills itself
@property(nonatomic) BOOL fresh, apart;        // new and not opened yet; a line sets it apart from the one before
@property(nonatomic, readonly) NSString *ident;   // the app or the folder
@end

@protocol RTStack <NSObject>                   // what the home screen asks of the shelves, and of the four styles in RTBoards.m
@property(nonatomic, copy) RTHolding menu;
@property(nonatomic, copy) RTFlicking flick;
@property(nonatomic, copy) void (^unhold)(void), (^open)(RTApp *app), (^add)(void), (^remove)(RTApp *app, RTSection *section), (^hold)(void), (^hint)(NSString *text), (^rename)(RTSection *folder);
@property(nonatomic) BOOL editing;
@property(nonatomic, readonly) BOOL folderOpen, dragging;
- (void)reload;
- (void)move:(NSInteger)places shelf:(NSInteger)index;
- (void)climb:(NSInteger)rows;
- (void)first;
- (void)openFolder;
- (void)closeFolder:(BOOL)animated;
- (BOOL)liftAt:(CGPoint)point;
- (void)dragTo:(CGPoint)point;
- (void)drop:(BOOL)keep;
- (CGPoint)middleOf:(NSString *)ident;
@property(nonatomic, copy) void (^folded)(BOOL open, BOOL animated);
@property(nonatomic, readonly) CGRect folderFrame;             // the open folder, in the view's own points
@optional
@property(nonatomic, copy) void (^tone)(UIColor *ground);      // the flaps: the color behind them, also halfway from one to the next
- (void)beat;                                  // the pads: brightness and volume may have changed
@end
UIView<RTStack> *RTMakeBoard(NSString *style, CGRect frame);   // track, lines, pads or flaps

@interface RTShelves : UIView <RTStack>
@property(nonatomic, copy) RTHolding menu;
@property(nonatomic, copy) RTFlicking flick;
@property(nonatomic, copy) void (^unhold)(void);                                 // the finger moved on, so the menu goes
@property(nonatomic) BOOL editing;
@property(nonatomic, readonly) BOOL folderOpen;
@property(nonatomic, copy) void (^open)(RTApp *app), (^add)(void), (^remove)(RTApp *app, RTSection *section), (^hold)(void);
- (void)reload;
- (void)move:(NSInteger)places shelf:(NSInteger)index;      // -1: the shelf that stays at the bottom
- (void)climb:(NSInteger)rows;
- (void)first;                                 // back to how the shelves are set up
- (void)openFolder;                            // the first one on screen
- (void)closeFolder:(BOOL)animated;
// Dragging, in the view's own points. The finger uses these, and so does the simulator test.
- (BOOL)liftAt:(CGPoint)point;                 // an app, or a shelf by its name
- (void)dragTo:(CGPoint)point;
- (void)drop:(BOOL)keep;                       // NO: everything goes back
- (CGPoint)middleOf:(NSString *)ident;         // where an app or folder is on screen
@property(nonatomic, copy) void (^folded)(BOOL open, BOOL animated);              // a folder opens, or starts to close
@property(nonatomic, readonly) CGRect folderFrame;
@property(nonatomic) BOOL eager;               // for the test: nothing waits for the finger to rest
@property(nonatomic, copy) void (^hint)(NSString *text), (^rename)(RTSection *folder);
@property(nonatomic, readonly) BOOL dragging;
@end

@interface RTFresh : UIView                    // the shelf with new apps on top of All apps
@property(nonatomic, copy) void (^picked)(RTApp *app);
- (void)show:(NSArray<RTApp *> *)apps;
- (RTApp *)appAt:(UIGestureRecognizer *)gesture;
- (CGRect)keyAt:(UIGestureRecognizer *)gesture;     // where its key is, in this view
@end

@protocol RTTop <NSObject>                     // the clock, the lines and the counters above the apps
@property(nonatomic, readonly) BOOL showsTools;
@property(nonatomic, copy) void (^tapped)(void), (^held)(void), (^line)(void), (^tool)(NSString *key);
@property(nonatomic) BOOL showsSpeed;
@property(nonatomic, copy) NSString *network;
- (void)beat;
- (void)stats:(RTStats)stats;
- (void)setKeys:(NSArray<NSString *> *)keys;
- (void)setLines:(NSArray<NSArray<NSString *> *> *)lines count:(NSUInteger)count hidden:(BOOL)hidden;
- (void)setTools:(NSArray<NSArray *> *)tools;
- (void)flash:(NSString *)text;
@optional
- (CGRect)fit:(CGFloat)room;                   // lays itself out from the status bar down to the keys, and says where the apps go
- (void)tone:(UIColor *)ground;
@end
UIView<RTTop> *RTMakeHead(NSString *style);    // the same four

@interface RTSplit : UIView                    // two cards behind each other, each cut in the middle
- (instancetype)initWithFrame:(CGRect)f corner:(CGFloat)corner back:(UIColor *)back make:(UIView *(^)(CGRect bounds))make;
- (NSArray *)card:(NSInteger)k;                // its two copies, one for each half
- (void)pose:(CGFloat)p from:(NSInteger)k;     // 0: card k, 1: the other one
@property(nonatomic) NSInteger shows0, shows1; // which page each card has
@end
UIColor *RTFlapBack(void);

@interface RTSpeed : UIView                    // download and upload, and between them the network they run over
@property(nonatomic, copy) NSString *name;
- (void)down:(double)down up:(double)up;
+ (NSString *)text:(double)v;
@end

@interface RTReels : UIView <RTTop>            // the top of the shelves
@property(nonatomic, readonly) BOOL showsTools;
@property(nonatomic, copy) void (^tapped)(void), (^held)(void), (^line)(void), (^tool)(NSString *key);
- (void)beat;
- (void)stats:(RTStats)stats;
- (void)setKeys:(NSArray<NSString *> *)keys;   // indicators
- (void)setLines:(NSArray<NSArray<NSString *> *> *)lines count:(NSUInteger)count hidden:(BOOL)hidden;      // [title, text]
- (void)setTools:(NSArray<NSArray *> *)tools;  // [key, title, on]; nil: the clock
@property(nonatomic) BOOL showsSpeed;          // the strip under the counters
@property(nonatomic, copy) NSString *network;  // its name, between the two speeds
- (void)flash:(NSString *)text;
@end

typedef struct { NSInteger one, two, data; BOOL airplane; } RTAir;      // bars of the two SIMs, -1 for none, and which one carries data
NSString *RTNetworkName(void);                 // the connected Wi-Fi, or who carries mobile data
RTAir RTReadAir(void);                         // from Apple's status bar, which goes on measuring while it is hidden
#define RTStageTag 7474                       // the view that is as large as the wallpaper
@interface RTPane : UIView                     // a piece of glass; it shows its part of the wallpaper, blurred
@property(nonatomic, copy) NSArray<UIColor *> *tint;      // stained glass; nil: smoke
@property(nonatomic) BOOL solid;               // an open folder: hardly anything shines through
- (instancetype)initWithRadius:(CGFloat)r small:(BOOL)small tint:(NSArray<UIColor *> *)tint;
- (void)place;                                 // after it moved
@end
void RTGlassTake(UIImage *wallpaper);
void RTGlassMoved(void);
UIImage *RTPlank(void);
void RTLift(UILabel *label);
NSArray<UIColor *> *RTSampleWall(void);
void RTReadWall(NSTimeInterval rest);          // for glass, like the one below
void RTReadPaper(NSTimeInterval rest, void (^changed)(void));      // looks at the wallpaper (RTPaper.m), unless it did in the last few seconds
void RTIslandSeen(UIView *container);
BOOL RTIslandFrame(CGRect *core, CGRect *all); // what the Dynamic Island covers right now, in the window; NO if it is at rest

@interface RTStatus : UIView                   // battery around the island, both SIMs, Wi-Fi along the top
@property(nonatomic, readonly) BOOL crowded;   // the island has grown and the texts had to go
- (instancetype)initWithFrame:(CGRect)frame island:(CGRect)island;     // empty: a phone without one
- (void)fit:(CGRect)core from:(CGFloat)left to:(CGFloat)right animated:(BOOL)animated;
- (void)rest;                                  // the island is back to its own size
- (void)battery:(double)level plugged:(BOOL)plugged charging:(BOOL)charging watts:(double)watts;      // plugged without charging: full, or paused
- (void)still;                                 // nothing moves while the home screen is out of sight
- (void)air:(RTAir)air wifi:(double)wifi mobile:(NSString *)mobile day:(NSInteger)day;      // mobile: 5G, 4G..., or nil when there is no internet
@end

@interface RTDial : UIView
@property(nonatomic, copy) RTHolding menu;
@property(nonatomic, copy) RTFlicking flick;
@property(nonatomic, copy) void (^unhold)(void);
@property(nonatomic) BOOL left, letters, editing;
@property(nonatomic) CGPoint hub;              // centre, in the superview
@property(nonatomic, readonly) BOOL folderOpen;
@property(nonatomic, copy) void (^open)(RTApp *app), (^add)(void), (^remove)(RTApp *app, RTSection *section), (^hold)(void), (^turned)(CGFloat angle), (^scrub)(CGFloat position), (^folder)(BOOL open), (^folded)(BOOL open, BOOL animated);
- (void)reload;
- (void)spin:(NSInteger)places ring:(NSInteger)ring;
- (void)openFolder;                            // the first one on screen, for the Settings preview and the tests
- (void)closeFolder:(BOOL)animated;
- (CGPoint)point:(CGFloat)theta radius:(CGFloat)radius;   // theta as for the right hand; mirrored for the left
@end

// Apple's own home screen items. They are masked, never removed, so turning Rotor off brings them back at once.
void RTHideStock(UIView *host, UIView *rotor, BOOL active);
void RTHideStatusBar(UIWindow *home, BOOL hide);
void RTBarSeen(UIView *bar);

@interface RTHome : UIViewController
- (void)refresh;                               // settings or data changed
- (void)toast:(NSString *)text;                // with a lock
- (void)toast:(NSString *)text symbol:(NSString *)symbol;
- (void)tick;                                  // time and gauges, only while visible
- (void)goHome;
- (void)shutSafe;                              // the home screen is out of sight
- (void)homeSwipe;                             // on the home screen already: close what is open, or else go back to the first shelf
@property(nonatomic, readonly) BOOL resting;  // plain home screen, nothing open: new colors may come in
- (void)island;                                // the Dynamic Island changed its size
- (void)say:(NSString *)text;
- (void)copyLog;
- (void)scene:(NSString *)name;                // shows one state, for the Settings preview and the tests
@end
