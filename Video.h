#import <AVFoundation/AVFoundation.h>
FOUNDATION_EXPORT void SFExportVideo(AVAsset *asset, NSDictionary *settings, void (^completion)(NSURL *url, NSError *error));
