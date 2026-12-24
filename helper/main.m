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
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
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

// iOS 16.0's own code for the paragraph around a text: Apple published it only later, and changed. For a crash in there.
static NSString *paragraphCode(void) {
    static const uint8_t build[16] = {0xaa, 0x92, 0xcd, 0x58, 0x56, 0x1a, 0x34, 0x14, 0x92, 0xf4, 0xb4, 0x12, 0x02, 0x98, 0xb3, 0x9a};
    static const struct { uint32_t from, size; } part[] = {{4444456, 4600}, {4474224, 1500}};
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i); const struct mach_header_64 *h = (const void *)_dyld_get_image_header(i);
        if (!name || !h || strcmp(name, "/System/Library/Frameworks/Foundation.framework/Foundation")) continue;
        const struct load_command *c = (const void *)(h + 1);
        for (uint32_t n = 0; n < h->ncmds; n++, c = (const void *)((const char *)c + c->cmdsize)) {
            if (c->cmd != LC_UUID || memcmp(((const struct uuid_command *)c)->uuid, build, 16)) continue;
            NSMutableString *all = [NSMutableString string];
            for (int p = 0; p < 2; p++) [all appendFormat:@"code %u: %@\n", part[p].from, [[NSData dataWithBytes:(const char *)h + part[p].from length:part[p].size] base64EncodedStringWithOptions:0]];
            return all;
        }
    }
    return @"";
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (geteuid()) { fprintf(stderr, "encore-rhfix: run as root\n"); return 1; }
        if (argc > 1 && !strcmp(argv[1], "remove")) { update(YES); return 0; }
        if (argc > 1 && !strcmp(argv[1], "report")) {
            NSMutableString *all = [NSMutableString string]; BOOL full = argc > 2 && !strcmp(argv[2], "full"), stopped = NO;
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
                        stopped |= [line hasPrefix:@"!"]; [all appendFormat:@"%@\n", [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]];
                    }
                    if (notes) [all appendFormat:@"done: %lu of the last 64\n", (unsigned long)done];
                    [all appendString:@"\n"];
                }
            if (stopped) [all appendString:paragraphCode()];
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
