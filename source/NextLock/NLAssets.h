// Fonts and photos for NextLock.
#import "NLConfig.h"

// Resolves the chosen font. nativeFont is what Apple's clock uses right now ("Original").
UIFont *NLResolveFont(NLText *style, UIFont *nativeFont, CGFloat size, BOOL steadyDigits);
// The styles a family really has: @{name, title}, light to heavy. Empty for Apple's system fonts.
NSArray<NSDictionary *> *NLFaces(NSString *family);
void NLRegisterImportedFonts(void);
NSArray<NSDictionary *> *NLImportedFonts(void);             // @{name, title, path}
NSString *NLImportFont(NSURL *file, NSString **problem);    // returns the font's name

// Decodes off the main thread, once per file and size, and keeps the result.
void NLLoadPhoto(NSInteger frame, CGSize points, void (^done)(UIImage *image, BOOL sticker));
BOOL NLSavePhoto(NSData *original, NSInteger frame);
void NLRemovePhoto(NSInteger frame);
BOOL NLHasPhoto(NSInteger frame);
BOOL NLIsSticker(NSInteger frame);                          // has see-through parts
