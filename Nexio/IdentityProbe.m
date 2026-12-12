#import "ActionIdentity.h"
#import <stdio.h>
int main(int argc,char **argv){@autoreleasepool{
    if(argc!=2)return 64;
    NSData *data=[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
    NSSet<NSString *> *hashes=nil;
    NSString *identity=NXNormalizedIdentity(data,&hashes);
    if(!identity||!hashes.count)return 65;
    printf("%s\n",identity.UTF8String);
    for(NSString *hash in [[hashes allObjects] sortedArrayUsingSelector:@selector(compare:)])printf("%s\n",hash.UTF8String);
    return 0;
}}
