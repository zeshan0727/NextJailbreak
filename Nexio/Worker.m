#import <Foundation/Foundation.h>
#import <roothide.h>
#import <spawn.h>
#import <sys/wait.h>
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>
#import <stdlib.h>

static int fail(NSString *reason){fprintf(stderr,"NexioWorker: %s\n",reason.UTF8String);return 65;}
static BOOL packageID(NSString *s){return s.length<256&&[s rangeOfString:@"^[a-z0-9][a-z0-9+.-]+$" options:NSRegularExpressionSearch].location!=NSNotFound;}
static BOOL versionOK(NSString *s){return s.length&&s.length<512&&[s rangeOfString:@"^[0-9A-Za-z.+:~\\-]+$" options:NSRegularExpressionSearch].location!=NSNotFound;}
static NSString *inputPath(NSString *s){
    // The UI copies each explicitly selected archive to a fresh private temp folder.
    if([s hasPrefix:@"/rootfs/"])s=[s substringFromIndex:7];
    s=[s stringByStandardizingPath];
    if(![s hasPrefix:@"/"]||![s.lastPathComponent isEqual:@"package.deb"]||![[NSUUID alloc]initWithUUIDString:s.stringByDeletingLastPathComponent.lastPathComponent])return nil;
    struct stat st;if(lstat(s.fileSystemRepresentation,&st)!=0||!S_ISREG(st.st_mode))return nil;
    return rootfs(s);
}
static int runTool(NSString *name,NSArray<NSString *> *args){
    NSString *path=jbroot([@"/usr/bin/" stringByAppendingString:name]);
    NSArray<NSString *> *full=[@[name] arrayByAddingObjectsFromArray:args];
    char **av=calloc(full.count+1,sizeof(char *));if(!av)return 70;
    for(NSUInteger i=0;i<full.count;i++)av[i]=strdup([full[i] UTF8String]);
    char *env[]={"PATH=/usr/bin:/rootfs/usr/bin:/usr/local/bin:/rootfs/usr/local/bin:/bin:/rootfs/bin:/usr/sbin:/rootfs/usr/sbin","DEBIAN_FRONTEND=noninteractive","LC_ALL=C","LANG=C",NULL};
    pid_t pid=0;int rc=posix_spawn(&pid,path.fileSystemRepresentation,NULL,NULL,av,env);
    for(NSUInteger i=0;i<full.count;i++)free(av[i]);free(av);
    if(rc){fprintf(stderr,"NexioWorker: launch %s failed: %s (%d)\n",path.UTF8String,strerror(rc),rc);return 126;}
    int status=0;pid_t waited;do{waited=waitpid(pid,&status,0);}while(waited<0&&errno==EINTR);
    return waited<0?126:WIFEXITED(status)?WEXITSTATUS(status):WIFSIGNALED(status)?128+WTERMSIG(status):126;
}
int main(int argc,char **argv){@autoreleasepool{
    if(argc<2)return fail(@"Missing operation");
    NSMutableArray *args=[NSMutableArray array];for(int i=1;i<argc;i++){NSString *a=[NSString stringWithUTF8String:argv[i]];if(!a)return fail(@"Invalid UTF-8 argument");[args addObject:a];}
    NSString *op=args[0];
    if([op isEqual:@"field"]&&args.count==3){
        NSString *path=inputPath(args[1]);if(!path)return fail(@"Invalid or inaccessible imported package");
        if(![@[@"Package",@"Version",@"Architecture"] containsObject:args[2]])return fail(@"Unsupported package field");
        return runTool(@"dpkg-deb",@[@"--field",path,args[2]]);
    }
    if([op isEqual:@"compare"]&&args.count==4){
        if(!versionOK(args[1])||!versionOK(args[3])||![@[@"gt",@"eq"] containsObject:args[2]])return fail(@"Invalid version comparison");
        return runTool(@"dpkg",@[@"--compare-versions",args[1],args[2],args[3]]);
    }
    if([op isEqual:@"version"]&&args.count==3){
        if(!packageID(args[1])||![@[@"iphoneos-arm64e",@"all"] containsObject:args[2]])return fail(@"Invalid package query");
        NSString *status=[NSString stringWithContentsOfFile:jbroot(@"/var/lib/dpkg/status") encoding:NSUTF8StringEncoding error:nil];
        if(!status)return fail(@"Cannot read installed package database");
        for(NSString *block in [status componentsSeparatedByString:@"\n\n"]){
            NSMutableDictionary *fields=[NSMutableDictionary dictionary];
            for(NSString *line in [block componentsSeparatedByString:@"\n"]){
                NSRange r=[line rangeOfString:@": "];if(r.location!=NSNotFound&&r.location>0&&![line hasPrefix:@" "]&&![line hasPrefix:@"\t"])fields[[line substringToIndex:r.location]]=[line substringFromIndex:NSMaxRange(r)];
            }
            if([fields[@"Package"] isEqual:args[1]]&&([fields[@"Architecture"] isEqual:args[2]]||[fields[@"Architecture"] isEqual:@"all"]||[args[2] isEqual:@"all"])&&[fields[@"Status"] hasSuffix:@" installed"]){
                NSString *v=fields[@"Version"];if(!v.length)return fail(@"Missing installed version");printf("%s\n",v.UTF8String);return 0;
            }
        }return 0;
    }
    if([op isEqual:@"install"]&&args.count==3){
        if(geteuid()!=0)return fail(@"Root persona unavailable");
        NSString *path=inputPath(args[1]);if(!path)return fail(@"Invalid or inaccessible imported package");
        if(![@[@"install",@"reinstall"] containsObject:args[2]])return fail(@"Invalid installation operation");
        NSMutableArray *a=[NSMutableArray arrayWithArray:@[@"-y",@"--no-remove",@"-o",@"Dpkg::Use-Pty=0",@"-o",@"APT::Status-Fd=1"]];
        if([args[2] isEqual:@"reinstall"])[a addObject:@"--reinstall"];
        [a addObjectsFromArray:@[@"install",path]];return runTool(@"apt-get",a);
    }
    if([op isEqual:@"respring"]&&args.count==1){if(geteuid()!=0)return fail(@"Root persona unavailable");return runTool(@"sbreload",@[]);}
    return fail(@"Unsupported operation");
}}
