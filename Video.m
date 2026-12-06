#import "Video.h"
#import "Frames.h"
#import <CoreImage/CoreImage.h>
#import <CoreVideo/CoreVideo.h>
#import <math.h>
static NSError *SFError(NSString *message) {
 return [NSError errorWithDomain:@"com.nextjailbreak.screenshotframe.video" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}

@interface SFVideoInstruction : NSObject <AVVideoCompositionInstructionProtocol>
@property(nonatomic,assign) CMTimeRange timeRange;
@property(nonatomic,assign) BOOL enablePostProcessing;
@property(nonatomic,assign) BOOL containsTweening;
@property(nonatomic,copy) NSArray<NSValue *> *requiredSourceTrackIDs;
@property(nonatomic,assign) CMPersistentTrackID passthroughTrackID;
@property(nonatomic,assign) CMPersistentTrackID sourceTrackID;
@property(nonatomic,assign) CGAffineTransform sourceToCanvas;
@property(nonatomic,strong) CIImage *overlay;
@end
@implementation SFVideoInstruction
@end

// No Core Animation layers or transactions are created in the rendering pipeline.
// The compositor runs independently of SpringBoard's main thread.
@interface SFVideoCompositor : NSObject <AVVideoCompositing>
@property(nonatomic,strong) CIContext *ci;
@end
@implementation SFVideoCompositor
- (instancetype)init {
 if((self=[super init])) _ci=[CIContext contextWithOptions:@{kCIContextCacheIntermediates:@NO}];
 return self;
}
- (NSDictionary *)sourcePixelBufferAttributes {
 return @{(id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA),
          (id)kCVPixelBufferIOSurfacePropertiesKey:@{}};
}
- (NSDictionary *)requiredPixelBufferAttributesForRenderContext {
 return @{(id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA),
          (id)kCVPixelBufferIOSurfacePropertiesKey:@{}};
}
- (void)renderContextChanged:(AVVideoCompositionRenderContext *)newRenderContext {
 (void)newRenderContext;
}
- (void)startVideoCompositionRequest:(AVAsynchronousVideoCompositionRequest *)request {
 @autoreleasepool {
 CVPixelBufferRef output=NULL;
 @try {
  id raw=request.videoCompositionInstruction;
  if(![raw isKindOfClass:SFVideoInstruction.class]){
   [request finishWithError:SFError(@"Unexpected video instruction")];return;
  }
  SFVideoInstruction *instruction=raw;
  CVPixelBufferRef input=[request sourceFrameByTrackID:instruction.sourceTrackID];
  if(!input){[request finishWithError:SFError(@"Missing recording frame")];return;}
  output=[request.renderContext newPixelBuffer];
  if(!output){[request finishWithError:SFError(@"Unable to allocate output buffer")];return;}
  CGRect canvas=CGRectMake(0,0,CVPixelBufferGetWidth(output),CVPixelBufferGetHeight(output));
  CIImage *image=[CIImage imageWithCVPixelBuffer:input];
  // Video-track affine transforms use top-left coordinates; Core Image uses bottom-left.
  CGAffineTransform flipIn=CGAffineTransformMake(1,0,0,-1,0,CVPixelBufferGetHeight(input));
  CGAffineTransform flipOut=CGAffineTransformMake(1,0,0,-1,0,canvas.size.height);
  CGAffineTransform matrix=CGAffineTransformConcat(CGAffineTransformConcat(flipIn,instruction.sourceToCanvas),flipOut);
  image=[image imageByApplyingTransform:matrix];
  CIImage *background=[[CIImage imageWithColor:[CIColor colorWithRed:0 green:0 blue:0 alpha:1]] imageByCroppingToRect:canvas];
  CIImage *combined=[image imageByCompositingOverImage:background];
  combined=[[instruction.overlay imageByCompositingOverImage:combined] imageByCroppingToRect:canvas];
  CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
  @try { [self.ci render:combined toCVPixelBuffer:output bounds:canvas colorSpace:cs]; }
  @finally { if(cs)CGColorSpaceRelease(cs); }
  [request finishWithComposedVideoFrame:output];
 } @catch(NSException *e) {
  [request finishWithError:SFError(e.reason?:@"Video compositing failed")];
 } @finally {
  if(output)CVPixelBufferRelease(output);
 }
 }
}
@end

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
 SFVideoInstruction *instruction=[SFVideoInstruction new];
 instruction.timeRange=CMTimeRangeMake(kCMTimeZero,composition.duration);
 instruction.enablePostProcessing=NO;
 instruction.containsTweening=NO;
 instruction.sourceTrackID=video.trackID;
 instruction.requiredSourceTrackIDs=@[@(video.trackID)];
 instruction.passthroughTrackID=kCMPersistentTrackID_Invalid;
 instruction.sourceToCanvas=transform;
 instruction.overlay=[CIImage imageWithCGImage:overlay.CGImage];
 AVMutableVideoComposition *vc=[AVMutableVideoComposition videoComposition];
 vc.customVideoCompositorClass=SFVideoCompositor.class;
 vc.renderSize=canvas; vc.instructions=@[instruction];
 float nominal=source.nominalFrameRate;
 int fps=isfinite(nominal)&&nominal>0?(int)lrintf(fminf(60,fmaxf(1,nominal))):30;
 vc.frameDuration=CMTimeMake(1,fps);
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
