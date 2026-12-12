#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <roothide.h>
#import <spawn.h>
#import <sys/wait.h>
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>
#import <fcntl.h>
#import <string.h>
#import <stdlib.h>

extern int posix_spawnattr_set_persona_np(posix_spawnattr_t *, uid_t, uint32_t);
extern int posix_spawnattr_set_persona_uid_np(posix_spawnattr_t *, uid_t);
extern int posix_spawnattr_set_persona_gid_np(posix_spawnattr_t *, gid_t);
typedef void (^NXOutput)(NSString *);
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
    if(root && geteuid()!=0){
        output([NSString stringWithFormat:@"Root launch requested (uid=%u, euid=%u)\n",getuid(),geteuid()]);
        rc=posix_spawnattr_set_persona_np(&attr,99,1);
        if(rc)output([NSString stringWithFormat:@"Persona configuration failed: %d\n",rc]);
        if(!rc)rc=posix_spawnattr_set_persona_uid_np(&attr,0);
        if(!rc)rc=posix_spawnattr_set_persona_gid_np(&attr,0);
    }
    NSArray *all=[@[tool.lastPathComponent] arrayByAddingObjectsFromArray:args];
    char **argv=calloc(all.count+1,sizeof(char*));
    for(NSUInteger i=0;i<all.count;i++)argv[i]=strdup([all[i] UTF8String]);
    NSString *path=@"PATH=/usr/bin:/rootfs/usr/bin:/usr/local/bin:/rootfs/usr/local/bin:/bin:/rootfs/bin:/usr/sbin:/rootfs/usr/sbin";
    char *envp[]={(char *)path.UTF8String,"DEBIAN_FRONTEND=noninteractive","LC_ALL=C","LANG=C",NULL};
    pid_t pid=0;
    if(!rc)rc=posix_spawn(&pid,tool.fileSystemRepresentation,&actions,root&&geteuid()!=0?&attr:NULL,argv,envp);
    for(NSUInteger i=0;i<all.count;i++)free(argv[i]); free(argv);
    posix_spawnattr_destroy(&attr);posix_spawn_file_actions_destroy(&actions);close(p[1]);
    if(rc){close(p[0]);output([NSString stringWithFormat:@"Unable to launch %@: %s (%d)\n",tool,strerror(rc),rc]);return 126;}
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
@property (nonatomic, strong) NSExtensionContext *shareContext;
@property BOOL running;
@property BOOL success;
@end
@implementation NXInstall
-(void)viewDidLoad{
    [super viewDidLoad];self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;
    self.title=@"Nexio";
    self.state=Label(@"Install package?",[UIFont preferredFontForTextStyle:UIFontTextStyleTitle1]);self.state.textAlignment=NSTextAlignmentCenter;
    UILabel *filename=Label(self.originalName,[UIFont preferredFontForTextStyle:UIFontTextStyleBody]);filename.textAlignment=NSTextAlignmentCenter;
    self.percent=Label(@"Awaiting confirmation",[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]);self.percent.textAlignment=NSTextAlignmentCenter;
    self.progress=[UIProgressView new];self.progress.progressTintColor=UIColor.systemBlueColor;self.progress.hidden=YES;
    self.logs=[UITextView new];self.logs.editable=NO;self.logs.font=[UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];self.logs.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;self.logs.layer.cornerRadius=14;self.logs.hidden=YES;[self.logs.heightAnchor constraintEqualToConstant:190].active=YES;
    self.transcript=[NSMutableString string];
    self.install=Button(@"Install",self,@selector(start),YES);
    self.closeButton=Button(@"Cancel",self,@selector(close),NO);
    self.logCopyButton=Button(@"Copy Log",self,@selector(copyDiagnosticLog),NO);self.logCopyButton.hidden=YES;
    self.respringButton=Button(@"Respring",self,@selector(respring),YES);self.respringButton.hidden=YES;
    Stack(self,@[self.state,filename,self.progress,self.percent,self.logs,self.install,self.respringButton,self.logCopyButton,self.closeButton]);
}
-(void)append:(NSString *)s{
    [self.transcript appendString:s];self.logs.text=self.transcript;
    if(self.logs.text.length)[self.logs scrollRangeToVisible:NSMakeRange(self.logs.text.length-1,1)];
    if([s hasPrefix:@"pmstatus:"]||[s hasPrefix:@"dlstatus:"]){
        NSArray *parts=[s componentsSeparatedByString:@":"];
        if(parts.count>3){double v=[parts[2] doubleValue];if(v>=0&&v<=100){
            [self.progress setProgress:MAX(self.progress.progress,MIN(.99,v/100.0)) animated:YES];
            self.percent.text=[NSString stringWithFormat:@"%.0f%% · %@",self.progress.progress*100, [s hasPrefix:@"pmstatus:"]?@"Installing":@"Downloading"];
        }}
    }
}
-(void)start{
    if(self.running)return;self.running=YES;self.navigationController.modalInPresentation=YES;
    self.install.hidden=YES;self.closeButton.enabled=NO;self.logs.hidden=NO;self.logCopyButton.hidden=NO;
    self.progress.hidden=NO;self.state.text=@"Preparing package…";self.percent.text=@"Checking package";
    NSURL *file=self.file;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NXOutput log=^(NSString *line){dispatch_async(dispatch_get_main_queue(),^{[self append:line];});};
        log([NSString stringWithFormat:@"Nexio 1.0.0 test 4\nBootstrap: %@\nPackage: %@\n",JB(@"/"),self.originalName]);
        __block NSMutableString *arch=[NSMutableString string];
        int rc=Run(JB(@"/usr/bin/dpkg-deb"),@[@"--field",rootfs(file.path),@"Architecture"],NO,^(NSString *line){[arch appendString:line];log(line);});
        NSString *architecture=[arch stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(rc==0&& ![@[@"iphoneos-arm64e",@"all"] containsObject:architecture]){log(@"Unsupported package architecture for RootHide. No changes made.\n");rc=65;}
        if(rc==0 && ![[NSFileManager defaultManager] fileExistsAtPath:JB(@"/var/lib/dpkg/status")]){log(@"RootHide package database was not found. No changes made.\n");rc=66;}
        if(rc==0){
            dispatch_async(dispatch_get_main_queue(),^{self.state.text=@"Installing…";self.percent.text=@"Waiting for APT status";});
            rc=Run(JB(@"/usr/bin/apt-get"),@[@"-y",@"--no-remove",@"-o",@"Dpkg::Use-Pty=0",@"-o",@"APT::Status-Fd=1",@"install",rootfs(file.path)],YES,log);
        }
        log([NSString stringWithFormat:@"\nExit status: %d\n",rc]);
        dispatch_async(dispatch_get_main_queue(),^{[self finish:rc];});
    });
}
-(void)finish:(int)rc{
    self.running=NO;self.navigationController.modalInPresentation=YES;self.success=rc==0;self.closeButton.enabled=YES;
    UIButtonConfiguration *config=[UIButtonConfiguration tintedButtonConfiguration];config.title=@"Done";self.closeButton.configuration=config;
    self.state.text=self.success?@"Installation complete":@"Installation failed";
    self.state.textColor=self.success?UIColor.systemGreenColor:UIColor.systemRedColor;
    if(self.success){[self.progress setProgress:1 animated:YES];self.percent.text=@"100% · Completed";self.respringButton.hidden=NO;}
    else {self.progress.progressTintColor=UIColor.systemRedColor;self.percent.text=[NSString stringWithFormat:@"Failed · Exit status %d",rc];}
    NSString *dir=[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES) firstObject];
    if(dir){
        dir=[dir stringByAppendingPathComponent:@"Nexio Logs"];[[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *name=[NSString stringWithFormat:@"%@.log",NSUUID.UUID.UUIDString];[self.transcript writeToFile:[dir stringByAppendingPathComponent:name] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
}
-(void)copyDiagnosticLog{UIPasteboard.generalPasteboard.string=self.transcript;}
-(void)close{if(!self.running){[[NSFileManager defaultManager] removeItemAtURL:[self.file URLByDeletingLastPathComponent] error:nil];if(self.shareContext){[self.shareContext completeRequestReturningItems:@[] completionHandler:nil];}else{[self dismissViewControllerAnimated:YES completion:nil];}}}
-(void)respring{
    if(!self.success||self.running)return;self.respringButton.enabled=NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        int rc=Run(JB(@"/usr/bin/sbreload"),@[],YES,^(NSString *s){dispatch_async(dispatch_get_main_queue(),^{[self append:s];});});
        dispatch_async(dispatch_get_main_queue(),^{if(rc){[self append:[NSString stringWithFormat:@"Respring failed: %d\n",rc]];self.respringButton.enabled=YES;}});
    });
}
@end

@interface NXHome : UIViewController <UIDocumentPickerDelegate>
-(void)importURL:(NSURL *)url;
@end
@implementation NXHome
-(void)viewDidLoad{
    [super viewDidLoad];self.title=@"Featured";self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;
    UILabel *title=Label(@"Nexio",[UIFont preferredFontForTextStyle:UIFontTextStyleLargeTitle]);title.font=[UIFont boldSystemFontOfSize:38];
    UILabel *sub=Label(@"Your RootHide package manager\nFourth device-test build",[UIFont preferredFontForTextStyle:UIFontTextStyleTitle2]);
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
@interface NXPackages : UITableViewController <UISearchResultsUpdating>
@property (nonatomic, strong) NSArray *all;
@property (nonatomic, strong) NSArray *filtered;
@end
@implementation NXPackages
-(void)viewDidLoad{[super viewDidLoad];self.title=@"Packages";UISearchController *s=[[UISearchController alloc]initWithSearchResultsController:nil];s.searchResultsUpdater=self;s.obscuresBackgroundDuringPresentation=NO;self.navigationItem.searchController=s;self.definesPresentationContext=YES;}
-(void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];self.all=Installed();[self updateSearchResultsForSearchController:self.navigationItem.searchController];}
-(void)updateSearchResultsForSearchController:(UISearchController *)s{
    NSString *q=s.searchBar.text?:@"";self.filtered=q.length?[self.all filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *d, NSDictionary *bindings){return [(d[@"Name"]?:d[@"Package"]) localizedCaseInsensitiveContainsString:q]||[d[@"Package"] localizedCaseInsensitiveContainsString:q];}]]:self.all;[self.tableView reloadData];
}
-(NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return self.filtered.count;}
-(UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)i{
    UITableViewCell *c=[t dequeueReusableCellWithIdentifier:@"package"];if(!c)c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"package"];
    NSDictionary *p=self.filtered[i.row];c.textLabel.text=p[@"Name"]?:p[@"Package"];c.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@",p[@"Package"],p[@"Version"]?:@""];c.imageView.image=[UIImage systemImageNamed:@"shippingbox"];return c;
}
@end
@interface NXSources : UIViewController
@end
@implementation NXSources
-(void)viewDidLoad{
    [super viewDidLoad];self.title=@"Sources";self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;
    NSMutableString *sources=[NSMutableString string];NSString *base=JB(@"/etc/apt");
    NSMutableArray *files=[NSMutableArray arrayWithObject:[base stringByAppendingPathComponent:@"sources.list"]];
    NSString *folder=[base stringByAppendingPathComponent:@"sources.list.d"];
    for(NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil])if([@[@"list",@"sources"] containsObject:f.pathExtension])[files addObject:[folder stringByAppendingPathComponent:f]];
    for(NSString *f in files){NSString *s=[NSString stringWithContentsOfFile:f encoding:NSUTF8StringEncoding error:nil];if(s.length)[sources appendFormat:@"%@\n%@\n\n",f.lastPathComponent,s];}
    UITextView *v=[UITextView new];v.editable=NO;v.font=[UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];v.text=sources.length?sources:@"No readable APT sources found.";[v.heightAnchor constraintEqualToConstant:430].active=YES;
    Stack(self,@[Label(@"Shared APT sources (read-only in test 1)",[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]),v]);
}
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
    NSArray *controllers=@[self.home,[NXSources new],[[NXPackages alloc]initWithStyle:UITableViewStyleInsetGrouped]];
    NSArray *names=@[@"Featured",@"Sources",@"Packages"];NSArray *images=@[@"star.fill",@"archivebox",@"shippingbox"];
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
#if NX_SHARE_EXTENSION
@interface NXShareController : UIViewController
@property (nonatomic, strong) UILabel *status;
@property BOOL started;
@end
@implementation NXShareController
-(void)viewDidLoad{
    [super viewDidLoad];self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;
    NSLog(@"NexioShare: viewDidLoad");
    self.status=Label(@"Preparing DEB…",[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]);
    Stack(self,@[self.status,Button(@"Copy Log",self,@selector(copyStartupLog),NO),Button(@"Cancel",self,@selector(cancel),NO)]);
}
-(void)viewDidAppear:(BOOL)animated{
    [super viewDidAppear:animated];if(self.started)return;self.started=YES;
    for(NSExtensionItem *item in self.extensionContext.inputItems){
        for(NSItemProvider *provider in item.attachments){
            NSString *type=nil;
            for(NSString *t in provider.registeredTypeIdentifiers){
                if([t isEqual:@"org.debian.deb"]||[t isEqual:@"com.saurik.debian-package"]){type=t;break;}
                if(!type&&([t isEqual:@"public.file-url"]||[t isEqual:@"public.data"]||[t hasPrefix:@"dyn."]))type=t;
            }
            if(!type)continue;
            NSLog(@"NexioShare: attachment types %@",provider.registeredTypeIdentifiers);
            [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url,NSError *err){
                if(!url){dispatch_async(dispatch_get_main_queue(),^{[self fail:err.localizedDescription?:@"No file provided."];});return;}
                NSString *name=provider.suggestedName?:url.lastPathComponent;
                if(![name.lowercaseString hasSuffix:@".deb"]&&[url.pathExtension.lowercaseString isEqual:@"deb"])name=url.lastPathComponent;
                if(![name.lowercaseString hasSuffix:@".deb"]&&![type isEqual:@"org.debian.deb"]&&![type isEqual:@"com.saurik.debian-package"]){dispatch_async(dispatch_get_main_queue(),^{[self fail:@"Select a Debian .deb file."];});return;}
                NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
                NSError *e=nil;NSFileManager *fm=NSFileManager.defaultManager;
                BOOL ok=[fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:&e];
                NSURL *dest=[NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"package.deb"]];
                if(ok)ok=[fm copyItemAtURL:url toURL:dest error:&e];
                dispatch_async(dispatch_get_main_queue(),^{
                    if(!ok){[self fail:e.localizedDescription?:@"Unable to copy file."];return;}
                    NXInstall *vc=[NXInstall new];vc.file=dest;vc.originalName=name;vc.shareContext=self.extensionContext;
                    [self addChildViewController:vc];vc.view.frame=self.view.bounds;vc.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
                    [self.view addSubview:vc.view];[vc didMoveToParentViewController:self];
                });
            }];
            return;
        }
    }
    [self fail:@"No supported DEB attachment was supplied."];
}
-(void)fail:(NSString *)error{self.status.text=error;NSLog(@"NexioShare: %@",error);}
-(void)copyStartupLog{UIPasteboard.generalPasteboard.string=self.status.text;}
-(void)cancel{[self.extensionContext completeRequestReturningItems:@[] completionHandler:nil];}
@end
// The extension executable enters through _NSExtensionMain (linker entry point).
#else
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(NXDelegate.class));}}
#endif
