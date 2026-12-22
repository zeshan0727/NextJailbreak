// Module Glass 1.2 — Settings bundle. Self-contained: no NextAura AuraPrefs
// copy and no Preferences-wide injection. One controller class serves the main
// page and the five category pages (the page's plist comes from its link).

#import <UIKit/UIKit.h>
#import <PhotosUI/PhotosUI.h>
#import <QuartzCore/QuartzCore.h>
#import <spawn.h>
#import <sys/wait.h>
#import "../MGShared.h"

extern char **environ;

#pragma mark - Preferences.framework (private) interfaces used here

@interface PSSpecifier : NSObject
@property (nonatomic, retain) NSString *name;
- (id)propertyForKey:(NSString *)key;
- (void)setProperty:(id)value forKey:(NSString *)key;
@end

@interface PSViewController : UIViewController
- (PSSpecifier *)specifier;
@end

@interface PSListController : PSViewController {
    NSArray *_specifiers;
}
- (NSArray *)specifiers;
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier;
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath;
- (void)reloadSpecifiers;
- (UITableView *)table;
@end

#pragma mark - Brand header (Next Jailbreak design from 1.1.19)

static UIColor *MGBrandColor(NSUInteger rgb, CGFloat alpha) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:alpha];
}

@interface MGBrandHeaderView : UIView
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) CAGradientLayer *gradient;
@property (nonatomic, strong) UIView *iconPlate;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *brandLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *versionLabel;
@property (nonatomic, strong) UIView *accentLine;
@end

@implementation MGBrandHeaderView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.backgroundColor = UIColor.clearColor;

    _card = [UIView new];
    _card.layer.cornerRadius = 22.0;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    _card.layer.borderColor = MGBrandColor(0x6CF58C, 0.34).CGColor;
    _card.layer.shadowColor = UIColor.blackColor.CGColor;
    _card.layer.shadowOpacity = 0.28;
    _card.layer.shadowRadius = 18.0;
    _card.layer.shadowOffset = CGSizeMake(0.0, 10.0);
    [self addSubview:_card];

    _gradient = [CAGradientLayer layer];
    _gradient.colors = @[(__bridge id)MGBrandColor(0x07100B, 1.0).CGColor,
                         (__bridge id)MGBrandColor(0x11172A, 1.0).CGColor,
                         (__bridge id)MGBrandColor(0x080A0E, 1.0).CGColor];
    _gradient.locations = @[@0.0, @0.55, @1.0];
    _gradient.startPoint = CGPointMake(0.0, 0.0);
    _gradient.endPoint = CGPointMake(1.0, 1.0);
    _gradient.cornerRadius = 22.0;
    [_card.layer insertSublayer:_gradient atIndex:0];

    _iconPlate = [UIView new];
    _iconPlate.backgroundColor = MGBrandColor(0xFFFFFF, 0.08);
    _iconPlate.layer.cornerRadius = 17.0;
    _iconPlate.layer.cornerCurve = kCACornerCurveContinuous;
    _iconPlate.layer.borderWidth = 1.0;
    _iconPlate.layer.borderColor = MGBrandColor(0x6CF58C, 0.52).CGColor;
    _iconPlate.layer.shadowColor = MGBrandColor(0x6CF58C, 1.0).CGColor;
    _iconPlate.layer.shadowOpacity = 0.38;
    _iconPlate.layer.shadowRadius = 13.0;
    _iconPlate.layer.shadowOffset = CGSizeZero;
    [_card addSubview:_iconPlate];

    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:28.0 weight:UIImageSymbolWeightSemibold];
    _iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"square.grid.2x2.fill" withConfiguration:configuration]];
    _iconView.contentMode = UIViewContentModeScaleAspectFit;
    _iconView.tintColor = MGBrandColor(0x71F994, 1.0);
    [_iconPlate addSubview:_iconView];

    _brandLabel = [UILabel new];
    _brandLabel.text = @"NEXT JAILBREAK";
    _brandLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightBold];
    _brandLabel.textColor = MGBrandColor(0x71F994, 1.0);
    _brandLabel.accessibilityLabel = @"Next Jailbreak";
    [_card addSubview:_brandLabel];

    _titleLabel = [UILabel new];
    _titleLabel.text = @"Module Glass";
    _titleLabel.font = [UIFont systemFontOfSize:27.0 weight:UIFontWeightBold];
    _titleLabel.textColor = UIColor.whiteColor;
    _titleLabel.adjustsFontSizeToFitWidth = YES;
    _titleLabel.minimumScaleFactor = 0.82;
    [_card addSubview:_titleLabel];

    _subtitleLabel = [UILabel new];
    _subtitleLabel.text = @"Premium Control Center styling";
    _subtitleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
    _subtitleLabel.textColor = MGBrandColor(0xD5DBE7, 0.82);
    [_card addSubview:_subtitleLabel];

    _versionLabel = [UILabel new];
    _versionLabel.text = @MG_VERSION "  •  iOS 15+";
    _versionLabel.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightSemibold];
    _versionLabel.textAlignment = NSTextAlignmentCenter;
    _versionLabel.textColor = MGBrandColor(0xDDFDE5, 0.94);
    _versionLabel.backgroundColor = MGBrandColor(0x6CF58C, 0.13);
    _versionLabel.layer.cornerRadius = 10.0;
    _versionLabel.layer.masksToBounds = YES;
    [_card addSubview:_versionLabel];

    _accentLine = [UIView new];
    _accentLine.backgroundColor = MGBrandColor(0x6CF58C, 0.88);
    _accentLine.layer.cornerRadius = 1.5;
    [_card addSubview:_accentLine];

    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"Module Glass by Next Jailbreak. Premium Control Center styling. Version " MG_VERSION ".";
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat cardWidth = MAX(0.0, CGRectGetWidth(self.bounds) - 32.0);
    self.card.frame = CGRectMake(16.0, 10.0, cardWidth, 144.0);
    self.gradient.frame = self.card.bounds;
    self.iconPlate.frame = CGRectMake(18.0, 24.0, 62.0, 62.0);
    self.iconView.frame = CGRectInset(self.iconPlate.bounds, 15.0, 15.0);
    CGFloat textWidth = MAX(0.0, cardWidth - 96.0 - 18.0);
    self.brandLabel.frame = CGRectMake(96.0, 20.0, textWidth, 16.0);
    self.titleLabel.frame = CGRectMake(96.0, 39.0, textWidth, 34.0);
    self.subtitleLabel.frame = CGRectMake(96.0, 75.0, textWidth, 19.0);
    self.accentLine.frame = CGRectMake(18.0, 109.0, 40.0, 3.0);
    self.versionLabel.frame = CGRectMake(68.0, 100.0, 142.0, 23.0);
}
@end

#pragma mark - Helpers

static NSString *MGJailbreakRoot(void) {
    Dl_info info;
    if (dladdr((const void *)&MGJailbreakRoot, &info) && info.dli_fname) {
        NSString *path = @(info.dli_fname);
        NSRange range = [path rangeOfString:@"/Library/PreferenceBundles/"];
        if (range.location != NSNotFound) return [path substringToIndex:range.location];
    }
    return @"/var/jb";
}

static NSString *MGHexFromColor(UIColor *color) {
    CGFloat r = 1.0, g = 1.0, b = 1.0, a = 1.0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 1.0;
        if ([color getWhite:&w alpha:&a]) r = g = b = w;
    }
    return [NSString stringWithFormat:@"#%02lX%02lX%02lX",
            (long)lround(MAX(0.0, MIN(1.0, r)) * 255.0),
            (long)lround(MAX(0.0, MIN(1.0, g)) * 255.0),
            (long)lround(MAX(0.0, MIN(1.0, b)) * 255.0)];
}

static UIColor *MGColorFromHex(id input) {
    if (![input isKindOfClass:NSString.class]) return UIColor.whiteColor;
    NSString *hex = [[(NSString *)input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] uppercaseString];
    if ([hex hasPrefix:@"#"]) hex = [hex substringFromIndex:1];
    unsigned int value = 0;
    if (hex.length != 6 || ![[NSScanner scannerWithString:hex] scanHexInt:&value]) return UIColor.whiteColor;
    return [UIColor colorWithRed:((value >> 16) & 0xFF) / 255.0 green:((value >> 8) & 0xFF) / 255.0 blue:(value & 0xFF) / 255.0 alpha:1.0];
}

static void MGSetSetting(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, MGSettingsDomain);
    CFPreferencesAppSynchronize(MGSettingsDomain);
}

static BOOL MGImageExists(NSString *slot) {
    return [NSFileManager.defaultManager fileExistsAtPath:MGImagePathForSlot(slot)];
}

// Saves a screen-sized JPEG. Full camera resolution isn't needed behind a
// Control Center tile and would only cost memory in SpringBoard.
static BOOL MGSaveImage(UIImage *image, NSString *slot) {
    CGSize size = image.size;
    CGFloat longest = MAX(size.width, size.height);
    if (longest <= 0) return NO;
    CGFloat factor = MIN(1.0, 1400.0 / longest);
    CGSize target = CGSizeMake(floor(size.width * factor), floor(size.height * factor));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1.0;
    format.opaque = YES;
    UIImage *resized = [[[UIGraphicsImageRenderer alloc] initWithSize:target format:format] imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        [image drawInRect:CGRectMake(0, 0, target.width, target.height)];
    }];
    NSData *data = UIImageJPEGRepresentation(resized, 0.9);
    if (!data.length) return NO;
    [NSFileManager.defaultManager createDirectoryAtPath:MGImageDirectory withIntermediateDirectories:YES attributes:nil error:nil];
    return [data writeToFile:MGImagePathForSlot(slot) atomically:YES];
}


#pragma mark - Controller


#pragma mark - Row icons and Layout preview

// Settings-style row icons: a coloured rounded square with a white SF Symbol,
// set per row from the plist ("mgSymbol", "mgTint").
static UIImage *MGRowIcon(NSString *symbol, NSString *tintHex) {
    static NSCache *cache;
    if (!cache) cache = [NSCache new];
    NSString *key = [NSString stringWithFormat:@"%@|%@", symbol, tintHex];
    UIImage *cached = [cache objectForKey:key];
    if (cached) return cached;
    unsigned int rgb = 0;
    [[NSScanner scannerWithString:[tintHex stringByReplacingOccurrencesOfString:@"#" withString:@""]] scanHexInt:&rgb];
    UIColor *tint = [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1.0];
    UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]]
                      imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGSize size = CGSizeMake(29, 29);
    UIImage *icon = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [tint setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height) cornerRadius:7] fill];
        if (glyph) {
            CGSize g = glyph.size;
            CGFloat scale = MIN(1.0, MIN(19.0 / g.width, 19.0 / g.height));
            CGSize d = CGSizeMake(g.width * scale, g.height * scale);
            [glyph drawInRect:CGRectMake((size.width - d.width) / 2, (size.height - d.height) / 2, d.width, d.height)];
        }
    }];
    [cache setObject:icon forKey:key];
    return icon;
}

// Header for the Layout page: a small live drawing of the Control Center grid.
@interface MGGridPreviewView : UIView
@end

@implementation MGGridPreviewView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) self.backgroundColor = UIColor.clearColor;
    return self;
}
- (void)drawRect:(CGRect)rect {
    BOOL five = [MGCopySetting(@"CCModuleFiveColumns") boolValue];
    NSUInteger cols = five ? 5 : 4, cw = 2, ch = 2;
    NSArray<NSString *> *parts = [MGCopySetting(@"CCModuleConnectivitySize") isKindOfClass:NSString.class] ? [MGCopySetting(@"CCModuleConnectivitySize") componentsSeparatedByString:@"x"] : nil;
    if (parts.count == 2) { cw = MIN(cols, (NSUInteger)MAX(2, parts[0].integerValue)); ch = (NSUInteger)MIN(5, MAX(2, parts[1].integerValue)); }
    BOOL round = [MGCopySetting(@"CCModuleRoundModules") boolValue];
    CGRect card = CGRectInset(self.bounds, 16, 8);
    [[UIColor secondarySystemGroupedBackgroundColor] setFill];
    [[UIBezierPath bezierPathWithRoundedRect:card cornerRadius:12] fill];
    CGFloat cell = 13, gap = five ? 2.5 : 3.5;
    NSUInteger rows = MAX(ch + 2, (NSUInteger)4);
    CGFloat gridW = cols * cell + (cols - 1) * gap, gridH = rows * cell + (rows - 1) * gap;
    CGPoint o = CGPointMake(CGRectGetMinX(card) + 18, CGRectGetMidY(card) - gridH / 2);
    UIColor *purple = [UIColor colorWithRed:0x53/255.0 green:0x4A/255.0 blue:0xB7/255.0 alpha:1];
    UIColor *teal = [UIColor colorWithRed:0x1D/255.0 green:0x9E/255.0 blue:0x75/255.0 alpha:1];
    NSMutableArray<NSMutableArray *> *used = [NSMutableArray array];
    for (NSUInteger r = 0; r < rows; r++) { NSMutableArray *row = [NSMutableArray array]; for (NSUInteger c = 0; c < cols; c++) [row addObject:@NO]; [used addObject:row]; }
    void (^block)(NSUInteger, NSUInteger, NSUInteger, NSUInteger, UIColor *, BOOL) = ^(NSUInteger c, NSUInteger r, NSUInteger w, NSUInteger h, UIColor *color, BOOL roundable) {
        CGRect f = CGRectMake(o.x + c * (cell + gap), o.y + r * (cell + gap), w * cell + (w - 1) * gap, h * cell + (h - 1) * gap);
        CGFloat radius = (round && roundable) ? MIN(f.size.width, f.size.height) / 2 : 4;
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:f cornerRadius:radius] fill];
        for (NSUInteger y = r; y < r + h && y < rows; y++) for (NSUInteger x = c; x < c + w && x < cols; x++) used[y][x] = @YES;
    };
    block(0, 0, cw, ch, teal, NO);
    for (NSUInteger r = 0; r < rows; r++) for (NSUInteger c = 0; c < cols; c++) if (![used[r][c] boolValue]) block(c, r, 1, 1, [purple colorWithAlphaComponent:0.85], YES);
    CGFloat textX = o.x + gridW + 16;
    NSDictionary *title = @{NSFontAttributeName: [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold], NSForegroundColorAttributeName: UIColor.labelColor};
    NSDictionary *sub = @{NSFontAttributeName: [UIFont systemFontOfSize:13], NSForegroundColorAttributeName: UIColor.secondaryLabelColor};
    [@"Control Center layout" drawAtPoint:CGPointMake(textX, CGRectGetMidY(card) - 22) withAttributes:title];
    NSString *detail = [NSString stringWithFormat:@"%lu columns · Connectivity %lu×%lu%@", (unsigned long)cols, (unsigned long)cw, (unsigned long)ch, round ? @" · Round" : @""];
    [detail drawAtPoint:CGPointMake(textX, CGRectGetMidY(card) + 2) withAttributes:sub];
}
@end

@interface MGRootListController : PSListController <PHPickerViewControllerDelegate, UIColorPickerViewControllerDelegate>
@property (nonatomic, copy) NSString *pendingSlot;
@property (nonatomic, copy) NSString *pendingTitle;
- (void)mg_rebuild;
@end

@implementation MGRootListController

- (NSString *)mg_plistName {
    NSString *name = [[self specifier] propertyForKey:@"mgPlist"];
    return [name isKindOfClass:NSString.class] && name.length ? name : @"Root";
}

- (BOOL)mg_isRoot {
    return [[self mg_plistName] isEqualToString:@"Root"];
}

// Before activation only the Activation section is shown.
- (BOOL)mg_locked {
    return [self mg_isRoot] && !MGStoredLicenseActive();
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        MGMigrateLegacySettings();
        NSArray *specifiers = [self loadSpecifiersFromPlistName:[self mg_plistName] target:self];
        if ([self mg_locked]) {
            NSMutableArray *visible = [NSMutableArray array];
            for (PSSpecifier *specifier in specifiers) {
                if ([[specifier propertyForKey:@"mgSection"] isEqual:@"activation"]) [visible addObject:specifier];
            }
            specifiers = visible;
        } else if ([self mg_isRoot]) {
            // Already activated: the license details move to the bottom of the page,
            // and there's nothing left to buy.
            NSMutableArray *rest = [NSMutableArray array];
            NSMutableArray *license = [NSMutableArray array];
            for (PSSpecifier *specifier in specifiers) {
                if (![[specifier propertyForKey:@"mgSection"] isEqual:@"activation"]) { [rest addObject:specifier]; continue; }
                if ([[specifier propertyForKey:@"action"] isEqual:@"buyLicense:"]) continue;
                [license addObject:specifier];
            }
            PSSpecifier *header = license.firstObject;
            if ([[header propertyForKey:@"cell"] isEqual:@"PSGroupCell"]) {
                [header setProperty:@"Module Glass is activated on this iPhone: a lifetime license linked to this Device ID." forKey:@"footerText"];
            }
            specifiers = [rest arrayByAddingObjectsFromArray:license];
        }
        // Mark modules that already have a photo.
        for (PSSpecifier *specifier in specifiers) {
            NSString *slot = [specifier propertyForKey:@"moduleSlot"];
            NSString *title = [specifier propertyForKey:@"moduleTitle"];
            if ([slot isKindOfClass:NSString.class] && [title isKindOfClass:NSString.class]) {
                specifier.name = MGImageExists(slot) ? [title stringByAppendingString:@"  ✓"] : title;
            }
        }
        _specifiers = specifiers;
    }
    return _specifiers;
}

static void MGLicenseChangedInSettings(__unused CFNotificationCenterRef center, void *observer, __unused CFStringRef name,
                                       __unused const void *object, __unused CFDictionaryRef info) {
    MGRootListController *controller = (__bridge MGRootListController *)observer;
    dispatch_async(dispatch_get_main_queue(), ^{ [controller mg_rebuild]; });
}

- (void)mg_rebuild {
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    if (![self mg_isRoot]) return;
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self, MGLicenseChangedInSettings,
                                    (__bridge CFStringRef)MGLicenseChangedName, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    MGPrepareLicenseDisplay();
    NSTimeInterval last = [MGLicenseDefaults() doubleForKey:@"licenseLastCheck"];
    if (NSDate.date.timeIntervalSince1970 - last > 60.0) {
        __weak __typeof(self) weakSelf = self;
        MGCheckLicense(^(__unused BOOL active, __unused NSError *error) { [weakSelf mg_rebuild]; });
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [super tableView:tableView cellForRowAtIndexPath:indexPath];
    PSSpecifier *spec = [cell respondsToSelector:@selector(specifier)] ? [(id)cell performSelector:@selector(specifier)] : nil;
    NSString *symbol = [spec propertyForKey:@"mgSymbol"], *tint = [spec propertyForKey:@"mgTint"];
    if ([symbol isKindOfClass:NSString.class] && [tint isKindOfClass:NSString.class]) cell.imageView.image = MGRowIcon(symbol, tint);
    return cell;
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    [super setPreferenceValue:value specifier:specifier];
    [self mg_refreshLayoutPreview];
}

- (void)mg_refreshLayoutPreview {
    if (![[self mg_plistName] isEqualToString:@"ModuleGlassLayout"]) return;
    UITableView *table = [self table];
    CGFloat width = CGRectGetWidth(table.bounds) > 240.0 ? CGRectGetWidth(table.bounds) : CGRectGetWidth(UIScreen.mainScreen.bounds);
    if (![table.tableHeaderView isKindOfClass:MGGridPreviewView.class] || fabs(CGRectGetWidth(table.tableHeaderView.frame) - width) > 0.5)
        table.tableHeaderView = [[MGGridPreviewView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 112.0)];
    [table.tableHeaderView setNeedsDisplay];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self mg_refreshLayoutPreview];
    if (![self mg_isRoot]) return;
    UITableView *table = [self table];
    CGFloat width = CGRectGetWidth(table.bounds) > 240.0 ? CGRectGetWidth(table.bounds) : CGRectGetWidth(UIScreen.mainScreen.bounds);
    if (![table.tableHeaderView isKindOfClass:MGBrandHeaderView.class] || fabs(CGRectGetWidth(table.tableHeaderView.frame) - width) > 0.5) {
        table.tableHeaderView = [[MGBrandHeaderView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 164.0)];
    }
    [self reloadSpecifiers];   // refresh compatibility and license status written by SpringBoard
}

- (void)mg_alert:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)mg_settingsChanged {
    MGPostDarwin(MGSettingsChangedName);
    dispatch_async(dispatch_get_main_queue(), ^{ [self mg_refreshLayoutPreview]; });
}

#pragma mark Module photos

- (void)chooseModuleImage:(PSSpecifier *)specifier {
    NSString *slot = [specifier propertyForKey:@"moduleSlot"];
    NSString *title = [specifier propertyForKey:@"moduleTitle"] ?: @"Module";
    if (![slot isKindOfClass:NSString.class]) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title
                                                                   message:@"Choose the photo shown behind this module, or remove it."
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak __typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Choose Photo" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf mg_presentPickerForSlot:slot title:title];
    }]];
    if (MGImageExists(slot)) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Remove Photo" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
            [NSFileManager.defaultManager removeItemAtPath:MGImagePathForSlot(slot) error:nil];
            [weakSelf mg_settingsChanged];
            [weakSelf reloadSpecifiers];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    UIPopoverPresentationController *popover = sheet.popoverPresentationController;
    if (popover) {
        popover.sourceView = self.view;
        popover.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)mg_presentPickerForSlot:(NSString *)slot title:(NSString *)title {
    self.pendingSlot = slot;
    self.pendingTitle = title;
    PHPickerConfiguration *configuration = [PHPickerConfiguration new];
    configuration.filter = [PHPickerFilter imagesFilter];
    configuration.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSString *slot = self.pendingSlot;
    NSString *title = self.pendingTitle;
    self.pendingSlot = nil;
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (!slot || ![provider canLoadObjectOfClass:UIImage.class]) return;
    __weak __typeof(self) weakSelf = self;
    [provider loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
        BOOL saved = [(NSObject *)object isKindOfClass:UIImage.class] && MGSaveImage((UIImage *)object, slot);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!saved) {
                [weakSelf mg_alert:@"Photo Not Saved" message:error.localizedDescription ?: @"That photo could not be read. Try another one."];
                return;
            }
            [weakSelf mg_settingsChanged];
            [weakSelf reloadSpecifiers];
            if (!MGStoredLicenseActive()) {
                [weakSelf mg_alert:title message:@"Photo saved. Module Glass shows it after activation."];
            }
        });
    }];
}

- (void)removeAllModuleImages:(PSSpecifier *)specifier {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Remove All Module Photos?"
                                                                   message:@"Every module goes back to Apple's background. Your other settings are kept."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    __weak __typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Remove All" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        for (NSString *slot in MGModuleSlots()) [NSFileManager.defaultManager removeItemAtPath:MGImagePathForSlot(slot) error:nil];
        [weakSelf mg_settingsChanged];
        [weakSelf reloadSpecifiers];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark Volume glyph colour

- (void)chooseVolumeIconColor:(PSSpecifier *)specifier {
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.title = @"Volume Icon Color";
    picker.supportsAlpha = NO;
    picker.selectedColor = MGColorFromHex(MGCopySetting(@"CCModuleVolumeIconColor"));
    picker.delegate = self;
    picker.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)mg_saveVolumeColor:(UIColor *)color {
    MGSetSetting(@"CCModuleVolumeIconColor", MGHexFromColor(color ?: UIColor.whiteColor));
    MGSetSetting(@"CCModuleVolumeIconColorEnabled", @YES);
    [self mg_settingsChanged];
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController {
    [self mg_saveVolumeColor:viewController.selectedColor];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController {
    [self mg_saveVolumeColor:viewController.selectedColor];
    [self reloadSpecifiers];
}

#pragma mark Apply, respring, compatibility

- (void)applyNow:(PSSpecifier *)specifier {
    [self mg_settingsChanged];
    [self mg_alert:@"Applied" message:@"Module Glass reloaded your settings. Open Control Center to see them."];
}

- (void)respring:(PSSpecifier *)specifier {
    NSString *root = MGJailbreakRoot();
    NSString *sbreload = [root stringByAppendingPathComponent:@"usr/bin/sbreload"];
    NSString *killall = [root stringByAppendingPathComponent:@"usr/bin/killall"];
    pid_t pid = 0;
    if ([NSFileManager.defaultManager isExecutableFileAtPath:sbreload]) {
        const char *args[] = {"sbreload", NULL};
        posix_spawn(&pid, sbreload.fileSystemRepresentation, NULL, NULL, (char *const *)args, environ);
    } else {
        const char *args[] = {"killall", "-9", "SpringBoard", NULL};
        posix_spawn(&pid, killall.fileSystemRepresentation, NULL, NULL, (char *const *)args, environ);
    }
}

- (void)showCompatibility:(PSSpecifier *)specifier {
    CFPreferencesAppSynchronize(MGSettingsDomain);
    NSString *detail = MGCopySetting(MGCompatibilityDetailKey);
    if (![detail isKindOfClass:NSString.class]) detail = @"Respring once so Module Glass can check for conflicts.";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Compatibility" message:detail preferredStyle:UIAlertControllerStyleAlert];
    if ([MGCopySetting(@"MGPausedAfterCrash") boolValue]) {
        __weak __typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"Resume & Respring" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            MGSetSetting(@"MGPausedAfterCrash", @NO);
            MGSetSetting(@"MGLaunchState", @"stable");
            MGSetSetting(@"MGRenderSession", @"idle");
            [weakSelf respring:nil];
        }]];
    }
    if (MGActiveNextAuraOverrides().count) {
        __weak __typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"Turn Off NextAura CC Options" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
            [weakSelf mg_confirmNextAuraReset];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)mg_confirmNextAuraReset {
    NSString *list = [MGActiveNextAuraOverrides() componentsJoinedByString:@", "];
    NSString *message = [NSString stringWithFormat:@"This resets these NextAura Control Center options to their defaults: %@. NextAura's other settings are not changed.", list];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Turn Off NextAura CC Options?" message:message preferredStyle:UIAlertControllerStyleAlert];
    __weak __typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Turn Off" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        for (NSString *key in MGNextAuraControlCenterKeys()) CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, MGLegacyDomain);
        CFPreferencesAppSynchronize(MGLegacyDomain);
        MGPostDarwin(MGLegacyChangedName);
        [weakSelf mg_alert:@"Done" message:@"NextAura's Control Center options are off. Respring if a module still looks changed."];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark Activation ($1 lifetime license, same registry as 1.1.x)

- (void)copyLicenseDeviceID:(PSSpecifier *)specifier {
    NSString *deviceID = MGHardwareID() ?: MGDeviceID();
    UIPasteboard.generalPasteboard.string = deviceID;
    [self mg_alert:@"Device ID Copied" message:deviceID];
}

// Opens PayPal checkout directly ($1.99, same PayPal account as nextjailbreak.com).
// The Device ID travels in the order's custom field; the License PayPal Sync
// workflow reads it and activates this iPhone automatically.
- (void)buyLicense:(PSSpecifier *)specifier {
    NSString *deviceID = MGHardwareID();
    if (!deviceID.length) {
        [self mg_alert:@"Device ID Not Ready" message:@"Respring once so Module Glass can create this iPhone's Device ID, then tap Buy again."];
        return;
    }
    NSMutableCharacterSet *allowed = [NSCharacterSet.URLQueryAllowedCharacterSet mutableCopy];
    [allowed removeCharactersInString:@"&=+?#"];
    NSString *(^q)(NSString *) = ^NSString *(NSString *value) {
        return [value ?: @"" stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
    };
    NSString *model = MGMachine();
    NSString *ios = UIDevice.currentDevice.systemVersion ?: @"";
    NSString *custom = [@[@"MODULEGLASS", deviceID, MGPackageID, model, ios] componentsJoinedByString:@"|"];
    NSString *back = [NSString stringWithFormat:@"?device=%@&model=%@&ios=%@", q(deviceID), q(model), q(ios)];
    NSString *url = [NSString stringWithFormat:@"https://www.paypal.com/cgi-bin/webscr?cmd=_xclick&business=%@&item_name=%@&amount=1.99&currency_code=USD&no_shipping=1&charset=utf-8&custom=%@&return=%@&cancel_return=%@",
                     q(@"amara@zeshanbarvi.uk"), q([@"Module Glass License — " stringByAppendingString:deviceID]), q(custom),
                     q([@"https://nextjailbreak.com/license/moduleglass/success/" stringByAppendingString:back]),
                     q([@"https://nextjailbreak.com/license/moduleglass/" stringByAppendingString:back])];
    [MGLicenseDefaults() setDouble:NSDate.date.timeIntervalSince1970 forKey:@"licensePendingSince"];
    MGPostDarwin(MGLicenseChangedName);   // SpringBoard checks more often for the next few hours
    NSURL *target = [NSURL URLWithString:url];
    if (target) [UIApplication.sharedApplication openURL:target options:@{} completionHandler:nil];
}

- (void)checkActivation:(PSSpecifier *)specifier {
    __weak __typeof(self) weakSelf = self;
    MGCheckLicense(^(BOOL active, NSError *error) {
        [weakSelf mg_rebuild];
        if (error) {
            [weakSelf mg_alert:@"Module Glass License" message:[NSString stringWithFormat:@"Could not reach the Next Jailbreak activation server. Your existing activation state was not changed.\n\n%@", error.localizedDescription]];
        } else if (active) {
            [weakSelf mg_alert:@"Activated" message:@"Module Glass is activated on this device."];
        } else {
            [weakSelf mg_alert:@"Not Active Yet" message:@"No license for this Device ID yet. After paying, activation is automatic. Module Glass keeps checking by itself."];
        }
    });
}

@end
