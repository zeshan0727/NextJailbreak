#pragma once
#import <Foundation/Foundation.h>
@interface NLAPIJob : NSObject
-(void)cancel;
// Text-only request (Auto Chat).
-(NSDictionary*)runText:(NSString*)text;
// Generic request: {mode: scan|ask|text, text, prompt, image(base64 JPEG)}.
-(NSDictionary*)runRequest:(NSDictionary*)request;
@end
