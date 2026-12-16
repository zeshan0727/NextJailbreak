#import "../API.h"
#import <dlfcn.h>
#import <unistd.h>
#import <sys/types.h>
#import <limits.h>
#import <string.h>
#import <errno.h>
#import <stdlib.h>
// Accept only the canonical SpringBoard executable; never trust a process name.
static NSInteger NLParentCheck(void){
 typedef int(*PidPath)(int,void*,uint32_t);
 PidPath fn=(PidPath)dlsym(RTLD_DEFAULT,"proc_pidpath");
 if(!fn){void*h=dlopen("/usr/lib/libproc.dylib",RTLD_LAZY|RTLD_LOCAL);if(h)fn=(PidPath)dlsym(h,"proc_pidpath");}
 if(!fn){void*h=dlopen("/usr/lib/system/libsystem_kernel.dylib",RTLD_LAZY|RTLD_LOCAL);if(h)fn=(PidPath)dlsym(h,"proc_pidpath");}
 if(!fn)return 2;
 pid_t parent=getppid();if(parent<=1)return 3;
 char path[PATH_MAX*4]={0};
 if(fn(parent,path,(uint32_t)sizeof(path))<=0)return 4;
 const char*expected="/System/Library/CoreServices/SpringBoard.app/SpringBoard";
 if(strcmp(path,expected)==0)return 0;
 char resolved[PATH_MAX]={0},canonical[PATH_MAX]={0};
 if(realpath(path,resolved)&&realpath(expected,canonical)&&strcmp(resolved,canonical)==0)return 0;
 return 5;
}
static int NLOutput(NSDictionary*reply){
 NSData*d=[NSJSONSerialization dataWithJSONObject:reply options:0 error:NULL];
 const uint8_t*p=d.bytes;NSUInteger remain=d.length;
 while(remain){ssize_t n=write(STDOUT_FILENO,p,remain);if(n<0&&errno==EINTR)continue;if(n<=0)return 1;p+=n;remain-=(NSUInteger)n;}return 0;
}
int main(int argc,char**argv){@autoreleasepool{
 NSInteger caller=NLParentCheck();if(caller)return NLOutput(NLReply(@"caller",caller));
 NSMutableData*data=[NSMutableData data];uint8_t buf[4096];
 while(1){ssize_t n=read(STDIN_FILENO,buf,sizeof(buf));if(n<0&&errno==EINTR)continue;if(n<0)return NLOutput(NLReply(@"transport",errno));if(!n)break;
  if(data.length+(NSUInteger)n>120000)return NLOutput(NLReply(@"input",1));[data appendBytes:buf length:(NSUInteger)n];}
 id j=[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
 if(![j isKindOfClass:NSDictionary.class]||![j[@"text"] isKindOfClass:NSString.class])return NLOutput(NLReply(@"input",2));
 return NLOutput(NLPerformAPI(j[@"text"]));
}}
