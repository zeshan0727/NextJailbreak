// Next Tabs: a slim glossy tab bar for every app that uses iOS's own.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#define NT_DOMAIN "com.nextsolution.nexttabs"
#define NT_STATE  "com.nextsolution.nexttabs.state"
#define NT_CHANGED "com.nextsolution.nexttabs.changed"
#define NT_VERSION @"0.1.1"

typedef struct { BOOL on, haptics; int color; } NTChoice;
extern NTChoice NTSet;

typedef struct { uint32_t c[4]; CGFloat a[4], at[4]; } NTRamp;
typedef struct { CGFloat height; NTRamp fill; CGFloat topLine, lift, rim; uint32_t edge; CGFloat edgeA; uint32_t glow; CGFloat glowA, glowY, glowB; } NTPlate;
UIImage *NTPaint(NTPlate p, CGFloat *pad);      // a capsule that stretches sideways
UIColor *NTHex(uint32_t rgb, CGFloat alpha);

@interface NTBar : UIView
- (instancetype)initWithBar:(UITabBar *)bar;
- (void)sync;
- (void)leave;
@property(nonatomic, readonly) BOOL ready;
@property(nonatomic) CGFloat position;           // 1.5 is half way between the second and the third tab
@end
BOOL NTWants(UITabBar *bar);
