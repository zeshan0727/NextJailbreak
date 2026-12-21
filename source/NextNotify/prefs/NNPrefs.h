// Next Notify settings - shared helpers and controls.
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>

// Preferences. Both engines keep their original domain and keys, so settings
// saved by Notify Island and Notify Glow carry over unchanged.
NSNumber *NNGet(NSString *key, NSNumber *fallback);
void NNSet(NSString *key, NSNumber *value);
void NNPost(NSString *darwinName);
NSBundle *NNBundle(void);

// Building blocks.
UILabel *NNLabel(NSString *text, CGFloat size, UIFontWeight weight);
UILabel *NNCaption(NSString *text);
UIStackView *NNRow(NSArray<UIView *> *views);
UIStackView *NNColumns(NSArray<UIView *> *views);
UIView *NNInset(UIView *view, UIEdgeInsets insets);
// Rounded card whose rows are separated by hairlines.
UIView *NNGroup(NSArray<UIView *> *rows);
UIButton *NNPrimaryButton(NSString *title, void (^action)(void));
UIButton *NNSecondaryButton(NSString *title, void (^action)(void));

typedef NS_ENUM(NSInteger, NNSliderFormat) {
    NNSliderInteger, // stored and shown as a whole number
    NNSliderPercent, // stored as 0-1, shown as %
    NNSliderDecimal, // stored and shown with two decimals
};

@interface NNSliderRow : UIView
- (instancetype)initWithTitle:(NSString *)title key:(NSString *)key fallback:(NSNumber *)fallback
                          min:(float)min max:(float)max format:(NNSliderFormat)format suffix:(NSString *)suffix;
@property(nonatomic, copy) void (^changed)(void);
- (void)refresh;
@end

@interface NNSwitchRow : UIView
- (instancetype)initWithTitle:(NSString *)title key:(NSString *)key fallback:(BOOL)fallback;
@property(nonatomic, copy) void (^changed)(void);
- (void)refresh;
@end

@interface NNLinkRow : UIControl
- (instancetype)initWithTitle:(NSString *)title action:(void (^)(void))action;
@property(nonatomic, copy) NSString *value;
@end

// Tap-to-select button: outlined in blue while selected.
@interface NNChoice : UIButton
+ (instancetype)choice:(NSString *)title image:(UIImage *)image height:(CGFloat)height action:(void (^)(void))action;
@property(nonatomic) BOOL chosen;
@end

// Scrolling page with a vertical stack.
@interface NNPageView : UIScrollView
@property(nonatomic, readonly) UIStackView *stack;
- (void)addSection:(NSString *)title views:(NSArray<UIView *> *)views;
- (void)refreshRows;
@end

@interface NNPageController : UIViewController
@property(nonatomic, readonly) NNPageView *page;
- (void)build;
- (void)refresh;
@end

@interface NNIslandController : NNPageController
@end
@interface NNGlowController : NNPageController
@end
@interface NNFloatingController : NNPageController
@end

// Plist-driven pages from Notify Glow.
@interface NGController : PSListController
@property(nonatomic, copy) NSString *page;
@end
UIViewController *NNGlowPage(NSString *name);
UIViewController *NNFloatingAppsPicker(void);

// Previews.
UIColor *NNGlowColor(void);
UIImage *NNEffectThumbnail(NSInteger style, UIColor *color);
NSArray<NSString *> *NNEffectNames(void);
// Top of the phone with the real card outline and the selected glow.
@interface NNLivePreview : UIView
- (void)refresh;
@end
// Small full phone for choosing the card's vertical position.
@interface NNPhonePreview : UIView
@property(nonatomic) CGFloat position;
@property(nonatomic) NSInteger mode;
@property(nonatomic) NSInteger shape;
@end
UIColor *NNCardColor(NSInteger mode);
