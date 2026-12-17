// NexaLens Auto Chat — local-only screen analysis, no image uploads.
// HID primitives adapted from NextAgent 0.7.19 (same repository).
#import <mach/mach_time.h>
#import <unistd.h>
#import <math.h>
#import <stdlib.h>
typedef void *NLHIDEventRef;
typedef void *NLHIDEventSystemClientRef;

typedef NLHIDEventSystemClientRef (*NLHIDClientCreateFn)(CFAllocatorRef);
typedef NLHIDEventSystemClientRef (*NLHIDClientCreateSimpleFn)(CFAllocatorRef);
typedef NLHIDEventSystemClientRef (*NLHIDClientCreateWithTypeFn)(CFAllocatorRef, uint32_t, CFDictionaryRef);
typedef void (*NLHIDClientScheduleFn)(NLHIDEventSystemClientRef, CFRunLoopRef, CFRunLoopMode);
typedef NLHIDEventRef (*NLHIDDigitizerCreateFn)(
    CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t,
    uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t
);
typedef NLHIDEventRef (*NLHIDFingerCreateFn)(
    CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t,
    double, double, double, double, double, Boolean, Boolean, uint32_t
);
typedef NLHIDEventRef (*NLHIDKeyboardCreateFn)(
    CFAllocatorRef, uint64_t, uint32_t, uint32_t, Boolean, uint32_t
);
typedef void (*NLHIDAppendFn)(NLHIDEventRef, NLHIDEventRef, uint32_t);
typedef void (*NLHIDSetIntegerFn)(NLHIDEventRef, uint32_t, int64_t);
typedef void (*NLHIDSetSenderFn)(NLHIDEventRef, uint64_t);
typedef void (*NLHIDDispatchFn)(NLHIDEventSystemClientRef, NLHIDEventRef);

static NLHIDClientCreateFn NLHIDCreateClient = NULL;
static NLHIDClientCreateSimpleFn NLHIDCreateSimpleClient = NULL;
static NLHIDClientCreateWithTypeFn NLHIDCreateClientWithType = NULL;
static NLHIDClientScheduleFn NLHIDScheduleClient = NULL;
static NLHIDDigitizerCreateFn NLHIDCreateDigitizer = NULL;
static NLHIDFingerCreateFn NLHIDCreateFinger = NULL;
static NLHIDKeyboardCreateFn NLHIDCreateKeyboard = NULL;
static NLHIDAppendFn NLHIDAppend = NULL;
static NLHIDSetIntegerFn NLHIDSetInteger = NULL;
static NLHIDSetSenderFn NLHIDSetSender = NULL;
static NLHIDDispatchFn NLHIDDispatch = NULL;
static NLHIDEventSystemClientRef NLHIDTouchClient = NULL;
static NLHIDEventSystemClientRef NLHIDKeyboardClient = NULL;
static BOOL NLHIDLoaded = NO;

static void NLHIDLoad(void) {
    if (NLHIDLoaded) return;
    NLHIDLoaded = YES;

    void *handle = dlopen(
        "/System/Library/Frameworks/IOKit.framework/IOKit",
        RTLD_NOW | RTLD_GLOBAL
    );
    if (!handle) return;

    NLHIDCreateClient = (NLHIDClientCreateFn)dlsym(handle, "IOHIDEventSystemClientCreate");
    NLHIDCreateSimpleClient = (NLHIDClientCreateSimpleFn)dlsym(handle, "IOHIDEventSystemClientCreateSimpleClient");
    NLHIDCreateClientWithType = (NLHIDClientCreateWithTypeFn)dlsym(handle, "IOHIDEventSystemClientCreateWithType");
    NLHIDScheduleClient = (NLHIDClientScheduleFn)dlsym(handle, "IOHIDEventSystemClientScheduleWithRunLoop");
    NLHIDCreateDigitizer = (NLHIDDigitizerCreateFn)dlsym(handle, "IOHIDEventCreateDigitizerEvent");
    NLHIDCreateFinger = (NLHIDFingerCreateFn)dlsym(handle, "IOHIDEventCreateDigitizerFingerEvent");
    NLHIDCreateKeyboard = (NLHIDKeyboardCreateFn)dlsym(handle, "IOHIDEventCreateKeyboardEvent");
    NLHIDAppend = (NLHIDAppendFn)dlsym(handle, "IOHIDEventAppendEvent");
    NLHIDSetInteger = (NLHIDSetIntegerFn)dlsym(handle, "IOHIDEventSetIntegerValue");
    NLHIDSetSender = (NLHIDSetSenderFn)dlsym(handle, "IOHIDEventSetSenderID");
    NLHIDDispatch = (NLHIDDispatchFn)dlsym(handle, "IOHIDEventSystemClientDispatchEvent");

    // Touch path follows established SpringBoard injection implementations.
    if (NLHIDCreateClient) {
        NLHIDTouchClient = NLHIDCreateClient(kCFAllocatorDefault);
    }
    if (!NLHIDTouchClient && NLHIDCreateSimpleClient) {
        NLHIDTouchClient = NLHIDCreateSimpleClient(kCFAllocatorDefault);
    }

    // Prefer the admin event-system client for keyboard delivery, then fall
    // back to the default/simple client on builds where type 2 is unavailable.
    if (NLHIDCreateClientWithType) {
        NLHIDKeyboardClient = NLHIDCreateClientWithType(kCFAllocatorDefault, 2, NULL);
    }
    if (!NLHIDKeyboardClient && NLHIDCreateClient) {
        NLHIDKeyboardClient = NLHIDCreateClient(kCFAllocatorDefault);
    }
    if (!NLHIDKeyboardClient && NLHIDCreateSimpleClient) {
        NLHIDKeyboardClient = NLHIDCreateSimpleClient(kCFAllocatorDefault);
    }

    if (NLHIDScheduleClient) {
        if (NLHIDTouchClient) {
            NLHIDScheduleClient(NLHIDTouchClient, CFRunLoopGetMain(), kCFRunLoopCommonModes);
        }
        if (NLHIDKeyboardClient && NLHIDKeyboardClient != NLHIDTouchClient) {
            NLHIDScheduleClient(NLHIDKeyboardClient, CFRunLoopGetMain(), kCFRunLoopCommonModes);
        }
    }
}

static BOOL NLHIDDispatchPoint(double x, double y, BOOL down) {
    NLHIDLoad();
    if (!NLHIDTouchClient || !NLHIDCreateDigitizer || !NLHIDCreateFinger ||
        !NLHIDAppend || !NLHIDDispatch) return NO;
    if (x < 0.0 || x > 1.0 || y < 0.0 || y > 1.0) return NO;

    // Same digitizer structure used by working SpringBoard HID injectors:
    // hand transducer (3), integrated-display identity, normalized coordinates.
    const uint32_t kRange = 1u;
    const uint32_t kTouch = 2u;
    const uint32_t kPosition = 4u;
    const uint32_t kIdentity = 32u;

    uint32_t parentMask = kRange | kTouch | kIdentity;
    if (!down) parentMask |= kPosition;
    uint32_t childMask = kRange | kTouch;

    uint64_t now = mach_absolute_time();
    NLHIDEventRef parent = NLHIDCreateDigitizer(
        kCFAllocatorDefault,
        now,
        3,
        1u << 22,
        1,
        parentMask,
        0,
        x,
        y,
        0.0,
        down ? 1.0 : 0.0,
        0.0,
        true,
        down,
        0
    );
    NLHIDEventRef child = NLHIDCreateFinger(
        kCFAllocatorDefault,
        now,
        3,
        2,
        childMask,
        x,
        y,
        0.0,
        down ? 1.0 : 0.0,
        0.0,
        true,
        down,
        0
    );

    if (!parent || !child) {
        if (parent) CFRelease((CFTypeRef)parent);
        if (child) CFRelease((CFTypeRef)child);
        return NO;
    }

    if (NLHIDSetInteger) {
        // Built-in + display-integrated digitizer fields.
        NLHIDSetInteger(parent, 4u, 1);
        NLHIDSetInteger(parent, (11u << 16) + 25u, 1);
    }
    if (NLHIDSetSender) {
        NLHIDSetSender(parent, 0x8000000817319375ULL);
    }

    NLHIDAppend(parent, child, 0);
    NLHIDDispatch(NLHIDTouchClient, parent); // private API returns void
    CFRelease((CFTypeRef)child);
    CFRelease((CFTypeRef)parent);
    return YES;
}

static BOOL NLHIDKeyboardEvent(uint32_t usage, BOOL down) {
    NLHIDLoad();
    if (!NLHIDKeyboardClient || !NLHIDCreateKeyboard || !NLHIDDispatch) return NO;

    NLHIDEventRef event = NLHIDCreateKeyboard(
        kCFAllocatorDefault,
        mach_absolute_time(),
        0x07u,
        usage,
        down,
        0
    );
    if (!event) return NO;

    if (NLHIDSetSender) {
        NLHIDSetSender(event, 0x8000000817319375ULL);
    }
    NLHIDDispatch(NLHIDKeyboardClient, event); // private API returns void
    CFRelease((CFTypeRef)event);
    return YES;
}

static BOOL NLHIDUsageForCharacter(unichar c, uint32_t *usage, BOOL *shift) {
    if (!usage || !shift) return NO;
    *shift = NO;

    if (c >= 'a' && c <= 'z') {
        *usage = 0x04u + (uint32_t)(c - 'a');
        return YES;
    }
    if (c >= 'A' && c <= 'Z') {
        *usage = 0x04u + (uint32_t)(c - 'A');
        *shift = YES;
        return YES;
    }
    if (c >= '1' && c <= '9') {
        *usage = 0x1Eu + (uint32_t)(c - '1');
        return YES;
    }
    if (c == '0') {
        *usage = 0x27u;
        return YES;
    }

    switch (c) {
        case ' ': *usage = 0x2Cu; return YES;
        case '\t': *usage = 0x2Bu; return YES;
        case '\n':
        case '\r': *usage = 0x28u; return YES;
        case '-': *usage = 0x2Du; return YES;
        case '=': *usage = 0x2Eu; return YES;
        case '[': *usage = 0x2Fu; return YES;
        case ']': *usage = 0x30u; return YES;
        case '\\': *usage = 0x31u; return YES;
        case ';': *usage = 0x33u; return YES;
        case '\'': *usage = 0x34u; return YES;
        case '`': *usage = 0x35u; return YES;
        case ',': *usage = 0x36u; return YES;
        case '.': *usage = 0x37u; return YES;
        case '/': *usage = 0x38u; return YES;

        case '!': *usage = 0x1Eu; *shift = YES; return YES;
        case '@': *usage = 0x1Fu; *shift = YES; return YES;
        case '#': *usage = 0x20u; *shift = YES; return YES;
        case '$': *usage = 0x21u; *shift = YES; return YES;
        case '%': *usage = 0x22u; *shift = YES; return YES;
        case '^': *usage = 0x23u; *shift = YES; return YES;
        case '&': *usage = 0x24u; *shift = YES; return YES;
        case '*': *usage = 0x25u; *shift = YES; return YES;
        case '(': *usage = 0x26u; *shift = YES; return YES;
        case ')': *usage = 0x27u; *shift = YES; return YES;
        case '_': *usage = 0x2Du; *shift = YES; return YES;
        case '+': *usage = 0x2Eu; *shift = YES; return YES;
        case '{': *usage = 0x2Fu; *shift = YES; return YES;
        case '}': *usage = 0x30u; *shift = YES; return YES;
        case '|': *usage = 0x31u; *shift = YES; return YES;
        case ':': *usage = 0x33u; *shift = YES; return YES;
        case '"': *usage = 0x34u; *shift = YES; return YES;
        case '~': *usage = 0x35u; *shift = YES; return YES;
        case '<': *usage = 0x36u; *shift = YES; return YES;
        case '>': *usage = 0x37u; *shift = YES; return YES;
        case '?': *usage = 0x38u; *shift = YES; return YES;
        default: return NO;
    }
}


static BOOL NLHIDReady(void){
 NLHIDLoad();
 return NLHIDTouchClient && NLHIDKeyboardClient && NLHIDCreateDigitizer &&
 NLHIDCreateFinger && NLHIDAppend && NLHIDCreateKeyboard && NLHIDDispatch;
}
static BOOL NLReplyValid(NSString *s){
 if(!s.length || s.length>60)return NO;
 for(NSUInteger i=0;i<s.length;i++){
  unichar c=[s characterAtIndex:i];uint32_t u=0;BOOL shift=NO;
  if(c<32||c>126||!NLHIDUsageForCharacter(c,&u,&shift))return NO;
 }
 return YES;
}
static BOOL NLHIDChar(unichar c){
 uint32_t u=0;BOOL shift=NO;
 if(!NLHIDUsageForCharacter(c,&u,&shift))return NO;
 if(shift&&!NLHIDKeyboardEvent(0xE1u,YES))return NO;
 BOOL down=NLHIDKeyboardEvent(u,YES);usleep(4500);
 BOOL up=NLHIDKeyboardEvent(u,NO);
 if(shift)NLHIDKeyboardEvent(0xE1u,NO);
 return down&&up;
}
static NSString *NLFrontApp(void){
 @try{
  id sb=UIApplication.sharedApplication;
  SEL front=NSSelectorFromString(@"_accessibilityFrontMostApplication");
  if(![sb respondsToSelector:front])return nil;
  id app=((id(*)(id,SEL))objc_msgSend)(sb,front);
  SEL bid=NSSelectorFromString(@"bundleIdentifier");
  if(![app respondsToSelector:bid])return nil;
  id value=((id(*)(id,SEL))objc_msgSend)(app,bid);
  return [value isKindOfClass:NSString.class]?value:nil;
 }@catch(NSException *e){return nil;}
}
static BOOL NLChatApp(NSString *s){
 return [s isEqualToString:@"net.whatsapp.WhatsApp"]||[s isEqualToString:@"net.whatsapp.WhatsAppSMB"];
}
@interface NLChatLine:NSObject
@property(nonatomic,copy) NSString *text;
@property(nonatomic) CGRect box; // normalized top-left
@property(nonatomic) float confidence;
@end
@implementation NLChatLine
@end
@interface NLChatFrame:NSObject
@property(nonatomic,copy) NSString *header;
@property(nonatomic,strong) NSData *headerInk;
@property(nonatomic) CGFloat headerWidth;
@property(nonatomic,copy) NSString *message;
@property(nonatomic,copy) NSString *stamp;
@property(nonatomic,copy) NSString *fingerprint;
@property(nonatomic,copy) NSString *composer;
@property(nonatomic) NSInteger direction; // -1 unknown, 0 outgoing, 1 incoming
@property(nonatomic) CGPoint send;
@property(nonatomic,strong) NSData *icon;
@end
@implementation NLChatFrame
@end
static NSString *NLTrim(NSString *s){
 return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]?:@"";
}
static NSString *NLNormalized(NSString *s){
 return [[NLTrim(s) componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@" "];
}
static NSArray<NLChatLine*> *NLChatLines(UIImage *image){
 for(NSNumber *revision in @[@(VNRecognizeTextRequestRevision2),@(VNRecognizeTextRequestRevision1)]){
  if(![[VNRecognizeTextRequest supportedRevisions] containsIndex:revision.unsignedIntegerValue])continue;
  @try{
   VNRecognizeTextRequest *r=[VNRecognizeTextRequest new];
   r.revision=revision.unsignedIntegerValue;r.recognitionLevel=VNRequestTextRecognitionLevelFast;
   r.usesCPUOnly=YES;r.usesLanguageCorrection=NO;
   VNImageRequestHandler *h=[[VNImageRequestHandler alloc]initWithCGImage:image.CGImage orientation:NLImageOrientation(image.imageOrientation) options:@{}];
   if(![h performRequests:@[r] error:NULL])continue;
   NSMutableArray *lines=[NSMutableArray new];
   for(VNRecognizedTextObservation *o in r.results){
    VNRecognizedText *candidate=[o topCandidates:1].firstObject;
    if(!candidate.string.length||candidate.confidence<.45)continue;
    CGRect b=o.boundingBox;
    NLChatLine *l=[NLChatLine new];l.text=NLTrim(candidate.string);
    l.box=CGRectMake(b.origin.x,1-CGRectGetMaxY(b),b.size.width,b.size.height);l.confidence=candidate.confidence;
    [lines addObject:l];
   }
   return [lines sortedArrayUsingComparator:^NSComparisonResult(NLChatLine *a,NLChatLine *b){
    CGFloat ay=CGRectGetMidY(a.box),by=CGRectGetMidY(b.box);
    if(fabs(ay-by)<.006)return a.box.origin.x<b.box.origin.x?NSOrderedAscending:(a.box.origin.x>b.box.origin.x?NSOrderedDescending:NSOrderedSame);
    return ay<by?NSOrderedAscending:NSOrderedDescending;
   }];
  }@catch(NSException *e){continue;}
 }
 return nil;
}
// Only a locally recognized light composer with a matching round right-side control is eligible.
// The bitmap is downsampled in memory, never written or sent.
static BOOL NLWhite(const uint8_t *p){return p[0]>220&&p[1]>220&&p[2]>220&&abs((int)p[0]-(int)p[2])<32;}
static BOOL NLControlColor(const uint8_t *p){
 return (p[0]<140&&p[1]<150&&p[2]<150)||(p[1]>p[0]+35&&p[1]>p[2]+10&&p[0]<130);
}
static const uint8_t *NLPixel(const uint8_t *p,size_t w,size_t h,double x,double y){
 size_t xx=(size_t)MAX(0,MIN((double)w-1,round(x*w))), yy=(size_t)MAX(0,MIN((double)h-1,round(y*h)));
 return p+4*(yy*w+xx);
}
static BOOL NLFindComposer(UIImage *image,double spaceY,CGPoint *send,NSData **signature){
 if(image.imageOrientation!=UIImageOrientationUp||!image.CGImage)return NO;
 const size_t w=240,h=(size_t)round((double)CGImageGetHeight(image.CGImage)*w/CGImageGetWidth(image.CGImage));
 if(h<380||h>620)return NO;
 NSMutableData *bits=[NSMutableData dataWithLength:h*w*4];
 CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
 CGContextRef c=CGBitmapContextCreate(bits.mutableBytes,w,h,8,w*4,cs,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
 CGColorSpaceRelease(cs);if(!c)return NO;
 CGContextDrawImage(c,CGRectMake(0,0,w,h),image.CGImage);CGContextRelease(c);
 const uint8_t *p=(const uint8_t*)bits.bytes;double best=-1;CGPoint point=CGPointZero;
 // Keyboard space/return row anchors the search: no fixed absolute y or blind screen tap.
 for(int y=(int)(MAX(.32,spaceY-.36)*h);y<(int)((spaceY-.13)*h);y++){
  double yy=(double)y/h;int white=0;
  for(int i=0;i<28;i++)white+=NLWhite(NLPixel(p,w,h,.18+i*.019,yy));
  if(white<21)continue;
  // White pill should span several rows and have a non-white surrounding edge.
  int above=0,below=0;
  for(int i=0;i<16;i++){
   above+=NLWhite(NLPixel(p,w,h,.23+i*.027,yy-.027));
   below+=NLWhite(NLPixel(p,w,h,.23+i*.027,yy+.027));
  }
  if(above>12||below>12)continue;
  for(double xx=.89;xx<=.965;xx+=.005){
   int count=0,out=0;
   for(int i=0;i<16;i++){
    double a=i*2*M_PI/16;
    count+=NLControlColor(NLPixel(p,w,h,xx+.024*cos(a),yy+.024*w/h*sin(a)));
    out+=NLControlColor(NLPixel(p,w,h,xx+.052*cos(a),yy+.052*w/h*sin(a)));
   }
   if(count<13||out>8)continue;
   double score=count-out*.6+white*.09;
   if(score>best){best=score;point=CGPointMake(xx,yy);}
  }
 }
 if(best<0)return NO;
 NSMutableData *patch=[NSMutableData dataWithLength:21*21];
 uint8_t *out=(uint8_t*)patch.mutableBytes;
 for(int y=0;y<21;y++)for(int x=0;x<21;x++){
  const uint8_t *v=NLPixel(p,w,h,point.x+(x-10)*.0028,point.y+(y-10)*.0028*w/h);
  out[y*21+x]=(uint8_t)((v[0]*30+v[1]*59+v[2]*11)/100);
 }
 *send=point;*signature=patch;return YES;
}
static BOOL NLSendChanged(NSData *before,NSData *after){
 if(before.length!=441||after.length!=441)return NO;
 const uint8_t *a=(const uint8_t*)before.bytes,*b=(const uint8_t*)after.bytes;int changed=0,bright=0;
 for(int y=4;y<17;y++)for(int x=4;x<17;x++){
  int i=y*21+x;changed+=abs((int)a[i]-(int)b[i])>55;bright+=b[i]>180;
 }
 // A changed center glyph is mandatory; the surrounding circle is found separately.
 return changed>=14&&bright>=8;
}
// Identify the primary conversation title, never the live presence/subtitle.
// The normalized name and local glyph fingerprint are held in RAM for this session.
static BOOL NLTransientHeader(NSString *s){
 NSString *t=NLTrim(s).lowercaseString;
 if([t hasPrefix:@"auto"]&&[t containsString:@"stop"])return YES;
 for(NSString *prefix in @[@"online",@"typing",@"recording audio",@"last seen",@"tap here for contact",@"tap for contact",@"tap to view contact",@"view contact",@"business account",@"connecting",@"updating",@"contact info"]){
  if([t isEqualToString:prefix]||[t hasPrefix:[prefix stringByAppendingString:@" "]]||[t hasPrefix:[prefix stringByAppendingString:@"."]]||[t hasPrefix:[prefix stringByAppendingString:@"…"]])return YES;
 }
 return NO;
}
static NSString *NLTitleKey(NSString *s){
 NSString *folded=[NLTrim(s) stringByFoldingWithOptions:NSCaseInsensitiveSearch|NSWidthInsensitiveSearch locale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
 // Ignore whitespace/layout only; preserve names' letters, accents, digits and punctuation.
 return [[folded componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
static NSData *NLTitleInk(UIImage *image,CGRect box){
 if(image.imageOrientation!=UIImageOrientationUp||!image.CGImage)return nil;
 size_t iw=CGImageGetWidth(image.CGImage),ih=CGImageGetHeight(image.CGImage);
 CGRect crop=CGRectIntersection(CGRectMake(0,0,iw,ih),CGRectIntegral(CGRectMake(box.origin.x*iw,box.origin.y*ih,box.size.width*iw,box.size.height*ih)));
 if(CGRectIsEmpty(crop)||crop.size.width<12||crop.size.height<6)return nil;
 CGImageRef part=CGImageCreateWithImageInRect(image.CGImage,crop);if(!part)return nil;
 const size_t w=96,h=20;
 NSMutableData *bytes=[NSMutableData dataWithLength:w*h];
 CGColorSpaceRef gray=CGColorSpaceCreateDeviceGray();
 CGContextRef ctx=CGBitmapContextCreate(bytes.mutableBytes,w,h,8,w,gray,kCGImageAlphaNone);
 CGColorSpaceRelease(gray);
 if(!ctx){CGImageRelease(part);return nil;}
 CGContextSetInterpolationQuality(ctx,kCGInterpolationMedium);
 CGContextDrawImage(ctx,CGRectMake(0,0,w,h),part);
 CGContextRelease(ctx);CGImageRelease(part);
 return bytes;
}
static BOOL NLOneTitleEdit(NSString *a,NSString *b){
 if(a.length<8||b.length<8||labs((long)a.length-(long)b.length)>1)return NO;
 NSUInteger i=0,j=0,edits=0;
 while(i<a.length&&j<b.length){
  if([a characterAtIndex:i]==[b characterAtIndex:j]){i++;j++;continue;}
  if(++edits>1)return NO;
  if(a.length>=b.length)i++;
  if(b.length>=a.length)j++;
 }
 return edits+(a.length-i)+(b.length-j)<=1;
}
static BOOL NLTitleMatches(NSString *anchor,NSData *ink,CGFloat width,NLChatFrame *frame){
 if(!anchor.length||!frame.header.length)return NO;
 NSString *key=NLTitleKey(frame.header);
 if([anchor isEqualToString:key])return YES;
 // Tolerate one OCR character error only for a long name and a closely matching
 // local title image. Do not treat unrelated names or actual chat switches as equal.
 if(!NLOneTitleEdit(anchor,key)||ink.length!=1920||frame.headerInk.length!=1920||width<=0||
    fabs(frame.headerWidth-width)/width>.06)return NO;
 const uint8_t *a=(const uint8_t*)ink.bytes,*b=(const uint8_t*)frame.headerInk.bytes;
 int different=0,foreground=0;
 for(NSUInteger n=0;n<1920;n++){
  BOOL aa=a[n]<150,bb=b[n]<150;
  different+=(aa!=bb);foreground+=(aa||bb);
 }
 return foreground>80&&different<foreground*.12;
}
static NLChatFrame *NLAnalyzeChat(UIImage *image){
 NSArray<NLChatLine*> *lines=NLChatLines(image);
 if(!lines.count)return nil;
 double spaceY=0;BOOL hasReturn=NO;
 NLChatLine *title=nil;double titleScore=-1;
 for(NLChatLine *l in lines){
  double x=CGRectGetMidX(l.box),y=CGRectGetMidY(l.box);
  NSString *t=l.text.lowercaseString;
  if([t isEqualToString:@"space"]&&x>.25&&x<.75&&y>.65)spaceY=y;
  if(([t isEqualToString:@"return"]||[t isEqualToString:@"send"])&&x>.72&&y>.65)hasReturn=YES;
  if(y>.055&&y<.143&&x>.21&&x<.82&&CGRectGetMinX(l.box)>.11&&l.box.size.width>.035&&
     l.box.size.height>.009&&l.confidence>=.5&&!NLTransientHeader(l.text)){
   // Contact title is normally bigger and above the secondary status line.
   double score=l.box.size.height*4-y*.45;
   if(score>titleScore){titleScore=score;title=l;}
  }
 }
 if(!spaceY||!hasReturn)return nil;
 CGPoint send=CGPointZero;NSData *icon=nil;
 if(!NLFindComposer(image,spaceY,&send,&icon))return nil;
 NLChatFrame *frame=[NLChatFrame new];if(title){frame.header=title.text;frame.headerInk=NLTitleInk(image,title.box);frame.headerWidth=title.box.size.width;}frame.send=send;frame.icon=icon;frame.direction=-1;
 NSMutableArray *composer=[NSMutableArray new];
 for(NLChatLine *l in lines){
  double y=CGRectGetMidY(l.box);
  if(fabs(y-send.y)<.024&&CGRectGetMinX(l.box)>.11&&CGRectGetMaxX(l.box)<.84)[composer addObject:l.text];
 }
 frame.composer=[composer componentsJoinedByString:@" "];
 NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:@"(?:^|\\s)([0-2]?[0-9]:[0-5][0-9](?:\\s?[APap][Mm])?)[\\s✓✔]*$" options:0 error:NULL];
 NLChatLine *latest=nil,*prior=nil;NSTextCheckingResult *stampMatch=nil;
 for(NLChatLine *l in lines){
  double y=CGRectGetMidY(l.box);
  if(y<.15||y>send.y-.036)continue;
  NSTextCheckingResult *m=[re firstMatchInString:l.text options:0 range:NSMakeRange(0,l.text.length)];
  if(m&&l.confidence>=.5){prior=latest;latest=l;stampMatch=m;}
 }
 if(!latest)return frame;
 frame.stamp=[latest.text substringWithRange:[stampMatch rangeAtIndex:1]];
 double lastY=CGRectGetMidY(latest.box),priorY=prior?CGRectGetMidY(prior.box):.15;
 double left=1,right=0;
 NSMutableArray *message=[NSMutableArray new];
 for(NLChatLine *l in lines){
  double y=CGRectGetMidY(l.box);
  if(y<=priorY+.005||y<lastY-.12||y>lastY+.006)continue;
  if(l==prior)continue;
  NSString *t=l==latest?NLTrim([l.text substringToIndex:stampMatch.range.location]):l.text;
  if(!t.length)continue;
  if(l.confidence<.5)return frame;
  [message addObject:t];left=MIN(left,CGRectGetMinX(l.box));right=MAX(right,CGRectGetMaxX(l.box));
 }
 if(!message.count)return frame;
 // Require a left-aligned message and non-right-edge timestamp for incoming;
 // an outgoing message must have its timestamp near the right edge.
 double timestampRight=CGRectGetMaxX(latest.box);
 if(left<.20&&right<.84&&timestampRight<.83)frame.direction=1;
 else if(left>.20&&timestampRight>.83)frame.direction=0;
 else return frame;
 frame.message=[message componentsJoinedByString:@" "];
 frame.fingerprint=[NSString stringWithFormat:@"%ld|%@|%@",(long)frame.direction,frame.stamp,frame.message];
 return frame;
}
