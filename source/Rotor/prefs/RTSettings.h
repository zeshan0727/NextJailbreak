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
@interface RTAddPage : RTLockedPage          // every app with a switch: is it in this section?
@property(nonatomic, copy) NSString *key;
@end

@interface RTPeoplePage : RTPage              // who can use the phone, their codes and apps
@end
@interface RTPersonPage : RTPage              // one person: name, code, allowed apps
@property(nonatomic, copy) NSString *pid;
@end
@interface RTPersonAppsPage : RTAddPage       // the apps one person may see
@property(nonatomic, copy) NSString *who;
@end
