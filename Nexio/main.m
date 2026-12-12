#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#if !NX_ACTION
#import <roothide.h>
#endif
#import <spawn.h>
#import <sys/wait.h>
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>
#import <fcntl.h>
#import <string.h>
#import <stdlib.h>
#if NX_ACTION
#import <xpc/xpc.h>
#import <dlfcn.h>
#endif

extern int posix_spawnattr_set_persona_np(posix_spawnattr_t *, uid_t, uint32_t);
extern int posix_spawnattr_set_persona_uid_np(posix_spawnattr_t *, uid_t);
extern int posix_spawnattr_set_persona_gid_np(posix_spawnattr_t *, gid_t);
typedef void (^NXOutput)(NSString *);
#if NX_ACTION
#define NX_SERVICE "com.nextsolution.nexio.backend"
static NSString *NXString(xpc_object_t object,const char *key){
    const char *v=xpc_dictionary_get_string(object,key);
    return v?[NSString stringWithUTF8String:v]:nil;
}
static NSDictionary *NXServiceCall(NSString *op,NSURL *file,NSDictionary *fields,NXOutput output){
    BOOL installing=[op isEqual:@"install"];
    BOOL respring=[op isEqual:@"respring"];
    int fd=-1;
    if(file){
        fd=open(file.path.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW);
        struct stat st={0};
        if(fd<0||fstat(fd,&st)||!S_ISREG(st.st_mode)){
            if(fd>=0)close(fd);
            return @{@"status":@65,@"error":@"Imported archive is inaccessible."};
        }
    }
    dispatch_queue_t q=dispatch_queue_create("com.nextsolution.nexio.client",DISPATCH_QUEUE_SERIAL);
    typedef xpc_connection_t (*NXCreateService)(const char *,dispatch_queue_t,uint64_t);
    NXCreateService createService=(NXCreateService)dlsym(RTLD_DEFAULT,"xpc_connection_create_mach_service");
    xpc_connection_t connection=createService?createService(NX_SERVICE,q,XPC_CONNECTION_MACH_SERVICE_PRIVILEGED):nil;
    if(!connection){if(fd>=0)close(fd);return @{@"status":@69,@"error":@"Nexio backend unavailable."};}
    dispatch_semaphore_t done=dispatch_semaphore_create(0);
    __block NSDictionary *result=nil;
    __block BOOL completed=NO;
    void (^finish)(NSDictionary *)=^(NSDictionary *r){
        if(completed)return;completed=YES;result=r;dispatch_semaphore_signal(done);
    };
    xpc_connection_set_event_handler(connection,^(xpc_object_t event){
        if(xpc_get_type(event)==XPC_TYPE_DICTIONARY){
            NSString *line=NXString(event,"log");if(line.length&&!completed)output(line);
        }else if(xpc_get_type(event)==XPC_TYPE_ERROR){
            NSString *why=NXString(event,XPC_ERROR_KEY_DESCRIPTION)?:@"Connection interrupted";
            finish(@{@"status":@69,@"unknown":@(installing||respring),@"error":[NSString stringWithFormat:@"Nexio service: %@",why]});
        }
    });
    xpc_connection_resume(connection);
    xpc_object_t request=xpc_dictionary_create(NULL,NULL,0);
    xpc_dictionary_set_string(request,"operation",op.UTF8String);
    if(fd>=0){xpc_dictionary_set_fd(request,"archive",fd);close(fd);}
    for(NSString *key in fields){
        NSString *value=fields[key];if([value isKindOfClass:NSString.class])xpc_dictionary_set_string(request,key.UTF8String,value.UTF8String);
    }
    output([NSString stringWithFormat:@"Nexio local backend · %@\n",op]);
    xpc_connection_send_message_with_reply(connection,request,q,^(xpc_object_t reply){
        if(xpc_get_type(reply)!=XPC_TYPE_DICTIONARY||!xpc_dictionary_get_value(reply,"status")||xpc_get_type(xpc_dictionary_get_value(reply,"status"))!=XPC_TYPE_INT64){
            finish(@{@"status":@69,@"unknown":@(installing||respring),@"error":@"No valid reply from Nexio backend."});return;
        }
        NSMutableDictionary *r=[NSMutableDictionary dictionaryWithObject:@(xpc_dictionary_get_int64(reply,"status")) forKey:@"status"];
        for(NSString *key in @[@"package",@"version",@"architecture",@"installed",@"operation",@"digest",@"respringToken",@"error"]){
            NSString *v=NXString(reply,key.UTF8String);if(v)r[key]=v;
        }
        finish(r);
    });
    int64_t seconds=installing?1800:30;
    if(dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,seconds*NSEC_PER_SEC))){
        xpc_connection_cancel(connection);
        return @{@"status":@124,@"unknown":@(installing||respring),@"error":@"Nexio service timed out. Do not retry an interrupted installation until checking its status."};
    }
    NSDictionary *answer=result;xpc_connection_cancel(connection);return answer;
}
#else
static NSString *JB(NSString *path) { return jbroot(path); }
// Native package tools only. No shell, forced dependency overrides, or separate dpkg database.
static int Run(NSString *tool, NSArray<NSString *> *args, BOOL root, NXOutput output) {
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:tool]) {
        output([NSString stringWithFormat:@"Executable missing: %@\n",tool]); return 127;
    }
    int p[2]; if(pipe(p)!=0){output(@"Unable to create log pipe.\n");return 126;}
    posix_spawn_file_actions_t actions; posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_adddup2(&actions,p[1],STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&actions,p[1],STDERR_FILENO);
    posix_spawn_file_actions_addclose(&actions,p[0]);
    posix_spawn_file_actions_addclose(&actions,p[1]);
    posix_spawnattr_t attr; posix_spawnattr_init(&attr);
    int rc=0;
    int personaRC=0,uidRC=0,gidRC=0;
    BOOL usePersona=root&&geteuid()!=0;
    if(usePersona){
        output([NSString stringWithFormat:@"Root launch requested (uid=%u, euid=%u)\n",getuid(),geteuid()]);
        personaRC=posix_spawnattr_set_persona_np(&attr,99,1);
        if(!personaRC)uidRC=posix_spawnattr_set_persona_uid_np(&attr,0);
        if(!personaRC&&!uidRC)gidRC=posix_spawnattr_set_persona_gid_np(&attr,0);
        rc=personaRC?:uidRC?:gidRC;
    }
    NSArray *all=[@[tool.lastPathComponent] arrayByAddingObjectsFromArray:args];
    char **argv=calloc(all.count+1,sizeof(char*));
    for(NSUInteger i=0;i<all.count;i++)argv[i]=strdup([all[i] UTF8String]);
    NSString *path=@"PATH=/usr/bin:/rootfs/usr/bin:/usr/local/bin:/rootfs/usr/local/bin:/bin:/rootfs/bin:/usr/sbin:/rootfs/usr/sbin";
    char *envp[]={(char *)path.UTF8String,"DEBIAN_FRONTEND=noninteractive","LC_ALL=C","LANG=C",NULL};
    pid_t pid=0;
    if(!rc)rc=posix_spawn(&pid,tool.fileSystemRepresentation,&actions,usePersona?&attr:NULL,argv,envp);
    for(NSUInteger i=0;i<all.count;i++)free(argv[i]); free(argv);
    posix_spawnattr_destroy(&attr);posix_spawn_file_actions_destroy(&actions);close(p[1]);
    if(rc){close(p[0]);struct stat st={0};int sr=stat(tool.fileSystemRepresentation,&st);int se=errno;
        output([NSString stringWithFormat:@"Unable to launch %@: %s (%d); stat=%d errno=%d mode=%o uid=%u euid=%u\n",tool,strerror(rc),rc,sr,sr?se:0,(unsigned)(st.st_mode&0777),getuid(),geteuid()]);return 126;}
    NSMutableData *line=[NSMutableData data]; char buf[4096]; ssize_t n;
    while((n=read(p[0],buf,sizeof(buf)))!=0){
        if(n<0){if(errno==EINTR)continue;break;}
        for(ssize_t i=0;i<n;i++){
            [line appendBytes:&buf[i] length:1];
            if(buf[i]=='\n'||line.length>=32768){
                NSString *s=[[NSString alloc]initWithData:line encoding:NSUTF8StringEncoding];
                output(s?:@"[Non-UTF8 process output]\n");[line setLength:0];
            }
        }
    }
    if(line.length) output([[NSString alloc]initWithData:line encoding:NSUTF8StringEncoding]?:@"[Non-UTF8 output]\n");
    close(p[0]);int status=0;pid_t waited;do{waited=waitpid(pid,&status,0);}while(waited<0&&errno==EINTR);
    return waited<0?126:WIFEXITED(status)?WEXITSTATUS(status):WIFSIGNALED(status)?128+WTERMSIG(status):126;
}

static NSString *StatusText(void) {
    return [NSString stringWithContentsOfFile:JB(@"/var/lib/dpkg/status") encoding:NSUTF8StringEncoding error:nil]?:@"";
}
static NSArray *Installed(void) {
    NSMutableArray *items=[NSMutableArray array];
    for(NSString *block in [StatusText() componentsSeparatedByString:@"\n\n"]){
        NSMutableDictionary *fields=[NSMutableDictionary dictionary];
        for(NSString *line in [block componentsSeparatedByString:@"\n"]){
            NSRange r=[line rangeOfString:@": "];if(r.location!=NSNotFound&&r.location>0&&![line hasPrefix:@" "])
                fields[[line substringToIndex:r.location]]=[line substringFromIndex:NSMaxRange(r)];
        }
        if([fields[@"Status"] isEqual:@"install ok installed"]&&fields[@"Package"])[items addObject:fields];
    }
    [items sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [(a[@"Name"]?:a[@"Package"]) localizedCaseInsensitiveCompare:(b[@"Name"]?:b[@"Package"])];}];
    return items;
}
// Query native package metadata and compare versions using Debian's own rules.
static NSString *ReadField(NSURL *file,NSString *field,NXOutput log){
    NSMutableString *value=[NSMutableString string];
    int rc=Run(JB(@"/usr/bin/dpkg-deb"),@[@"--field",rootfs(file.path),field],NO,^(NSString *line){[value appendString:line];});
    if(rc){log([NSString stringWithFormat:@"%@ read failed (%d): %@\n",field,rc,value]);return nil;}
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
static NSString *InstalledVersion(NSString *package,NSString *architecture,BOOL *readable){
    NSString *status=[NSString stringWithContentsOfFile:JB(@"/var/lib/dpkg/status") encoding:NSUTF8StringEncoding error:nil];
    *readable=status!=nil;if(!status)return nil;
    for(NSString *block in [status componentsSeparatedByString:@"\n\n"]){
        NSMutableDictionary *fields=[NSMutableDictionary dictionary];
        for(NSString *line in [block componentsSeparatedByString:@"\n"]){
            NSRange r=[line rangeOfString:@": "];
            if(r.location!=NSNotFound&&r.location>0&&![line hasPrefix:@" "]&&![line hasPrefix:@"\t"])
                fields[[line substringToIndex:r.location]]=[line substringFromIndex:NSMaxRange(r)];
        }
        if([fields[@"Package"] isEqual:package]&&([fields[@"Architecture"] isEqual:architecture]||[fields[@"Architecture"] isEqual:@"all"]||[architecture isEqual:@"all"])&&[fields[@"Status"] hasSuffix:@" installed"])return fields[@"Version"];
    }return nil;
}

#endif
static UIButton *Button(NSString *title, id target, SEL action, BOOL primary) {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];UIButtonConfiguration *c=primary?[UIButtonConfiguration filledButtonConfiguration]:[UIButtonConfiguration tintedButtonConfiguration];
    c.title=title;c.cornerStyle=UIButtonConfigurationCornerStyleLarge;c.baseBackgroundColor=primary?UIColor.systemBlueColor:UIColor.secondarySystemGroupedBackgroundColor;
    b.configuration=c;[b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [b.heightAnchor constraintGreaterThanOrEqualToConstant:48].active=YES;return b;
}
static UILabel *Label(NSString *text, UIFont *font) {
    UILabel *l=[UILabel new];l.text=text;l.font=font;l.numberOfLines=0;l.textColor=UIColor.labelColor;return l;
}
static UIStackView *Stack(UIViewController *vc, NSArray *views) {
    UIStackView *s=[[UIStackView alloc]initWithArrangedSubviews:views];s.axis=UILayoutConstraintAxisVertical;s.spacing=14;s.translatesAutoresizingMaskIntoConstraints=NO;
    [vc.view addSubview:s];UILayoutGuide *g=vc.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[s.topAnchor constraintEqualToAnchor:g.topAnchor constant:20],[s.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:20],[s.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-20],[s.bottomAnchor constraintLessThanOrEqualToAnchor:g.bottomAnchor constant:-12]]];return s;
}
@interface NXInstall : UIViewController
@property (nonatomic, strong) NSURL *file;
@property (nonatomic, strong) NSString *originalName;
@property (nonatomic, strong) UILabel *state;
@property (nonatomic, strong) UILabel *percent;
@property (nonatomic, strong) UIProgressView *progress;
@property (nonatomic, strong) UITextView *logs;
@property (nonatomic, strong) UIButton *install;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *logCopyButton;
@property (nonatomic, strong) UIButton *respringButton;
@property (nonatomic, strong) NSMutableString *transcript;
@property (nonatomic, strong) NSExtensionContext *actionContext;
@property (nonatomic, strong) NSString *removePackage;
@property BOOL refreshSources;
@property (nonatomic, strong) NSString *logPath;
@property BOOL running;
@property BOOL success;
@property BOOL preflightReady;
@property (nonatomic,strong) NSString *operationName;
@property (nonatomic,strong) NSString *inspectionDigest;
@property (nonatomic,strong) NSString *installedSnapshot;
@property (nonatomic,strong) NSString *serviceRespringToken;
@property BOOL outcomeUnknown;
@end
@implementation NXInstall
-(void)viewDidLoad{
    [super viewDidLoad];self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;
    self.title=@"Nexio";
    self.state=Label(self.removePackage?@"Uninstall package?":self.refreshSources?@"Refresh repositories?":@"Install package?",[UIFont preferredFontForTextStyle:UIFontTextStyleTitle1]);self.state.textAlignment=NSTextAlignmentCenter;
    UILabel *filename=Label(self.originalName,[UIFont preferredFontForTextStyle:UIFontTextStyleBody]);filename.textAlignment=NSTextAlignmentCenter;
    self.percent=Label(@"Awaiting confirmation",[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]);self.percent.textAlignment=NSTextAlignmentCenter;
    self.progress=[UIProgressView new];self.progress.progressTintColor=UIColor.systemBlueColor;self.progress.hidden=YES;
    self.logs=[UITextView new];self.logs.editable=NO;self.logs.font=[UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];self.logs.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;self.logs.layer.cornerRadius=14;self.logs.hidden=YES;[self.logs.heightAnchor constraintEqualToConstant:190].active=YES;
    self.transcript=[NSMutableString string];
    NSString *dir=[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES) firstObject];
    if(dir){dir=[dir stringByAppendingPathComponent:@"Nexio Logs"];[NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];self.logPath=[dir stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".log"]];}
    [self append:[NSString stringWithFormat:@"Nexio test 12 · %@\n",self.originalName?:@"Package operation"]];
    self.install=Button(self.removePackage?@"Uninstall":self.refreshSources?@"Refresh":@"Install",self,@selector(start),YES);
    if(self.removePackage){UIButtonConfiguration *c=self.install.configuration;c.baseBackgroundColor=UIColor.systemRedColor;self.install.configuration=c;}
    self.closeButton=Button(@"Cancel",self,@selector(close),NO);
    self.logCopyButton=Button(@"Copy Log",self,@selector(copyDiagnosticLog),NO);self.logCopyButton.hidden=NO;
    self.respringButton=Button(@"Respring",self,@selector(respring),YES);self.respringButton.hidden=YES;
    Stack(self,@[self.state,filename,self.progress,self.percent,self.logs,self.install,self.respringButton,self.logCopyButton,self.closeButton]);
    if(self.file&&!self.removePackage&&!self.refreshSources){self.install.enabled=NO;self.state.text=@"Reading package…";self.percent.text=@"Checking installed version";[self inspectPackage];}else self.preflightReady=YES;
}
-(void)append:(NSString *)s{
    [self.transcript appendString:s];self.logs.text=self.transcript;
    if(self.logPath)[self.transcript writeToFile:self.logPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    if(self.logs.text.length)[self.logs scrollRangeToVisible:NSMakeRange(self.logs.text.length-1,1)];
    if([s hasPrefix:@"pmstatus:"]||[s hasPrefix:@"dlstatus:"]){
        NSArray *parts=[s componentsSeparatedByString:@":"];
        if(parts.count>3){double v=[parts[2] doubleValue];if(v>=0&&v<=100){
            [self.progress setProgress:MAX(self.progress.progress,MIN(.99,v/100.0)) animated:YES];
            self.percent.text=[NSString stringWithFormat:@"%.0f%% · %@",self.progress.progress*100, [s hasPrefix:@"pmstatus:"]?@"Installing":@"Downloading"];
        }}
    }
}
-(void)inspectPackage{
    NSURL *file=self.file;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NXOutput log=^(NSString *line){dispatch_async(dispatch_get_main_queue(),^{[self append:line];});};
#if NX_ACTION
        NSDictionary *r=NXServiceCall(@"inspect",file,@{},log);
        NSString *package=r[@"package"],*version=r[@"version"],*arch=r[@"architecture"],*old=r[@"installed"],*action=r[@"operation"];
        NSString *error=r[@"error"];
        NSString *digest=r[@"digest"];
        if([r[@"status"] intValue]!=0||!package.length||!version.length||!arch.length||!digest.length||![@[@"Install",@"Upgrade",@"Reinstall"] containsObject:action?:@""]){
            error=error?:@"Cannot inspect package using Nexio backend.";
        }
#else
        NSString *package=ReadField(file,@"Package",log);
        NSString *version=package.length?ReadField(file,@"Version",log):nil;
        NSString *arch=version.length?ReadField(file,@"Architecture",log):nil;
        BOOL readable=NO;
        NSString *old=package.length&&arch.length?InstalledVersion(package,arch,&readable):nil;
        NSString *action=@"Install";NSString *error=nil;
        if(!package.length||!version.length||!arch.length)error=@"Cannot read package metadata. Copy Log for launch diagnostics.";
        else if(![@[@"iphoneos-arm64e",@"all"] containsObject:arch])error=@"Package architecture is not compatible with RootHide.";
        else if(!readable)error=@"RootHide package database unavailable.";
        else if(old.length){
            int gt=Run(JB(@"/usr/bin/dpkg"),@[@"--compare-versions",version,@"gt",old],NO,log);
            if(gt==0)action=@"Upgrade";
            else if(gt==1){
                int eq=Run(JB(@"/usr/bin/dpkg"),@[@"--compare-versions",version,@"eq",old],NO,log);
                if(eq==0)action=@"Reinstall";
                else if(eq==1)error=@"Older package version. Downgrades are blocked in this build.";
                else error=@"Cannot compare package versions.";
            }else error=@"Cannot compare package versions.";
        }
#endif
        log([NSString stringWithFormat:@"Package ID: %@\nIncoming version: %@\nInstalled version: %@\nArchitecture: %@\nOperation: %@\n",package?:@"unknown",version?:@"unknown",old?:@"not installed",arch?:@"unknown",error?:action]);
        dispatch_async(dispatch_get_main_queue(),^{
            if(error){self.state.text=error;self.percent.text=@"No changes made";self.logs.hidden=NO;return;}
            self.operationName=action;self.preflightReady=YES;
#if NX_ACTION
            self.inspectionDigest=digest;self.installedSnapshot=old?:@"";
#endif
            self.state.text=[action stringByAppendingString:@" package?"];
            self.percent.text=old.length?[NSString stringWithFormat:@"Installed: %@\nIncoming: %@",old,version]:[NSString stringWithFormat:@"New installation · %@",version];
            UIButtonConfiguration *c=self.install.configuration;c.title=action;self.install.configuration=c;self.install.enabled=YES;
        });
    });
}
-(void)start{
    if(self.running||!self.preflightReady)return;self.running=YES;self.navigationController.modalInPresentation=YES;
    self.install.hidden=YES;self.closeButton.enabled=NO;self.logs.hidden=NO;self.logCopyButton.hidden=NO;
    self.progress.hidden=NO;self.state.text=@"Preparing package…";self.percent.text=@"Checking package";
    NSURL *file=self.file;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NXOutput log=^(NSString *line){dispatch_async(dispatch_get_main_queue(),^{[self append:line];});};
#if NX_ACTION
        dispatch_async(dispatch_get_main_queue(),^{self.state.text=[self.operationName isEqual:@"Upgrade"]?@"Upgrading…":[self.operationName isEqual:@"Reinstall"]?@"Reinstalling…":@"Installing…";self.percent.text=@"Waiting for APT status";});
        NSDictionary *r=NXServiceCall(@"install",file,@{@"digest":self.inspectionDigest?:@"",@"confirmed":self.operationName?:@"",@"installed":self.installedSnapshot?:@""},log);
        int rc=[r[@"status"] intValue];
        if(r[@"error"])log([r[@"error"] stringByAppendingString:@"\n"]);
        log([NSString stringWithFormat:@"\nExit status: %d\n",rc]);
        dispatch_async(dispatch_get_main_queue(),^{self.outcomeUnknown=[r[@"unknown"] boolValue];self.serviceRespringToken=r[@"respringToken"];[self finish:rc];});
#else
        log([NSString stringWithFormat:@"Nexio 1.0.0 test 12\nBootstrap: %@\nPackage: %@\n",JB(@"/"),self.originalName]);
        if(self.removePackage||self.refreshSources){
            int rc=0;
            if(self.removePackage){
                dispatch_async(dispatch_get_main_queue(),^{self.state.text=@"Uninstalling…";self.percent.text=@"Waiting for DPKG";});
                rc=Run(JB(@"/usr/bin/dpkg"),@[@"--remove",self.removePackage],YES,log);
            }else{
                dispatch_async(dispatch_get_main_queue(),^{self.state.text=@"Refreshing sources…";self.percent.text=@"Waiting for APT";});
                rc=Run(JB(@"/usr/bin/apt-get"),@[@"update"],YES,log);
            }
            log([NSString stringWithFormat:@"\nExit status: %d\n",rc]);
            dispatch_async(dispatch_get_main_queue(),^{[self finish:rc];});return;
        }
        __block NSMutableString *arch=[NSMutableString string];
        int rc=Run(JB(@"/usr/bin/dpkg-deb"),@[@"--field",rootfs(file.path),@"Architecture"],NO,^(NSString *line){[arch appendString:line];log(line);});
        NSString *architecture=[arch stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(rc==0&& ![@[@"iphoneos-arm64e",@"all"] containsObject:architecture]){log(@"Unsupported package architecture for RootHide. No changes made.\n");rc=65;}
        #if !NX_ACTION
        if(rc==0 && ![[NSFileManager defaultManager] fileExistsAtPath:JB(@"/var/lib/dpkg/status")]){log(@"RootHide package database was not found. No changes made.\n");rc=66;}
#endif
        if(rc==0){
            dispatch_async(dispatch_get_main_queue(),^{self.state.text=[self.operationName isEqual:@"Upgrade"]?@"Upgrading…":[self.operationName isEqual:@"Reinstall"]?@"Reinstalling…":@"Installing…";self.percent.text=@"Waiting for APT status";});
            NSMutableArray *args=[NSMutableArray arrayWithArray:@[@"-y",@"--no-remove",@"-o",@"Dpkg::Use-Pty=0",@"-o",@"APT::Status-Fd=1"]];
            if([self.operationName isEqual:@"Reinstall"])[args addObject:@"--reinstall"];
            [args addObjectsFromArray:@[@"install",rootfs(file.path)]];
            rc=Run(JB(@"/usr/bin/apt-get"),args,YES,log);
        }
        log([NSString stringWithFormat:@"\nExit status: %d\n",rc]);
        dispatch_async(dispatch_get_main_queue(),^{[self finish:rc];});
#endif
    });
}
-(void)finish:(int)rc{
    self.running=NO;self.navigationController.modalInPresentation=YES;self.success=rc==0;self.closeButton.enabled=YES;
    UIButtonConfiguration *config=[UIButtonConfiguration tintedButtonConfiguration];config.title=@"Done";self.closeButton.configuration=config;
    self.state.text=self.removePackage?(self.success?@"Uninstall complete":@"Uninstall failed"):self.refreshSources?(self.success?@"Sources refreshed":@"Refresh failed"):(self.success?[NSString stringWithFormat:@"%@ complete",self.operationName?:@"Installation"]:[NSString stringWithFormat:@"%@ failed",self.operationName?:@"Installation"]);
    self.state.textColor=self.success?UIColor.systemGreenColor:UIColor.systemRedColor;
    if(self.success){[self.progress setProgress:1 animated:YES];self.percent.text=@"100% · Completed";self.respringButton.hidden=self.refreshSources;
#if NX_ACTION
        self.respringButton.hidden=!self.serviceRespringToken.length;
#endif
    }
    else {self.progress.progressTintColor=UIColor.systemRedColor;self.percent.text=[NSString stringWithFormat:@"Failed · Exit status %d",rc];}
    if(self.outcomeUnknown){self.state.text=@"Installation outcome unknown";self.percent.text=@"Check Sileo before retrying";}
    NSString *dir=[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES) firstObject];
    if(dir){
        dir=[dir stringByAppendingPathComponent:@"Nexio Logs"];[[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *name=[NSString stringWithFormat:@"%@.log",NSUUID.UUID.UUIDString];[self.transcript writeToFile:[dir stringByAppendingPathComponent:name] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
}
-(void)copyDiagnosticLog{UIPasteboard.generalPasteboard.string=self.transcript;}
-(void)close{if(!self.running){if(self.file)[[NSFileManager defaultManager] removeItemAtURL:[self.file URLByDeletingLastPathComponent] error:nil];if(self.actionContext){[self.actionContext completeRequestReturningItems:@[] completionHandler:nil];}else{[self dismissViewControllerAnimated:YES completion:^{[[NSNotificationCenter defaultCenter] postNotificationName:@"NXPackageDatabaseChanged" object:nil];}];}}}
-(void)respring{
    if(!self.success||self.running)return;self.respringButton.enabled=NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
#if NX_ACTION
        NSDictionary *r=NXServiceCall(@"respring",nil,@{@"token":self.serviceRespringToken?:@""},^(NSString *line){dispatch_async(dispatch_get_main_queue(),^{[self append:line];});});
        int rc=[r[@"status"] intValue];
        if(r[@"error"])dispatch_async(dispatch_get_main_queue(),^{[self append:[r[@"error"] stringByAppendingString:@"\n"]];});
#else
        int rc=Run(JB(@"/usr/bin/sbreload"),@[],YES,^(NSString *s){dispatch_async(dispatch_get_main_queue(),^{[self append:s];});});
#endif
        dispatch_async(dispatch_get_main_queue(),^{if(rc){[self append:[NSString stringWithFormat:@"Respring failed: %d\n",rc]];self.respringButton.enabled=YES;}});
    });
}
@end

#if !NX_ACTION
@interface NXHome : UIViewController <UIDocumentPickerDelegate>
-(void)importURL:(NSURL *)url;
@end
@implementation NXHome
-(void)viewDidLoad{
    [super viewDidLoad];self.title=@"Featured";self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;
    UILabel *title=Label(@"Nexio",[UIFont preferredFontForTextStyle:UIFontTextStyleLargeTitle]);title.font=[UIFont boldSystemFontOfSize:38];
    UILabel *sub=Label(@"Your RootHide package manager\nTenth device-test build",[UIFont preferredFontForTextStyle:UIFontTextStyleTitle2]);
    NSString *root=JB(@"/");BOOL ready=[[NSFileManager defaultManager] fileExistsAtPath:JB(@"/var/lib/dpkg/status")];
    UILabel *status=Label(ready?@"RootHide package database detected":@"RootHide package database unavailable",[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]);status.textColor=ready?UIColor.systemGreenColor:UIColor.systemRedColor;
    UILabel *detail=Label(root,[UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular]);
    Stack(self,@[title,sub,status,detail,Button(@"Import .deb",self,@selector(pick),YES),Label(@"Uses the existing APT and DPKG environment. Install only packages you trust.",[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote])]);
}
-(void)pick{UIDocumentPickerViewController *p=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[UTTypeData] asCopy:YES];p.delegate=self;[self presentViewController:p animated:YES completion:nil];}
-(void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls{if(urls.count){NSURL *url=urls.firstObject;[controller dismissViewControllerAnimated:YES completion:^{[self importURL:url];}];}}
-(void)importURL:(NSURL *)url{
    if(!url.isFileURL||![[url.pathExtension lowercaseString] isEqual:@"deb"])return;
    if(self.presentedViewController)return;
    BOOL access=[url startAccessingSecurityScopedResource];
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSError *error=nil;NSFileManager *fm=NSFileManager.defaultManager;
    BOOL ok=[fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:&error];
    NSURL *dest=[NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"package.deb"]];
    if(ok)ok=[fm copyItemAtURL:url toURL:dest error:&error];if(access)[url stopAccessingSecurityScopedResource];
    if(!ok){UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Import failed" message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"Copy Log" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){UIPasteboard.generalPasteboard.string=error.localizedDescription;}]];[a addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];return;}
    NXInstall *vc=[NXInstall new];vc.file=dest;vc.originalName=url.lastPathComponent;
    UINavigationController *nav=[[UINavigationController alloc]initWithRootViewController:vc];nav.modalPresentationStyle=UIModalPresentationFormSheet;nav.modalInPresentation=YES;[self presentViewController:nav animated:YES completion:nil];
}
@end

static NSString *PackageName(NSDictionary *p){return p[@"Name"]?:p[@"Package"]?:@"";}
static NSDate *PackageDate(NSDictionary *p){
    NSString *name=p[@"Package"];if(!name.length)return NSDate.distantPast;
    NSString *dir=JB(@"/var/lib/dpkg/info");
    for(NSString *n in @[[name stringByAppendingString:@".list"],[NSString stringWithFormat:@"%@:%@.list",name,p[@"Architecture"]?:@"iphoneos-arm64e"]]){
        NSDate *d=[NSFileManager.defaultManager attributesOfItemAtPath:[dir stringByAppendingPathComponent:n] error:nil][NSFileModificationDate];if(d)return d;
    }return NSDate.distantPast;
}
static BOOL CanRemove(NSDictionary *p){
    NSString *idn=p[@"Package"]?:@"";
    if(!idn.length||[idn rangeOfString:@"^[a-z0-9][a-z0-9+.-]+$" options:NSRegularExpressionSearch].location==NSNotFound)return NO;
    if([p[@"Essential"] isEqual:@"yes"]||[p[@"Protected"] isEqual:@"yes"]||[@[@"required",@"important"] containsObject:p[@"Priority"]])return NO;
    NSArray *core=@[@"apt",@"dpkg",@"base-files",@"bash",@"coreutils",@"firmware",@"libc",@"launchctl",@"uicache",@"sudo",@"org.coolstar.sileo",@"com.nextsolution.nexio"];
    if([core containsObject:idn]||[idn containsString:@"roothide"]||[idn containsString:@"bootstrap"]||[idn containsString:@"sileo"]||[idn containsString:@"ellekit"]||[idn containsString:@"substrate"]||[idn containsString:@"substitute"])return NO;
    return YES;
}
static UIImage *PackageIcon(NSDictionary *p){
    NSString *icon=p[@"Icon"];
    if([icon hasPrefix:@"file:///"]){
        NSURL *u=[NSURL URLWithString:icon];NSString *path=u.path;
        if(path.length&&![path.pathComponents containsObject:@".."]&&([path hasPrefix:@"/Applications/"]||[path hasPrefix:@"/Library/"]||[path hasPrefix:@"/usr/share/"])){
            UIImage *im=[UIImage imageWithContentsOfFile:JB(path)];if(im)return im;
        }
    }
    NSString *section=[p[@"Section"] lowercaseString]?:@"";
    NSString *symbol=[section containsString:@"theme"]?@"paintpalette.fill":[section containsString:@"application"]?@"app.fill":[section containsString:@"tweak"]?@"puzzlepiece.extension.fill":@"shippingbox.fill";
    return [UIImage systemImageNamed:symbol];
}
static void PresentOperation(UIViewController *vc,NXInstall *op){
    UINavigationController *nav=[[UINavigationController alloc]initWithRootViewController:op];nav.modalPresentationStyle=UIModalPresentationFormSheet;nav.modalInPresentation=YES;[vc presentViewController:nav animated:YES completion:nil];
}
@interface NXPackages : UITableViewController <UISearchResultsUpdating>
@property (nonatomic,strong) NSArray *all;
@property (nonatomic,strong) NSArray *filtered;
@property NSInteger sortMode;
@end
@implementation NXPackages
-(void)viewDidLoad{
    [super viewDidLoad];self.title=@"Installed";
    UISearchController *s=[[UISearchController alloc]initWithSearchResultsController:nil];s.searchResultsUpdater=self;s.obscuresBackgroundDuringPresentation=NO;s.searchBar.placeholder=@"Search installed tweaks";self.navigationItem.searchController=s;self.navigationItem.hidesSearchBarWhenScrolling=NO;self.definesPresentationContext=YES;
    self.sortMode=[NSUserDefaults.standardUserDefaults integerForKey:@"NXPackageSort"];
    [self setupSort];self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemSearch target:self action:@selector(search)];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadPackages) name:@"NXPackageDatabaseChanged" object:nil];
    self.refreshControl=[UIRefreshControl new];[self.refreshControl addTarget:self action:@selector(reloadPackages) forControlEvents:UIControlEventValueChanged];
}
-(void)search{self.navigationItem.searchController.active=YES;[self.navigationItem.searchController.searchBar becomeFirstResponder];}
-(void)setupSort{
    NSMutableArray *actions=[NSMutableArray array];NSArray *titles=@[@"Name A–Z",@"Name Z–A",@"Recently changed",@"Section",@"Package ID"];
    for(NSInteger i=0;i<(NSInteger)titles.count;i++){UIAction *action=[UIAction actionWithTitle:titles[i] image:nil identifier:nil handler:^(__unused UIAction *a){self.sortMode=i;[NSUserDefaults.standardUserDefaults setInteger:i forKey:@"NXPackageSort"];[self setupSort];[self updateSearchResultsForSearchController:self.navigationItem.searchController];}];action.state=self.sortMode==i?UIMenuElementStateOn:UIMenuElementStateOff;[actions addObject:action];}
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithImage:[UIImage systemImageNamed:@"arrow.up.arrow.down"] menu:[UIMenu menuWithTitle:@"Sort installed packages" children:actions]];
}
-(void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self reloadPackages];}
-(void)reloadPackages{self.all=Installed();[self updateSearchResultsForSearchController:self.navigationItem.searchController];[self.refreshControl endRefreshing];}
-(void)updateSearchResultsForSearchController:(UISearchController *)s{
    NSString *q=s.searchBar.text?:@"";NSArray *list=q.length?[self.all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *d, NSDictionary *bindings){return [PackageName(d) localizedCaseInsensitiveContainsString:q]||[d[@"Package"] localizedCaseInsensitiveContainsString:q]||[d[@"Section"] localizedCaseInsensitiveContainsString:q];}]]:self.all;
    NSMutableDictionary *dates=[NSMutableDictionary dictionary];if(self.sortMode==2)for(NSDictionary *p in list)dates[p[@"Package"]]=PackageDate(p);
    self.filtered=[list sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){
        if(self.sortMode==1)return [PackageName(b) localizedCaseInsensitiveCompare:PackageName(a)];
        if(self.sortMode==2){NSComparisonResult r=[dates[b[@"Package"]] compare:dates[a[@"Package"]]];if(r!=NSOrderedSame)return r;}
        if(self.sortMode==3){NSComparisonResult r=[(a[@"Section"]?:@"") localizedCaseInsensitiveCompare:(b[@"Section"]?:@"")];if(r!=NSOrderedSame)return r;}
        if(self.sortMode==4)return [a[@"Package"] localizedCaseInsensitiveCompare:b[@"Package"]];
        return [PackageName(a) localizedCaseInsensitiveCompare:PackageName(b)];
    }];[self.tableView reloadData];
}
-(NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return self.filtered.count;}
-(NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)section{return [NSString stringWithFormat:@"%lu installed packages",(unsigned long)self.filtered.count];}
-(UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)i{
    UITableViewCell *c=[t dequeueReusableCellWithIdentifier:@"package"];if(!c)c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"package"];
    NSDictionary *p=self.filtered[i.row];c.textLabel.text=PackageName(p);c.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@",p[@"Version"]?:@"",p[@"Section"]?:@"Package"];c.imageView.image=PackageIcon(p);c.imageView.tintColor=UIColor.systemBlueColor;c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;
}
-(void)remove:(NSDictionary *)p{
    if(!CanRemove(p))return;
    NXInstall *op=[NXInstall new];op.originalName=[NSString stringWithFormat:@"%@\n%@",PackageName(p),p[@"Package"]];op.removePackage=p[@"Package"];PresentOperation(self,op);
}
-(void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)indexPath{
    NSDictionary *p=self.filtered[indexPath.row];[table deselectRowAtIndexPath:indexPath animated:YES];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:PackageName(p) message:[NSString stringWithFormat:@"%@\nVersion: %@\nSection: %@\n%@",p[@"Package"],p[@"Version"]?:@"",p[@"Section"]?:@"",p[@"Description"]?:@""] preferredStyle:UIAlertControllerStyleAlert];
    if(CanRemove(p))[a addAction:[UIAlertAction actionWithTitle:@"Uninstall" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x){[self remove:p];}]];
    else [a addAction:[UIAlertAction actionWithTitle:@"Protected package" style:UIAlertActionStyleDefault handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];
}
-(UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath{
    NSDictionary *p=self.filtered[indexPath.row];if(!CanRemove(p))return nil;
    UIContextualAction *a=[UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Uninstall" handler:^(__unused UIContextualAction *x,__unused UIView *v,void (^done)(BOOL)){done(YES);[self remove:p];}];
    UISwipeActionsConfiguration *c=[UISwipeActionsConfiguration configurationWithActions:@[a]];c.performsFirstActionWithFullSwipe=NO;return c;
}
@end
static NSArray *SourceList(void){
    NSString *base=JB(@"/etc/apt");NSMutableArray *files=[NSMutableArray arrayWithObject:[base stringByAppendingPathComponent:@"sources.list"]];
    NSString *folder=[base stringByAppendingPathComponent:@"sources.list.d"];
    for(NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil])if([@[@"list",@"sources"] containsObject:f.pathExtension])[files addObject:[folder stringByAppendingPathComponent:f]];
    NSMutableArray *result=[NSMutableArray array];NSMutableSet *seen=[NSMutableSet set];
    for(NSString *file in files){
        NSString *raw=[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil];if(!raw.length)continue;
        for(NSString *line in [raw componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]){
            NSString *t=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];if([t hasPrefix:@"#"])continue;
            if(![t hasPrefix:@"deb "]&&![t hasPrefix:@"deb-src "]&&![t hasPrefix:@"URIs:"])continue;
            NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:@"https?://[^\\s\\]]+" options:NSRegularExpressionCaseInsensitive error:nil];
            for(NSTextCheckingResult *m in [re matchesInString:t options:0 range:NSMakeRange(0,t.length)]){
                NSString *url=[t substringWithRange:m.range];if([seen containsObject:url])continue;[seen addObject:url];
                [result addObject:@{@"url":url,@"name":[NSURL URLWithString:url].host?:url,@"file":file.lastPathComponent,@"raw":t}];
            }
        }
    }return result;
}
@interface NXSources : UITableViewController <UISearchResultsUpdating>
@property(nonatomic,strong) NSArray *all;
@property(nonatomic,strong) NSArray *filtered;
@property NSInteger sortMode;
@end
@implementation NXSources
-(void)viewDidLoad{
    [super viewDidLoad];self.title=@"Sources";self.sortMode=[NSUserDefaults.standardUserDefaults integerForKey:@"NXSourceSort"];
    UISearchController *s=[[UISearchController alloc]initWithSearchResultsController:nil];s.searchResultsUpdater=self;s.obscuresBackgroundDuringPresentation=NO;s.searchBar.placeholder=@"Search repositories";self.navigationItem.searchController=s;self.navigationItem.hidesSearchBarWhenScrolling=NO;self.definesPresentationContext=YES;
    self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(refresh)];
    [self sortMenu];[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadSources) name:@"NXPackageDatabaseChanged" object:nil];
}
-(void)sortMenu{
    NSMutableArray *actions=[NSMutableArray array];NSArray *titles=@[@"Name A–Z",@"Name Z–A",@"Configuration file"];
    for(NSInteger i=0;i<(NSInteger)titles.count;i++){UIAction *action=[UIAction actionWithTitle:titles[i] image:nil identifier:nil handler:^(__unused UIAction *a){self.sortMode=i;[NSUserDefaults.standardUserDefaults setInteger:i forKey:@"NXSourceSort"];[self sortMenu];[self updateSearchResultsForSearchController:self.navigationItem.searchController];}];action.state=self.sortMode==i?UIMenuElementStateOn:UIMenuElementStateOff;[actions addObject:action];}
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithImage:[UIImage systemImageNamed:@"arrow.up.arrow.down"] menu:[UIMenu menuWithTitle:@"Sort repositories" children:actions]];
}
-(void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self reloadSources];}
-(void)reloadSources{self.all=SourceList();[self updateSearchResultsForSearchController:self.navigationItem.searchController];}
-(void)updateSearchResultsForSearchController:(UISearchController *)s{
    NSString *q=s.searchBar.text?:@"";NSArray *list=q.length?[self.all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *d,NSDictionary *b){return [d[@"url"] localizedCaseInsensitiveContainsString:q]||[d[@"file"] localizedCaseInsensitiveContainsString:q];}]]:self.all;
    self.filtered=[list sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){if(self.sortMode==2){NSComparisonResult r=[a[@"file"] localizedCaseInsensitiveCompare:b[@"file"]];if(r!=NSOrderedSame)return r;}return self.sortMode==1?[b[@"url"] localizedCaseInsensitiveCompare:a[@"url"]]:[a[@"url"] localizedCaseInsensitiveCompare:b[@"url"]];}];[self.tableView reloadData];
}
-(NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return self.filtered.count;}
-(NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return [NSString stringWithFormat:@"%lu shared APT repositories",(unsigned long)self.filtered.count];}
-(UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)i{
    UITableViewCell *c=[t dequeueReusableCellWithIdentifier:@"source"];if(!c)c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"source"];
    NSDictionary *p=self.filtered[i.row];c.textLabel.text=p[@"name"];c.detailTextLabel.text=p[@"url"];c.imageView.image=[UIImage systemImageNamed:@"shippingbox.circle.fill"];c.imageView.tintColor=UIColor.systemTealColor;c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;
}
-(void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)i{
    NSDictionary *p=self.filtered[i.row];[t deselectRowAtIndexPath:i animated:YES];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:p[@"name"] message:[NSString stringWithFormat:@"%@\n\nSource file: %@\n%@",p[@"url"],p[@"file"],p[@"raw"]] preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"Copy URL" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x){UIPasteboard.generalPasteboard.string=p[@"url"];}]];[a addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];
}
-(void)refresh{NXInstall *op=[NXInstall new];op.originalName=@"Shared APT repositories";op.refreshSources=YES;PresentOperation(self,op);}
@end
@interface NXDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) NXHome *home;
@property (nonatomic, strong) UITabBarController *tabs;
@property (nonatomic, strong) NSURL *pendingFile;
@end
@implementation NXDelegate
-(BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options{
    self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];self.home=[NXHome new];self.tabs=[UITabBarController new];
    NSArray *controllers=@[self.home,[[NXSources alloc]initWithStyle:UITableViewStyleInsetGrouped],[[NXPackages alloc]initWithStyle:UITableViewStyleInsetGrouped]];
    NSArray *names=@[@"Featured",@"Sources",@"Installed"];NSArray *images=@[@"star.fill",@"archivebox",@"shippingbox"];
    NSMutableArray *navs=[NSMutableArray array];for(NSUInteger i=0;i<controllers.count;i++){
        UINavigationController *n=[[UINavigationController alloc]initWithRootViewController:controllers[i]];n.tabBarItem=[[UITabBarItem alloc]initWithTitle:names[i] image:[UIImage systemImageNamed:images[i]] tag:i];[navs addObject:n];
    }
    self.tabs.viewControllers=navs;self.window.rootViewController=self.tabs;[self.window makeKeyAndVisible];
    NSURL *incoming=options[UIApplicationLaunchOptionsURLKey];if(incoming.isFileURL&&[incoming.pathExtension.lowercaseString isEqual:@"deb"])self.pendingFile=incoming;
    return YES;
}
-(BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary *)options{
    if(!url.isFileURL||![[url.pathExtension lowercaseString]isEqual:@"deb"])return NO;
    self.pendingFile=url;[self deliverPendingFile];return YES;
}
-(void)applicationDidBecomeActive:(UIApplication *)app{[self deliverPendingFile];}
-(void)deliverPendingFile{
    if(!self.pendingFile||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
    NSURL *url=self.pendingFile;self.pendingFile=nil;self.tabs.selectedIndex=0;
    dispatch_async(dispatch_get_main_queue(),^{[self.home importURL:url];});
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(NXDelegate.class));}}
#endif
