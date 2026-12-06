#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import <objc/message.h>
#import "Frames.h"
#import "Video.h"
// Screen Recordings is subtype 220 on newer public SDKs. iOS 16 may not expose it through PhotoKit.
static const PHAssetCollectionSubtype SFScreenRecordingsAlbum = (PHAssetCollectionSubtype)220;
static NSString *const SFSettings=@"/var/mobile/Library/Preferences/com.nextjailbreak.screenshotframe.plist";
static NSDictionary *Settings(void){return [NSDictionary dictionaryWithContentsOfFile:SFSettings]?:@{};}
static NSString *const SFStatusPath=@"/var/mobile/Library/Preferences/com.nextjailbreak.screenshotframe.status.plist";
static void SFStatus(NSString *message) {
 @try { [@{@"message":message?:@"Unknown", @"date":[NSDate date]} writeToFile:SFStatusPath atomically:YES]; } @catch(NSException *e){ (void)e; }
}
static BOOL SFRecording(PHAsset *asset) {
 if(asset.mediaType!=PHAssetMediaTypeVideo)return NO;
 if(asset.mediaSubtypes & (PHAssetMediaSubtype)(1UL<<19))return YES;
 SEL selector=NSSelectorFromString(@"isScreenRecording");
 if([asset respondsToSelector:selector]){
 @try { if(((BOOL(*)(id,SEL))objc_msgSend)(asset,selector))return YES; } @catch(NSException *e){ (void)e; }
 }
 for(PHAssetResource *r in [PHAssetResource assetResourcesForAsset:asset]){
 NSString *n=r.originalFilename.lowercaseString;
 if([n hasPrefix:@"rpreplay_final"] || [n hasPrefix:@"rpreplay_"])return YES;
 }
 return NO;
}
static BOOL Enabled(NSDictionary *d, NSString *key){return !d[key]||[d[key] boolValue];}
@interface SFObserver : NSObject <PHPhotoLibraryChangeObserver>
@property(nonatomic,strong) dispatch_queue_t queue;
@property(nonatomic,strong) NSMutableSet<NSString *> *seen;
@property(nonatomic,strong) NSMutableSet<NSString *> *pending;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *attempts;
@property(nonatomic,strong) NSDate *started;
@property(nonatomic,assign) BOOL exportingVideo;
@end
@implementation SFObserver
- (PHFetchResult<PHAsset *> *)assetsInAlbum:(PHAssetCollectionSubtype)subtype {
 PHAssetCollection *album=[PHAssetCollection fetchAssetCollectionsWithType:PHAssetCollectionTypeSmartAlbum subtype:subtype options:nil].firstObject;
 if(!album)return nil;
 PHFetchOptions *opts=[PHFetchOptions new];opts.sortDescriptors=@[[NSSortDescriptor sortDescriptorWithKey:@"creationDate" ascending:NO]];opts.fetchLimit=100;
 return [PHAsset fetchAssetsInAssetCollection:album options:opts];
}
- (void)start {
 self.started=[NSDate date]; self.queue=dispatch_queue_create("com.nextjailbreak.screenshotframe.render",DISPATCH_QUEUE_SERIAL);
 self.seen=[NSMutableSet set]; self.pending=[NSMutableSet set]; self.attempts=[NSMutableDictionary dictionary];
 dispatch_async(self.queue,^{@try{[[PHPhotoLibrary sharedPhotoLibrary] registerChangeObserver:self];[self scan];}@catch(NSException *e){NSLog(@"[ScreenshotFrame] Observer failed: %@",e.name);}});
}
- (void)photoLibraryDidChange:(PHChange *)changeInstance { (void)changeInstance;dispatch_async(self.queue,^{[self scan];}); dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),self.queue,^{if(!self.exportingVideo)[self scan];}); }
- (void)scanAssets:(PHFetchResult<PHAsset *> *)assets video:(BOOL)video strict:(BOOL)strict settings:(NSDictionary *)settings {
 for(PHAsset *asset in assets){
 NSString *identifier=asset.localIdentifier;
 if(!identifier||!asset.creationDate||[asset.creationDate compare:self.started]==NSOrderedAscending)continue;
 if(video ? (asset.mediaType!=PHAssetMediaTypeVideo||(strict&&!SFRecording(asset))) : (asset.mediaType!=PHAssetMediaTypeImage||!(asset.mediaSubtypes&PHAssetMediaSubtypePhotoScreenshot)))continue;
 if([self.seen containsObject:identifier]||[self.pending containsObject:identifier])continue;
 BOOL generated=NO;
 for(PHAssetResource *r in [PHAssetResource assetResourcesForAsset:asset]) if([r.originalFilename hasPrefix:@"ScreenshotFrame-"]){generated=YES;break;}
 if(generated||!Enabled(settings,@"enabled")||!Enabled(settings,video?@"recordings":@"screenshots")){[self.seen addObject:identifier];continue;}
 if(video&&self.exportingVideo)continue;
 [self.pending addObject:identifier];
 if(video){self.exportingVideo=YES;SFStatus(@"Screen recording detected — preparing export");[self processVideo:asset settings:settings];}
 else [self processPhoto:asset settings:settings];
 }
}
- (void)scan {
 @autoreleasepool{@try{NSDictionary *d=Settings();[self scanAssets:[self assetsInAlbum:PHAssetCollectionSubtypeSmartAlbumScreenshots] video:NO strict:NO settings:d];
 if(Enabled(d,@"enabled")&&Enabled(d,@"recordings")&&!self.exportingVideo){
 @try { [self scanAssets:[self assetsInAlbum:SFScreenRecordingsAlbum] video:YES strict:NO settings:d]; } @catch(NSException *e){(void)e;}
 if(!self.exportingVideo){
 PHFetchOptions *options=[PHFetchOptions new]; options.sortDescriptors=@[[NSSortDescriptor sortDescriptorWithKey:@"creationDate" ascending:NO]];
 options.predicate=[NSPredicate predicateWithFormat:@"creationDate >= %@",self.started];options.fetchLimit=100;
 [self scanAssets:[PHAsset fetchAssetsWithMediaType:PHAssetMediaTypeVideo options:options] video:YES strict:YES settings:d];
 }
 }}@catch(NSException *e){NSLog(@"[ScreenshotFrame] Scan failed: %@",e.name);}}
}
- (void)retry:(NSString *)identifier video:(BOOL)video {
 [self.pending removeObject:identifier];if(video)self.exportingVideo=NO;
 NSUInteger n=[self.attempts[identifier] unsignedIntegerValue]+1;self.attempts[identifier]=@(n);
 if(n>=3){[self.seen addObject:identifier];[self.attempts removeObjectForKey:identifier];if(video)SFStatus(@"Video export failed — original retained");}
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2*NSEC_PER_SEC)),self.queue,^{[self scan];});
}
- (void)finish:(PHAsset *)asset settings:(NSDictionary *)settings video:(BOOL)video {
 NSString *identifier=asset.localIdentifier;[self.pending removeObject:identifier];[self.seen addObject:identifier];[self.attempts removeObjectForKey:identifier];if(video){self.exportingVideo=NO;SFStatus(@"Framed recording saved to Photos");}
 // Never remove an original unless the new image/movie was successfully committed to Photos.
 // Also recheck the live policy in case the user changed it during a long export.
 if([settings[@"outputMode"] isEqual:@"framedOnly"] && [Settings()[@"outputMode"] isEqual:@"framedOnly"] && Enabled(Settings(),@"enabled") && [asset canPerformEditOperation:PHAssetEditOperationDelete]){
 [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{[PHAssetChangeRequest deleteAssets:@[asset]];} completionHandler:^(BOOL success,NSError *error){if(!success)NSLog(@"[ScreenshotFrame] Original retained: %@",error.localizedDescription);}];
 }
 [self scan];
}
- (void)save:(PHAsset *)asset settings:(NSDictionary *)settings png:(NSData *)png movie:(NSURL *)movie {
 BOOL video=movie!=nil;NSString *identifier=asset.localIdentifier;
 [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
 PHAssetCreationRequest *request=[PHAssetCreationRequest creationRequestForAsset];PHAssetResourceCreationOptions *resource=[PHAssetResourceCreationOptions new];
 resource.originalFilename=[NSString stringWithFormat:@"ScreenshotFrame-%@.%@",NSUUID.UUID.UUIDString,video?@"mp4":@"png"];
 resource.uniformTypeIdentifier=video?@"public.mpeg-4":@"public.png";
 if(video)[request addResourceWithType:PHAssetResourceTypeVideo fileURL:movie options:resource];
 else [request addResourceWithType:PHAssetResourceTypePhoto data:png options:resource];
 } completionHandler:^(BOOL success,NSError *error){
 dispatch_async(self.queue,^{
 if(movie)[[NSFileManager defaultManager] removeItemAtURL:movie error:NULL];
 if(success)[self finish:asset settings:settings video:video];
 else {NSLog(@"[ScreenshotFrame] Photos write failed: %@",error.localizedDescription);[self retry:identifier video:video];}
 });
 }];
}
- (void)processPhoto:(PHAsset *)asset settings:(NSDictionary *)settings {
 @autoreleasepool{@try{
 PHImageRequestOptions *options=[PHImageRequestOptions new];options.synchronous=YES;options.networkAccessAllowed=NO;options.deliveryMode=PHImageRequestOptionsDeliveryModeHighQualityFormat;options.version=PHImageRequestOptionsVersionCurrent;
 __block NSData *raw=nil;
 [[PHImageManager defaultManager] requestImageDataAndOrientationForAsset:asset options:options resultHandler:^(NSData *data,NSString *uti,CGImagePropertyOrientation orientation,NSDictionary *info){(void)uti;(void)orientation;if(![info[PHImageCancelledKey] boolValue]&&!info[PHImageErrorKey])raw=data;}];
 UIImage *image=raw?[UIImage imageWithData:raw]:nil;UIImage *framed=SFRenderFrame(image,settings);NSData *png=framed?UIImagePNGRepresentation(framed):nil;
 if(!png){[self retry:asset.localIdentifier video:NO];return;}[self save:asset settings:settings png:png movie:nil];
 }@catch(NSException *e){NSLog(@"[ScreenshotFrame] Photo failed: %@",e.name);[self retry:asset.localIdentifier video:NO];}}
}
- (void)processVideo:(PHAsset *)asset settings:(NSDictionary *)settings {
 @try{
 PHVideoRequestOptions *options=[PHVideoRequestOptions new];options.networkAccessAllowed=NO;options.deliveryMode=PHVideoRequestOptionsDeliveryModeHighQualityFormat;options.version=PHVideoRequestOptionsVersionCurrent;
 [[PHImageManager defaultManager] requestAVAssetForVideo:asset options:options resultHandler:^(AVAsset *av,AVAudioMix *mix,NSDictionary *info){
 (void)mix;(void)info;dispatch_async(self.queue,^{
 if(!av){SFStatus(@"Unable to access recording — retrying");[self retry:asset.localIdentifier video:YES];return;}
 SFStatus(@"Rendering framed recording…");
 SFExportVideo(av,settings,^(NSURL *url,NSError *error){
 dispatch_async(self.queue,^{if(url)[self save:asset settings:settings png:nil movie:url];else{SFStatus([NSString stringWithFormat:@"Export error: %@",error.localizedDescription?:@"Unknown"]);NSLog(@"[ScreenshotFrame] Video export failed: %@",error.localizedDescription);[self retry:asset.localIdentifier video:YES];}});
 });
 });
 }];
 }@catch(NSException *e){NSLog(@"[ScreenshotFrame] Video request failed: %@",e.name);[self retry:asset.localIdentifier video:YES];}
}
@end
static SFObserver *observer;
__attribute__((constructor)) static void SFInit(void){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if(![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"])return;observer=[SFObserver new];[observer start];});}
