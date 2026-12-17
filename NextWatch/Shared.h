#ifndef NEXTWATCH_SHARED_H
#define NEXTWATCH_SHARED_H
#import <Foundation/Foundation.h>
#import <roothide.h>
#import <notify.h>
#include <errno.h>
#include <stdio.h>
#include <fcntl.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include "Policy.h"

#define NW_NOTIFY "com.nextsolution.nextwatch.115.settings"
#define NW_VERSION @"1.1.5 (16)"
static inline NSString *NWDirectory(void) {
    return jbroot(@"/var/mobile/Library/Logs/NextWatchDiscovery115");
}
static inline BOOL NWPrepare(void) {
    NSString *dir=NWDirectory();
    if (!dir.length || ![dir isAbsolutePath]) return NO;
    if (![NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES
          attributes:@{NSFilePosixPermissions:@0700} error:NULL]) return NO;
    struct stat st;
    return lstat(dir.fileSystemRepresentation,&st)==0 && S_ISDIR(st.st_mode) &&
           st.st_uid==geteuid() && (st.st_mode & 0022)==0;
}
static inline NSString *NWPath(NSString *leaf) {
    return [NWDirectory() stringByAppendingPathComponent:leaf];
}
static inline uint64_t NWTick(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)/1000000ULL;
}
static inline uint64_t NWWall(void) {
    return (uint64_t)(NSDate.date.timeIntervalSince1970*1000.0);
}
static inline int NWOpen(NSString *name,int flags) {
    int fd=open(NWPath(name).fileSystemRepresentation,flags|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK,0600);
    if (fd<0) return -1;
    struct stat st;
    if (fstat(fd,&st) || !S_ISREG(st.st_mode) || st.st_nlink!=1 || st.st_uid!=geteuid()) {
        close(fd); errno=EACCES; return -1;
    }
    return fd;
}
static inline BOOL NWRead(NSString *name, void *bytes, size_t size) {
    int fd=NWOpen(name,O_RDONLY);
    if (fd<0) return NO;
    struct stat st;
    BOOL ok=fstat(fd,&st)==0 && st.st_size==(off_t)size && read(fd,bytes,size)==(ssize_t)size;
    close(fd);
    return ok;
}
static inline BOOL NWWrite(NSString *name, const void *bytes, size_t size) {
    return [[NSData dataWithBytes:bytes length:size] writeToFile:NWPath(name)
                                options:NSDataWritingAtomic error:NULL];
}
typedef struct { uint8_t enabled, experiment; } NWSettings;
static inline NWSettings NWGetSettings(void) {
    NWSettings s={0,0};
    if (!NWRead(@"mode",&s,sizeof(s))) {
        // Defaults only on a clean install. All other read failures pass through.
        struct stat st;
        if (lstat(NWPath(@"mode").fileSystemRepresentation,&st)<0 && errno==ENOENT)
            return (NWSettings){1,1};
        return (NWSettings){0,0};
    }
    return s.enabled<=1 && s.experiment<=1 ? s : (NWSettings){0,0};
}
static inline NWWindow NWCurrent(void) {
    NWWindow w={0};
    if (!NWRead(@"window",&w,sizeof(w)) || !NWFresh(w,NWTick(),NWWall(),NWObserveMS))
        return (NWWindow){0};
    return w;
}
// The consumed bit lives on the window inode. A simultaneous Bridge renewal
// replaces that inode, so a late claimant cannot overwrite a newer request.
static inline BOOL NWClaim(NWWindow w, NWContext context) {
    int fd=NWOpen(@"window",O_RDWR);
    if (fd<0) return NO;
    NWWindow current={0};
    BOOL ok=NO;
    if (flock(fd,LOCK_EX|LOCK_NB)==0 &&
        pread(fd,&current,sizeof(current),0)==sizeof(current) &&
        current.tick==w.tick && current.wall==w.wall &&
        NWEligible(context,current,NWTick(),NWWall())) {
        current.claimed=1;
        if (pwrite(fd,&current,sizeof(current),0)==sizeof(current)) {
            NWWindow verify=NWCurrent();
            ok=verify.tick==w.tick && verify.wall==w.wall && verify.claimed==1;
        }
    }
    close(fd);
    return ok;
}
#endif
