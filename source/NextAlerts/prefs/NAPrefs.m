// Settings for Next Alerts: a live preview made by the same code as the Lock Screen, then the options.
#import "../NAL.h"
#import <notify.h>

@interface PSSpecifier : NSObject
+ (instancetype)preferenceSpecifierNamed:(NSString *)name target:(id)target set:(SEL)set get:(SEL)get detail:(Class)detail cell:(NSInteger)cell edit:(Class)edit;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
- (void)setValues:(NSArray *)values titles:(NSArray *)titles;
- (void)setButtonAction:(SEL)action;
@end
@interface PSViewController : UIViewController @end
@interface PSListController : PSViewController <UITableViewDelegate> { NSMutableArray *_specifiers; }
- (NSArray *)specifiers;
- (void)reloadSpecifiers;
- (UITableView *)table;
@end
enum { CellLink = 1, CellList = 2, CellSlider = 5, CellSwitch = 6, CellSegment = 9, CellButton = 13 };

// Is Next Charge installed next to us? Its options stay out of the way otherwise.
@interface NALCatalog : PSViewController <UITableViewDataSource, UITableViewDelegate> @end
static BOOL NALHasCharge(void) {
    NSString *lib = [NSBundle bundleForClass:NALCatalog.class].bundlePath.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
    return [NSFileManager.defaultManager fileExistsAtPath:[lib stringByAppendingPathComponent:@"MobileSubstrate/DynamicLibraries/NextCharge.dylib"]];
}

@interface NALPreview : UIView <NALStageDelegate>
@property(nonatomic) BOOL shown;
- (void)reload;
@end
@implementation NALPreview {
    UIView *_glass, *_page; CAGradientLayer *_sky; CAShapeLayer *_hill; UILabel *_time, *_date; NALStage *_stage; NSInteger _style; NSMutableSet *_gone; UISegmentedControl *_lock; UIView *_charge;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _gone = [NSMutableSet set]; _shown = YES; _style = -1;
    _glass = [UIView new]; _glass.clipsToBounds = YES; _glass.layer.cornerRadius = 26; _glass.layer.cornerCurve = kCACornerCurveContinuous; [self addSubview:_glass];
    _page = [UIView new]; [_glass addSubview:_page];
    _sky = [CAGradientLayer layer]; _sky.colors = @[(id)NALHex(@"#16343A").CGColor, (id)NALHex(@"#1D4A4E").CGColor, (id)NALHex(@"#0D2226").CGColor]; [_page.layer addSublayer:_sky];
    _hill = [CAShapeLayer layer]; _hill.fillColor = NALHex(@"#0F2A2E").CGColor; [_page.layer addSublayer:_hill];
    _date = [UILabel new]; _time = [UILabel new];
    for (UILabel *l in @[_date, _time]) { l.textAlignment = NSTextAlignmentCenter; l.textColor = UIColor.whiteColor; [_page addSubview:l]; }
    NSDateFormatter *f = [NSDateFormatter new]; [f setLocalizedDateFormatFromTemplate:@"EEEE d MMMM"];
    _date.text = [f stringFromDate:NSDate.date]; _time.text = @"9:41";
    _date.font = [UIFont systemFontOfSize:22 weight:UIFontWeightSemibold]; _time.font = [UIFont systemFontOfSize:100 weight:UIFontWeightSemibold];
    _lock = [[UISegmentedControl alloc] initWithItems:NALHasCharge() ? @[@"Unlocked", @"Locked", @"Charging"] : @[@"Unlocked", @"Locked"]]; _lock.selectedSegmentIndex = 0;
    [_lock addTarget:self action:@selector(lockTap) forControlEvents:UIControlEventValueChanged]; [self addSubview:_lock];
    return self;
}
// A picture of Next Charge's small card, at its real size.
- (void)buildCharge:(CGFloat)w {
    _charge = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 84)]; _charge.backgroundColor = NALHex(@"#0B0F14"); _charge.layer.cornerCurve = kCACornerCurveContinuous; _charge.layer.borderWidth = 1; _charge.layer.borderColor = NALHex(@"#27313C").CGColor;
    for (int i = 0; i < 2; i++) { CAShapeLayer *r = [CAShapeLayer layer]; r.path = [UIBezierPath bezierPathWithArcCenter:CGPointMake(44, 42) radius:24 startAngle:-M_PI_2 endAngle:(i ? 0.78 : 1.5) * M_PI clockwise:YES].CGPath; r.fillColor = nil; r.lineWidth = 5; r.lineCap = kCALineCapRound; r.strokeColor = NALHex(i ? @"#8CCBFF" : @"#2C3642").CGColor; [_charge.layer addSublayer:r]; }
    UIImageView *bolt = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"bolt.fill"]]; bolt.tintColor = UIColor.whiteColor; bolt.center = CGPointMake(44, 42); [_charge addSubview:bolt];
    NSArray *t = @[@"Charging at 64%", @"34.2° now, 80% at 10:15", @"Balanced"];
    for (int i = 0; i < 3; i++) { UILabel *l = [UILabel new]; l.text = t[i]; l.font = [UIFont systemFontOfSize:i == 0 ? 18 : i == 1 ? 15 : 17 weight:i == 1 ? UIFontWeightRegular : UIFontWeightSemibold]; l.textColor = NALHex(i == 0 ? @"#F3F6F9" : i == 1 ? @"#9FABB8" : @"#8CCBFF"); [l sizeToFit]; CGFloat lw = l.bounds.size.width; l.frame = i == 2 ? CGRectMake(w - 16 - lw, 31, lw, 22) : CGRectMake(86, i ? 43 : 19, lw, 22); [_charge addSubview:l]; }
    [_page addSubview:_charge];
}
- (void)lockTap { self.shown = _lock.selectedSegmentIndex != 1; [_gone removeAllObjects]; [self reload]; }
- (void)stage:(NALStage *)stage does:(NALDo)what group:(NALGroup *)group {
    if (what != NALDoClear && what != NALDoClearAll) return;
    for (NALItem *n in what == NALDoClearAll ? stage.all : group.items) [_gone addObject:n.key];
    [self draw:YES];
}
- (void)reload { [self draw:NO]; }
- (void)draw:(BOOL)animated {
    if (self.bounds.size.width < 50) return;
    NALConfig *c = [NALConfig current];
    BOOL shown = c.content == 1 ? YES : c.content == 2 ? NO : _shown;
    CGSize screen = UIScreen.mainScreen.bounds.size; if (screen.width > screen.height) screen = CGSizeMake(screen.height, screen.width);
    CGFloat room = self.bounds.size.height - 60, from = screen.height * 0.07, tall = screen.height * 0.86, k = room / tall;
    _glass.bounds = CGRectMake(0, 0, screen.width * k, room); _glass.center = CGPointMake(self.bounds.size.width / 2, 8 + room / 2);
    _page.transform = CGAffineTransformIdentity; _page.bounds = CGRectMake(0, 0, screen.width, screen.height); _page.transform = CGAffineTransformMakeScale(k, k);
    _page.center = CGPointMake(screen.width * k / 2, (screen.height / 2 - from) * k);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _sky.frame = _page.bounds;
    UIBezierPath *p = [UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(0, screen.height * 0.6)];
    [p addCurveToPoint:CGPointMake(screen.width, screen.height * 0.5) controlPoint1:CGPointMake(screen.width * 0.35, screen.height * 0.5) controlPoint2:CGPointMake(screen.width * 0.6, screen.height * 0.66)];
    [p addLineToPoint:CGPointMake(screen.width, screen.height)]; [p addLineToPoint:CGPointMake(0, screen.height)]; [p closePath]; _hill.path = p.CGPath;
    [CATransaction commit];
    _date.frame = CGRectMake(0, screen.height * 0.098, screen.width, 28); _time.frame = CGRectMake(0, screen.height * 0.125, screen.width, 112);
    _date.textColor = _time.textColor = c.paper;
    if (_style != c.style) { [_stage stop]; [_stage removeFromSuperview]; _stage = nil; }
    if (!_stage) { _stage = [NALStage stageForStyle:c.style]; _stage.delegate = self; _style = c.style; [_page addSubview:_stage]; }
    CGFloat top = screen.height * c.top, bottom = screen.height * c.bottom, gap = MAX(10, c.gap);
    BOOL charging = _lock.selectedSegmentIndex == 2;
    if (charging && !_charge) [self buildCharge:screen.width - 24];
    _charge.hidden = !charging; [_page bringSubviewToFront:_charge]; _charge.layer.cornerRadius = c.charge == 2 ? 30 : MAX(14, MIN(34, c.corner));
    if (charging) { CGFloat h = _charge.bounds.size.height; if (c.charge == 0) { _charge.center = CGPointMake(screen.width / 2, top + h / 2); top += h + gap; } else { _charge.center = CGPointMake(screen.width / 2, bottom - h / 2); bottom -= h + gap; } }
    _stage.frame = CGRectMake(0, top, screen.width, bottom - top);
    NSMutableArray *items = [NSMutableArray array]; for (NALItem *n in NALItem.samples) if (![_gone containsObject:n.key]) [items addObject:n];
    if (!items.count) { [_gone removeAllObjects]; [items addObjectsFromArray:NALItem.samples]; }
    NSArray *groups = [NALGroup groupsFrom:items config:c shown:shown]; if (groups.count > c.maxShown) groups = [groups subarrayWithRange:NSMakeRange(0, c.maxShown)];
    _stage.config = c; _stage.shown = shown; _stage.groups = groups; _stage.alpha = c.enabled ? 1 : 0.25;
    [_stage update:animated];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _lock.frame = CGRectMake((self.bounds.size.width - 280) / 2, self.bounds.size.height - 42, 280, 32);
    [self draw:NO];
}
@end

#pragma mark - Catalog

// Every tweak by Next Jailbreak. The list in the package shows at once; a newer one from the website replaces it.
@implementation NALCatalog { UITableView *_table; NSArray<NSDictionary *> *_rows; NSMutableDictionary<NSString *, UIImage *> *_icons; NSURLSession *_web; }
static NSString *NALWord(NSDictionary *d, NSString *key) { id v = d[key]; return [v isKindOfClass:NSString.class] ? v : @""; }
- (NSArray *)read:(NSData *)data {
    NSDictionary *d = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil; NSArray *all = [d isKindOfClass:NSDictionary.class] ? d[@"tweaks"] : nil; if (![all isKindOfClass:NSArray.class]) return nil;
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *t in all) if ([t isKindOfClass:NSDictionary.class] && NALWord(t, @"name").length && NALWord(t, @"id").length && ![NALWord(t, @"id") isEqualToString:@"com.nextsolution.nextalerts"]) [out addObject:t];
    return out.count ? out : nil;
}
- (UIImage *)tile:(NSDictionary *)t {   // for a tweak without an icon of its own
    UIColor *base = NALHex(NALWord(t, @"color").length ? NALWord(t, @"color") : @"#2B3A55"); UIImage *g = [UIImage systemImageNamed:NALWord(t, @"symbol") withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightSemibold]] ?: [UIImage systemImageNamed:@"shippingbox.fill"];
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(52, 52)] imageWithActions:^(__unused UIGraphicsImageRendererContext *c) { [base setFill]; [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 52, 52) cornerRadius:12] fill]; UIImage *w = [g imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal]; [w drawAtPoint:CGPointMake(26 - w.size.width / 2, 26 - w.size.height / 2)]; }];
}
- (UIImage *)small:(UIImage *)i { return i ? [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(52, 52)] imageWithActions:^(__unused UIGraphicsImageRendererContext *c) { [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 52, 52) cornerRadius:12] addClip]; [i drawInRect:CGRectMake(0, 0, 52, 52)]; }] : nil; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"More tweaks"; _icons = [NSMutableDictionary dictionary]; NSBundle *b = [NSBundle bundleForClass:self.class];
    _rows = [self read:[NSData dataWithContentsOfFile:[b pathForResource:@"catalog" ofType:@"json"] ?: @""]] ?: @[];
    for (NSDictionary *t in _rows) { UIImage *i = [self small:[UIImage imageWithContentsOfFile:[b pathForResource:[@"tweak-" stringByAppendingString:NALWord(t, @"id")] ofType:@"png"] ?: @""]]; if (i) _icons[NALWord(t, @"id")] = i; }
    _table = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped]; _table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; _table.dataSource = self; _table.delegate = self; _table.rowHeight = UITableViewAutomaticDimension; _table.estimatedRowHeight = 84; _table.separatorInset = UIEdgeInsetsMake(0, 84, 0, 0);
    [self.view addSubview:_table];
    NSURLSessionConfiguration *c = NSURLSessionConfiguration.ephemeralSessionConfiguration; c.timeoutIntervalForRequest = 12; _web = [NSURLSession sessionWithConfiguration:c]; __weak NALCatalog *me = self;
    [[_web dataTaskWithURL:[NSURL URLWithString:@"https://nextjailbreak.com/depictions/catalog.json"] completionHandler:^(NSData *d, NSURLResponse *r, __unused NSError *e) {
        NSArray *rows = [(NSHTTPURLResponse *)r statusCode] == 200 && d.length < 200000 ? [me read:d] : nil; if (!rows) return;
        dispatch_async(dispatch_get_main_queue(), ^{ [me show:rows]; });
    }] resume];
}
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; if (self.isMovingFromParentViewController) [_web invalidateAndCancel]; }
- (void)show:(NSArray *)rows {
    _rows = rows; [_table reloadData]; __weak NALCatalog *me = self;
    for (NSDictionary *t in rows) {
        NSString *key = NALWord(t, @"id"), *at = NALWord(t, @"icon"); if (_icons[key] || ![at hasPrefix:@"https://"]) continue;
        [[_web dataTaskWithURL:[NSURL URLWithString:at] completionHandler:^(NSData *d, __unused NSURLResponse *r, __unused NSError *e) { UIImage *i = [me small:d ? [UIImage imageWithData:d] : nil]; if (i) dispatch_async(dispatch_get_main_queue(), ^{ [me put:i for:key]; }); }] resume];
    }
}
- (void)put:(UIImage *)i for:(NSString *)key { _icons[key] = i; [_table reloadData]; }
- (NSInteger)tableView:(__unused UITableView *)t numberOfRowsInSection:(__unused NSInteger)s { return _rows.count; }
- (NSString *)tableView:(__unused UITableView *)t titleForFooterInSection:(__unused NSInteger)s { return @"Touch a tweak to open it in Sileo."; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"t"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"t"]; NSDictionary *d = _rows[p.row];
    c.imageView.image = _icons[NALWord(d, @"id")] ?: [self tile:d]; c.textLabel.text = NALWord(d, @"name"); c.textLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    c.detailTextLabel.text = NALWord(d, @"line"); c.detailTextLabel.font = [UIFont systemFontOfSize:15]; c.detailTextLabel.numberOfLines = 0; c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    UILabel *price = [UILabel new]; price.text = NALWord(d, @"price"); price.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]; price.textColor = UIColor.systemBlueColor; [price sizeToFit]; c.accessoryView = price;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES]; NSDictionary *d = _rows[p.row]; NSString *page = NALWord(d, @"url");
    NSURL *sileo = [NSURL URLWithString:[@"sileo://package/" stringByAppendingString:NALWord(d, @"id")]], *web = [NSURL URLWithString:[page hasPrefix:@"https://"] ? page : @"https://nextjailbreak.com/repo/"];
    [UIApplication.sharedApplication openURL:sileo options:@{} completionHandler:^(BOOL ok) { if (!ok) [UIApplication.sharedApplication openURL:web options:@{} completionHandler:nil]; }];
}
@end

@interface NALRootController : PSListController @end
@implementation NALRootController { NALPreview *_preview; }

static void NALPost(void) { notify_post(NALReloadName.UTF8String); }
- (id)get:(PSSpecifier *)s { return [NALConfig read:[s propertyForKey:@"key"]]; }
- (void)set:(id)value for:(PSSpecifier *)s {
    NSString *key = [s propertyForKey:@"key"]; double step = [[s propertyForKey:@"step"] doubleValue];
    if (step > 0) value = @(round([value doubleValue] / step) * step);
    [NALConfig write:value key:key];
    [self soon];
}
- (void)soon {   // a moving slider sends many changes
    static BOOL waiting;
    if (waiting) return;
    waiting = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ waiting = NO; [self->_preview reload]; NALPost(); });
}
- (PSSpecifier *)group:(NSString *)name foot:(NSString *)foot { PSSpecifier *s = [PSSpecifier groupSpecifierWithName:name]; if (foot) [s setProperty:foot forKey:@"footerText"]; return s; }
- (PSSpecifier *)cell:(NSInteger)cell name:(NSString *)name key:(NSString *)key detail:(Class)detail {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self set:@selector(set:for:) get:@selector(get:) detail:detail cell:cell edit:Nil];
    [s setProperty:key forKey:@"key"]; [s setProperty:key forKey:@"id"]; [s setProperty:NALConfig.defaults[key] forKey:@"default"]; [s setProperty:@YES forKey:@"enabled"];
    return s;
}
- (PSSpecifier *)toggle:(NSString *)name key:(NSString *)key { return [self cell:CellSwitch name:name key:key detail:Nil]; }
- (PSSpecifier *)pick:(NSString *)name key:(NSString *)key titles:(NSArray *)titles values:(NSArray *)values {
    PSSpecifier *s = [self cell:CellList name:name key:key detail:NSClassFromString(@"PSListItemsController")];
    if (!values) { NSMutableArray *v = [NSMutableArray array]; for (NSUInteger i = 0; i < titles.count; i++) [v addObject:@(i)]; values = v; }
    [s setValues:values titles:titles];
    return s;
}
- (PSSpecifier *)segment:(NSString *)key titles:(NSArray *)titles {
    PSSpecifier *s = [self cell:CellSegment name:nil key:key detail:Nil];
    NSMutableArray *v = [NSMutableArray array]; for (NSUInteger i = 0; i < titles.count; i++) [v addObject:@(i)];
    [s setValues:v titles:titles];
    return s;
}
- (NSArray *)slider:(NSString *)name key:(NSString *)key min:(double)min max:(double)max step:(double)step {
    PSSpecifier *s = [self cell:CellSlider name:name key:key detail:Nil];
    [s setProperty:@(min) forKey:@"min"]; [s setProperty:@(max) forKey:@"max"]; [s setProperty:@(step) forKey:@"step"];
    return @[[self group:name foot:nil], s];
}
- (PSSpecifier *)button:(NSString *)name action:(SEL)action { PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self set:NULL get:NULL detail:Nil cell:CellButton edit:Nil]; [s setButtonAction:action]; return s; }

- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    NSMutableArray *a = [NSMutableArray array];
    BOOL standby = [[NALConfig read:@"standby"] boolValue];
    [a addObject:[self group:nil foot:standby ? @"Next Scenes is on and shows its own notifications, so Next Alerts is waiting. Turn Next Scenes off to use it." : @"Replaces the notification list on the Lock Screen. NextLock keeps the clock, photos and buttons."]];
    [a addObject:[self toggle:@"Next Alerts" key:@"enabled"]];
    [a addObject:[self toggle:@"Show sample notifications" key:@"sample"]];
    [a addObject:[self group:@"Style" foot:@"Bullet has swipes: right opens a bullet, left clears it or closes an open one, down asks to clear them all."]];
    [a addObject:[self segment:@"style" titles:@[@"Tiles", @"Dayline", @"Sentence", @"Pebbles", @"Fan", @"Bullet"]]];
    [a addObject:[self group:@"Message text" foot:@"Follow lock hides senders, text and codes while the iPhone is locked, and shows them once Face ID has unlocked it."]];
    [a addObject:[self segment:@"content" titles:@[@"Follow lock", @"Always show", @"Always hide"]]];

    [a addObject:[self group:@"Look" foot:nil]];
    [a addObject:[self pick:@"Colour" key:@"color" titles:@[@"From each app", @"One colour", @"Black and white"] values:nil]];
    [a addObject:[self pick:@"One colour" key:@"accent" titles:@[@"Amber", @"Coral", @"Mint", @"Sky", @"Violet", @"Lime", @"Sand", @"Red", @"Navy", @"Graphite"]
                      values:@[@"#F0B45A", @"#FF8A6B", @"#9FD0C4", @"#A9C4FF", @"#C9B8FF", @"#D5E36B", @"#E3D3B4", @"#C2331A", @"#1D2F6F", @"#23282B"]]];
    [a addObject:[self pick:@"Background" key:@"fill" titles:@[@"Solid", @"Glass", @"Outline", @"None"] values:nil]];
    [a addObject:[self pick:@"Big letters" key:@"letters" titles:@[@"Narrow", @"Regular", @"Wide"] values:nil]];
    [a addObject:[self pick:@"Text on wallpaper" key:@"ink" titles:@[@"White", @"Black"] values:nil]];
    [a addObject:[self pick:@"Arrival" key:@"arrive" titles:@[@"Pop", @"Drop", @"Fade", @"None"] values:nil]];
    [a addObjectsFromArray:[self slider:@"Text size" key:@"scale" min:0.8 max:1.35 step:0.05]];
    [a addObjectsFromArray:[self slider:@"Corners" key:@"corner" min:0 max:40 step:1]];
    [a addObjectsFromArray:[self slider:@"Spacing" key:@"gap" min:2 max:20 step:1]];

    [a addObject:[self group:@"Place" foot:@"If NextLock moved your clock, set where notifications start and end here."]];
    [a addObject:[self pick:@"Stay at" key:@"anchor" titles:@[@"Top", @"Middle", @"Bottom"] values:nil]];
    [a addObjectsFromArray:[self slider:@"Starts at" key:@"top" min:0.1 max:0.65 step:0.005]];
    [a addObjectsFromArray:[self slider:@"Ends at" key:@"bottom" min:0.6 max:0.98 step:0.005]];

    if (NALHasCharge()) {
        [a addObject:[self group:@"Next Charge section" foot:@"While the charger is connected, Next Charge's card gets its own place and the notifications make room for it. Choose Charging above to see it."]];
        [a addObject:[self segment:@"charge" titles:@[@"Above", @"Below", @"Where I put it"]]];
    }

    [a addObject:[self group:@"Next Summary" foot:@"Next Summary decides which apps it summarises. Its text is marked AI. View or Reply always shows the full message."]];
    [a addObject:[self toggle:@"Show its summaries here" key:@"summary"]];

    [a addObject:[self group:@"Rules" foot:@"Turn off is also inside the full view of every notification. It asks first, then stops all notifications of that app, the same as Allow Notifications in Settings."]];
    [a addObject:[self pick:@"Order" key:@"order" titles:@[@"Newest first", @"Important first", @"By app"] values:nil]];
    [a addObject:[self pick:@"Group by" key:@"group" titles:@[@"Person", @"App", @"Off"] values:nil]];
    [a addObject:[self pick:@"Show at most" key:@"maxShown" titles:@[@"3", @"5", @"6", @"8", @"10", @"14"] values:@[@3, @5, @6, @8, @10, @14]]];
    [a addObject:[self pick:@"Hide older than" key:@"age" titles:@[@"Never", @"1 hour", @"3 hours", @"12 hours", @"1 day"] values:nil]];
    [a addObject:[self pick:@"After I unlock" key:@"after" titles:@[@"Keep until cleared", @"Move away like iOS"] values:nil]];
    [a addObject:[self pick:@"Tap and hold" key:@"hold" titles:@[@"View and reply", @"Turn off the app", @"Clear", @"Open", @"Nothing"] values:@[@4, @9, @0, @1, @2]]];
    [a addObject:[self pick:@"Always-On display" key:@"aod" titles:@[@"Dimmed", @"Hidden"] values:nil]];
    [a addObject:[self toggle:@"Pull out codes, tap to copy" key:@"codes"]];
    [a addObject:[self toggle:@"Show amounts large" key:@"amounts"]];
    [a addObject:[self toggle:@"Haptics" key:@"haptics"]];
    [a addObject:[self toggle:@"No motion in Low Power Mode" key:@"still"]];

    [a addObject:[self group:@"More from Next Jailbreak" foot:@"Opens the list from nextjailbreak.com. Next Alerts does not go online for anything else."]];
    PSSpecifier *more = [PSSpecifier preferenceSpecifierNamed:@"See all tweaks" target:self set:NULL get:NULL detail:NALCatalog.class cell:CellLink edit:Nil]; [more setProperty:@YES forKey:@"enabled"]; [a addObject:more];

    [a addObject:[self group:nil foot:@"Next Alerts " NAL_VERSION " by Next Jailbreak. Free."]];
    [a addObject:[self button:@"Copy log" action:@selector(copyLog)]];
    [a addObject:[self button:@"Reset all options" action:@selector(resetAll)]];
    _specifiers = a;
    return _specifiers;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Next Alerts";
    _preview = [[NALPreview alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 470)];
    self.table.tableHeaderView = _preview;
}
- (void)say:(NSString *)title text:(NSString *)text {
    UIAlertController *c = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [c addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:c animated:YES completion:nil];
}
- (void)copyLog {
    NSString *log = [NSString stringWithContentsOfFile:@"/var/mobile/Library/NextAlerts/log.txt" encoding:NSUTF8StringEncoding error:nil];
    if (log.length) UIPasteboard.generalPasteboard.string = log;
    [self say:log.length ? @"Log copied" : @"No log yet" text:log.length ? @"Paste it into your report to Next Jailbreak." : @"Respring once, then try again."];
}
- (void)resetAll {
    for (NSString *key in NALConfig.defaults) [NALConfig write:nil key:key];
    [self reloadSpecifiers]; [_preview reload]; NALPost();
}
@end
