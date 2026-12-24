// encore-rhfix: what Encore Lite's converted apps need on RootHide, kept up to date as apps are converted, updated and restored.
//
//   encore-rhfix          mark the converted apps and list them in the filter of EncoreRHFix
//   encore-rhfix remove   take the marks away (package removal)
//   encore-rhfix report   (or `report full`, with every name) save what the converted apps found missing at their last launch, and Swift's errors, to a text file
//
// RootHide trusts a re-signed app in iOS's app folder only if _TrollStoreLite is next to it (hasTrollstoreLiteMarker in its libroothider).
// Our marks have a text in them, so that those of TrollStore Lite itself are left alone. No other app is touched.
#import <Foundation/Foundation.h>
#import <roothide.h>
#include "Look.h"
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const kApps = @"/var/containers/Bundle/Application", *const kText = @"Encore Lite RootHide Fix\n";
static NSString *const kEmbedded = @"Frameworks/encore-lite/EncoreApps16.dylib";

static NSString *identifierOf(NSString *bundle) {
    id i = [NSDictionary dictionaryWithContentsOfFile:[bundle stringByAppendingPathComponent:@"Info.plist"]][@"CFBundleIdentifier"];
    return [i isKindOfClass:NSString.class] && [i length] ? i : nil;
}

// One look at every app. Returns the identifiers of the converted ones and their extensions.
static NSArray<NSString *> *update(BOOL removing) {
    NSFileManager *fm = NSFileManager.defaultManager; NSMutableSet *found = [NSMutableSet set];
    for (NSString *uuid in [fm contentsOfDirectoryAtPath:kApps error:nil]) @autoreleasepool {
        if (uuid.length != 36) continue;                    // the jailbreak's own folder is in there too
        NSString *folder = [kApps stringByAppendingPathComponent:uuid], *mark = [folder stringByAppendingPathComponent:@"_TrollStoreLite"], *app = nil;
        for (NSString *n in [fm contentsOfDirectoryAtPath:folder error:nil]) if ([n.pathExtension isEqual:@"app"]) app = [folder stringByAppendingPathComponent:n];
        BOOL converted = app && !removing && access([app stringByAppendingPathComponent:kEmbedded].fileSystemRepresentation, F_OK) == 0;
        struct stat st; BOOL marked = lstat(mark.fileSystemRepresentation, &st) == 0;
        // An empty one next to a converted app was made by hand before this package existed.
        BOOL ours = marked && ([[NSString stringWithContentsOfFile:mark encoding:NSUTF8StringEncoding error:nil] isEqual:kText]);
        if (converted) {
            if (!ours && ![kText writeToFile:mark atomically:NO encoding:NSUTF8StringEncoding error:nil]) printf("cannot mark %s\n", app.lastPathComponent.UTF8String);
            chmod(mark.fileSystemRepresentation, 0644);
            NSString *i = identifierOf(app); if (!i) continue;
            [found addObject:i]; printf("%s\n", i.UTF8String);
            for (NSString *kind in @[@"PlugIns", @"Extensions"]) for (NSString *n in [fm contentsOfDirectoryAtPath:[app stringByAppendingPathComponent:kind] error:nil]) {
                NSString *e = identifierOf([[app stringByAppendingPathComponent:kind] stringByAppendingPathComponent:n]);
                if (e) [found addObject:e];
            }
        } else if (ours) unlink(mark.fileSystemRepresentation);
    }
    return [found.allObjects sortedArrayUsingSelector:@selector(compare:)];
}

static void writeFilter(NSArray *identifiers) {
    NSString *path = jbroot(@"/Library/MobileSubstrate/DynamicLibraries/EncoreRHFix.plist");
    NSDictionary *filter = @{@"Filter": @{@"Bundles": identifiers.count ? identifiers : @[@"encore-rhfix.none"]}};
    if ([[NSDictionary dictionaryWithContentsOfFile:path] isEqual:filter]) return;
    if (![filter writeToFile:path atomically:YES]) printf("cannot write %s\n", path.UTF8String);
    chmod(path.fileSystemRepresentation, 0644);
}

// Is Encore in the middle of an app? It writes its record first and the libraries a moment later.
static BOOL converting(void) {
    NSString *records = jbroot(@"/var/lib/encore-lite/apps");
    for (NSString *i in [NSFileManager.defaultManager contentsOfDirectoryAtPath:records error:nil]) {
        NSString *folder = [records stringByAppendingPathComponent:i];
        id app = [NSDictionary dictionaryWithContentsOfFile:[folder stringByAppendingPathComponent:@"record.plist"]][@"path"];
        if (![app isKindOfClass:NSString.class]) { if (![i hasPrefix:@"."]) return YES; continue; }
        if (access([app fileSystemRepresentation], F_OK) == 0 && access([app stringByAppendingPathComponent:kEmbedded].fileSystemRepresentation, F_OK)) return YES;
    }
    return NO;
}

// Without the names of what is missing: that list is long, and `report full` has it.
static NSString *shortened(NSString *text) {
    NSMutableArray *kept = [NSMutableArray array]; NSUInteger names = 0;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) { if ([line hasPrefix:@"_"]) names++; else if (line.length) [kept addObject:line]; }
    if (names) [kept addObject:[NSString stringWithFormat:@"missing on this iOS: %lu", (unsigned long)names]];
    return [kept componentsJoinedByString:@"\n"];
}

// ---- the newest crash, with what the code around it refers to: one file has everything then

static id object(id container, id key, Class kind) {
    id v = [container isKindOfClass:NSDictionary.class] ? container[key] : [container isKindOfClass:NSArray.class] && [key unsignedIntegerValue] < [container count] ? container[[key unsignedIntegerValue]] : nil;
    return [v isKindOfClass:kind] ? v : nil;
}
static NSString *frameText(NSDictionary *frame, NSArray *images) {
    NSString *symbol = object(frame, @"symbol", NSString.class);
    if (symbol.length > 90) symbol = [symbol substringToIndex:90];
    return [NSString stringWithFormat:@"%@+%@%@", object(object(images, frame[@"imageIndex"] ?: @9999, NSDictionary.class), @"name", NSString.class) ?: @"?", frame[@"imageOffset"],
            symbol ? [NSString stringWithFormat:@" %@ + %@", symbol, frame[@"symbolLocation"]] : @""];
}
static void note(void *context, uint64_t at, uint64_t target, const char *name) {
    NSMutableDictionary *seen = (__bridge id)((void **)context)[0]; NSMutableString *all = (__bridge id)((void **)context)[1];
    NSString *k = @(name); if (seen[k] || seen.count > 60) return;
    seen[k] = @YES; [all appendFormat:@"   +%llu -> +%llu %s\n", at, target, name];
}
static void codeOf(NSMutableString *all, NSDictionary *image, uint64_t from, uint32_t size, BOOL refer) {
    NSString *path = object(image, @"path", NSString.class); NSData *code = nil; struct Look k;
    if ([path hasPrefix:@"/System/"] || [path hasPrefix:@"/usr/lib/"]) {              // from this process's own copy: the log may be from before a restart
        vm_offset_t copy = 0; mach_msg_type_number_t count = 0; vm_address_t base = 0;
        dlopen(path.fileSystemRepresentation, RTLD_LAZY);
        for (uint32_t i = 0; i < _dyld_image_count(); i++) { const char *n = _dyld_get_image_name(i); if (n && [path isEqual:@(n)]) base = (vm_address_t)_dyld_get_image_header(i); }
        if (base && vm_read(mach_task_self(), base + from, size, &copy, &count) == KERN_SUCCESS) { code = [NSData dataWithBytes:(void *)copy length:count]; vm_deallocate(mach_task_self(), copy, count); }
    } else if (lookOpen(&k, path.fileSystemRepresentation)) {
        const uint8_t *p = lookAt(&k, from, size); if (p) code = [NSData dataWithBytes:p length:size];
        if (refer) { NSMutableDictionary *seen = [NSMutableDictionary dictionary]; void *context[2] = {(__bridge void *)seen, (__bridge void *)all}; [all appendFormat:@"%@ refers to\n", image[@"name"]]; lookReferences(&k, from, from + size, note, context); }
        lookClose(&k);
    }
    [all appendFormat:@"code %@+%llu: %@\n", image[@"name"], from, code ? [code base64EncodedStringWithOptions:0] : @"not readable"];
}
static void newestCrash(NSMutableString *all, NSArray<NSString *> *identifiers) {
    NSString *folder = @"/var/mobile/Library/Logs/CrashReporter"; NSFileManager *fm = NSFileManager.defaultManager; NSMutableArray *logs = [NSMutableArray array];
    for (NSString *n in [fm contentsOfDirectoryAtPath:folder error:nil]) {
        NSString *p = [folder stringByAppendingPathComponent:n]; NSDate *d = [fm attributesOfItemAtPath:p error:nil].fileModificationDate;
        if (d && [n containsString:@".ips"]) [logs addObject:@[d, p]];
    }
    [logs sortUsingComparator:^(NSArray *a, NSArray *b) { return [b[0] compare:a[0]]; }];
    NSMutableSet *shown = [NSMutableSet set];                                          // the newest of each: a widget's must not hide the app's
    [all appendFormat:@"==== newest logs, seen %@\n", NSDate.date];
    for (NSUInteger i = 0; i < MIN(logs.count, 8u); i++) [all appendFormat:@"%@ %@\n", logs[i][0], [logs[i][1] lastPathComponent]];
    for (NSUInteger i = 0; i < MIN(logs.count, 80u); i++) @autoreleasepool {
        NSString *text = [NSString stringWithContentsOfFile:logs[i][1] encoding:NSUTF8StringEncoding error:nil]; NSRange end = [text ?: @"" rangeOfString:@"\n"];
        if (end.location == NSNotFound) continue;
        NSDictionary *head = [NSJSONSerialization JSONObjectWithData:[[text substringToIndex:end.location] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if (![object(head, @"bug_type", NSString.class) isEqual:@"309"] || ![identifiers containsObject:object(head, @"bundleID", NSString.class) ?: @""] || [shown containsObject:head[@"bundleID"]]) continue;
        NSDictionary *log = [NSJSONSerialization JSONObjectWithData:[[text substringFromIndex:end.location + 1] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        NSArray *images = object(log, @"usedImages", NSArray.class), *threads = object(log, @"threads", NSArray.class);
        if (!images || !threads) continue;
        [shown addObject:head[@"bundleID"]];
        [all appendFormat:@"\n==== crash %@ %@ %@\nexception %@\ntermination %@\n", head[@"bundleID"], head[@"app_version"], log[@"captureTime"], log[@"exception"], log[@"termination"] ?: @"-"];
        if (log[@"asi"]) [all appendFormat:@"message %@\n", log[@"asi"]];
        NSSet *waiting = [NSSet setWithArray:@[@"start_wqthread", @"mach_msg2_trap", @"__semwait_signal", @"semaphore_timedwait_trap", @"semaphore_wait_trap", @"__workq_kernreturn", @"__psynch_cvwait", @"kevent_id"]];
        for (NSDictionary *t in threads) {
            NSArray *frames = object(t, @"frames", NSArray.class); BOOL main = [t[@"triggered"] boolValue];
            if (!frames.count || (!main && [waiting containsObject:object(frames[0], @"symbol", NSString.class) ?: @""])) continue;
            [all appendFormat:@"-- thread %@ %@%@\n", t[@"id"], t[@"name"] ?: t[@"queue"] ?: @"", main ? @" (stopped)" : @""];
            for (NSUInteger f = 0; f < MIN(frames.count, main ? 70u : 14u); f++) [all appendFormat:@"%@\n", frameText(frames[f], images)];
            if (!main) continue;
            NSDictionary *state = object(t, @"threadState", NSDictionary.class); int r = 0; NSMutableArray *pointers = [NSMutableArray array];
            for (NSDictionary *x in object(state, @"x", NSArray.class)) {
                uint64_t v = [x[@"value"] unsignedLongLongValue], bare = v & 0x7fffffffffull; NSString *where = @"";
                for (NSDictionary *m in images) { uint64_t b = [m[@"base"] unsignedLongLongValue]; if (b && bare >= b && bare < b + [m[@"size"] unsignedLongLongValue]) { where = [NSString stringWithFormat:@" %@+%llu", m[@"name"], bare - b]; if ([m[@"path"] containsString:@".app/"]) [pointers addObject:@[m, @(bare - b)]]; } }
                [all appendFormat:@"x%d %llx%@%@", r, v, where, r % 4 == 3 ? @"\n" : @"  "]; r++;
            }
            [all appendString:@"\n"];
            for (NSArray *q in pointers) codeOf(all, q[0], [q[1] unsignedLongLongValue] & ~7ull, 160, NO);
            int own = 0, system = 0; NSMutableSet *seen = [NSMutableSet set];
            for (NSDictionary *f in frames) {
                NSDictionary *m = object(images, f[@"imageIndex"] ?: @9999, NSDictionary.class); uint64_t at = [f[@"imageOffset"] unsignedLongLongValue], in = [f[@"symbolLocation"] unsignedLongLongValue]; NSString *k = [NSString stringWithFormat:@"%@%llu", m[@"name"], at];
                if (!m || [seen containsObject:k]) continue;
                [seen addObject:k];
                if ([m[@"path"] containsString:@".app/"] && ![m[@"name"] hasPrefix:@"Encore"]) { if (own++ < 3) { uint64_t back = own == 1 ? 3000 : 1200; back = MIN(back, at); codeOf(all, m, (at - back) & ~3ull, (uint32_t)back + 200, YES); } }
                else if (system < 2 && ![m[@"name"] hasPrefix:@"Encore"]) { system++; uint64_t back = in && in < 4000 ? in : 1000; codeOf(all, m, at - MIN(back, at), (uint32_t)MIN(back, at) + 400, NO); }
                if (own >= 3 && system >= 2) break;
            }
        }
        if (shown.count == 3) return;
    }
    if (!shown.count) [all appendString:@"no crash log of a converted app\n"];
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (geteuid()) { fprintf(stderr, "encore-rhfix: run as root\n"); return 1; }
        if (argc > 1 && !strcmp(argv[1], "remove")) { update(YES); return 0; }
        if (argc > 1 && !strcmp(argv[1], "report")) {
            NSMutableString *all = [NSMutableString string]; BOOL full = argc > 2 && !strcmp(argv[2], "full");
            for (NSString *data in @[@"/var/mobile/Containers/Data/Application", @"/var/mobile/Containers/Data/PluginKitPlugin"])
                for (NSString *uuid in [NSFileManager.defaultManager contentsOfDirectoryAtPath:data error:nil]) @autoreleasepool {
                    NSString *folder = [data stringByAppendingPathComponent:uuid], *caches = [folder stringByAppendingPathComponent:@"Library/Caches"];
                    NSString *text = [NSString stringWithContentsOfFile:[caches stringByAppendingPathComponent:@"encore-rhfix.txt"] encoding:NSUTF8StringEncoding error:nil];
                    if (!text) continue;
                    NSData *raw = [NSData dataWithContentsOfFile:[caches stringByAppendingPathComponent:@"encore-rhfix-errors.txt"]];
                    if (raw.length > 60000) raw = [raw subdataWithRange:NSMakeRange(raw.length - 60000, 60000)];
                    NSString *errors = raw ? [[NSString alloc] initWithData:raw encoding:NSISOLatin1StringEncoding] : @"(none)";
                    id app = [NSDictionary dictionaryWithContentsOfFile:[folder stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]][@"MCMMetadataIdentifier"];
                    [all appendFormat:@"==== %@\n%@\n---- errors\n%@\n", app, full ? text : shortened(text), errors];
                    NSString *notes = [NSString stringWithContentsOfFile:[caches stringByAppendingPathComponent:@"encore-rhfix-text.txt"] encoding:NSISOLatin1StringEncoding error:nil];
                    NSUInteger done = 0; if (notes) [all appendString:@"---- styled text\n"];
                    for (NSString *line in [notes componentsSeparatedByString:@"\n"]) {
                        if ([line hasPrefix:@"."]) done++;
                        if (![line hasPrefix:@"!"] && ![line hasPrefix:@"-"]) continue;
                        [all appendFormat:@"%@\n", [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]];
                    }
                    if (notes) [all appendFormat:@"done: %lu of the last 64\n", (unsigned long)done];
                    // The requests for types: the ones under way when the app stopped, and the few before.
                    NSString *types = [NSString stringWithContentsOfFile:[caches stringByAppendingPathComponent:@"encore-rhfix-types.txt"] encoding:NSISOLatin1StringEncoding error:nil];
                    NSMutableArray *requests = [NSMutableArray array];
                    for (NSString *line in [types componentsSeparatedByString:@"\n"]) { NSRange at = [line rangeOfString:@"#"]; if (at.location != NSNotFound) [requests addObject:@[@([[line substringFromIndex:at.location + 1] longLongValue]), [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]]]; }
                    [requests sortUsingComparator:^(NSArray *a, NSArray *b) { return [a[0] compare:b[0]]; }];
                    if (types) [all appendString:@"---- types\n"];
                    for (NSUInteger r = 0; r < requests.count; r++) if (r + 6 >= requests.count || [requests[r][1] hasPrefix:@"!"]) [all appendFormat:@"%@\n", requests[r][1]];
                    // What was on the screen, oldest first.
                    NSMutableArray *screens = [NSMutableArray array];
                    for (int n = 0; n < 4; n++) {
                        NSString *f = [caches stringByAppendingFormat:@"/encore-rhfix-screen-%d.txt", n]; NSDate *d = [NSFileManager.defaultManager attributesOfItemAtPath:f error:nil].fileModificationDate;
                        if (d) [screens addObject:@[d, f]];
                    }
                    [screens sortUsingComparator:^(NSArray *a, NSArray *b) { return [a[0] compare:b[0]]; }];
                    for (NSArray *x in screens) [all appendFormat:@"---- screen\n%@", [NSString stringWithContentsOfFile:x[1] encoding:NSUTF8StringEncoding error:nil]];
                    [all appendString:@"\n"];
                }
            newestCrash(all, update(NO));
            NSString *path = @"/var/mobile/Documents/encore-report.txt";
            if (!all.length) { printf("No converted app has been opened with this version yet.\n"); return 1; }
            if (![all writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:nil]) { printf("%s", all.UTF8String); return 1; }
            chown(path.fileSystemRepresentation, 501, 501); chmod(path.fileSystemRepresentation, 0644);
            printf("Saved to %s\n", path.UTF8String);
            return 0;
        }
        writeFilter(update(NO));
        for (int i = 0; i < 20 && converting(); i++) { sleep(3); writeFilter(update(NO)); }
    }
    return 0;
}
