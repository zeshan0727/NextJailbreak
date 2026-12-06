#import "Video.h"
#import "Frames.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>
static NSError *SFError(NSString *message) {
 return [NSError errorWithDomain:@"com.nextjailbreak.screenshotframe.video" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}
void SFExportVideo(AVAsset *asset, NSDictionary *settings, void (^completion)(NSURL *, NSError *)) {
 @autoreleasepool { @try {
 AVAssetTrack *source=[asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
 if(!source||!CMTIME_IS_NUMERIC(asset.duration)||CMTimeCompare(asset.duration,kCMTimeZero)<=0){completion(nil,SFError(@"Invalid recording"));return;}
 CGAffineTransform orientation=source.preferredTransform;
 CGRect bounds=CGRectStandardize(CGRectApplyAffineTransform((CGRect){CGPointZero,source.naturalSize},orientation));
 if(bounds.size.width<1||bounds.size.height<1){completion(nil,SFError(@"Invalid video dimensions"));return;}
 CGRect destination=CGRectZero;
 UIImage *overlay=SFVideoOverlay(bounds.size,settings,&destination);
 if(!overlay.CGImage||CGRectIsEmpty(destination)){completion(nil,SFError(@"Frame generation failed"));return;}
 CGSize canvas=overlay.size;
 AVMutableComposition *composition=[AVMutableComposition composition];
 AVMutableCompositionTrack *video=[composition addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
 CMTimeRange range=source.timeRange;
 NSError *error=nil;
 if(![video insertTimeRange:range ofTrack:source atTime:kCMTimeZero error:&error]){completion(nil,error?:SFError(@"Video track copy failed"));return;}
 for(AVAssetTrack *audio in [asset tracksWithMediaType:AVMediaTypeAudio]){
 CMTimeRange common=CMTimeRangeGetIntersection(audio.timeRange,range);
 if(!CMTIMERANGE_IS_VALID(common)||CMTimeCompare(common.duration,kCMTimeZero)<=0)continue;
 AVMutableCompositionTrack *track=[composition addMutableTrackWithMediaType:AVMediaTypeAudio preferredTrackID:kCMPersistentTrackID_Invalid];
 if(![track insertTimeRange:common ofTrack:audio atTime:CMTimeSubtract(common.start,range.start) error:&error]){completion(nil,error?:SFError(@"Audio track copy failed"));return;}
 }
 CGFloat scale=MIN(destination.size.width/bounds.size.width,destination.size.height/bounds.size.height);
 // Normalize the source orientation before scaling and positioning on the output canvas.
 CGAffineTransform transform=CGAffineTransformConcat(orientation,CGAffineTransformMakeTranslation(-bounds.origin.x,-bounds.origin.y));
 transform=CGAffineTransformConcat(transform,CGAffineTransformMakeScale(scale,scale));
 transform=CGAffineTransformConcat(transform,CGAffineTransformMakeTranslation(destination.origin.x,destination.origin.y));
 AVMutableVideoCompositionLayerInstruction *layerInstruction=[AVMutableVideoCompositionLayerInstruction videoCompositionLayerInstructionWithAssetTrack:video];
 [layerInstruction setTransform:transform atTime:kCMTimeZero];
 AVMutableVideoCompositionInstruction *instruction=[AVMutableVideoCompositionInstruction videoCompositionInstruction];
 instruction.timeRange=CMTimeRangeMake(kCMTimeZero,composition.duration);
 instruction.layerInstructions=@[layerInstruction]; instruction.backgroundColor=UIColor.blackColor.CGColor;
 AVMutableVideoComposition *vc=[AVMutableVideoComposition videoComposition];
 vc.renderSize=canvas; vc.instructions=@[instruction];
 float nominal=source.nominalFrameRate;
 int fps=isfinite(nominal)&&nominal>0?(int)lrintf(fminf(60,fmaxf(1,nominal))):30;
 vc.frameDuration=CMTimeMake(1,fps);
 CALayer *parent=[CALayer layer];parent.frame=(CGRect){CGPointZero,canvas};parent.backgroundColor=UIColor.blackColor.CGColor;
 CALayer *videoLayer=[CALayer layer];videoLayer.frame=parent.bounds;
 CALayer *frameLayer=[CALayer layer];frameLayer.frame=parent.bounds;frameLayer.contents=(__bridge id)overlay.CGImage;frameLayer.contentsGravity=kCAGravityResize;
 [parent addSublayer:videoLayer];[parent addSublayer:frameLayer];
 vc.animationTool=[AVVideoCompositionCoreAnimationTool videoCompositionCoreAnimationToolWithPostProcessingAsVideoLayer:videoLayer inLayer:parent];
 AVAssetExportSession *exporter=[[AVAssetExportSession alloc] initWithAsset:composition presetName:AVAssetExportPresetHighestQuality];
 if(!exporter||![exporter.supportedFileTypes containsObject:AVFileTypeMPEG4]){completion(nil,SFError(@"MP4 exporter unavailable"));return;}
 NSURL *url=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"ScreenshotFrame-%@.mp4",NSUUID.UUID.UUIDString]]];
 exporter.outputURL=url;exporter.outputFileType=AVFileTypeMPEG4;exporter.videoComposition=vc;exporter.shouldOptimizeForNetworkUse=YES;
 [exporter exportAsynchronouslyWithCompletionHandler:^{
 if(exporter.status==AVAssetExportSessionStatusCompleted && [[NSFileManager defaultManager] fileExistsAtPath:url.path]) completion(url,nil);
 else {[[NSFileManager defaultManager] removeItemAtURL:url error:NULL];completion(nil,exporter.error?:SFError(@"Video export failed"));}
 }];
 } @catch(NSException *e){completion(nil,SFError(e.reason?:@"Video export exception"));}
 }
}
