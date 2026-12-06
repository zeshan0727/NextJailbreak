#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <math.h>
#import "../Shared.h"
static id NLCGet(id obj, NSString *key) {
    @try { return [obj valueForKey:key]; } @catch (__unused NSException *e) { return nil; }
}
static NSArray *NLCSorted(NSArray *a) {
    return [a sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
        return [x[@"name"] localizedCaseInsensitiveCompare:y[@"name"]];
    }];
}
static NSArray *NLCApps(void) {
    Class cls=NSClassFromString(@"LSApplicationWorkspace");
    if (!cls) { dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices",RTLD_LAZY); cls=NSClassFromString(@"LSApplicationWorkspace"); }
    SEL ws=NSSelectorFromString(@"defaultWorkspace"), all=NSSelectorFromString(@"allApplications");
    if (![cls respondsToSelector:ws]) return @[];
    id workspace=((id(*)(id,SEL))objc_msgSend)(cls,ws);
    if (![workspace respondsToSelector:all]) return @[];
    NSArray *apps=((id(*)(id,SEL))objc_msgSend)(workspace,all);
    NSMutableArray *out=[NSMutableArray array]; NSMutableSet *seen=[NSMutableSet set];
    for(id p in apps) {
        NSString *bid=NLCGet(p,@"applicationIdentifier") ?: NLCGet(p,@"bundleIdentifier");
        NSURL *url=NLCGet(p,@"bundleURL");
        if(![bid isKindOfClass:NSString.class] || ![url isKindOfClass:NSURL.class] || [seen containsObject:bid]) continue;
        if([bid isEqualToString:@"com.nextjailbreak.nextlogcollector.app"]) continue;
        NSBundle *b=[NSBundle bundleWithURL:url];
        NSString *exe=b.executablePath; if(!exe.length || ![url.pathExtension.lowercaseString isEqual:@"app"]) continue;
        id tags=NLCGet(p,@"appTags"); if([tags respondsToSelector:@selector(containsObject:)] && [tags containsObject:@"hidden"])continue;
        NSString *type=NLCGet(p,@"applicationType"); if([type isEqual:@"PluginKitPlugin"])continue;
        id hidden=NLCGet(p,@"isHidden"); if([hidden respondsToSelector:@selector(boolValue)] && [hidden boolValue])continue;
        NSString *name=NLCGet(p,@"localizedName"); if(![name isKindOfClass:NSString.class] || !name.length) name=bid;
        [seen addObject:bid];
        NSMutableArray *extensions=[NSMutableArray array];
        NSString *plugins=[url.path stringByAppendingPathComponent:@"PlugIns"];
        for(NSString *leaf in [NSFileManager.defaultManager contentsOfDirectoryAtPath:plugins error:nil]){
            if(![leaf.pathExtension.lowercaseString isEqual:@"appex"])continue;
            NSBundle *ext=[NSBundle bundleWithPath:[plugins stringByAppendingPathComponent:leaf]];
            if(ext.executablePath.length && ext.bundleIdentifier.length)
                [extensions addObject:@{@"path":ext.executablePath,@"id":ext.bundleIdentifier,@"image":ext.executablePath.lastPathComponent}];
            if(extensions.count>=32)break;
        }
        [out addObject:@{@"name":name,@"kind":@"app",@"id":bid,@"path":exe,@"image":exe.lastPathComponent,@"extensions":extensions}];
    }
    return NLCSorted(out);
}
static NSArray *NLCHosts(NSString *path,NSArray *apps) {
    NSDictionary *plist=[NSDictionary dictionaryWithContentsOfFile:[path.stringByDeletingPathExtension stringByAppendingPathExtension:@"plist"]];
    id filter=plist[@"Filter"];
    if(![filter isKindOfClass:NSDictionary.class])filter=@{};
    NSMutableOrderedSet *hosts=[NSMutableOrderedSet orderedSet];
    id bundles=filter[@"Bundles"], execs=filter[@"Executables"];
    if([bundles isKindOfClass:NSArray.class]){
        for(id b in bundles){
            if(![b isKindOfClass:NSString.class])continue;
            if([b isEqual:@"com.apple.springboard"])[hosts addObject:@"SpringBoard"];
            if([b isEqual:@"com.apple.Preferences"])[hosts addObject:@"Preferences"];
            for(NSDictionary *a in apps)if([a[@"id"] isEqual:b] && [a[@"image"] length])[hosts addObject:a[@"image"]];
        }
    }
    if([execs isKindOfClass:NSArray.class]){
        for(id e in execs)if([e isKindOfClass:NSString.class] && [e length] && [e length]<100)[hosts addObject:[e lastPathComponent]];
    }
    return hosts.array;
}
static NSDictionary *NLCPackageNames(NSString *db) {
    NSString *status=[NSString stringWithContentsOfFile:[db stringByAppendingPathComponent:@"status"] encoding:NSUTF8StringEncoding error:nil];
    NSMutableDictionary *out=[NSMutableDictionary dictionary];
    for(NSString *paragraph in [status componentsSeparatedByString:@"\n\n"]){
        NSString *pkg=nil,*name=nil,*state=nil,*version=nil;
        for(NSString *line in [paragraph componentsSeparatedByString:@"\n"]){
            if([line hasPrefix:@"Package: "])pkg=[line substringFromIndex:9];
            else if([line hasPrefix:@"Name: "])name=[line substringFromIndex:6];
            else if([line hasPrefix:@"Status: "])state=[line substringFromIndex:8];
            else if([line hasPrefix:@"Version: "])version=[line substringFromIndex:9];
        }
        if(pkg.length && [state hasSuffix:@" installed"])out[pkg]=@{@"name":name.length?name:pkg,@"version":version?:@""};
    }
    return out;
}
static NSArray *NLCTweaks(void) {
    NSFileManager *fm=NSFileManager.defaultManager;
    NSMutableDictionary *components=[NSMutableDictionary dictionary];
    NSArray *apps=NLCApps();
    for(NSString *dir in @[jbroot(@"/Library/MobileSubstrate/DynamicLibraries"),jbroot(@"/usr/lib/TweakInject"),jbroot(@"/Library/TweakInject")]){
        for(NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil]){
            if(![f.pathExtension.lowercaseString isEqual:@"dylib"] || components[f] || [f isEqual:@"NextLogOverlay.dylib"])continue;
            NSString *path=[dir stringByAppendingPathComponent:f];
            components[f]=@{@"name":f.stringByDeletingPathExtension,@"image":f,@"path":path,@"hosts":NLCHosts(path,apps)};
        }
    }
    NSMutableDictionary *groups=[NSMutableDictionary dictionary];
    NSMutableDictionary *owners=[NSMutableDictionary dictionary];
    NSMutableDictionary *metadata=[NSMutableDictionary dictionary];
    NSMutableDictionary *aliases=[NSMutableDictionary dictionary];
    for(NSString *db in @[jbroot(@"/var/lib/dpkg"),jbroot(@"/Library/dpkg")]){
        NSString *info=[db stringByAppendingPathComponent:@"info"];
        NSDictionary *names=NLCPackageNames(db); [metadata addEntriesFromDictionary:names];
        for(NSString *file in [fm contentsOfDirectoryAtPath:info error:nil]){
            if(![file hasSuffix:@".list"])continue;
            NSString *pkg=file.stringByDeletingPathExtension;
            NSString *base=[[pkg componentsSeparatedByString:@":"] firstObject];
            if(!names[base])continue;
            NSString *list=[NSString stringWithContentsOfFile:[info stringByAppendingPathComponent:file] encoding:NSUTF8StringEncoding error:nil];
            for(NSString *line in [list componentsSeparatedByString:@"\n"]){
                NSString *leaf=line.lastPathComponent;
                if(components[leaf] && ([line containsString:@"/DynamicLibraries/"] || [line containsString:@"/TweakInject/"])){
                    NSString *previous=owners[leaf];
                    if(!previous)owners[leaf]=base; else if(![previous isEqual:base])owners[leaf]=@"";
                }
                if([line containsString:@"/PreferenceBundles/"] && [leaf hasSuffix:@".bundle"]){
                    if(!aliases[base])aliases[base]=[NSMutableOrderedSet orderedSet];
                    [aliases[base] addObject:leaf.stringByDeletingPathExtension];
                }
            }
        }
    }
    for(NSString *leaf in components){
        NSString *pkg=owners[leaf]; if(!pkg.length)pkg=[@"unowned:" stringByAppendingString:leaf];
        if(!groups[pkg])groups[pkg]=[NSMutableArray array];
        [groups[pkg] addObject:components[leaf]];
    }
    NSMutableArray *out=[NSMutableArray array];
    for(NSString *pkg in groups){
        NSArray *parts=NLCSorted(groups[pkg]); NSDictionary *first=parts.firstObject;
        NSMutableOrderedSet *hosts=[NSMutableOrderedSet orderedSet];
        NSMutableArray *runtime=[NSMutableArray array],*prefs=[NSMutableArray array];
        for(NSDictionary *p in parts){
            NSArray *h=p[@"hosts"]; [hosts addObjectsFromArray:h];
            if(h.count==1 && [h containsObject:@"Preferences"])[prefs addObject:p];else [runtime addObject:p];
        }
        // Put runtime hosts first; retain preferences as a separate selectable scope.
        NSMutableOrderedSet *ordered=[NSMutableOrderedSet orderedSet];
        for(NSDictionary *p in runtime)[ordered addObjectsFromArray:p[@"hosts"]];
        [ordered addObjectsFromArray:hosts.array];
        NSString *name=metadata[pkg][@"name"]?:first[@"name"];
        NSArray *extra=[aliases[pkg] array]?:@[];
        [out addObject:@{@"name":name,@"kind":@"tweak",@"id":pkg,@"image":first[@"image"],@"path":first[@"path"],@"hosts":ordered.array,@"components":parts,@"aliases":extra,@"version":metadata[pkg][@"version"]?:@"",@"runtimeCount":@(runtime.count),@"prefsCount":@(prefs.count)}];
    }
    return NLCSorted(out);
}
@interface NLCDetail : UIViewController <UIDocumentPickerDelegate>
@property(nonatomic,copy) NSString *file;
@property(nonatomic,strong) NSURL *stagedFile;
@end
@implementation NLCDetail
- (void)viewDidLoad {
    [super viewDidLoad]; self.view.backgroundColor=UIColor.systemBackgroundColor;
    UITextView *v=[[UITextView alloc] initWithFrame:CGRectZero]; v.translatesAutoresizingMaskIntoConstraints=NO;
    v.editable=NO; v.font=[UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    NSData *data=[NSData dataWithContentsOfFile:self.file];
    v.text=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"Unable to read this log.";
    [self.view addSubview:v]; UILayoutGuide *g=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[v.topAnchor constraintEqualToAnchor:g.topAnchor],[v.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],[v.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],[v.trailingAnchor constraintEqualToAnchor:g.trailingAnchor]]];
    self.navigationItem.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeNever;
    v.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"Export" style:UIBarButtonItemStylePlain target:self action:@selector(share:)];
    if([self.file.pathExtension isEqual:@"log"])self.navigationItem.rightBarButtonItems=@[self.navigationItem.rightBarButtonItem,[[UIBarButtonItem alloc]initWithTitle:@"Crashes" style:UIBarButtonItemStylePlain target:self action:@selector(relatedCrashes)]];
}
- (void)relatedCrashes {
    // Read only report metadata for the explicitly selected session target or host.
    NSFileHandle *h=[NSFileHandle fileHandleForReadingAtPath:self.file];
    NSData *head=[h readDataOfLength:8192];[h closeFile];
    NSString *header=[[NSString alloc]initWithData:head encoding:NSUTF8StringEncoding];
    NSMutableOrderedSet *processes=[NSMutableOrderedSet orderedSet];
    NSDate *started=nil;
    NSDateFormatter *fmt=[NSDateFormatter new];fmt.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];fmt.dateFormat=@"yyyy-MM-dd HH:mm:ss Z";
    for(NSString *line in [header componentsSeparatedByString:@"\n"]){
        if([line hasPrefix:@"Started: "])started=[fmt dateFromString:[line substringFromIndex:9]];
        if([line hasPrefix:@"Executable: "])[processes addObject:[[line substringFromIndex:12] lastPathComponent]];
        if([line hasPrefix:@"Extension executable: "])[processes addObject:[[line substringFromIndex:22] lastPathComponent]];
        if([line hasPrefix:@"Host context: "]){
            NSString *host=[[[line substringFromIndex:14] componentsSeparatedByString:@";"] firstObject];
            for(NSString *part in [host componentsSeparatedByString:@", "])if(part.length && ![part isEqual:@"off"])[processes addObject:part];
        }
        if([line hasPrefix:@"Target: "] && [line hasSuffix:@" (app)"])[processes addObject:[[line substringFromIndex:8] stringByReplacingOccurrencesOfString:@" (app)" withString:@""]];
        if([line hasPrefix:@"[collector"])break;
    }
    if(!processes.count || !started){[self notice:@"No report scope" message:@"Use a new 0.1.6 session with an app or selected tweak host."];return;}
    // Search a small session-time window, using file metadata before opening any report.
    NSDate *end=[NSDate dateWithTimeInterval:20*60 sinceDate:started];
    NSFileManager *fm=NSFileManager.defaultManager;
    NSMutableArray *hits=[NSMutableArray array];NSMutableSet *seen=[NSMutableSet set];
    for(NSString *dir in @[@"/var/mobile/Library/Logs/CrashReporter",@"/var/mobile/Library/Logs/CrashReporter/Retired",jbroot(@"/var/mobile/Library/Logs/CrashReporter"),jbroot(@"/var/mobile/Library/Logs/CrashReporter/Retired")]){
        for(NSString *leaf in [fm contentsOfDirectoryAtPath:dir error:nil]){
            if(![@[@"ips",@"crash"] containsObject:leaf.pathExtension.lowercaseString]||[seen containsObject:leaf])continue;
            BOOL match=NO;for(NSString *p in processes)if([leaf hasPrefix:[p stringByAppendingString:@"-"]]){match=YES;break;}
            if(!match)continue;
            NSString *path=[dir stringByAppendingPathComponent:leaf];NSDictionary *attrs=[fm attributesOfItemAtPath:path error:nil];
            NSDate *date=attrs[NSFileModificationDate];if(!date || [date timeIntervalSinceDate:started]<-60 || [date compare:end]==NSOrderedDescending || ![attrs[NSFileType] isEqual:NSFileTypeRegular])continue;
            if([attrs[NSFileSize] unsignedLongLongValue]>12*1024*1024)continue;
            [hits addObject:@{@"path":path,@"date":date}];[seen addObject:leaf];
        }
    }
    [hits sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"date" ascending:NO]]];
    if(!hits.count){[self notice:@"No matching reports" message:@"No accessible crash report for this target and session window. A crash may not generate a report immediately."];return;}
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Related crash reports" message:@"Matched by process filename and session time, not confirmed cause. Review before export." preferredStyle:UIAlertControllerStyleAlert];
    for(NSDictionary *hit in [hits subarrayWithRange:NSMakeRange(0,MIN(hits.count,10))]){
        NSString *path=hit[@"path"];
        [a addAction:[UIAlertAction actionWithTitle:path.lastPathComponent style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *act){NLCDetail *detail=[NLCDetail new];detail.file=path;detail.title=@"Crash report";[self.navigationController pushViewController:detail animated:YES];}]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];
}
- (void)notice:(NSString *)title message:(NSString *)message {
    UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)share:(id)sender {
    // Avoid UIActivityViewController entirely: iOS 16 ShareSheet icon rendering
    // crashed in CoreImage via UIAirDropActivity/SnowBoardBase on the test device.
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Export log" message:@"Save the original diagnostic file to Files or copy its text. Review for sensitive information before sharing." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Save to Files" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){[self exportFile];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Copy full log" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){[self copyLog];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)copyLog {
    NSError *error=nil;
    NSString *text=[NSString stringWithContentsOfFile:self.file encoding:NSUTF8StringEncoding error:&error];
    if(!text){[self notice:@"Copy failed" message:error.localizedDescription?:@"Unable to read log."];return;}
    // Explicit user action; keep clipboard local to this device and time-limited.
    [UIPasteboard.generalPasteboard setItems:@[@{@"public.utf8-plain-text":text}] options:@{UIPasteboardOptionLocalOnly:@YES,UIPasteboardOptionExpirationDate:[NSDate dateWithTimeIntervalSinceNow:1800]}];
    [self notice:@"Log copied" message:@"Paste the complete log into ChatGPT or a text editor. The clipboard expires after 30 minutes."];
}
- (void)clearStage {
    if(self.stagedFile){
        [NSFileManager.defaultManager removeItemAtURL:[self.stagedFile URLByDeletingLastPathComponent] error:nil];
        self.stagedFile=nil;
    }
}
- (void)exportFile {
    [self clearStage];
    NSFileManager *fm=NSFileManager.defaultManager;
    NSError *error=nil;
    NSURL *dir=[[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES] URLByAppendingPathComponent:[NSString stringWithFormat:@"NextLogExport-%@",NSUUID.UUID.UUIDString] isDirectory:YES];
    if(![fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:&error]){
        [self notice:@"Export failed" message:error.localizedDescription?:@"Temporary storage is unavailable. Use Copy full log instead."];return;
    }
    NSURL *dest=[dir URLByAppendingPathComponent:self.file.lastPathComponent];
    if(![fm copyItemAtURL:[NSURL fileURLWithPath:self.file] toURL:dest error:&error]){
        [fm removeItemAtURL:dir error:nil];
        [self notice:@"Export failed" message:error.localizedDescription?:@"Unable to prepare the log."];return;
    }
    self.stagedFile=dest;
    UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc] initForExportingURLs:@[dest] asCopy:YES];
    picker.delegate=self; picker.modalPresentationStyle=UIModalPresentationFormSheet;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self clearStage];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { [self clearStage]; }

@end
@interface NLCList : UITableViewController <UISearchResultsUpdating>
@property(nonatomic) NSInteger mode;
@property(nonatomic,strong) NSArray<NSDictionary *> *items;
@property(nonatomic,strong) NSArray<NSDictionary *> *shown;
@property(nonatomic,strong) UISearchController *search;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,strong) NSTimer *timer;
@end
@implementation NLCList
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@[@"Apps",@"Tweaks",@"Saved"][self.mode];
    self.navigationController.navigationBar.prefersLargeTitles=YES;
    self.search=[[UISearchController alloc] initWithSearchResultsController:nil];
    self.search.obscuresBackgroundDuringPresentation=NO; self.search.searchResultsUpdater=self;
    self.navigationItem.searchController=self.search; self.navigationItem.hidesSearchBarWhenScrolling=NO;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reloadItems)];
    self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"Stop" style:UIBarButtonItemStylePlain target:self action:@selector(stop)];
    self.status=[[UILabel alloc] initWithFrame:CGRectMake(0,0,320,104)];
    self.status.numberOfLines=4; self.status.textAlignment=NSTextAlignmentCenter; self.status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; self.status.textColor=UIColor.secondaryLabelColor; self.tableView.tableHeaderView=self.status;
    self.tableView.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated]; [self reloadItems]; [self updateStatus];
    self.timer=[NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(updateStatus) userInfo:nil repeats:YES];
}
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [self.timer invalidate]; self.timer=nil; }
- (void)updateStatus {
    NSDictionary *s=NLCRead(@"state.plist"); double t=[s[@"heartbeat"] doubleValue];
    BOOL fresh=t>0 && fabs(NSDate.date.timeIntervalSince1970-t)<5;
    NSString *state=fresh?(s[@"status"] ?: @"Ready"):@"Overlay not responding • respring after installation";
    self.status.text=[NSString stringWithFormat:@"NEXT JAILBREAK · NEXT LOG COLLECTOR\n%@\n%@",state,self.mode==2?@"Local files only • tap to view or share":@"Select your own development target to capture"];
}
- (void)reloadItems {
    if(self.mode==0) self.items=NLCApps();
    else if(self.mode==1) self.items=NLCTweaks();
    else {
        NSMutableArray *a=[NSMutableArray array];
        for(NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:NLCPath(@"Saved") error:nil]) {
            if(![f.pathExtension isEqual:@"log"]) continue;
            NSString *p=[NLCPath(@"Saved") stringByAppendingPathComponent:f];
            NSDictionary *att=[NSFileManager.defaultManager attributesOfItemAtPath:p error:nil];
            [a addObject:@{@"name":f,@"path":p,@"bytes":att[NSFileSize]?:@0,@"date":att[NSFileModificationDate]?:NSDate.distantPast}];
        }
        self.items=[a sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"date" ascending:NO]]];
    }
    [self updateSearchResultsForSearchController:self.search];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)s {
    NSString *q=s.searchBar.text;
    if(!q.length) self.shown=self.items;
    else self.shown=[self.items filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *v, NSDictionary *bindings){ if([v[@"name"] localizedCaseInsensitiveContainsString:q] || [v[@"id"] localizedCaseInsensitiveContainsString:q])return YES; for(NSDictionary *p in v[@"components"])if([p[@"name"] localizedCaseInsensitiveContainsString:q])return YES; return NO; }]];
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.shown.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c=[t dequeueReusableCellWithIdentifier:@"row"];
    if(!c)c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"row"];
    NSDictionary *v=self.shown[p.row]; c.textLabel.text=v[@"name"]; c.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; c.detailTextLabel.text=self.mode==2?[NSByteCountFormatter stringFromByteCount:[v[@"bytes"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile]:v[@"id"]; if(self.mode==1)c.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@ runtime / %@ prefs · %@",v[@"version"]?:@"",v[@"runtimeCount"]?:@0,v[@"prefsCount"]?:@0,[v[@"hosts"] componentsJoinedByString:@", "]]; c.detailTextLabel.textColor=UIColor.secondaryLabelColor; c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    c.imageView.image=[UIImage systemImageNamed:@[@"app",@"puzzlepiece.extension",@"doc.text"][self.mode]]; c.imageView.tintColor=UIColor.systemTealColor; return c;
}
- (void)alert:(NSString *)text { UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Next Log Collector" message:text preferredStyle:UIAlertControllerStyleAlert]; [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]]; [self presentViewController:a animated:YES completion:nil]; }
- (void)startTarget:(NSDictionary *)v mode:(NSString *)mode hosts:(NSArray *)hosts {
    NSMutableDictionary *target=[v mutableCopy];
    target[@"captureMode"]=mode;
    if(hosts.count){target[@"captureHosts"]=hosts;target[@"host"]=[hosts componentsJoinedByString:@", "];}
    if(!NLCCommand(@{@"action":@"start",@"target":target}))[self alert:@"Cannot write capture request. Check RootHide storage access."];
    else [self updateStatus];
}
- (void)chooseRuntimeScope:(NSDictionary *)v {
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Runtime UI diagnostics" message:@"Read-only snapshots of SpringBoard views, sampled during this session. Choose a scope. Target-owned classes or implementations can be identified when their image metadata is available; Control Center scope prioritizes modules, sliders and rendering backgrounds. Native views are context, not proof of tweak ownership. No text or screenshots are collected." preferredStyle:UIAlertControllerStyleAlert];
    for(NSArray *choice in @[@[@"Target-owned views",@"owned"],@[@"Control Center layout",@"controlcenter"]]){
        [a addAction:[UIAlertAction actionWithTitle:choice[0] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
            NSMutableDictionary *target=[v mutableCopy];target[@"runtimeScope"]=choice[1];
            [self startTarget:target mode:@"runtime" hosts:@[@"SpringBoard"]];
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES]; NSDictionary *v=self.shown[p.row];
    if(self.mode==2){NLCDetail *d=[NLCDetail new];d.file=v[@"path"];d.title=@"Session log";[self.navigationController pushViewController:d animated:YES];return;}
    BOOL tweak=[v[@"kind"] isEqual:@"tweak"];
    NSArray *hosts=[v[@"hosts"] isKindOfClass:NSArray.class]?v[@"hosts"]:@[];
    NSString *message=tweak?(hosts.count?[NSString stringWithFormat:@"Automatic capture matches this package and its detected injection hosts: %@. Host activity is labeled separately.",[hosts componentsJoinedByString:@", "]]:@"No injection host detected. Automatic capture matches package images and tags only. Choose a host manually if needed."):@"Capture the selected app and its bundled extensions. All logs emitted inside those processes are included and labeled.";
    UIAlertController *a=[UIAlertController alertControllerWithTitle:v[@"name"] message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Start capture (automatic)" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){[self startTarget:v mode:@"automatic" hosts:tweak?hosts:@[]];}]];
    if(tweak){
        if([hosts containsObject:@"SpringBoard"] || !hosts.count){
            [a addAction:[UIAlertAction actionWithTitle:@"Runtime UI diagnostics (SpringBoard)" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self chooseRuntimeScope:v];});
            }]];
        }
        [a addAction:[UIAlertAction actionWithTitle:@"Tweak only" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){[self startTarget:v mode:@"direct" hosts:@[]];}]];
        [a addAction:[UIAlertAction actionWithTitle:@"Compatibility • choose host" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self chooseHost:v mode:@"compatibility"];});}]];
        [a addAction:[UIAlertAction actionWithTitle:@"Focused • choose host" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self chooseHost:v mode:@"focused"];});}]];
        [a addAction:[UIAlertAction actionWithTitle:@"Advanced • choose host" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self chooseHost:v mode:@"advanced"];});}]];
    }else{
        [a addAction:[UIAlertAction actionWithTitle:@"Standard app capture" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){[self startTarget:v mode:@"direct" hosts:@[]];}]];
        [a addAction:[UIAlertAction actionWithTitle:@"Advanced diagnostics" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){[self startTarget:v mode:@"advanced" hosts:@[]];}]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)chooseHost:(NSDictionary *)v mode:(NSString *)mode {
    NSMutableOrderedSet *hosts=[NSMutableOrderedSet orderedSetWithArray:@[@"SpringBoard",@"Preferences"]];
    if([v[@"hosts"] isKindOfClass:NSArray.class])[hosts addObjectsFromArray:v[@"hosts"]];
    UIAlertController *picker=[UIAlertController alertControllerWithTitle:([mode isEqual:@"advanced"]?@"Advanced diagnostics":([mode isEqual:@"compatibility"]?@"Compatibility capture":@"Focused capture")) message:@"Choose SpringBoard for Control Center, Home Screen and notifications; choose Preferences for Settings. Detected hosts are also listed." preferredStyle:UIAlertControllerStyleAlert];
    for(NSString *host in hosts){
        [picker addAction:[UIAlertAction actionWithTitle:host style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
            NSMutableDictionary *target=[v mutableCopy]; target[@"host"]=host; target[@"captureMode"]=mode;
            if(!NLCCommand(@{@"action":@"start",@"target":target}))[self alert:@"Cannot write capture request."];
            else [self updateStatus];
        }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)stop { if(!NLCCommand(@{@"action":@"stop"})) [self alert:@"Could not send stop request."]; else [self updateStatus]; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p { return self.mode==2; }
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)e forRowAtIndexPath:(NSIndexPath *)p {
    if(self.mode==2 && e==UITableViewCellEditingStyleDelete) { NSError *err=nil; if(![NSFileManager.defaultManager removeItemAtPath:self.shown[p.row][@"path"] error:&err]) [self alert:err.localizedDescription]; [self reloadItems]; }
}
@end
@interface NLCApp : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation NLCApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    NLCPrepare();
    UITabBarController *tabs=[UITabBarController new]; NSMutableArray *controllers=[NSMutableArray array];
    for(NSInteger i=0;i<3;i++){
        NLCList *v=[[NLCList alloc] initWithStyle:UITableViewStyleInsetGrouped]; v.mode=i;
        UINavigationController *n=[[UINavigationController alloc]initWithRootViewController:v];
        n.tabBarItem=[[UITabBarItem alloc]initWithTitle:@[@"Apps",@"Tweaks",@"Saved"][i] image:[UIImage systemImageNamed:@[@"square.grid.2x2",@"puzzlepiece.extension",@"folder"][i]] tag:i];
        [controllers addObject:n];
    }
    tabs.viewControllers=controllers; tabs.tabBar.tintColor=UIColor.systemTealColor;
    tabs.view.tintColor=UIColor.systemTealColor;
    self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds]; self.window.rootViewController=tabs; [self.window makeKeyAndVisible]; return YES;
}
@end
int main(int argc,char **argv) { @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(NLCApp.class)); } }
