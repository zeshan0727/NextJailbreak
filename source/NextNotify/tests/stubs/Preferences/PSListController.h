// Simulator stand-in for the private Preferences framework.
#import <UIKit/UIKit.h>
#import "PSSpecifier.h"
@interface PSListController : UIViewController {
    NSMutableArray *_specifiers;
}
- (id)specifiers;
- (NSMutableArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)reloadSpecifiers;
@end
