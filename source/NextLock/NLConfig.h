// NextLock settings model. Shared by the SpringBoard tweak and the Settings pages, so the
// preview and the real Lock Screen always read a setting the same way.
#import <UIKit/UIKit.h>

extern NSString *const NLDomain;
extern NSString *const NLReloadName;   // Darwin notification: settings changed
extern NSString *const NLStateName;    // Darwin notification: Lock Screen geometry changed

typedef NS_ENUM(NSInteger, NLElement) {
    NLElementTime, NLElementDate, NLElementIcon, NLElementBattery,
    NLElementPhoto1, NLElementPhoto2, NLElementPhoto3, NLElementPhoto4, NLElementCount
};
typedef NS_ENUM(NSInteger, NLAttach) { NLAttachTime, NLAttachDate, NLAttachNone };
typedef NS_ENUM(NSInteger, NLPlace) { NLPlaceLeft, NLPlaceRight, NLPlaceAbove, NLPlaceBelow };

@interface NLText : NSObject
@property(nonatomic) BOOL enabled, italic, shadow;
@property(nonatomic, copy) NSString *font, *face;   // face: one style of a family, empty = automatic
@property(nonatomic) NSInteger weight, outline;
@property(nonatomic) CGFloat scale, tracking, opacity, rotation, outlineWidth, shadowOpacity, shadowRadius;
@property(nonatomic) CGPoint offset;
@property(nonatomic) CGSize shadowOffset;
@property(nonatomic, strong) UIColor *color, *outlineColor, *shadowColor;  // color nil = same as Apple's
@property(nonatomic) NSInteger look;                                       // 3D style, 0 = classic
@property(nonatomic) CGFloat lookDepth, lookLight, lookShadow;
@property(nonatomic, strong) UIColor *lookColor, *lookColor2;              // nil = as designed
@end

@interface NLPhoto : NSObject
@property(nonatomic) BOOL enabled, shadow;
@property(nonatomic) CGSize size;
@property(nonatomic) CGPoint offset;
@property(nonatomic) NSInteger attach, place, mode;
@property(nonatomic) CGFloat corner, opacity, rotation, border;
@property(nonatomic, strong) UIColor *borderColor;
@end

@interface NLConfig : NSObject
@property(nonatomic) BOOL enabled, keepOnScreen;
@property(nonatomic, strong) NLText *time, *date;
@property(nonatomic, copy) NSString *timeMode, *dateFormat, *customDateFormat;
@property(nonatomic) BOOL showSeconds, leadingZero, showAMPM, stacked;
@property(nonatomic) CGFloat lineSpacing;
@property(nonatomic, strong) UIColor *minuteColor;
@property(nonatomic) NSInteger dateCase;
@property(nonatomic) BOOL iconEnabled;
@property(nonatomic, copy) NSString *iconName;
@property(nonatomic) CGFloat iconSize, iconRotation;
@property(nonatomic, strong) UIColor *iconColor;
@property(nonatomic) CGPoint iconOffset;
@property(nonatomic) NSInteger iconAttach, iconPlace;
@property(nonatomic) BOOL batteryIcon, batteryPercent;
@property(nonatomic) CGFloat batterySize, batteryRotation;
@property(nonatomic) CGPoint batteryOffset;
@property(nonatomic, strong) UIColor *batteryColor;
@property(nonatomic, copy) NSArray<NLPhoto *> *photos;
@property(nonatomic) BOOL hideTime, hideDate, hideCamera, hideFlashlight, hideStatusBar, hideOtherText, hideBars;
+ (instancetype)load;
+ (instancetype)configWithValues:(NSDictionary *)values;
- (BOOL)anythingVisible;
@end

NSDictionary *NLDefaults(void);
NSDictionary *NLReadAll(void);
id NLRead(NSString *key);                       // stored value, or the default
void NLWrite(NSString *key, id value);          // nil removes the key
void NLNotify(NSString *name);
void NLMigrate(void);                           // one time, from NextLock 1.1.x

UIColor *NLColor(NSString *hex);
NSString *NLHex(UIColor *color);

// Files
NSString *NLStoreFolder(void);
NSString *NLPhotoPath(NSInteger frame);         // 1...4
NSString *NLFontFolder(void);
NSString *NLStatePath(void);
BOOL NLStoreData(NSData *data, NSString *path);
void NLDrainInbox(void);                        // SpringBoard: files Settings could not write itself

// Offsets and sizes of a movable element, for the sliders and the Arrange screen.
NSString *NLOffsetKey(NLElement element, BOOL vertical);
