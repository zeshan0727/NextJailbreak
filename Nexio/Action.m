#define NX_ACTION 1
#import "main.m"

@interface NXActionController : UIViewController
@property(nonatomic,strong) UILabel *message;
@property(nonatomic,strong) NSMutableString *startupLog;
@property(nonatomic,strong) NXInstall *installer;
@property BOOL requested;
@property BOOL cancelled;
@end

@implementation NXActionController
-(void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;
    self.preferredContentSize=CGSizeMake(360,600);
    self.startupLog=[NSMutableString string];
    [self record:@"Nexio Action extension started (test 10)"];
    UILabel *title=Label(@"Nexio Installer",[UIFont preferredFontForTextStyle:UIFontTextStyleTitle1]);
    title.font=[UIFont boldSystemFontOfSize:26];
    self.message=Label(@"Reading shared package…",[UIFont preferredFontForTextStyle:UIFontTextStyleBody]);
    Stack(self,@[title,self.message,Button(@"Copy Log",self,@selector(copyStartupLog),NO),Button(@"Cancel",self,@selector(cancel),NO)]);
}
-(void)record:(NSString *)message {
    [self.startupLog appendFormat:@"%@\n",message?:@""];
    NSLog(@"NexioAction: %@",message);
}
-(void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if(self.requested)return;self.requested=YES;
    NSItemProvider *selected=nil;
    for(NSExtensionItem *item in self.extensionContext.inputItems){
        for(NSItemProvider *provider in item.attachments){
            [self record:[NSString stringWithFormat:@"Provider: %@",provider.registeredTypeIdentifiers]];
            for(NSString *candidate in @[@"org.debian.deb-archive",@"org.debian.deb",@"com.saurik.debian-package",@"public.file-url",@"public.data"]){
                if([provider hasItemConformingToTypeIdentifier:candidate]){selected=provider;break;}
            }
            if(!selected)for(NSString *candidate in provider.registeredTypeIdentifiers){if([candidate hasPrefix:@"dyn."]){selected=provider;break;}}
            if(selected)break;
        }if(selected)break;
    }
    if(!selected){[self fail:@"No shared file was supplied."];return;}
    NSMutableArray *attempts=[NSMutableArray array];
    // Exact package UTI first. A public.file-url representation is a URL, not archive bytes.
    NSArray *registered=selected.registeredTypeIdentifiers;
    for(NSString *type in @[@"org.debian.deb-archive",@"org.debian.deb",@"com.saurik.debian-package"]){
        if([registered containsObject:type])[attempts addObject:@{@"mode":@"file",@"type":type}];
    }
    if([selected hasItemConformingToTypeIdentifier:@"public.file-url"])[attempts addObject:@{@"mode":@"url",@"type":@"public.file-url"}];
    for(NSString *type in registered){
        if([type hasPrefix:@"dyn."]||[type isEqual:@"public.data"])[attempts addObject:@{@"mode":@"file",@"type":type}];
    }
    for(NSString *type in @[@"org.debian.deb-archive",@"org.debian.deb",@"com.saurik.debian-package"]){
        if([registered containsObject:type])[attempts addObject:@{@"mode":@"item",@"type":type}];
    }
    if(!attempts.count&&[selected hasItemConformingToTypeIdentifier:@"public.data"])[attempts addObject:@{@"mode":@"file",@"type":@"public.data"}];
    [self tryProvider:selected attempts:attempts index:0];
}
-(void)tryProvider:(NSItemProvider *)provider attempts:(NSArray *)attempts index:(NSUInteger)index {
    if(self.cancelled)return;
    if(index>=attempts.count){[self fail:@"Unable to import a valid Debian package from the shared file. Copy Log for details."];return;}
    NSDictionary *attempt=attempts[index];NSString *mode=attempt[@"mode"],*type=attempt[@"type"];
    [self record:[NSString stringWithFormat:@"Trying %@: %@",mode,type]];
    void (^retry)(NSString *)=^(NSString *reason){
        dispatch_async(dispatch_get_main_queue(),^{
            if(self.cancelled)return;
            [self record:reason?:@"Representation unavailable"];
            [self tryProvider:provider attempts:attempts index:index+1];
        });
    };
    if([mode isEqual:@"file"]){
        [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url,NSError *error){
            if(url){[self prepareURL:url data:nil name:provider.suggestedName type:type retry:retry];}
            else retry(error.localizedDescription?:@"File representation unavailable");
        }];
    }else{
        [provider loadItemForTypeIdentifier:type options:nil completionHandler:^(id<NSSecureCoding> item,NSError *error){
            if([(id)item isKindOfClass:NSURL.class]){
                [self prepareURL:(NSURL *)item data:nil name:provider.suggestedName type:type retry:retry];
            }else if([mode isEqual:@"url"]&&[(id)item isKindOfClass:NSString.class]){
                NSString *value=(NSString *)item;
                NSURL *url=[value hasPrefix:@"/"]?[NSURL fileURLWithPath:value]:[NSURL URLWithString:value];
                [self prepareURL:url data:nil name:provider.suggestedName type:type retry:retry];
            }else if([mode isEqual:@"item"]&&[(id)item isKindOfClass:NSData.class]){
                [self prepareURL:nil data:(NSData *)item name:provider.suggestedName type:type retry:retry];
            }else retry(error.localizedDescription?:[NSString stringWithFormat:@"Unexpected item class: %@",NSStringFromClass([(id)item class])?:@"nil"]);
        }];
    }
}
-(void)prepareURL:(NSURL *)url data:(NSData *)data name:(NSString *)name type:(NSString *)type retry:(void (^)(NSString *))retry {
    if(!data&&!url.isFileURL){retry(@"Representation is not a local file.");return;}
    NSString *display=name.lastPathComponent.length?name.lastPathComponent:url.lastPathComponent;
    if(![display.lowercaseString hasSuffix:@".deb"]&&[url.pathExtension.lowercaseString isEqual:@"deb"])display=url.lastPathComponent;
    if(!display.length)display=@"Shared package";
    BOOL access=url?[url startAccessingSecurityScopedResource]:NO;
    NSFileManager *fm=NSFileManager.defaultManager;NSError *err=nil;
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSURL *dest=[NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"package.deb"]];
    BOOL ok=[fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:&err];
    if(ok)ok=data?[data writeToURL:dest options:NSDataWritingAtomic error:&err]:[fm copyItemAtURL:url toURL:dest error:&err];
    if(access)[url stopAccessingSecurityScopedResource];
    if(!ok){[fm removeItemAtPath:dir error:nil];retry(err.localizedDescription?:@"File copy failed.");return;}
    NSDictionary *attrs=[fm attributesOfItemAtPath:dest.path error:nil];
    if(![attrs[NSFileType] isEqual:NSFileTypeRegular]){[fm removeItemAtPath:dir error:nil];retry(@"Representation is not a regular file.");return;}
    NSFileHandle *h=[NSFileHandle fileHandleForReadingAtPath:dest.path];
    NSData *magic=[h readDataOfLength:8];[h closeFile];
    NSData *expected=[@"!<arch>\n" dataUsingEncoding:NSASCIIStringEncoding];
    NSMutableString *hex=[NSMutableString string];const unsigned char *bytes=magic.bytes;
    for(NSUInteger i=0;i<magic.length;i++)[hex appendFormat:@"%02x",bytes[i]];
    NSString *info=[NSString stringWithFormat:@"Representation %@ · %@ bytes · header %@",type,attrs[NSFileSize]?:@0,hex];
    if(![magic isEqual:expected]){[fm removeItemAtPath:dir error:nil];retry([info stringByAppendingString:@" (not ar archive)"]);return;}
    // Archive header is checked here; dpkg-deb still validates the package before APT.
    if(![display.lowercaseString hasSuffix:@".deb"])display=[display stringByAppendingString:@".deb"];
    dispatch_async(dispatch_get_main_queue(),^{
        if(self.cancelled){[fm removeItemAtPath:dir error:nil];return;}
        [self record:info];[self record:[NSString stringWithFormat:@"Imported %@",display]];
        NXInstall *vc=[NXInstall new];vc.file=dest;vc.originalName=display;vc.actionContext=self.extensionContext;
        self.installer=vc;
        [self addChildViewController:vc];vc.view.frame=self.view.bounds;vc.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        for(UIView *old in [self.view.subviews copy]) [old removeFromSuperview];
        [self.view addSubview:vc.view];[vc didMoveToParentViewController:self];
        [vc append:self.startupLog];
    });
}
-(void)fail:(NSString *)message {if(self.cancelled)return;[self record:message];self.message.text=message;}
-(void)copyStartupLog {UIPasteboard.generalPasteboard.string=self.startupLog;}
-(void)cancel {self.cancelled=YES;[self.extensionContext completeRequestReturningItems:@[] completionHandler:nil];}
@end

extern int NSExtensionMain(int argc,char **argv);
int main(int argc,char **argv){@autoreleasepool{return NSExtensionMain(argc,argv);}}
