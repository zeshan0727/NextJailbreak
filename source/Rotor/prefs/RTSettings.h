#import "../Rotor.h"
@interface RTPage : UITableViewController      // a page in Rotor's own colors, built from a list of groups
- (NSArray<NSDictionary *> *)groups;           // { title, rows, note }
- (void)rebuild;
@end
@interface RTSettings : RTPage
@end
@interface RTColorsPage : RTPage              // the theme the user mixes
@end
@interface RTSectionsPage : RTPage
@end
@interface RTFixedPage : RTPage               // which shelf stays at the bottom
+ (NSString *)nameOf:(NSString *)key;
@end
@interface RTShelfPage : RTPage               // the shelves, their order and the folders on them
@end
@interface RTIndicatorsPage : RTPage          // which four live indicators sit next to the clock
@end
@interface RTAppsPage : RTPage               // the apps in one section
@property(nonatomic, copy) NSString *key;
@end
@interface RTLockedPage : RTPage
@end
@interface RTSafePage : RTPage               // what is behind the clock: shortcuts and apps
@end
@interface RTSafeKeysPage : RTPage           // shortcuts to put there
@end
@interface RTSafeAppsPage : RTLockedPage     // and apps
@end
@interface RTAddPage : RTLockedPage          // every app with a switch: is it in this section?
@property(nonatomic, copy) NSString *key;
@end
