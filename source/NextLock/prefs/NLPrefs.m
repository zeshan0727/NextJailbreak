#import "NLPrefs.h"
#import <notify.h>
#import <objc/runtime.h>

NSString *const NLChanged = @"NLChanged";
UIColor *NLTint(void) { return [UIColor colorWithRed:0.42 green:0.36 blue:0.94 alpha:1]; }

#pragma mark - Saving

static NSMutableDictionary *gWaiting;
static void NLFlush(void) {
    NSDictionary *values = gWaiting; gWaiting = nil;
    if (!values.count) return;
    for (NSString *key in values) NLWrite(key, values[key] == NSNull.null ? nil : values[key]);
    NLNotify(NLReloadName);
    [NSNotificationCenter.defaultCenter postNotificationName:NLChanged object:nil];
}
void NLSet(NSString *key, id value) {
    if (!gWaiting) gWaiting = [NSMutableDictionary dictionary];
    gWaiting[key] = value ?: NSNull.null;
    NLFlush();
}
void NLSetSoon(NSString *key, id value) {
    BOOL first = gWaiting == nil;
    if (first) gWaiting = [NSMutableDictionary dictionary];
    gWaiting[key] = value ?: NSNull.null;
    if (first) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 35 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ NLFlush(); });
}

#pragma mark - Preview

NLAnchors *NLPreviewAnchors(CGSize screen, CGFloat safeTop) {
    NSDictionary *real = [NSDictionary dictionaryWithContentsOfFile:NLStatePath()];
    return [NLAnchors fromDictionary:real screen:screen] ?: [NLAnchors estimateForScreen:screen safeTop:safeTop];
}
NSDictionary *NLPreviewValues(void) {
    NSMutableDictionary *v = [NLReadAll() mutableCopy];
    BOOL (^yes)(NSString *) = ^BOOL(NSString *k) { return [(v[k] ?: NLDefaults()[k]) boolValue]; };
    BOOL on = yes(@"enabled");
    if (!on) for (NSString *k in NLDefaults()) if ([k hasSuffix:@"Enabled"] || [k hasPrefix:@"hide"]) [v removeObjectForKey:k];
    for (NSString *p in @[@"time", @"date"]) {
        BOOL time = [p isEqualToString:@"time"];
        NSString *key = time ? @"customTimeEnabled" : @"customDateEnabled";
        if (on && (yes(key) || yes(time ? @"hideLockScreenTime" : @"hideLockScreenDate"))) continue;
        for (NSString *k in NLDefaults()) if ([k hasPrefix:p] || [k hasPrefix:@"customClock"]) { if (time || ![k hasPrefix:@"customClock"]) [v removeObjectForKey:k]; }
        v[key] = @YES;
    }
    return v;
}

// A quiet dusk scene, so light and dark colors can both be judged.
@implementation NLBackdrop {
    CAGradientLayer *_sky; CAShapeLayer *_far, *_near;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _sky = [CAGradientLayer layer]; _far = [CAShapeLayer layer]; _near = [CAShapeLayer layer];
    UIColor *(^c)(int) = ^(int h) { return [UIColor colorWithRed:((h >> 16) & 255) / 255.0 green:((h >> 8) & 255) / 255.0 blue:(h & 255) / 255.0 alpha:1]; };
    _sky.colors = @[(id)c(0x17133F).CGColor, (id)c(0x3A2F8F).CGColor, (id)c(0xA45A9E).CGColor, (id)c(0xF09A7C).CGColor];
    _sky.locations = @[@0, @0.45, @0.72, @1];
    _far.fillColor = c(0x5B3A86).CGColor; _near.fillColor = c(0x21163F).CGColor;
    [self.layer addSublayer:_sky]; [self.layer addSublayer:_far]; [self.layer addSublayer:_near];
    self.userInteractionEnabled = NO;
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _sky.frame = self.bounds;
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(0, h * 0.72)];
    CGFloat peaks[] = {0.18, 0.65, 0.31, 0.70, 0.5, 0.59, 0.69, 0.69, 0.82, 0.64, 1, 0.72};
    for (int i = 0; i < 12; i += 2) [p addLineToPoint:CGPointMake(w * peaks[i], h * peaks[i + 1])];
    [p addLineToPoint:CGPointMake(w, h)]; [p addLineToPoint:CGPointMake(0, h)]; [p closePath];
    _far.path = p.CGPath;
    p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(0, h * 0.85)];
    [p addCurveToPoint:CGPointMake(w, h * 0.86) controlPoint1:CGPointMake(w * 0.35, h * 0.78) controlPoint2:CGPointMake(w * 0.7, h * 0.92)];
    [p addLineToPoint:CGPointMake(w, h)]; [p addLineToPoint:CGPointMake(0, h)]; [p closePath];
    _near.path = p.CGPath;
    [CATransaction commit];
}
@end

@implementation NLPreview {
    UIView *_screen; NLBackdrop *_backdrop; NLCanvas *_canvas; UIButton *_button; int _token;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.layer.cornerRadius = 22; self.layer.cornerCurve = kCACornerCurveContinuous; self.clipsToBounds = YES;
    _screen = [UIView new]; _backdrop = [NLBackdrop new]; _canvas = [NLCanvas new];
    [self addSubview:_screen]; [_screen addSubview:_backdrop]; [_screen addSubview:_canvas];
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.title = @"Arrange"; c.image = [UIImage systemImageNamed:@"arrow.up.and.down.and.arrow.left.and.right" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold]];
    c.imagePadding = 6; c.cornerStyle = UIButtonConfigurationCornerStyleCapsule; c.buttonSize = UIButtonConfigurationSizeSmall;
    c.baseBackgroundColor = [UIColor colorWithRed:0.09 green:0.07 blue:0.25 alpha:0.92]; c.baseForegroundColor = UIColor.whiteColor;
    __weak NLPreview *me = self;
    _button = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(__unused UIAction *a) { if (me.arrange) me.arrange(); }]];
    [self addSubview:_button];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:NLChanged object:nil];
    notify_register_dispatch(NLStateName.UTF8String, &_token, dispatch_get_main_queue(), ^(__unused int t) { [me reload]; });
    return self;
}
- (void)dealloc { notify_cancel(_token); }
- (void)setFocus:(NLElement)focus { _focus = focus; [self setNeedsLayout]; }
- (void)reload {
    CGSize screen = UIScreen.mainScreen.bounds.size;
    if (screen.width > screen.height) screen = CGSizeMake(screen.height, screen.width);
    _screen.transform = CGAffineTransformIdentity;
    _screen.bounds = (CGRect){CGPointZero, screen}; _backdrop.frame = _canvas.frame = _screen.bounds;
    CGFloat top = self.window.safeAreaInsets.top > 20 ? self.window.safeAreaInsets.top : 20;
    [_canvas showConfig:[NLConfig configWithValues:NLPreviewValues()] anchors:NLPreviewAnchors(screen, top)];
    [_canvas showDate:NSDate.date];
    [_canvas showBattery:0.84 charging:NO];
    [self setNeedsLayout];
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) [self reload]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize s = _screen.bounds.size;
    if (s.width < 1) return;
    CGFloat k = self.bounds.size.width / s.width, visible = self.bounds.size.height / k;
    // Start at the clock, and follow the item being edited when it sits lower.
    CGRect clock = _canvas.anchors.date, item = [_canvas frameOf:self.focus];
    CGFloat y = MAX(0, CGRectGetMinY(clock) - 22);
    if (!CGRectIsNull(item)) {
        if (CGRectGetMaxY(item) + 16 > y + visible) y = CGRectGetMaxY(item) + 16 - visible;
        if (CGRectGetMinY(item) - 16 < y) y = CGRectGetMinY(item) - 16;
    }
    y = MAX(0, MIN(s.height - visible, y));
    _screen.transform = CGAffineTransformMakeScale(k, k);
    _screen.center = CGPointMake(self.bounds.size.width / 2, (s.height / 2 - y) * k);
    CGSize b = [_button sizeThatFits:self.bounds.size];
    _button.frame = CGRectMake(self.bounds.size.width - b.width - 10, self.bounds.size.height - b.height - 10, b.width, b.height);
    _button.hidden = self.arrange == nil;
}
@end

#pragma mark - Cells

@implementation NLSliderCell {
    UILabel *_title, *_value; UISlider *_slider; UIButton *_less, *_more; PSSpecifier *_spec;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier specifier:(PSSpecifier *)specifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier specifier:specifier])) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _title = [UILabel new]; _title.font = [UIFont systemFontOfSize:15];
    _value = [UILabel new]; _value.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightRegular]; _value.textColor = UIColor.secondaryLabelColor; _value.textAlignment = NSTextAlignmentRight;
    _slider = [UISlider new]; _slider.tintColor = NLTint();
    [_slider addTarget:self action:@selector(moved) forControlEvents:UIControlEventValueChanged];
    _less = [self step:@"minus" name:@"Less"]; _more = [self step:@"plus" name:@"More"];
    for (UIView *v in @[_title, _value, _slider, _less, _more]) [self.contentView addSubview:v];
    UITapGestureRecognizer *twice = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(restore)]; twice.numberOfTapsRequired = 2;
    _value.userInteractionEnabled = YES; [_value addGestureRecognizer:twice];
    [self refreshCellContentsWithSpecifier:specifier];
    return self;
}
- (UIButton *)step:(NSString *)symbol name:(NSString *)name {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    b.tintColor = NLTint(); b.accessibilityLabel = name;
    [b addTarget:self action:@selector(stepped:) forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (double)number:(NSString *)name { return [[_spec propertyForKey:name] doubleValue]; }
- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    if (![specifier propertyForKey:@"nlKey"]) return;
    _spec = specifier;
    self.textLabel.text = nil; self.textLabel.hidden = YES;
    _title.text = specifier.name; _slider.accessibilityLabel = specifier.name;
    _slider.minimumValue = [self number:@"nlMin"]; _slider.maximumValue = [self number:@"nlMax"];
    if (!_slider.tracking) _slider.value = [NLRead([specifier propertyForKey:@"nlKey"]) doubleValue];
    [self describe];
}
- (double)rounded { double step = [self number:@"nlStep"]; return step > 0 ? round(_slider.value / step) * step : _slider.value; }
- (void)describe {
    double v = self.rounded; NSArray *names = [_spec propertyForKey:@"nlNames"]; NSString *unit = [_spec propertyForKey:@"nlUnit"] ?: @"";
    NSInteger i = (NSInteger)lrint(v - _slider.minimumValue);
    if (names) _value.text = i >= 0 && i < (NSInteger)names.count ? names[i] : @"";
    else if ([unit isEqualToString:@"%"]) _value.text = [NSString stringWithFormat:@"%.0f%%", v * 100];
    else if ([unit isEqualToString:@"%%"]) _value.text = [NSString stringWithFormat:@"%.0f%%", v];
    else _value.text = [NSString stringWithFormat:[self number:@"nlStep"] < 1 ? @"%.1f%@" : @"%.0f%@", fabs(v) < 0.05 ? 0 : v, unit];
    _slider.accessibilityValue = _value.text;
}
- (void)moved { [self describe]; NLSetSoon([_spec propertyForKey:@"nlKey"], @(self.rounded)); }
- (void)stepped:(UIButton *)b { _slider.value = self.rounded + (b == _more ? 1 : -1) * MAX([self number:@"nlStep"], 0.01); [self moved]; }
- (void)restore { _slider.value = [NLDefaults()[[_spec propertyForKey:@"nlKey"]] doubleValue]; [self moved]; [[UIImpactFeedbackGenerator new] impactOccurred]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    _title.frame = CGRectMake(16, 9, w * 0.6, 20); _value.frame = CGRectMake(w * 0.6, 4, w * 0.4 - 16, 30);
    _less.frame = CGRectMake(4, h - 44, 44, 44); _more.frame = CGRectMake(w - 48, h - 44, 44, 44);
    _slider.frame = CGRectMake(50, h - 38, w - 100, 32);
}
@end

@implementation NLSwatchCell {
    UILabel *_title; NSMutableArray<UIButton *> *_dots; PSSpecifier *_spec;
}
static NSArray *NLPalette(void) { return @[@"#FFFFFFFF", @"#000000FF", @"#FFD9B8FF", @"#A8F0D0FF", @"#9FD3FFFF", @"#BCB2FFFF", @"#FFB0C8FF"]; }
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier specifier:(PSSpecifier *)specifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier specifier:specifier])) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _title = [UILabel new]; _title.font = [UIFont systemFontOfSize:15]; [self.contentView addSubview:_title];
    _dots = [NSMutableArray array];
    [self refreshCellContentsWithSpecifier:specifier];
    return self;
}
- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    if (![specifier propertyForKey:@"nlKey"]) return;
    _spec = specifier; self.textLabel.text = nil; self.textLabel.hidden = YES;
    _title.text = specifier.name;
    [_dots makeObjectsPerformSelector:@selector(removeFromSuperview)]; [_dots removeAllObjects];
    NSString *now = NLRead([specifier propertyForKey:@"nlKey"]), *automatic = [specifier propertyForKey:@"nlAuto"];
    NSString *current = NLColor(now) ? NLHex(NLColor(now)) : @"";
    BOOL found = NO;
    if (automatic) { [self dot:@"" name:automatic on:!current.length]; found = !current.length; }
    for (NSString *hex in automatic ? [NLPalette() subarrayWithRange:NSMakeRange(0, 6)] : NLPalette()) { BOOL on = [hex isEqualToString:current]; found |= on; [self dot:hex name:@"Color" on:on]; }
    [self dot:nil name:@"Choose any color" on:!found];
    [self setNeedsLayout];
}
- (void)dot:(NSString *)hex name:(NSString *)name on:(BOOL)on {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.accessibilityLabel = name; b.selected = on;
    UIView *fill = [[UIView alloc] initWithFrame:CGRectMake(6, 6, 32, 32)];
    fill.userInteractionEnabled = NO; fill.layer.cornerRadius = 16; fill.clipsToBounds = YES;
    fill.layer.borderWidth = 1; fill.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:0.5].CGColor;
    if (hex.length) fill.backgroundColor = NLColor(hex);
    else if (hex) {   // same as Apple's
        fill.backgroundColor = UIColor.tertiarySystemFillColor;
        UILabel *a = [[UILabel alloc] initWithFrame:fill.bounds]; a.text = @"Auto"; a.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]; a.textAlignment = NSTextAlignmentCenter; [fill addSubview:a];
    } else {
        CAGradientLayer *g = [CAGradientLayer layer]; g.type = kCAGradientLayerConic; g.frame = fill.bounds; g.startPoint = CGPointMake(0.5, 0.5); g.endPoint = CGPointMake(0.5, 0);
        NSMutableArray *c = [NSMutableArray array]; for (int i = 0; i <= 6; i++) [c addObject:(id)[UIColor colorWithHue:i / 6.0 saturation:0.8 brightness:1 alpha:1].CGColor];
        g.colors = c; [fill.layer addSublayer:g];
    }
    [b addSubview:fill];
    if (on) { UIView *ring = [[UIView alloc] initWithFrame:CGRectMake(2, 2, 40, 40)]; ring.userInteractionEnabled = NO; ring.layer.cornerRadius = 20; ring.layer.borderWidth = 2; ring.layer.borderColor = NLTint().CGColor; [b addSubview:ring]; }
    __weak NLSwatchCell *me = self;
    [b addAction:[UIAction actionWithHandler:^(__unused UIAction *a) { [me picked:hex]; }] forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:b]; [_dots addObject:b];
}
- (void)picked:(NSString *)hex {
    NSString *key = [_spec propertyForKey:@"nlKey"];
    if (hex) { NLSet(key, hex); [self refreshCellContentsWithSpecifier:_spec]; return; }
    UIColorPickerViewController *p = [UIColorPickerViewController new];
    p.title = _spec.name; p.supportsAlpha = YES; p.selectedColor = NLColor(NLRead(key)) ?: UIColor.whiteColor;
    p.delegate = (id<UIColorPickerViewControllerDelegate>)self;
    UIResponder *r = self; while (r && ![r isKindOfClass:UIViewController.class]) r = r.nextResponder;
    [(UIViewController *)r presentViewController:p animated:YES completion:nil];
}
- (void)colorPickerViewController:(__unused UIColorPickerViewController *)p didSelectColor:(UIColor *)color continuously:(BOOL)continuously {
    NLSetSoon([_spec propertyForKey:@"nlKey"], NLHex(color));
    if (!continuously) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self refreshCellContentsWithSpecifier:self->_spec]; });
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    _title.frame = CGRectMake(16, 10, w - 32, 20);
    CGFloat room = (w - 20 - 44) / MAX(1, (CGFloat)_dots.count - 1);
    [_dots enumerateObjectsUsingBlock:^(UIButton *b, NSUInteger i, __unused BOOL *stop) { b.frame = CGRectMake(10 + room * i, h - 50, 44, 44); }];
}
@end

@implementation NLLinkCell
- (instancetype)initWithStyle:(__unused UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier specifier:specifier];
    return self;
}
- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    self.detailTextLabel.text = [specifier propertyForKey:@"nlSummary"];
    self.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    self.detailTextLabel.font = [UIFont systemFontOfSize:13];
}
@end

#pragma mark - Page

@interface NLHeader : UIView
@property(nonatomic, strong) UIView *extra;
@property(nonatomic, strong) NLPreview *preview;
@end
@implementation NLHeader {
    UIView *_card;
}
// The table owns this view's frame, so the part that stays in place is a card inside it.
- (UIView *)card { if (!_card) { _card = [UIView new]; _card.backgroundColor = UIColor.systemGroupedBackgroundColor; [self addSubview:_card]; } return _card; }
- (void)slide:(CGFloat)y { self.card.transform = CGAffineTransformMakeTranslation(0, y); }
- (BOOL)pointInside:(CGPoint)p withEvent:(__unused UIEvent *)e { return CGRectContainsPoint(self.card.frame, p); }
+ (CGFloat)heightWithExtra:(BOOL)extra { return 8 + (extra ? 44 : 0) + 210 + 10; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, side = MAX(16, self.superview.layoutMargins.left), y = 8;
    self.card.bounds = self.bounds; self.card.center = CGPointMake(w / 2, self.bounds.size.height / 2);
    if (self.extra) { self.extra.frame = CGRectMake(side, y, w - side * 2, 34); y += 44; }
    self.preview.frame = CGRectMake(side, y, w - side * 2, 210);
}
@end

@implementation NLPage {
    NLHeader *_head;
}
- (NLElement)focus { return NLElementCount; }
- (NSArray *)build { return @[]; }
- (NSArray *)resetKeys { return @[]; }
- (UIView *)headerExtra { return nil; }
- (NSArray *)specifiers { if (!_specifiers) _specifiers = [[self build] mutableCopy]; return _specifiers; }
- (void)rebuild { _specifiers = nil; [self reloadSpecifiers]; [self fitHeader]; }

- (PSSpecifier *)group:(NSString *)name footer:(NSString *)footer {
    PSSpecifier *g = name ? [PSSpecifier groupSpecifierWithName:name] : [PSSpecifier emptyGroupSpecifier];
    if (footer) [g setProperty:footer forKey:@"footerText"];
    return g;
}
- (PSSpecifier *)cell:(NSString *)name key:(NSString *)key type:(NSInteger)type detail:(Class)detail {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self set:@selector(nlSet:specifier:) get:@selector(nlGet:) detail:detail cell:type edit:Nil];
    [s setProperty:key forKey:@"nlKey"];
    return s;
}
// Slider and color rows read and save by themselves; a getter would print the raw value over them.
- (PSSpecifier *)custom:(NSString *)name key:(NSString *)key {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self set:NULL get:NULL detail:Nil cell:NLCellStatic edit:Nil];
    [s setProperty:key forKey:@"nlKey"];
    return s;
}
- (PSSpecifier *)toggle:(NSString *)name key:(NSString *)key { return [self cell:name key:key type:NLCellSwitch detail:Nil]; }
- (PSSpecifier *)list:(NSString *)name key:(NSString *)key values:(NSArray *)values titles:(NSArray *)titles {
    PSSpecifier *s = [self cell:name key:key type:NLCellList detail:NSClassFromString(@"PSListItemsController")];
    [s setValues:values titles:titles];
    return s;
}
- (PSSpecifier *)slider:(NSString *)name key:(NSString *)key min:(double)min max:(double)max step:(double)step unit:(NSString *)unit {
    PSSpecifier *s = [self custom:name key:key];
    [s setProperty:NLSliderCell.class forKey:@"cellClass"]; [s setProperty:@78 forKey:@"height"];
    [s setProperty:@(min) forKey:@"nlMin"]; [s setProperty:@(max) forKey:@"nlMax"]; [s setProperty:@(step) forKey:@"nlStep"]; [s setProperty:unit forKey:@"nlUnit"];
    return s;
}
- (PSSpecifier *)color:(NSString *)name key:(NSString *)key automatic:(NSString *)automatic {
    PSSpecifier *s = [self custom:name key:key];
    [s setProperty:NLSwatchCell.class forKey:@"cellClass"]; [s setProperty:@88 forKey:@"height"];
    if (automatic) [s setProperty:automatic forKey:@"nlAuto"];
    return s;
}
- (PSSpecifier *)button:(NSString *)name action:(SEL)action {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self set:NULL get:NULL detail:Nil cell:NLCellButton edit:Nil];
    [s setButtonAction:action];
    return s;
}
- (PSSpecifier *)link:(NSString *)name summary:(NSString *)summary symbol:(NSString *)symbol tint:(UIColor *)tint page:(Class)page {
    PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self set:NULL get:NULL detail:page cell:NLCellLink edit:Nil];
    [s setProperty:NLLinkCell.class forKey:@"cellClass"]; [s setProperty:@62 forKey:@"height"]; [s setProperty:summary ?: @"" forKey:@"nlSummary"];
    if (symbol) {
        UIImage *icon = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(30, 30)] imageWithActions:^(__unused UIGraphicsImageRendererContext *c) {
            [tint setFill]; [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 30, 30) cornerRadius:7.5] fill];
            UIImage *i = [[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]] imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
            [i drawAtPoint:CGPointMake((30 - i.size.width) / 2, (30 - i.size.height) / 2)];
        }];
        [s setProperty:icon forKey:@"iconImage"];
    }
    return s;
}
- (id)nlGet:(PSSpecifier *)s { return NLRead([s propertyForKey:@"nlKey"]); }
- (void)nlSet:(id)value specifier:(PSSpecifier *)s {
    NLSet([s propertyForKey:@"nlKey"], value);
    // Rows that depend on this one appear or go. Not inside the switch's own animation.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self rebuild]; });
}
- (void)alert:(NSString *)title text:(NSString *)text {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)openArrange {
    NLArrangeController *c = [NLArrangeController new];
    c.selected = self.focus; c.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:c animated:YES completion:nil];
}
- (void)reset {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Reset %@?", self.title] message:@"Everything on this page goes back to its default." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) {
        for (NSString *key in self.resetKeys) NLWrite(key, nil);
        NLNotify(NLReloadName); [NSNotificationCenter.defaultCenter postNotificationName:NLChanged object:nil]; [self rebuild];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    if (self.resetKeys.count) self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Reset" style:UIBarButtonItemStylePlain target:self action:@selector(reset)];
    if (self.focus == NLElementCount) return;
    _head = [NLHeader new];
    self.preview = [NLPreview new]; self.preview.focus = self.focus;
    __weak NLPage *me = self; self.preview.arrange = ^{ [me openArrange]; };
    _head.preview = self.preview; _head.extra = self.headerExtra;
    [_head.card addSubview:self.preview]; if (_head.extra) [_head.card addSubview:_head.extra];
}
- (void)fitHeader {
    UITableView *t = self.table;
    if (!_head || !t || t.bounds.size.width < 1) return;
    CGFloat h = [NLHeader heightWithExtra:_head.extra != nil];
    if (t.tableHeaderView != _head || fabs(_head.bounds.size.width - t.bounds.size.width) > 0.5) { _head.frame = CGRectMake(0, 0, t.bounds.size.width, h); t.tableHeaderView = _head; }
    [self pin:t];
}
// The preview stays at the top while the controls scroll beneath it.
- (void)pin:(UIScrollView *)t {
    if (!_head || t != self.table) return;
    [_head slide:MAX(0, t.contentOffset.y + t.adjustedContentInset.top)];
    _head.layer.zPosition = 100;
    if (t.subviews.lastObject != _head) [t bringSubviewToFront:_head];
}
- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if ([PSListController instancesRespondToSelector:_cmd]) [super scrollViewDidScroll:scrollView];
    [self pin:scrollView];
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; [self fitHeader]; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self rebuild]; [self.preview reload]; }
@end
