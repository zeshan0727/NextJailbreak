// The entry PreferenceLoader opens. The page itself is RTSettings, which draws everything in Rotor's look.
#import "RTSettings.h"

@interface PSListController : UIViewController { NSArray *_specifiers; }
@end
@interface RTPrefsController : PSListController
@end
@implementation RTPrefsController
- (NSArray *)specifiers { if (!_specifiers) _specifiers = @[]; return _specifiers; }
- (void)viewDidLoad {
    [super viewDidLoad]; RTData.shared.sample = YES;         // the preview must not open apps or save anything
    RTSettings *page = [RTSettings new]; [self addChildViewController:page]; page.view.frame = self.view.bounds; page.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; [self.view addSubview:page.view]; [page didMoveToParentViewController:self];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; self.title = @"Rotor"; UIView *page = self.childViewControllers.firstObject.view; [self.view bringSubviewToFront:page]; }
@end
