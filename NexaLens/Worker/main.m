#import "../API.h"
#import <dlfcn.h>
#import <unistd.h>
#import <sys/types.h>
#import <limits.h>
#import <string.h>
#import <errno.h>
#import <stdlib.h>
#import <sys/socket.h>
#import <sys/un.h>
#import <mach/message.h>
// On a socket pair created by SpringBoard, verify the kernel-supplied peer audit
// token and its code-signing identity. Fail closed when verification is unavailable.
static NSInteger NLPeerCheck(void){
 audit_token_t token={0};socklen_t size=sizeof(token);
 if(getsockopt(STDIN_FILENO,SOL_LOCAL,LOCAL_PEERTOKEN,&token,&size)!=0||size!=sizeof(token))return 6;
 typedef pid_t(*AuditPid)(audit_token_t);
 AuditPid pidfn=(AuditPid)dlsym(RTLD_DEFAULT,"audit_token_to_pid");
 if(!pidfn){void*h=dlopen("/usr/lib/libbsm.0.dylib",RTLD_LAZY|RTLD_LOCAL);if(h)pidfn=(AuditPid)dlsym(h,"audit_token_to_pid");}
 if(!pidfn)return 7;
 pid_t parent=getppid();
 if(parent<=1||pidfn(token)!=parent)return 8;
 typedef CFTypeRef(*CreateTask)(CFAllocatorRef,audit_token_t);
 typedef CFStringRef(*CopyIdentifier)(CFTypeRef,CFErrorRef*);
 CreateTask create=(CreateTask)dlsym(RTLD_DEFAULT,"SecTaskCreateWithAuditToken");
 CopyIdentifier copy=(CopyIdentifier)dlsym(RTLD_DEFAULT,"SecTaskCopySigningIdentifier");
 if(!create||!copy)return 9;
 CFTypeRef task=create(kCFAllocatorDefault,token);
 if(!task)return 10;
 CFErrorRef error=NULL;CFStringRef ident=copy(task,&error);CFRelease(task);
 if(error)CFRelease(error);
 if(!ident)return 11;
 BOOL matched=CFEqual(ident,CFSTR("com.apple.springboard"));CFRelease(ident);
 return matched?0:12;
}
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
#define NL_WORKER_MAX_INPUT (5*1024*1024)
int main(int argc,char**argv){@autoreleasepool{
 NSInteger caller=NLParentCheck();if(caller)caller=NLPeerCheck();if(caller)return NLOutput(NLReply(@"caller",caller));
 NSMutableData*data=[NSMutableData data];uint8_t buf[65536];
 while(1){ssize_t n=read(STDIN_FILENO,buf,sizeof(buf));if(n<0&&errno==EINTR)continue;if(n<0)return NLOutput(NLReply(@"transport",errno));if(!n)break;
  if(data.length+(NSUInteger)n>NL_WORKER_MAX_INPUT)return NLOutput(NLReply(@"input",1));[data appendBytes:buf length:(NSUInteger)n];}
 id j=[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
 if(![j isKindOfClass:NSDictionary.class])return NLOutput(NLReply(@"input",2));
 // Requests without a mode are text-only, as in earlier tests.
 NSMutableDictionary*job=[(NSDictionary*)j mutableCopy];
 if(!NLIsString(job[@"mode"]))job[@"mode"]=@"text";
 return NLOutput(NLPerformAPI(job));
}}
