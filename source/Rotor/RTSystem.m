// CPU, memory, battery and temperature readings, and the few system actions.
#import "Rotor.h"
#import <AVFoundation/AVFoundation.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <spawn.h>
#import <sys/sysctl.h>
#import <sys/wait.h>

static dispatch_queue_t RTSampleQueue(void) { static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once, ^{ q = dispatch_queue_create("rotor.system", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); }); return q; }

static double RTCPU(void) {
    static uint64_t lastBusy, lastAll;
    host_cpu_load_info_data_t info; mach_msg_type_number_t count = HOST_CPU_LOAD_INFO_COUNT;
    mach_port_t host = mach_host_self(); kern_return_t kr = host_statistics(host, HOST_CPU_LOAD_INFO, (host_info_t)&info, &count); mach_port_deallocate(mach_task_self(), host);
    if (kr != KERN_SUCCESS) return NAN;
    uint64_t busy = (uint64_t)info.cpu_ticks[CPU_STATE_USER] + info.cpu_ticks[CPU_STATE_SYSTEM] + info.cpu_ticks[CPU_STATE_NICE], all = busy + info.cpu_ticks[CPU_STATE_IDLE];
    double use = all > lastAll && busy >= lastBusy && lastAll ? (double)(busy - lastBusy) / (all - lastAll) : NAN;
    lastBusy = busy; lastAll = all; return use;
}
static void RTMemory(double *used, double *total) {
    static uint64_t size; if (!size) { size_t n = sizeof(size); sysctlbyname("hw.memsize", &size, &n, NULL, 0); }
    vm_statistics64_data_t vm; mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    mach_port_t host = mach_host_self(); kern_return_t kr = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &count); mach_port_deallocate(mach_task_self(), host);
    *total = size; *used = kr == KERN_SUCCESS ? ((double)vm.active_count + vm.wire_count + vm.compressor_page_count) * vm_kernel_page_size : NAN;
}

#pragma mark Battery

static NSDictionary *RTBattery(void) {
    if (RTData.shared.sample) return @{ @"Temperature": @3110, @"CycleCount": @412, @"DesignCapacity": @4323, @"NominalChargeCapacity": @3934, @"CurrentCapacity": @82, @"MaxCapacity": @100, @"IsCharging": @NO };
    static CFMutableDictionaryRef (*matching)(const char *); static mach_port_t (*service)(mach_port_t, CFDictionaryRef);
    static kern_return_t (*properties)(mach_port_t, CFMutableDictionaryRef *, CFAllocatorRef, uint32_t), (*release)(mach_port_t);
    static dispatch_once_t once;
    dispatch_once(&once, ^{ void *io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY); if (io) { matching = dlsym(io, "IOServiceMatching"); service = dlsym(io, "IOServiceGetMatchingService"); properties = dlsym(io, "IORegistryEntryCreateCFProperties"); release = dlsym(io, "IOObjectRelease"); } });
    if (!matching || !service || !properties || !release) return nil;
    mach_port_t s = service(MACH_PORT_NULL, matching("AppleSmartBattery")); if (!s) return nil;
    CFMutableDictionaryRef d = NULL; kern_return_t kr = properties(s, &d, kCFAllocatorDefault, 0); release(s);
    return kr == KERN_SUCCESS ? CFBridgingRelease(d) : nil;
}
static double RTValue(NSDictionary *d, NSString *key) { id v = d[key]; return [v isKindOfClass:NSNumber.class] ? [v doubleValue] : NAN; }

#pragma mark Chip temperature
// Reads the die sensors iOS exposes as HID services. If this phone gives none, the gauge is left out.

static double RTChip(void) {
    if (RTData.shared.sample) return 41;
    static CFArrayRef (*services)(CFTypeRef); static CFTypeRef (*event)(CFTypeRef, int64_t, int32_t, int64_t), (*property)(CFTypeRef, CFStringRef); static double (*number)(CFTypeRef, int32_t);
    static NSArray *sensors; static CFTypeRef client; static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY); if (!io) return;
        CFTypeRef (*create)(CFAllocatorRef) = dlsym(io, "IOHIDEventSystemClientCreate"); void (*match)(CFTypeRef, CFDictionaryRef) = dlsym(io, "IOHIDEventSystemClientSetMatching");
        services = dlsym(io, "IOHIDEventSystemClientCopyServices"); event = dlsym(io, "IOHIDServiceClientCopyEvent"); property = dlsym(io, "IOHIDServiceClientCopyProperty"); number = dlsym(io, "IOHIDEventGetFloatValue");
        if (!create || !match || !services || !event || !property || !number || !(client = create(kCFAllocatorDefault))) return;
        match(client, (__bridge CFDictionaryRef)@{ @"PrimaryUsagePage": @0xff00, @"PrimaryUsage": @5 });
        NSArray *all = CFBridgingRelease(services(client)); NSMutableArray *die = [NSMutableArray new], *names = [NSMutableArray new];
        for (id s in all) {
            NSString *name = CFBridgingRelease(property((__bridge CFTypeRef)s, CFSTR("Product"))); if (![name isKindOfClass:NSString.class]) continue;
            [names addObject:name]; NSString *n = name.lowercaseString;
            if ([n containsString:@"tdie"] || [n containsString:@"soc"] || [n containsString:@"cpu"] || [n containsString:@"acc"]) [die addObject:s];
        }
        sensors = die; RTLog(@"temperature sensors: %lu die of %lu [%@]", (unsigned long)die.count, (unsigned long)all.count, [names componentsJoinedByString:@", "]);
    });
    double top = NAN;
    for (id s in sensors) { CFTypeRef e = event((__bridge CFTypeRef)s, 15, 0, 0); if (!e) continue; double t = number(e, 15 << 16); CFRelease(e); if (t > 5 && t < 125 && !(top > t)) top = t; }
    return top;
}

@implementation RTSystem
+ (void)sample:(void (^)(RTStats))done {
    dispatch_async(RTSampleQueue(), ^{ @autoreleasepool {
        static RTStats s; static NSUInteger turn; static BOOL logged;
        s.cpu = RTCPU(); double load[1] = {0}; getloadavg(load, 1); s.load = load[0]; RTMemory(&s.ramUsed, &s.ramTotal); s.chipTemp = RTChip();
        if (turn++ % 7 == 0) {      // the battery changes slowly
            NSDictionary *b = RTBattery(); double raw = RTValue(b, @"Temperature"), max = RTValue(b, @"MaxCapacity"), full = RTValue(b, @"NominalChargeCapacity"), design = RTValue(b, @"DesignCapacity");
            if (isnan(full)) full = RTValue(b, @"AppleRawMaxCapacity");
            s.battery = RTValue(b, @"CurrentCapacity") / (max > 0 ? max : 100); s.batteryTemp = raw > 200 ? raw / 100 : raw;
            s.health = design > 0 && full > 0 ? MIN(1, full / design) : NAN; double c = RTValue(b, @"CycleCount"); s.cycles = isnan(c) ? -1 : (NSInteger)c; s.charging = [b[@"IsCharging"] boolValue];
            if (!logged) { logged = YES; RTLog(@"battery: %lu keys, temp %.1f, health %.3f, cycles %ld; chip %.1f; ram %.2f of %.2f GB", (unsigned long)b.count, s.batteryTemp, s.health, (long)s.cycles, s.chipTemp, s.ramUsed / 1e9, s.ramTotal / 1e9); }
        }
#ifdef RT_SIM
        s.cpu = .14; s.load = 1.2; s.ramTotal = 6442450944; s.ramUsed = .61 * s.ramTotal;      // the test Mac's own numbers mean nothing
#endif
        RTStats out = s; dispatch_async(dispatch_get_main_queue(), ^{ done(out); });
    } });
}

+ (BOOL)toggleTorch {
    AVCaptureDevice *d = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!d.hasTorch || !d.torchAvailable || ![d lockForConfiguration:nil]) return NO;
    BOOL on = !d.torchActive;
    if (on) on = [d setTorchModeOnWithLevel:1 error:nil]; else d.torchMode = AVCaptureTorchModeOff;
    [d unlockForConfiguration]; return on;
}

+ (void)respring {
    RTSetPref(@"starts", @0);        // on purpose, so the crash guard doesn't count it
    Class action = NSClassFromString(@"SBSRelaunchAction"), service = NSClassFromString(@"FBSSystemService"); SEL make = NSSelectorFromString(@"actionWithReason:options:targetURL:"), send = NSSelectorFromString(@"sendActions:withResult:");
    id shared = RTGet(service, @"sharedService");
    if ([action respondsToSelector:make] && [shared respondsToSelector:send]) {
        id a = ((id (*)(id, SEL, id, NSUInteger, id))objc_msgSend)(action, make, @"Rotor", 1 << 2, nil);
        if (a) ((void (*)(id, SEL, id, id))objc_msgSend)(shared, send, [NSSet setWithObject:a], nil);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(0); });
}

+ (void)uicache:(void (^)(NSString *))done {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        // The jailbreak's root is whatever comes before /usr/lib or /Library in this tweak's own path.
        Dl_info me = {0}; dladdr((const void *)&RTSampleQueue, &me); NSString *path = me.dli_fname ? @(me.dli_fname) : @"", *root = @"";
        for (NSString *part in @[@"/usr/lib/", @"/Library/"]) { NSRange r = [path rangeOfString:part]; if (r.location != NSNotFound) { root = [path substringToIndex:r.location]; break; } }
        NSString *tool = [root stringByAppendingString:@"/usr/bin/uicache"], *text; pid_t pid = 0; int status = 0;
        char *argv[] = { "uicache", "-a", NULL }, *envp[] = { "PATH=/usr/bin:/bin:/usr/sbin:/sbin", "HOME=/var/mobile", NULL };
        int e = posix_spawn(&pid, tool.fileSystemRepresentation, NULL, NULL, argv, envp);
        if (e) text = [NSString stringWithFormat:@"uicache: %s", strerror(e)];
        else { waitpid(pid, &status, 0); text = WIFEXITED(status) && !WEXITSTATUS(status) ? @"uicache done" : [NSString stringWithFormat:@"uicache failed (%d)", WIFEXITED(status) ? WEXITSTATUS(status) : -1]; }
        RTLog(@"%@ at %@", text, tool); dispatch_async(dispatch_get_main_queue(), ^{ done(text); });
    });
}
@end
