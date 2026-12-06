#pragma once
#import <Foundation/Foundation.h>
#import <roothide.h>
#import <notify.h>
#import <sys/stat.h>
static const char *NLCNotify = "com.nextjailbreak.nextlogcollector.command";
static inline NSString *NLCRoot(void) { return jbroot(@"/var/mobile/Library/NextLogCollector"); }
static inline NSString *NLCPath(NSString *name) { return [NLCRoot() stringByAppendingPathComponent:name]; }
static inline BOOL NLCPrepare(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:NLCRoot() withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil]) return NO;
    return [fm createDirectoryAtPath:NLCPath(@"Saved") withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
}
static inline BOOL NLCWrite(NSDictionary *d, NSString *name) {
    if (!NLCPrepare()) return NO;
    NSString *p=NLCPath(name);
    BOOL ok=[d writeToFile:p atomically:YES];
    if(ok) chmod(p.fileSystemRepresentation,0600);
    return ok;
}
static inline NSDictionary *NLCRead(NSString *name) { return [NSDictionary dictionaryWithContentsOfFile:NLCPath(name)] ?: @{}; }
static inline BOOL NLCCommand(NSDictionary *d) {
    NSMutableDictionary *m=[d mutableCopy];
    m[@"id"]=NSUUID.UUID.UUIDString;
    m[@"time"]=@([NSDate date].timeIntervalSince1970);
    if(!NLCWrite(m,@"command.plist")) return NO;
    notify_post(NLCNotify); return YES;
}
