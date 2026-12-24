// Apps, sets, notifications and reminders.
#import "Rotor.h"
#import <CommonCrypto/CommonDigest.h>
#import <sys/stat.h>
#import <EventKit/EventKit.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <dlfcn.h>
#import <sqlite3.h>

#pragma mark - Log and settings

static NSMutableArray<NSString *> *gLines;
static dispatch_queue_t RTLogQueue(void) { static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once, ^{ q = dispatch_queue_create("rotor.log", DISPATCH_QUEUE_SERIAL); gLines = [NSMutableArray new]; }); return q; }
void RTLog(NSString *format, ...) {
    va_list args; va_start(args, format); NSString *text = [[NSString alloc] initWithFormat:format arguments:args]; va_end(args);
    NSLog(@"[Rotor] %@", text);
    NSDate *now = NSDate.date;
    dispatch_async(RTLogQueue(), ^{
        static NSDateFormatter *f; if (!f) { f = [NSDateFormatter new]; f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; f.dateFormat = @"HH:mm:ss.SSS"; }
        [gLines addObject:[NSString stringWithFormat:@"%@ %@", [f stringFromDate:now], text]];
        if (gLines.count > 400) [gLines removeObjectsInRange:NSMakeRange(0, 100)];
    });
}
NSString *RTLogText(void) { __block NSString *t; dispatch_sync(RTLogQueue(), ^{ t = [gLines componentsJoinedByString:@"\n"]; }); return t; }

id RTPref(NSString *key) { return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, CFSTR(RT_DOMAIN))); }
void RTSetPref(NSString *key, id value) { CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, CFSTR(RT_DOMAIN)); CFPreferencesAppSynchronize(CFSTR(RT_DOMAIN)); }
NSString *RTHashCode(NSString *code) {
    if (!code.length) return nil; NSString *salt = RTString(RTPref(@"codeSalt"));
    if (!salt.length) { unsigned char r[16]; arc4random_buf(r, sizeof r); NSMutableString *g = [NSMutableString new]; for (int i = 0; i < 16; i++) [g appendFormat:@"%02x", r[i]]; salt = g; RTSetPref(@"codeSalt", salt); }
    NSData *d = [[salt stringByAppendingString:code] dataUsingEncoding:NSUTF8StringEncoding]; unsigned char h[CC_SHA256_DIGEST_LENGTH]; CC_SHA256(d.bytes, (CC_LONG)d.length, h);
    NSMutableString *out = [NSMutableString new]; for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [out appendFormat:@"%02x", h[i]]; return out;
}
@implementation RTPerson @end

@implementation RTApp @end
@implementation RTNote @end
@implementation RTSection
- (NSString *)mark { return [RTFolderMark stringByAppendingString:self.key]; }
@end
static NSInteger RTRingFor(NSString *key) { return [key isEqual:@"fav"] ? 0 : [@[@"social", @"banks", @"dev"] containsObject:key] ? 1 : 2; }

#pragma mark - Data

@interface RTData ()
@property(nonatomic, strong) NSArray<RTApp *> *apps;
@property(nonatomic, strong) NSDictionary<NSString *, RTApp *> *byID;
@property(nonatomic, strong) NSMutableArray<RTSection *> *sections;
@property(nonatomic, strong) NSMutableSet<NSString *> *locked;
@property(nonatomic, strong) LAContext *face;
@property(nonatomic, strong) NSMutableArray<RTNote *> *posted;
@property(nonatomic, strong) NSArray<RTNote *> *reminders;
@property(nonatomic, strong) RTNote *nextEvent;
@property(nonatomic, strong) NSArray<NSString *> *recents;
@property(nonatomic, strong) EKEventStore *store;
@property(nonatomic) dispatch_queue_t work;
@property(nonatomic) BOOL loadingApps, loadingReminders, launching, upgrade;     // upgrade: the sections were saved before there were rings
@end

@implementation RTData { NSDictionary<NSString *, NSNumber *> *_options; NSArray<NSString *> *_order; }
+ (instancetype)shared { static RTData *d; static dispatch_once_t once; dispatch_once(&once, ^{ d = [RTData new]; }); return d; }
- (instancetype)init {
    if ((self = [super init])) { _work = dispatch_queue_create("rotor.data", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)); _posted = [NSMutableArray new]; _apps = @[]; _reminders = @[]; [self loadPrefs]; }
#ifdef RT_SIM
    _sample = YES;
#endif
    return self;
}
- (void)loadIndicators {      // four at most; until some are chosen, the first four this iPhone reports
    NSArray *missing = RTPref(@"missing"), *chosen = RTPref(@"indicators"); _missing = [missing isKindOfClass:NSArray.class] ? missing : @[]; NSMutableArray *show = [NSMutableArray new];
    for (id k in [chosen isKindOfClass:NSArray.class] ? chosen : @[@"cpu", @"ram", @"chip", @"batt", @"health", @"power", @"disk"]) if (show.count < 4 && [RTMeter key:k] && ![show containsObject:k] && (chosen || ![_missing containsObject:k])) [show addObject:k];
    _indicators = show;
}
- (void)loadPrefs {
    CFPreferencesAppSynchronize(CFSTR(RT_DOMAIN));
    id on = RTPref(@"enabled"); _enabled = on ? [on boolValue] : YES;
    _leftHand = [RTPref(@"leftHand") boolValue]; id icons = RTPref(@"icons"); _icons = icons ? MAX(0, MIN(2, [icons integerValue])) : [RTPref(@"realIcons") boolValue] ? RTIconsRound : RTIconsLine;
    id speed = RTPref(@"folderSpeed"); _folderSpeed = [speed isKindOfClass:NSNumber.class] ? MAX(.5, MIN(3, [speed doubleValue])) : 1;
    _shelves = [RTPref(@"homeStyle") isEqual:@"shelves"]; NSArray *order = RTPref(@"shelfOrder"); _order = [order isKindOfClass:NSArray.class] ? order : @[]; id old = RTPref(@"pinFavorites"); _fixedShelf = RTString(RTPref(@"fixedShelf")) ?: old && ![old boolValue] ? @"none" : @"fav"; [self loadIndicators];
    NSArray *locked = RTPref(@"locked"); _locked = [NSMutableSet setWithArray:[locked isKindOfClass:NSArray.class] ? locked : @[]];
    NSMutableDictionary *options = [@{ @"showFeed": @YES, @"showGauges": @YES, @"showEvent": @YES, @"showSettings": @YES, @"showNames": @YES, @"showSpeed": @YES, @"hideIcons": @YES, @"hideDock": @YES, @"hideDots": @YES, @"hideStatusBar": @NO, @"fade": @YES, @"flickUp": @YES, @"lockApps": @NO } mutableCopy];
    for (NSString *k in options.allKeys) { id v = RTPref(k); if ([v respondsToSelector:@selector(boolValue)]) options[k] = @([v boolValue]); }
    _options = options;
    NSArray *recents = RTPref(@"recents"); _recents = [recents isKindOfClass:NSArray.class] ? recents : @[];
    NSArray *saved = RTPref(@"sections"); if (![saved isKindOfClass:NSArray.class] || !saved.count) { _sections = nil; return; }
    NSMutableArray *sections = [NSMutableArray new]; BOOL rings = NO;
    for (NSDictionary *d in saved) {
        if (![d isKindOfClass:NSDictionary.class] || !RTString(d[@"key"])) continue;
        RTSection *n = [RTSection new]; n.key = d[@"key"]; n.name = RTString(d[@"name"]) ?: @"Section"; n.on = [d[@"on"] boolValue] || [n.key isEqual:@"fav"]; n.bids = [d[@"apps"] isKindOfClass:NSArray.class] ? [d[@"apps"] mutableCopy] : [NSMutableArray new]; [sections addObject:n];
        id ring = d[@"ring"]; rings |= ring != nil; n.ring = [ring isKindOfClass:NSNumber.class] ? MAX(0, MIN(2, [ring integerValue])) : RTRingFor(n.key); n.folder = [d[@"folder"] isKindOfClass:NSNumber.class] && [d[@"folder"] boolValue];
    }
    _sections = sections; _upgrade = !rings; [self finishUpgrade];
}
// Rotor 1.0 kept at most 14 apps in a section. The rings have room for all, so the rest join once.
- (void)finishUpgrade {
    if (!_upgrade || !_sections.count || _apps.count < 12) return; _upgrade = NO; NSMutableSet *there = [NSMutableSet new]; for (RTSection *n in _sections) [there addObjectsFromArray:n.bids];
    for (RTApp *a in _apps) if (![there containsObject:a.bid]) { RTSection *n = [self section:a.group] ?: [self section:@"tools"] ?: _sections.lastObject; if (![n.key isEqual:@"fav"]) [n.bids addObject:a.bid]; } [self saveSections];
}
- (BOOL)on:(NSString *)option { return _options[option].boolValue; }
- (void)resetSections { self.sections = nil; RTSetPref(@"sets", nil); if (self.apps.count) { [self fillSections]; [self tell]; } }
- (void)setLeftHand:(BOOL)v { _leftHand = v; RTSetPref(@"leftHand", @(v)); }
- (void)setIcons:(RTIcons)v { _icons = v; RTSetPref(@"icons", @(v)); }
- (void)setIndicators:(NSArray<NSString *> *)v { _indicators = [v subarrayWithRange:NSMakeRange(0, MIN(4, v.count))]; RTSetPref(@"indicators", _indicators); }
- (void)setMissing:(NSArray<NSString *> *)v { if ([_missing isEqual:v]) return; RTSetPref(@"missing", v); [self loadIndicators]; [self tell]; }
- (void)setShelves:(BOOL)v { _shelves = v; RTSetPref(@"homeStyle", v ? @"shelves" : @"rings"); }
- (NSArray<NSString *> *)shelfKeys {      // the saved order first, then whatever is new; Favorites starts at the bottom, near the thumb
    NSMutableArray *there = [NSMutableArray new], *out = [NSMutableArray new]; BOOL folders = NO, fav = NO; for (RTSection *n in self.shownSections) { if (n.folder) folders |= ![self shelfOf:n]; else if ([n.key isEqual:@"fav"]) fav = YES; else [there addObject:n.key]; } if (folders) [there addObject:RTFolderShelf]; if (fav) [there addObject:@"fav"];
    for (id k in _order) if ([there containsObject:k] && ![out containsObject:k]) [out addObject:k]; NSUInteger known = out.count; for (NSString *k in there) if (![out containsObject:k]) { if (known && [out.lastObject isEqual:@"fav"]) [out insertObject:k atIndex:out.count - 1]; else [out addObject:k]; } return out;
}
- (void)setFixedShelf:(NSString *)v { _fixedShelf = [v copy]; RTSetPref(@"fixedShelf", _fixedShelf); }
- (void)setShelfKeys:(NSArray<NSString *> *)v { _order = [v copy]; RTSetPref(@"shelfOrder", _order); }
- (void)setFolderSpeed:(double)v { _folderSpeed = MAX(.5, MIN(3, v)); RTSetPref(@"folderSpeed", @(_folderSpeed)); }
- (void)setEnabled:(BOOL)v { _enabled = v; RTSetPref(@"enabled", @(v)); }
- (void)tell { if (self.changed) self.changed(); }

#pragma mark Apps

static BOOL RTHas(NSString *text, NSArray *words) { for (NSString *w in words) if ([text containsString:w]) return YES; return NO; }

static NSString *RTSymbol(NSString *bid, NSString *name) {
    static NSDictionary *exact; static NSArray *words; static dispatch_once_t once;
    dispatch_once(&once, ^{
        exact = @{ @"com.apple.mobilephone": @"phone.fill", @"com.apple.MobileSMS": @"message.fill", @"com.apple.mobilesafari": @"safari.fill", @"com.apple.camera": @"camera.fill", @"com.apple.mobileslideshow": @"photo.fill", @"com.apple.mobilemail": @"envelope.fill",
            @"com.apple.mobilecal": @"calendar", @"com.apple.Maps": @"map.fill", @"com.apple.mobiletimer": @"clock.fill", @"com.apple.mobilenotes": @"note.text", @"com.apple.Music": @"music.note", @"com.apple.weather": @"cloud.sun.fill", @"com.apple.Preferences": @"gearshape.fill",
            @"com.apple.reminders": @"checklist", @"com.apple.DocumentsApp": @"folder.fill", @"com.apple.AppStore": @"bag.fill", @"com.apple.tv": @"tv.fill", @"com.apple.podcasts": @"mic.fill", @"com.apple.iBooks": @"book.fill", @"com.apple.VoiceMemos": @"waveform", @"com.apple.Passbook": @"wallet.pass.fill",
            @"com.apple.calculator": @"plus.forwardslash.minus", @"com.apple.stocks": @"chart.line.uptrend.xyaxis", @"com.apple.MobileAddressBook": @"person.crop.circle.fill", @"com.apple.Health": @"heart.fill", @"com.apple.Fitness": @"figure.walk", @"com.apple.facetime": @"video.fill", @"com.apple.Bridge": @"applewatch",
            @"com.apple.Home": @"house.fill", @"com.apple.compass": @"location.north.line.fill", @"com.apple.shortcuts": @"square.stack.3d.up.fill", @"com.apple.Translate": @"character.bubble.fill", @"com.apple.findmy": @"location.circle.fill", @"com.apple.news": @"newspaper.fill", @"com.apple.tips": @"lightbulb.fill",
            @"com.apple.measure": @"ruler.fill", @"com.apple.Magnifier": @"plus.magnifyingglass", @"com.apple.MobileStore": @"star.fill", @"net.whatsapp.WhatsApp": @"phone.bubble.left.fill", @"net.whatsapp.WhatsAppSMB": @"phone.bubble.left.fill" };
        words = @[@[@"filza", @"folder.fill"], @[@"sileo", @"shippingbox.fill"], @[@"zebra", @"shippingbox.fill"], @[@"nexio", @"shippingbox.fill"], @[@"trollstore", @"key.fill"], @[@"term", @"terminal.fill"], @[@"ssh", @"terminal.fill"], @[@"github", @"arrow.triangle.branch"], @[@"nexabuild", @"hammer.fill"], @[@"build", @"hammer.fill"],
            @[@"lens", @"eye.fill"], @[@"ledger", @"chart.bar.fill"], @[@"accountant", @"percent"], @[@"cast", @"play.rectangle.fill"], @[@"youtube", @"play.rectangle.fill"], @[@"netflix", @"play.rectangle.fill"], @[@"vpn", @"lock.shield.fill"], @[@"bank", @"building.columns.fill"], @[@"wallet", @"wallet.pass.fill"], @[@"pay", @"creditcard.fill"],
            @[@"excel", @"tablecells.fill"], @[@"xero", @"chart.bar.fill"], @[@"outlook", @"envelope.fill"], @[@"gmail", @"envelope.fill"], @[@"teams", @"person.3.fill"], @[@"zoom", @"video.fill"], @[@"instagram", @"camera.circle.fill"], @[@"tiktok", @"music.note.tv.fill"], @[@"facebook", @"person.2.fill"], @[@"telegram", @"paperplane.fill"],
            @[@"messenger", @"bubble.left.fill"], @[@"snapchat", @"bolt.circle.fill"], @[@"drive", @"externaldrive.fill"], @[@"chatgpt", @"bubble.left.and.bubble.right.fill"], @[@"claude", @"sparkles"], @[@"translate", @"character.bubble.fill"], @[@"map", @"map.fill"], @[@"scan", @"doc.viewfinder.fill"], @[@"trade", @"chart.line.uptrend.xyaxis"],
            @[@"dopamine", @"bolt.fill"], @[@"roothide", @"bolt.fill"], @[@"quickfloat", @"square.on.square"], @[@"admin", @"key.fill"], @[@"log", @"doc.text.fill"], @[@"chrome", @"globe"], @[@"browser", @"globe"], @[@"spotify", @"music.note"], @[@"uber", @"car.fill"], @[@"talabat", @"takeoutbag.and.cup.and.straw.fill"], @[@"amazon", @"cart.fill"]];
    });
    if (exact[bid]) return exact[bid];
    NSString *t = [NSString stringWithFormat:@"%@ %@", bid, name].lowercaseString;
    for (NSArray *w in words) if ([t containsString:w[0]]) return w[1];
    return nil;   // no symbol: the hole shows the app's initials
}
static NSString *RTGroup(NSString *bid, NSString *name, NSString *genre) {
    NSString *t = [NSString stringWithFormat:@"%@ %@", bid, name].lowercaseString, *g = (genre ?: @"").lowercaseString;
    if (RTHas(t, @[@"whatsapp", @"messenger", @"facebook", @"instagram", @"telegram", @"snapchat", @"picaboo", @"tiktok", @"musically", @"tweetie", @"twitter", @"linkedin", @"discord", @"signal", @"viber", @"botim", @"com.imo", @"reddit", @"barcelona", @"wechat", @"tencent.xin", @"mobilesms", @"facetime", @"skype", @"pinterest"])) return @"social";
    if (RTHas(t, @[@"filza", @"sileo", @"zebra", @"trollstore", @"newterm", @"terminal", @"ssh", @"github", @"roothide", @"dopamine", @"nexa", @"nexio", @"nextsolution", @"nextjailbreak", @"zeshan", @"shortcuts", @"claude", @"chatgpt", @"openai", @"testflight"]) && !RTHas(t, @[@"ledger", @"accountant", @"cast", @"trade"])) return @"dev";
    if (RTHas(t, @[@"ledger", @"accountant", @"xero", @"excel", @"outlook", @"teams", @"office", @"mobilemail", @"mobilecal", @"mobilenotes", @"reminders", @"documentsapp", @"gmail", @"drive", @"zoom", @"slack", @"notion", @"pdf", @"scanner"])) return @"work";
    if (RTHas(t, @[@"bank", @"qnb", @"cbq", @"dukhan", @"masraf", @"rayan", @"qiib", @"ahli", @"passbook", @"paypal", @"wise", @"revolut", @"trade", @"stocks", @"binance", @"ooredoo money", @"fawran"]) || RTHas(g, @[@"finance"])) return @"banks";
    if (RTHas(g, @[@"social"])) return @"social";
    if (RTHas(t, @[@"cast", @"youtube", @"com.apple.music", @"slideshow", @"camera", @"com.apple.tv", @"podcast", @"ibooks", @"voicememos", @"netflix", @"spotify", @"shahid", @"motion"]) || RTHas(g, @[@"photo", @"entertainment", @"music", @"news", @"games", @"book", @"sports"])) return @"media";
    if (RTHas(t, @[@"amazon", @"talabat", @"snoonu", @"noon", @"uber", @"careem", @"maps", @"waze", @"airways", @"booking", @"airbnb", @"ebay", @"aliexpress", @"appstore", @"mobilestore"]) || RTHas(g, @[@"shopping", @"food", @"travel", @"navigation"])) return @"shop";
    if (RTHas(g, @[@"business", @"productivity"])) return @"work"; if (RTHas(g, @[@"developer"])) return @"dev";
    return @"tools";
}

static NSDate *RTBorn(NSString *path) { struct stat s; return path.length && !stat(path.fileSystemRepresentation, &s) && s.st_birthtimespec.tv_sec > 1300000000 ? [NSDate dateWithTimeIntervalSince1970:s.st_birthtimespec.tv_sec] : nil; }
static NSDate *RTAdded(id proxy, RTKind kind, NSString *path) {      // an update brings a new bundle, but the folder with the app's data stays
    if (kind == RTKindSystem) return nil; if (kind == RTKindPackage) return RTBorn(path); id data = RTGet(proxy, @"dataContainerURL"); NSString *where = [data isKindOfClass:NSURL.class] ? [data path] : nil; return ([where containsString:@"/Containers/Data/"] ? RTBorn(where) : nil) ?: RTBorn(path.stringByDeletingLastPathComponent);
}
- (NSArray<RTApp *> *)readApps {
    NSMutableArray *out = [NSMutableArray new]; NSMutableSet *seen = [NSMutableSet new];
    void (^put)(NSString *, NSString *, NSString *, NSString *) = ^(NSString *bid, NSString *name, NSString *genre, NSString *path) {
        RTApp *a = [RTApp new]; a.bid = bid; a.name = name; a.genre = genre; a.symbol = RTSymbol(bid, name); a.group = RTGroup(bid, name, genre); a.kind = [path containsString:@"jbroot"] || [path containsString:@"/var/jb/"] || [path containsString:@"/preboot/"] ? RTKindPackage : [path containsString:@"/Bundle/Application/"] ? RTKindNormal : RTKindSystem;
        NSString *first = [[name substringToIndex:1] stringByFoldingWithOptions:NSDiacriticInsensitiveSearch locale:nil].uppercaseString;
        a.letter = [first compare:@"A"] != NSOrderedAscending && [first compare:@"Z"] != NSOrderedDescending && first.length == 1 ? first : @"#";
        [out addObject:a]; [seen addObject:bid];
    };
#ifdef RT_SIM
    for (NSString *line in [@"net.whatsapp.WhatsApp=WhatsApp,com.apple.mobilephone=Phone,com.apple.camera=Camera,com.apple.mobilesafari=Safari,com.apple.MobileSMS=Messages,com.apple.Maps=Maps,com.apple.mobileslideshow=Photos,com.apple.mobilemail=Mail,com.apple.mobilecal=Calendar,com.apple.Preferences=Settings,com.apple.reminders=Reminders,com.nextsolution.nexabuild=NexaBuild,com.nextsolution.nexio=Nexio,uk.zeshanbarvi.nextcast=Next Cast,com.nextsolution.nextledger=Next Ledger,com.tigisoftware.Filza=Filza,org.coolstar.SileoStore=Sileo,com.opa334.TrollStore=TrollStore,com.github.stormbreaker.prod=GitHub,ws.hbang.Terminal=NewTerm,com.nextsolution.nexalens=Nexa Lens,com.google.ios.youtube=YouTube,com.apple.Music=Music,com.apple.tv=TV,com.apple.podcasts=Podcasts,com.burbn.instagram=Instagram,com.xero.xero=Xero,com.microsoft.Office.Excel=Excel,com.apple.calculator=Calculator,com.apple.stocks=Stocks,com.apple.Passbook=Wallet,qa.example.bank=Bank,com.apple.weather=Weather,com.apple.mobiletimer=Clock,com.apple.mobilenotes=Notes,com.apple.AppStore=App Store,com.example.duolingo=Duolingo,com.example.uber=Uber,com.example.vpn=Turkey VPN,com.example.zain=Ooredoo,com.example.kahoot=Kahoot" componentsSeparatedByString:@","]) { NSArray *p = [line componentsSeparatedByString:@"="]; put(p[0], p[1], nil, [p[0] hasPrefix:@"com.apple."] ? @"/Applications/" : @"/Bundle/Application/"); }
    { NSDictionary *hours = @{ @"com.nextsolution.nexalens": @.2, @"com.example.vpn": @2, @"com.nextsolution.nextledger": @27, @"com.github.stormbreaker.prod": @75, @"com.example.duolingo": @120 }; int n = 9; for (RTApp *a in out) if (a.kind != RTKindSystem && ![a.bid isEqual:@"com.example.zain"]) a.added = [NSDate dateWithTimeIntervalSinceNow:-3600 * (hours[a.bid] ? [hours[a.bid] doubleValue] : 24 * (n += 6))]; }
#else
    id space = RTGet(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace");
    NSArray *proxies = RTGet(space, @"allInstalledApplications") ?: RTGet(space, @"allApplications");
    for (id p in proxies) {
        NSString *bid = RTString(RTGet(p, @"bundleIdentifier")) ?: RTString(RTGet(p, @"applicationIdentifier")), *name = RTString(RTGet(p, @"localizedName"));
        if (!bid || !name || [seen containsObject:bid] || RTYes(p, @"isLaunchProhibited") || RTYes(p, @"isPlaceholder")) continue;
        NSArray *tags = RTGet(p, @"appTags"); BOOL hidden = NO;
        if ([tags isKindOfClass:NSArray.class]) for (id tag in tags) hidden |= [tag isKindOfClass:NSString.class] && ([[tag lowercaseString] containsString:@"hidden"] || [tag containsString:@"Internal"]);
        NSString *type = RTString(RTGet(p, @"applicationType"));
        if (hidden || [type isEqualToString:@"Hidden"] || [type isEqualToString:@"Internal"]) continue;
        id where = RTGet(p, @"bundleURL"); put(bid, name, RTString(RTGet(p, @"genre")), [where isKindOfClass:NSURL.class] ? [where path] : @""); RTApp *a = out.lastObject; a.added = RTAdded(p, a.kind, [where isKindOfClass:NSURL.class] ? [where path] : nil);
    }
#endif
    [out sortUsingComparator:^NSComparisonResult(RTApp *a, RTApp *b) {
        if ([a.letter isEqualToString:@"#"] != [b.letter isEqualToString:@"#"]) return [a.letter isEqualToString:@"#"] ? NSOrderedDescending : NSOrderedAscending;
        NSComparisonResult r = [a.letter compare:b.letter]; return r ?: [a.name localizedCaseInsensitiveCompare:b.name];
    }];
    return out;
}
- (void)reloadApps {
    if (self.loadingApps) return;
    self.loadingApps = YES;
    dispatch_async(self.work, ^{ @autoreleasepool {
        NSArray<RTApp *> *apps = nil; @try { apps = [self readApps]; } @catch (NSException *e) { RTLog(@"apps failed: %@", e); }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.loadingApps = NO; if (!apps.count) return;
            BOOL same = [[apps valueForKey:@"bid"] isEqualToArray:[self.apps valueForKey:@"bid"]] && [[apps valueForKey:@"name"] isEqualToArray:[self.apps valueForKey:@"name"]] && [[apps valueForKey:@"added"] isEqualToArray:[self.apps valueForKey:@"added"]];
            if (same) return;
            self.apps = apps; self.byID = [NSDictionary dictionaryWithObjects:apps forKeys:[apps valueForKey:@"bid"]];
            RTLog(@"%lu apps", (unsigned long)apps.count);
            for (RTNote *n in self.posted) if (self.byID[n.bid ?: @""]) n.title = self.byID[n.bid].name;     // some arrive before the apps are known
            if (!self.sections && apps.count >= 12) [self fillSections];     // a short list means iOS is still starting up
            else if (self.sections) [self finishUpgrade];
            else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self reloadApps]; });
            [self tell];
        });
    } });
}
- (void)fillSections {      // first run only; after that the sections are the user's
    NSMutableArray *sections = [NSMutableArray new]; NSArray *old = RTPref(@"sets"); if (![old isKindOfClass:NSArray.class] || old.count != 4) old = nil;
    for (NSArray *d in @[@[@"fav", @"Favorites"], @[@"social", @"Social"], @[@"banks", @"Banks"], @[@"dev", @"Dev"], @[@"media", @"Media"], @[@"work", @"Work"], @[@"shop", @"Shopping"], @[@"tools", @"Tools"]]) {
        RTSection *n = [RTSection new]; n.key = d[0]; n.name = d[1]; n.on = YES; n.ring = RTRingFor(n.key); n.bids = [NSMutableArray new]; [sections addObject:n];
        if ([n.key isEqual:@"fav"]) {
            if (old) { [n.bids addObjectsFromArray:old[0]]; continue; }          // keep the favorites from test 1
            for (NSString *bid in @[@"net.whatsapp.WhatsApp", @"com.apple.mobilephone", @"com.apple.camera", @"com.apple.mobilesafari", @"com.apple.MobileSMS", @"com.apple.Maps", @"com.apple.mobileslideshow", @"com.apple.mobilemail", @"com.apple.mobilecal"]) if (self.byID[bid]) [n.bids addObject:bid];
            for (RTApp *a in self.apps) if (n.bids.count < 12 && [a.name hasPrefix:@"Nex"] && ![n.bids containsObject:a.bid]) [n.bids addObject:a.bid];
            if (self.byID[@"com.apple.Preferences"]) [n.bids addObject:@"com.apple.Preferences"];
        } else for (RTApp *a in self.apps) if ([a.group isEqual:n.key]) [n.bids addObject:a.bid];
    }
    self.sections = sections; [self saveSections];
}
- (void)saveSections { if (self.sample && !_sections) return; NSMutableArray *plain = [NSMutableArray new]; for (RTSection *n in self.sections) [plain addObject:@{ @"key": n.key, @"name": n.name, @"on": @(n.on), @"ring": @(n.ring), @"folder": @(n.folder), @"apps": [n.bids copy] }]; RTSetPref(@"sections", plain); }
- (NSArray<RTSection *> *)shownSections { NSMutableArray *out = [NSMutableArray new]; for (RTSection *n in self.sections) if (n.on) [out addObject:n]; return out; }
- (NSArray<RTSection *> *)shownIn:(NSInteger)ring { NSMutableArray *out = [NSMutableArray new]; for (RTSection *n in self.sections) if (n.on && n.ring == ring) [out addObject:n]; return out; }
- (RTSection *)makeSection:(NSString *)name folder:(BOOL)folder { RTSection *n = [RTSection new]; n.key = NSUUID.UUID.UUIDString; n.name = name; n.on = YES; n.ring = 2; n.folder = folder; n.bids = [NSMutableArray new]; [self.sections insertObject:n atIndex:0]; [self saveSections]; return n; }
- (RTSection *)favorites { for (RTSection *n in self.sections) if ([n.key isEqual:@"fav"]) return n; return nil; }
- (RTApp *)app:(NSString *)bid { return bid ? self.byID[bid] : nil; }
- (NSArray<RTApp *> *)appsIn:(RTSection *)n { NSMutableArray *out = [NSMutableArray new]; for (NSString *bid in n.bids) if (self.byID[bid] && [self visible:bid]) [out addObject:self.byID[bid]]; return out; }
- (BOOL)isFavorite:(NSString *)bid { return [[self favorites].bids containsObject:bid]; }

#pragma mark People
// Each person has a code and a set of apps. Only the owner sees everything. The codes are stored hashed; the code typed is never kept.

- (RTPerson *)owner { RTPerson *p = [RTPerson new]; p.admin = YES; p.pid = @"owner"; p.name = RTString(RTPref(@"ownerName")) ?: @"You"; return p; }
- (RTPerson *)guest {
    RTPerson *p = [RTPerson new]; p.guest = YES; p.pid = @"guest"; p.name = RTString(RTPref(@"guestName")) ?: @"Guest"; p.codeHash = RTString(RTPref(@"guestCode"));
    NSArray *a = RTPref(@"guestApps"); p.apps = [a isKindOfClass:NSArray.class] ? a : @[@"com.apple.mobilephone", @"com.apple.camera", @"com.apple.calculator"]; return p;
}
- (NSArray<RTPerson *> *)people {
    NSMutableArray *out = [NSMutableArray arrayWithObject:self.owner]; NSArray *saved = RTPref(@"people");
    if ([saved isKindOfClass:NSArray.class]) for (NSDictionary *d in saved) { if (![d isKindOfClass:NSDictionary.class] || !RTString(d[@"pid"])) continue; RTPerson *p = [RTPerson new]; p.pid = d[@"pid"]; p.name = RTString(d[@"name"]) ?: @"Person"; p.codeHash = RTString(d[@"code"]); p.apps = [d[@"apps"] isKindOfClass:NSArray.class] ? d[@"apps"] : @[]; [out addObject:p]; }
    [out addObject:self.guest]; return out;
}
- (void)savePeople {
    NSMutableArray *plain = [NSMutableArray new];
    for (RTPerson *p in self.people) {
        if (p.admin) { RTSetPref(@"ownerName", p.name); continue; }
        if (p.guest) { RTSetPref(@"guestName", p.name); RTSetPref(@"guestApps", p.apps ?: @[]); RTSetPref(@"guestCode", p.codeHash); continue; }
        [plain addObject:@{ @"pid": p.pid, @"name": p.name ?: @"Person", @"apps": p.apps ?: @[], @"code": p.codeHash ?: @"" }];
    }
    RTSetPref(@"people", plain); [self tell];
}
- (RTPerson *)addPerson:(NSString *)name {
    NSMutableArray *saved = [RTPref(@"people") isKindOfClass:NSArray.class] ? [RTPref(@"people") mutableCopy] : [NSMutableArray new];
    NSString *pid = NSUUID.UUID.UUIDString; [saved addObject:@{ @"pid": pid, @"name": name.length ? name : @"Person", @"apps": @[], @"code": @"" }]; RTSetPref(@"people", saved); [self tell];
    for (RTPerson *p in self.people) if ([p.pid isEqual:pid]) return p; return nil;
}
- (void)removePerson:(RTPerson *)person {
    if (!person || person.admin || person.guest) return; NSMutableArray *saved = [NSMutableArray new];
    for (NSDictionary *d in [RTPref(@"people") isKindOfClass:NSArray.class] ? RTPref(@"people") : @[]) if (![d[@"pid"] isEqual:person.pid]) [saved addObject:d];
    RTSetPref(@"people", saved); if ([self.activePerson.pid isEqual:person.pid]) self.activePerson = nil; [self tell];
}
- (NSMutableArray *)peopleDicts { id a = RTPref(@"people"); return [a isKindOfClass:NSArray.class] ? [a mutableCopy] : [NSMutableArray new]; }
- (void)setApps:(NSArray<NSString *> *)apps forPerson:(NSString *)pid {
    if ([pid isEqual:@"guest"]) { RTSetPref(@"guestApps", apps ?: @[]); [self tell]; return; }
    NSMutableArray *out = [NSMutableArray new]; for (NSDictionary *d in [self peopleDicts]) { if ([d[@"pid"] isEqual:pid]) { NSMutableDictionary *m = [d mutableCopy]; m[@"apps"] = apps ?: @[]; [out addObject:m]; } else [out addObject:d]; } RTSetPref(@"people", out); [self tell];
}
- (void)setName:(NSString *)name forPerson:(NSString *)pid {
    name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; if (!name.length) return; if (name.length > 24) name = [name substringToIndex:24];
    if ([pid isEqual:@"owner"]) { RTSetPref(@"ownerName", name); [self tell]; return; } if ([pid isEqual:@"guest"]) { RTSetPref(@"guestName", name); [self tell]; return; }
    NSMutableArray *out = [NSMutableArray new]; for (NSDictionary *d in [self peopleDicts]) { if ([d[@"pid"] isEqual:pid]) { NSMutableDictionary *m = [d mutableCopy]; m[@"name"] = name; [out addObject:m]; } else [out addObject:d]; } RTSetPref(@"people", out); [self tell];
}
- (void)setCode:(NSString *)code forPerson:(NSString *)pid {
    NSString *hash = RTHashCode([code stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]); if ([pid isEqual:@"owner"]) return;
    if ([pid isEqual:@"guest"]) { RTSetPref(@"guestCode", hash); [self tell]; return; }
    NSMutableArray *out = [NSMutableArray new]; for (NSDictionary *d in [self peopleDicts]) { if ([d[@"pid"] isEqual:pid]) { NSMutableDictionary *m = [d mutableCopy]; m[@"code"] = hash ?: @""; [out addObject:m]; } else [out addObject:d]; } RTSetPref(@"people", out); [self tell];
}
- (BOOL)visible:(NSString *)bid { RTPerson *p = self.activePerson; if (!p || p.admin) return YES; return bid && [p.apps containsObject:bid]; }
- (RTPerson *)personForCode:(NSString *)typed {
    NSString *h = RTHashCode(typed); if (!h) return nil; for (RTPerson *p in self.people) if (!p.admin && p.codeHash.length && [p.codeHash isEqualToString:h]) return p; return nil;
}
- (BOOL)codesLock { return [RTPref(@"codesLock") boolValue]; }
- (void)setCodesLock:(BOOL)v { RTSetPref(@"codesLock", @(v)); }
- (void)toggleFavorite:(NSString *)bid { [self isFavorite:bid] ? [self remove:bid from:[self favorites]] : [self add:bid to:[self favorites]]; }
- (void)add:(NSString *)bid to:(RTSection *)n {
    if (!bid || !n || [n.bids containsObject:bid]) return;
    [n.bids addObject:bid]; [self saveSections]; [self tell];
}
- (void)remove:(NSString *)bid from:(RTSection *)n { if (n && bid) { [n.bids removeObject:bid]; [self saveSections]; [self tell]; } }
- (RTSection *)section:(NSString *)key { for (RTSection *n in self.sections) if ([n.key isEqual:key]) return n; return nil; }
- (void)order:(NSArray<NSString *> *)shown in:(RTSection *)n {      // apps that aren't installed right now keep a place at the end
    NSMutableArray *rest = [shown mutableCopy], *all = [NSMutableArray new], *gone = [NSMutableArray new];      // and a folder keeps its place among them
    for (NSString *b in n.bids) { if ([shown containsObject:b]) { if (rest.count) { [all addObject:rest[0]]; [rest removeObjectAtIndex:0]; } } else [RTIsFolder(b) ? all : gone addObject:b]; }
    [all addObjectsFromArray:rest]; [all addObjectsFromArray:gone]; n.bids = all; [self saveSections]; [self tell];
}

#pragma mark Folders on the shelves
// A folder is a section of its own. Its mark among the apps of another section is its place on that shelf; without one it is on the Folders shelf.

- (RTSection *)folderAt:(NSString *)mark { RTSection *f = RTIsFolder(mark) ? [self section:[mark substringFromIndex:RTFolderMark.length]] : nil; return f.folder && f.on ? f : nil; }
- (RTSection *)shelfOf:(RTSection *)f { if (!f) return nil; for (RTSection *n in self.sections) if (n.on && !n.folder && [n.bids containsObject:f.mark]) return n; return nil; }
- (BOOL)keeps:(RTSection *)n { return [n.key isEqual:@"fav"] || (n.folder && [[self shelfOf:n].key isEqual:@"fav"]); }
- (NSArray<NSString *> *)idsIn:(RTSection *)n {
    NSMutableArray *out = [NSMutableArray new]; if (!n) { for (RTSection *f in self.shownSections) if (f.folder && ![self shelfOf:f]) [out addObject:f.mark]; return out; }
    RTPerson *who = self.activePerson; BOOL all = !who || who.admin;
    for (NSString *x in n.bids) { if (RTIsFolder(x)) { RTSection *f = n.folder ? nil : [self folderAt:x]; if (f && [self shelfOf:f] == n && ![out containsObject:x] && (all || [self appsIn:f].count)) [out addObject:x]; } else if (self.byID[x] && (all || [self visible:x])) [out addObject:x]; } return out;
}
- (void)keepOld { id now = RTPref(@"sections"); if (now && !RTPref(@"sectionsBefore")) RTSetPref(@"sectionsBefore", now); }      // how it was before the first folder moved
- (void)clearEmpty:(RTSection *)f { if (!f.folder || f.bids.count) return; for (RTSection *n in self.sections) [n.bids removeObject:f.mark]; [self.sections removeObject:f]; }
- (void)tidy:(RTSection *)f { if (!f.folder || f.bids.count) return; [self clearEmpty:f]; [self saveSections]; [self tell]; }
- (void)drop:(NSString *)x from:(RTSection *)from in:(RTSection *)to order:(NSArray<NSString *> *)shown {
    if (!x) return; if (RTIsFolder(x)) { [self keepOld]; for (RTSection *n in self.sections) if (n != to) [n.bids removeObject:x]; } else { if (!from || !to) return; if (to != from && (![self keeps:to] || [self keeps:from])) [from.bids removeObject:x]; }
    if (!to) { NSMutableArray<RTSection *> *order = [NSMutableArray new]; for (NSString *m in shown) { RTSection *f = [self folderAt:m]; if (f) [order addObject:f]; } NSUInteger at = 0; for (NSUInteger i = 0; i < self.sections.count && at < order.count; i++) if ([order containsObject:self.sections[i]]) self.sections[i] = order[at++]; }      // the Folders shelf follows the order of the sections
    else if (shown) { NSMutableArray *all = [shown mutableCopy]; for (NSString *b in to.bids) if (![all containsObject:b]) [all addObject:b]; to.bids = all; } else if (![to.bids containsObject:x]) [to.bids addObject:x];
    [self clearEmpty:from]; [self saveSections]; [self tell];
}
- (NSString *)nameFor:(NSArray<NSString *> *)bids {
    for (NSString *b in bids) if ([self app:b].genre.length) return [self app:b].genre; for (NSString *b in bids) { NSString *n = [self section:[self app:b].group].name; if (n.length) return n; } return @"Folder";
}
- (RTSection *)fold:(NSString *)bid onto:(NSString *)other from:(RTSection *)from in:(RTSection *)to {
    if (!bid || !other || !from || !to || to.folder || [bid isEqual:other] || ![to.bids containsObject:other]) return nil; [self keepOld];
    RTSection *f = [RTSection new]; f.key = NSUUID.UUID.UUIDString; f.name = [self nameFor:@[other, bid]]; f.on = f.folder = YES; f.ring = 2; f.bids = [@[other, bid] mutableCopy];
    if (from != to && (![self keeps:to] || [self keeps:from])) [from.bids removeObject:bid]; [to.bids removeObject:bid]; to.bids[[to.bids indexOfObject:other]] = f.mark; [self.sections addObject:f];
    [self clearEmpty:from]; [self saveSections]; [self tell]; return f;
}
- (void)ungroup:(RTSection *)f {
    if (!f.folder) return; RTSection *home = [self shelfOf:f], *spare = nil; for (RTSection *n in self.shownSections) if (!spare && !n.folder && ![n.key isEqual:@"fav"]) spare = n; if (!home && !spare) return; [self keepOld]; NSMutableArray *apps = [f.bids mutableCopy];
    if (home) { [apps removeObjectsInArray:home.bids]; [home.bids replaceObjectsInRange:NSMakeRange([home.bids indexOfObject:f.mark], 1) withObjectsFromArray:apps]; }
    else for (NSString *b in apps) { RTSection *n = [self section:[self app:b].group]; if (!n || n.folder || !n.on) n = spare; if (![n.bids containsObject:b]) [n.bids addObject:b]; }
    for (RTSection *n in self.sections) [n.bids removeObject:f.mark]; [self.sections removeObject:f]; [self saveSections]; [self tell];
}
- (void)rename:(RTSection *)n to:(NSString *)name { name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; if (!n || !name.length) return; n.name = name.length > 30 ? [name substringToIndex:30] : name; [self saveSections]; [self tell]; }

#pragma mark Order
- (void)place:(NSString *)bid from:(NSString *)from to:(NSString *)to at:(NSUInteger)index {
    RTSection *a = [self section:from], *b = [self section:to]; if (!bid || !a || !b) return;
    [a.bids removeObject:bid]; NSMutableArray *shown = [[[self appsIn:b] valueForKey:@"bid"] mutableCopy]; [shown removeObject:bid]; [shown insertObject:bid atIndex:MIN(index, shown.count)]; [self order:shown in:b];
}
- (void)sort:(RTSection *)n { if (n) [self order:[[[self appsIn:n] sortedArrayUsingComparator:^NSComparisonResult(RTApp *a, RTApp *b) { return [a.name localizedCaseInsensitiveCompare:b.name]; }] valueForKey:@"bid"] in:n]; }

#pragma mark App lock
// Only covers apps opened from Rotor. Anything other than a clear yes from Face ID keeps the app closed.

- (BOOL)isLocked:(NSString *)bid { return bid && [self on:@"lockApps"] && [self.locked containsObject:bid]; }
- (void)setLocked:(BOOL)locked bid:(NSString *)bid { if (locked) [self.locked addObject:bid]; else [self.locked removeObject:bid]; RTSetPref(@"locked", [self.locked.allObjects sortedArrayUsingSelector:@selector(compare:)]); }
- (void)check:(NSString *)name then:(void (^)(BOOL ok))done {
    if (self.face) return;                      // one question at a time
    LAContext *face = [LAContext new]; face.localizedFallbackTitle = @""; self.face = face;
    void (^answer)(BOOL, NSError *) = ^(BOOL ok, NSError *e) { dispatch_async(dispatch_get_main_queue(), ^{ if (self.face != face) return; self.face = nil; if (!ok) RTLog(@"app lock: %@ %ld", e.domain, (long)e.code); done(ok); }); };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *e = nil; if (![face canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:&e]) { answer(NO, e); return; }
        [face evaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics localizedReason:[@"Open " stringByAppendingString:name] reply:^(BOOL ok, NSError *error) { answer(ok, error); }];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 40 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (self.face == face) { [face invalidate]; answer(NO, nil); } });
}

- (void)prove:(NSString *)bid then:(void (^)(BOOL))done { if ([self isLocked:bid]) [self check:[self app:bid].name ?: @"app" then:done]; else done(YES); }
- (void)proveOwner:(void (^)(BOOL))done {
    LAContext *c = [LAContext new]; void (^answer)(BOOL) = ^(BOOL ok) { dispatch_async(dispatch_get_main_queue(), ^{ done(ok); }); };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ NSError *e = nil; if (![c canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&e]) { answer(NO); return; } [c evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:@"Switch back to your apps" reply:^(BOOL ok, NSError *er) { answer(ok); }]; });
}
- (void)open:(NSString *)bid {
    if (!bid || self.launching || self.sample) return;
    [self prove:bid then:^(BOOL ok) { if (ok) [self launch:bid]; else if (self.denied) self.denied(); }];
}
- (NSArray<RTApp *> *)installed {
    NSMutableArray *all = [NSMutableArray new]; for (RTApp *a in self.apps) if (a.kind != RTKindSystem && [self visible:a.bid]) [all addObject:a];
    [all sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(RTApp *a, RTApp *b) { return a.added && b.added ? [b.added compare:a.added] : a.added ? NSOrderedAscending : b.added ? NSOrderedDescending : NSOrderedSame; }]; return all;
}
static BOOL RTIsFresh(RTApp *a) { return a.added && -a.added.timeIntervalSinceNow < 7 * 86400; }
- (NSArray<RTApp *> *)fresh {
    NSMutableArray *all = [NSMutableArray new]; for (RTApp *a in self.installed) if (RTIsFresh(a) && all.count < 20) [all addObject:a]; if (!all.count || self.sample) return all;
    id apps = RTGet(RTGet(NSClassFromString(@"SBApplicationController"), @"sharedInstance"), @"runningApplications"); if ([apps isKindOfClass:NSArray.class]) for (id x in apps) { NSString *bid = RTString(RTGet(x, @"bundleIdentifier")); if (bid && self.byID[bid]) [self sawOpen:self.byID[bid]]; }      // opened from somewhere else, such as the App Store
    return all;
}
- (NSDictionary *)met { NSDictionary *d = RTPref(@"met"); return [d isKindOfClass:NSDictionary.class] ? d : @{}; }      // new apps that were opened, each with its install time, so an app that comes back is new again
- (BOOL)isUnopened:(RTApp *)a { return RTIsFresh(a) && ![self.met[a.bid] isEqual:@((long long)a.added.timeIntervalSince1970)]; }
- (void)sawOpen:(RTApp *)a {
    if (![self isUnopened:a]) return; NSMutableDictionary *now = [NSMutableDictionary new]; [self.met enumerateKeysAndObjectsUsingBlock:^(NSString *bid, id when, BOOL *stop) { RTApp *b = self.byID[bid]; if (RTIsFresh(b)) now[bid] = when; }]; now[a.bid] = @((long long)a.added.timeIntervalSince1970); RTSetPref(@"met", now);
}
- (void)used:(NSString *)bid {
    if (self.byID[bid]) [self sawOpen:self.byID[bid]];
    NSMutableArray *r = [self.recents mutableCopy]; [r removeObject:bid]; [r insertObject:bid atIndex:0]; if (r.count > 12) [r removeLastObject];
    self.recents = r; RTSetPref(@"recents", r);
}
- (void)launch:(NSString *)bid {
    [self used:bid]; self.launching = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{     // LaunchServices can block, so never on the main thread
        BOOL ok = NO; id space = RTGet(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace"); SEL s = NSSelectorFromString(@"openApplicationWithBundleID:");
        @try { ok = [space respondsToSelector:s] && ((BOOL (*)(id, SEL, id))objc_msgSend)(space, s, bid); } @catch (NSException *e) { RTLog(@"open: %@", e); }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.launching = NO; if (ok) return;
            RTLog(@"open fallback %@", bid);
            SEL f = NSSelectorFromString(@"_launchApplicationWithIdentifier:suspended:"); id app = UIApplication.sharedApplication;
            if (![app respondsToSelector:f]) f = NSSelectorFromString(@"launchApplicationWithIdentifier:suspended:");
            if ([app respondsToSelector:f]) ((void (*)(id, SEL, id, BOOL))objc_msgSend)(app, f, bid, NO);
        });
    });
}

#pragma mark Deleting an app

static NSArray *RTInstalled(void) { id space = RTGet(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace"); NSMutableArray *out = [NSMutableArray new]; for (id p in RTGet(space, @"allInstalledApplications") ?: RTGet(space, @"allApplications")) { NSString *b = RTString(RTGet(p, @"bundleIdentifier")) ?: RTString(RTGet(p, @"applicationIdentifier")); if (b && !RTYes(p, @"isPlaceholder")) [out addObject:b]; } return out; }
- (void)gone:(NSString *)bid tries:(int)tries then:(void (^)(BOOL))done {        // iOS says when it has finished, but its list of apps follows a little later
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.5 * NSEC_PER_SEC)), self.work, ^{ NSArray *all = nil; @try { all = RTInstalled(); } @catch (NSException *e) { } BOOL gone = all.count && ![all containsObject:bid];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!gone && tries > 0) { [self gone:bid tries:tries - 1 then:done]; return; } RTLog(@"delete %@: %@", bid, gone ? @"done" : @"still there"); if (!gone) { done(NO); return; }
            for (RTSection *n in self.sections) [n.bids removeObject:bid]; [self saveSections]; if ([self.locked containsObject:bid]) [self setLocked:NO bid:bid];
            NSMutableArray *apps = [NSMutableArray new]; for (RTApp *a in self.apps) if (![a.bid isEqual:bid]) [apps addObject:a]; self.apps = apps; self.byID = [NSDictionary dictionaryWithObjects:apps forKeys:[apps valueForKey:@"bid"]]; [self tell]; done(YES);
        });
    });
}
- (void)erase:(NSString *)bid then:(void (^)(BOOL))done {
    RTApp *a = [self app:bid]; if (!a || a.kind != RTKindNormal || self.sample) { done(NO); return; } RTLog(@"delete %@", bid);
    void (^older)(void) = ^{ dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        id space = RTGet(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace"); SEL s = NSSelectorFromString(@"uninstallApplication:withOptions:"); @try { if ([space respondsToSelector:s]) ((BOOL (*)(id, SEL, id, id))objc_msgSend)(space, s, bid, nil); } @catch (NSException *e) { RTLog(@"delete: %@", e); }
        dispatch_async(dispatch_get_main_queue(), ^{ [self gone:bid tries:6 then:done]; });
    }); };
    Class ix = NSClassFromString(@"IXAppInstallCoordinator"); if (!ix) { dlopen("/System/Library/PrivateFrameworks/InstallCoordination.framework/InstallCoordination", RTLD_LAZY); ix = NSClassFromString(@"IXAppInstallCoordinator"); }
    SEL s = NSSelectorFromString(@"uninstallAppWithBundleID:requestUserConfirmation:completion:"); if (![ix respondsToSelector:s]) { older(); return; }
    ((void (*)(id, SEL, id, BOOL, void (^)(NSError *)))objc_msgSend)(ix, s, bid, NO, ^(NSError *e) { dispatch_async(dispatch_get_main_queue(), ^{ if (e) { RTLog(@"delete: %@ %ld", e.domain, (long)e.code); older(); } else [self gone:bid tries:6 then:done]; }); });
}

- (NSString *)badge:(NSString *)bid {
    if (self.sample) return @{ @"net.whatsapp.WhatsApp": @"2", @"com.apple.mobilemail": @"3" }[bid];
    id control = RTGet(NSClassFromString(@"SBApplicationController"), @"sharedInstance"); SEL s = NSSelectorFromString(@"applicationWithBundleIdentifier:");
    id v = [control respondsToSelector:s] ? RTGet(((id (*)(id, SEL, id))objc_msgSend)(control, s, bid), @"badgeValue") : nil;
    if ([v isKindOfClass:NSNumber.class]) return [v integerValue] > 0 ? ([v integerValue] > 99 ? @"99+" : [v stringValue]) : nil;
    NSString *t = RTString(v); return [t isEqualToString:@"0"] ? nil : t;
}

#pragma mark Notifications

static NSString *RTKey(id request) { NSString *n = RTString(RTGet(request, @"notificationIdentifier")); return n ? [NSString stringWithFormat:@"%@|%@", RTString(RTGet(request, @"sectionIdentifier")) ?: @"", n] : nil; }
- (NSArray<RTNote *> *)notes { return [self.posted copy]; }      // never the live array: a table that kept it crashed when it shrank
- (void)postRequest:(id)request {
    NSString *key = RTKey(request); if (!key) return;
    id content = RTGet(request, @"content"); NSDate *date = RTGet(request, @"timestamp");
    RTNote *n = [RTNote new]; n.key = key; n.bid = RTString(RTGet(request, @"sectionIdentifier"));
    NSString *title = RTString(RTGet(content, @"title")), *message = RTString(RTGet(content, @"message"));
    n.title = [self app:n.bid].name ?: RTString(RTGet(content, @"header")) ?: RTString(RTGet(content, @"defaultHeader")) ?: @"Notice";
    n.text = title && message ? [NSString stringWithFormat:@"%@: %@", title, message] : title ?: message ?: @""; n.date = [date isKindOfClass:NSDate.class] ? date : NSDate.date;
    [self drop:key]; [self.posted insertObject:n atIndex:0]; if (self.posted.count > 200) [self.posted removeLastObject];
    [self tell];
}
- (void)drop:(NSString *)key { NSUInteger i = [self.posted indexOfObjectPassingTest:^BOOL(RTNote *n, NSUInteger idx, BOOL *stop) { return [n.key isEqualToString:key]; }]; if (i != NSNotFound) [self.posted removeObjectAtIndex:i]; }
- (void)removeRequest:(id)request { NSString *key = RTKey(request); if (key) { [self drop:key]; [self tell]; } }

#pragma mark Reminders
// Uses EventKit when iOS already lets SpringBoard read reminders. It never asks, because SpringBoard has no
// usage text and asking would crash it. Otherwise it reads the Reminders database, read only.

- (NSArray<RTNote *> *)remindersFromDatabase:(NSDate *)end {
    static NSArray<NSString *> *stores; NSFileManager *fm = NSFileManager.defaultManager;
    if (!stores.count) {
        NSMutableArray *found = [NSMutableArray new]; NSString *root = @"/var/mobile/Containers/Shared/AppGroup";
        NSMutableArray *folders = [NSMutableArray arrayWithObject:@"/var/mobile/Library/Reminders/Container_v1/Stores"];
        for (NSString *g in [fm contentsOfDirectoryAtPath:root error:nil]) [folders addObject:[NSString stringWithFormat:@"%@/%@/Container_v1/Stores", root, g]];
        for (NSString *f in folders) for (NSString *file in [fm contentsOfDirectoryAtPath:f error:nil]) if ([file hasPrefix:@"Data-"] && [file hasSuffix:@".sqlite"]) [found addObject:[f stringByAppendingPathComponent:file]];
        stores = found; RTLog(@"reminder stores: %lu", (unsigned long)found.count);
    }
    NSMutableArray *out = [NSMutableArray new];
    for (NSString *path in stores) {
        sqlite3 *db = NULL; sqlite3_stmt *q = NULL;
        if (sqlite3_open_v2(path.fileSystemRepresentation, &db, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK) {
            sqlite3_busy_timeout(db, 200);
            if (sqlite3_prepare_v2(db, "SELECT ZTITLE, ZDUEDATE FROM ZREMCDREMINDER WHERE ZCOMPLETED = 0 AND ZMARKEDFORDELETION = 0 AND ZDUEDATE IS NOT NULL AND ZDUEDATE < ? ORDER BY ZDUEDATE LIMIT 60", -1, &q, NULL) == SQLITE_OK) {
                sqlite3_bind_double(q, 1, end.timeIntervalSinceReferenceDate);
                while (sqlite3_step(q) == SQLITE_ROW) {
                    const unsigned char *t = sqlite3_column_text(q, 0); if (!t) continue;
                    RTNote *n = [RTNote new]; n.text = @((const char *)t); n.date = [NSDate dateWithTimeIntervalSinceReferenceDate:sqlite3_column_double(q, 1)]; n.bid = @"com.apple.reminders"; [out addObject:n];
                }
            } else RTLog(@"reminders query: %s", sqlite3_errmsg(db));
            sqlite3_finalize(q);
        }
        sqlite3_close(db);
    }
    return out;
}
- (void)reloadReminders {
    if (self.loadingReminders) return;
    self.loadingReminders = YES;
    dispatch_async(self.work, ^{ @autoreleasepool {
        NSDate *end = [NSCalendar.currentCalendar dateByAddingUnit:NSCalendarUnitDay value:1 toDate:[NSCalendar.currentCalendar startOfDayForDate:NSDate.date] options:0];
        void (^give)(NSArray *, RTNote *) = ^(NSArray<RTNote *> *list, RTNote *event) {
            NSArray *sorted = [list sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"date" ascending:YES]]];
            dispatch_async(dispatch_get_main_queue(), ^{ self.loadingReminders = NO; self.reminders = sorted; self.nextEvent = event; [self tell]; });
        };
        if (self.sample) {
        NSMutableArray *list = [NSMutableArray new]; NSArray *names = @[@"Send the invoice", @"Charge the watch", @"Back up tweak sources"];
        for (NSUInteger i = 0; i < 3; i++) { RTNote *n = [RTNote new]; n.text = names[i]; n.date = [NSDate dateWithTimeInterval:-3600.0 * (4 - i) sinceDate:end]; [list addObject:n]; }
        RTNote *event = [RTNote new]; event.text = @"Team call"; event.date = [NSDate dateWithTimeInterval:-3600 sinceDate:end]; give(list, event); return;
        }
        EKAuthorizationStatus forReminders = [EKEventStore authorizationStatusForEntityType:EKEntityTypeReminder], forEvents = [EKEventStore authorizationStatusForEntityType:EKEntityTypeEvent];
        static dispatch_once_t once; dispatch_once(&once, ^{ RTLog(@"EventKit access: reminders %ld, calendar %ld", (long)forReminders, (long)forEvents); });
        RTNote *event = nil;
        if ((forReminders == EKAuthorizationStatusAuthorized || forEvents == EKAuthorizationStatusAuthorized) && !self.store) self.store = [EKEventStore new];
        if (forEvents == EKAuthorizationStatusAuthorized) {
            NSPredicate *p = [self.store predicateForEventsWithStartDate:NSDate.date endDate:[NSDate dateWithTimeIntervalSinceNow:86400] calendars:nil];
            for (EKEvent *e in [[self.store eventsMatchingPredicate:p] sortedArrayUsingSelector:@selector(compareStartDateWithEvent:)]) if (!e.allDay && e.startDate.timeIntervalSinceNow > 0) { event = [RTNote new]; event.text = e.title; event.date = e.startDate; event.bid = @"com.apple.mobilecal"; break; }
        }
        if (forReminders != EKAuthorizationStatusAuthorized) { give([self remindersFromDatabase:end], event); return; }
        [self.store fetchRemindersMatchingPredicate:[self.store predicateForIncompleteRemindersWithDueDateStarting:nil ending:end calendars:nil] completion:^(NSArray<EKReminder *> *found) {
            NSMutableArray *list = [NSMutableArray new];
            for (EKReminder *r in found) { NSDate *due = r.dueDateComponents ? [NSCalendar.currentCalendar dateFromComponents:r.dueDateComponents] : nil; if (!due) continue; RTNote *n = [RTNote new]; n.text = r.title ?: @""; n.date = due; n.source = r; n.bid = @"com.apple.reminders"; [list addObject:n]; }
            give(list, event);
        }];
    } });
}
- (void)finish:(RTNote *)n {
    if (!n.source) return;
    n.done = !n.done; BOOL done = n.done;
    dispatch_async(self.work, ^{ NSError *e = nil; ((EKReminder *)n.source).completed = done; if (![self.store saveReminder:n.source commit:YES error:&e]) RTLog(@"reminder save: %@", e); });
    [self tell];
}
@end
