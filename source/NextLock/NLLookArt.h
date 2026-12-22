// Turns styled text into a finished 3D picture, once per text, and keeps recent ones.
#import "NLConfig.h"
#import "NLLook.h"

NLLookOptions NLLookOptionsFor(NLText *text);

@interface NLLookArt : NSObject
@property(nonatomic, readonly) CGFloat size;            // font size
@property(nonatomic, readonly) CGSize picture;          // points, with room for depth, glow and shadow
+ (instancetype)art:(NSAttributedString *)string box:(CGSize)box size:(CGFloat)size style:(NLText *)style scale:(CGFloat)scale;
- (BOOL)isJustResized:(NLLookArt *)other;               // the same picture at another size
- (UIImage *)cached;
- (UIImage *)draw:(CGFloat)quality;                     // any thread; 1 = full quality, which is kept
- (void)prepare:(void (^)(UIImage *image))done;         // off the main thread; done runs on it
@end
