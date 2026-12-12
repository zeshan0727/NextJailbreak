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
    [self record:@"Nexio Action extension started (test 6)"];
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
    NSItemProvider *selected=nil;NSString *type=nil;
    for(NSExtensionItem *item in self.extensionContext.inputItems){
        for(NSItemProvider *provider in item.attachments){
            [self record:[NSString stringWithFormat:@"Provider: %@",provider.registeredTypeIdentifiers]];
            for(NSString *candidate in @[@"org.debian.deb",@"com.saurik.debian-package",@"public.file-url",@"public.data"]){
                if([provider hasItemConformingToTypeIdentifier:candidate]){selected=provider;type=candidate;break;}
            }
            if(!selected)for(NSString *candidate in provider.registeredTypeIdentifiers){if([candidate hasPrefix:@"dyn."]){selected=provider;type=candidate;break;}}
            if(selected)break;
        }if(selected)break;
    }
    if(!selected){[self fail:@"No shared file was supplied."];return;}
    [self readProvider:selected type:type];
}
-(void)readProvider:(NSItemProvider *)provider type:(NSString *)type {
    [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url,NSError *error){
        if(url){[self prepareURL:url name:provider.suggestedName type:type];return;}
        dispatch_async(dispatch_get_main_queue(),^{[self record:[NSString stringWithFormat:@"File representation: %@",error.localizedDescription?:@"unavailable"]];});
        if([provider hasItemConformingToTypeIdentifier:@"public.file-url"]){
            [provider loadItemForTypeIdentifier:@"public.file-url" options:nil completionHandler:^(id<NSSecureCoding> item,NSError *err){
                if([(id)item isKindOfClass:NSURL.class]){[self prepareURL:(NSURL *)item name:provider.suggestedName type:type];return;}
                dispatch_async(dispatch_get_main_queue(),^{[self fail:err.localizedDescription?:@"Unable to read shared file URL."];});
            }];
        }else dispatch_async(dispatch_get_main_queue(),^{[self fail:error.localizedDescription?:@"Unable to read file."];});
    }];
}
-(void)prepareURL:(NSURL *)url name:(NSString *)name type:(NSString *)type {
    if(!url.isFileURL){dispatch_async(dispatch_get_main_queue(),^{[self fail:@"A local Debian package is required."];});return;}
    NSString *display=[name.lastPathComponent length]?name.lastPathComponent:url.lastPathComponent;
    if(![display.lowercaseString hasSuffix:@".deb"]&&[url.pathExtension.lowercaseString isEqual:@"deb"])display=url.lastPathComponent;
    BOOL access=[url startAccessingSecurityScopedResource];
    NSFileManager *fm=NSFileManager.defaultManager;NSError *err=nil;
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSURL *dest=[NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"package.deb"]];
    BOOL ok=[fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:&err];
    if(ok)ok=[fm copyItemAtURL:url toURL:dest error:&err];
    if(access)[url stopAccessingSecurityScopedResource];
    if(ok){
        NSFileHandle *h=[NSFileHandle fileHandleForReadingAtPath:dest.path];
        NSData *magic=[h readDataOfLength:8];[h closeFile];
        NSData *expected=[@"!<arch>\n" dataUsingEncoding:NSASCIIStringEncoding];
        if(![magic isEqual:expected]){[fm removeItemAtPath:dir error:nil];dispatch_async(dispatch_get_main_queue(),^{[self fail:@"This is not a valid Debian archive."];});return;}
    }
    dispatch_async(dispatch_get_main_queue(),^{
        if(self.cancelled){[fm removeItemAtPath:dir error:nil];return;}
        if(!ok){[self fail:err.localizedDescription?:@"File import failed."];return;}
        if(![display.lowercaseString hasSuffix:@".deb"]&&!([type isEqual:@"org.debian.deb"]||[type isEqual:@"com.saurik.debian-package"])){[fm removeItemAtPath:dir error:nil];[self fail:@"Select a .deb package."];return;}
        [self record:[NSString stringWithFormat:@"Imported %@",display]];
        NXInstall *vc=[NXInstall new];vc.file=dest;vc.originalName=display;vc.actionContext=self.extensionContext;
        self.installer=vc;
        [self addChildViewController:vc];vc.view.frame=self.view.bounds;vc.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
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
