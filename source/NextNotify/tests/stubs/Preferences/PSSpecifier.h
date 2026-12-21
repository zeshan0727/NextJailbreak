#import <Foundation/Foundation.h>
@interface PSSpecifier : NSObject
+ (instancetype)emptyGroupSpecifier;
- (id)propertyForKey:(NSString *)key;
@end
