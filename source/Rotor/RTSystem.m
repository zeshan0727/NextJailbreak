// The live indicators and where their numbers come from, and the few system actions.
#import "Rotor.h"
#import <AVFoundation/AVFoundation.h>
#import <dlfcn.h>
#import <ifaddrs.h>
#import <CoreTelephony/CTTelephonyNetworkInfo.h>
#import <Network/Network.h>
#import <net/if.h>
#import <net/if_dl.h>
#import <mach/mach.h>
#import <spawn.h>
#import <sys/mount.h>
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

// Everything an IOKit service publishes, or just one entry of it. Nil if there is no such service.
static id RTRegistry(const char *name, NSString *entry) {
    static CFMutableDictionaryRef (*matching)(const char *); static mach_port_t (*service)(mach_port_t, CFDictionaryRef); static CFTypeRef (*property)(mach_port_t, CFStringRef, CFAllocatorRef, uint32_t);
    static kern_return_t (*properties)(mach_port_t, CFMutableDictionaryRef *, CFAllocatorRef, uint32_t), (*release)(mach_port_t); static dispatch_once_t once;
    dispatch_once(&once, ^{ void *io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY); if (!io) return; matching = dlsym(io, "IOServiceMatching"); service = dlsym(io, "IOServiceGetMatchingService"); properties = dlsym(io, "IORegistryEntryCreateCFProperties"); property = dlsym(io, "IORegistryEntryCreateCFProperty"); release = dlsym(io, "IOObjectRelease"); });
    if (!matching || !service || !properties || !property || !release) return nil;
    mach_port_t s = service(MACH_PORT_NULL, matching(name)); if (!s) return nil; id out = nil;
    if (entry) out = CFBridgingRelease(property(s, (__bridge CFStringRef)entry, kCFAllocatorDefault, 0));
    else { CFMutableDictionaryRef d = NULL; if (properties(s, &d, kCFAllocatorDefault, 0) == KERN_SUCCESS) out = CFBridgingRelease(d); }
    release(s); return out;
}
static NSDictionary *RTBattery(void) {
    if (RTData.shared.sample) return @{ @"Temperature": @3110, @"CycleCount": @412, @"DesignCapacity": @4323, @"NominalChargeCapacity": @3934, @"CurrentCapacity": @82, @"MaxCapacity": @100, @"IsCharging": @NO, @"Voltage": @3920, @"InstantAmperage": @-460 };
    return RTRegistry("AppleSmartBattery", nil);
}
static double RTValue(NSDictionary *d, NSString *key) { id v = d[key]; return [v isKindOfClass:NSNumber.class] ? [v doubleValue] : NAN; }
static double RTAmps(NSDictionary *d) {      // in amperes, negative while the battery drains; some iPhones store the minus as a huge number
    id v = d[@"InstantAmperage"] ?: d[@"Amperage"]; if (![v isKindOfClass:NSNumber.class]) return NAN; int64_t n = [v longLongValue]; if (n > INT32_MAX && n <= UINT32_MAX) n = (int32_t)(uint32_t)n; return llabs(n) < 20000 ? n / 1000.0 : NAN;
}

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

#pragma mark Graphics, network, storage, Wi-Fi, apps, uptime

static double RTGPU(void) {
    NSDictionary *d = RTRegistry("IOAccelerator", @"PerformanceStatistics"); if (![d isKindOfClass:NSDictionary.class]) return NAN;
    double v = RTValue(d, @"Device Utilization %"); if (isnan(v)) v = RTValue(d, @"GPU Activity(%)"); return isnan(v) ? NAN : MAX(0, MIN(1, v / 100));
}
// Bytes a second over Wi-Fi and mobile data. VPN tunnels are left out: their traffic already passes through one of these.
static void RTNetwork(double *down, double *up, BOOL *mobile) {
    static NSMutableDictionary<NSString *, NSArray *> *last; static double when; double now = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1e9, gap = now - when; when = now; BOOL fresh = last && gap > .5 && gap < 12; *down = *up = fresh ? 0 : NAN;
    NSMutableDictionary *next = [NSMutableDictionary new]; struct ifaddrs *list = NULL; if (getifaddrs(&list)) return; double wifi = 0, cell = 0;
    for (struct ifaddrs *i = list; i; i = i->ifa_next) {
        if (!i->ifa_addr || i->ifa_addr->sa_family != AF_LINK || !i->ifa_data || (strncmp(i->ifa_name, "en", 2) && strncmp(i->ifa_name, "pdp_ip", 6))) continue;
        struct if_data *d = i->ifa_data; NSString *name = @(i->ifa_name); NSArray *old = last[name]; next[name] = @[@(d->ifi_ibytes), @(d->ifi_obytes)]; if (!fresh || !old) continue;
        uint32_t in = d->ifi_ibytes - [old[0] unsignedIntValue], out = d->ifi_obytes - [old[1] unsignedIntValue]; if (in > 1u << 31) in = 0; if (out > 1u << 31) out = 0;      // 32-bit counters that start over at 4 GB
        *down += in / gap; *up += out / gap; if (i->ifa_name[0] == 'e') wifi += in + out; else cell += in + out;
    }
    freeifaddrs(list); last = next; if (wifi + cell > 0) *mobile = cell > wifi;
}
static void RTDisk(double *used, double *total) { struct statfs f; if (statfs("/private/var", &f) || !f.f_blocks) { *used = *total = NAN; return; } *total = (double)f.f_blocks * f.f_bsize; *used = *total - (double)f.f_bavail * f.f_bsize; }
static double RTUptime(void) { struct timeval t = {0}; size_t n = sizeof(t); int name[] = { CTL_KERN, KERN_BOOTTIME }; return sysctl(name, 2, &t, &n, NULL, 0) || !t.tv_sec ? NAN : MAX(0, NSDate.date.timeIntervalSince1970 - t.tv_sec); }
static double RTSignal(void) {      // dBm (below zero), or bars if there is no more than that (above zero), or 0 without Wi-Fi
    id wifi = RTGet(NSClassFromString(@"SBWiFiManager"), @"sharedInstance"); NSInteger rssi = 0, bars = 0; BOOL a = RTInt(wifi, @"signalStrengthRSSI", &rssi), b = RTInt(wifi, @"signalStrengthBars", &bars); if (!a && !b) return NAN;
    if (labs(rssi) >= 10 && labs(rssi) <= 100) return -labs(rssi); if (bars > 0 && bars <= 5) return bars; return RTString(RTGet(wifi, @"currentNetworkName")).length ? NAN : 0;
}
static double RTApps(void) { NSArray *all = RTGet(RTGet(NSClassFromString(@"SBApplicationController"), @"sharedInstance"), @"runningApplications"); return [all respondsToSelector:@selector(count)] ? all.count : NAN; }

#pragma mark - The indicators

@implementation RTMeter
+ (NSArray<RTMeter *> *)all {
    static NSArray *all; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *out = [NSMutableArray new];
        for (NSArray *k in @[@[@"cpu", @"CPU", @"How busy the processor is", @"cpu"], @[@"ram", @"RAM", @"Memory in use", @"memorychip"], @[@"chip", @"Chip", @"Processor temperature", @"thermometer"], @[@"batt", @"Battery temp", @"Battery temperature", @"battery.100"], @[@"health", @"Health", @"Battery capacity left", @"heart.fill"],
            @[@"gpu", @"GPU", @"How busy the graphics are", @"cube.fill"], @[@"power", @"Power", @"Watts into or out of the battery", @"bolt.fill"], @[@"down", @"Download", @"Network speed coming in", @"arrow.down"], @[@"up", @"Upload", @"Network speed going out", @"arrow.up"], @[@"disk", @"Storage", @"Space used on this iPhone", @"internaldrive.fill"],
            @[@"wifi", @"Wi-Fi", @"Signal strength", @"wifi"], @[@"apps", @"Open apps", @"Apps in memory right now", @"square.stack.3d.up.fill"], @[@"uptime", @"Uptime", @"Time since the last restart", @"clock.fill"], @[@"heat", @"Heat", @"iOS heat level", @"flame.fill"]]) { RTMeter *n = [RTMeter new]; n.key = k[0]; n.name = k[1]; n.about = k[2]; n.symbol = k[3]; [out addObject:n]; }
        all = out;
    });
    return all;
}
+ (RTMeter *)key:(NSString *)key { for (RTMeter *k in self.all) if ([k.key isEqual:key]) return k; return nil; }
@end

@implementation RTReading
+ (instancetype)of:(NSString *)k from:(RTStats)s {
    RTReading *r = [RTReading new]; r.low = 0; r.part = NAN; r.title = [RTMeter key:k].name; r.detail = @""; NSString *(^percent)(double) = ^(double v) { return [NSString stringWithFormat:@"%.0f%%", v * 100]; };
    if ([k isEqual:@"cpu"]) { r.raw = r.part = s.cpu; r.span = 1; r.hot = s.cpu > .9; r.value = percent(s.cpu); r.detail = [NSString stringWithFormat:@"Load %.1f on %lu cores", s.load, (unsigned long)NSProcessInfo.processInfo.processorCount]; }
    else if ([k isEqual:@"gpu"]) { r.raw = r.part = s.gpu; r.span = 1; r.hot = s.gpu > .95; r.value = percent(s.gpu); r.detail = @"Graphics load"; }
    else if ([k isEqual:@"ram"]) { r.raw = r.part = s.ramUsed / s.ramTotal; r.low = NAN; r.span = .08; r.hot = r.raw > .9; r.value = percent(r.raw); r.detail = [NSString stringWithFormat:@"%.1f of %.0f GB used", s.ramUsed / 1073741824, ceil(s.ramTotal / 1073741824)]; }
    else if ([k isEqual:@"chip"]) { r.raw = s.chipTemp; r.part = r.raw / 100; r.low = NAN; r.span = 8; r.hot = r.raw > 80; r.title = @"Chip temperature"; r.value = [NSString stringWithFormat:@"%.0f°", r.raw]; r.detail = r.hot ? @"Hot" : @"Normal, hot at 80°"; }
    else if ([k isEqual:@"batt"]) { r.raw = s.batteryTemp; r.part = r.raw / 50; r.low = NAN; r.span = 3; r.hot = r.raw > 40; r.value = [NSString stringWithFormat:@"%.0f°", r.raw]; r.detail = r.hot ? @"Hot" : @"Normal, hot at 40°"; }
    else if ([k isEqual:@"health"]) { r.raw = r.part = s.health; r.hot = s.health < .8; r.title = @"Battery health"; r.value = percent(s.health); if (s.cycles >= 0) r.detail = [NSString stringWithFormat:@"%ld charge cycles", (long)s.cycles]; }
    else if ([k isEqual:@"power"]) { r.raw = s.watts; r.part = r.raw / 15; r.span = 3; r.title = s.amps > 0 ? @"Charging" : @"Battery drain"; r.value = [NSString stringWithFormat:s.amps > 0 ? @"+%.1f" : @"%.1f", r.raw]; r.unit = @"W"; r.detail = [NSString stringWithFormat:@"W · %.0f mA at %.2f V", fabs(s.amps) * 1000, s.volts]; }
    else if ([k isEqual:@"down"] || [k isEqual:@"up"]) {
        double v = r.raw = [k isEqual:@"down"] ? s.down : s.up; r.span = 50000; r.part = isnan(v) ? NAN : log10(1 + v / 1000) / 5; BOOL mega = v >= 999500; r.unit = mega ? @"MB/s" : @"KB/s"; r.value = [NSString stringWithFormat:mega && v < 9950000 ? @"%.1f" : @"%.0f", v / (mega ? 1e6 : 1e3)]; r.detail = [r.unit stringByAppendingString:s.mobile ? @" over mobile data" : @" over Wi-Fi"];
    }
    else if ([k isEqual:@"disk"]) { r.raw = r.part = s.diskUsed / s.diskTotal; r.hot = r.raw > .95; r.value = percent(r.raw); r.detail = [NSString stringWithFormat:@"%.0f of %.0f GB used", s.diskUsed / 1e9, s.diskTotal / 1e9]; }
    else if ([k isEqual:@"wifi"]) {
        double v = s.signal; BOOL bars = v > 0; r.raw = v < 0 ? v : bars ? -90 + 15 * v : v; r.low = NAN; r.span = 20; double quality = r.part = v ? MAX(0, MIN(1, (r.raw + 90) / 40)) : 0; if (!v) r.raw = NAN;
        r.value = v ? [NSString stringWithFormat:@"%.0f", v] : @"Off"; r.unit = !v ? nil : bars ? @"bars" : @"dBm"; r.detail = !v ? @"Not connected" : [r.unit stringByAppendingString:quality > .6 ? @" · strong signal" : quality > .3 ? @" · good signal" : @" · weak signal"]; if (isnan(v)) r.raw = NAN;
    }
    else if ([k isEqual:@"apps"]) { r.raw = s.apps; r.part = r.raw / 20; r.span = 10; r.value = [NSString stringWithFormat:@"%.0f", r.raw]; r.detail = @"in memory, open or paused"; }
    else if ([k isEqual:@"uptime"]) {
        r.raw = s.uptime; long m = isnan(r.raw) ? 0 : (long)(r.raw / 60), h = m / 60, d = h / 24; r.value = d ? [NSString stringWithFormat:@"%ldd %ldh", d, h % 24] : h ? [NSString stringWithFormat:@"%ldh %ldm", h, m % 60] : [NSString stringWithFormat:@"%ldm", m];
        static NSDateFormatter *f; if (!f) { f = [NSDateFormatter new]; [f setLocalizedDateFormatFromTemplate:@"EEEdMMMHHmm"]; } r.detail = [@"Since " stringByAppendingString:[f stringFromDate:[NSDate dateWithTimeIntervalSinceNow:isnan(r.raw) ? 0 : -r.raw]]];
    }
    else { NSInteger h = MAX(0, MIN(3, s.heat)); r.raw = h; r.part = (h + 1) / 4.0; r.hot = h > 1; r.title = @"iOS heat level"; r.value = @[@"Normal", @"Warm", @"Hot", @"Critical"][h]; r.detail = @[@"Nothing is slowed down", @"Slightly warm", @"iOS slows things down", @"iPhone must cool down"][h]; }
    if (isnan(r.raw) && !([k isEqual:@"wifi"] && s.signal == 0)) { r.value = @"–"; r.unit = nil; r.part = NAN; r.hot = NO; r.detail = @"No reading yet"; }
    return r;
}
@end

@implementation RTSystem
static NSString *gMobile; static NSInteger gDataSIM; static BOOL gWiFi, gCell, gWiFiKnown;      // main thread only
+ (NSString *)mobile { return gMobile; }
+ (NSInteger)dataSIM { return gDataSIM; }
+ (BOOL)onWiFi { return gWiFi; }
+ (BOOL)onMobile { return gCell; }
+ (void)lookAtNetwork {
#ifdef RT_SIM
    gWiFi = ![RTPref(@"simMobile") boolValue]; gCell = YES; gMobile = @"5G"; return;
#endif
    if (!gWiFiKnown) {      // Wi-Fi itself, so a VPN on top of it changes nothing
        gWiFiKnown = YES; static nw_path_monitor_t watch; watch = nw_path_monitor_create_with_type(nw_interface_type_wifi); nw_path_monitor_set_queue(watch, dispatch_get_main_queue());
        nw_path_monitor_set_update_handler(watch, ^(nw_path_t p) { nw_path_status_t s = nw_path_get_status(p); BOOL on = s == nw_path_status_satisfied; if (on != gWiFi) RTLog(@"wifi %@", on ? @"on" : @"off"); gWiFi = on; }); nw_path_monitor_start(watch);
        static nw_path_monitor_t cell; cell = nw_path_monitor_create_with_type(nw_interface_type_cellular); nw_path_monitor_set_queue(cell, dispatch_get_main_queue());
        nw_path_monitor_set_update_handler(cell, ^(nw_path_t p) { BOOL on = nw_path_get_status(p) == nw_path_status_satisfied; if (on != gCell) RTLog(@"mobile data %@", on ? @"on" : @"off"); gCell = on; }); nw_path_monitor_start(cell);
    }
    static CTTelephonyNetworkInfo *info; static dispatch_queue_t q; static BOOL busy; static NSString *said; if (busy) return; busy = YES; if (!q) q = dispatch_queue_create("rotor.mobile", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    dispatch_async(q, ^{ @autoreleasepool {
        if (!info) info = [CTTelephonyNetworkInfo new]; NSDictionary<NSString *, NSString *> *all = info.serviceCurrentRadioAccessTechnology; NSString *data = info.dataServiceIdentifier, *radio = data ? all[data] : nil; if (!radio) radio = all.allValues.firstObject; NSString *name = nil;
        for (NSArray *k in @[@[@"NR", @"5G"], @[@"LTE", @"4G"], @[@"DMA", @"3G"], @[@"SDPA", @"3G"], @[@"SUPA", @"3G"], @[@"EVDO", @"3G"], @[@"HRPD", @"3G"], @[@"Edge", @"E"], @[@"GPRS", @"G"]]) if (!name && [radio containsString:k[0]]) name = k[1];
        NSUInteger at = data ? [[all.allKeys sortedArrayUsingSelector:@selector(compare:)] indexOfObject:data] : 0; NSString *line = [NSString stringWithFormat:@"mobile: %@ (%@), data on SIM %lu of %lu", name, radio, (unsigned long)(at == NSNotFound ? 0 : at) + 1, (unsigned long)all.count];
        dispatch_async(dispatch_get_main_queue(), ^{ gMobile = name; gDataSIM = at == NSNotFound || at > 1 ? 0 : at; busy = NO; if (![line isEqual:said]) { said = line; RTLog(@"%@", line); } });
    } });
}
static NSInteger gPower; static BOOL gPlugged;
+ (void)lookAtPower { gPower = 4; }
+ (NSString *)power:(RTStats)s { return s.charging ? @"Charging" : s.plugged ? @"Plugged in" : @"Battery"; }
+ (void)sample:(NSArray<NSString *> *)chosen done:(void (^)(RTStats))done {
    static NSUInteger turns; NSUInteger turn = turns++; BOOL probe = turn < 3 || turn == 20; BOOL (^want)(NSString *) = ^(NSString *k) { return (BOOL)(probe || [chosen containsObject:k]); };      // the first rounds try everything, and one more a while later
    static double signal = NAN, apps = NAN; if (want(@"wifi")) signal = RTSignal(); if (want(@"apps") && (probe || turn % 3 == 0)) apps = RTApps();      // these belong to the main thread
    BOOL power = gPower > 0 || turn % 10 == 0 || ((gPlugged || want(@"power")) && turn % 2 == 0); if (gPower > 0) gPower--;      // the battery changes slowly
    dispatch_async(RTSampleQueue(), ^{ @autoreleasepool {
        static RTStats s; if (!turn) s.gpu = s.watts = s.volts = s.amps = s.down = s.up = s.diskUsed = s.diskTotal = s.chipTemp = s.uptime = s.cpu = NAN;
        s.signal = signal; s.apps = apps; s.heat = NSProcessInfo.processInfo.thermalState;
        if (want(@"cpu")) { s.cpu = RTCPU(); double load[1] = {0}; getloadavg(load, 1); s.load = load[0]; }
        if (want(@"ram")) RTMemory(&s.ramUsed, &s.ramTotal);
        if (want(@"chip")) s.chipTemp = RTChip();
        if (want(@"gpu")) s.gpu = RTGPU();
        if (want(@"down") || want(@"up")) RTNetwork(&s.down, &s.up, &s.mobile);
        if (want(@"uptime")) s.uptime = RTUptime();
        if (want(@"disk") && (probe || turn % 20 == 0 || isnan(s.diskTotal))) RTDisk(&s.diskUsed, &s.diskTotal);
        if (power) {
            NSDictionary *b = RTBattery(); double raw = RTValue(b, @"Temperature"), max = RTValue(b, @"MaxCapacity"), full = RTValue(b, @"NominalChargeCapacity"), design = RTValue(b, @"DesignCapacity");
            if (isnan(full)) full = RTValue(b, @"AppleRawMaxCapacity");
            s.battery = RTValue(b, @"CurrentCapacity") / (max > 0 ? max : 100); s.batteryTemp = raw > 200 ? raw / 100 : raw; s.volts = RTValue(b, @"Voltage") / 1000; s.amps = RTAmps(b); s.watts = fabs(s.volts * s.amps);
            s.health = design > 0 && full > 0 ? MIN(1, full / design) : NAN; double c = RTValue(b, @"CycleCount"); s.cycles = isnan(c) ? -1 : (NSInteger)c; s.charging = RTValue(b, @"IsCharging") > 0; s.plugged = s.charging || RTValue(b, @"ExternalConnected") > 0 || RTValue(b, @"AppleRawExternalConnected") > 0;
            static int said = -1, left = 16; int now = s.charging ? 2 : s.plugged; if (now != said) { said = now; if (left-- > 0) RTLog(@"charger: %@, %.3f A", now == 2 ? @"charging" : now ? @"connected, not charging" : @"none", s.amps); }
        }
#ifdef RT_SIM
        double wave = sin(turn * .9) * .5 + sin(turn * 2.3) * .3; s.cpu = .3 + .14 * wave; s.load = 1.2; s.ramTotal = 6442450944; s.ramUsed = (.61 + .01 * wave) * s.ramTotal; s.gpu = .22 + .1 * wave; s.down = 2.4e6 + 9e5 * wave; s.up = 184000 + 60000 * wave; s.mobile = NO; s.diskTotal = 256e9; s.diskUsed = 182e9; s.signal = -52 + 4 * wave; s.apps = 9; s.uptime = 273600; s.heat = 0; s.watts = 1.8 + .3 * wave;      // the test Mac's own numbers mean nothing
#endif
        if (turn == 2 || turn == 20) {
            RTLog(@"indicators: cpu %.2f, ram %.2f of %.2f GB, chip %.1f, battery %.1f, health %.3f, cycles %ld, gpu %.2f, %.2f V %.3f A, down %.0f up %.0f, disk %.1f of %.1f GB, wifi %.0f, apps %.0f, uptime %.0f, heat %ld", s.cpu, s.ramUsed / 1e9, s.ramTotal / 1e9, s.chipTemp, s.batteryTemp, s.health, (long)s.cycles, s.gpu, s.volts, s.amps, s.down, s.up, s.diskUsed / 1e9, s.diskTotal / 1e9, s.signal, s.apps, s.uptime, (long)s.heat);
            NSMutableArray *missing = [NSMutableArray new]; for (RTMeter *k in RTMeter.all) if (![@[@"cpu", @"down", @"up"] containsObject:k.key] && !(s.signal == 0 && [k.key isEqual:@"wifi"]) && isnan([RTReading of:k.key from:s].raw)) [missing addObject:k.key];
            if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) dispatch_async(dispatch_get_main_queue(), ^{ RTData.shared.missing = missing; });      // Settings can't see all of this itself
        }
        RTStats out = s; dispatch_async(dispatch_get_main_queue(), ^{ gPlugged = out.plugged; done(out); });
    } });
}

static id RTShared(NSString *name) { return RTGet(NSClassFromString(name), @"sharedInstance"); }
static BOOL RTTell(id o, NSString *name, BOOL v) { SEL s = NSSelectorFromString(name); if (![o respondsToSelector:s]) return NO; ((void (*)(id, SEL, BOOL))objc_msgSend)(o, s, v); return YES; }
static BOOL RTCall(id o, NSString *name) { SEL s = NSSelectorFromString(name); if (![o respondsToSelector:s]) return NO; ((void (*)(id, SEL))objc_msgSend)(o, s); return YES; }
static BOOL RTKnows(id o, NSString *name) { return [o respondsToSelector:NSSelectorFromString(name)]; }
+ (NSNumber *)state:(NSString *)key {
    if ([key isEqual:@"power"]) return @(NSProcessInfo.processInfo.lowPowerModeEnabled); if ([key isEqual:@"dark"]) return @(UIScreen.mainScreen.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    NSArray *way = @{ @"wifi": @[@"SBWiFiManager", @"wiFiEnabled"], @"bluetooth": @[@"BluetoothManager", @"enabled"], @"airplane": @[@"SBAirplaneModeController", @"isInAirplaneMode"], @"rotation": @[@"SBOrientationLockManager", @"isUserLocked"] }[key]; id o = way ? RTShared(way[0]) : nil; return RTKnows(o, way[1]) ? @(RTYes(o, way[1])) : nil;
}
+ (BOOL)flip:(NSString *)key {
    @try {
        BOOL on = ![[self state:key] boolValue]; UIApplication *board = UIApplication.sharedApplication;
        if ([key isEqual:@"wifi"]) return RTTell(RTShared(@"SBWiFiManager"), @"setWiFiEnabled:", on);
        if ([key isEqual:@"bluetooth"]) { id b = RTShared(@"BluetoothManager"); BOOL power = RTTell(b, @"setPowered:", on), use = RTTell(b, @"setEnabled:", on); return power || use; }
        if ([key isEqual:@"airplane"]) return RTTell(RTShared(@"SBAirplaneModeController"), @"setInAirplaneMode:", on);
        if ([key isEqual:@"rotation"]) return RTCall(RTShared(@"SBOrientationLockManager"), on ? @"lock" : @"unlock");
        if ([key isEqual:@"dark"]) return RTCall(RTShared(@"UIUserInterfaceStyleArbiter"), @"toggleCurrentStyle");
        if ([key isEqual:@"shot"]) return RTCall(board, @"takeScreenshot");
        if ([key isEqual:@"lock"]) return RTCall(board, @"_simulateLockButtonPress");
        if ([key isEqual:@"power"]) {
            dlopen("/System/Library/PrivateFrameworks/LowPowerMode.framework/LowPowerMode", RTLD_LAZY); id p = RTShared(@"_PMLowPowerMode"); SEL s = NSSelectorFromString(@"setPowerMode:fromSource:"); if ([p respondsToSelector:s]) { ((void (*)(id, SEL, NSInteger, id))objc_msgSend)(p, s, on, @"SpringBoard"); return YES; }
            id old = RTGet(NSClassFromString(@"_CDBatterySaver"), @"batterySaver"); s = NSSelectorFromString(@"setPowerMode:error:"); if (![old respondsToSelector:s]) return NO; ((BOOL (*)(id, SEL, NSInteger, id *))objc_msgSend)(old, s, on, NULL); return YES;
        }
    } @catch (NSException *e) { RTLog(@"%@: %@", key, e.reason); } return NO;
}
+ (void)openAddress:(NSString *)address failed:(void (^)(void))failed {
    NSURL *u = [NSURL URLWithString:address]; id space = RTGet(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace"); SEL s = NSSelectorFromString(@"openSensitiveURL:withOptions:"); if (!u || ![space respondsToSelector:s]) { if (failed) failed(); return; }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ BOOL ok = NO; @try { ok = ((BOOL (*)(id, SEL, id, id))objc_msgSend)(space, s, u, nil); } @catch (NSException *e) { RTLog(@"address: %@", e.reason); } if (!ok && failed) dispatch_async(dispatch_get_main_queue(), failed); });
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
