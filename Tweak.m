#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import "Frames.h"
static NSString *const SFSettings=@"/var/mobile/Library/Preferences/com.nextjailbreak.screenshotframe.plist";
static NSDictionary *Settings(void){return [NSDictionary dictionaryWithContentsOfFile:SFSettings]?:@{};}
@interface SFObserver : NSObject <PHPhotoLibraryChangeObserver>
@property(nonatomic,strong) dispatch_queue_t queue;
@property(nonatomic,strong) NSMutableSet<NSString *> *seen;
@property(nonatomic,strong) NSMutableSet<NSString *> *pending;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *attempts;
@property(nonatomic,strong) NSDate *started;
@end
@implementation SFObserver
- (PHFetchResult<PHAsset *> *)screenshots {
 PHFetchResult<PHAssetCollection *> *albums=[PHAssetCollection fetchAssetCollectionsWithType:PHAssetCollectionTypeSmartAlbum subtype:PHAssetCollectionSubtypeSmartAlbumScreenshots options:nil];
 PHAssetCollection *album=albums.firstObject;
 if(!album) return nil;
 PHFetchOptions *opts=[PHFetchOptions new];
 opts.sortDescriptors=@[[NSSortDescriptor sortDescriptorWithKey:@"creationDate" ascending:NO]];
 opts.fetchLimit=100;
 return [PHAsset fetchAssetsInAssetCollection:album options:opts];
}
- (void)start {
 self.started=[NSDate date];
 self.queue=dispatch_queue_create("com.nextjailbreak.screenshotframe.render",DISPATCH_QUEUE_SERIAL);
 self.seen=[NSMutableSet set]; self.pending=[NSMutableSet set]; self.attempts=[NSMutableDictionary dictionary];
 dispatch_async(self.queue, ^{
 @try {
 PHFetchResult *initial=[self screenshots];
 for(PHAsset *asset in initial) if(asset.creationDate && [asset.creationDate compare:self.started]==NSOrderedAscending) [self.seen addObject:asset.localIdentifier];
 [[PHPhotoLibrary sharedPhotoLibrary] registerChangeObserver:self];
 [self scan];
 } @catch(NSException *e){NSLog(@"[ScreenshotFrame] Observer initialization failed: %@",e.name);}
 });
}
- (void)photoLibraryDidChange:(PHChange *)changeInstance {
 (void)changeInstance;
 dispatch_async(self.queue, ^{ [self scan]; });
}
- (void)scan {
 @autoreleasepool { @try {
 NSDictionary *settings=Settings();
 BOOL enabled=!settings[@"enabled"]||[settings[@"enabled"] boolValue];
 for(PHAsset *asset in [self screenshots]){
 NSString *identifier=asset.localIdentifier;
 if(!identifier||!asset.creationDate||[asset.creationDate compare:self.started]==NSOrderedAscending) continue;
 if(!(asset.mediaSubtypes&PHAssetMediaSubtypePhotoScreenshot)||asset.mediaType!=PHAssetMediaTypeImage) continue;
 if([self.seen containsObject:identifier]||[self.pending containsObject:identifier]) continue;
 if(!enabled){[self.seen addObject:identifier];continue;}
 [self.pending addObject:identifier];
 [self process:asset settings:settings];
 }
 } @catch(NSException *e){NSLog(@"[ScreenshotFrame] Scan failed: %@",e.name);} }
}
- (void)retry:(NSString *)identifier {
 [self.pending removeObject:identifier];
 NSUInteger n=[self.attempts[identifier] unsignedIntegerValue]+1;
 self.attempts[identifier]=@(n);
 if(n>=3){[self.seen addObject:identifier];[self.attempts removeObjectForKey:identifier];return;}
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2*NSEC_PER_SEC)),self.queue,^{[self scan];});
}
- (void)process:(PHAsset *)asset settings:(NSDictionary *)settings {
 NSString *identifier=asset.localIdentifier;
 @autoreleasepool { @try {
 PHImageRequestOptions *options=[PHImageRequestOptions new];
 options.synchronous=YES;
 options.networkAccessAllowed=NO;
 options.deliveryMode=PHImageRequestOptionsDeliveryModeHighQualityFormat;
 options.version=PHImageRequestOptionsVersionCurrent;
 __block NSData *raw=nil;
 [[PHImageManager defaultManager] requestImageDataAndOrientationForAsset:asset options:options resultHandler:^(NSData *data, NSString *uti, CGImagePropertyOrientation orientation, NSDictionary *info){
 (void)uti;(void)orientation;
 if(![info[PHImageCancelledKey] boolValue]&&!info[PHImageErrorKey]) raw=data;
 }];
 UIImage *image=raw?[UIImage imageWithData:raw]:nil;
 UIImage *framed=SFRenderFrame(image,settings);
 NSData *png=framed?UIImagePNGRepresentation(framed):nil;
 if(!png){[self retry:identifier];return;}
 // New ordinary image asset, never deletes or edits the user's original screenshot.
 [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
 PHAssetCreationRequest *request=[PHAssetCreationRequest creationRequestForAsset];
 PHAssetResourceCreationOptions *resource=[PHAssetResourceCreationOptions new];
 resource.originalFilename=[NSString stringWithFormat:@"ScreenshotFrame-%@.png",NSUUID.UUID.UUIDString];
 resource.uniformTypeIdentifier=@"public.png";
 [request addResourceWithType:PHAssetResourceTypePhoto data:png options:resource];
 } completionHandler:^(BOOL success,NSError *error){
 dispatch_async(self.queue,^{
 if(success){[self.pending removeObject:identifier];[self.seen addObject:identifier];[self.attempts removeObjectForKey:identifier];}
 else {NSLog(@"[ScreenshotFrame] Photos write failed: %@",error.localizedDescription);[self retry:identifier];}
 });
 }];
 } @catch(NSException *e){NSLog(@"[ScreenshotFrame] Render failed: %@",e.name);[self retry:identifier];} }
}
@end
static SFObserver *observer;
__attribute__((constructor)) static void SFInit(void){
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
 if(![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
 observer=[SFObserver new]; [observer start];
 });
}
