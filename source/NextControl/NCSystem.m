// What every switch really does, and where the live numbers come from.
#import "NC.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreLocation/CoreLocation.h>
#import <Vision/Vision.h>
#import <dlfcn.h>
#import <ifaddrs.h>
#import <mach/mach.h>
#import <net/if.h>
#import <net/if_dl.h>
#import <spawn.h>
#import <sys/sysctl.h>
#import <sys/wait.h>

void NCLog(NSString *format, ...) {
    va_list a; va_start(a, format); NSString *line = [[NSString alloc] initWithFormat:format arguments:a]; va_end(a);
    NSLog(@"[NextControl] %@", line);
    static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once, ^{ q = dispatch_queue_create("nextcontrol.log", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(q, ^{
        static NSDateFormatter *f; if (!f) { f = [NSDateFormatter new]; f.dateFormat = @"HH:mm:ss.SSS"; }
        NSString *path = @"/var/mobile/Library/Logs/NextControl.log"; NSData *d = [[NSString stringWithFormat:@"%@ %@\n", [f stringFromDate:NSDate.date], line] dataUsingEncoding:NSUTF8StringEncoding];
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!h || [h seekToEndOfFile] > 262144) { [h closeFile]; [d writeToFile:path atomically:NO]; return; }
        [h writeData:d]; [h closeFile];
    });
}
id NCPref(NSString *key) { return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, CFSTR(NC_DOMAIN))); }
void NCSetPref(NSString *key, id value) { CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, CFSTR(NC_DOMAIN)); CFPreferencesAppSynchronize(CFSTR(NC_DOMAIN)); }
static int gHaptics = -1;
void NCSettings(void) { id on = NCPref(@"haptics"); gHaptics = on ? [on boolValue] : 1; }
void NCBump(UIImpactFeedbackStyle style) {      // the generators are kept and kept ready, so a bump never holds up a swipe
    static NSMutableDictionary<NSNumber *, UIImpactFeedbackGenerator *> *all; if (!all) all = [NSMutableDictionary dictionary]; if (gHaptics < 0) NCSettings(); if (!gHaptics) return;
    UIImpactFeedbackGenerator *g = all[@(style)]; if (!g) all[@(style)] = g = [[UIImpactFeedbackGenerator alloc] initWithStyle:style]; [g impactOccurred]; [g prepare];
}
NSString *NCSpeed(double bytes) { double m = isnan(bytes) ? 0 : bytes * 8 / 1e6; return [NSString stringWithFormat:m >= 100 ? @"%.0f" : @"%.1f", m]; }

@implementation NCSwitch
- (NSString *)mark { return _module ?: _key; }
+ (NSArray<NCSwitch *> *)named:(NSString *)keys {
    static NSDictionary *all; static dispatch_once_t once;
    dispatch_once(&once, ^{ all = @{
        @"wifi": @[@"Wi-Fi", @"sky"], @"bt": @[@"Bluetooth", @"sky"], @"cell": @[@"Data", @"green"], @"plane": @[@"Airplane", @"amber"], @"hot": @[@"Hotspot", @"green"], @"drop": @[@"AirDrop", @"sky"],
        @"vpn": @[@"VPN", @"green"], @"loc": @[@"Location", @"sky"], @"rot": @[@"Rotation", @"coral"], @"mirror": @[@"Mirror", @"sky"], @"torch": @[@"Torch", @"amber"], @"timer": @[@"Timer", @"amber"],
        @"low": @[@"Low power", @"amber"], @"bell": @[@"Silent", @"coral"], @"rec": @[@"Record", @"coral"], @"cam": @[@"Camera", @"teal"], @"calc": @[@"Calculator", @"violet"], @"home": @[@"Home", @"amber"],
        @"dark": @[@"Dark mode", @"violet"], @"night": @[@"Night Shift", @"amber"], @"tone": @[@"True Tone", @"teal"], @"shot": @[@"Screenshot", @"teal"], @"text": @[@"Grab text", @"teal"], @"scan": @[@"Scan", @"green"],
        @"music": @[@"Music ID", @"sky"], @"mag": @[@"Magnifier", @"teal"], @"ai": @[@"AI", @"violet"], @"yt": @[@"YouTube", @"coral"], @"close": @[@"Close apps", @"violet"], @"safe": @[@"Safe mode", @"amber"],
        @"spring": @[@"Respring", @"coral"], @"moon": @[@"Focus", @"violet"], @"cpu": @[@"CPU", @"teal"], @"clean": @[@"UICache", @"sky"], @"power": @[@"Reboot", @"coral"], @"auto": @[@"Auto", @"amber"], @"white": @[@"White point", @"sky"], @"mute": @[@"Mute", @"coral"], @"nc1": @[@"Noise off", @"teal"], @"nc2": @[@"Cancel noise", @"teal"], @"nc3": @[@"Transparent", @"teal"] }; });
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *k in [keys componentsSeparatedByString:@" "]) { NSArray *d = all[k]; if (!d) continue; NCSwitch *w = [NCSwitch new]; w.key = k; w.name = d[0]; w.hue = d[1]; [out addObject:w]; }
    return out;
}
@end
@implementation NCSim @end

#pragma mark - Live numbers

static dispatch_queue_t NCQueue(void) { static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once, ^{ q = dispatch_queue_create("nextcontrol.numbers", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); }); return q; }
static double NCCPU(void) {
    static uint64_t lastBusy, lastAll; host_cpu_load_info_data_t info; mach_msg_type_number_t count = HOST_CPU_LOAD_INFO_COUNT;
    mach_port_t host = mach_host_self(); kern_return_t kr = host_statistics(host, HOST_CPU_LOAD_INFO, (host_info_t)&info, &count); mach_port_deallocate(mach_task_self(), host); if (kr != KERN_SUCCESS) return NAN;
    uint64_t busy = (uint64_t)info.cpu_ticks[CPU_STATE_USER] + info.cpu_ticks[CPU_STATE_SYSTEM] + info.cpu_ticks[CPU_STATE_NICE], all = busy + info.cpu_ticks[CPU_STATE_IDLE];
    double use = lastAll && all > lastAll && busy >= lastBusy ? (double)(busy - lastBusy) / (all - lastAll) : NAN; lastBusy = busy; lastAll = all; return use;
}
static void NCMemory(double *used, double *total) {
    uint64_t size = 0; size_t n = sizeof(size); sysctlbyname("hw.memsize", &size, &n, NULL, 0); vm_statistics64_data_t vm; mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    mach_port_t host = mach_host_self(); kern_return_t kr = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &count); mach_port_deallocate(mach_task_self(), host);
    *total = size; *used = kr == KERN_SUCCESS ? ((double)vm.active_count + vm.wire_count + vm.compressor_page_count) * vm_kernel_page_size : NAN;
}
static NSDictionary *NCBattery(void) {
    static CFMutableDictionaryRef (*matching)(const char *); static mach_port_t (*service)(mach_port_t, CFDictionaryRef); static kern_return_t (*properties)(mach_port_t, CFMutableDictionaryRef *, CFAllocatorRef, uint32_t), (*release)(mach_port_t); static dispatch_once_t once;
    dispatch_once(&once, ^{ void *io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY); if (!io) return; matching = dlsym(io, "IOServiceMatching"); service = dlsym(io, "IOServiceGetMatchingService"); properties = dlsym(io, "IORegistryEntryCreateCFProperties"); release = dlsym(io, "IOObjectRelease"); });
    if (!matching || !service || !properties || !release) return nil; mach_port_t s = service(MACH_PORT_NULL, matching("AppleSmartBattery")); if (!s) return nil;
    CFMutableDictionaryRef d = NULL; kern_return_t kr = properties(s, &d, kCFAllocatorDefault, 0); release(s); return kr == KERN_SUCCESS ? CFBridgingRelease(d) : nil;
}
static double NCValue(NSDictionary *d, NSString *key) { id v = d[key]; return [v isKindOfClass:NSNumber.class] ? [v doubleValue] : NAN; }
// Bytes a second over Wi-Fi and mobile data. VPN tunnels are left out: their traffic already passes through one of these.
static void NCNetwork(double *down, double *up) {
    static NSMutableDictionary<NSString *, NSArray *> *last; static double when; double now = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1e9, gap = now - when; BOOL fresh = last && gap > .3 && gap < 5; when = now; *down = *up = fresh ? 0 : NAN;
    NSMutableDictionary *next = [NSMutableDictionary new]; struct ifaddrs *list = NULL; if (getifaddrs(&list)) return;
    for (struct ifaddrs *i = list; i; i = i->ifa_next) {
        if (!i->ifa_addr || i->ifa_addr->sa_family != AF_LINK || !i->ifa_data || (strncmp(i->ifa_name, "en", 2) && strncmp(i->ifa_name, "pdp_ip", 6))) continue;
        struct if_data *d = i->ifa_data; NSString *name = @(i->ifa_name); NSArray *old = last[name]; next[name] = @[@(d->ifi_ibytes), @(d->ifi_obytes)]; if (!fresh || !old) continue;
        uint32_t in = d->ifi_ibytes - [old[0] unsignedIntValue], out = d->ifi_obytes - [old[1] unsignedIntValue]; if (in > 1u << 31) in = 0; if (out > 1u << 31) out = 0; *down += in / gap; *up += out / gap;
    }
    freeifaddrs(list); last = next;
}
static BOOL NCOnVPN(void) {
    NSDictionary *d = CFBridgingRelease(CFNetworkCopySystemProxySettings()), *scoped = d[@"__SCOPED__"]; if (![scoped isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *k in scoped) for (NSString *t in @[@"tap", @"tun", @"ppp", @"ipsec"]) if ([k containsString:t]) return YES;
    return NO;
}

#pragma mark - The system

static id NCShared(NSString *name) { return NCGet(NSClassFromString(name), @"sharedInstance"); }

@implementation NCSystem {
    dispatch_source_t _timer; NSMutableDictionary<NSString *, NSArray *> *_expect; NSString *_armed; NSArray *_activities; id _focusManager, _night, _tone, _drop; NSMutableDictionary *_radios; NSUInteger _turn, _taps, _modules; BOOL _songs, _reading; NSMutableDictionary<NSString *, NSNumber *> *_known; NSMutableDictionary<NSString *, NSString *> *_words; CFTimeInterval _touched;
}
@synthesize brightness = _brightness, volume = _volume, warmth = _warmth, white = _white, ringing = _ringing, calls = _calls;
+ (NCSystem *)shared { static NCSystem *s; static dispatch_once_t once; dispatch_once(&once, ^{ s = [NCSystem new]; }); return s; }
- (instancetype)init {
    self = [super init]; _expect = [NSMutableDictionary dictionary]; _radios = [NSMutableDictionary dictionary]; _known = [NSMutableDictionary dictionary]; _words = [NSMutableDictionary dictionary]; _modules = NSNotFound; _white = 1; _warmth = .5; _output = @"iPhone"; _focus = -1; _extras = @[]; _focusNames = @[@"Quiet", @"Work", @"Sleep"];
    _stats = (NCStats){ NAN, NAN, NAN, NAN, NAN, NAN, NAN, NO }; NCSim *a = [NCSim new]; a.name = a.brief = @"SIM"; a.detail = @"Looking"; a.data = YES; a.slot = 1; _sims = @[a]; _title = @"Not playing"; _artist = @"iPhone"; return self;
}
- (void)setSample:(BOOL)sample {
    _sample = sample; if (!sample) return;
    _stats = (NCStats){ .26, 3.9 * 1073741824, 6442450944, .88, 31, 24.6e6 / 8, 8.1e6 / 8, NO }; NSMutableArray *two = [NSMutableArray array];
    for (int i = 0; i < 2; i++) { NCSim *s = [NCSim new]; s.name = @"Vodafone"; s.label = s.brief = i ? @"Work" : @"Personal"; s.detail = i ? @"Work" : @"Personal, data"; s.slot = i + 1; s.bars = i ? 2 : 3; s.data = !i; [two addObject:s]; }
    _sims = two; _brightness = .69; _volume = .31; _warmth = .46; _white = .74; _ringing = .62; _calls = .5; _output = @"AirPods Pro"; _outputLeft = 82; _canCancelNoise = YES; _expect[@"nc2"] = @[@YES, @(DBL_MAX)]; _focusNames = @[@"Quiet", @"Work", @"Sleep", @"Driving"];
    for (NSString *k in @[@"wifi", @"cell", @"rot", @"loc", @"tone", @"night"]) _expect[k] = @[@YES, @(DBL_MAX)];
}

#pragma mark Starting and stopping with Control Center

- (void)start {
    if (_sample) return;
    _turn = 0; [self readSims]; [self readSliders]; [self findExtras]; [self readFocus]; [self readSong]; [self readStates];
    if (!_songs) {
        _songs = YES; void *m = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY); void (*reg)(dispatch_queue_t) = m ? dlsym(m, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL; if (reg) reg(dispatch_get_main_queue());
        for (NSString *n in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification", @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"]) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(readSong) name:n object:nil];
    }
    if (_timer) return;
    _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue()); dispatch_source_set_timer(_timer, dispatch_time(DISPATCH_TIME_NOW, 0), NSEC_PER_SEC, 100 * NSEC_PER_MSEC);
    __weak NCSystem *me = self; dispatch_source_set_event_handler(_timer, ^{ [me sampleNow]; }); dispatch_resume(_timer);
}
- (void)warm { if (!_sample) { [self readSims]; [self findExtras]; [self readFocus]; [self readStates]; } }
- (void)stop { if (_timer) { dispatch_source_cancel(_timer); _timer = nil; } _armed = nil; [_expect removeAllObjects]; }
- (void)sampleNow {
    NSUInteger turn = _turn++; if (turn) { [self readSliders]; if (turn % 2 == 0) [self readStates]; if (turn % 3 == 2) { [self readSims]; if (self.changed) self.changed(); } }
    dispatch_async(NCQueue(), ^{ @autoreleasepool {
        static NCStats s; s.cpu = NCCPU(); NCMemory(&s.ramUsed, &s.ramTotal); NCNetwork(&s.down, &s.up);
        if (turn % 5 == 0) { NSDictionary *b = NCBattery(); double raw = NCValue(b, @"Temperature"), max = NCValue(b, @"MaxCapacity"); s.battery = NCValue(b, @"CurrentCapacity") / (max > 0 ? max : 100); s.temp = raw > 200 ? raw / 100 : raw; s.charging = NCValue(b, @"IsCharging") > 0; }
        NCStats out = s; dispatch_async(dispatch_get_main_queue(), ^{ self->_stats = out; if (self.ticked) self.ticked(); });
    } });
}

#pragma mark SIMs

static dispatch_queue_t NCPhoneQueue(void) { static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once, ^{ q = dispatch_queue_create("nextcontrol.sim", DISPATCH_QUEUE_SERIAL); }); return q; }
static id NCPhone(void) {      // iOS's phone service, only used on the queue above
    static id c; if (!c) { dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony", RTLD_LAZY); Class k = NSClassFromString(@"CoreTelephonyClient"); SEL s = NSSelectorFromString(@"initWithQueue:"); if ([k instancesRespondToSelector:s]) c = ((id (*)(id, SEL, id))objc_msgSend)([k alloc], s, dispatch_queue_create("nextcontrol.sim.client", NULL)); } return c;
}
static id NCAsk(NSString *name, id line) { id c = NCPhone(); SEL s = NSSelectorFromString(name); if (![c respondsToSelector:s]) return nil; NSError *e = nil; return line ? ((id (*)(id, SEL, id, NSError **))objc_msgSend)(c, s, line, &e) : ((id (*)(id, SEL, NSError **))objc_msgSend)(c, s, &e); }
static NSArray *NCLines(void) { id got = NCAsk(@"getSubscriptionInfoWithError:", nil); NSArray *a = NCGet(got, @"subscriptions") ?: NCGet(got, @"subscriptionsInUse"); if (!a.count) a = NCGet(NCAsk(@"getActiveContexts:", nil), @"subscriptions"); return [a isKindOfClass:NSArray.class] ? a : @[]; }
static NSString *NCLabel(NSString *t) {      // "USER_LABEL_PRIMARY" is how iOS stores the ready-made ones
    if ([t hasPrefix:@"USER_LABEL_"]) t = [[t substringFromIndex:11] stringByReplacingOccurrencesOfString:@"_" withString:@" "].lowercaseString.capitalizedString; return NCText(t);
}
- (void)readSims {
    id keeper = NCShared(@"SBStatusBarStateAggregator"); id domain = nil; for (NSString *n in @[@"_telephonyDomain", @"_telephonyStatusDomain"]) { Ivar at = keeper ? class_getInstanceVariable([keeper class], n.UTF8String) : NULL; if (at && (domain = object_getIvar(keeper, at))) break; } id all = NCGet(domain ?: NCGet(keeper, @"telephonyDomain"), @"data");      // SpringBoard's own record of both
    NSMutableDictionary<NSNumber *, NCSim *> *seen = [NSMutableDictionary dictionary];
    for (int i = 0; i < 2; i++) {
        id one = NCGet(all, i ? @"SIMTwoInfo" : @"SIMOneInfo"); if (!one || (NCCan(one, @"isSIMPresent") && !NCYes(one, @"isSIMPresent"))) continue;
        NCSim *s = [NCSim new]; s.slot = i + 1; NSInteger now = NCNum(one, @"signalStrengthBars", 0), most = NCNum(one, @"maxSignalStrengthBars", 4); s.bars = MAX(0, MIN(4, most > 0 ? lround(4.0 * now / most) : now));
        s.data = NCYes(one, @"isPreferredForDataConnections") || NCYes(one, @"isProvidingDataConnection"); s.name = NCText(NCGet(one, @"serviceDescription")) ?: NCText(NCGet(one, @"secondaryServiceDescription")); s.label = NCText(NCGet(one, @"label")); seen[@(i + 1)] = s;
    }
    dispatch_async(NCPhoneQueue(), ^{ @autoreleasepool {
        NSMutableDictionary<NSNumber *, NCSim *> *asked = [NSMutableDictionary dictionary]; NSUInteger count = 0;
        @try {
            NSArray *lines = NCLines(); count = lines.count; id wanted = NCGet(NCAsk(@"getActiveContexts:", nil), @"dataPreferred");
            for (id one in lines) {
                NSInteger slot = NCNum(one, @"slotID", 0); if (slot < 1 || slot > 2 || (NCCan(one, @"isSimPresent") && !NCYes(one, @"isSimPresent"))) continue; NCSim *s = [NCSim new]; s.slot = slot;
                s.name = NCText(NCAsk(@"getLocalizedOperatorName:error:", one)); s.label = NCLabel(NCText(NCGet(NCAsk(@"getSimLabel:error:", one), @"text")) ?: NCText(NCGet(one, @"label")));
                id air = NCAsk(@"getSignalStrengthInfo:error:", one); NSNumber *bars = NCGet(air, @"displayBars") ?: NCGet(air, @"bars"), *most = NCGet(air, @"maxDisplayBars"); if ([bars isKindOfClass:NSNumber.class]) s.bars = MAX(0, MIN(4, lround(4.0 * bars.doubleValue / ([most isKindOfClass:NSNumber.class] && most.doubleValue > 0 ? most.doubleValue : 4))));
                id mine = NCGet(one, @"uuid"), user = NCGet(one, @"userDataPreferred"); s.data = (wanted && [wanted isEqual:mine]) || ([user isKindOfClass:NSNumber.class] && [user boolValue]); asked[@(slot)] = s;
            }
        } @catch (NSException *x) { NCLog(@"sim: %@", x.reason); }
        dispatch_async(dispatch_get_main_queue(), ^{ [self merge:seen with:asked count:count]; });
    } });
}
- (void)merge:(NSDictionary<NSNumber *, NCSim *> *)seen with:(NSDictionary<NSNumber *, NCSim *> *)asked count:(NSUInteger)count {
    NSMutableArray<NCSim *> *out = [NSMutableArray array]; BOOL board = NO; for (NCSim *s in seen.allValues) board |= s.data;
    for (NSNumber *k in @[@1, @2]) {
        NCSim *a = seen[k], *b = asked[k]; if (!a && !b) continue; NCSim *s = a ?: b; if (a && b) { s.name = a.name ?: b.name; s.label = b.label ?: a.label; if (!board) s.data = b.data; if (!s.bars) s.bars = b.bars; } if (!a && board) s.data = NO; [out addObject:s];
    }
    static NSString *said; NSMutableArray *line = [NSMutableArray array]; for (NCSim *s in out) [line addObject:[NSString stringWithFormat:@"%ld %@ (%@) %ld bars%@", (long)s.slot, s.name, s.label, (long)s.bars, s.data ? @" data" : @""]]; NSString *what = [NSString stringWithFormat:@"%lu from SpringBoard, %lu of %lu from the phone service: %@", (unsigned long)seen.count, (unsigned long)asked.count, (unsigned long)count, [line componentsJoinedByString:@"; "]]; NSString *kind = [NSString stringWithFormat:@"%lu %lu %@", (unsigned long)seen.count, (unsigned long)asked.count, out.firstObject.name]; if (![kind isEqual:said]) { said = kind; NCLog(@"sims: %@", what); }
    if (!out.count) return; NCSim *one = out[0], *two = out.count > 1 ? out[1] : nil; if (two && one.data && two.data) two.data = NO; if (!two) one.data = YES;
    for (NCSim *s in out) { s.name = s.name ?: @"No service"; NSString *job = s.data ? @"data" : @"calls only"; s.detail = s.label && ![s.label isEqual:s.name] ? [NSString stringWithFormat:s.data ? @"%@, data" : @"%@", s.label] : job.capitalizedString; s.brief = s.name; }
    if (two && [one.name isEqual:two.name]) { BOOL named = one.label && two.label && ![one.label isEqual:two.label]; for (NCSim *s in out) s.brief = named ? s.label : [NSString stringWithFormat:@"%@ %ld", s.name, (long)s.slot]; if (!named) for (NCSim *s in out) s.name = s.brief; }      // same network twice: the given names tell them apart
    _sims = out; if (self.changed) self.changed();
}
- (void)pickSim:(NSInteger)i {
    NCBump(UIImpactFeedbackStyleLight);
    if (_sample) { for (NSInteger k = 0; k < (NSInteger)_sims.count; k++) { _sims[k].data = k == i; _sims[k].detail = [_sims[k].label stringByAppendingString:k == i ? @", data" : @""]; } if (self.changed) self.changed(); return; }
    if (i >= (NSInteger)_sims.count || _sims.count < 2 || _sims[i].data) return;
    NSInteger slot = _sims[i].slot; NSString *name = _sims[i].brief; if (self.say) self.say([@"Switching data to " stringByAppendingString:name]);
    dispatch_async(NCPhoneQueue(), ^{ @autoreleasepool { @try {
        SEL set = NSSelectorFromString(@"setActiveUserDataSelection:completion:"); id c = NCPhone(), pick = nil; for (id one in NCLines()) if (NCNum(one, @"slotID", 0) == slot) pick = one; if (!pick || ![c respondsToSelector:set]) { NCLog(@"sim: slot %ld %@", (long)slot, pick ? @"can't be switched on this iOS" : @"not found"); return; }
        ((void (*)(id, SEL, id, id))objc_msgSend)(c, set, pick, ^(NSError *error) { NCLog(@"sim: %@", error ?: @"switched"); dispatch_async(dispatch_get_main_queue(), ^{ if (error && self.say) self.say(@"iOS didn't allow the switch"); [self readSims]; }); });
    } @catch (NSException *x) { NCLog(@"sim: %@", x.reason); } } });
}

#pragma mark Brightness, volume, music

// Reading and setting both go through other processes, so they never run on the thread that draws.
static dispatch_queue_t NCSliderQueue(void) { static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once, ^{ q = dispatch_queue_create("nextcontrol.sliders", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0)); }); return q; }
static void *NCBackBoard(const char *name) { static void *b; static dispatch_once_t once; dispatch_once(&once, ^{ b = dlopen("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", RTLD_LAZY); }); return b ? dlsym(b, name) : NULL; }
static id NCSound(void) { return NCGet(NSClassFromString(@"AVSystemController"), @"sharedAVSystemController"); }
static float NCHear(id av, NSString *kind) { float v = -1; SEL s = NSSelectorFromString(@"getVolume:forCategory:"); return [av respondsToSelector:s] && ((BOOL (*)(id, SEL, float *, id))objc_msgSend)(av, s, &v, kind) ? v : -1; }
static void NCLoud(NSString *kind, float v) { id av = NCSound(); SEL s = NSSelectorFromString(@"setVolumeTo:forCategory:"); if ([av respondsToSelector:s]) ((BOOL (*)(id, SEL, float, id))objc_msgSend)(av, s, v, kind); }
- (void)setRinging:(float)v { _ringing = MAX(0, MIN(1, v)); if (!_sample) [self send:@"ringing" value:_ringing by:^(float now) { NCLoud(@"Ringtone", now); }]; }
- (void)setCalls:(float)v { _calls = MAX(0, MIN(1, v)); if (!_sample) [self send:@"calls" value:_calls by:^(float now) { NCLoud(@"PhoneCall", now); }]; }
- (void)readSliders {
    dispatch_async(NCSliderQueue(), ^{
        float (*bright)(void) = NCBackBoard("BKSDisplayBrightnessGetCurrent"); float b = bright ? bright() : -1, v = -1; SEL s = NSSelectorFromString(@"getVolume:forCategory:"); id av = NCSound(); if ([av respondsToSelector:s] && !((BOOL (*)(id, SEL, float *, id))objc_msgSend)(av, s, &v, @"Audio/Video")) v = -1; float r = NCHear(av, @"Ringtone"), c = NCHear(av, @"PhoneCall");
        dispatch_async(dispatch_get_main_queue(), ^{ if (CACurrentMediaTime() - self->_touched < 1) return; BOOL news = fabsf(b - self->_brightness) > .004 || fabsf(v - self->_volume) > .004 || fabsf(r - self->_ringing) > .004; if (r >= 0) self->_ringing = r; if (c >= 0) self->_calls = c; if (b >= 0) self->_brightness = b; if (v >= 0) self->_volume = v; if (news && self.changed) self.changed(); });
    });
}
- (void)setBrightness:(float)v {
    _brightness = MAX(0, MIN(1, v)); if (_sample) return; _touched = CACurrentMediaTime(); static float want; static BOOL going; want = _brightness; if (going) return; going = YES;      // only the newest place of the finger is sent
    dispatch_async(NCSliderQueue(), ^{
        __block float now; dispatch_sync(dispatch_get_main_queue(), ^{ now = want; going = NO; }); CFTypeRef (*begin)(CFAllocatorRef) = NCBackBoard("BKSDisplayBrightnessTransactionCreate"); void (*set)(float, int) = NCBackBoard("BKSDisplayBrightnessSet");
        if (!set) { dispatch_async(dispatch_get_main_queue(), ^{ UIScreen.mainScreen.brightness = now; }); return; } CFTypeRef t = begin ? begin(kCFAllocatorDefault) : NULL; set(now, 1); if (t) CFRelease(t);
    });
}
- (void)setVolume:(float)v {
    _volume = MAX(0, MIN(1, v)); if (_sample) return; _touched = CACurrentMediaTime(); static float want; static BOOL going; want = _volume; if (going) return; going = YES;
    dispatch_async(NCSliderQueue(), ^{ __block float now; dispatch_sync(dispatch_get_main_queue(), ^{ now = want; going = NO; }); SEL s = NSSelectorFromString(@"setVolumeTo:forCategory:"); id av = NCSound(); if ([av respondsToSelector:s]) ((BOOL (*)(id, SEL, float, id))objc_msgSend)(av, s, now, @"Audio/Video"); });
}
// The newest place of the finger is the only one sent, whatever the slider.
- (void)send:(NSString *)key value:(float)v by:(void (^)(float now))set {
    _touched = CACurrentMediaTime(); static NSMutableDictionary<NSString *, NSNumber *> *want; if (!want) want = [NSMutableDictionary dictionary]; BOOL going = want[key] != nil; want[key] = @(v); if (going) return;
    dispatch_async(NCSliderQueue(), ^{ __block float now; dispatch_sync(dispatch_get_main_queue(), ^{ now = want[key].floatValue; [want removeObjectForKey:key]; }); @try { set(now); } @catch (NSException *e) { NCLog(@"%@: %@", key, e.reason); } });
}
static void NCWarm(id client, float v, BOOL keep) { SEL s = NSSelectorFromString(@"setStrength:commit:"); if ([client respondsToSelector:s]) ((BOOL (*)(id, SEL, float, BOOL))objc_msgSend)(client, s, v, keep); }
- (void)setWarmth:(float)v { _warmth = MAX(0, MIN(1, v)); if (_sample) return; id n = self.night; if (![_known[@"night"] boolValue]) { _known[@"night"] = @YES; NCTell(n, @"setEnabled:", YES); if (self.changed) self.changed(); } [self send:@"warmth" value:_warmth by:^(float now) { NCWarm(n, now, NO); }]; }
static id NCAccess(void) { static id a; static dispatch_once_t once; dispatch_once(&once, ^{ dlopen("/System/Library/PrivateFrameworks/AccessibilityUtilities.framework/AccessibilityUtilities", RTLD_LAZY); a = NCShared(@"AXSettings"); }); return a; }
- (void)setWhite:(float)v {      // iOS counts the other way: how much of the white to take away, from a quarter to all
    _white = MAX(0, MIN(1, v)); if (_sample) return; BOOL on = _white < .985; if ([_known[@"white"] boolValue] != on) { _known[@"white"] = @(on); if (self.changed) self.changed(); }
    [self send:@"white" value:_white by:^(float now) { id a = NCAccess(); BOOL less = now < .985; SEL s = NSSelectorFromString(@"setReduceWhitePointLevel:"); if (less && [a respondsToSelector:s]) ((void (*)(id, SEL, float))objc_msgSend)(a, s, .25 + (1 - now) * .75); if (NCYes(a, @"reduceWhitePointEnabled") != less) NCTell(a, @"setReduceWhitePointEnabled:", less); }];
}
// The connected headphones, if they have noise modes: 1 off, 2 cancelling, 3 transparent.
static id NCHeadphones(void) { NSArray *all = NCGet(NCShared(@"BluetoothManager"), @"connectedDevices"); if ([all isKindOfClass:NSArray.class]) for (id d in all) if (NCCan(d, @"listeningMode") && NCCan(d, @"setListeningMode:") && NCNum(d, @"listeningMode", 0) & 0xf) return d; return nil; }
- (void)readSound { id d = NCHeadphones(); _canCancelNoise = d != nil; NSInteger mode = d ? NCNum(d, @"listeningMode", 0) & 0xf : 0; for (NSInteger i = 1; i < 4; i++) _known[[NSString stringWithFormat:@"nc%ld", (long)i]] = @(mode == i); _known[@"mute"] = @(_volume < .005); id m = NCShared(@"SBMediaController"); _output = NCText(NCGet(m, @"nameOfPickedRoute")) ?: @"iPhone";
    NSInteger left = 0; NSArray *all = NCGet(NCShared(@"BluetoothManager"), @"connectedDevices"); if ([all isKindOfClass:NSArray.class]) for (id b in all) if ([NCText(NCGet(b, @"name")) isEqual:_output]) left = NCNum(b, @"batteryLevel", 0); _outputLeft = left > 0 && left <= 100 ? left : 0;
    static id last; NSString *line = [NSString stringWithFormat:@"%@, battery %ld, noise mode %ld", _output, (long)_outputLeft, (long)mode]; if (![line isEqual:last]) { last = line; NCLog(@"sound goes to %@", line); } }
- (void)pickOutput { NCBump(UIImpactFeedbackStyleLight); if (_sample) return; NSString *m = [self moduleFor:@"song"]; if (m && self.expand) self.expand(m); else [self later:@"No output list on this iOS"]; }
- (void)settle { if (_sample) return; id n = _night; float w = _warmth; if (n && [_known[@"night"] boolValue]) dispatch_async(NCSliderQueue(), ^{ NCWarm(n, w, YES); }); }
- (void)look:(BOOL)day { NCBump(UIImpactFeedbackStyleLight); if (_sample || NCIsDay() == day) return; NCCall(NCShared(@"UIUserInterfaceStyleArbiter"), @"toggleCurrentStyle"); for (NSNumber *t in @[@.05, @.5]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(t.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self readStates]; if (self.changed) self.changed(); }); }
- (void)readSong {
    static void (*info)(dispatch_queue_t, void (^)(CFDictionaryRef)); static dispatch_once_t once; dispatch_once(&once, ^{ void *m = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY); info = m ? dlsym(m, "MRMediaRemoteGetNowPlayingInfo") : NULL; }); if (!info) return;
    info(dispatch_get_main_queue(), ^(CFDictionaryRef raw) {
        NSDictionary *d = (__bridge NSDictionary *)raw; id (^at)(NSString *) = ^(NSString *k) { return d[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:k]]; };
        NSString *t = NCText(at(@"Title")); self->_title = t ?: @"Not playing"; self->_artist = NCText(at(@"Artist")) ?: NCText(NCGet(NCShared(@"SBMediaController"), @"nameOfPickedRoute")) ?: @"iPhone"; self->_playing = [at(@"PlaybackRate") doubleValue] > 0;
        double all = [at(@"Duration") doubleValue], gone = [at(@"ElapsedTime") doubleValue]; NSDate *when = at(@"Timestamp"); if (self->_playing && [when isKindOfClass:NSDate.class]) gone += MAX(0, -when.timeIntervalSinceNow); self->_progress = all > 0 ? MIN(1, gone / all) : 0;
        NSData *art = at(@"ArtworkData"); if (!t) self->_art = nil; else if ([art isKindOfClass:NSData.class]) self->_art = [UIImage imageWithData:art]; if (self.song) self.song();
    });
}
- (void)media:(int)command {
    NCBump(UIImpactFeedbackStyleLight); if (_sample) { if (command == 2) { _playing = !_playing; _progress = _playing ? .38 : 0; _title = _playing ? @"Playing" : @"Not playing"; } if (self.song) self.song(); return; }
    static BOOL (*send)(int, id); static dispatch_once_t once; dispatch_once(&once, ^{ void *m = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY); send = m ? dlsym(m, "MRMediaRemoteSendCommand") : NULL; }); if (send) send(command, nil);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self readSong]; });
}

#pragma mark Focus

- (void)readFocus {
    @try {
        if (!_focusManager) { dlopen("/System/Library/PrivateFrameworks/Focus.framework/Focus", RTLD_LAZY); _focusManager = NCGet(NSClassFromString(@"FCActivityManager"), @"sharedActivityManager"); }
        NSArray *all = NCGet(_focusManager, @"availableActivities"); if (![all isKindOfClass:NSArray.class] || !all.count) { _activities = nil; return; }
        NSMutableArray *names = [NSMutableArray array], *kept = [NSMutableArray array]; id now = NCGet(_focusManager, @"activeActivity"); _focus = -1;
        for (id a in all) { NSString *n = NCText(NCGet(a, @"activityDisplayName")); if (!n || kept.count == 4) continue; if (now && [NCGet(a, @"activityIdentifier") isEqual:NCGet(now, @"activityIdentifier")]) _focus = kept.count; if ([n isEqualToString:@"Do Not Disturb"]) n = @"Quiet"; [names addObject:n]; [kept addObject:a]; }
        if (kept.count) { _focusNames = names; _activities = kept; }
    } @catch (NSException *e) { NCLog(@"focus: %@", e.reason); }
}
- (void)pickFocus:(NSInteger)i {
    NCBump(UIImpactFeedbackStyleLight); if (_sample) { _focus = _focus == i ? -1 : i; if (self.changed) self.changed(); return; }
    if (!_activities) { if (self.expand) self.expand(@"focus"); return; }
    @try {
        id pick = _focus == i || i >= (NSInteger)_activities.count ? nil : _activities[i]; _focus = pick ? i : -1; SEL a = NSSelectorFromString(@"setActiveActivity:reason:"), b = NSSelectorFromString(@"setActiveActivity:");
        if ([_focusManager respondsToSelector:a]) ((void (*)(id, SEL, id, id))objc_msgSend)(_focusManager, a, pick, @"Next Control"); else if ([_focusManager respondsToSelector:b]) ((void (*)(id, SEL, id))objc_msgSend)(_focusManager, b, pick); else NCLog(@"focus: no way to set it on this iOS");
    } @catch (NSException *e) { NCLog(@"focus: %@", e.reason); }
    if (self.changed) self.changed(); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self readFocus]; if (self.changed) self.changed(); });
}

#pragma mark The phone's own modules

static NSString *NCModuleID(id instance) { return NCText(NCGet(NCGet(instance, @"metadata"), @"moduleIdentifier")); }
- (NSArray *)instances { id m = NCShared(@"CCUIModuleInstanceManager") ?: NCGet(_overlay, @"moduleInstanceManager"); NSArray *a = NCGet(m, @"moduleInstances"); return [a isKindOfClass:NSArray.class] ? a : @[]; }
- (NSString *)moduleFor:(NSString *)key {
    static NSDictionary *hints; if (!hints) hints = @{ @"rec": @[@"screencapture", @"replaykit"], @"mirror": @[@"airplaymirroring", @"screenmirroring"], @"music": @[@"shazam"], @"bell": @[@"mutemodule", @"silentmode", @"ringer", @"mute"], @"focus": @[@"focus", @"donotdisturb"], @"moon": @[@"focus", @"donotdisturb"],
        @"timer": @[@"controlcenter.timer"], @"torch": @[@"flashlight"], @"low": @[@"lowpower"], @"rot": @[@"orientationlock"], @"cam": @[@"cameramodule"], @"calc": @[@"calculatormodule"], @"home": @[@"home.controlcenter", @"home.control-center", @"home.compactcontrolcenter"], @"yt": @[@"youtube"], @"spring": @[@"respring"], @"cpu": @[@"cpumagic"], @"mag": @[@"magnifier"], @"dark": @[@"appearancemodule"], @"scan": @[@"qrcode", @"barcodescanner"],
        @"wifi": @[@"connectivitymodule"], @"bt": @[@"connectivitymodule"], @"cell": @[@"connectivitymodule"], @"hot": @[@"connectivitymodule"], @"drop": @[@"connectivitymodule"], @"plane": @[@"connectivitymodule"], @"bright": @[@"displaymodule"], @"night": @[@"displaymodule"], @"tone": @[@"displaymodule"], @"volume": @[@"controlcenter.audio", @"audiomodule", @"volume"], @"song": @[@"nowplaying"] };
    for (NSString *part in hints[key]) for (id i in self.instances) { NSString *n = NCModuleID(i); if ([n.lowercaseString containsString:part]) return n; }
    return nil;
}
- (UIViewController *)controllerFor:(NSString *)module {      // the live controller Apple made for that module
    NSMutableArray *todo = [NSMutableArray array]; id grid = NCGet(_overlay, @"moduleCollectionViewController"); if (grid) [todo addObject:grid]; if (_overlay) [todo addObject:_overlay];
    for (NSUInteger n = 0; n < todo.count && n < 200; n++) { UIViewController *c = todo[n]; if ([NCText(NCGet(c, @"moduleIdentifier")) isEqual:module]) { id inner = NCGet(c, @"contentViewController"); if (inner) return inner; } [todo addObjectsFromArray:c.childViewControllers]; }
    return nil;
}
- (id)instanceOf:(NSString *)module { for (id i in self.instances) if ([NCModuleID(i) isEqual:module]) return NCGet(i, @"module"); return nil; }
- (NSNumber *)moduleState:(NSString *)module {
    id m = [self instanceOf:module]; if (NCCan(m, @"isSelected")) return @(NCYes(m, @"isSelected"));
    id c = [self controllerFor:module]; return NCCan(c, @"isSelected") ? @(NCYes(c, @"isSelected")) : nil;
}
- (BOOL)press:(NSString *)module {
    id c = [self controllerFor:module], m = [self instanceOf:module]; SEL tap = NSSelectorFromString(@"buttonTapped:forEvent:");
    if ([c respondsToSelector:tap]) { ((void (*)(id, SEL, id, id))objc_msgSend)(c, tap, NCGet(c, @"buttonView"), nil); NCLog(@"module %@: pressed", module); return YES; }
    if (NCCan(m, @"isSelected") && NCTell(m, @"setSelected:", !NCYes(m, @"isSelected"))) { NCCall(m, @"refreshState"); NCLog(@"module %@: switched", module); return YES; }
    SEL open = NSSelectorFromString(@"handleTapWithTouchType:"); if ([m respondsToSelector:open]) { ((void (*)(id, SEL, NSInteger))objc_msgSend)(m, open, 0); NCLog(@"module %@: opened", module); return YES; }
    return NO;
}
static NSString *NCTidy(NSString *n) {      // "CC-WeChatScan" reads better as "WeChat Scan"
    for (NSString *p in @[@"CC-", @"CC "]) if ([n hasPrefix:p]) n = [n substringFromIndex:p.length]; for (NSString *p in @[@"Module", @"CC"]) if ([n hasSuffix:p] && n.length > p.length + 2) n = [n substringToIndex:n.length - p.length];
    n = [n stringByReplacingOccurrencesOfString:@"([a-z])([A-Z])" withString:@"$1 $2" options:NSRegularExpressionSearch range:NSMakeRange(0, n.length)]; n = [n stringByReplacingOccurrencesOfString:@"We Chat" withString:@"WeChat"]; return [n stringByReplacingOccurrencesOfString:@" (history)" withString:@" log"];
}
- (void)findExtras {
    NSUInteger count = self.instances.count; if (count == _modules && _overlay) return; if (_overlay) _modules = count;      // only when a module was added or removed
    static NSArray *mine; if (!mine) mine = @[@"wifi", @"rec", @"mirror", @"music", @"bell", @"focus", @"timer", @"torch", @"low", @"rot", @"cam", @"calc", @"home", @"mag", @"dark", @"scan", @"bright", @"volume", @"song", @"yt", @"spring", @"cpu"];
    NSMutableSet *used = [NSMutableSet set]; for (NSString *k in mine) { NSString *n = [self moduleFor:k]; if (n) [used addObject:n]; }
    NSMutableArray *out = [NSMutableArray array], *names = [NSMutableArray array];
    for (id i in self.instances) {
        NSString *n = NCModuleID(i); if (!n || [used containsObject:n]) continue; id m = NCGet(i, @"module"), c = [self controllerFor:n];
        if (!NCCan(c, @"buttonTapped:forEvent:") && !NCCan(m, @"isSelected") && !NCCan(m, @"handleTapWithTouchType:")) { [names addObject:[n stringByAppendingString:@" (panel)"]]; }
        NCSwitch *w = [NCSwitch new]; w.key = @"mod"; w.module = n; w.hue = @"teal"; NSBundle *b = [NCGet(NCGet(i, @"metadata"), @"moduleBundleURL") isKindOfClass:NSURL.class] ? [NSBundle bundleWithURL:NCGet(NCGet(i, @"metadata"), @"moduleBundleURL")] : nil;
        w.name = NCText([b objectForInfoDictionaryKey:@"CFBundleDisplayName"]) ?: NCText([b objectForInfoDictionaryKey:@"CFBundleName"]) ?: [n componentsSeparatedByString:@"."].lastObject; w.name = NCTidy(w.name);
        UIImage *g = NCGet(m, @"iconGlyph") ?: NCGet(c, @"glyphImage"); if ([g isKindOfClass:UIImage.class] && g.size.width > 1) w.image = [g imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        [out addObject:w]; [names addObject:[NSString stringWithFormat:@"%@ = %@", n, w.name]];
    }
    NSString *line = [names componentsJoinedByString:@", "]; static NSString *said; if (![line isEqual:said]) { said = line; NCLog(@"your other modules: %@", line); } _extras = out;
}

#pragma mark Switches

- (id)radio:(NSString *)name {
    static NSMutableSet *made; static NSMutableArray *kept; if (!made) { made = [NSMutableSet set]; kept = [NSMutableArray array]; } id have = _radios[name]; if (have && (![made containsObject:name] || !_overlay)) return have; Class c = NSClassFromString(name); if (!c) { [[NSBundle bundleWithPath:@"/System/Library/ControlCenter/Bundles/ConnectivityModule.bundle"] load]; c = NSClassFromString(name); } if (!c) return nil;
    NSMutableArray *todo = [NSMutableArray array]; if (_overlay) [todo addObject:_overlay]; id grid = NCGet(_overlay, @"moduleCollectionViewController"); if (grid) [todo addObject:grid]; UIViewController *found = nil;
    for (NSUInteger n = 0; n < todo.count && n < 300 && !found; n++) { if ([todo[n] isKindOfClass:c]) found = todo[n]; [todo addObjectsFromArray:[todo[n] childViewControllers]]; }
    if (!found && have) return have; NCLog(@"%@: %@", name, found ? @"Apple's own button found" : @"made one"); 
    // Apple's hotspot button signs up for settings changes and never signs off: one that goes away takes SpringBoard with it at the next change. So ours stays for good.
    if (found) { if (have) NCCall(have, @"stopObservingStateChanges"); [made removeObject:name]; } else { [made addObject:name]; found = [c new]; if (found) [kept addObject:found]; [found loadViewIfNeeded]; NCCall(found, @"startObservingStateChanges"); [found viewWillAppear:NO]; } if (found) _radios[name] = found; return found;
}
- (id)night { if (!_night) { dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY); _night = [NSClassFromString(@"CBBlueLightClient") new]; } return _night; }
- (id)tone { if (!_tone) { dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY); _tone = [NSClassFromString(@"CBAdaptationClient") new]; } return _tone; }
- (id)drop { if (!_drop) { for (NSString *f in @[@"SharingUI", @"Sharing"]) dlopen([NSString stringWithFormat:@"/System/Library/PrivateFrameworks/%@.framework/%@", f, f].UTF8String, RTLD_LAZY); _drop = [NSClassFromString(@"SFAirDropDiscoveryController") new]; } return _drop; }
static void *NCTelephony(const char *name) { static void *h; if (!h) h = dlopen("/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony", RTLD_LAZY); return h ? dlsym(h, name) : NULL; }
- (id)ringer { return NCGet(NCShared(@"SBMainWorkspace"), @"ringerControl") ?: NCGet(UIApplication.sharedApplication, @"ringerControl") ?: NCShared(@"SBRingerControl"); }

- (NSNumber *)real:(NSString *)k {
    if ([k isEqual:@"wifi"]) return @(NCYes(NCShared(@"SBWiFiManager"), @"wiFiEnabled")); if ([k isEqual:@"bt"]) return @(NCYes(NCShared(@"BluetoothManager"), @"enabled")); if ([k isEqual:@"plane"]) return @(NCYes(NCShared(@"SBAirplaneModeController"), @"isInAirplaneMode"));
    if ([k isEqual:@"cell"]) { Boolean (*get)(void) = NCTelephony("CTCellularDataPlanGetIsEnabled"); return @(get ? get() : NO); }
    if ([k isEqual:@"hot"]) { if (!_overlay && !_radios.count) return nil; id v = [self radio:@"CCUIConnectivityHotspotViewController"]; return v ? @(NCYes(v, @"isEnabled")) : nil; } if ([k isEqual:@"drop"]) return @(NCNum(self.drop, @"discoverableMode", 0) > 0);
    if ([k isEqual:@"vpn"]) return @(NCOnVPN()); if ([k isEqual:@"loc"]) return @(CLLocationManager.locationServicesEnabled); if ([k isEqual:@"rot"]) return @(NCYes(NCShared(@"SBOrientationLockManager"), @"isUserLocked"));
    if ([k isEqual:@"torch"]) return @([AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo].torchActive); if ([k isEqual:@"low"]) return @(NSProcessInfo.processInfo.lowPowerModeEnabled); if ([k isEqual:@"dark"]) return @(!NCIsDay());
    if ([k isEqual:@"night"]) { uint8_t s[128] = {0}; SEL g = NSSelectorFromString(@"getBlueLightStatus:"); if ([self.night respondsToSelector:g]) ((BOOL (*)(id, SEL, void *))objc_msgSend)(self.night, g, s); return @(s[1] != 0); } if ([k isEqual:@"tone"]) return @(NCYes(self.tone, @"getEnabled"));
    if ([k isEqual:@"white"]) return @(NCYes(NCAccess(), @"reduceWhitePointEnabled")); if ([k isEqual:@"auto"]) { id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("BKEnableALS"), CFSTR("com.apple.backboardd"))); return v ? @([v boolValue]) : @YES; }
    if ([k isEqual:@"bell"]) { NSString *m = [self moduleFor:k]; NSNumber *v = m ? [self moduleState:m] : nil; id r = self.ringer; return v ?: @(NCYes(r, @"isRingerMuted") || NCYes(r, @"_accessibilityIsRingerMuted")); }
    if ([k isEqual:@"moon"]) return @(_focus >= 0); if ([k isEqual:@"rec"]) { NSString *m = [self moduleFor:k]; return m ? [self moduleState:m] : nil; } return nil;
}
- (NSNumber *)state:(NCSwitch *)w { NSString *k = w.module ?: w.key; NSArray *e = _expect[k]; if (e && [e[1] doubleValue] > CACurrentMediaTime()) return e[0]; return _sample ? nil : _known[k]; }
// The page always draws from what is known. Reading happens beside it: the slow ones, which ask other processes, on their own queue.
- (void)readStates {
    if (_sample || _reading) return; _reading = YES; NSMutableDictionary *now = [NSMutableDictionary dictionary]; NSNumber *(^ask)(NSString *) = ^NSNumber *(NSString *k) { @try { return [self real:k]; } @catch (NSException *x) { NCLog(@"%@: %@", k, x.reason); return nil; } };
    for (NSString *k in @[@"wifi", @"bt", @"plane", @"rot", @"low", @"dark", @"hot", @"bell", @"moon", @"rec"]) now[k] = ask(k); for (NCSwitch *w in _extras) @try { now[w.module] = [self moduleState:w.module]; } @catch (NSException *x) { NCLog(@"%@: %@", w.module, x.reason); }
    NSMutableDictionary *words = [NSMutableDictionary dictionary]; for (NSString *k in @[@"wifi", @"bt", @"net"]) words[k] = [self words:k]; (void)self.night; (void)self.tone; (void)self.drop;
    dispatch_async(NCQueue(), ^{ @autoreleasepool {
        NSMutableDictionary *slow = [NSMutableDictionary dictionary]; for (NSString *k in @[@"cell", @"vpn", @"loc", @"torch", @"night", @"tone", @"drop", @"white", @"auto"]) slow[k] = ask(k);
        float warm = -1, level = 0; SEL g = NSSelectorFromString(@"getStrength:"), l = NSSelectorFromString(@"reduceWhitePointLevel"); if ([self->_night respondsToSelector:g] && !((BOOL (*)(id, SEL, float *))objc_msgSend)(self->_night, g, &warm)) warm = -1; id access = NCAccess(); if ([access respondsToSelector:l]) level = ((float (*)(id, SEL))objc_msgSend)(access, l); BOOL less = [slow[@"white"] boolValue];
        dispatch_async(dispatch_get_main_queue(), ^{ [now addEntriesFromDictionary:slow]; self->_reading = NO; self->_known = now; self->_words = words; [self readSound]; if (CACurrentMediaTime() - self->_touched > 1) { if (warm >= 0) self->_warmth = warm; self->_white = less ? MAX(0, MIN(1, 1 - (level - .25) / .75)) : 1; } if (self.changed) self.changed(); });
    } });
}
- (NSString *)detail:(NSString *)k { return _sample ? [self words:k] : _words[k] ?: @""; }
- (NSString *)words:(NSString *)k {
    if ([k isEqual:@"wifi"]) { if (_sample) return @"Home 5 GHz"; return NCText(NCGet(NCShared(@"SBWiFiManager"), @"currentNetworkName")) ?: NCYes(NCShared(@"SBWiFiManager"), @"wiFiEnabled") ? @"Not connected" : @"Off"; }
    if ([k isEqual:@"net"]) { if (_sample) return @"Home 5 GHz"; NSString *n = NCText(NCGet(NCShared(@"SBWiFiManager"), @"currentNetworkName")); if (n) return n; for (NCSim *s in _sims) if (s.data) return s.name; return @"Network"; }
    if ([k isEqual:@"bt"]) { if (_sample) return @"Off"; id b = NCShared(@"BluetoothManager"); if (!NCYes(b, @"enabled")) return @"Off"; NSArray *all = NCGet(b, @"connectedDevices"); if (![all isKindOfClass:NSArray.class] || !all.count) return @"On"; return all.count == 1 ? NCText(NCGet(all[0], @"name")) ?: @"1 device" : [NSString stringWithFormat:@"%lu devices", (unsigned long)all.count]; }
    return @"";
}
- (void)later:(NSString *)message { if (self.say) self.say(message); }
- (void)open:(NSString *)app url:(NSString *)url {
    NSMutableDictionary *o = [@{ @"__UnlockDevice": @YES, @"__PromptUnlockDevice": @YES } mutableCopy]; if (url) o[@"__PayloadURL"] = [NSURL URLWithString:url];
    id service = NCGet(NSClassFromString(@"FBSSystemService"), @"sharedService"); SEL s = NSSelectorFromString(@"openApplication:options:withResult:"); void (^other)(void) = ^{ id space = NCGet(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace"); SEL t = NSSelectorFromString(@"openApplicationWithBundleID:"); if ([space respondsToSelector:t]) ((BOOL (*)(id, SEL, id))objc_msgSend)(space, t, app); };
    void (^go)(void) = ^{ if ([service respondsToSelector:s]) ((void (*)(id, SEL, id, id, id))objc_msgSend)(service, s, app, o, ^(NSError *e) { NCLog(@"open %@: %@", app, e ?: @"ok"); if (e) dispatch_async(dispatch_get_main_queue(), other); }); else other(); };
    if (self.close) self.close(nil); go();
}
- (BOOL)installed:(NSString *)app { id space = NCGet(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace"); SEL s = NSSelectorFromString(@"applicationIsInstalled:"); return [space respondsToSelector:s] && ((BOOL (*)(id, SEL, id))objc_msgSend)(space, s, app); }

- (void)tap:(NCSwitch *)w {
    NSString *k = w.key; NCBump(UIImpactFeedbackStyleLight); NSNumber *now = [self state:w];
    if (_sample) { if (now || ![@[@"cam", @"calc", @"home", @"mag", @"spring", @"shot"] containsObject:k]) _expect[w.module ?: k] = @[@(!now.boolValue), @(DBL_MAX)]; if (self.changed) self.changed(); return; }
    static NSDictionary *sure; if (!sure) sure = @{ @"spring": @"Tap again to respring", @"safe": @"Tap again for safe mode", @"power": @"Tap again to restart the iPhone. You will need to jailbreak again.", @"close": @"Tap again to close all apps" };
    if (sure[k] && ![_armed isEqual:k]) { _armed = k; [self later:sure[k]]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if ([self->_armed isEqual:k]) self->_armed = nil; }); return; }
    _armed = nil; NSUInteger turn = ++_taps; if (now) _expect[w.module ?: k] = @[@(!now.boolValue), @(CACurrentMediaTime() + ([k isEqual:@"hot"] ? 3 : 1.2))];
    BOOL ok = NO; @try { ok = [self act:w on:!now.boolValue]; } @catch (NSException *e) { NCLog(@"%@: %@", k, e.reason); }
    if (!ok) { [_expect removeObjectForKey:w.module ?: k]; NCLog(@"%@: nothing on this iOS could do it", w.module ?: k); }
    if (self.changed) self.changed(); BOOL want = !now.boolValue;
    for (NSNumber *t in @[@.4, @1.4, @4]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(t.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (t.doubleValue < 3) { [self readStates]; return; } if (now && ok && turn == self->_taps) { NSNumber *is = [self state:w]; NCLog(@"%@: asked for %d, is %@", w.module ?: k, want, is); } });
}
- (BOOL)act:(NCSwitch *)w on:(BOOL)on {
    NSString *k = w.key; UIApplication *board = UIApplication.sharedApplication;
    if (w.module) { if ([self press:w.module]) return YES; if (self.expand) self.expand(w.module); return YES; }
    if ([k isEqual:@"wifi"]) return NCTell(NCShared(@"SBWiFiManager"), @"setWiFiEnabled:", on);
    if ([k isEqual:@"bt"]) { id b = NCShared(@"BluetoothManager"); BOOL p = NCTell(b, @"setPowered:", on), e = NCTell(b, @"setEnabled:", on); return p || e; }
    if ([k isEqual:@"plane"]) return NCTell(NCShared(@"SBAirplaneModeController"), @"setInAirplaneMode:", on);
    if ([k isEqual:@"cell"]) { void (*set)(Boolean) = NCTelephony("CTCellularDataPlanSetIsEnabled"); if (!set) return NO; set(on); return YES; }
    if ([k isEqual:@"hot"]) { id v = [self radio:@"CCUIConnectivityHotspotViewController"]; SEL s = NSSelectorFromString(@"buttonTapped:"); if (![v respondsToSelector:s]) return NO; ((void (*)(id, SEL, id))objc_msgSend)(v, s, NCGet(v, @"button")); return YES; }
    if ([k isEqual:@"drop"]) {
        SEL s = NSSelectorFromString(@"setDiscoverableMode:"); if (![self.drop respondsToSelector:s]) return NO; NSInteger next = (NCNum(self.drop, @"discoverableMode", 0) + 1) % 3; ((void (*)(id, SEL, NSInteger))objc_msgSend)(self.drop, s, next);
        _expect[k] = @[@(next > 0), @(CACurrentMediaTime() + 1.2)]; [self later:@[@"AirDrop off", @"AirDrop: contacts only", @"AirDrop: everyone"][next]]; return YES;
    }
    if ([k isEqual:@"vpn"]) { [_expect removeObjectForKey:k]; [self open:@"com.apple.Preferences" url:@"prefs:root=General&path=VPN"]; return YES; }
    if ([k isEqual:@"loc"]) return NCTell(CLLocationManager.class, @"setLocationServicesEnabled:", on);
    if ([k isEqual:@"rot"]) return NCCall(NCShared(@"SBOrientationLockManager"), on ? @"lock" : @"unlock");
    if ([k isEqual:@"torch"]) { AVCaptureDevice *d = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo]; if (!d.hasTorch || !d.torchAvailable || ![d lockForConfiguration:nil]) return NO; BOOL done = YES; if (on) done = [d setTorchModeOnWithLevel:1 error:nil]; else d.torchMode = AVCaptureTorchModeOff; [d unlockForConfiguration]; return done; }
    if ([k isEqual:@"low"]) {
        dlopen("/System/Library/PrivateFrameworks/LowPowerMode.framework/LowPowerMode", RTLD_LAZY); id p = NCShared(@"_PMLowPowerMode"); SEL s = NSSelectorFromString(@"setPowerMode:fromSource:"); if ([p respondsToSelector:s]) { ((void (*)(id, SEL, NSInteger, id))objc_msgSend)(p, s, on, @"SpringBoard"); return YES; }
        id old = NCGet(NSClassFromString(@"_CDBatterySaver"), @"batterySaver"); s = NSSelectorFromString(@"setPowerMode:error:"); if (![old respondsToSelector:s]) return NO; ((BOOL (*)(id, SEL, NSInteger, id *))objc_msgSend)(old, s, on, NULL); return YES;
    }
    if ([k isEqual:@"dark"]) return NCCall(NCShared(@"UIUserInterfaceStyleArbiter"), @"toggleCurrentStyle");
    if ([k isEqual:@"night"]) return NCTell(self.night, @"setEnabled:", on);
    if ([k isEqual:@"tone"]) return NCTell(self.tone, @"setEnabled:", on);
    if ([k isEqual:@"mute"]) { static float was; if (on) { was = _volume; self.volume = 0; } else self.volume = was > .01 ? was : .3; return YES; }
    if ([k hasPrefix:@"nc"]) { id d = NCHeadphones(); if (!d) return NO; int mode = [k substringFromIndex:2].intValue; for (int i = 1; i < 4; i++) _expect[[NSString stringWithFormat:@"nc%d", i]] = @[@(i == mode), @(CACurrentMediaTime() + 1.5)]; ((void (*)(id, SEL, unsigned))objc_msgSend)(d, NSSelectorFromString(@"setListeningMode:"), mode); return YES; }
    if ([k isEqual:@"white"]) { if (on) { SEL l = NSSelectorFromString(@"reduceWhitePointLevel"); float v = [NCAccess() respondsToSelector:l] ? ((float (*)(id, SEL))objc_msgSend)(NCAccess(), l) : .5; _white = MAX(0, MIN(.95, 1 - (v - .25) / .75)); } else _white = 1; _touched = CACurrentMediaTime(); return NCTell(NCAccess(), @"setReduceWhitePointEnabled:", on); }
    if ([k isEqual:@"auto"]) { void (*set)(int) = NCBackBoard("BKSDisplayBrightnessSetAutoBrightnessEnabled"); if (!set) return NO; set(on); CFPreferencesSetAppValue(CFSTR("BKEnableALS"), on ? kCFBooleanTrue : kCFBooleanFalse, CFSTR("com.apple.backboardd")); CFPreferencesAppSynchronize(CFSTR("com.apple.backboardd")); return YES; }
    if ([k isEqual:@"bell"]) {
        NSString *m = [self moduleFor:k]; if (m && [self press:m]) return YES; id r = self.ringer; SEL a = NSSelectorFromString(@"setRingerMuted:withFeedback:reason:clientType:"), b = NSSelectorFromString(@"setRingerMuted:");
        if ([r respondsToSelector:a]) { ((void (*)(id, SEL, BOOL, BOOL, id, unsigned))objc_msgSend)(r, a, on, NO, @"Next Control", 0); return YES; } if ([r respondsToSelector:b]) { ((void (*)(id, SEL, BOOL))objc_msgSend)(r, b, on); return YES; } return NO;
    }
    if ([k isEqual:@"moon"]) { [_expect removeObjectForKey:k]; [self pickFocus:_focus >= 0 ? _focus : 0]; return YES; }
    if ([@[@"rec", @"mirror", @"music"] containsObject:k]) {
        NSString *m = [self moduleFor:k]; if (!m) { [self later:[NSString stringWithFormat:@"Add %@ to Control Center in Settings first", [k isEqual:@"rec"] ? @"Screen Recording" : [k isEqual:@"mirror"] ? @"Screen Mirroring" : @"Music Recognition"]]; return YES; }
        if (![k isEqual:@"mirror"] && [self press:m]) return YES; if (self.expand) self.expand(m); return YES;
    }
    if ([k isEqual:@"yt"]) { NSString *m = [self moduleFor:k]; if (m && [self press:m]) return YES; }
    if ([k isEqual:@"timer"]) { NSString *m = [self moduleFor:k]; if (m && [self press:m]) return YES; [self open:@"com.apple.mobiletimer" url:@"clock-timer:"]; return YES; }
    NSDictionary *apps = @{ @"cam": @"com.apple.camera", @"calc": @"com.apple.calculator", @"home": @"com.apple.Home", @"mag": @"com.apple.Magnifier", @"yt": @"com.google.ios.youtube", @"scan": @"com.apple.BarcodeScanner" };
    if (apps[k]) { [self open:apps[k] url:nil]; return YES; }
    if ([k isEqual:@"ai"]) { for (NSString *a in @[@"com.anthropic.claude", @"com.openai.chat"]) if ([self installed:a]) { [self open:a url:nil]; return YES; } [self later:@"No Claude or ChatGPT app found"]; return YES; }
    if ([k isEqual:@"shot"]) { [self away:^{ NCCall(board, @"takeScreenshot"); }]; return YES; }
    if ([k isEqual:@"text"]) { [self away:^{ [self grabText]; }]; return YES; }
    if ([k isEqual:@"cpu"]) { [self later:[NSString stringWithFormat:@"CPU %.0f%%, RAM %.1f of %.0f GB, battery %.0f°", _stats.cpu * 100, _stats.ramUsed / 1073741824, ceil(_stats.ramTotal / 1073741824), _stats.temp]]; return YES; }
    if ([k isEqual:@"close"]) { [self closeApps]; return YES; }
    if ([k isEqual:@"clean"]) { [self later:@"Refreshing the app list"]; [self uicache]; return YES; }
    if ([k isEqual:@"spring"]) { [self respring]; return YES; }
    if ([k isEqual:@"safe"]) { [[NSData data] writeToFile:@"/var/mobile/.eksafemode" atomically:NO]; [self respring]; return YES; }
    if ([k isEqual:@"power"]) { id s = NCShared(@"FBSystemService"); SEL r = NSSelectorFromString(@"shutdownAndReboot:"); if (![s respondsToSelector:r]) return NO; ((void (*)(id, SEL, BOOL))objc_msgSend)(s, r, YES); return YES; }
    return NO;
}
- (void)hold:(NCSwitch *)w {
    if (_sample) return; NCBump(UIImpactFeedbackStyleMedium);
    static NSDictionary *pages; if (!pages) pages = @{ @"wifi": @"WIFI", @"cell": @"MOBILE_DATA_SETTINGS_ID", @"bt": @"Bluetooth", @"hot": @"INTERNET_TETHERING", @"plane": @"AIRPLANE_MODE", @"drop": @"General&path=AIRDROP_LINK", @"vpn": @"General&path=VPN", @"loc": @"Privacy&path=LOCATION",
        @"night": @"DISPLAY&path=BLUE_LIGHT", @"tone": @"DISPLAY", @"auto": @"ACCESSIBILITY", @"white": @"ACCESSIBILITY", @"nc1": @"Bluetooth", @"nc2": @"Bluetooth", @"nc3": @"Bluetooth", @"mute": @"Sounds" };
    static NSDictionary *rest; if (!rest) rest = @{ @"low": @"BATTERY_USAGE", @"bell": @"Sounds", @"moon": @"DO_NOT_DISTURB", @"dark": @"DISPLAY" };      // only when Apple has no panel for it
    NSString *page = w.module ? nil : pages[w.key], *m = page ? nil : w.module ?: [self moduleFor:w.key]; if (m) { if (self.expand) self.expand(m); return; } if (!page) page = rest[w.key];
    if (page) [self open:@"com.apple.Preferences" url:[@"prefs:root=" stringByAppendingString:page]]; else [self later:@"No settings page for this one"];
}

#pragma mark Actions

- (void)away:(void (^)(void))then { void (^soon)(void) = ^{ dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), dispatch_get_main_queue(), then); }; if (self.close) self.close(soon); else soon(); }
- (void)grabText {
    UIImage *(*grab)(void) = dlsym(RTLD_DEFAULT, "_UICreateScreenUIImage"); UIImage *shot = grab ? grab() : nil; if (!shot.CGImage) { NCLog(@"grab text: no picture of the screen"); return; }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ @autoreleasepool {
        dlopen("/System/Library/Frameworks/Vision.framework/Vision", RTLD_LAZY); NSError *e = nil; VNRecognizeTextRequest *r = nil;
        for (int i = 0; i < 3 && !r.results.count; i++) {      // SpringBoard may not use the neural engine: the processor first, then the lighter reader
            e = nil; r = [NSClassFromString(@"VNRecognizeTextRequest") new]; r.usesCPUOnly = i != 2; r.recognitionLevel = i == 1 ? VNRequestTextRecognitionLevelFast : VNRequestTextRecognitionLevelAccurate; r.usesLanguageCorrection = i != 1; VNImageRequestHandler *h = [[NSClassFromString(@"VNImageRequestHandler") alloc] initWithCGImage:shot.CGImage options:@{}]; if (r && h) [h performRequests:@[r] error:&e]; NCLog(@"grab text, way %d: %lu lines %@", i + 1, (unsigned long)r.results.count, e.localizedDescription ?: @"");
        }
        NSMutableArray *lines = [NSMutableArray array]; for (VNRecognizedTextObservation *o in r.results) { NSString *t = [o topCandidates:1].firstObject.string; if (t.length) [lines addObject:t]; } NSString *text = [lines componentsJoinedByString:@"\n"]; NCLog(@"grab text: %lu lines %@", (unsigned long)lines.count, e ?: @"");
        dispatch_async(dispatch_get_main_queue(), ^{ if (text.length) UIPasteboard.generalPasteboard.string = text; [self banner:text.length ? [NSString stringWithFormat:@"Copied %lu lines of text", (unsigned long)lines.count] : @"No text found on the screen"]; UINotificationFeedbackGenerator *g = [UINotificationFeedbackGenerator new]; [g notificationOccurred:text.length ? UINotificationFeedbackTypeSuccess : UINotificationFeedbackTypeWarning]; });
    } });
}
- (void)banner:(NSString *)text {
    static UIWindow *w; UIWindowScene *scene = nil; for (UIScene *s in UIApplication.sharedApplication.connectedScenes) if ([s isKindOfClass:UIWindowScene.class] && (!scene || s.activationState == UISceneActivationStateForegroundActive)) scene = (id)s; if (!scene) return;
    w.hidden = YES; w = [[UIWindow alloc] initWithWindowScene:scene]; w.windowLevel = UIWindowLevelAlert + 50; w.userInteractionEnabled = NO; CGSize z = UIScreen.mainScreen.bounds.size; UILabel *l = [UILabel new]; l.text = text; l.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]; l.textColor = UIColor.whiteColor; l.textAlignment = NSTextAlignmentCenter;
    CGFloat wide = ceil([l sizeThatFits:z].width) + 40; w.frame = CGRectMake((z.width - wide) / 2, 62, wide, 42); l.frame = w.bounds; l.layer.cornerRadius = 21; l.clipsToBounds = YES; l.backgroundColor = [UIColor colorWithWhite:.08 alpha:.94]; [w addSubview:l]; w.hidden = NO; w.alpha = 0; UIWindow *mine = w;
    [UIView animateWithDuration:.25 animations:^{ mine.alpha = 1; } completion:^(__unused BOOL f) { [UIView animateWithDuration:.3 delay:2 options:0 animations:^{ mine.alpha = 0; } completion:^(__unused BOOL g) { mine.hidden = YES; if (w == mine) w = nil; }]; }];
}
- (void)closeApps {
    NSArray *all = NCGet(NCShared(@"SBApplicationController"), @"runningApplications"); id service = NCGet(NSClassFromString(@"FBSSystemService"), @"sharedService"); SEL kill = NSSelectorFromString(@"terminateApplication:forReason:andReport:withDescription:"); id playing = NCGet(NCGet(NCShared(@"SBMediaController"), @"nowPlayingApplication"), @"bundleIdentifier"); if (!_playing) playing = nil;
    id cards = NCGet(NSClassFromString(@"SBMainSwitcherControllerCoordinator"), @"sharedInstance") ?: NCShared(@"SBMainSwitcherViewController"); SEL drop = NSSelectorFromString(@"_deleteAppLayoutsMatchingBundleIdentifier:"); NSInteger n = 0;
    for (id a in all) { NSString *b = NCText(NCGet(a, @"bundleIdentifier")); if (!b || [b isEqual:playing] || [b isEqual:@"com.apple.springboard"]) continue; if ([cards respondsToSelector:drop]) ((void (*)(id, SEL, id))objc_msgSend)(cards, drop, b); if ([service respondsToSelector:kill]) { ((void (*)(id, SEL, id, NSInteger, BOOL, id))objc_msgSend)(service, kill, b, 1, NO, @"Next Control"); n++; } }
    NCLog(@"closed %ld apps, cards %d, kept %@", (long)n, [cards respondsToSelector:drop], playing); [self later:[NSString stringWithFormat:playing ? @"Closed %ld apps, music keeps playing" : @"Closed %ld apps", (long)n]];
}
- (void)respring {
    NCSetPref(@"starts", @0); Class action = NSClassFromString(@"SBSRelaunchAction"); SEL make = NSSelectorFromString(@"actionWithReason:options:targetURL:"), send = NSSelectorFromString(@"sendActions:withResult:"); id service = NCGet(NSClassFromString(@"FBSSystemService"), @"sharedService");
    if ([action respondsToSelector:make] && [service respondsToSelector:send]) { id a = ((id (*)(id, SEL, id, NSUInteger, id))objc_msgSend)(action, make, @"Next Control", 1 << 2, nil); if (a) ((void (*)(id, SEL, id, id))objc_msgSend)(service, send, [NSSet setWithObject:a], nil); }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(0); });
}
- (void)uicache {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        Dl_info me = {0}; dladdr((const void *)&NCQueue, &me); NSString *path = me.dli_fname ? @(me.dli_fname) : @"", *root = @""; for (NSString *part in @[@"/usr/lib/", @"/Library/"]) { NSRange r = [path rangeOfString:part]; if (r.location != NSNotFound) { root = [path substringToIndex:r.location]; break; } }
        NSString *tool = [root stringByAppendingString:@"/usr/bin/uicache"]; pid_t pid = 0; int status = 0; char *argv[] = { "uicache", "-a", NULL }, *envp[] = { "PATH=/usr/bin:/bin:/usr/sbin:/sbin", "HOME=/var/mobile", NULL }; int e = posix_spawn(&pid, tool.fileSystemRepresentation, NULL, NULL, argv, envp); if (!e) waitpid(pid, &status, 0);
        BOOL ok = !e && WIFEXITED(status) && !WEXITSTATUS(status); NCLog(@"uicache at %@: %d %d", tool, e, status); dispatch_async(dispatch_get_main_queue(), ^{ [self later:ok ? @"App list refreshed" : @"UICache failed"]; });
    });
}
@end
