#import "NLPrefs.h"
#import "../NLLicense.h"
#import <PhotosUI/PhotosUI.h>

#ifdef NL_SIM
#define NLActivated() YES
#else
#define NLActivated() NLLStoredActive()
#endif

static UIColor *NLRGB(int h) { return [UIColor colorWithRed:((h >> 16) & 255) / 255.0 green:((h >> 8) & 255) / 255.0 blue:(h & 255) / 255.0 alpha:1]; }
static NSArray *NLWeightNames(void) { return @[@"Ultralight", @"Thin", @"Light", @"Regular", @"Medium", @"Semibold", @"Bold", @"Heavy", @"Black"]; }
static BOOL NLOn(NSString *key) { return [NLRead(key) boolValue]; }

#pragma mark - Home

@interface NLHomeHeader : UIView
@property(nonatomic, strong) UILabel *status;
@end
@implementation NLHomeHeader { UIView *_card; UIImageView *_icon; UILabel *_title; }
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _card = [UIView new]; _card.backgroundColor = NLRGB(0x3B319C); _card.layer.cornerRadius = 22; _card.layer.cornerCurve = kCACornerCurveContinuous; [self addSubview:_card];
    _icon = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"NextLockLarge" inBundle:[NSBundle bundleForClass:self.class] compatibleWithTraitCollection:nil]]; [_card addSubview:_icon];
    _title = [UILabel new]; _title.text = @"NextLock"; _title.textColor = UIColor.whiteColor; _title.font = [UIFont systemFontOfSize:24 weight:UIFontWeightHeavy]; [_card addSubview:_title];
    _status = [UILabel new]; _status.textColor = [UIColor colorWithWhite:1 alpha:0.86]; _status.font = [UIFont systemFontOfSize:14]; [_card addSubview:_status];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, side = MAX(16, self.superview.layoutMargins.left);
    _card.frame = CGRectMake(side, 8, w - side * 2, 96); _icon.frame = CGRectMake(18, 18, 60, 60);
    _title.frame = CGRectMake(92, 21, w - side * 2 - 108, 30); _status.frame = CGRectMake(92, 52, w - side * 2 - 108, 20);
}
@end

@implementation NLRootController { NLHomeHeader *_home; BOOL _checking; int _token; NSTimer *_wait; }
// While this page is open and NextLock isn't activated, look once a minute, so an approval unlocks by itself.
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (NLActivated()) return;
    NLLCheck(nil);
    __weak NLRootController *me = self;
    _wait = [NSTimer scheduledTimerWithTimeInterval:62 repeats:YES block:^(NSTimer *t) { if (!me || NLActivated()) [t invalidate]; else NLLCheck(nil); }];
}
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [_wait invalidate]; _wait = nil; }
- (NSString *)textSummary:(NSString *)p {
    if (!NLOn([p isEqualToString:@"time"] ? @"customTimeEnabled" : @"customDateEnabled")) return @"Apple's own";
    NSString *font = NLRead([p stringByAppendingString:@"Font"]);
    NSMutableArray *a = [NSMutableArray arrayWithObject:font];
    int look = [NLRead([p stringByAppendingString:@"Look"]) intValue]; if (look) [a insertObject:@(NLLookGet(look)->name) atIndex:0];
    if (![font isEqualToString:@"Original"]) [a addObject:NLWeightNames()[MAX(0, MIN(8, [NLRead([p stringByAppendingString:@"FontWeight"]) integerValue]))]];
    [a addObject:[NSString stringWithFormat:@"%.0f%%", [NLRead([p stringByAppendingString:@"Scale"]) doubleValue] * 100]];
    return [a componentsJoinedByString:@", "];
}
- (NSArray *)build {
    NSMutableArray *a = [NSMutableArray array];
    BOOL active = NLActivated();
    if (active) {
        [a addObject:[self group:nil footer:nil]];
        [a addObject:[self toggle:@"Enable NextLock" key:@"enabled"]];
        [a addObject:[self button:@"Arrange on Screen" action:@selector(openArrange)]];
        int photos = 0, hidden = 0;
        for (int i = 1; i <= 4; i++) photos += NLOn([NSString stringWithFormat:@"photoFrame%dEnabled", i]);
        for (NSString *k in NLDefaults()) if ([k hasPrefix:@"hideLockScreen"]) hidden += NLOn(k);
        BOOL icon = NLOn(@"customBatteryIconEnabled"), percent = NLOn(@"customBatteryPercentEnabled");
        [a addObject:[self group:@"Lock Screen" footer:nil]];
        [a addObject:[self link:@"Time" summary:[self textSummary:@"time"] symbol:@"clock" tint:NLRGB(0x5B4BEA) page:NLTimeController.class]];
        [a addObject:[self link:@"Date" summary:[self textSummary:@"date"] symbol:@"calendar" tint:NLRGB(0xC2415C) page:NLDateController.class]];
        [a addObject:[self link:@"Photos and Stickers" summary:photos ? [NSString stringWithFormat:@"%d of 4 frames on", photos] : @"Off" symbol:@"photo" tint:NLRGB(0x1A7A55) page:NLPhotosController.class]];
        [a addObject:[self link:@"Icon" summary:NLOn(@"iconEnabled") ? @"On" : @"Off" symbol:@"sparkles" tint:NLRGB(0xA85F00) page:NLIconController.class]];
        [a addObject:[self link:@"Battery" summary:icon && percent ? @"Icon and percentage" : (icon ? @"Icon" : (percent ? @"Percentage" : @"Off")) symbol:@"battery.75" tint:NLRGB(0x2F7D32) page:NLBatteryController.class]];
        [a addObject:[self link:@"Hide Options" summary:hidden ? [NSString stringWithFormat:@"%d hidden", hidden] : @"Nothing hidden" symbol:@"eye.slash" tint:NLRGB(0x5A5A62) page:NLHideController.class]];
    }
    NSString *device = NLLDeviceID();
    NSString *line = device.length ? [@"Device ID: " stringByAppendingString:device] : @"Device ID is not available yet. Respring, then open this page again.";
    NSString *about = active ? @"NextLock is activated on this iPhone." : [NSString stringWithFormat:@"NextLock is a one-time %@ license for this iPhone. Your Device ID is attached to the payment.", NLLPriceText];
    [a addObject:[self group:@"Activation" footer:[NSString stringWithFormat:@"%@\n\n%@", line, about]]];
    PSSpecifier *status = [PSSpecifier preferenceSpecifierNamed:@"Status" target:self set:NULL get:@selector(status:) detail:Nil cell:NLCellValue edit:Nil];
    [a addObject:status];
    if (!active) [a addObject:[self button:[@"Buy License - " stringByAppendingString:NLLPriceText] action:@selector(buy)]];
    [a addObject:[self button:_checking ? @"Checking…" : @"Check Activation" action:@selector(check)]];
    [a addObject:[self button:@"Copy Device ID" action:@selector(copyID)]];
    if (active) { [a addObject:[self group:nil footer:@"NextLock " NL_VERSION " by Next Solution"]]; [a addObject:[self button:@"Reset All Settings" action:@selector(resetAll)]]; }
    return a;
}
- (id)status:(__unused PSSpecifier *)s { return NLActivated() ? @"Activated" : @"Not activated"; }
- (void)buy {
    if (!NLLDeviceID().length) { [self alert:@"Device ID not ready" text:@"Respring, then open Settings > NextLock again."]; return; }
    [UIApplication.sharedApplication openURL:NLLPurchaseURL() options:@{} completionHandler:nil];
}
- (void)check {
    if (_checking) return;
    _checking = YES; [self rebuild];
    NLLCheck(^(BOOL active, NSError *error) {
        self->_checking = NO; [self rebuild];
        if (error) [self alert:@"Couldn't check activation" text:error.localizedDescription];
        else if (active) [self alert:@"NextLock is activated" text:@"Everything is unlocked on this iPhone."];
        else [self alert:@"Not activated yet" text:@"This Device ID isn't activated. If you already paid, send your Device ID to support."];
    });
}
- (void)copyID {
    NSString *device = NLLDeviceID();
    if (!device.length) { [self alert:@"Device ID not ready" text:@"Respring, then open Settings > NextLock again."]; return; }
    UIPasteboard.generalPasteboard.string = device; [self alert:@"Device ID copied" text:device];
}
- (void)resetAll {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Reset all settings?" message:@"Fonts, positions, colors and hide options go back to default. Your photos and activation are kept." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) {
        for (NSString *key in NLReadAll()) if (![key isEqualToString:@"migrated12"]) NLWrite(key, nil);
        NLNotify(NLReloadName); [self rebuild];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)rebuild { [super rebuild]; _home.status.text = [NSString stringWithFormat:@"Version " NL_VERSION ", %@", NLActivated() ? @"activated" : @"not activated"]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"NextLock"; NLRegisterImportedFonts();
    _home = [[NLHomeHeader alloc] initWithFrame:CGRectMake(0, 0, 320, 112)];
    __weak NLRootController *me = self;
    notify_register_dispatch(NLLChangedNotification, &_token, dispatch_get_main_queue(), ^(__unused int t) { [me rebuild]; });
}
- (void)dealloc { notify_cancel(_token); }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UITableView *t = self.table; CGFloat w = t.bounds.size.width;
    if (t && w > 1 && (t.tableHeaderView != _home || fabs(_home.bounds.size.width - w) > 0.5)) { _home.frame = CGRectMake(0, 0, w, 112); t.tableHeaderView = _home; }
}
@end

#pragma mark - Time and date

@implementation NLTextPage
- (NSString *)prefix { return @"time"; }
- (NSString *)k:(NSString *)s { return [self.prefix stringByAppendingString:s]; }
- (int)look { return MAX(0, MIN(NLLookCount - 1, [NLRead([self k:@"Look"]) intValue])); }
- (void)lookInto:(NSMutableArray *)a {
    int look = self.look; const NLLookInfo *i = NLLookGet(look);
    [a addObject:[self group:@"3D Style" footer:look ? nil : @"Ready-made looks with real depth, from Balloon to Gold. They work with any font."]];
    PSSpecifier *s = [self link:@"3D Style" summary:look ? @(i->name) : @"Classic, no 3D" symbol:nil tint:nil page:NLLookController.class];
    [s setProperty:self.prefix forKey:@"nlPrefix"]; [a addObject:s];
    if (!look) return;
    BOOL neon = look == NLLookNeon;
    [a addObject:[self slider:neon ? @"Glow" : @"Depth" key:[self k:@"LookDepth"] min:0 max:2 step:0.05 unit:@"%"]];
    if (!neon) [a addObject:[self slider:@"Light Direction" key:[self k:@"LookLight"] min:-180 max:180 step:5 unit:@"°"]];
    if (!neon && look != NLLookComic) [a addObject:[self slider:look == NLLookCarved ? @"Inner Shadow" : @"Shadow" key:[self k:@"LookShadow"] min:0 max:1 step:0.01 unit:@"%"]];
    [a addObject:[self color:@(i->aName) key:[self k:@"LookColor"] automatic:@"As designed"]];
    if (i->bName) [a addObject:[self color:@(i->bName) key:[self k:@"LookColor2"] automatic:@"As designed"]];
}
- (void)styleInto:(NSMutableArray *)a {
    [self lookInto:a];
    BOOL original = [NLRead([self k:@"Font"]) isEqualToString:@"Original"];
    [a addObject:[self group:@"Font" footer:original ? @"Original follows the font you chose in Apple's Lock Screen editor. Choose another font to change its weight." : nil]];
    PSSpecifier *font = [self link:@"Font" summary:NLRead([self k:@"Font"]) symbol:nil tint:nil page:NLFontController.class];
    [font setProperty:self.prefix forKey:@"nlPrefix"];
    [a addObject:font];
    NSArray *faces = NLFaces(NLRead([self k:@"Font"]));
    if (faces.count > 1) {
        [a addObject:[self list:@"Style" key:[self k:@"FontFace"] values:[@[@""] arrayByAddingObjectsFromArray:[faces valueForKey:@"name"]] titles:[@[@"Automatic"] arrayByAddingObjectsFromArray:[faces valueForKey:@"title"]]]];
    } else if ([NLRead([self k:@"Font"]) hasPrefix:@"System"]) {
        PSSpecifier *w = [self slider:@"Weight" key:[self k:@"FontWeight"] min:0 max:8 step:1 unit:@""];
        [w setProperty:NLWeightNames() forKey:@"nlNames"]; [a addObject:w];
    }
    [a addObject:[self toggle:@"Italic" key:[self k:@"Italic"]]];
    [a addObject:[self group:@"Size" footer:@"Use - and + for small steps. Double-tap a value to put it back to default."]];
    [a addObject:[self size:@"Size" key:[self k:@"Scale"]]];
    [a addObject:[self slider:@"Letter Spacing" key:[self k:@"Tracking"] min:-15 max:40 step:0.5 unit:@" pt"]];
}
- (void)placeInto:(NSMutableArray *)a {
    [a addObject:[self group:@"Location" footer:@"Positions are measured from Apple's own spot, so 0 is always the original place. Keep On Screen keeps text clear of the Dynamic Island and the edges, and the sliders stop where the screen does."]];
    [a addObject:[self button:@"Arrange on Screen" action:@selector(openArrange)]];
    [a addObject:[self offset:@"Left / Right" element:self.focus vertical:NO]];
    [a addObject:[self offset:@"Up / Down" element:self.focus vertical:YES]];
    [a addObject:[self tilt:[self k:@"Rotation"]]];
    [a addObject:[self toggle:@"Keep On Screen" key:@"keepOnScreen"]];
}
- (void)effectsInto:(NSMutableArray *)a {
    if (self.look) return;   // the 3D style has its own edges, color and shadow
    [a addObject:[self group:@"Outline" footer:nil]];
    [a addObject:[self list:@"Outline" key:[self k:@"Outline"] values:@[@0, @1, @2] titles:@[@"Off", @"Outlined", @"Hollow"]]];
    NSInteger outline = [NLRead([self k:@"Outline"]) integerValue];
    if (outline) [a addObject:[self slider:@"Outline Width" key:[self k:@"OutlineWidth"] min:0.5 max:12 step:0.5 unit:@""]];
    if (outline == 1) [a addObject:[self color:@"Outline Color" key:[self k:@"OutlineColor"] automatic:nil]];
    [a addObject:[self group:@"Shadow and Glow" footer:NLOn([self k:@"ShadowEnabled"]) ? @"For a glow, use a bright color, more blur, and 0 for both directions." : nil]];
    [a addObject:[self toggle:@"Shadow" key:[self k:@"ShadowEnabled"]]];
    if (NLOn([self k:@"ShadowEnabled"])) {
        [a addObject:[self color:@"Shadow Color" key:[self k:@"ShadowColor"] automatic:nil]];
        [a addObject:[self slider:@"Strength" key:[self k:@"ShadowOpacity"] min:0 max:1 step:0.01 unit:@"%"]];
        [a addObject:[self slider:@"Blur" key:[self k:@"ShadowRadius"] min:0 max:[self.prefix isEqualToString:@"date"] ? 16 : 32 step:0.5 unit:@" pt"]];
        [a addObject:[self slider:@"Shadow Left / Right" key:[self k:@"ShadowOffsetX"] min:-40 max:40 step:0.5 unit:@" pt"]];
        [a addObject:[self slider:@"Shadow Up / Down" key:[self k:@"ShadowOffsetY"] min:-40 max:40 step:0.5 unit:@" pt"]];
    }
}
- (NSArray *)resetKeys {
    NSMutableArray *keys = [NSMutableArray array];
    BOOL time = [self.prefix isEqualToString:@"time"];
    for (NSString *k in NLDefaults()) if ([k hasPrefix:self.prefix] || (time && [k hasPrefix:@"customClock"]) || (!time && [k isEqualToString:@"customDateFormat"])) [keys addObject:k];
    return keys;
}
@end

@implementation NLTimeController
- (NLElement)focus { return NLElementTime; }
- (NSArray *)build {
    NSMutableArray *a = [NSMutableArray array];
    BOOL on = NLOn(@"customTimeEnabled");
    [a addObject:[self group:nil footer:on ? nil : @"Turn this on to choose the font, size, color and place of the clock. While it is off, Apple's clock is untouched."]];
    [a addObject:[self toggle:@"Custom Time" key:@"customTimeEnabled"]];
    if (!on) return a;
    [self styleInto:a];
    [a addObject:[self list:@"Layout" key:@"timeLayout" values:@[@0, @1] titles:@[@"One line", @"Stacked"]]];
    if (NLOn(@"timeLayout")) [a addObject:[self slider:@"Line Spacing" key:@"timeLineSpacing" min:0.5 max:1.6 step:0.01 unit:@"%"]];
    [self placeInto:a];
    [a addObject:[self group:self.look ? @"Transparency" : @"Color" footer:self.look ? nil : @"Auto uses the color from Apple's Lock Screen editor."]];
    if (!self.look) {
        [a addObject:[self color:@"Clock Color" key:@"timeColor" automatic:@"Automatic"]];
        [a addObject:[self color:@"Minutes Color" key:@"timeMinuteColor" automatic:@"Same as clock"]];
    }
    [a addObject:[self slider:@"Opacity" key:@"timeOpacity" min:0.05 max:1 step:0.01 unit:@"%"]];
    [self effectsInto:a];
    [a addObject:[self group:@"Format" footer:self.look ? @"With seconds on, a 3D clock is redrawn every second, slightly softer. Seconds pause while the screen is off." : @"Seconds pause while the screen is off or always-on, to save battery."]];
    [a addObject:[self list:@"Clock Format" key:@"customClockTimeMode" values:@[@"system", @"12", @"24"] titles:@[@"Same as iPhone", @"12-hour", @"24-hour"]]];
    [a addObject:[self toggle:@"Leading Zero" key:@"timeLeadingZero"]];
    [a addObject:[self toggle:@"Show AM / PM" key:@"timeShowAMPM"]];
    [a addObject:[self toggle:@"Show Seconds" key:@"customClockShowSeconds"]];
    return a;
}
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Time"; }
@end

@implementation NLDateController
- (NSString *)prefix { return @"date"; }
- (NLElement)focus { return NLElementDate; }
- (NSArray *)build {
    NSMutableArray *a = [NSMutableArray array];
    BOOL on = NLOn(@"customDateEnabled");
    [a addObject:[self group:nil footer:on ? @"Charging and similar messages still appear in their usual place." : @"While this is off, Apple's date is untouched."]];
    [a addObject:[self toggle:@"Custom Date" key:@"customDateEnabled"]];
    if (!on) return a;
    NSArray *formats = @[@"EEEE, MMMM d", @"EEEE, d MMMM", @"EEE d MMM", @"EEE, MMM d", @"EEEE", @"d MMMM yyyy", @"dd/MM/yyyy", @"MM/dd/yyyy", @"d.M."];
    NSMutableArray *values = [NSMutableArray arrayWithObject:@"system"], *titles = [NSMutableArray arrayWithObject:@"Same as iPhone"];
    NSDateFormatter *f = [NSDateFormatter new];
    for (NSString *x in formats) { f.dateFormat = x; [values addObject:x]; [titles addObject:[f stringFromDate:NSDate.date]]; }
    [values addObject:@"custom"]; [titles addObject:@"Custom"];
    BOOL custom = [NLRead(@"dateFormat") isEqualToString:@"custom"];
    [a addObject:[self group:@"Format" footer:custom ? @"EEEE weekday, EEE short weekday, d day, MMMM month, MMM short month, yyyy year. Example: EEE d MMM" : nil]];
    [a addObject:[self list:@"Date Format" key:@"dateFormat" values:values titles:titles]];
    if (custom) {
        PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:@"Pattern" target:self set:@selector(nlSet:specifier:) get:@selector(nlGet:) detail:Nil cell:NLCellEdit edit:Nil];
        [s setProperty:@"customDateFormat" forKey:@"nlKey"]; [s setProperty:@YES forKey:@"noAutoCorrect"]; [a addObject:s];
    }
    [a addObject:[self list:@"Letters" key:@"dateCase" values:@[@0, @1, @2] titles:@[@"Normal", @"UPPERCASE", @"lowercase"]]];
    [self styleInto:a];
    [self placeInto:a];
    [a addObject:[self group:self.look ? @"Transparency" : @"Color" footer:nil]];
    if (!self.look) [a addObject:[self color:@"Date Color" key:@"dateColor" automatic:@"Automatic"]];
    [a addObject:[self slider:@"Opacity" key:@"dateOpacity" min:0.05 max:1 step:0.01 unit:@"%"]];
    [self effectsInto:a];
    return a;
}
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Date"; }
@end

#pragma mark - Photos

@interface NLPhotosController () <PHPickerViewControllerDelegate>
@end
@implementation NLPhotosController { NSInteger _frame; }
- (NLElement)focus { return NLElementPhoto1 + MAX(1, _frame) - 1; }
- (NSString *)k:(NSString *)s { return [NSString stringWithFormat:@"photoFrame%ld%@", (long)MAX(1, _frame), s]; }
- (NSString *)sideKey:(NSString *)s { return _frame <= 1 ? [@"photoFrame" stringByAppendingString:s] : [self k:s]; }
- (UIView *)headerExtra {
    UISegmentedControl *s = [[UISegmentedControl alloc] initWithItems:@[@"Frame 1", @"Frame 2", @"Frame 3", @"Frame 4"]];
    s.selectedSegmentIndex = 0;
    [s addTarget:self action:@selector(choseFrame:) forControlEvents:UIControlEventValueChanged];
    return s;
}
- (void)choseFrame:(UISegmentedControl *)s { _frame = s.selectedSegmentIndex + 1; self.preview.focus = self.focus; [self rebuild]; }
- (NSArray *)build {
    NSMutableArray *a = [NSMutableArray array];
    BOOL photo = NLHasPhoto(MAX(1, _frame)), on = photo && NLOn([self k:@"Enabled"]);
    NSMutableArray *source = [NSMutableArray array];
    [source addObject:[self group:on ? @"Photo" : nil footer:photo ? (on ? nil : @"Turn this frame on to edit it.") : @"Choose a photo or a transparent sticker. The whole image is kept; nothing is cropped."]];
    if (photo) [source addObject:[self toggle:@"Show This Frame" key:[self k:@"Enabled"]]];
    [source addObject:[self button:photo ? @"Change Photo" : @"Choose Photo" action:@selector(choose)]];
    if (photo) [source addObject:[self button:@"Remove Photo" action:@selector(removePhoto)]];
    if (!on) return source;
    BOOL sticker = NLIsSticker(MAX(1, _frame));
    NSInteger mode = [NLRead([self k:@"ContentMode"]) integerValue];
    [a addObject:[self group:@"Tilt and Border" footer:sticker ? @"The border follows the shape of the sticker." : nil]];
    [a addObject:[self tilt:[self k:@"Rotation"]]];
    [a addObject:[self slider:@"Border Width" key:[self k:@"Border"] min:0 max:30 step:0.5 unit:@" pt"]];
    PSSpecifier *rim = [self color:@"Border Color" key:[self k:@"BorderColor"] automatic:nil];
    [rim setProperty:@{[self k:@"Border"]: @6} forKey:@"nlNeeds"]; [a addObject:rim];
    [a addObject:[self group:@"Look" footer:@"Auto shows stickers whole and fills the frame with normal photos."]];
    if (!sticker) [a addObject:[self slider:@"Corner Rounding" key:[self k:@"Corner"] min:0 max:50 step:1 unit:@"%%"]];
    [a addObject:[self slider:@"Opacity" key:[self k:@"Opacity"] min:0.05 max:1 step:0.01 unit:@"%"]];
    [a addObject:[self list:@"Photo Display" key:[self k:@"ContentMode"] values:@[@0, @2, @3, @1] titles:@[@"Auto", @"Full Photo", @"Fill and Crop", @"Stretch"]]];
    [a addObject:[self toggle:@"Shadow" key:[self k:@"Shadow"]]];
    [a addObjectsFromArray:source];
    CGSize screen = UIScreen.mainScreen.bounds.size;
    double w = MIN(screen.width, screen.height), h = MAX(screen.width, screen.height);
    BOOL whole = mode == 2 || (mode == 0 && sticker);
    [a addObject:[self group:@"Size" footer:whole ? @"The whole picture is shown, so one size sets both sides." : nil]];
    if (whole) {
        PSSpecifier *s = [self slider:@"Size" key:[self sideKey:@"Width"] min:20 max:w step:1 unit:@" pt"];
        [s setProperty:[self sideKey:@"Height"] forKey:@"nlAlso"]; [a addObject:s];
    } else {
        [a addObject:[self slider:@"Width" key:[self sideKey:@"Width"] min:20 max:w step:1 unit:@" pt"]];
        [a addObject:[self slider:@"Height" key:[self sideKey:@"Height"] min:20 max:h step:1 unit:@" pt"]];
    }
    [a addObject:[self group:@"Location" footer:@"Attach a frame to the time or date and it moves along with it."]];
    [a addObject:[self button:@"Arrange on Screen" action:@selector(openArrange)]];
    [a addObject:[self offset:@"Left / Right" element:self.focus vertical:NO]];
    [a addObject:[self offset:@"Up / Down" element:self.focus vertical:YES]];
    [a addObject:[self list:@"Attach To" key:[self k:@"AnchorTarget"] values:@[@2, @0, @1] titles:@[@"Nothing", @"Time", @"Date"]]];
    [a addObject:[self list:@"Placement" key:[self k:@"Position"] values:@[@0, @1, @2, @3] titles:@[@"Left", @"Right", @"Above", @"Below"]]];
    return a;
}
- (void)choose {
    PHPickerConfiguration *c = [PHPickerConfiguration new];
    c.selectionLimit = 1; c.filter = PHPickerFilter.imagesFilter;
    PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:c];
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (!provider) return;
    NSInteger frame = MAX(1, _frame);
    [provider loadDataRepresentationForTypeIdentifier:@"public.image" completionHandler:^(NSData *data, __unused NSError *error) {
        BOOL saved = NLSavePhoto(data, frame);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!saved) { [self alert:@"Couldn't use this photo" text:@"Try another image."]; return; }
            NLSet([NSString stringWithFormat:@"photoFrame%ldEnabled", (long)frame], @YES);
            [self rebuild];
        });
    }];
}
- (void)removePhoto { NLRemovePhoto(MAX(1, _frame)); NLSet([self k:@"Enabled"], @NO); [self rebuild]; }
- (void)viewDidLoad { _frame = 1; [super viewDidLoad]; self.title = @"Photos"; }
@end

#pragma mark - Icon, battery, hide

@implementation NLIconController
- (NLElement)focus { return NLElementIcon; }
- (NSArray *)resetKeys { return @[@"iconEnabled", @"iconName", @"iconSize", @"iconColor", @"iconRotation", @"anchorTarget", @"iconPosition", @"iconOffsetX", @"iconOffsetY"]; }
- (NSArray *)build {
    NSMutableArray *a = [NSMutableArray array];
    [a addObject:[self group:nil footer:nil]];
    [a addObject:[self toggle:@"Show Icon" key:@"iconEnabled"]];
    if (!NLOn(@"iconEnabled")) return a;
    NSArray *names = @[@"sparkles", @"star.fill", @"heart.fill", @"moon.stars.fill", @"moon.fill", @"sun.max.fill", @"cloud.fill", @"snowflake", @"bolt.fill", @"flame.fill", @"leaf.fill", @"pawprint.fill", @"crown.fill", @"music.note", @"headphones", @"gamecontroller.fill", @"airplane", @"car.fill", @"camera.fill", @"book.fill", @"lock.fill", @"bell.fill", @"face.smiling.fill", @"globe", @"applelogo", @"figure.walk", @"cup.and.saucer.fill", @"gift.fill", @"paperplane.fill", @"drop.fill"];
    NSMutableArray *titles = [NSMutableArray array];
    for (NSString *n in names) [titles addObject:[[[n stringByReplacingOccurrencesOfString:@".fill" withString:@""] stringByReplacingOccurrencesOfString:@"." withString:@" "] capitalizedString]];
    [a addObject:[self group:@"Look" footer:@"Any SF Symbol name works in Symbol Name."]];
    [a addObject:[self list:@"Symbol" key:@"iconName" values:names titles:titles]];
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:@"Symbol Name" target:self set:@selector(nlSet:specifier:) get:@selector(nlGet:) detail:Nil cell:NLCellEdit edit:Nil];
    [s setProperty:@"iconName" forKey:@"nlKey"]; [s setProperty:@YES forKey:@"noAutoCorrect"]; [a addObject:s];
    [a addObject:[self color:@"Color" key:@"iconColor" automatic:nil]];
    [a addObject:[self slider:@"Size" key:@"iconSize" min:8 max:200 step:1 unit:@" pt"]];
    [a addObject:[self tilt:@"iconRotation"]];
    [a addObject:[self group:@"Location" footer:nil]];
    [a addObject:[self button:@"Arrange on Screen" action:@selector(openArrange)]];
    [a addObject:[self list:@"Attach To" key:@"anchorTarget" values:@[@0, @1, @2] titles:@[@"Time", @"Date", @"Nothing"]]];
    [a addObject:[self list:@"Placement" key:@"iconPosition" values:@[@0, @1, @2, @3] titles:@[@"Left", @"Right", @"Above", @"Below"]]];
    [a addObject:[self offset:@"Left / Right" element:NLElementIcon vertical:NO]];
    [a addObject:[self offset:@"Up / Down" element:NLElementIcon vertical:YES]];
    return a;
}
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Icon"; }
@end

@implementation NLBatteryController
- (NLElement)focus { return NLElementBattery; }
- (NSArray *)resetKeys { return @[@"customBatteryIconEnabled", @"customBatteryPercentEnabled", @"batterySize", @"batteryRotation", @"batteryColor", @"batteryOffsetX", @"batteryOffsetY"]; }
- (NSArray *)build {
    NSMutableArray *a = [NSMutableArray array];
    [a addObject:[self group:nil footer:@"Starts under the clock, or under your widgets when you have a widget row."]];
    [a addObject:[self toggle:@"Battery Icon" key:@"customBatteryIconEnabled"]];
    [a addObject:[self toggle:@"Battery Percentage" key:@"customBatteryPercentEnabled"]];
    if (!NLOn(@"customBatteryIconEnabled") && !NLOn(@"customBatteryPercentEnabled")) return a;
    [a addObject:[self group:@"Look" footer:nil]];
    [a addObject:[self slider:@"Size" key:@"batterySize" min:8 max:80 step:1 unit:@" pt"]];
    [a addObject:[self tilt:@"batteryRotation"]];
    [a addObject:[self color:@"Color" key:@"batteryColor" automatic:nil]];
    [a addObject:[self group:@"Location" footer:nil]];
    [a addObject:[self button:@"Arrange on Screen" action:@selector(openArrange)]];
    [a addObject:[self offset:@"Left / Right" element:NLElementBattery vertical:NO]];
    [a addObject:[self offset:@"Up / Down" element:NLElementBattery vertical:YES]];
    return a;
}
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Battery"; }
@end

@implementation NLHideController
- (NSArray *)resetKeys { return @[@"hideLockScreenTime", @"hideLockScreenDate", @"hideLockScreenFlashlight", @"hideLockScreenCamera", @"hideLockScreenStatusBar", @"hideLockScreenOtherText", @"hideLockScreenBars"]; }
- (NSArray *)build {
    return @[[self group:@"Apple's Clock" footer:@"A custom time or date already replaces Apple's. Use these to hide them without a replacement."],
             [self toggle:@"Hide Time" key:@"hideLockScreenTime"], [self toggle:@"Hide Date" key:@"hideLockScreenDate"],
             [self group:@"Buttons and Bars" footer:@"Turning a switch off always brings that item back. Hidden buttons can't be pressed by accident."],
             [self toggle:@"Hide Flashlight Button" key:@"hideLockScreenFlashlight"], [self toggle:@"Hide Camera Button" key:@"hideLockScreenCamera"],
             [self toggle:@"Hide Status Bar" key:@"hideLockScreenStatusBar"], [self toggle:@"Hide Other Text" key:@"hideLockScreenOtherText"],
             [self toggle:@"Hide Home and Control Center Bars" key:@"hideLockScreenBars"]];
}
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Hide Options"; }
@end
