#import <UIKit/UIKit.h>
#import <notify.h>
#import <unistd.h>
// Relay geometry only: never inspect text, input views, or typed content.
static int QFKToken=-1;
static uint32_t QFKLast=0;
static void QFKPublish(uint32_t height) {
 if(QFKToken<0 || height==QFKLast)return;
 QFKLast=height;
 uint64_t state=((uint64_t)(uint32_t)getpid()<<32)|height;
 if(notify_set_state(QFKToken,state)==NOTIFY_STATUS_OK)notify_post("com.nextsolution.quickfloatfolders.keyboard-geometry");
}
__attribute__((constructor)) static void QFKInit(void) {
 @autoreleasepool {
 NSString *bid=NSBundle.mainBundle.bundleIdentifier;
 if(!bid.length||[bid isEqualToString:@"com.apple.springboard"]||![NSBundle.mainBundle.bundlePath.pathExtension.lowercaseString isEqualToString:@"app"])return;
 if(notify_register_check("com.nextsolution.quickfloatfolders.keyboard-geometry",&QFKToken)!=NOTIFY_STATUS_OK){QFKToken=-1;return;}
 NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
 for(NSString *name in @[UIKeyboardWillShowNotification,UIKeyboardWillChangeFrameNotification,UIKeyboardWillHideNotification]){
 [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){
 if([note.name isEqualToString:UIKeyboardWillHideNotification]){QFKPublish(0);return;}
 if(!note.userInfo[UIKeyboardFrameEndUserInfoKey])return;
 CGRect frame=[note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue]; CGFloat h=UIScreen.mainScreen.bounds.size.height;
 CGFloat overlap=MAX(0,MIN(h,h-CGRectGetMinY(frame))); QFKPublish((uint32_t)ceil(overlap));
 }];
 }
 for(NSString *name in @[UIApplicationWillResignActiveNotification,UIApplicationDidEnterBackgroundNotification]){
 [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){QFKPublish(0);}];
 }
 }
}
