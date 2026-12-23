#import <UIKit/UIKit.h>
#import <notify.h>
#import <roothide.h>

@interface PSListController : UIViewController { NSArray *_specifiers; }
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
@end

@interface NWLRootListController : PSListController
@end

@implementation NWLRootListController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}

- (void)say:(NSString *)title text:(NSString *)text {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)copyLog {
    NSString *folder = jbroot(@"/var/mobile/Library/NWLink");
    NSString *log = [NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"link.log"] encoding:NSUTF8StringEncoding error:NULL];
    if (!log.length) return [self say:@"No log yet" text:@"The background helper hasn't started. Restart userspace and check again."];
    UIPasteboard.generalPasteboard.string = log;
    NSArray *lines = [[log stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsSeparatedByString:@"\n"];
    NSUInteger n = MIN((NSUInteger)6, lines.count);
    [self say:@"Log copied" text:[[lines subarrayWithRange:NSMakeRange(lines.count - n, n)] componentsJoinedByString:@"\n"]];
}

- (void)forgetWatch {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Unlink the watch?" message:@"It stops getting this iPhone's notifications until you link it again." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Unlink" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) { notify_post("com.nextsolution.nextwatchlink.forget"); }]];
    [self presentViewController:a animated:YES completion:nil];
}
@end
