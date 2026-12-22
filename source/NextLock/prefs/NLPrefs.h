#import <UIKit/UIKit.h>
#import "../NLCanvas.h"
#import "../NLAssets.h"
#import "../NLLookArt.h"

#pragma mark - Preferences.framework (private)
@interface PSSpecifier : NSObject
+ (instancetype)preferenceSpecifierNamed:(NSString *)name target:(id)target set:(SEL)set get:(SEL)get detail:(Class)detail cell:(NSInteger)cell edit:(Class)edit;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
+ (instancetype)emptyGroupSpecifier;
@property(nonatomic, retain) NSString *name;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
- (void)setValues:(NSArray *)values titles:(NSArray *)titles;
- (void)setButtonAction:(SEL)action;
@end
@interface PSTableCell : UITableViewCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier specifier:(PSSpecifier *)specifier;
- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier;
@end
@interface PSViewController : UIViewController
- (PSSpecifier *)specifier;
- (void)setSpecifier:(PSSpecifier *)specifier;
@end
@interface PSListController : PSViewController <UITableViewDelegate> {
    NSMutableArray *_specifiers;
}
- (NSArray *)specifiers;
- (void)reloadSpecifiers;
- (UITableView *)table;
@end

enum { NLCellLink = 1, NLCellList = 2, NLCellValue = 4, NLCellSwitch = 6, NLCellStatic = 7, NLCellEdit = 8, NLCellButton = 13 };

#pragma mark - Shared
extern NSString *const NLChanged;                       // values changed; userInfo keys: NSArray
extern NSString *const NLPreviewed;                     // the preview was redrawn
void NLSliderRange(PSSpecifier *spec, double *min, double *max);
void NLSet(NSString *key, id value);                    // save now and tell the Lock Screen
void NLSetSoon(NSString *key, id value);                // while a slider moves
UIColor *NLTint(void);

@interface NLPreview : UIView                            // a window onto the Lock Screen
@property(nonatomic) NLElement focus;
@property(nonatomic, copy) void (^arrange)(void);
@property(nonatomic, readonly) NLCanvas *canvas;
- (void)reload;
@end
@interface NLBackdrop : UIView @end
NLAnchors *NLPreviewAnchors(CGSize screen, CGFloat safeTop);
NSDictionary *NLPreviewValues(void);                    // shows Apple's clock when ours is off

@interface NLSliderCell : PSTableCell @end
@interface NLSwatchCell : PSTableCell @end
@interface NLLinkCell : PSTableCell @end

@interface NLPage : PSListController
@property(nonatomic, strong) NLPreview *preview;
@property(nonatomic, readonly) NLElement focus;          // NLElementCount: no preview
- (NSArray *)build;                                      // the page's specifiers
- (NSArray<NSString *> *)resetKeys;
- (UIView *)headerExtra;                                 // above the preview
- (void)rebuild;
- (PSSpecifier *)group:(NSString *)name footer:(NSString *)footer;
- (PSSpecifier *)toggle:(NSString *)name key:(NSString *)key;
- (PSSpecifier *)list:(NSString *)name key:(NSString *)key values:(NSArray *)values titles:(NSArray *)titles;
- (PSSpecifier *)slider:(NSString *)name key:(NSString *)key min:(double)min max:(double)max step:(double)step unit:(NSString *)unit;
- (PSSpecifier *)size:(NSString *)name key:(NSString *)key;                  // up to what fits
- (PSSpecifier *)offset:(NSString *)name element:(NLElement)e vertical:(BOOL)vertical;   // only reachable places
- (PSSpecifier *)tilt:(NSString *)key;
- (PSSpecifier *)color:(NSString *)name key:(NSString *)key automatic:(NSString *)automatic;
- (PSSpecifier *)button:(NSString *)name action:(SEL)action;
- (PSSpecifier *)link:(NSString *)name summary:(NSString *)summary symbol:(NSString *)symbol tint:(UIColor *)tint page:(Class)page;
- (void)alert:(NSString *)title text:(NSString *)text;
- (void)openArrange;
@end

@interface NLRootController : NLPage @end
@interface NLTextPage : NLPage
@property(nonatomic, readonly) NSString *prefix;
@end
@interface NLTimeController : NLTextPage @end
@interface NLDateController : NLTextPage @end
@interface NLPhotosController : NLPage @end
@interface NLIconController : NLPage @end
@interface NLBatteryController : NLPage @end
@interface NLHideController : NLPage @end
@interface NLFontController : PSViewController @end
@interface NLLookController : PSViewController @end   // the 3D styles, as tiles
@interface NLArrangeController : UIViewController
@property(nonatomic) NLElement selected;
@end
