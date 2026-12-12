#import <Foundation/Foundation.h>
#import <roothide.h>
#import <xpc/xpc.h>
#import <mach/message.h>
#import <CommonCrypto/CommonDigest.h>
#import <dlfcn.h>
#import <spawn.h>
#import <sys/wait.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>
#import <stdlib.h>
#import <stdio.h>
#import "ActionHash.h"
#import "ActionIdentity.h"

#define NX_SERVICE "com.nextsolution.nexio.backend"
#define NX_MAX_PACKAGE (1024ULL*1024ULL*1024ULL)
typedef void (^NXLog)(NSString *);
static dispatch_queue_t jobs;
static NSString *respringToken;
static pid_t respringPID;
static NSDate *respringExpiry;

static NSString *hex(const unsigned char *b,size_t n){
    NSMutableString *s=[NSMutableString stringWithCapacity:n*2];
    for(size_t i=0;i<n;i++)[s appendFormat:@"%02x",b[i]];return s;
}
static NSString *str(xpc_object_t x,const char *key){
    const char *s=xpc_dictionary_get_string(x,key);return s?[NSString stringWithUTF8String:s]:nil;
}
static void put(xpc_object_t x,const char *key,NSString *s){
    if(s)xpc_dictionary_set_string(x,key,s.UTF8String);
}
// Fail closed. Authenticate each request with its kernel-supplied audit token
// and its pinned executable identity, allowing only RootHide branding changes.
// A caller-supplied bundle ID, UID, path, or token is never trusted.
static BOOL authorized(xpc_object_t msg,pid_t *pid,NSString **reason){
    typedef void (*GetAudit)(xpc_object_t,audit_token_t *);
    typedef int (*CSOps)(pid_t,unsigned int,void *,size_t,audit_token_t *);
    GetAudit getAudit=(GetAudit)dlsym(RTLD_DEFAULT,"xpc_dictionary_get_audit_token");
    CSOps cs=(CSOps)dlsym(RTLD_DEFAULT,"csops_audittoken");
    if(!getAudit||!cs){
        *reason=[NSString stringWithFormat:@"Identity API unavailable (audit=%@, signature=%@).",getAudit?@"yes":@"no",cs?@"yes":@"no"];return NO;
    }
    audit_token_t t={0};getAudit(msg,&t);
    pid_t p=(pid_t)t.val[5];
    if(p<=1||t.val[1]!=501){
        *reason=[NSString stringWithFormat:@"Unexpected audit identity (pid=%d, euid=%u).",p,t.val[1]];return NO;
    }
    unsigned char hash[20]={0};uint32_t flags=0;
    errno=0;int rc=cs(p,0,&flags,sizeof(flags),&t);int err=errno;
    if(rc!=0){*reason=[NSString stringWithFormat:@"Kernel signature status query failed (rc=%d, errno=%d).",rc,err];return NO;}
    if(!(flags&1)){*reason=[NSString stringWithFormat:@"Kernel does not mark caller signature valid (flags=0x%08x).",flags];return NO;}
    errno=0;rc=cs(p,5,hash,sizeof(hash),&t);err=errno;
    if(rc!=0){*reason=[NSString stringWithFormat:@"Kernel CodeDirectory query failed (rc=%d, errno=%d).",rc,err];return NO;}
    NSString *actual=hex(hash,sizeof(hash));
    NSString *path=jbroot(@"/Applications/Nexio.app/PlugIns/NexioAction.appex/NexioAction");
    NSData *binary=[NSData dataWithContentsOfFile:path options:0 error:nil];
    NSSet<NSString *> *directories=nil;
    NSString *normalized=NXNormalizedIdentity(binary,&directories);
    if(!normalized||![normalized isEqualToString:@NX_ACTION_NORMALIZED_HASH]){
        *reason=@"Installed Nexio extension differs from the trusted build beyond supported RootHide branding changes.";return NO;
    }
    if(![directories containsObject:actual]){
        *reason=[NSString stringWithFormat:@"Kernel CodeDirectory %@ does not match a validated directory in the trusted installed Nexio extension.",actual];return NO;
    }
    *pid=p;return YES;
}
static int tool(NSString *name,NSArray<NSString *> *args,NXLog output){
    // Fixed executables and fixed argument layouts only; no shell.
    NSString *path=jbroot([@"/usr/bin/" stringByAppendingString:name]);
    int p[2];if(pipe(p))return 126;
    posix_spawn_file_actions_t a;posix_spawn_file_actions_init(&a);
    posix_spawn_file_actions_addopen(&a,STDIN_FILENO,"/dev/null",O_RDONLY,0);
    posix_spawn_file_actions_adddup2(&a,p[1],STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&a,p[1],STDERR_FILENO);
    posix_spawn_file_actions_addclose(&a,p[0]);posix_spawn_file_actions_addclose(&a,p[1]);
    NSArray<NSString *> *all=[@[name] arrayByAddingObjectsFromArray:args];
    char **av=calloc(all.count+1,sizeof(char *));
    if(!av){posix_spawn_file_actions_destroy(&a);close(p[0]);close(p[1]);return 70;}
    for(NSUInteger i=0;i<all.count;i++)av[i]=strdup([all[i] UTF8String]);
    char *env[]={"PATH=/usr/bin:/rootfs/usr/bin:/usr/local/bin:/rootfs/usr/local/bin:/bin:/rootfs/bin:/usr/sbin:/rootfs/usr/sbin","DEBIAN_FRONTEND=noninteractive","LC_ALL=C","LANG=C",NULL};
    pid_t pid=0;int rc=posix_spawn(&pid,path.fileSystemRepresentation,&a,NULL,av,env);
    for(NSUInteger i=0;i<all.count;i++)free(av[i]);free(av);
    posix_spawn_file_actions_destroy(&a);close(p[1]);
    if(rc){close(p[0]);output([NSString stringWithFormat:@"Cannot launch %@: %s (%d)\n",name,strerror(rc),rc]);return 126;}
    NSMutableData *line=[NSMutableData data];char buf[4096];ssize_t n;
    while((n=read(p[0],buf,sizeof(buf)))!=0){
        if(n<0){if(errno==EINTR)continue;break;}
        for(ssize_t i=0;i<n;i++){
            [line appendBytes:&buf[i] length:1];
            if(buf[i]=='\n'||line.length>=8192){output([[NSString alloc]initWithData:line encoding:NSUTF8StringEncoding]?:@"[non-UTF8 output]\n");[line setLength:0];}
        }
    }
    if(line.length)output([[NSString alloc]initWithData:line encoding:NSUTF8StringEncoding]?:@"[non-UTF8 output]\n");
    close(p[0]);int st=0;pid_t w;do{w=waitpid(pid,&st,0);}while(w<0&&errno==EINTR);
    return w<0?126:WIFEXITED(st)?WEXITSTATUS(st):WIFSIGNALED(st)?128+WTERMSIG(st):126;
}
static NSString *field(NSString *path,NSString *key,NXLog log){
    NSMutableString *v=[NSMutableString string];int rc=tool(@"dpkg-deb",@[@"--field",rootfs(path),key],^(NSString *s){if(v.length<16384)[v appendString:s];});
    if(rc){log([NSString stringWithFormat:@"%@ read failed (%d): %@\n",key,rc,v]);return nil;}
    return [v stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
static BOOL valid(NSString *s,NSString *pattern,NSUInteger limit){
    return s.length&&s.length<=limit&&[s rangeOfString:pattern options:NSRegularExpressionSearch].location!=NSNotFound;
}
static NSString *installed(NSString *p,NSString *a,BOOL *readable){
    NSString *s=[NSString stringWithContentsOfFile:jbroot(@"/var/lib/dpkg/status") encoding:NSUTF8StringEncoding error:nil];
    *readable=s!=nil;
    for(NSString *block in [s componentsSeparatedByString:@"\n\n"]){
        NSMutableDictionary *d=[NSMutableDictionary dictionary];
        for(NSString *line in [block componentsSeparatedByString:@"\n"]){
            NSRange r=[line rangeOfString:@": "];if(r.location!=NSNotFound&&r.location>0&&![line hasPrefix:@" "]&&![line hasPrefix:@"\t"])d[[line substringToIndex:r.location]]=[line substringFromIndex:NSMaxRange(r)];
        }
        if([d[@"Package"] isEqual:p]&&([d[@"Architecture"] isEqual:a]||[d[@"Architecture"] isEqual:@"all"]||[a isEqual:@"all"])&&[d[@"Status"] hasSuffix:@" installed"])return d[@"Version"];
    }return @"";
}
static NSDictionary *inspect(NSString *path,NSString *digest,NXLog log,NSString **error){
    NSString *p=field(path,@"Package",log),*v=field(path,@"Version",log),*a=field(path,@"Architecture",log);
    if(!valid(p,@"^[a-z0-9][a-z0-9+.-]+$",255)||!valid(v,@"^[0-9A-Za-z.+:~\\-]+$",511)){
        *error=@"Cannot read valid Debian package metadata.";return nil;
    }
    if(![@[@"iphoneos-arm64e",@"all"] containsObject:a]){*error=@"Package architecture is not compatible with RootHide.";return nil;}
    BOOL readable=NO;NSString *old=installed(p,a,&readable);
    if(!readable){*error=@"RootHide package database unavailable.";return nil;}
    NSString *op=@"Install";
    if(old.length){
        int gt=tool(@"dpkg",@[@"--compare-versions",v,@"gt",old],log);
        if(gt==0)op=@"Upgrade";
        else if(gt==1){
            int eq=tool(@"dpkg",@[@"--compare-versions",v,@"eq",old],log);
            if(eq==0)op=@"Reinstall";
            else {*error=eq==1?@"Older package version. Downgrades are blocked.":@"Version comparison failed.";return nil;}
        }else {*error=@"Version comparison failed.";return nil;}
    }
    return @{@"package":p,@"version":v,@"architecture":a,@"installed":old?:@"",@"operation":op,@"digest":digest};
}
// Never open a pathname supplied by the client. Copy its already-open archive FD
// into a root-owned private directory and hash the exact bytes used by APT.
static NSString *stage(xpc_object_t request,NSString **folder,NSString **digest,NSString **error){
    int fd=xpc_dictionary_dup_fd(request,"archive");
    if(fd<0){*error=@"No package file descriptor.";return nil;}
    struct stat st={0};
    if(fstat(fd,&st)||!S_ISREG(st.st_mode)||st.st_size<8||(uint64_t)st.st_size>NX_MAX_PACKAGE){close(fd);*error=@"Invalid package file or package exceeds 1 GiB.";return nil;}
    NSString *base=jbroot(@"/var/lib/nexio");
    struct stat bs={0};if(lstat(base.fileSystemRepresentation,&bs)||!S_ISDIR(bs.st_mode)||bs.st_uid!=0||(bs.st_mode&022)){close(fd);*error=@"Nexio staging directory is not secure.";return nil;}
    char *tmp=strdup([[base stringByAppendingPathComponent:@"txn.XXXXXX"] fileSystemRepresentation]);
    if(!tmp||!mkdtemp(tmp)){free(tmp);close(fd);*error=@"Cannot create staging directory.";return nil;}
    *folder=[NSString stringWithUTF8String:tmp];free(tmp);
    NSString *path=[*folder stringByAppendingPathComponent:@"package.deb"];
    int out=open(path.fileSystemRepresentation,O_CREAT|O_EXCL|O_WRONLY|O_NOFOLLOW,0600);
    if(out<0){close(fd);*error=@"Cannot create staged archive.";return nil;}
    CC_SHA256_CTX ctx;CC_SHA256_Init(&ctx);unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    unsigned char buf[65536];off_t off=0;BOOL good=YES;
    while(off<st.st_size){
        size_t want=(size_t)MIN((off_t)sizeof(buf),st.st_size-off);
        ssize_t n=pread(fd,buf,want,off);if(n<0&&errno==EINTR)continue;if(n<=0){good=NO;break;}
        if(off==0&&(n<8||memcmp(buf,"!<arch>\n",8))){good=NO;break;}
        CC_SHA256_Update(&ctx,buf,(CC_LONG)n);
        ssize_t done=0;while(done<n){ssize_t w=write(out,buf+done,(size_t)(n-done));if(w<0&&errno==EINTR)continue;if(w<=0){good=NO;break;}done+=w;}
        if(!good)break;off+=n;
    }
    CC_SHA256_Final(hash,&ctx);close(fd);
    if(fchmod(out,0644)!=0)good=NO;
    if(close(out)!=0)good=NO;
    if(chmod((*folder).fileSystemRepresentation,0755)!=0)good=NO;
    if(!good||off!=st.st_size){*error=@"Cannot safely copy package archive.";return nil;}
    *digest=hex(hash,sizeof(hash));return path;
}
static void replyTo(xpc_connection_t peer,xpc_object_t request,pid_t pid){
    xpc_object_t reply=xpc_dictionary_create_reply(request);if(!reply)return;
    __block NSUInteger logged=0;
    NXLog log=^(NSString *s){
        if(!s.length||logged>=2*1024*1024)return;logged+=s.length;
        xpc_object_t m=xpc_dictionary_create(NULL,NULL,0);put(m,"log",s);xpc_connection_send_message(peer,m);
    };
    NSString *op=str(request,"operation"),*error=nil;
    int rc=65;NSString *folder=nil,*digest=nil;
    if([op isEqual:@"inspect"]||[op isEqual:@"install"]){
        NSString *path=stage(request,&folder,&digest,&error);
        NSDictionary *info=path?inspect(path,digest,log,&error):nil;
        if(info){
            for(NSString *key in @[@"package",@"version",@"architecture",@"installed",@"operation",@"digest"])put(reply,key.UTF8String,info[key]);
            if([op isEqual:@"inspect"])rc=0;
            else if(![info[@"digest"] isEqual:str(request,"digest")]||
                    ![info[@"operation"] isEqual:str(request,"confirmed")]||
                    ![info[@"installed"] isEqual:str(request,"installed")]){
                error=@"Package or installed version changed after confirmation. Reopen the installer.";
            }else if([info[@"package"] isEqual:@"com.nextsolution.nexio"]){
                error=@"Update Nexio itself using Sileo or the main Nexio app.";
            }else{
                NSMutableArray *args=[NSMutableArray arrayWithArray:@[@"-y",@"--no-remove",@"-o",@"Dpkg::Use-Pty=0",@"-o",@"APT::Status-Fd=1"]];
                if([info[@"operation"] isEqual:@"Reinstall"])[args addObject:@"--reinstall"];
                // The staged file is already inside the jailbreak filesystem.
                // APT runs in that virtual root, so use its logical path rather
                // than round-tripping through /rootfs and the randomized jbroot.
                NSString *logical=[@"/var/lib/nexio" stringByAppendingPathComponent:folder.lastPathComponent];
                logical=[logical stringByAppendingPathComponent:@"package.deb"];
                log([NSString stringWithFormat:@"APT local archive: %@\n",logical]);
                NSMutableString *check=[NSMutableString string];
                int localRC=tool(@"dpkg-deb",@[@"--field",logical,@"Package"],^(NSString *line){[check appendString:line];});
                if(localRC||![[check stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqual:info[@"package"]]){
                    log([NSString stringWithFormat:@"Logical archive check failed (%d): %@\n",localRC,check]);
                    rc=65;error=@"APT archive path could not be verified. No changes made.";
                }else{
                    [args addObjectsFromArray:@[@"install",logical]];
                    log([NSString stringWithFormat:@"%@ %@ %@\n",info[@"operation"],info[@"package"],info[@"version"]]);
                    // Simulate first; never bypass repository or dependency errors.
                    NSMutableArray *simulation=[args mutableCopy];[simulation insertObject:@"--simulate" atIndex:0];
                    __block BOOL indexError=NO;
                    NXLog aptLog=^(NSString *line){
                        if([line containsString:@"Unable to parse package file"]&&[line containsString:@"/var/lib/apt/lists/"])indexError=YES;
                        log(line);
                    };
                    log(@"Checking APT transaction (simulation; no packages changed)\n");
                    rc=tool(@"apt-get",simulation,aptLog);
                    if(rc){
                        error=indexError?@"APT repository index is unreadable. Refresh Sources in Sileo, resolve any repository errors, then retry Nexio. No packages changed.":@"APT transaction check failed. No packages changed.";
                    }else{
                        log(@"APT transaction check passed. Starting installation.\n");
                        rc=tool(@"apt-get",args,aptLog);
                        if(rc)error=indexError?@"APT repository index became unreadable. Check Sileo before retrying.":@"APT returned an error. See log.";
                    }
                }
                if(!rc){
                    respringToken=NSUUID.UUID.UUIDString;respringPID=pid;respringExpiry=[NSDate dateWithTimeIntervalSinceNow:1800];
                    put(reply,"respringToken",respringToken);
                }else if(!error)error=@"APT returned an error. See log.";
            }
        }
    }else if([op isEqual:@"respring"]){
        if(respringToken.length&&[respringToken isEqual:str(request,"token")]&&respringPID==pid&&[respringExpiry timeIntervalSinceNow]>0){
            respringToken=nil;rc=tool(@"sbreload",@[],log);
            if(rc)error=@"Respring failed.";
        }else error=@"No authorized completed installation.";
    }else error=@"Unsupported operation.";
    if(folder)[NSFileManager.defaultManager removeItemAtPath:folder error:nil];
    if(error){log([error stringByAppendingString:@"\n"]);put(reply,"error",error);}
    xpc_dictionary_set_int64(reply,"status",rc);xpc_connection_send_message(peer,reply);
}
int main(int argc,char **argv){@autoreleasepool{
    if(geteuid()!=0){fprintf(stderr,"NexioBackend requires launchd root context\n");return 77;}
    jobs=dispatch_queue_create("com.nextsolution.nexio.transactions",DISPATCH_QUEUE_SERIAL);
    typedef xpc_connection_t (*NXCreateService)(const char *,dispatch_queue_t,uint64_t);
    NXCreateService createService=(NXCreateService)dlsym(RTLD_DEFAULT,"xpc_connection_create_mach_service");
    xpc_connection_t listener=createService?createService(NX_SERVICE,NULL,XPC_CONNECTION_MACH_SERVICE_LISTENER):nil;
    if(!listener)return 70;
    xpc_connection_set_event_handler(listener,^(xpc_object_t event){
        if(xpc_get_type(event)!=XPC_TYPE_CONNECTION)return;
        xpc_connection_t peer=(xpc_connection_t)event;
        xpc_connection_set_event_handler(peer,^(xpc_object_t msg){
            if(xpc_get_type(msg)!=XPC_TYPE_DICTIONARY)return;
            pid_t p=0;NSString *reason=nil;if(!authorized(msg,&p,&reason)){
                xpc_object_t r=xpc_dictionary_create_reply(msg);
                if(r){xpc_dictionary_set_int64(r,"status",77);put(r,"error",[NSString stringWithFormat:@"Nexio identity verification: %@",reason?:@"Unknown failure"]);xpc_connection_send_message(peer,r);}return;
            }
            dispatch_async(jobs,^{@autoreleasepool{
                pid_t confirmed=0;NSString *recheck=nil;
                if(!authorized(msg,&confirmed,&recheck)||confirmed!=p){xpc_object_t r=xpc_dictionary_create_reply(msg);if(r){xpc_dictionary_set_int64(r,"status",77);put(r,"error",[NSString stringWithFormat:@"Caller identity recheck failed: %@",recheck?:@"PID mismatch"]);xpc_connection_send_message(peer,r);}return;}
                replyTo(peer,msg,p);
            }});
        });xpc_connection_resume(peer);
    });xpc_connection_resume(listener);dispatch_main();
}}
