#pragma once
#import <Foundation/Foundation.h>
@interface NLAPIJob : NSObject
-(void)cancel;
-(NSDictionary*)runText:(NSString*)text;
@end
