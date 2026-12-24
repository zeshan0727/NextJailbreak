// Test versions only. Once the home screen is in front, the front camera looks for a moment, to learn whether iOS allows that here and how fast a face is read.
// The pictures stay in memory and are gone right after it. Nothing is saved or sent; only times go to Rotor's log.
#import "Rotor.h"
#import <AVFoundation/AVFoundation.h>
#import <Vision/Vision.h>
#import <dlfcn.h>

@interface RTEye : NSObject <AVCaptureVideoDataOutputSampleBufferDelegate>
@end
static RTEye *gEye;

@implementation RTEye { AVCaptureSession *_session; dispatch_queue_t _queue; CFTimeInterval _start, _picture, _face, _read; int _count; id _print; BOOL _over; NSArray *_ears; }
- (void)look {
    _queue = dispatch_queue_create("com.nextsolution.rotor.eye", DISPATCH_QUEUE_SERIAL); _start = CACurrentMediaTime(); RTSetPref(@"looking", @YES);
    dispatch_async(_queue, ^{ @try { [self begin]; } @catch (NSException *e) { [self end:[@"error: " stringByAppendingString:e.reason ?: e.name]]; } });
}
- (void)begin {
    AVAuthorizationStatus may = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo]; if (may != AVAuthorizationStatusAuthorized) { [self end:[NSString stringWithFormat:@"iOS doesn't allow the camera here (%ld)", (long)may]]; return; }      // never asks: SpringBoard has no text for that question
    AVCaptureDevice *front = [AVCaptureDevice defaultDeviceWithDeviceType:AVCaptureDeviceTypeBuiltInWideAngleCamera mediaType:AVMediaTypeVideo position:AVCaptureDevicePositionFront]; NSError *e = nil; AVCaptureDeviceInput *in = front ? [AVCaptureDeviceInput deviceInputWithDevice:front error:&e] : nil;
    if (!in) { [self end:[NSString stringWithFormat:@"no front camera: %@", e.localizedDescription ?: @"not found"]]; return; }
    _session = [AVCaptureSession new]; AVCaptureVideoDataOutput *out = [AVCaptureVideoDataOutput new]; out.videoSettings = @{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange) }; out.alwaysDiscardsLateVideoFrames = YES; [out setSampleBufferDelegate:self queue:_queue];
    [_session beginConfiguration]; if ([_session canSetSessionPreset:AVCaptureSessionPreset640x480]) _session.sessionPreset = AVCaptureSessionPreset640x480; BOOL fits = [_session canAddInput:in] && [_session canAddOutput:out]; if (fits) { [_session addInput:in]; [_session addOutput:out]; } AVCaptureConnection *line = [out connectionWithMediaType:AVMediaTypeVideo]; if (line.isVideoOrientationSupported) line.videoOrientation = AVCaptureVideoOrientationPortrait; [_session commitConfiguration];
    if (!fits) { [self end:@"the camera can't be set up here"]; return; }
    __weak typeof(self) me = self; NSNotificationCenter *center = NSNotificationCenter.defaultCenter; dispatch_queue_t queue = _queue;
    id a = [center addObserverForName:AVCaptureSessionWasInterruptedNotification object:_session queue:nil usingBlock:^(NSNotification *n) { NSString *why = [NSString stringWithFormat:@"iOS interrupted the camera (reason %@)", n.userInfo[AVCaptureSessionInterruptionReasonKey]]; dispatch_async(queue, ^{ [me end:why]; }); }];
    id b = [center addObserverForName:AVCaptureSessionRuntimeErrorNotification object:_session queue:nil usingBlock:^(NSNotification *n) { NSString *why = [NSString stringWithFormat:@"camera error: %@", [n.userInfo[AVCaptureSessionErrorKey] localizedDescription]]; dispatch_async(queue, ^{ [me end:why]; }); }];
    _ears = @[a, b]; dlopen("/System/Library/Frameworks/Vision.framework/Vision", RTLD_LAZY); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), queue, ^{ [me end:@"stopped after 4 s"]; }); [_session startRunning];
}
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)buffer fromConnection:(AVCaptureConnection *)line {
    if (_over) return; if (!_count++) _picture = CACurrentMediaTime() - _start; CVPixelBufferRef picture = CMSampleBufferGetImageBuffer(buffer); if (!picture) return;
    @autoreleasepool { @try {
        VNImageRequestHandler *h = [[NSClassFromString(@"VNImageRequestHandler") alloc] initWithCVPixelBuffer:picture options:@{}]; VNDetectFaceRectanglesRequest *find = [NSClassFromString(@"VNDetectFaceRectanglesRequest") new]; if (!h || !find) { [self end:@"no Vision here"]; return; }
        NSError *e = nil; if (![h performRequests:@[find] error:&e]) { [self end:[NSString stringWithFormat:@"face search failed: %@", e.localizedDescription]]; return; }
        VNFaceObservation *face = nil; for (VNFaceObservation *f in find.results) if (!face || f.boundingBox.size.width > face.boundingBox.size.width) face = f; if (!face) return; if (!_face) _face = CACurrentMediaTime() - _start;
        VNRequest *read = [NSClassFromString(@"VNCreateFaceprintRequest") new]; if (!read) { [self end:@"iOS has no face print here"]; return; } [read setValue:@[face] forKey:@"inputFaceObservations"];
        if (![h performRequests:@[read] error:&e]) { [self end:[NSString stringWithFormat:@"face print failed: %@", e.localizedDescription]]; return; } id print = RTGet(read.results.firstObject, @"faceprint"); if (!print) return;
        if (!_print) { _print = print; _read = CACurrentMediaTime() - _start; return; }      // a second one from the next picture shows whether the same face gives the same print
        SEL s = NSSelectorFromString(@"computeDistance:withDistanceFunction:error:"); NSMutableArray *far = [NSMutableArray new]; if ([_print respondsToSelector:s]) for (NSUInteger way = 0; way < 3; way++) { NSError *__autoreleasing no = nil; id d = nil; @try { d = ((id (*)(id, SEL, id, NSUInteger, NSError *__autoreleasing *))objc_msgSend)(_print, s, print, way, &no); } @catch (NSException *x) { } [far addObject:d ? [NSString stringWithFormat:@"%.3f", [d doubleValue]] : @"-"]; }
        [self end:[NSString stringWithFormat:@"works. same face twice: %@, %lu bytes", [far componentsJoinedByString:@" / "], (unsigned long)[RTGet(print, @"descriptorData") length]]];
    } @catch (NSException *e) { [self end:[@"error: " stringByAppendingString:e.reason ?: e.name]]; } }
}
- (void)end:(NSString *)what {      // on the queue
    if (_over) return; _over = YES; [_session stopRunning]; for (id ear in _ears) [NSNotificationCenter.defaultCenter removeObserver:ear]; _ears = nil; NSString *text = [NSString stringWithFormat:@"camera check: %@. first picture %.2f s, face found %.2f s, face read %.2f s, all %.2f s, %d pictures", what, _picture, _face, _read, CACurrentMediaTime() - _start, _count];
    _print = nil; _session = nil; dispatch_async(dispatch_get_main_queue(), ^{ RTSetPref(@"looking", @NO); RTLog(@"%@", text); gEye = nil; });
}
@end

void RTEyeCheck(void) {
    static int left = 5; static CFTimeInterval last; CFTimeInterval now = CACurrentMediaTime(); if (gEye || !left || (last && now - last < 45)) return;
    if ([RTPref(@"looking") boolValue]) { left = 0; RTSetPref(@"looking", @NO); RTLog(@"camera check: skipped, SpringBoard stopped during the last one"); return; } left--; last = now; gEye = [RTEye new]; [gEye look];
}
