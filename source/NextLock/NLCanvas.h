// Draws everything NextLock shows. The Lock Screen, the Settings preview and the Arrange
// screen all use this one view, so what you arrange is what you get.
#import "NLConfig.h"

// Where Apple puts things, in the canvas's own coordinates.
@interface NLAnchors : NSObject <NSCopying>
@property(nonatomic) CGRect time, date, widgets, screen;   // widgets is CGRectNull without a widget row
@property(nonatomic) CGFloat safeTop;
@property(nonatomic, strong) UIFont *timeFont, *dateFont;
@property(nonatomic, strong) UIColor *timeColor, *dateColor;
+ (instancetype)estimateForScreen:(CGSize)size safeTop:(CGFloat)top;
- (NSDictionary *)dictionary;                               // relative to the screen
+ (instancetype)fromDictionary:(NSDictionary *)d screen:(CGSize)size;
@end

@interface NLCanvas : UIView
@property(nonatomic, strong, readonly) NLConfig *config;
@property(nonatomic, strong, readonly) NLAnchors *anchors;
@property(nonatomic) CGFloat timeAlpha, dateAlpha;          // follow Apple's fades
@property(nonatomic, copy) void (^photosLoaded)(void);     // decoded after showConfig returned
@property(nonatomic) BOOL dimmed;                           // screen off or Always-On: no seconds
- (void)showConfig:(NLConfig *)config anchors:(NLAnchors *)anchors;
- (void)showDate:(NSDate *)date;
- (void)showBattery:(CGFloat)level charging:(BOOL)charging;
- (BOOL)needsSeconds;
// Arrange screen
- (CGRect)frameOf:(NLElement)element;                       // CGRectNull when hidden
- (CGPoint)offsetOf:(NLElement)element;                     // after keeping it on the screen
- (void)move:(NLElement)element to:(CGPoint)offset;
- (CGFloat)sizeOf:(NLElement)element;                       // scale, or points for icon, battery and photos
- (void)resize:(NLElement)element to:(CGFloat)size;
- (CGFloat)rotationOf:(NLElement)element;
- (void)rotate:(NLElement)element to:(CGFloat)degrees;
// The part of a setting's range that changes something on screen, so sliders have no dead ends.
- (CGFloat)largestScaleOf:(NLElement)element;               // time and date; 0 when hidden
- (CGRect)offsetRangeOf:(NLElement)element;                 // CGRectNull when hidden
- (NLElement)elementAt:(CGPoint)point;                      // NLElementCount for none
@end
