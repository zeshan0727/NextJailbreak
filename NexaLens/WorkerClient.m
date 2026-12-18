#import "WorkerClient.h"
#import <roothide.h>
#import <spawn.h>
#import <sys/socket.h>
#import <sys/wait.h>
#import <sys/time.h>
#import <unistd.h>
#import <signal.h>
#import <errno.h>
#import <fcntl.h>
extern char **environ;
@interface NLAPIJob()
@property(nonatomic) int fd;
@property(nonatomic) pid_t child;
@property(nonatomic) BOOL cancelled;
@end
@implementation NLAPIJob
-(instancetype)init{if((self=[super init]))_fd=-1;return self;}
-(void)cancel{@synchronized(self){_cancelled=YES;if(_fd>=0)shutdown(_fd,SHUT_RDWR);if(_child>0)kill(_child,SIGKILL);}}
-(NSDictionary*)runText:(NSString*)text{return [self runRequest:@{@"mode":@"text",@"text":text?:@""}];}
-(NSDictionary*)runRequest:(NSDictionary*)request{
 if(![NSJSONSerialization isValidJSONObject:request])return @{@"kind":@"input",@"code":@6};
 NSData*payload=[NSJSONSerialization dataWithJSONObject:request options:0 error:NULL];
 // Matches the worker's input cap; a downscaled JPEG screenshot in base64 is well below it.
 if(!payload.length||payload.length>5*1024*1024)return @{@"kind":@"input",@"code":@1};
 int sockets[2];if(socketpair(AF_UNIX,SOCK_STREAM,0,sockets))return @{@"kind":@"transport",@"code":@(errno)};
 for(int i=0;i<2;i++)fcntl(sockets[i],F_SETFD,FD_CLOEXEC);
 int one=1;
 setsockopt(sockets[0],SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof(one));
 struct timeval timeout={105,0};
 setsockopt(sockets[0],SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof(timeout));
 setsockopt(sockets[0],SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof(timeout));
 NSString*path=jbroot(@"/usr/bin/NexaLensAPIWorker");
 posix_spawn_file_actions_t actions;
 int rc=posix_spawn_file_actions_init(&actions);
 if(rc){close(sockets[0]);close(sockets[1]);return @{@"kind":@"launch",@"code":@(rc)};}
 posix_spawn_file_actions_adddup2(&actions,sockets[1],STDIN_FILENO);
 posix_spawn_file_actions_adddup2(&actions,sockets[1],STDOUT_FILENO);
 posix_spawn_file_actions_addclose(&actions,sockets[0]);
 posix_spawn_file_actions_addclose(&actions,sockets[1]);
 char*argv[]={(char*)path.fileSystemRepresentation,NULL};pid_t pid=0;
 @synchronized(self){
  if(_cancelled)rc=ECANCELED;
  else{rc=posix_spawn(&pid,path.fileSystemRepresentation,&actions,NULL,argv,environ);if(!rc){_fd=sockets[0];_child=pid;}}
 }
 posix_spawn_file_actions_destroy(&actions);close(sockets[1]);
 if(rc){close(sockets[0]);return @{@"kind":@"launch",@"code":@(rc)};}
 const uint8_t*p=payload.bytes;NSUInteger remain=payload.length;int transport=0;
 while(remain){ssize_t n=send(sockets[0],p,remain,0);if(n<0&&errno==EINTR)continue;if(n<=0){transport=errno?:EIO;break;}p+=n;remain-=(NSUInteger)n;}
 shutdown(sockets[0],SHUT_WR);
 NSMutableData*answer=[NSMutableData data];uint8_t buf[4096];
 if(!transport){while(1){ssize_t n=recv(sockets[0],buf,sizeof(buf),0);if(n<0&&errno==EINTR)continue;if(n<0){transport=errno;break;}if(!n)break;
  if(answer.length+(NSUInteger)n>1100000){transport=EFBIG;break;}[answer appendBytes:buf length:(NSUInteger)n];}}
 BOOL cancelled;
 @synchronized(self){cancelled=_cancelled;if(transport&&_child>0)kill(_child,SIGKILL);_fd=-1;_child=0;}
 close(sockets[0]);int status=0;while(waitpid(pid,&status,0)<0&&errno==EINTR){}
 if(cancelled)return @{@"kind":@"cancelled",@"code":@0};
 if(transport)return @{@"kind":@"transport",@"code":@(transport)};
 id response=[NSJSONSerialization JSONObjectWithData:answer options:0 error:NULL];
 if(![response isKindOfClass:NSDictionary.class]||![response[@"kind"] isKindOfClass:NSString.class])return @{@"kind":@"transport",@"code":@(status?:EPROTO)};
 return response;
}
@end
